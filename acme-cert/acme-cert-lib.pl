#!/usr/bin/perl
# acme-cert-lib.pl
# Webmin side of the module: loads acme-core.pl and adds navigation,
# Webmin's own SSL/bind settings, package installation and helpers.

BEGIN { push(@INC, ".."); };
use WebminCore;
&init_config();
require './wm-buttons.pl';
require './acme-core.pl';

our (%text, %config, %in, %gconfig, $module_name, $module_config_directory,
     $module_root_directory, $config_directory, $AC_CONFIG_DIR, $AC_MODULE_DIR);
$AC_CONFIG_DIR = $module_config_directory;
$AC_MODULE_DIR = $module_root_directory;

sub ac_nav
{
my ($active) = @_;
my @items = (
	[ 'index',    'index.cgi',    $text{'nav_index'} ],
	[ 'certbot',  'certbot.cgi',  $text{'nav_certbot'} ],
	[ 'log',      'log.cgi',      $text{'nav_log'} ],
	[ 'settings', 'settings.cgi', $text{'nav_settings'} ],
	);
print "<p>", join(" | ", map {
	$_->[0] eq $active ? "<b>$_->[2]</b>" : "<a href='$_->[1]'>$_->[2]</a>"
	} @items), "</p><hr>\n";
}

# Confirmation page: shows $msg with one button that posts the same form
# again with confirm=1. Returns only when the action is confirmed.
sub ac_confirm
{
my ($cgi, $title, $msg, $button, $hidden) = @_;
return if ($in{'confirm'});
&ui_print_header(undef, $title, "");
print "<p>", $msg, "</p>\n";
print &ui_form_start($cgi, "post");
foreach my $k (sort keys %$hidden) {
	print &ui_hidden($k, $hidden->{$k});
	}
print &ui_hidden("confirm", 1);
print &ui_form_end([ [ "go", $button ] ]);
&ui_print_footer("index.cgi", $text{'index_return'});
exit;
}

sub ac_ok  { return "<font color=green>$_[0]</font>"; }
sub ac_bad { return "<font color=red>$_[0]</font>"; }
sub ac_warn_html { return "<font color=#c07000>$_[0]</font>"; }

sub ac_save_config
{
&lock_file("$module_config_directory/config");
&save_module_config();
&unlock_file("$module_config_directory/config");
}

# Starts a page that shows command output while it runs. Returns the
# callback for ac_run.
sub ac_stream_start
{
my ($title) = @_;
$| = 1;
&ui_print_unbuffered_header(undef, $title, "");
print "<pre style='white-space:pre-wrap'>";
return sub { print &html_escape($_[0]); };
}

sub ac_stream_end { print "</pre>\n"; }

sub ac_date
{
my ($t) = @_;
return '' if (!$t);
my @l = localtime($t);
return sprintf("%02d.%02d.%04d", $l[3], $l[4]+1, $l[5]+1900);
}

sub ac_datetime
{
my ($t) = @_;
return '' if (!$t);
my @l = localtime($t);
return sprintf("%02d.%02d.%04d %02d:%02d", $l[3], $l[4]+1, $l[5]+1900, $l[2], $l[1]);
}

# Challenge of a certificate as text for the list
sub ac_challenge_text
{
my ($c) = @_;
if (($c->{'challenge'} || '') eq 'dns') {
	return "DNS: " . &html_escape(&ac_dns_label($c->{'dns'} || ''));
	}
return "HTTP: " . $text{'http_mode_' . ($c->{'http_mode'} || 'nginx')};
}

# ---------------------------------------------------------------------
# Missing programs
# ---------------------------------------------------------------------

sub ac_needed_packages
{
my @rv;
push(@rv, 'curl') if (!&has_command('curl') && !&has_command('wget'));
push(@rv, 'openssl') if (!&has_command('openssl'));
push(@rv, 'tar') if (!&has_command('tar'));
my @certs = &ac_list_certs();
push(@rv, 'socat') if (!&has_command('socat') &&
	grep { ($_->{'challenge'} || '') ne 'dns' && ($_->{'http_mode'} || '') eq 'standalone' } @certs);
push(@rv, 'nginx') if (!&ac_nginx_bin() && &ac_nginx_needed(\%config));
return @rv;
}

sub ac_can_install_packages
{
return 0 if (!&foreign_check('software'));
&foreign_require('software', 'software-lib.pl');
return defined(&software::update_system_install) && $software::update_system ? 1 : 0;
}

# Installs packages through Webmin's "Software Packages" module (prints
# its progress). Returns 1 if the package system was available.
sub ac_install_packages
{
my @pkgs = @_;
return 0 if (!@pkgs || !&ac_can_install_packages());
&software::update_system_install(join(" ", @pkgs));
return 1;
}

# ---------------------------------------------------------------------
# Webmin: certificate, bind address and trusted referers
# ---------------------------------------------------------------------

sub ac_webmin_cert
{
my @w = grep { $_->{'webmin'} } &ac_list_certs();
return $w[0];
}

# Points miniserv at the certificate marked for Webmin, or back at the
# certificate Webmin used before. Returns 1 if miniserv.conf changed.
sub ac_webmin_sync_cert
{
my %m;
&get_miniserv_config(\%m);
my $c = &ac_webmin_cert();
my $p = $c ? &ac_cert_paths(\%config, $c) : undef;
my $changed = 0;
if ($p && -s $p->{'cert'} && -s $p->{'key'}) {
	return 0 if (($m{'keyfile'} || '') eq $p->{'key'} && ($m{'certfile'} || '') eq $p->{'cert'} &&
		     ($m{'extracas'} || '') eq $p->{'chain'});
	if (!$config{'webmin_saved'}) {
		$config{'webmin_prev_keyfile'} = $m{'keyfile'} || '';
		$config{'webmin_prev_certfile'} = $m{'certfile'} || '';
		$config{'webmin_prev_extracas'} = $m{'extracas'} || '';
		$config{'webmin_saved'} = 1;
		&ac_save_config();
		}
	$m{'keyfile'} = $p->{'key'};
	$m{'certfile'} = $p->{'cert'};
	$m{'extracas'} = $p->{'chain'};
	$changed = 1;
	}
elsif (!$c && $config{'webmin_saved'}) {
	my $dd = $config{'deploy_dir'} || '/etc/ssl/acme-cert';
	if (($m{'keyfile'} || '') =~ /^\Q$dd\E\//) {
		foreach my $k ('keyfile', 'certfile', 'extracas') {
			if ($config{"webmin_prev_$k"} ne '') { $m{$k} = $config{"webmin_prev_$k"}; }
			else { delete($m{$k}); }
			}
		$changed = 1;
		}
	$config{'webmin_saved'} = 0;
	&ac_save_config();
	}
if ($changed) {
	&lock_file($ENV{'MINISERV_CONFIG'} || "$config_directory/miniserv.conf");
	&put_miniserv_config(\%m);
	&unlock_file($ENV{'MINISERV_CONFIG'} || "$config_directory/miniserv.conf");
	}
return $changed;
}

# Is Webmin reachable through nginx on 443 (a condition for binding
# Webmin to localhost only)?
sub ac_nginx_ready
{
return 0 if (!&ac_nginx_active());
foreach my $c (grep { $_->{'nginx'} } &ac_list_certs()) {
	my $p = &ac_cert_paths(\%config, $c);
	return 1 if (-s $p->{'fullchain'} && -s $p->{'key'});
	}
return 0;
}

sub ac_webmin_local_only
{
my %m;
&get_miniserv_config(\%m);
return ($m{'bind'} || '') eq '127.0.0.1' ? 1 : 0;
}

# Binds Webmin to 127.0.0.1 (only if nginx is ready) or back to the
# previous address. Returns 1 if miniserv.conf changed.
sub ac_webmin_sync_bind
{
my %m;
&get_miniserv_config(\%m);
my $want_local = ($config{'webmin_bind'} || 'all') eq 'local' && &ac_nginx_ready();
my $is_local = ($m{'bind'} || '') eq '127.0.0.1';
return 0 if ($want_local == $is_local);
if ($want_local) {
	$config{'webmin_prev_bind'} = defined($m{'bind'}) ? $m{'bind'} : '';
	$config{'webmin_prev_sockets'} = defined($m{'sockets'}) ? $m{'sockets'} : '';
	&ac_save_config();
	$m{'bind'} = '127.0.0.1';
	delete($m{'sockets'});
	}
else {
	my $prev = $config{'webmin_prev_bind'} || '';
	if ($prev ne '' && $prev ne '127.0.0.1') { $m{'bind'} = $prev; }
	else { delete($m{'bind'}); }
	$m{'sockets'} = $config{'webmin_prev_sockets'} if ($config{'webmin_prev_sockets'});
	}
&lock_file($ENV{'MINISERV_CONFIG'} || "$config_directory/miniserv.conf");
&put_miniserv_config(\%m);
&unlock_file($ENV{'MINISERV_CONFIG'} || "$config_directory/miniserv.conf");
return 1;
}

# Adds the nginx host names to Webmin's trusted referers (and removes the
# ones this module added earlier but no longer serves).
sub ac_webmin_sync_referers
{
my %want;
foreach my $c (grep { $_->{'nginx'} } &ac_list_certs()) {
	$want{lc($_)} = 1 foreach (grep { !/\*/ } &ac_domains($c));
	}
my %added = map { $_ => 1 } split(/\s+/, $config{'referers_added'} || '');
my $file = "$config_directory/config";
&lock_file($file);
my %gc;
&read_file($file, \%gc);
my @cur = split(/\s+/, $gc{'referers'} || '');
my %cur = map { lc($_) => 1 } @cur;
my @new = grep { $want{lc($_)} || !$added{lc($_)} } @cur;
my @add = grep { !$cur{$_} } sort keys %want;
push(@new, @add);
my %nowadded = map { $_ => 1 } (grep { $want{$_} } keys %added), @add;
if (join(" ", @new) ne join(" ", @cur)) {
	$gc{'referers'} = join(" ", @new);
	&write_file($file, \%gc);
	}
&unlock_file($file);
my $na = join(" ", sort keys %nowadded);
if ($na ne ($config{'referers_added'} || '')) {
	$config{'referers_added'} = $na;
	&ac_save_config();
	}
}

# Brings nginx, Webmin and cron in line with the certificate list.
# Returns (need Webmin restart, list of errors).
sub ac_sync_all
{
my ($cb) = @_;
my @err;
# without nginx (yet): it is installed when a certificate is issued
if (&ac_nginx_bin()) {
	my ($ok, $e) = &ac_nginx_apply(\%config, $cb);
	push(@err, $e) if (!$ok);
	}
my $restart = &ac_webmin_sync_cert();
$restart = 1 if (&ac_webmin_sync_bind());
&ac_webmin_sync_referers();
&ac_write_cron(\%config);
return ($restart, @err);
}

# Restarts Webmin after the current page has been sent
sub ac_restart_webmin_later
{
&restart_miniserv(1);
}

1;

# ---------------------------------------------------------------------
# certbot
# ---------------------------------------------------------------------

sub ac_pipx_bin
{
foreach my $f ('/root/.local/bin/pipx', '/usr/local/bin/pipx') { return $f if (-x $f); }
return &ac_which('pipx');
}

# How certbot is installed and started
sub ac_certbot_status
{
my %s;
$s{'bin'} = &ac_certbot_bin();
if (my $pipx = &ac_pipx_bin()) {
	my ($rc, $out) = &ac_run(undef, undef, undef, $pipx, 'list', '--short');
	# certbot itself or its plugins (e.g. kasserver for All-Inkl)
	my @p = $rc == 0 ? ($out =~ /^(certbot\S*|kasserver)\s/mg) : ();
	if (@p) { $s{'pipx'} = $pipx; $s{'pipx_pkgs'} = \@p; }
	}
if (&has_command('dpkg-query')) {
	my ($rc, $out) = &ac_run(undef, undef, undef, 'dpkg-query', '-W', '-f', '${Status}', 'certbot');
	$s{'pkg'} = 'certbot' if ($out =~ /install ok installed/);
	}
elsif (&has_command('rpm')) {
	my ($rc) = &ac_run(undef, undef, undef, 'rpm', '-q', 'certbot');
	$s{'pkg'} = 'certbot' if ($rc == 0);
	}
$s{'snap'} = 1 if (-e '/snap/bin/certbot');
if (&ac_has_systemd()) {
	foreach my $t ('certbot.timer', 'snap.certbot.renew.timer') {
		my ($rc) = &ac_run(undef, undef, undef, 'systemctl', 'is-enabled', '--quiet', $t);
		push(@{$s{'timers'}}, $t) if ($rc == 0);
		}
	}
$s{'crond'} = '/etc/cron.d/certbot' if (-e '/etc/cron.d/certbot');
my ($rc, $out) = &ac_run(undef, undef, undef, 'crontab', '-l', '-u', 'root');
$s{'cronlines'} = [ grep { /certbot/ && !/^\s*#/ } split(/\n/, $out) ] if ($rc == 0);
return \%s;
}

# Our issued certificate names, to see which certbot certificates are
# replaced
sub ac_covered_by
{
my (@names) = @_;
return undef if (!@names);
foreach my $c (grep { $_->{'issued_key'} && !$_->{'staging'} } &ac_list_certs()) {
	my @ours = &ac_domains($c);
	my $all = 1;
	foreach my $n (@names) {
		$all = 0 if (!grep { &ac_name_covers($_, $n) } @ours);
		}
	return $c if ($all);
	}
return undef;
}
