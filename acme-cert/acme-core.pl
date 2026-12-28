#!/usr/bin/perl
# acme-core.pl
#
# Logic of the acme-cert module without WebminCore, so that the Webmin
# pages (acme-cert-lib.pl), the daily renewal (renew.pl, cron) and the
# deploy hook acme.sh calls after every new certificate (deploy.pl) share
# the same code. Functions take the module configuration as hashref $cfg.
#
# acme.sh is installed system-wide (not under /root/.acme.sh):
#   program      $cfg->{acme_home}     /usr/local/share/acme.sh
#   config       $cfg->{acme_config}   /etc/acme.sh (account.conf, account key)
#   certificates $cfg->{acme_certs}    /etc/acme.sh/certs
# acme.sh's own cron job is not installed; renew.pl renews every
# certificate with its own credentials, so two certificates may use the
# same DNS provider with different accounts.
#
# Each certificate is a record <config dir>/certs/<id>.conf (key=value);
# its DNS credentials live in <id>.cred (mode 0600). The installed files
# are under $cfg->{deploy_dir}/<id>/ (key.pem, cert.pem, chain.pem,
# fullchain.pem).

use strict;
use warnings;
use Time::Local ();

our ($AC_CONFIG_DIR, $AC_MODULE_DIR);
$AC_CONFIG_DIR ||= '/etc/webmin/acme-cert';

# ---------------------------------------------------------------------
# DNS providers of acme.sh (dnsapi/dns_*.sh) offered in the form.
# [ hook, label, [ [ variable, secret ], ... ], { fixed variables } ]
# Every other acme.sh DNS hook can be used with "other".
# ---------------------------------------------------------------------

our @AC_DNS = (
	[ 'dns_kas',      'All-Inkl (KAS)',
	  [ [ 'KAS_Login', 0 ], [ 'KAS_Authdata', 1 ] ], { 'KAS_Authtype' => 'plain' } ],
	[ 'dns_cf',       'Cloudflare',
	  [ [ 'CF_Token', 1 ], [ 'CF_Zone_ID', 0 ], [ 'CF_Account_ID', 0 ] ] ],
	[ 'dns_inwx',     'INWX',
	  [ [ 'INWX_User', 0 ], [ 'INWX_Password', 1 ], [ 'INWX_Shared_Secret', 1 ] ] ],
	[ 'dns_netcup',   'netcup',
	  [ [ 'NC_CID', 0 ], [ 'NC_Apikey', 1 ], [ 'NC_Apipw', 1 ] ] ],
	[ 'dns_ionos',    'IONOS',
	  [ [ 'IONOS_PREFIX', 0 ], [ 'IONOS_SECRET', 1 ] ] ],
	[ 'dns_hetzner',  'Hetzner DNS',
	  [ [ 'HETZNER_Token', 1 ] ] ],
	[ 'dns_desec',    'deSEC',
	  [ [ 'DEDYN_TOKEN', 1 ] ] ],
	[ 'dns_duckdns',  'DuckDNS',
	  [ [ 'DuckDNS_Token', 1 ] ] ],
	[ 'dns_ovh',      'OVH',
	  [ [ 'OVH_END_POINT', 0 ], [ 'OVH_AK', 0 ], [ 'OVH_AS', 1 ], [ 'OVH_CK', 1 ] ] ],
	[ 'dns_aws',      'Amazon Route 53',
	  [ [ 'AWS_ACCESS_KEY_ID', 0 ], [ 'AWS_SECRET_ACCESS_KEY', 1 ] ] ],
	[ 'dns_pdns',     'PowerDNS',
	  [ [ 'PDNS_Url', 0 ], [ 'PDNS_ServerId', 0 ], [ 'PDNS_Token', 1 ], [ 'PDNS_Ttl', 0 ] ] ],
	[ 'dns_nsupdate', 'RFC 2136 (nsupdate)',
	  [ [ 'NSUPDATE_SERVER', 0 ], [ 'NSUPDATE_KEY', 0 ], [ 'NSUPDATE_ZONE', 0 ] ] ],
	);

sub ac_dns_provider
{
my ($hook) = @_;
foreach my $p (@AC_DNS) {
	return $p if ($p->[0] eq $hook);
	}
return undef;
}

sub ac_dns_label
{
my ($hook) = @_;
my $p = &ac_dns_provider($hook);
return $p ? $p->[1] : $hook;
}

# ---------------------------------------------------------------------
# Command execution without a shell
# ---------------------------------------------------------------------

# Runs @args with extra environment %$env in directory $dir. $cb (if set)
# gets every output line as it arrives. Returns (exit code, output).
sub ac_run
{
my ($env, $dir, $cb, @args) = @_;
local $SIG{'PIPE'} = 'IGNORE';
my $pid = open(my $fh, "-|");
return (-1, "fork() failed: $!") if (!defined($pid));
if ($pid == 0) {
	untie(*STDERR);
	open(STDERR, ">&STDOUT");
	open(STDIN, "<", "/dev/null");
	foreach my $k (keys %{$env || {}}) { $ENV{$k} = $env->{$k}; }
	$ENV{'PATH'} = "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
		if (!$ENV{'PATH'});
	if ($dir) { chdir($dir) or exit(126); }
	exec(@args) or exit(127);
	}
my $out = '';
while (my $line = <$fh>) {
	$out .= $line;
	$cb->($line) if ($cb);
	}
close($fh);
my $rc = $? == -1 ? -1 : $? >> 8;
return ($rc, $out);
}

sub ac_which
{
my ($cmd) = @_;
foreach my $d (split(/:/, $ENV{'PATH'} || ''), qw(/usr/local/sbin /usr/local/bin
	       /usr/sbin /usr/bin /sbin /bin)) {
	return "$d/$cmd" if ($d && -x "$d/$cmd" && !-d "$d/$cmd");
	}
return undef;
}

sub ac_has_systemd { return -d '/run/systemd/system' ? 1 : 0; }

# ---------------------------------------------------------------------
# Small file helpers
# ---------------------------------------------------------------------

sub ac_read_kv
{
my ($file) = @_;
my %h;
open(my $fh, '<', $file) or return \%h;
while (my $l = <$fh>) {
	chomp($l);
	next if ($l =~ /^\s*#/ || $l !~ /=/);
	my ($k, $v) = split(/=/, $l, 2);
	$h{$k} = $v;
	}
close($fh);
return \%h;
}

sub ac_write_kv
{
my ($file, $h, $mode) = @_;
my $tmp = "$file.tmp.$$";
open(my $fh, '>', $tmp) or return 0;
chmod($mode, $tmp) if (defined($mode));
foreach my $k (sort keys %$h) {
	my $v = defined($h->{$k}) ? $h->{$k} : '';
	$v =~ s/[\r\n]+/ /g;
	print $fh "$k=$v\n";
	}
close($fh) or return 0;
return rename($tmp, $file);
}

sub ac_read_file
{
my ($file) = @_;
open(my $fh, '<', $file) or return undef;
local $/ = undef;
my $c = <$fh>;
close($fh);
return $c;
}

sub ac_write_file
{
my ($file, $content, $mode) = @_;
my $tmp = "$file.tmp.$$";
open(my $fh, '>', $tmp) or return 0;
chmod($mode, $tmp) if (defined($mode));
print $fh $content;
close($fh) or return 0;
return rename($tmp, $file);
}

sub ac_mkdir_p
{
my ($dir, $mode) = @_;
my $p = '';
foreach my $part (split(/\//, $dir)) {
	next if ($part eq '');
	$p .= "/$part";
	next if (-d $p);
	mkdir($p, 0755) or return 0;
	}
chmod($mode, $dir) if (defined($mode));
return -d $dir;
}

sub ac_load_config
{
my ($dir) = @_;
$AC_CONFIG_DIR = $dir if ($dir);
return &ac_read_kv("$AC_CONFIG_DIR/config");
}

sub ac_log
{
my ($msg) = @_;
my @t = localtime();
my $ts = sprintf("%04d-%02d-%02d %02d:%02d:%02d", $t[5]+1900, $t[4]+1, @t[3,2,1,0]);
if (open(my $fh, '>>', "$AC_CONFIG_DIR/renew.log")) {
	print $fh "$ts $msg\n";
	close($fh);
	}
}

# ---------------------------------------------------------------------
# Certificate records
# ---------------------------------------------------------------------

sub ac_certs_dir { return "$AC_CONFIG_DIR/certs"; }

sub ac_valid_id { return defined($_[0]) && $_[0] =~ /^[a-z0-9][a-z0-9._-]{0,99}$/ ? 1 : 0; }

sub ac_list_certs
{
my @rv;
opendir(my $dh, &ac_certs_dir()) or return ();
foreach my $f (sort readdir($dh)) {
	next if ($f !~ /^(.+)\.conf$/ || !&ac_valid_id($1));
	my $c = &ac_get_cert($1);
	push(@rv, $c) if ($c);
	}
closedir($dh);
return sort { lc($a->{'name'} || $a->{'id'}) cmp lc($b->{'name'} || $b->{'id'}) } @rv;
}

sub ac_get_cert
{
my ($id) = @_;
return undef if (!&ac_valid_id($id));
my $file = &ac_certs_dir() . "/$id.conf";
return undef if (!-r $file);
my $c = &ac_read_kv($file);
$c->{'id'} = $id;
return $c;
}

sub ac_save_cert
{
my ($c) = @_;
&ac_mkdir_p(&ac_certs_dir(), 0700);
return &ac_write_kv(&ac_certs_dir() . "/$c->{'id'}.conf", $c, 0600);
}

sub ac_delete_cert_record
{
my ($id) = @_;
return if (!&ac_valid_id($id));
unlink(&ac_certs_dir() . "/$id.conf", &ac_certs_dir() . "/$id.cred");
}

sub ac_get_cred
{
my ($id) = @_;
return {} if (!&ac_valid_id($id));
return &ac_read_kv(&ac_certs_dir() . "/$id.cred");
}

sub ac_save_cred
{
my ($id, $h) = @_;
&ac_mkdir_p(&ac_certs_dir(), 0700);
return &ac_write_kv(&ac_certs_dir() . "/$id.cred", $h, 0600);
}

# New, unused id derived from the first domain name
sub ac_new_id
{
my ($domain) = @_;
my $base = lc($domain || 'cert');
$base =~ s/^\*\./wildcard./;
$base =~ s/[^a-z0-9._-]/_/g;
$base =~ s/^[^a-z0-9]+//;
$base = 'cert' if ($base eq '');
$base = substr($base, 0, 90);
my $id = $base;
my $n = 2;
while (-e &ac_certs_dir() . "/$id.conf") { $id = "$base-" . $n++; }
return $id;
}

sub ac_domains { my ($c) = @_; return grep { $_ ne '' } split(/\s+/, $c->{'domains'} || ''); }
sub ac_main_domain { my @d = &ac_domains($_[0]); return $d[0]; }
sub ac_is_ecc { return ($_[0]->{'keylength'} || 'ec-256') =~ /^ec-/ ? 1 : 0; }

sub ac_valid_domain
{
my ($d) = @_;
return $d =~ /^(\*\.)?([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9-]{0,62}$/i ? 1 : 0;
}

# Does certificate name $name (may be *.example.com) cover host $host?
sub ac_name_covers
{
my ($name, $host) = @_;
$name = lc($name); $host = lc($host);
return 1 if ($name eq $host);
if ($name =~ /^\*\.(.+)$/) {
	my $base = $1;
	return 1 if ($host =~ /^[^.*]+\.\Q$base\E$/);
	}
return 0;
}

# ---------------------------------------------------------------------
# Credential profiles: DNS provider and credentials, entered once and
# chosen in any number of certificates. <config dir>/profiles/<id>.conf
# (name, dns, central = host it was distributed from) and <id>.cred (0600).
# ---------------------------------------------------------------------

sub ac_profiles_dir { return "$AC_CONFIG_DIR/profiles"; }

sub ac_list_profiles
{
my @rv;
opendir(my $dh, &ac_profiles_dir()) or return ();
foreach my $f (readdir($dh)) {
	next if ($f !~ /^(.+)\.conf$/ || !&ac_valid_id($1));
	my $p = &ac_get_profile($1);
	push(@rv, $p) if ($p);
	}
closedir($dh);
return sort { lc($a->{'name'} || $a->{'id'}) cmp lc($b->{'name'} || $b->{'id'}) } @rv;
}

sub ac_get_profile
{
my ($id) = @_;
return undef if (!&ac_valid_id($id));
my $file = &ac_profiles_dir() . "/$id.conf";
return undef if (!-r $file);
my $p = &ac_read_kv($file);
$p->{'id'} = $id;
return $p;
}

sub ac_save_profile
{
my ($p, $cred) = @_;
return 0 if (!&ac_valid_id($p->{'id'}));
&ac_mkdir_p(&ac_profiles_dir(), 0700);
my %rec = map { $_ => $p->{$_} } grep { $_ ne 'cred' } keys %$p;
&ac_write_kv(&ac_profiles_dir() . "/$p->{'id'}.conf", \%rec, 0600) || return 0;
return defined($cred) ? &ac_write_kv(&ac_profiles_dir() . "/$p->{'id'}.cred", $cred, 0600) : 1;
}

sub ac_get_profile_cred
{
my ($id) = @_;
return {} if (!&ac_valid_id($id));
return &ac_read_kv(&ac_profiles_dir() . "/$id.cred");
}

sub ac_delete_profile
{
my ($id) = @_;
return if (!&ac_valid_id($id));
unlink(&ac_profiles_dir() . "/$id.conf", &ac_profiles_dir() . "/$id.cred");
}

sub ac_new_profile_id
{
my ($name) = @_;
my $base = lc($name || 'profile');
$base =~ s/[^a-z0-9._-]+/-/g;
$base =~ s/^[^a-z0-9]+//;
$base =~ s/-+$//;
$base = 'profile' if ($base eq '');
$base = substr($base, 0, 60);
my $id = $base;
my $n = 2;
while (-e &ac_profiles_dir() . "/$id.conf") { $id = "$base-" . $n++; }
return $id;
}

# Certificates using a profile
sub ac_profile_users
{
my ($id) = @_;
return grep { ($_->{'profile'} || '') eq $id } &ac_list_certs();
}

# DNS hook and credentials of a certificate: from its profile, or its own
sub ac_cert_dns
{
my ($c) = @_;
if ($c->{'profile'}) {
	my $p = &ac_get_profile($c->{'profile'});
	return ($p ? $p->{'dns'} : '', $p ? &ac_get_profile_cred($p->{'id'}) : {});
	}
return ($c->{'dns'} || '', &ac_get_cred($c->{'id'}));
}

# Profiles sent by the central Webmin server (called there through Webmin
# RPC). Each entry: { id, name, dns, cred => { ... } }. Profiles that
# came from $from earlier but are no longer sent are removed unless a
# certificate still uses them. Returns { imported, removed, kept }.
sub ac_import_profiles
{
my ($list, $from) = @_;
my %rv = ('imported' => 0, 'removed' => 0, 'kept' => []);
my %seen;
foreach my $e (@{$list || []}) {
	next if (!&ac_valid_id($e->{'id'}) || ($e->{'dns'} || '') !~ /^dns_[a-z0-9_]+$/i);
	my $old = &ac_get_profile($e->{'id'});
	# never overwrite a profile created on this server
	next if ($old && !$old->{'central'});
	my %cred;
	foreach my $k (keys %{$e->{'cred'} || {}}) {
		my $v = $e->{'cred'}->{$k};
		$cred{$k} = $v if ($k =~ /^[A-Za-z_][A-Za-z0-9_]*$/ && defined($v) && $v !~ /[\r\n]/);
		}
	my $name = $e->{'name'} || $e->{'id'};
	$name =~ s/[\r\n]//g;
	&ac_save_profile({ 'id' => $e->{'id'}, 'name' => $name, 'dns' => $e->{'dns'},
			   'central' => $from || 'central', 'updated' => time() }, \%cred);
	$seen{$e->{'id'}} = 1;
	$rv{'imported'}++;
	}
foreach my $p (&ac_list_profiles()) {
	next if (!$p->{'central'} || $p->{'central'} ne ($from || 'central') || $seen{$p->{'id'}});
	if (&ac_profile_users($p->{'id'})) {
		push(@{$rv{'kept'}}, $p->{'id'});
		}
	else {
		&ac_delete_profile($p->{'id'});
		$rv{'removed'}++;
		}
	}
return \%rv;
}

# ---------------------------------------------------------------------
# acme.sh
# ---------------------------------------------------------------------

sub ac_acme_bin { my ($cfg) = @_; return ($cfg->{'acme_home'} || '/usr/local/share/acme.sh') . '/acme.sh'; }
sub ac_acme_installed { return -x &ac_acme_bin($_[0]) ? 1 : 0; }

sub ac_acme_base
{
my ($cfg) = @_;
return (&ac_acme_bin($cfg),
	'--home', $cfg->{'acme_home'} || '/usr/local/share/acme.sh',
	'--config-home', $cfg->{'acme_config'} || '/etc/acme.sh',
	'--cert-home', $cfg->{'acme_certs'} || '/etc/acme.sh/certs');
}

sub ac_acme_version
{
my ($cfg) = @_;
return undef if (!&ac_acme_installed($cfg));
my ($rc, $out) = &ac_run(undef, undef, undef, &ac_acme_bin($cfg), '--version');
return $out =~ /(v\d+\.\d+[\w.\-]*)/ ? $1 : undef;
}

sub ac_server
{
my ($cfg, $c) = @_;
return $c && $c->{'staging'} ? 'letsencrypt_test' : ($cfg->{'ca'} || 'letsencrypt');
}

# Downloads the configured acme.sh release from GitHub and installs it
# system-wide (without cron job and without touching .bashrc).
sub ac_install_acme
{
my ($cfg, $cb) = @_;
my $ver = $cfg->{'acme_version'} || '3.1.1';
return (0, "invalid acme.sh version $ver") if ($ver !~ /^[\w.\-]+$/);
my $url = $ver eq 'master'
	? "https://github.com/acmesh-official/acme.sh/archive/refs/heads/master.tar.gz"
	: "https://github.com/acmesh-official/acme.sh/archive/refs/tags/$ver.tar.gz";
my $tmp = "/tmp/acme-cert-install.$$";
system('rm', '-rf', $tmp);
mkdir($tmp, 0700) or return (0, "mkdir $tmp: $!");
my ($rc, $out);
$cb->("$url\n") if ($cb);
if (my $curl = &ac_which('curl')) {
	($rc, $out) = &ac_run(undef, undef, $cb, $curl, '-fsSL', '-o', "$tmp/acme.tar.gz", $url);
	}
elsif (my $wget = &ac_which('wget')) {
	($rc, $out) = &ac_run(undef, undef, $cb, $wget, '-q', '-O', "$tmp/acme.tar.gz", $url);
	}
else {
	system('rm', '-rf', $tmp);
	return (0, "curl or wget is missing");
	}
if ($rc != 0) {
	system('rm', '-rf', $tmp);
	return (0, "download failed ($rc)");
	}
($rc, $out) = &ac_run(undef, $tmp, $cb, 'tar', 'xzf', 'acme.tar.gz');
my ($src) = grep { -x "$_/acme.sh" } glob("$tmp/acme.sh-*");
if ($rc != 0 || !$src) {
	system('rm', '-rf', $tmp);
	return (0, "unpacking failed");
	}
&ac_mkdir_p($cfg->{'acme_config'} || '/etc/acme.sh', 0700);
my @base = &ac_acme_base($cfg);
shift(@base);
my @args = ('./acme.sh', '--install', '--nocron', '--no-profile', @base);
push(@args, '--accountemail', $cfg->{'email'}) if ($cfg->{'email'});
($rc, $out) = &ac_run(undef, $src, $cb, @args);
system('rm', '-rf', $tmp);
return (0, "acme.sh --install failed ($rc)") if ($rc != 0 || !&ac_acme_installed($cfg));
&ac_run(undef, undef, $cb, &ac_acme_base($cfg), '--set-default-ca', '--server', &ac_server($cfg));
# acme.sh --install adds its own cron job despite --nocron in old
# versions; renewals are done by renew.pl
&ac_run(undef, undef, undef, &ac_acme_base($cfg), '--uninstall-cronjob');
return (1, undef);
}

# Keeps ACCOUNT_EMAIL in acme.sh's account.conf in line with the module
# setting; acme.sh uses it when it registers an account (e.g. for the
# test CA).
sub ac_set_account_email
{
my ($cfg) = @_;
my $file = ($cfg->{'acme_config'} || '/etc/acme.sh') . '/account.conf';
my $old = &ac_read_file($file);
return 0 if (!defined($old));
my $mail = $cfg->{'email'} || '';
$mail = '' if ($mail !~ /^[^\s@'"]+@[^\s@'"]+$/);
my $new = $old;
$new =~ s/^ACCOUNT_EMAIL=.*\n//mg;
$new .= ($new =~ /\n\z/ || $new eq '' ? '' : "\n") . "ACCOUNT_EMAIL='$mail'\n" if ($mail ne '');
return 1 if ($new eq $old);
return &ac_write_file($file, $new, 0600);
}

# Registers / updates the ACME account e-mail address
sub ac_update_account
{
my ($cfg, $cb) = @_;
return (0, 'acme.sh not installed') if (!&ac_acme_installed($cfg));
&ac_set_account_email($cfg);
my @mail = $cfg->{'email'} ? ('-m', $cfg->{'email'}) : ();
my ($rc, $out) = &ac_run(undef, undef, $cb, &ac_acme_base($cfg),
			 '--register-account', '--server', &ac_server($cfg), @mail);
($rc, $out) = &ac_run(undef, undef, $cb, &ac_acme_base($cfg),
		      '--update-account', '--server', &ac_server($cfg), @mail)
	if ($rc == 0 && @mail);
return ($rc == 0 ? 1 : 0, $out);
}

# Environment with the DNS credentials of a certificate
sub ac_cert_env
{
my ($c) = @_;
my %env;
return \%env if (($c->{'challenge'} || '') ne 'dns');
my ($hook, $cred) = &ac_cert_dns($c);
my $p = &ac_dns_provider($hook);
%env = %{$p->[3]} if ($p && $p->[3]);
foreach my $k (keys %$cred) {
	$env{$k} = $cred->{$k} if ($k =~ /^[A-Za-z_][A-Za-z0-9_]*$/);
	}
return \%env;
}

sub ac_cert_paths
{
my ($cfg, $c) = @_;
my $dir = ($cfg->{'deploy_dir'} || '/etc/ssl/acme-cert') . "/$c->{'id'}";
return { 'dir' => $dir, 'key' => "$dir/key.pem", 'cert' => "$dir/cert.pem",
	 'chain' => "$dir/chain.pem", 'fullchain' => "$dir/fullchain.pem" };
}

sub ac_challenge_args
{
my ($cfg, $c) = @_;
if (($c->{'challenge'} || '') eq 'dns') {
	my ($hook) = &ac_cert_dns($c);
	my @a = ('--dns', $hook);
	push(@a, '--dnssleep', $c->{'dnssleep'}) if ($c->{'dnssleep'} && $c->{'dnssleep'} =~ /^\d+$/);
	return @a;
	}
my $m = $c->{'http_mode'} || 'nginx';
return ('--standalone') if ($m eq 'standalone');
return ('-w', $c->{'webroot_path'}) if ($m eq 'webroot');
return ('-w', $cfg->{'webroot'} || '/var/lib/acme-cert/webroot');
}

# Fingerprint of the settings a certificate was issued with; a change
# needs a forced new issue.
sub ac_issue_key
{
my ($c) = @_;
return join("|", join(",", &ac_domains($c)), $c->{'keylength'} || 'ec-256',
	    $c->{'staging'} ? 1 : 0);
}

sub ac_needs_issue
{
my ($c) = @_;
return 1 if (!$c->{'issued_key'});
return &ac_issue_key($c) ne $c->{'issued_key'} ? 1 : 0;
}

# Issues the certificate (or renews it if $force or due) and installs it.
# $from_webmin: the deploy hook must not restart Webmin itself (the
# caller does that after its page is complete).
# Returns (ok, error message).
sub ac_issue
{
my ($cfg, $c, $force, $cb, $from_webmin) = @_;
return (0, 'acme.sh is not installed') if (!&ac_acme_installed($cfg));
my @domains = &ac_domains($c);
return (0, 'no domain names') if (!@domains);
&ac_set_account_email($cfg);
my $env = &ac_cert_env($c);

$force = 1 if (&ac_needs_issue($c) && $c->{'issued_key'});

if (($c->{'challenge'} || '') ne 'dns' && ($c->{'http_mode'} || 'nginx') eq 'nginx') {
	my ($ok, $err) = &ac_nginx_apply($cfg, $cb);
	return (0, $err) if (!$ok);
	}

my @args = (&ac_acme_base($cfg), '--issue', '--server', &ac_server($cfg, $c),
	    (map { ('-d', $_) } @domains),
	    '--keylength', $c->{'keylength'} || 'ec-256',
	    &ac_challenge_args($cfg, $c));
push(@args, '--force') if ($force);
my ($rc, $out) = &ac_run($env, undef, $cb, @args);
if ($rc != 0 && $rc != 2) {
	$c->{'last_status'} = 'error';
	$c->{'last_run'} = time();
	&ac_save_cert($c);
	return (0, "acme.sh --issue failed ($rc)");
	}
my ($ok, $err) = &ac_install_cert($cfg, $c, $cb, $from_webmin);
$c->{'last_run'} = time();
$c->{'last_status'} = $ok ? 'ok' : 'error';
if ($ok) {
	# Previous certificate with another main domain or key type: remove it
	# from acme.sh so the renewal does not keep both. Not earlier: if the
	# new one fails, the old one must still be renewed.
	if ($c->{'issued_main'} &&
	    ($c->{'issued_main'} ne $domains[0] || ($c->{'issued_ecc'} || 0) != &ac_is_ecc($c))) {
		&ac_run(undef, undef, $cb, &ac_acme_base($cfg), '--remove', '-d', $c->{'issued_main'},
			$c->{'issued_ecc'} ? ('--ecc') : ());
		}
	$c->{'issued_key'} = &ac_issue_key($c);
	$c->{'issued_main'} = $domains[0];
	$c->{'issued_ecc'} = &ac_is_ecc($c);
	}
&ac_save_cert($c);
return ($ok, $err);
}

# Tells acme.sh where to copy the certificate and which command to run
# after every renewal (deploy.pl). acme.sh runs that command right away.
sub ac_install_cert
{
my ($cfg, $c, $cb, $from_webmin) = @_;
my $p = &ac_cert_paths($cfg, $c);
&ac_mkdir_p($cfg->{'deploy_dir'} || '/etc/ssl/acme-cert', 0755);
&ac_mkdir_p($p->{'dir'}, 0700);
my $perl = $^X && -x $^X ? $^X : '/usr/bin/perl';
my $moddir = $AC_MODULE_DIR || '.';
my $reload = "$perl $moddir/deploy.pl $c->{'id'} $AC_CONFIG_DIR";
my %env = $from_webmin ? ('ACME_CERT_FROM_WEBMIN' => 1) : ();
my ($rc, $out) = &ac_run(\%env, undef, $cb, &ac_acme_base($cfg), '--install-cert',
		 '-d', &ac_main_domain($c), &ac_is_ecc($c) ? ('--ecc') : (),
		 '--key-file', $p->{'key'}, '--cert-file', $p->{'cert'},
		 '--ca-file', $p->{'chain'}, '--fullchain-file', $p->{'fullchain'},
		 '--reloadcmd', $reload);
return $rc == 0 ? (1, undef) : (0, "acme.sh --install-cert failed ($rc)");
}

# Was the challenge (type, DNS hook, webroot, waiting time) changed since
# the certificate was issued? "acme.sh --renew" always uses the old one.
sub ac_challenge_changed
{
my ($cfg, $c) = @_;
my $main = $c->{'issued_main'};
my $conf = &ac_read_file(($cfg->{'acme_certs'} || '/etc/acme.sh/certs') . "/$main" .
			 ($c->{'issued_ecc'} ? '_ecc' : '') . "/$main.conf");
return 0 if (!defined($conf) || $conf !~ /^Le_Webroot='([^']*)'/m);
my $old = $1;
my $oldsleep = $conf =~ /^Le_DNSSleep='([^']*)'/m ? $1 : '';
my ($type, $val, undef, $sleep) = &ac_challenge_args($cfg, $c);
return $old ne ($type eq '--standalone' ? 'no' : $val) || $oldsleep ne ($sleep || '') ? 1 : 0;
}

# Renews one certificate if it is due (run by renew.pl). acme.sh calls
# deploy.pl itself after a successful renewal.
# Returns ('renewed' | 'skipped' | 'error', output)
sub ac_renew
{
my ($cfg, $c, $force, $cb) = @_;
return ('error', 'acme.sh is not installed') if (!&ac_acme_installed($cfg));
return ('skipped', 'not issued yet') if (!$c->{'issued_main'});
if (($c->{'challenge'} || '') ne 'dns' && ($c->{'http_mode'} || 'nginx') eq 'nginx') {
	&ac_nginx_apply($cfg, $cb);
	}
my ($rc, $out);
if ($c->{'issued_key'} && &ac_challenge_changed($cfg, $c)) {
	# same certificate, new challenge (acme.sh skips it if it is not due)
	my ($names, $keylength) = split(/\|/, $c->{'issued_key'});
	my $i = { %$c, 'domains' => join(" ", split(/,/, $names)), 'keylength' => $keylength };
	($rc, $out) = &ac_run(&ac_cert_env($c), undef, $cb, &ac_acme_base($cfg),
			 '--issue', '--server', &ac_server($cfg, $c),
			 (map { ('-d', $_) } &ac_domains($i)), '--keylength', $keylength,
			 &ac_challenge_args($cfg, $c), $force ? ('--force') : ());
	if ($rc == 0) {
		my ($ok, $err) = &ac_install_cert($cfg, $i, $cb);
		($rc, $out) = (1, $err) if (!$ok);
		}
	}
else {
	($rc, $out) = &ac_run(&ac_cert_env($c), undef, $cb, &ac_acme_base($cfg),
			 '--renew', '-d', $c->{'issued_main'}, $c->{'issued_ecc'} ? ('--ecc') : (),
			 '--server', &ac_server($cfg, $c), $force ? ('--force') : ());
	}
$c->{'last_run'} = time();
my $st = $rc == 0 ? 'renewed' : $rc == 2 ? 'skipped' : 'error';
$c->{'last_status'} = $st eq 'error' ? 'error' : 'ok';
&ac_save_cert($c);
return ($st, $out);
}

# Removes a certificate from acme.sh and deletes the installed files
sub ac_remove_cert
{
my ($cfg, $c, $cb) = @_;
if ($c->{'issued_main'} && &ac_acme_installed($cfg)) {
	&ac_run(undef, undef, $cb, &ac_acme_base($cfg), '--remove', '-d', $c->{'issued_main'},
		$c->{'issued_ecc'} ? ('--ecc') : ());
	my $d = ($cfg->{'acme_certs'} || '/etc/acme.sh/certs') . "/$c->{'issued_main'}" .
		($c->{'issued_ecc'} ? '_ecc' : '');
	system('rm', '-rf', $d) if ($c->{'issued_main'} =~ /^[\w.*-]+$/ && -d $d);
	}
my $p = &ac_cert_paths($cfg, $c);
system('rm', '-rf', $p->{'dir'}) if (-d $p->{'dir'} && &ac_valid_id($c->{'id'}));
}

# Runs after every new certificate (from deploy.pl): file permissions,
# nginx, hooks in hooks.d, own reload command and - outside Webmin - Samba and Webmin restarts.
sub ac_deploy
{
my ($cfg, $c, $cb) = @_;
my $p = &ac_cert_paths($cfg, $c);
chmod(0600, $p->{'key'}) if (-e $p->{'key'});
my @err;
if (&ac_nginx_needed($cfg)) {
	my ($ok, $err) = &ac_nginx_apply($cfg, $cb);
	push(@err, $err) if (!$ok);
	}
# every nginx site that uses this certificate (the module's file too:
# ac_nginx_apply() only reloads nginx when that file changed)
if (&ac_nginx_bin() && &ac_nginx_active() && &ac_nginx_uses($cfg, $c)) {
	my ($ok, $err) = &ac_nginx_reload($cb);
	push(@err, $err) if (!$ok);
	}
# hooks of other modules (e.g. freeradius copies its certificate); each
# checks itself whether the certificate concerns it
foreach my $h (sort(glob("$AC_CONFIG_DIR/hooks.d/*"))) {
	next if (!-f $h || !-x $h || $h =~ /(~|\.(bak|save|dpkg-\w+))$/);
	my ($rc) = &ac_run({ 'ACME_CERT_ID' => $c->{'id'}, 'ACME_CERT_DIR' => $p->{'dir'} },
			   undef, $cb, $h);
	push(@err, "hook $h failed ($rc)") if ($rc != 0);
	}
if ($c->{'reload_cmd'}) {
	my ($rc, $out) = &ac_run(undef, undef, $cb, '/bin/sh', '-c', $c->{'reload_cmd'});
	push(@err, "reload command failed ($rc)") if ($rc != 0);
	}
if ($c->{'samba'} && !$ENV{'ACME_CERT_FROM_WEBMIN'}) {
	my ($ok, $err) = &ac_samba_restart($cb);
	push(@err, $err) if (!$ok);
	}
if ($c->{'webmin'} && !$ENV{'ACME_CERT_FROM_WEBMIN'}) {
	my ($wrc) = &ac_has_systemd()
		? &ac_run(undef, undef, undef, "systemctl", "is-active", "--quiet", "webmin") : (1);
	if ($wrc == 0) {
		&ac_run(undef, undef, $cb, 'systemctl', 'restart', 'webmin');
		}
	elsif (-x '/etc/webmin/restart') {
		&ac_run(undef, undef, $cb, '/etc/webmin/restart');
		}
	}
return (@err ? 0 : 1, join("; ", @err));
}

# ---------------------------------------------------------------------
# Samba (TLS for LDAPS on a domain controller, and smbd)
# ---------------------------------------------------------------------

sub ac_samba_conf { return $_[0]->{'samba_conf'} || '/etc/samba/smb.conf'; }

sub ac_samba_present { return -e &ac_samba_conf($_[0]) && &ac_which('testparm') ? 1 : 0; }

# Normalised parameter name: Samba ignores case, blanks and underscores
sub ac_samba_norm { my $k = lc($_[0]); $k =~ s/[\s_]+//g; return $k; }

# TLS parameters of the [global] section: { 'tlskeyfile' => value, ... }
sub ac_samba_get_tls
{
my ($cfg) = @_;
my $content = &ac_read_file(&ac_samba_conf($cfg));
my %rv;
return \%rv if (!defined($content));
my $sect = 'global';
foreach my $l (split(/\n/, $content)) {
	if ($l =~ /^\s*\[([^\]]+)\]/) { $sect = lc($1); next; }
	next if ($sect ne 'global' || $l =~ /^\s*[#;]/);
	if (my ($name, $val) = $l =~ /^\s*([^=]+?)\s*=\s*(.*?)\s*$/) {
		my $k = &ac_samba_norm($name);
		$rv{$k} = $val if ($k =~ /^tls/);
		}
	}
return \%rv;
}

# Sets parameters in [global] ({ 'tls keyfile' => value }, undef removes
# the line), keeps everything else of smb.conf, checks the result with
# testparm and restores the old file if it fails.
# Returns (changed, error).
sub ac_samba_set
{
my ($cfg, $set) = @_;
my $file = &ac_samba_conf($cfg);
my $old = &ac_read_file($file);
return (0, "$file not found") if (!defined($old));
my %want = map { &ac_samba_norm($_) => [ $_, $set->{$_} ] } keys %$set;
my %done;
my @out;
my $sect = '';
my $global_end;
my @lines = split(/\n/, $old, -1);
for (my $i = 0; $i < @lines; $i++) {
	my $l = $lines[$i];
	if ($l =~ /^\s*\[([^\]]+)\]/) {
		$global_end = scalar(@out) if ($sect eq 'global' && !defined($global_end));
		$sect = lc($1);
		}
	elsif ($sect eq 'global' && $l !~ /^\s*[#;]/ &&
	       (my ($ind, $name, $eq) = $l =~ /^(\s*)([^=]+?)(\s*=\s*)/)) {
		my $k = &ac_samba_norm($name);
		if ($want{$k}) {
			next if ($done{$k}++);		# duplicate line
			my $v = $want{$k}->[1];
			next if (!defined($v));		# remove
			push(@out, "$ind$name$eq$v");
			next;
			}
		}
	push(@out, $l);
	}
$global_end = scalar(@out) if ($sect eq 'global' && !defined($global_end));
# new lines go before the blank lines that end [global]
if (defined($global_end)) {
	$global_end-- while ($global_end > 0 && $out[$global_end - 1] =~ /^\s*$/);
	}
my @add = map { "\t$want{$_}->[0] = $want{$_}->[1]" }
	  grep { !$done{$_} && defined($want{$_}->[1]) } sort keys %want;
if (@add) {
	return (0, "no [global] section in $file") if (!defined($global_end));
	splice(@out, $global_end, 0, @add);
	}
my $new = join("\n", @out);
return (0, undef) if ($new eq $old);
my $mode = (stat($file))[2] & 07777;
&ac_write_file("$file.acme-cert.bak", $old, $mode) || return (0, "cannot back up $file: $!");
&ac_write_file($file, $new, $mode) || return (0, "cannot write $file: $!");
my ($rc, $out) = &ac_run(undef, undef, undef, &ac_which('testparm'), '-s', $file);
if ($rc != 0 || $out =~ /^\s*(ERROR|Unknown parameter)/mi) {
	&ac_write_file($file, $old, $mode);
	return (0, "testparm: $out");
	}
return (1, undef);
}

# Running Samba service that serves TLS: the AD DC, else smbd
sub ac_samba_service
{
return undef if (!&ac_has_systemd());
foreach my $s ('samba-ad-dc', 'samba', 'smbd', 'smb') {
	my ($rc) = &ac_run(undef, undef, undef, 'systemctl', 'is-active', '--quiet', $s);
	return $s if ($rc == 0);
	}
return undef;
}

# Samba reads the certificate only when it starts
sub ac_samba_restart
{
my ($cb) = @_;
my $s = &ac_samba_service();
return (1, undef) if (!$s);
my ($rc) = &ac_run(undef, undef, $cb, 'systemctl', 'restart', $s);
return $rc == 0 ? (1, undef) : (0, "systemctl restart $s failed ($rc)");
}

# ---------------------------------------------------------------------
# Certificate files
# ---------------------------------------------------------------------

my %AC_MON = (jan=>0, feb=>1, mar=>2, apr=>3, may=>4, jun=>5, jul=>6, aug=>7,
	      sep=>8, oct=>9, nov=>10, dec=>11);

# { notafter => epoch, issuer => text, names => [ ... ] } of a PEM file
sub ac_cert_info
{
my ($file) = @_;
return undef if (!$file || !-r $file);
my ($rc, $out) = &ac_run(undef, undef, undef, 'openssl', 'x509', '-in', $file, '-noout',
			 '-enddate', '-issuer', '-subject', '-text');
return undef if ($rc != 0);
my %i = ('names' => []);
if ($out =~ /notAfter=(\w{3})\s+(\d+)\s+(\d+):(\d+):(\d+)\s+(\d{4})/) {
	my $m = $AC_MON{lc($1)};
	$i{'notafter'} = eval { Time::Local::timegm($5, $4, $3, $2, $m, $6) } if (defined($m));
	}
$i{'issuer'} = $1 if ($out =~ /^issuer=\s*(.*)$/m);
$i{'issuer_cn'} = $i{'issuer'} && $i{'issuer'} =~ /CN\s*=\s*([^,\/]+)/ ? $1 : $i{'issuer'};
if ($out =~ /X509v3 Subject Alternative Name:.*?\n\s*(.*)\n/) {
	$i{'names'} = [ map { s/^DNS://; $_ } grep { /^DNS:/ } split(/,\s*/, $1) ];
	}
if (!@{$i{'names'}} && $out =~ /^subject=.*CN\s*=\s*([^,\/\s]+)/m) {
	$i{'names'} = [ $1 ];
	}
return \%i;
}

sub ac_days_left
{
my ($i) = @_;
return undef if (!$i || !$i->{'notafter'});
return int(($i->{'notafter'} - time()) / 86400);
}

# ---------------------------------------------------------------------
# Webmin's own settings (read-only here; changed by the CGI library)
# ---------------------------------------------------------------------

sub ac_miniserv { return &ac_read_kv('/etc/webmin/miniserv.conf'); }

# Address nginx forwards to
sub ac_webmin_upstream
{
my $m = &ac_miniserv();
my $port = $m->{'port'} && $m->{'port'} =~ /^\d+$/ ? $m->{'port'} : 10000;
my $host = '127.0.0.1';
my $bind = $m->{'bind'} || '';
if ($bind ne '' && $bind ne '*' && $bind !~ /^(127\.|::1$|0\.0\.0\.0$)/) {
	$host = $bind =~ /:/ ? "[$bind]" : $bind;
	}
my $scheme = defined($m->{'ssl'}) && !$m->{'ssl'} ? 'http' : 'https';
return "$scheme://$host:$port";
}

# ---------------------------------------------------------------------
# nginx
# ---------------------------------------------------------------------

sub ac_nginx_bin { return &ac_which('nginx'); }

# 1 if nginx knows the "http2 on;" directive (1.25.1 and later)
sub ac_nginx_http2_directive
{
my $bin = &ac_nginx_bin() or return 0;
my ($rc, $out) = &ac_run(undef, undef, undef, $bin, '-v');
return 0 if ($out !~ /nginx\/(\d+)\.(\d+)\.(\d+)/);
return sprintf("%03d%03d%03d", $1, $2, $3) ge "001025001" ? 1 : 0;
}

# Certificates that need the module's nginx file: Webmin on 443, or the
# HTTP challenge answered by nginx.
sub ac_nginx_certs
{
return grep { $_->{'nginx'} ||
	      (($_->{'challenge'} || '') ne 'dns' && ($_->{'http_mode'} || 'nginx') eq 'nginx') }
	    &ac_list_certs();
}

sub ac_nginx_needed { return &ac_nginx_certs() ? 1 : 0; }

sub ac_has_ipv6 { return -e '/proc/net/if_inet6' ? 1 : 0; }

sub ac_nginx_text
{
my ($cfg) = @_;
my @certs = &ac_nginx_certs();
my $webroot = $cfg->{'webroot'} || '/var/lib/acme-cert/webroot';
my $up = &ac_webmin_upstream();
my $v6 = &ac_has_ipv6();
my $h2 = &ac_nginx_http2_directive();
my $t = "# Generated by the Webmin module acme-cert. Do not edit: changes are\n".
	"# overwritten whenever a certificate is issued or renewed.\n\n";
$t .= "map \$http_upgrade \$acme_cert_connection {\n\tdefault upgrade;\n\t''      close;\n}\n";
foreach my $c (@certs) {
	my @names = &ac_domains($c);
	next if (!@names);
	my $sn = join(" ", @names);
	my $http = ($c->{'challenge'} || '') ne 'dns' && ($c->{'http_mode'} || 'nginx') eq 'nginx';
	my $p = &ac_cert_paths($cfg, $c);
	my $have = -s $p->{'fullchain'} && -s $p->{'key'};
	$t .= "\n# $c->{'id'}" . ($c->{'name'} ? " ($c->{'name'})" : "") . "\n";
	$t .= "server {\n\tlisten 80;\n";
	$t .= "\tlisten [::]:80;\n" if ($v6);
	$t .= "\tserver_name $sn;\n";
	if ($http) {
		$t .= "\n\tlocation ^~ /.well-known/acme-challenge/ {\n".
		      "\t\troot $webroot;\n\t\tdefault_type text/plain;\n\t}\n";
		}
	if ($c->{'nginx'} && $have) {
		$t .= "\n\tlocation / {\n\t\treturn 301 https://\$host\$request_uri;\n\t}\n";
		}
	else {
		$t .= "\n\tlocation / {\n\t\treturn 404;\n\t}\n";
		}
	$t .= "}\n";
	next if (!$c->{'nginx'} || !$have);
	$t .= "server {\n\tlisten 443 ssl;\n";
	$t .= "\tlisten [::]:443 ssl;\n" if ($v6);
	$t .= "\thttp2 on;\n" if ($h2);
	$t .= "\tserver_name $sn;\n\n".
	      "\tssl_certificate $p->{'fullchain'};\n".
	      "\tssl_certificate_key $p->{'key'};\n".
	      "\tssl_protocols TLSv1.2 TLSv1.3;\n".
	      "\tclient_max_body_size 0;\n\n".
	      "\tlocation / {\n".
	      "\t\tproxy_pass $up;\n".
	      "\t\tproxy_ssl_verify off;\n".
	      "\t\tproxy_http_version 1.1;\n".
	      "\t\tproxy_set_header Host \$host:\$server_port;\n".
	      "\t\tproxy_set_header X-Real-IP \$remote_addr;\n".
	      "\t\tproxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;\n".
	      "\t\tproxy_set_header X-Forwarded-Proto \$scheme;\n".
	      "\t\tproxy_set_header Upgrade \$http_upgrade;\n".
	      "\t\tproxy_set_header Connection \$acme_cert_connection;\n".
	      "\t\tproxy_buffering off;\n".
	      "\t\tproxy_request_buffering off;\n".
	      "\t\tproxy_read_timeout 3600s;\n".
	      "\t}\n}\n";
	}
return $t;
}

sub ac_nginx_conf_file { return $_[0]->{'nginx_conf'} || '/etc/nginx/conf.d/webmin-acme-cert.conf'; }

sub ac_nginx_test
{
my ($cb) = @_;
my $bin = &ac_nginx_bin() or return (0, 'nginx is not installed');
my ($rc, $out) = &ac_run(undef, undef, $cb, $bin, '-t');
return ($rc == 0 ? 1 : 0, $out);
}

sub ac_nginx_active
{
return 0 if (!&ac_nginx_bin());
if (&ac_has_systemd()) {
	my ($rc) = &ac_run(undef, undef, undef, 'systemctl', 'is-active', '--quiet', 'nginx');
	return $rc == 0 ? 1 : 0;
	}
# "nginx -t" leaves an empty pid file behind if nginx is not running
return -s '/run/nginx.pid' || -s '/var/run/nginx.pid' ? 1 : 0;
}

# Starts nginx or makes it re-read its configuration
sub ac_nginx_reload
{
my ($cb) = @_;
my $bin = &ac_nginx_bin() or return (0, 'nginx is not installed');
my ($rc, $out);
if (&ac_has_systemd()) {
	if (&ac_nginx_active()) {
		($rc, $out) = &ac_run(undef, undef, $cb, 'systemctl', 'reload', 'nginx');
		}
	else {
		($rc, $out) = &ac_run(undef, undef, $cb, 'systemctl', 'enable', '--now', 'nginx');
		}
	}
else {
	($rc, $out) = &ac_nginx_active()
		? &ac_run(undef, undef, $cb, $bin, '-s', 'reload')
		: &ac_run(undef, undef, $cb, $bin);
	}
return $rc == 0 ? (1, undef) : (0, "nginx reload failed: $out");
}

# Writes the module's nginx file (or removes it when no longer needed),
# checks the whole configuration and reloads nginx. A configuration that
# fails "nginx -t" is rolled back.
sub ac_nginx_apply
{
my ($cfg, $cb) = @_;
my $file = &ac_nginx_conf_file($cfg);
my $link = $cfg->{'nginx_link'} || '';
my $old = -e $file ? &ac_read_file($file) : undef;
if (!&ac_nginx_needed($cfg)) {
	return (1, undef) if (!defined($old) && !($link && -l $link));
	unlink($link) if ($link && -l $link);
	unlink($file);
	return &ac_nginx_bin() ? &ac_nginx_reload($cb) : (1, undef);
	}
return (0, 'nginx is not installed') if (!&ac_nginx_bin());
my $webroot = $cfg->{'webroot'} || '/var/lib/acme-cert/webroot';
&ac_mkdir_p("$webroot/.well-known/acme-challenge", 0755);
my $new = &ac_nginx_text($cfg);
my $dir = $file; $dir =~ s/\/[^\/]+$//;
&ac_mkdir_p($dir, 0755);
&ac_write_file($file, $new, 0644) or return (0, "cannot write $file: $!");
my $newlink = 0;
if ($link && !-e $link) {
	my $ldir = $link; $ldir =~ s/\/[^\/]+$//;
	&ac_mkdir_p($ldir, 0755);
	symlink($file, $link) or return (0, "cannot create $link: $!");
	$newlink = 1;
	}
my ($ok, $out) = &ac_nginx_test();
if (!$ok) {
	if (defined($old)) { &ac_write_file($file, $old, 0644); }
	else { unlink($file); }
	unlink($link) if ($newlink);
	return (0, "nginx -t failed, configuration not changed:\n$out");
	}
return (1, undef) if (defined($old) && $old eq $new && &ac_nginx_active());
return &ac_nginx_reload($cb);
}

# server_name entries for our domains in other nginx files:
# ([ file, name ], ...)
sub ac_nginx_conflicts
{
my ($cfg) = @_;
my $bin = &ac_nginx_bin() or return ();
my $own = &ac_nginx_conf_file($cfg);
my %ours;
foreach my $c (grep { $_->{'nginx'} } &ac_list_certs()) {
	$ours{lc($_)} = 1 foreach (&ac_domains($c));
	}
return () if (!%ours);
# configuration as nginx sees it; if it is broken ("nginx -T" fails),
# the enabled files themselves
my @parts;
my ($rc, $out) = &ac_run(undef, undef, undef, $bin, '-T');
if ($rc == 0) {
	my $file = '';
	foreach my $l (split(/\n/, $out)) {
		if ($l =~ /^# configuration file (.+):\s*$/) { $file = $1; next; }
		push(@parts, [ $file, $l ]);
		}
	}
else {
	my $nd = &ac_nginx_dir();
	foreach my $f (sort(glob("$nd/sites-enabled/*")), sort(glob("$nd/conf.d/*.conf"))) {
		my $txt = &ac_read_file($f);
		next if (!defined($txt));
		push(@parts, [ $f, $_ ]) foreach (split(/\n/, $txt));
		}
	}
my (@rv, %seen);
foreach my $p (@parts) {
	my ($file, $l) = @$p;
	next if ($file eq $own || ($cfg->{'nginx_link'} && $file eq $cfg->{'nginx_link'}) ||
		 $l !~ /^(?:[^#]*[{;])?\s*server_name\s+([^;]+);/);
	foreach my $n (split(/\s+/, $1)) {
		next if (!$ours{lc($n)} || $seen{"$file|$n"}++);
		push(@rv, [ $file, $n ]);
		}
	}
return @rv;
}

# Switches off an nginx site that conflicts with the module's file: an
# enabled link is removed (its target stays), a file of its own is moved
# into the module's backup directory. If "nginx -t" fails afterwards, the
# site comes back. nginx is reloaded. Returns (ok, error).
sub ac_nginx_disable_site
{
my ($cfg, $file, $cb) = @_;
my $nd = &ac_nginx_dir();
return (0, "$file is not below $nd") if ($file !~ /^\Q$nd\E\// || $file =~ /\.\./);
return (0, "$file is the module's own file")
	if ($file eq &ac_nginx_conf_file($cfg) || $file eq ($cfg->{'nginx_link'} || ''));
return (0, "$file does not exist") if (!-e $file && !-l $file);
my $bdir = "$AC_CONFIG_DIR/backup";
&ac_mkdir_p($bdir, 0700);
(my $b = $file) =~ s/^\///; $b =~ s/\//_/g;
$b = "$bdir/$b." . time();
my $txt = &ac_read_file($file);
my ($link, $mode);
if (-l $file) {
	$link = readlink($file);
	&ac_write_file($b, defined($txt) ? $txt : '', 0600) || return (0, "cannot back up $file: $!");
	unlink($file) || return (0, "cannot remove $file: $!");
	}
else {
	$mode = (stat($file))[2] & 07777;
	&ac_write_file($b, $txt, 0600) || return (0, "cannot back up $file: $!");
	unlink($file) || return (0, "cannot remove $file: $!");
	}
my ($ok, $out) = &ac_nginx_test();
if (!$ok) {
	if (defined($link)) { symlink($link, $file); }
	else { &ac_write_file($file, $txt, $mode); }
	return (0, "nginx -t still fails, $file restored:\n$out");
	}
&ac_log("nginx site $file switched off, backup $b");
return &ac_nginx_active() ? &ac_nginx_reload($cb) : (1, undef);
}

# ---------------------------------------------------------------------
# Daily renewal (cron)
# ---------------------------------------------------------------------

sub ac_cron_file { return '/etc/cron.d/acme-cert'; }

sub ac_write_cron
{
my ($cfg) = @_;
my $file = &ac_cron_file();
if (!$cfg->{'cron'}) {
	unlink($file) if (-e $file);
	return 1;
	}
my $h = defined($cfg->{'cron_hour'}) && $cfg->{'cron_hour'} =~ /^\d+$/ && $cfg->{'cron_hour'} < 24
	? $cfg->{'cron_hour'} : 3;
my $m = defined($cfg->{'cron_min'}) && $cfg->{'cron_min'} =~ /^\d+$/ && $cfg->{'cron_min'} < 60
	? $cfg->{'cron_min'} : 17;
my $perl = $^X && -x $^X ? $^X : '/usr/bin/perl';
my $moddir = $AC_MODULE_DIR || '.';
return &ac_write_file($file,
	"# Let's Encrypt renewal by the Webmin module acme-cert\n".
	"SHELL=/bin/sh\nPATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin\n".
	"$m $h * * * root $perl $moddir/renew.pl >/dev/null 2>&1\n", 0644);
}

# ---------------------------------------------------------------------
# certbot (for the move away from it)
# ---------------------------------------------------------------------

sub ac_le_dir { return '/etc/letsencrypt'; }

sub ac_certbot_bin
{
foreach my $f ('/root/.local/bin/certbot', '/usr/local/bin/certbot', '/opt/pipx/bin/certbot',
	       '/snap/bin/certbot', '/usr/bin/certbot') {
	return $f if (-x $f);
	}
return &ac_which('certbot');
}

# certbot certificates: ({ name, names => [...], notafter, conf }, ...)
sub ac_certbot_certs
{
my @rv;
my $le = &ac_le_dir();
foreach my $conf (sort glob("$le/renewal/*.conf")) {
	my ($name) = $conf =~ /\/([^\/]+)\.conf$/;
	my $i = &ac_cert_info("$le/live/$name/cert.pem") || { 'names' => [] };
	push(@rv, { 'name' => $name, 'conf' => $conf, 'names' => $i->{'names'},
		    'notafter' => $i->{'notafter'} });
	}
return @rv;
}

# Configuration files below @roots that contain one of @needles
sub ac_files_containing
{
my ($roots, @needles) = @_;
my @rv;
my @todo = grep { -e $_ } @$roots;
my $n = 0;
while (@todo && $n < 5000) {
	my $f = shift(@todo);
	next if (-l $f && -d $f);
	if (-d $f) {
		opendir(my $dh, $f) or next;
		push(@todo, map { "$f/$_" } sort grep { !/^\.\.?$/ } readdir($dh));
		closedir($dh);
		next;
		}
	# copies and backups (smb.conf.save, *.bak, *.dpkg-old, ...) are not used
	next if ($f =~ /(\.(save|bak|orig|old|dpkg-\w+|rpmsave|rpmnew|ucf-\w+)|~)$/i);
	next if ($f =~ /\.acme-cert\.bak$/ || -l $f);
	next if (!-f $f || -s $f > 1048576);
	$n++;
	my $c = &ac_read_file($f);
	next if (!defined($c));
	push(@rv, $f) if (grep { index($c, $_) >= 0 } @needles);
	}
return @rv;
}

our @AC_REF_ROOTS = qw(/etc/apache2 /etc/httpd /etc/webmin/miniserv.conf
	/etc/postfix /etc/dovecot /etc/freeradius /etc/raddb /etc/haproxy /etc/lighttpd
	/etc/proftpd /etc/vsftpd.conf /etc/cockpit /etc/webmin/freeradius/config /etc/samba);

sub ac_nginx_dir { return '/etc/nginx'; }

# @files without the nginx sites that are not enabled: sites-available
# files count only if sites-enabled links to them
sub ac_nginx_enabled_only
{
my @files = @_;
my $nd = &ac_nginx_dir();
my %enabled;
foreach my $l (glob("$nd/sites-enabled/*")) {
	next if (!-l $l);
	my $t = readlink($l);
	$t = "$nd/sites-enabled/$t" if ($t !~ /^\//);
	1 while ($t =~ s/\/[^\/]+\/\.\.\//\//);
	$enabled{$t} = 1;
	}
return grep { !/^\Q$nd\E\/sites-available\// || $enabled{$_} } @files;
}

# Files that still refer to a certbot certificate
sub ac_certbot_refs
{
my ($name) = @_;
my $le = &ac_le_dir();
return &ac_nginx_enabled_only(&ac_files_containing([ &ac_nginx_dir(), @AC_REF_ROOTS ],
				"$le/live/$name/", "$le/archive/$name/"));
}

# nginx files that use the installed files of certificate $c
sub ac_nginx_uses
{
my ($cfg, $c) = @_;
return () if (!-d &ac_nginx_dir());
my $p = &ac_cert_paths($cfg, $c);
return &ac_files_containing([ &ac_nginx_dir() ], "$p->{'dir'}/");
}

# Points nginx files that use certbot certificate $name at the files of
# certificate $c: fullchain.pem, privkey.pem (-> key.pem), cert.pem and
# chain.pem. Every changed file is backed up in the module configuration;
# if "nginx -t" fails, all files are restored. nginx is reloaded.
# Returns (\@changed files, error).
sub ac_certbot_switch_nginx
{
my ($cfg, $name, $c, $cb) = @_;
my $le = &ac_le_dir();
my $p = &ac_cert_paths($cfg, $c);
my %map = ('fullchain.pem' => $p->{'fullchain'}, 'privkey.pem' => $p->{'key'},
	   'cert.pem' => $p->{'cert'}, 'chain.pem' => $p->{'chain'});
my @files = &ac_files_containing([ &ac_nginx_dir() ], "$le/live/$name/");
my (%old, @changed);
my $bdir = "$AC_CONFIG_DIR/backup";
foreach my $f (@files) {
	my $txt = &ac_read_file($f);
	my $new = $txt;
	$new =~ s/\Q$le\/live\/$name\/\E(fullchain|privkey|cert|chain)\.pem/$map{"$1.pem"}/g;
	next if ($new eq $txt);
	&ac_mkdir_p($bdir, 0700);
	(my $b = $f) =~ s/^\///; $b =~ s/\//_/g;
	&ac_write_file("$bdir/$b." . time(), $txt, 0600) || return ([], "cannot back up $f: $!");
	$old{$f} = $txt;
	my $mode = (stat($f))[2] & 07777;
	&ac_write_file($f, $new, $mode) || return ([], "cannot write $f: $!");
	push(@changed, $f);
	}
return ([], undef) if (!@changed);
my ($ok, $out) = &ac_nginx_test();
if (!$ok) {
	foreach my $f (keys %old) {
		&ac_write_file($f, $old{$f}, (stat($f))[2] & 07777);
		}
	return ([], "nginx -t failed, nothing changed:\n$out");
	}
($ok, $out) = &ac_nginx_reload($cb) if (&ac_nginx_active());
return (\@changed, $ok ? undef : $out);
}

1;
