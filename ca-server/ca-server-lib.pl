#!/usr/bin/perl
# ca-server-lib.pl
# Webmin side of the CA module: loads the shared core and adds UI helpers
# and control of the SCEP service.

BEGIN { push(@INC, ".."); };
use WebminCore;
&init_config();
require './wm-buttons.pl';
require './ca-core.pl';

our (%text, %config, %in, $module_name, $module_root_directory,
     $module_config_directory, $remote_user);

sub ca_fmt_time
{
my ($t) = @_;
return $t ? POSIX::strftime("%d.%m.%Y %H:%M", localtime($t)) : '';
}

sub ca_require
{
if (!&ca_exists()) {
	&redirect("setup_form.cgi");
	exit;
	}
}

# Navigation like the folders of the Microsoft CA console
sub ca_nav
{
my ($active) = @_;
my @items = (
	[ 'issued',    'index.cgi?mode=issued',  $text{'nav_issued'} ],
	[ 'revoked',   'index.cgi?mode=revoked', $text{'nav_revoked'} ],
	[ 'pending',   'index.cgi?mode=pending', $text{'nav_pending'} ],
	[ 'failed',    'index.cgi?mode=failed',  $text{'nav_failed'} ],
	[ 'templates', 'templates.cgi',          $text{'nav_templates'} ],
	);
my @actions = (
	[ 'request', 'request_form.cgi', $text{'nav_request'} ],
	[ 'ca',      'ca.cgi',           $text{'nav_ca'} ],
	[ 'scep',    'scep.cgi',         $text{'nav_scep'} ],
	);
my $fmt = sub {
	my ($i) = @_;
	return $i->[0] eq $active ? "<b>" . $i->[2] . "</b>"
				  : "<a href='$i->[1]'>" . $i->[2] . "</a>";
	};
print "<p>", join(" | ", map { $fmt->($_) } @items), "<br>",
      join(" | ", map { $fmt->($_) } @actions), "</p><hr>\n";
}

sub ca_template_name
{
my ($id) = @_;
my $t = &ca_get_template($id);
return $t ? $t->{'name'} : $id;
}

sub ca_reason_name
{
my ($r) = @_;
return $text{"reason_$r"} || $r;
}

# Microsoft-style download box: encoding + certificate / chain
sub ca_download_box
{
my ($what, $serial) = @_;
print &ui_form_start("download.cgi", "get");
print &ui_hidden("what", $what);
print &ui_hidden("serial", $serial) if ($serial);
print &ui_table_start($text{'dl_title'}, undef, 2);
print &ui_table_row($text{'dl_encoding'},
	&ui_radio("enc", "b64", [ [ "b64", $text{'dl_b64'} ], [ "der", $text{'dl_der'} ] ]));
print &ui_table_end();
my @b = ([ "cert", $what eq 'ca' ? $text{'dl_cacert'} : $text{'dl_cert'} ],
	 [ "chain", $text{'dl_chain'} ]);
push(@b, [ "chain_pem", $text{'dl_chain_pem'} ]) if ($what eq 'cert');
print &ui_form_end(\@b);
}

# ---------------------------------------------------------------------
# SCEP service (systemd)
# ---------------------------------------------------------------------

sub scep_service { return 'webmin-ca-scep'; }
sub scep_unit_file { return "/etc/systemd/system/" . &scep_service() . ".service"; }
sub scep_service_installed { return -r &scep_unit_file() ? 1 : 0; }

sub scep_service_active
{
my $out = &backquote_command("systemctl is-active " . &scep_service() . " 2>/dev/null");
return $out =~ /^active/ ? 1 : 0;
}

sub scep_install_service
{
my $perl = &has_command("perl") || "/usr/bin/perl";
my $unit = "[Unit]\n" .
	   "Description=Webmin CA - SCEP service\n" .
	   "After=network-online.target\n\n" .
	   "[Service]\n" .
	   "Environment=CA_SERVER_CONFIG=$module_config_directory/config\n" .
	   "ExecStart=$perl $module_root_directory/scep-server.pl\n" .
	   "Restart=on-failure\n\n" .
	   "[Install]\n" .
	   "WantedBy=multi-user.target\n";
&open_lock_tempfile(my $fh, ">" . &scep_unit_file());
&print_tempfile($fh, $unit);
&close_tempfile($fh);
my $out = &backquote_logged("systemctl daemon-reload && systemctl enable " .
			    &scep_service() . " && systemctl restart " .
			    &scep_service() . " 2>&1");
return $? ? $out : undef;
}

sub scep_service_action
{
my ($action) = @_;
return "invalid action" if ($action !~ /^(start|stop|restart)$/);
my $out = &backquote_logged("systemctl $action " . &scep_service() . " 2>&1");
return $? ? $out : undef;
}

sub scep_remove_service
{
&backquote_logged("systemctl disable --now " . &scep_service() . " 2>&1");
&unlink_logged(&scep_unit_file());
&backquote_logged("systemctl daemon-reload 2>&1");
}

sub scep_urls
{
my $base = $config{'base_url'};
if (!$base) {
	my $host = &get_system_hostname();
	my $port = $config{'scep_port'} || 8080;
	$base = "http://$host" . ($port == 80 ? "" : ":$port");
	}
$base =~ s/\/+$//;
return ("$base/certsrv/mscep/mscep.dll", "$base/cgi-bin/pkiclient.exe", $base);
}

1;
