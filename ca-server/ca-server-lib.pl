#!/usr/bin/perl
# ca-server-lib.pl
# Webmin side of the CA module: loads the shared core and adds UI helpers
# and control of the services (SCEP, automatic enrollment).

BEGIN { push(@INC, ".."); };
use WebminCore;
&init_config();
require './wm-buttons.pl';
require './ca-core.pl';
require './ca-enroll.pl';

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
	[ 'enroll',  'enroll.cgi',       $text{'nav_enroll'} ],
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
# Services (systemd): SCEP and automatic enrollment
# ---------------------------------------------------------------------

sub scep_service { return 'webmin-ca-scep'; }
sub enroll_service { return 'webmin-ca-enroll'; }

our %SERVICES = (
	&scep_service() => { 'desc' => 'Webmin CA - SCEP service', 'prog' => 'scep-server.pl' },
	&enroll_service() => { 'desc' => 'Webmin CA - automatic enrollment (CEP/CES)',
			       'prog' => 'enroll-server.pl',
			       'extra' => "RestartSec=10\nPrivateTmp=true\nProtectHome=true\nNoNewPrivileges=true\n" },
	);

sub service_unit_file { return "/etc/systemd/system/$_[0].service"; }
sub service_installed { return -r &service_unit_file($_[0]) ? 1 : 0; }

sub service_active
{
my ($service) = @_;
my $out = &backquote_command("systemctl is-active $service 2>/dev/null");
return $out =~ /^active/ ? 1 : 0;
}

sub service_install
{
my ($service) = @_;
my $s = $SERVICES{$service} || return "unknown service";
my $perl = &has_command("perl") || "/usr/bin/perl";
my $unit = "[Unit]\n" .
	   "Description=$s->{'desc'}\n" .
	   "After=network-online.target\n" .
	   "Wants=network-online.target\n\n" .
	   "[Service]\n" .
	   "Environment=CA_SERVER_CONFIG=$module_config_directory/config\n" .
	   "ExecStart=$perl $module_root_directory/$s->{'prog'}\n" .
	   "Restart=on-failure\n" . ($s->{'extra'} || '') . "\n" .
	   "[Install]\n" .
	   "WantedBy=multi-user.target\n";
&open_lock_tempfile(my $fh, ">" . &service_unit_file($service));
&print_tempfile($fh, $unit);
&close_tempfile($fh);
my $out = &backquote_logged("systemctl daemon-reload && systemctl enable $service && " .
			    "systemctl restart $service 2>&1");
return $? ? $out : undef;
}

sub service_action
{
my ($service, $action) = @_;
return "invalid action" if ($action !~ /^(start|stop|restart)$/ || !$SERVICES{$service});
my $out = &backquote_logged("systemctl $action $service 2>&1");
return $? ? $out : undef;
}

sub service_remove
{
my ($service) = @_;
&backquote_logged("systemctl disable --now $service 2>&1");
&unlink_logged(&service_unit_file($service));
&backquote_logged("systemctl daemon-reload 2>&1");
}

sub scep_service_installed { return &service_installed(&scep_service()); }
sub scep_service_active { return &service_active(&scep_service()); }
sub scep_install_service { return &service_install(&scep_service()); }
sub scep_service_action { return &service_action(&scep_service(), $_[0]); }
sub scep_remove_service { return &service_remove(&scep_service()); }

# ---------------------------------------------------------------------
# Automatic enrollment
# ---------------------------------------------------------------------

# Commands and Perl modules the service needs beyond those of the CA
sub enroll_missing_software
{
my @m;
foreach my $c ('kinit', 'klist', 'ldapsearch') {
	push(@m, $c) if (!&has_command($c));
	}
foreach my $m ('GSSAPI', 'IO::Socket::SSL', 'IO::Socket::IP') {
	(my $f = "$m.pm") =~ s/::/\//g;
	push(@m, "Perl $m") if (!grep { !ref($_) && -r "$_/$f" } @INC);
	}
push(@m, "SASL GSSAPI") if (!glob("/usr/lib/*/sasl2/libgssapiv2.so* /usr/lib*/sasl2/libgssapiv2.so*"));
return @m;
}

# Form with the buttons to install, start, stop or remove a service
sub service_buttons
{
my ($inst, $active) = @_;
return !$inst ? [ [ "install", $text{'scep_install'} ] ] :
	[ $active ? ([ "restart", $text{'scep_restart'} ], [ "stop", $text{'scep_stop'} ])
		  : ([ "start", $text{'scep_start'} ]),
	  [ "remove", $text{'scep_remove'} ] ];
}

sub service_status
{
my ($inst, $active) = @_;
return !$inst ? $text{'scep_notinstalled'} :
	$active ? "<font color=green>" . $text{'scep_running'} . "</font>" :
		  "<font color=red>" . $text{'scep_stopped'} . "</font>";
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
