#!/usr/bin/perl
# acme-cert-lib.pl
# Webmin side of the module: loads acme-core.pl and adds navigation,
# Webmin's own SSL/bind settings, package installation and helpers.

BEGIN { push(@INC, ".."); };
use WebminCore;
&init_config();
require './wm-buttons.pl';
require './acme-core.pl';

our (@AC_DNS, $ac_rpc_error, $ac_samba_restarted, %text, %config, %in, %gconfig, $module_name, $module_config_directory,
     $module_root_directory, $config_directory, $AC_CONFIG_DIR, $AC_MODULE_DIR);
$AC_CONFIG_DIR = $module_config_directory;
$AC_MODULE_DIR = $module_root_directory;

# Is there anything of certbot left to replace or remove? (cheap check,
# runs on every page: certificates, program, cron file)
sub ac_certbot_present
{
my @conf = glob(&ac_le_dir() . "/renewal/*.conf");
return &ac_certbot_bin() || -e '/etc/cron.d/certbot' || @conf ? 1 : 0;
}

sub ac_nav
{
my ($active) = @_;
my @items = (
	[ 'index',    'index.cgi',    $text{'nav_index'} ],
	[ 'profiles', 'profiles.cgi', $text{'nav_profiles'} ],
	($active eq 'certbot' || &ac_certbot_present()
		? ([ 'certbot', 'certbot.cgi', $text{'nav_certbot'} ]) : ()),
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
if (($c->{'challenge'} || '') eq 'dns' && $c->{'profile'}) {
	my $p = &ac_get_profile($c->{'profile'});
	return "DNS: " . ($p ? &html_escape($p->{'name'}) . " <small>(" . &html_escape(&ac_dns_label($p->{'dns'})) . ")</small>"
			   : &ac_bad(&html_escape($c->{'profile'})));
	}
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
# ---------------------------------------------------------------------
# Samba: certificate in smb.conf
# ---------------------------------------------------------------------

sub ac_samba_cert
{
my @s = grep { $_->{'samba'} } &ac_list_certs();
return $s[0];
}

# Points smb.conf at the certificate marked for Samba, or back at the
# previous files. Restarts Samba when smb.conf changed.
# Returns (changed, error).
sub ac_samba_sync
{
my ($cb) = @_;
return (0, undef) if (!&ac_samba_present(\%config));
my $c = &ac_samba_cert();
my $p = $c ? &ac_cert_paths(\%config, $c) : undef;
my $cur = &ac_samba_get_tls(\%config);
my ($changed, $err);
if ($p && -s $p->{'fullchain'} && -s $p->{'key'}) {
	return (0, undef) if (($cur->{'tlskeyfile'} || '') eq $p->{'key'} &&
			      ($cur->{'tlscertfile'} || '') eq $p->{'fullchain'} &&
			      ($cur->{'tlsenabled'} || 'yes') =~ /^(yes|true|1|on)$/i);
	if (!$config{'samba_saved'}) {
		$config{'samba_prev_keyfile'} = $cur->{'tlskeyfile'} || '';
		$config{'samba_prev_certfile'} = $cur->{'tlscertfile'} || '';
		$config{'samba_saved'} = 1;
		&ac_save_config();
		}
	&lock_file(&ac_samba_conf(\%config));
	($changed, $err) = &ac_samba_set(\%config, { 'tls enabled' => 'yes',
		'tls keyfile' => $p->{'key'}, 'tls certfile' => $p->{'fullchain'} });
	&unlock_file(&ac_samba_conf(\%config));
	}
elsif (!$c && $config{'samba_saved'}) {
	my $dd = $config{'deploy_dir'} || '/etc/ssl/acme-cert';
	if (($cur->{'tlskeyfile'} || '') =~ /^\Q$dd\E\//) {
		&lock_file(&ac_samba_conf(\%config));
		($changed, $err) = &ac_samba_set(\%config, {
			'tls keyfile' => $config{'samba_prev_keyfile'} ne '' ? $config{'samba_prev_keyfile'} : undef,
			'tls certfile' => $config{'samba_prev_certfile'} ne '' ? $config{'samba_prev_certfile'} : undef });
		&unlock_file(&ac_samba_conf(\%config));
		}
	if (!$err) {
		$config{'samba_saved'} = 0;
		&ac_save_config();
		}
	}
if ($changed) {
	my ($ok, $rerr) = &ac_samba_restart($cb);
	$ac_samba_restarted = 1;
	$err ||= $rerr if (!$ok);
	}
return ($changed, $err);
}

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
my ($sch, $serr) = &ac_samba_sync($cb);
push(@err, $serr) if ($serr);
return ($restart, @err);
}

# Warnings about other nginx sites with the names of the module's sites,
# each with a button to switch that site off
sub ac_conflicts_html
{
my (%names, @files);
foreach my $cf (&ac_nginx_conflicts(\%config)) {
	push(@files, $cf->[0]) if (!$names{$cf->[0]});
	push(@{$names{$cf->[0]}}, $cf->[1]);
	}
my $rv = '';
foreach my $f (@files) {
	$rv .= "<p>" . &ac_warn_html(&text('index_conflict',
		"<tt>" . &html_escape(join(", ", @{$names{$f}})) . "</tt>",
		"<tt>" . &html_escape($f) . "</tt>")) . "</p>\n" .
	       &ui_form_start("nginx_disable.cgi", "post") . &ui_hidden("file", $f) .
	       &ui_form_end([ [ "go", $text{'disable_button'} ] ]);
	}
return $rv;
}

# Error text if nginx runs with a configuration that no longer passes
# "nginx -t" (it would not start again)
sub ac_nginx_broken
{
return undef if (!&ac_nginx_bin() || !&ac_nginx_active());
my ($ok, $out) = &ac_nginx_test();
return $ok ? undef : $out;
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
# packages of the distribution: certbot and its plugins
my @pkgs;
if (&has_command('dpkg-query')) {
	my ($rc, $out) = &ac_run(undef, undef, undef, 'dpkg-query', '-W', '-f',
				 '${Package} ${Status}\n', 'certbot', 'python3-certbot*');
	@pkgs = ($out =~ /^(\S+) install ok installed$/mg);
	$s{'pkgtool'} = 'apt';
	}
elsif (&has_command('rpm')) {
	my ($rc, $out) = &ac_run(undef, undef, undef, 'rpm', '-qa', '--qf', '%{NAME}\n',
				 'certbot', 'python3-certbot*');
	@pkgs = grep { /^(certbot|python3-certbot\S*)$/ } split(/\n/, $out);
	$s{'pkgtool'} = &has_command('dnf') ? 'dnf' : 'yum';
	}
if (@pkgs) {
	$s{'pkgs'} = \@pkgs;
	$s{'pkg'} = join(' ', @pkgs);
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

# ---------------------------------------------------------------------
# DNS provider form (certificates and profiles)
# ---------------------------------------------------------------------

# (select html, credentials html) for hook $sel with stored credentials
# $cred. The fields of all providers are in the page; ac_dns_toggle()
# shows those of the selected provider.
sub ac_dns_inputs
{
my ($sel, $cred) = @_;
$sel ||= 'dns_kas';
my $known = &ac_dns_provider($sel) ? 1 : 0;
my @opts = map { [ $_->[0], $_->[1] ] } @AC_DNS;
push(@opts, [ 'other', $text{'edit_dns_other'} ]);
my $html = &ui_select("dns", $known ? $sel : 'other', \@opts, 1, 0, 0, 0,
		      "onchange='ac_dns_toggle()' id='dns_select'");
$html .= " <span id='dns_hook_other'>" . $text{'edit_dns_hook'} . " " .
	 &ui_textbox("dns_other", $known ? '' : $sel, 20) . "</span>";
my $credhtml = '';
foreach my $p (@AC_DNS) {
	$credhtml .= "<table class='ac_cred' id='cred_$p->[0]' style='display:none'>";
	foreach my $f (@{$p->[2]}) {
		my ($var, $secret) = @$f;
		my $val = $sel eq $p->[0] ? $cred->{$var} : '';
		my $field = $secret
			? &ui_password("cred_$p->[0]_$var", '', 40, 0, undef,
				       defined($val) && $val ne '' ? "placeholder='$text{'edit_stored'}'" : "")
			: &ui_textbox("cred_$p->[0]_$var", $val, 40);
		$credhtml .= "<tr><td><tt>$var</tt></td><td>$field</td></tr>";
		}
	$credhtml .= "</table>";
	}
my @othervars = $known ? () : sort keys %$cred;
$credhtml .= "<div id='cred_other' style='display:none'>" .
	&ui_textarea("cred_other", "", 4, 50) . "<br><small>$text{'edit_cred_other_desc'}" .
	(@othervars ? " " . &text('edit_cred_other_stored', "<tt>" . join(" ", @othervars) . "</tt>") : "") .
	"</small></div>";
$credhtml .= "<small>$text{'edit_cred_desc'}</small>";
return ($html, $credhtml);
}

sub ac_dns_script
{
return <<'EOF2';
<script type="text/javascript">
function ac_dns_toggle() {
	var sel = document.getElementById('dns_select');
	var p = sel ? sel.value : '';
	var t = document.getElementsByClassName('ac_cred');
	for (var i = 0; i < t.length; i++) { t[i].style.display = t[i].id == 'cred_' + p ? '' : 'none'; }
	var o = document.getElementById('cred_other');
	if (o) { o.style.display = p == 'other' ? '' : 'none'; }
	var h = document.getElementById('dns_hook_other');
	if (h) { h.style.display = p == 'other' ? '' : 'none'; }
	}
</script>
EOF2
}

# Reads provider and credentials from %in. Empty secret fields keep the
# stored value when the provider is unchanged. Returns (hook, \%cred);
# calls error() on invalid input.
sub ac_parse_dns_inputs
{
my ($oldhook, $oldcred) = @_;
my %cred;
my $hook = $in{'dns'};
my $prov = &ac_dns_provider($hook);
if (!$prov) {
	$hook = $in{'dns_other'};
	$hook =~ s/^\s+|\s+$//g;
	$hook = "dns_$hook" if ($hook ne '' && $hook !~ /^dns_/);
	$hook =~ /^dns_[a-z0-9_]+$/i || &error($text{'save_ehook'});
	}
my $same = ($oldhook || '') eq $hook;
if ($prov) {
	foreach my $f (@{$prov->[2]}) {
		my ($var, $secret) = @$f;
		my $v = $in{"cred_${hook}_$var"};
		$v =~ s/^\s+|\s+$//g;
		$v = $oldcred->{$var} if ($secret && $v eq '' && $same);
		$v =~ /[\r\n]/ && &error(&text('save_ecred', $var));
		$cred{$var} = $v if (defined($v) && $v ne '');
		}
	my @secret = grep { $_->[1] } @{$prov->[2]};
	$cred{$secret[0]->[0]} || &error(&text('save_enocred', $secret[0]->[0])) if (@secret);
	}
elsif ($in{'cred_other'} =~ /\S/) {
	foreach my $l (split(/\r?\n/, $in{'cred_other'})) {
		next if ($l !~ /\S/ || $l =~ /^\s*#/);
		$l =~ /^\s*(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*?)\s*$/ ||
			&error(&text('save_ecredline', &html_escape($l)));
		my ($k, $v) = ($1, $2);
		$v =~ s/^(["'])(.*)\1$/$2/;
		$cred{$k} = $v;
		}
	}
elsif ($same) {
	%cred = %$oldcred;
	}
return ($hook, \%cred);
}

# ---------------------------------------------------------------------
# Distribution of profiles to other Webmin servers (Webmin RPC)
# ---------------------------------------------------------------------

# Servers of the Webmin server index with a stored login
sub ac_dist_servers
{
return () if (!&foreign_check("servers"));
&foreign_require("servers", "servers-lib.pl");
return sort { lc($a->{'desc'} || $a->{'host'}) cmp lc($b->{'desc'} || $b->{'host'}) }
       grep { $_->{'user'} || $_->{'sameuser'} } &servers::list_servers();
}

sub ac_server_label
{
my ($s) = @_;
return $s->{'desc'} ? "$s->{'desc'} ($s->{'host'})" : $s->{'host'};
}

sub ac_rpc_error_handler
{
$ac_rpc_error = join('', @_);
return undef;
}

# Profiles created on this server, with credentials, for sending
sub ac_profiles_for_dist
{
return map { { 'id' => $_->{'id'}, 'name' => $_->{'name'}, 'dns' => $_->{'dns'},
	       'cred' => &ac_get_profile_cred($_->{'id'}) } }
       grep { !$_->{'central'} } &ac_list_profiles();
}

# Sends all local profiles to the given servers. Returns
# ({ host, ok, msg }, ...) and remembers the result per host.
sub ac_distribute
{
my @servers = @_;
my @list = &ac_profiles_for_dist();
my $from = &get_system_hostname();
my @rv;
foreach my $s (@servers) {
	my %r = ('host' => $s->{'host'}, 'label' => &ac_server_label($s));
	$ac_rpc_error = undef;
	&remote_error_setup(\&ac_rpc_error_handler);
	my $has = &remote_foreign_check($s, "acme-cert");
	if ($ac_rpc_error) {
		$r{'msg'} = $ac_rpc_error;
		}
	elsif (!$has) {
		$r{'msg'} = $text{'dist_nomodule'};
		}
	else {
		&remote_foreign_require($s, "acme-cert", "acme-cert-lib.pl");
		my $res = $ac_rpc_error ? undef
			: &remote_foreign_call($s, "acme-cert", "ac_import_profiles", \@list, $from);
		if ($ac_rpc_error) { $r{'msg'} = $ac_rpc_error; }
		elsif (ref($res) ne 'HASH') { $r{'msg'} = $text{'dist_oldmodule'}; }
		else {
			$r{'ok'} = 1;
			$r{'msg'} = &text('dist_done', $res->{'imported'}, $res->{'removed'}) .
				(@{$res->{'kept'} || []} ? " " . &text('dist_kept', join(", ", @{$res->{'kept'}})) : "");
			}
		}
	&remote_error_setup(undef);
	push(@rv, \%r);
	}
my %st;
&read_file("$module_config_directory/dist.status", \%st);
foreach my $r (@rv) {
	my $m = $r->{'msg'}; $m =~ s/[\r\n]+/ /g;
	$st{$r->{'host'}} = join("\t", time(), $r->{'ok'} ? 1 : 0, $m);
	}
&write_file("$module_config_directory/dist.status", \%st);
return @rv;
}

# Servers selected for distribution
sub ac_dist_selected
{
my %want = map { $_ => 1 } split(/\s+/, $config{'dist_servers'} || '');
return grep { $want{$_->{'host'}} } &ac_dist_servers();
}
