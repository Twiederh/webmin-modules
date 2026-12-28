#!/usr/bin/perl
# pocketid-saml-lib.pl
# Webmin side of the module: loads the shared core and adds navigation,
# form helpers and control of the bridge service.

BEGIN { push(@INC, ".."); };
use WebminCore;
&init_config();
require './wm-buttons.pl';
require './saml-core.pl';

our (%text, %config, %in, $module_name, $module_root_directory,
     $module_config_directory, $remote_user, $SC_CONFIG_DIR);
$SC_CONFIG_DIR = $module_config_directory;

sub ps_nav
{
my ($active) = @_;
my @items = (
	[ 'index',    'index.cgi',    $text{'nav_index'} ],
	[ 'sps',      'sps.cgi',      $text{'nav_sps'} ],
	[ 'client',   'client.cgi',   $text{'nav_client'} ],
	[ 'cert',     'cert.cgi',     $text{'nav_cert'} ],
	[ 'service',  'service.cgi',  $text{'nav_service'} ],
	[ 'settings', 'settings.cgi', $text{'nav_settings'} ],
	);
print "<p>", join(" | ", map {
	$_->[0] eq $active ? "<b>$_->[2]</b>" : "<a href='$_->[1]'>$_->[2]</a>"
	} @items), "</p><hr>\n";
}

# Confirmation page in the style of the other modules: shows $msg with a
# single button that posts the same form again with confirm=1. Returns
# only when the action is already confirmed.
sub ps_confirm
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

sub ps_ok  { return "<font color=green>$_[0]</font>"; }
sub ps_bad { return "<font color=red>$_[0]</font>"; }

# Writes %config and tells a running bridge (it re-reads per request anyway)
sub ps_save_config
{
&lock_file("$module_config_directory/config");
&save_module_config();
&unlock_file("$module_config_directory/config");
chmod(0600, "$module_config_directory/config");
}

sub ps_url_row
{
my ($label, $url) = @_;
return &ui_table_row($label, "<tt>" . &html_escape($url) . "</tt>");
}

# ---------------------------------------------------------------------
# Bridge service (systemd)
# ---------------------------------------------------------------------

sub ps_service { return 'webmin-pocketid-saml'; }
sub ps_unit_file { return "/etc/systemd/system/" . &ps_service() . ".service"; }
sub ps_service_installed { return -r &ps_unit_file() ? 1 : 0; }

sub ps_service_active
{
my $out = &backquote_command("systemctl is-active " . &ps_service() . " 2>/dev/null");
return $out =~ /^active/ ? 1 : 0;
}

sub ps_install_service
{
my $perl = &has_command("perl") || "/usr/bin/perl";
my $unit = "[Unit]\n" .
	   "Description=Webmin Pocket ID SAML bridge\n" .
	   "After=network-online.target\n" .
	   "Wants=network-online.target\n\n" .
	   "[Service]\n" .
	   "Environment=POCKETID_SAML_CONFIG=$module_config_directory/config\n" .
	   "ExecStart=$perl $module_root_directory/saml-bridge.pl\n" .
	   "ExecReload=/bin/kill -HUP \$MAINPID\n" .
	   "Restart=on-failure\n" .
	   "RestartSec=5\n" .
	   "PrivateTmp=true\n" .
	   "ProtectSystem=full\n" .
	   # /etc is read-only with ProtectSystem=full; login state and log are here
	   "ReadWritePaths=$module_config_directory\n" .
	   "ProtectHome=true\n" .
	   "NoNewPrivileges=true\n\n" .
	   "[Install]\n" .
	   "WantedBy=multi-user.target\n";
&open_lock_tempfile(my $fh, ">" . &ps_unit_file());
&print_tempfile($fh, $unit);
&close_tempfile($fh);
my $out = &backquote_logged("systemctl daemon-reload && systemctl enable " .
			    &ps_service() . " 2>&1 && systemctl restart " .
			    &ps_service() . " 2>&1");
return $? ? $out : undef;
}

sub ps_service_action
{
my ($action) = @_;
return "invalid action" if ($action !~ /^(start|stop|restart)$/);
my $out = &backquote_logged("systemctl $action " . &ps_service() . " 2>&1");
return $? ? $out : undef;
}

sub ps_remove_service
{
&backquote_logged("systemctl disable --now " . &ps_service() . " 2>&1");
&unlink_logged(&ps_unit_file());
&backquote_logged("systemctl daemon-reload 2>&1");
}

sub ps_service_log
{
my $out = &backquote_command("journalctl -u " . &ps_service() . " -n 30 --no-pager 2>&1");
return $out;
}

# Health check of the bridge over the local port
sub ps_service_probe
{
my $port = $config{'listen_port'} || 8443;
my $scheme = $config{'tls_cert'} && $config{'tls_key'} ? 'https' : 'http';
local $config{'pocketid_insecure'} = 1;
my ($code, $body) = &sc_http('GET', "$scheme://127.0.0.1:$port/healthz");
return $code == 200 ? undef : "HTTP $code " . substr($body // '', 0, 200);
}

sub ps_nameid_options
{
return [ map { [ $_, $text{"nameid_$_"} ] } qw(transient unspecified email persistent) ];
}

sub ps_sign_options
{
return [ map { [ $_, $text{"sign_$_"} ] } qw(assertion response both) ];
}

sub ps_uid_options
{
return [ map { [ $_, $text{"uid_$_"} ] } qw(preferred_username email email_local sub) ];
}

1;
