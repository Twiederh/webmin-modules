# freeradius-lib.pl
# Gemeinsame Funktionen fuer das Webmin-Modul zur Verwaltung von FreeRADIUS 3.x
# (Clients, VLAN-Zuweisung nach AD-Gruppen, AD-Anbindung, EAP, Tests, Logs)

BEGIN { push(@INC, ".."); };
use strict;
use warnings;
no warnings 'redefine';
no warnings 'uninitialized';
use WebminCore;
&init_config();
require './wm-buttons.pl';
our (%text, %config, %gconfig, $module_name, $module_config_directory,
     $module_root_directory);

our $GEN_MARKER = "Automatisch erzeugt vom Webmin-Modul '$module_name' - ".
		  "Aenderungen bitte nur ueber Webmin vornehmen!";
our $POLICY_NAME = "webmin_vlan";
our $LDAP_INSTANCE = "ldap_ad";
our $EXEC_INSTANCE = "webmin_exec";

#############################################################################
# Allgemeines
#############################################################################

# raddb_file(relative-path)
# Liefert den vollstaendigen Pfad einer Datei im raddb-Verzeichnis
sub raddb_file
{
my ($f) = @_;
return $config{'raddb'}."/".$f;
}

# check_freeradius()
# Gibt undef zurueck, wenn FreeRADIUS gefunden wurde, sonst eine Fehlermeldung
sub check_freeradius
{
-d $config{'raddb'} ||
	return &text('check_eraddb', "<tt>".&html_escape($config{'raddb'})."</tt>");
-r &raddb_file("radiusd.conf") ||
	return &text('check_econf', "<tt>".&html_escape(&raddb_file("radiusd.conf"))."</tt>");
&has_command($config{'radiusd'}) ||
	return &text('check_ebin', "<tt>".&html_escape($config{'radiusd'})."</tt>");
return undef;
}

# get_freeradius_version()
sub get_freeradius_version
{
my $out = &backquote_command(quotemeta($config{'radiusd'})." -v 2>&1 </dev/null", 1);
return $out =~ /FreeRADIUS\s+Version\s+([\d.]+)/i ? $1 : undef;
}

#############################################################################
# Dienst
#############################################################################

# is_freeradius_running()
sub is_freeradius_running
{
if (&has_command("systemctl")) {
	my $out = &backquote_command("systemctl is-active ".
				     quotemeta($config{'service'})." 2>/dev/null", 1);
	return $out =~ /^active/ ? 1 : 0;
	}
my $bin = $config{'radiusd'};
$bin =~ s/^.*\///;
my @pids = &find_byname($bin);
return @pids ? 1 : 0;
}

# service_action(start|stop|restart)
# Gibt undef bei Erfolg oder die Fehlerausgabe zurueck
sub service_action
{
my ($act) = @_;
$act =~ /^(start|stop|restart)$/ || return "invalid action";
my $cmd = &has_command("systemctl") ?
	"systemctl $act ".quotemeta($config{'service'}) :
	"service ".quotemeta($config{'service'})." $act";
my $out = &backquote_logged("$cmd 2>&1 </dev/null");
return $? ? ($out || "exit code ".($? >> 8)) : undef;
}

# test_config()
# Prueft die Konfiguration mit "radiusd -XC". Gibt (ok, ausgabe) zurueck.
sub test_config
{
my $out = &backquote_command(quotemeta($config{'radiusd'})." -XC -d ".
			     quotemeta($config{'raddb'})." 2>&1 </dev/null");
my $ok = ($? == 0 && $out =~ /Configuration appears to be OK/i) ? 1 : 0;
return ($ok, $out);
}

# config_error_excerpt(output)
# Liefert die relevanten Fehlerzeilen aus der Ausgabe von radiusd -XC
sub config_error_excerpt
{
my ($out) = @_;
my @lines = grep { /\S/ } split(/\r?\n/, $out);
# Die Fehlermeldungen stehen am Ende und sind - anders als die Debug-Ausgabe
# der gelesenen Konfiguration - nicht eingerueckt
my @err;
for(my $i=$#lines; $i>=0; $i--) {
	last if ($lines[$i] =~ /^\s/ && @err);
	unshift(@err, $lines[$i]) if ($lines[$i] !~ /^\s/);
	last if (@err >= 30);
	}
@err = @lines > 15 ? @lines[-15 .. -1] : @lines if (!@err);
return join("\n", @err);
}

# backup_files(path, ...)
# Merkt sich den Zustand (Inhalt oder Symlink) der angegebenen Dateien
sub backup_files
{
my %bak;
foreach my $f (@_) {
	if (-l $f) {
		$bak{$f} = { 'link' => readlink($f) };
		}
	elsif (-e $f) {
		my @st = stat($f);
		$bak{$f} = { 'data' => &read_file_contents($f),
			     'mode' => $st[2] & 07777,
			     'uid' => $st[4], 'gid' => $st[5] };
		}
	else {
		$bak{$f} = { 'missing' => 1 };
		}
	}
return \%bak;
}

# restore_files(&backup)
# Stellt den mit backup_files gesicherten Zustand wieder her
sub restore_files
{
my ($bak) = @_;
foreach my $f (keys %$bak) {
	my $b = $bak->{$f};
	&unlink_file($f) if (-l $f || -e $f);
	if ($b->{'link'}) {
		&symlink_file($b->{'link'}, $f);
		}
	elsif (defined($b->{'data'})) {
		&write_file_contents($f, $b->{'data'});
		chown($b->{'uid'}, $b->{'gid'}, $f);
		chmod($b->{'mode'}, $f);
		}
	}
}

# apply_and_check(&backup)
# Prueft die Konfiguration nach einer Aenderung. Bei Fehler wird der alte
# Zustand wiederhergestellt und eine Fehlerseite ausgegeben. Bei Erfolg wird
# der Dienst ggf. neu gestartet. Gibt eine Statusmeldung zurueck.
sub apply_and_check
{
my ($bak, $restart) = @_;
my ($ok, $out) = &test_config();
if (!$ok) {
	&restore_files($bak);
	&error($text{'apply_echeck'}."<pre>".
	       &html_escape(&config_error_excerpt($out))."</pre>");
	}
return &restart_if_running($restart);
}

# restart_if_running([restart?])
# Startet FreeRADIUS neu, wenn es laeuft und der Neustart aktiviert ist
sub restart_if_running
{
my ($restart) = @_;
$restart = $config{'auto_restart'} if (!defined($restart));
if ($restart && &is_freeradius_running()) {
	my $err = &service_action("restart");
	&error(&text('apply_erestart', "<pre>".&html_escape($err)."</pre>"))
		if ($err);
	return $text{'apply_restarted'};
	}
return $text{'apply_saved'};
}

# set_radius_perms(file, mode)
# Setzt Eigentuemer root:<radius-gruppe> und Rechte auf eine erzeugte Datei
sub set_radius_perms
{
my ($file, $mode) = @_;
my $gid = getgrnam($config{'radius_group'});
chown(0, $gid, $file) if (defined($gid));
chmod($mode, $file);
}

# write_generated_file(path, content, mode)
sub write_generated_file
{
my ($file, $content, $mode) = @_;
&lock_file($file);
my $fh = "GEN";
&open_tempfile($fh, ">$file");
&print_tempfile($fh, $content);
&close_tempfile($fh);
&unlock_file($file);
&set_radius_perms($file, $mode || 0640);
}

# enable_module(name, enable?)
# Legt den Symlink mods-enabled/name an bzw. entfernt ihn
sub enable_module
{
my ($name, $enable) = @_;
my $link = &raddb_file("mods-enabled/$name");
if ($enable) {
	if (!-e $link && !-l $link) {
		&symlink_file("../mods-available/$name", $link);
		}
	}
else {
	&unlink_file($link) if (-l $link);
	}
}

#############################################################################
# Parser-Hilfen fuer FreeRADIUS-Konfigurationsdateien
#############################################################################

# conf_code(line)
# Entfernt Kommentare und den Inhalt von Strings (zum Zaehlen von Klammern)
sub conf_code
{
my ($l) = @_;
$l =~ s/"(?:[^"\\]|\\.)*"/""/g;
$l =~ s/'(?:[^'\\]|\\.)*'/''/g;
$l =~ s/#.*$//;
return $l;
}

# parse_conf_value(raw)
# Wandelt den Wert einer "name = wert" Zeile in einen String um
sub parse_conf_value
{
my ($v) = @_;
$v =~ s/^\s+//;
if ($v =~ /^"((?:[^"\\]|\\.)*)"/ || $v =~ /^'((?:[^'\\]|\\.)*)'/) {
	my $s = $1;
	if (substr($v, 0, 1) eq "'") {
		$s =~ s/\\'/'/g;
		}
	else {
		$s =~ s/\\(.)/$1/g;
		}
	return $s;
	}
$v =~ s/\s*#.*$//;
$v =~ s/\s+$//;
return $v;
}

# quote_conf_value(string)
# Liefert einen Wert in einfachen Anfuehrungszeichen (keine Expansion).
# FreeRADIUS ersetzt darin nur \' - ein \\ bliebe verdoppelt. Nur wenn das
# nicht darstellbar ist (\ am Ende oder vor '), doppelte Anfuehrungszeichen.
sub quote_conf_value
{
my ($v) = @_;
if ($v =~ /\\('|$)/) {
	$v =~ s/(["\\])/\\$1/g;
	return "\"".$v."\"";
	}
$v =~ s/'/\\'/g;
return "'".$v."'";
}

# find_blocks(&lines, regexp)
# Findet Bloecke, deren Kopfzeile (auf beliebiger Tiefe) auf die Regex passt.
# Gibt Liste von { start, end, depth, match } zurueck.
sub find_blocks
{
my ($lref, $re) = @_;
my @rv;
my $depth = 0;
my @open;
for(my $i=0; $i<@$lref; $i++) {
	my $c = &conf_code($lref->[$i]);
	if ($c =~ $re) {
		my @m = ($1, $2);
		if ($c =~ /\{\s*$/) {
			push(@open, { 'start' => $i, 'depth' => $depth,
				      'match' => \@m });
			}
		}
	my $o = () = $c =~ /\{/g;
	my $cl = () = $c =~ /\}/g;
	$depth += $o - $cl;
	while (@open && $depth <= $open[-1]->{'depth'}) {
		my $b = pop(@open);
		$b->{'end'} = $i;
		push(@rv, $b);
		}
	}
return sort { $a->{'start'} <=> $b->{'start'} } @rv;
}

# find_directive(&lines, name, [start, end], [depth-relative])
# Sucht die erste aktive Zeile "name = wert" im Bereich (nur direkte Ebene
# des Blocks, wenn start/end gesetzt sind). Gibt (zeilennummer, wert) zurueck.
sub find_directive
{
my ($lref, $name, $start, $end) = @_;
my $s = defined($start) ? $start + 1 : 0;
my $e = defined($end) ? $end - 1 : $#$lref;
my $depth = 0;
for(my $i=$s; $i<=$e; $i++) {
	my $c = &conf_code($lref->[$i]);
	if ($depth == 0 && $c =~ /^\s*\Q$name\E\s*=/) {
		my ($v) = $lref->[$i] =~ /^\s*\Q$name\E\s*=\s*(.*)$/;
		return ($i, &parse_conf_value($v));
		}
	my $o = () = $c =~ /\{/g;
	my $cl = () = $c =~ /\}/g;
	$depth += $o - $cl;
	}
return ();
}

# set_directive(&lines, name, value-as-written, [start, end])
# Setzt eine Direktive im Bereich, fuegt sie ggf. am Blockanfang ein.
sub set_directive
{
my ($lref, $name, $value, $start, $end) = @_;
my ($ln) = &find_directive($lref, $name, $start, $end);
if (defined($ln)) {
	my ($ind) = $lref->[$ln] =~ /^(\s*)/;
	$lref->[$ln] = $ind.$name." = ".$value;
	}
elsif (defined($start)) {
	splice(@$lref, $start+1, 0, "\t".$name." = ".$value);
	}
else {
	push(@$lref, $name." = ".$value);
	}
}

#############################################################################
# Clients (NAS)
#############################################################################

our @client_attrs = ( 'ipaddr', 'ipv4addr', 'ipv6addr', 'secret', 'shortname',
		      'nas_type', 'require_message_authenticator',
		      'limit_proxy_state' );

sub get_clients_file
{
return &raddb_file("clients.conf");
}

# list_clients()
# Liefert alle client-Bloecke der obersten Ebene aus clients.conf
sub list_clients
{
my $file = &get_clients_file();
my $lref = &read_file_lines($file, 1);
my @rv;
my $idx = 0;
foreach my $b (&find_blocks($lref, qr/^\s*client\s+(\S+)\s*\{/)) {
	next if ($b->{'depth'} != 0);
	my $c = { 'name' => $b->{'match'}->[0], 'line' => $b->{'start'},
		  'eline' => $b->{'end'}, 'file' => $file, 'index' => $idx++,
		  'attrs' => { }, 'attrline' => { } };
	my $depth = 0;
	for(my $i=$b->{'start'}+1; $i<$b->{'end'}; $i++) {
		my $code = &conf_code($lref->[$i]);
		if ($depth == 0 && $lref->[$i] =~ /^\s*([\w\-]+)\s*=\s*(.*)$/) {
			$c->{'attrs'}->{$1} = &parse_conf_value($2);
			$c->{'attrline'}->{$1} = $i;
			}
		my $o = () = $code =~ /\{/g;
		my $cl = () = $code =~ /\}/g;
		$depth += $o - $cl;
		}
	# Kommentarzeilen direkt vor dem Block als Beschreibung
	my @cmt;
	for(my $i=$b->{'start'}-1; $i>=0 && $lref->[$i] =~ /^\s*#\s?(.*)$/; $i--) {
		unshift(@cmt, $1);
		}
	$c->{'comment'} = $cmt[-1] if (@cmt);
	push(@rv, $c);
	}
return @rv;
}

# client_address(&client)
sub client_address
{
my ($c) = @_;
return $c->{'attrs'}->{'ipaddr'} || $c->{'attrs'}->{'ipv4addr'} ||
       $c->{'attrs'}->{'ipv6addr'} || $c->{'name'};
}

# format_client_value(name, value)
sub format_client_value
{
my ($k, $v) = @_;
return &quote_conf_value($v) if ($k eq 'secret');
return $v if ($v =~ /^[\w.\-:\/*]+$/);
return &quote_conf_value($v);
}

# save_client(&old-client|undef, &new-client)
# Aendert einen bestehenden Client-Block oder legt einen neuen an.
# Unbekannte Direktiven und Unterabschnitte (z.B. limit {}) bleiben erhalten.
sub save_client
{
my ($old, $c) = @_;
my $file = &get_clients_file();
my $lref = &read_file_lines($file);
if ($old) {
	$lref->[$old->{'line'}] =~ s/^(\s*client\s+)\S+/$1$c->{'name'}/;
	my (@add, @del);
	foreach my $k (@client_attrs) {
		my $v = $c->{'attrs'}->{$k};
		my $ln = $old->{'attrline'}->{$k};
		if (defined($ln)) {
			if ($v ne '') {
				my ($ind) = $lref->[$ln] =~ /^(\s*)/;
				$lref->[$ln] = $ind.$k." = ".
					       &format_client_value($k, $v);
				}
			else {
				push(@del, $ln);
				}
			}
		elsif ($v ne '') {
			push(@add, "\t".$k." = ".&format_client_value($k, $v));
			}
		}
	splice(@$lref, $old->{'eline'}, 0, @add);
	foreach my $ln (sort { $b <=> $a } @del) {
		splice(@$lref, $ln, 1);
		}
	# Kommentar aktualisieren (nur eine von uns verwaltete Zeile)
	my $cl = $old->{'line'} - 1;
	if ($cl >= 0 && $lref->[$cl] =~ /^\s*#\s?(.*)$/ &&
	    $1 eq $old->{'comment'}) {
		if ($c->{'comment'} ne '') {
			$lref->[$cl] = "# ".$c->{'comment'};
			}
		else {
			splice(@$lref, $cl, 1);
			}
		}
	elsif ($c->{'comment'} ne '') {
		splice(@$lref, $old->{'line'}, 0, "# ".$c->{'comment'});
		}
	}
else {
	push(@$lref, "") if (@$lref && $lref->[-1] !~ /^\s*$/);
	push(@$lref, "# ".$c->{'comment'}) if ($c->{'comment'} ne '');
	push(@$lref, "client ".$c->{'name'}." {");
	foreach my $k (@client_attrs) {
		my $v = $c->{'attrs'}->{$k};
		next if ($v eq '');
		push(@$lref, "\t".$k." = ".&format_client_value($k, $v));
		}
	push(@$lref, "}");
	}
&flush_file_lines($file);
}

# delete_client(&client)
sub delete_client
{
my ($c) = @_;
my $file = &get_clients_file();
my $lref = &read_file_lines($file);
my $start = $c->{'line'};
my $cl = $start - 1;
if ($cl >= 0 && $c->{'comment'} ne '' && $lref->[$cl] =~ /^\s*#\s?(.*)$/ &&
    $1 eq $c->{'comment'}) {
	$start = $cl;
	}
my $end = $c->{'eline'};
# Leerzeile nach dem Block mit entfernen
$end++ if ($end+1 < @$lref && $lref->[$end+1] =~ /^\s*$/);
splice(@$lref, $start, $end - $start + 1);
&flush_file_lines($file);
}

# random_secret([length])
sub random_secret
{
my ($len) = @_;
$len ||= 32;
my @chars = ('a'..'z', 'A'..'Z', '0'..'9');
my $s = "";
if (open(my $rnd, "<", "/dev/urandom")) {
	my $buf;
	read($rnd, $buf, $len);
	close($rnd);
	foreach my $b (unpack("C*", $buf)) {
		$s .= $chars[$b % scalar(@chars)];
		}
	}
else {
	$s .= $chars[int(rand(scalar(@chars)))] for (1..$len);
	}
return $s;
}

# valid_client_address(string)
sub valid_client_address
{
my ($a) = @_;
my ($ip, $prefix) = split(/\//, $a, 2);
return 0 if (defined($prefix) && ($prefix !~ /^\d+$/ || $prefix > 128));
return &check_ipaddress($ip) && (!defined($prefix) || $prefix <= 32) ? 1 : 0
	if ($ip =~ /^[\d.]+$/);
return 1 if (&check_ipaddress($ip) && (!defined($prefix) || $prefix <= 32));
return 1 if (&check_ip6address($ip));
return 1 if (!defined($prefix) && $ip =~ /^[a-z0-9]([a-z0-9\-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9\-]*[a-z0-9])?)*$/i);
return 0;
}

#############################################################################
# VLAN-Regeln
#############################################################################

sub vlan_rules_file
{
return "$module_config_directory/vlan_rules";
}

# list_vlan_rules()
# Regeln: { type => group|user, value, ssid, action => vlan|reject, vlan, comment,
#           time, nas }
# time und nas stehen nur in der Datei, wenn sie benutzt werden (seit 1.8).
sub list_vlan_rules
{
my @rv;
my $lref = &read_file_lines(&vlan_rules_file(), 1);
foreach my $l (@$lref) {
	next if ($l =~ /^\s*(#|$)/);
	my @f = split(/\t/, $l, -1);
	push(@rv, { 'type' => $f[0], 'value' => $f[1], 'ssid' => $f[2],
		    'action' => $f[3] || 'vlan', 'vlan' => $f[4],
		    'comment' => $f[5], 'time' => $f[6], 'nas' => $f[7] });
	}
return @rv;
}

# save_vlan_rules(&rules)
sub save_vlan_rules
{
my ($rules) = @_;
my $file = &vlan_rules_file();
&lock_file($file);
my $lref = &read_file_lines($file);
@$lref = ( "# type\tvalue\tssid\taction\tvlan\tcomment\ttime\tnas" );
foreach my $r (@$rules) {
	push(@$lref, join("\t", map { my $x = $_; $x =~ s/[\t\r\n]/ /g; $x }
		($r->{'type'}, $r->{'value'}, $r->{'ssid'}, $r->{'action'},
		 $r->{'vlan'}, $r->{'comment'},
		 $r->{'time'} ne '' || $r->{'nas'} ne '' ?
			($r->{'time'}, $r->{'nas'}) : ())));
	}
&flush_file_lines($file);
&unlock_file($file);
}

# rule_groups(&rule)
# Gruppen einer Regel (mit ; getrennt, alle muessen zutreffen)
sub rule_groups
{
my ($r) = @_;
return () if ($r->{'type'} ne 'group');
return grep { $_ ne '' } map { s/^\s+|\s+$//g; $_ } split(/;/, $r->{'value'});
}

our @day_codes = ( 'Su', 'Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa' );

# make_rule_time(&day-codes, from, to)
# Baut die Zeitbedingung "MoTuWe 0800-1700" zusammen. Ohne Tage gilt sie
# taeglich, ohne Uhrzeit ganztags. Gibt undef bei ungueltigen Angaben zurueck.
sub make_rule_time
{
my ($days, $from, $to) = @_;
my %d = map { $_, 1 } @$days;
my $ds = join("", grep { $d{$_} } @day_codes[1..6,0]);
$ds = "" if (scalar(keys %d) == 7);
my @t;
foreach my $t ($from, $to) {
	$t =~ s/^\s+|\s+$//g;
	next if ($t eq '');
	$t =~ /^(\d{1,2})(?::(\d\d))?$/ && $1 <= 24 && $2 < 60 &&
	    ($1 < 24 || $2 == 0) || return undef;
	push(@t, sprintf("%02d%02d", $1, $2));
	}
return $ds if (!@t);
return undef if (@t != 2 || $t[0] == 2400 || $t[0] == $t[1]);
$t[1] = "2400" if ($t[1] eq "0000");
return $ds if ($t[0] eq "0000" && $t[1] eq "2400");
return ($ds eq "" ? "" : "$ds ")."$t[0]-$t[1]";
}

# parse_rule_time(string)
# Gibt (&wochentage 0-6, von, bis) in Minuten zurueck, leere Liste wenn ungueltig
sub parse_rule_time
{
my ($s) = @_;
$s =~ /^((?:Su|Mo|Tu|We|Th|Fr|Sa)*)\s*(?:(\d\d)([0-5]\d)-(\d\d)([0-5]\d))?$/ ||
	return ();
my ($ds, $from, $to) = ($1, $2*60+$3, defined($4) ? $4*60+$5 : 1440);
return () if ($from >= 1440 || $to > 1440 || $from == $to);
my @days = grep { $ds eq '' || $ds =~ /$day_codes[$_]/ } (0 .. 6);
return (\@days, $from, $to);
}

# rule_time_condition(string)
# Unlang-Bedingung zur Zeitangabe. Ein Zeitraum ueber Mitternacht gehoert zu dem
# Tag, an dem er beginnt. Current-Time zaehlt die Endminute mit.
sub rule_time_condition
{
my ($s) = @_;
my ($days, $from, $to) = &parse_rule_time($s);
return "0 == 1" if (!$days);	# unlesbar: Regel greift nie
my $f = sub {
	my ($shift, $a, $b) = @_;
	my $r = sprintf("%02d%02d-%02d%02d", int($a/60), $a%60, int(($b-1)/60), ($b-1)%60);
	return "&Current-Time == \"".
	       (@$days == 7 ? "Al$r" :
		join(",", map { $day_codes[($_ + $shift) % 7].$r } @$days))."\"";
	};
return &$f(0, $from, $to) if ($from < $to);
return &$f(0, $from, 1440) if ($to == 0);
return "(".&$f(0, $from, 1440).") || (".&$f(1, 0, $to).")";
}

# rule_time_matches(string, wochentag, minute)
sub rule_time_matches
{
my ($s, $wday, $min) = @_;
return 1 if ($s eq '');
my ($days, $from, $to) = &parse_rule_time($s);
return 0 if (!$days);
my %d = map { $_, 1 } @$days;
return $d{$wday} && $min >= $from && $min < $to ? 1 : 0 if ($from < $to);
return $d{$wday} && $min >= $from || $d{($wday + 6) % 7} && $min < $to ? 1 : 0;
}

# nas_shortname(client-name)
# FreeRADIUS kennt zur Laufzeit nur den Kurznamen des Clients (ohne Angabe: Name)
sub nas_shortname
{
my ($name) = @_;
my ($c) = grep { $_->{'name'} eq $name } &list_clients();
return $c && $c->{'attrs'}->{'shortname'} ne '' ? $c->{'attrs'}->{'shortname'} : $name;
}

# group_fail()
# Verhalten bei gescheiterter Gruppenabfrage: reject (Standard) oder continue
sub group_fail
{
return $config{'vlan_groupfail'} eq 'continue' ? 'continue' : 'reject';
}

# unlang_regex_escape(string)
# Maskiert Sonderzeichen fuer die Verwendung in /regex/. Nur echte
# Metazeichen: \' \` \< \> haben in der C-Bibliothek (glibc) eine eigene Bedeutung.
sub unlang_regex_escape
{
my ($s) = @_;
$s =~ s/([\\\/.^\$|()\[\]{}*+?%])/\\$1/g;
return $s;
}

# unlang_squote(string)
sub unlang_squote
{
my ($s) = @_;
$s =~ s/(['\\])/\\$1/g;
return "'".$s."'";
}

# group_method()
sub group_method
{
return $config{'group_method'} eq 'ldap' ? 'ldap' : 'winbind';
}

# vlan_rule_condition(&rule, target, [without-group])
# Liefert die unlang-Bedingung fuer eine Regel, auf Wunsch ohne die Gruppen
sub vlan_rule_condition
{
my ($r, $target, $nogroup) = @_;
my @cond;
if ($nogroup) {
	# nur SSID, Zeit und NAS
	}
elsif ($r->{'type'} eq 'user') {
	push(@cond, "&control:Tmp-String-0 =~ /^".
		    &unlang_regex_escape($r->{'value'})."\$/i");
	}
elsif (&group_method() eq 'ldap') {
	push(@cond, map { "&${LDAP_INSTANCE}-LDAP-Group == ".&unlang_squote($_) }
			&rule_groups($r));
	}
else {
	push(@cond, map { "&control:Tmp-String-1 =~ /\\|".
			  &unlang_regex_escape(&encode_group_name($_))."\\|/i" }
			&rule_groups($r));
	}
unshift(@cond, &rule_time_condition($r->{'time'})) if ($r->{'time'} ne '');
unshift(@cond, "\"%{client:shortname}\" == ".
	       &unlang_squote(&nas_shortname($r->{'nas'}))) if ($r->{'nas'} ne '');
if ($r->{'ssid'} ne '') {
	my $csi = $target eq 'outer' ? '&outer.request:Called-Station-Id'
				     : '&request:Called-Station-Id';
	unshift(@cond, "$csi && $csi =~ /:".
		       &unlang_regex_escape($r->{'ssid'})."\$/i");
	}
return join(" && ", map { "($_)" } @cond);
}

# vlan_reject(reason, indent)
# Ablehnen mit Begruendung, die FreeRADIUS ins Log schreibt
sub vlan_reject
{
my ($why, $ind) = @_;
return "${ind}update request {\n".
       "${ind}\t&Module-Failure-Message := \"$why\"\n".
       "${ind}}\n".
       "${ind}reject\n";
}

# vlan_rule_action(&rule-or-default, target, indent, rule-number)
sub vlan_rule_action
{
my ($r, $target, $ind, $num) = @_;
if ($r->{'action'} eq 'reject') {
	return &vlan_reject($num ? "Abgelehnt durch VLAN-Regel $num" :
				   "Abgelehnt: keine VLAN-Regel passt", $ind);
	}
my $list = $target eq 'outer' ? 'outer.session-state' : 'reply';
my $vlan = $r->{'vlan'};
$vlan =~ s/[^0-9A-Za-z_\-]//g;
return "${ind}update $list {\n".
       "${ind}\t&Tunnel-Type := VLAN\n".
       "${ind}\t&Tunnel-Medium-Type := IEEE-802\n".
       "${ind}\t&Tunnel-Private-Group-Id := \"$vlan\"\n".
       "${ind}}\n".
       "${ind}update reply {\n".
       "${ind}\t&Reply-Message += \"VLAN $vlan\"\n".
       "${ind}}\n";
}

# generate_vlan_policy(&rules)
# Erzeugt den Inhalt von policy.d/webmin_vlan. Es werden zwei Policies
# erzeugt: "webmin_vlan" fuer die post-auth-Sektion von inner-tunnel (PEAP),
# und "webmin_vlan_reply" fuer direkte Anfragen (z.B. PAP/MS-CHAP/MAB) im
# default-Server.
sub generate_vlan_policy
{
my ($rules) = @_;
my $method = &group_method();
my $rv = "#\n# $GEN_MARKER\n#\n".
	 "# Einbindung:\n".
	 "# - WLAN/PEAP: sites-available/inner-tunnel, Abschnitt post-auth:\n".
	 "#\t$POLICY_NAME\n".
	 "# - optional fuer Anfragen ohne EAP (z.B. MAC-Auth, PAP, MS-CHAP direkt):\n".
	 "#   sites-available/default, Abschnitt post-auth: ${POLICY_NAME}_reply\n".
	 "# Gruppenabfrage: $method\n#\n";
my $has_group = grep { $_->{'type'} eq 'group' } @$rules;
foreach my $target ('outer', 'reply') {
	my $name = $target eq 'outer' ? $POLICY_NAME : $POLICY_NAME."_reply";
	my $body = "";
	# Benutzername ohne Domaene ermitteln
	$body .= "\tupdate control {\n".
	       "\t\t&Tmp-String-0 := \"%{%{Stripped-User-Name}:-%{User-Name}}\"\n".
	       "\t}\n".
	       "\tif (&control:Tmp-String-0 =~ /^[^\\\\]*\\\\(.+)\$/) {\n".
	       "\t\tupdate control {\n".
	       "\t\t\t&Tmp-String-0 := \"%{1}\"\n".
	       "\t\t}\n".
	       "\t}\n".
	       "\tif (&control:Tmp-String-0 =~ /^([^@]+)@/) {\n".
	       "\t\tupdate control {\n".
	       "\t\t\t&Tmp-String-0 := \"%{1}\"\n".
	       "\t\t}\n".
	       "\t}\n".
	       "\t# Computerkonto: host/pc1.example.com -> pc1\$\n".
	       "\tif (&control:Tmp-String-0 =~ /^host\\/([^.]+)/i) {\n".
	       "\t\tupdate control {\n".
	       "\t\t\t&Tmp-String-0 := \"%{1}\$\"\n".
	       "\t\t}\n".
	       "\t}\n";
	if ($has_group && $method eq 'winbind') {
		my $helper = &groups_helper_file();
		$body .= "\tupdate control {\n".
		       "\t\t&Tmp-String-1 := \"%{$EXEC_INSTANCE:$helper %{hex:&control:Tmp-String-0}}\"\n".
		       "\t\t&Tmp-Integer-0 := 1\n".
		       "\t}\n".
		       "\tif (&control:Tmp-String-1 =~ /^\\|/) {\n".
		       "\t\tupdate control {\n".
		       "\t\t\t&Tmp-Integer-0 := 0\n".
		       "\t\t}\n".
		       "\t}\n";
		}
	elsif ($has_group) {
		# Der Gruppenvergleich ist bei einem LDAP-Fehler einfach falsch,
		# erst die Suche nach dem Benutzer zeigt, ob LDAP antwortet
		$body .= "\tupdate control {\n".
		       "\t\t&Tmp-Integer-0 := 1\n".
		       "\t}\n".
		       "\t$LDAP_INSTANCE.authorize {\n".
		       join("", map { "\t\t$_ = 1\n" }
				('fail', 'invalid', 'reject', 'userlock', 'notfound',
				 'ok', 'updated', 'noop', 'handled')).
		       "\t}\n".
		       "\tif (ok || updated || noop || notfound || userlock) {\n".
		       "\t\tupdate control {\n".
		       "\t\t\t&Tmp-Integer-0 := 0\n".
		       "\t\t}\n".
		       "\t}\n";
		}
	if ($has_group) {
		$body .= "\t# Lokale Konten (Kennwort aus users-Datei o.ae., MAC-Auth) brauchen\n".
		       "\t# kein AD\n".
		       "\tif (&control:Cleartext-Password || &control:NT-Password || ".
			"&control:Crypt-Password || &control:Password-With-Header || ".
			"(&control:Auth-Type == Accept)) {\n".
		       "\t\tupdate control {\n".
		       "\t\t\t&Tmp-Integer-0 := 0\n".
		       "\t\t}\n".
		       "\t}\n";
		}
	my $first = 1;
	my $num = 0;
	my %failcond;
	foreach my $r (@$rules) {
		$num++;
		if ($r->{'type'} eq 'group' && &group_fail() eq 'reject') {
			# Ab hier haengt die Entscheidung von der Gruppe ab
			my $c = &vlan_rule_condition($r, $target, 1);
			if (!$failcond{$c} && !$failcond{''}) {
				$failcond{$c} = 1;
				$body .= "\t".($first ? "if" : "elsif")." (".
				       ($c eq '' ? "" : "$c && ").
				       "(&control:Tmp-Integer-0 == 1)) {\n".
				       &vlan_reject("Abfrage der AD-Gruppen gescheitert ".
						    "(VLAN-Regel $num)", "\t\t").
				       "\t}\n";
				$first = 0;
				}
			}
		$body .= "\t# ".$r->{'comment'}."\n" if ($r->{'comment'} ne '');
		$body .= "\t".($first ? "if" : "elsif")." (".
		       &vlan_rule_condition($r, $target).") {\n";
		$body .= &vlan_rule_action($r, $target, "\t\t", $num);
		$body .= "\t}\n";
		$first = 0;
		}
	my $def = { 'action' => $config{'vlan_default'},
		    'vlan' => $config{'vlan_default_id'} };
	if ($def->{'action'} eq 'vlan' || $def->{'action'} eq 'reject') {
		if ($first) {
			$body .= &vlan_rule_action($def, $target, "\t");
			}
		else {
			$body .= "\telse {\n".
			       &vlan_rule_action($def, $target, "\t\t").
			       "\t}\n";
			}
		}
	if ($target eq 'reply') {
		# Nur fuer Anfragen ohne EAP - bei EAP erfolgt die Zuweisung im
		# inner-tunnel ueber die Policy "$POLICY_NAME"
		$body =~ s/^/\t/gm;
		$body = "\tif (!&request:EAP-Message) {\n".$body."\t}\n";
		}
	$rv .= "$name {\n".$body."}\n\n";
	}
return $rv;
}

sub vlan_policy_file
{
return &raddb_file("policy.d/$POLICY_NAME");
}

sub groups_helper_file
{
return &raddb_file("webmin-ad-groups.pl");
}

# generate_groups_helper([&rules])
# Perl-Skript, das die AD-Gruppen eines Benutzers per winbind ermittelt und
# als |gruppe1|gruppe2| ausgibt. Ausgegeben werden nur Gruppen, die in den
# Regeln vorkommen: FreeRADIUS schneidet lange Ausgaben ab, bei Benutzern mit
# vielen Gruppen gingen sonst welche verloren.
sub generate_groups_helper
{
my ($rules) = @_;
my $wbinfo = $config{'wbinfo'} || "wbinfo";
$wbinfo =~ s/['\\]//g;
my $perl = $config{'perl'} || "/usr/bin/perl";
my %wanted = map { &encode_group_name($_), 1 } map { &rule_groups($_) } @$rules;
my $wanted = join("", map { my $x = $_; $x =~ s/(['\\])/\\$1/g; "\t'$x' => 1,\n" }
			  sort keys %wanted);
return <<EOF;
#!$perl
# $GEN_MARKER
# Gibt die (auch verschachtelten) AD-Gruppen eines Benutzers als
# |gruppe1|gruppe2| aus, soweit sie in den VLAN-Regeln vorkommen. Wird von
# FreeRADIUS ueber das Modul $EXEC_INSTANCE aufgerufen, der Benutzername kommt
# hexadezimal (Sonderzeichen). Die Namen werden in Kleinbuchstaben und mit =HH
# fuer Nicht-ASCII-Zeichen kodiert, da die exec-Ausgabe von FreeRADIUS sonst
# Umlaute durch Leerzeichen ersetzt.
# Ausgabe "|" heisst: abgefragt, keine der Gruppen (auch: Benutzer nicht im AD).
# Alles, was nicht mit | beginnt, gilt als gescheiterte Abfrage.
use strict;
open(STDERR, ">", "/dev/null");
my \$wbinfo = '$wbinfo';
my \%wanted = (
$wanted);
sub fertig { print \$_[0],"\\n"; exit(0); }
my \$user = shift(\@ARGV);
fertig("|") if (!defined(\$user) || \$user !~ /^(0x)?((?:[0-9a-f]{2})+)\$/i);
\$user = pack("H*", \$2);
sub wb { open(my \$fh, "-|", \$wbinfo, \@_) || return ""; local \$/; my \$o = <\$fh>; close(\$fh); return \$o; }
sub dc_ok { wb("--ping-dc"); return \$? == 0; }
my (\$sid) = wb("--name-to-sid", \$user) =~ /^(S-[\\d-]+)/;
fertig(dc_ok() ? "|" : "!winbind") if (!\$sid);
my \@sids = grep { /^S-[\\d-]+\$/ && \$_ ne \$sid } split(/\\s+/, wb("--user-sids", \$sid));
fertig("!user-sids") if (!\@sids);
# Alle SIDs auf einmal aufloesen, einzeln nur, wenn das fehlschlaegt
my \@names = wb("--lookup-sids", join(",", \@sids)) =~ /^S-[\\d-]+ -> (.*\\S)\\s+\\d+\\s*\$/mg;
\@names = map { wb("--sid-to-name", \$_) =~ /^(.*\\S)\\s+\\d+\\s*\$/ ? \$1 : () } \@sids if (!\@names);
# Einzelne SIDs ohne Namen sind normal (geloeschte Gruppen), ohne DC aber nicht
fertig("!sid-to-name") if (!\@names || \@names < \@sids && !dc_ok());
my \$out = "|";
foreach my \$n (\@names) {
	\$n =~ s/^.*\\\\//;
	\$n = lc(\$n) if (utf8::decode(\$n));
	utf8::encode(\$n);
	\$n =~ s/([^\\x20-\\x3c\\x3e-\\x7b\\x7d\\x7e])/sprintf("=%02X", ord(\$1))/ge;
	\$out .= \$n."|" if (\$wanted{\$n});
	}
fertig(\$out);
EOF
}

# fold_name(name)
# Kleinschreibung einschliesslich der Umlaute (UTF-8)
sub fold_name
{
my ($n) = @_;
if (utf8::decode($n)) {
	$n = lc($n);
	}
utf8::encode($n) if (utf8::is_utf8($n));
return $n;
}

# encode_group_name(name)
# Kodiert einen Gruppennamen wie das Hilfsskript (Kleinbuchstaben, =HH)
sub encode_group_name
{
my ($n) = @_;
$n = &fold_name($n);
$n =~ s/([^\x20-\x3c\x3e-\x7b\x7d\x7e])/sprintf("=%02X", ord($1))/ge;
return $n;
}

# generate_exec_module()
sub generate_exec_module
{
return <<EOF;
#
# $GEN_MARKER
#
# exec-Instanz fuer die Abfrage der AD-Gruppen (wait = yes ist fuer
# %{$EXEC_INSTANCE:...} erforderlich).
exec $EXEC_INSTANCE {
	wait = yes
	input_pairs = request
	shell_escape = yes
	timeout = 10
}
EOF
}

# generate_ldap_module()
sub generate_ldap_module
{
my @servers = split(/\s+/, $config{'ldap_server'});
my $rv = "#\n# $GEN_MARKER\n#\n".
	 "# LDAP-Anbindung an das Active Directory fuer die Gruppenpruefung\n".
	 "# (Attribut &$LDAP_INSTANCE-LDAP-Group)\n".
	 "ldap $LDAP_INSTANCE {\n";
foreach my $s (@servers) {
	$rv .= "\tserver = ".&quote_conf_value($s)."\n";
	}
$rv .= "\tport = ".($config{'ldap_port'} || 636)."\n" if ($config{'ldap_port'});
$rv .= "\tidentity = ".&quote_conf_value($config{'ldap_identity'})."\n"
	if ($config{'ldap_identity'} ne '');
$rv .= "\tpassword = ".&quote_conf_value($config{'ldap_password'})."\n"
	if ($config{'ldap_password'} ne '');
$rv .= "\tbase_dn = ".&quote_conf_value($config{'ldap_base'})."\n";
$rv .= "\n\tuser {\n".
       "\t\tbase_dn = \"\${..base_dn}\"\n".
       "\t\tfilter = \"(&(objectClass=user)(sAMAccountName=%{control:Tmp-String-0}))\"\n".
       "\t\tscope = 'sub'\n".
       "\t}\n";
$rv .= "\n\tgroup {\n".
       "\t\tbase_dn = \"\${..base_dn}\"\n".
       "\t\tfilter = '(objectClass=group)'\n".
       "\t\tscope = 'sub'\n".
       "\t\tname_attribute = cn\n";
if ($config{'ldap_nested'}) {
	$rv .= "\t\tmembership_filter = \"(member:1.2.840.113556.1.4.1941:=%{control:Ldap-UserDn})\"\n";
	}
else {
	# nicht membership_attribute: der Vergleich mit memberOf beachtet
	# Gross-/Kleinschreibung
	$rv .= "\t\tmembership_filter = \"(member=%{control:Ldap-UserDn})\"\n";
	}
$rv .= "\t\tcacheable_name = 'no'\n".
       "\t\tcacheable_dn = 'no'\n".
       "\t}\n";
$rv .= "\n\toptions {\n".
       "\t\tchase_referrals = no\n".
       "\t\trebind = no\n".
       "\t\tres_timeout = 10\n".
       "\t\tsrv_timelimit = 3\n".
       "\t\tnet_timeout = 3\n".
       "\t\tidle = 60\n".
       "\t\tprobes = 3\n".
       "\t\tinterval = 3\n".
       "\t\tldap_debug = 0x0000\n".
       "\t}\n";
$rv .= "\n\ttls {\n".
       "\t\tstart_tls = ".($config{'ldap_starttls'} ? "yes" : "no")."\n";
$rv .= "\t\tca_file = ".&quote_conf_value($config{'ldap_cafile'})."\n"
	if ($config{'ldap_cafile'} ne '');
$rv .= "\t\trequire_cert = '".($config{'ldap_require_cert'} || 'demand')."'\n".
       "\t}\n";
$rv .= "\n\tpool {\n".
       "\t\tstart = 0\n".
       "\t\tmin = 1\n".
       "\t\tmax = \${thread[pool].max_servers}\n".
       "\t\tspare = 1\n".
       "\t\tuses = 0\n".
       "\t\tretry_delay = 30\n".
       "\t\tlifetime = 0\n".
       "\t\tidle_timeout = 60\n".
       "\t}\n";
$rv .= "}\n";
return $rv;
}

# check_ldap_login()
# Prueft Verbindung, Zertifikat und Bind-Konto der LDAP-Abfrage mit FreeRADIUS
# selbst: ein Start nur mit dem LDAP-Modul, der die Verbindung sofort aufbaut und
# sich mangels Ports gleich wieder beendet. Gibt undef oder die Meldung zurueck.
sub check_ldap_login
{
my $mod = &generate_ldap_module();
$mod =~ s/^(\s*start = )0$/${1}1/m;
$mod =~ s/^(\s*max = ).*$/${1}1/m;
$mod =~ s/^(\s*spare = )1$/${1}0/m;
my (undef, $libdir) = &find_directive(&read_file_lines(&radiusd_conf_file(), 1),
				      "libdir");
my $dir = &transname();
mkdir($dir, 0700) || return "$dir: $!";
&open_tempfile(my $fh, ">$dir/radiusd.conf", 0, 1);
&print_tempfile($fh, "logdir = $dir\n".
	($libdir ne '' && $libdir !~ /\$/ ? "libdir = $libdir\n" : "").
	"modules {\n$mod}\ninstantiate {\n\t$LDAP_INSTANCE\n}\n");
&close_tempfile($fh);
my $out = &backquote_with_timeout(quotemeta($config{'radiusd'})." -X -d ".
				  quotemeta($dir)." 2>&1 </dev/null", 20, 1);
&unlink_file($dir);
return undef if ($out =~ /rlm_ldap \(\Q$LDAP_INSTANCE\E\): Bind successful/);
my @err = grep { /fail|error|incorrect|said:|unable|invalid|can't/i &&
		 !/dictionary|connection pool/ } split(/\r?\n/, $out);
return @err ? join("\n", @err) : &config_error_excerpt($out);
}

# write_group_backend()
# Schreibt die Dateien fuer die gewaehlte Gruppenabfrage und aktiviert bzw.
# deaktiviert die zugehoerigen Module.
sub write_group_backend
{
my $method = &group_method();
my $exec_file = &raddb_file("mods-available/$EXEC_INSTANCE");
my $ldap_file = &raddb_file("mods-available/$LDAP_INSTANCE");
if ($method eq 'ldap') {
	&write_generated_file($ldap_file, &generate_ldap_module(), 0640);
	&enable_module($LDAP_INSTANCE, 1);
	&enable_module($EXEC_INSTANCE, 0);
	}
else {
	&write_generated_file($exec_file, &generate_exec_module(), 0640);
	&write_generated_file(&groups_helper_file(),
			      &generate_groups_helper([ &list_vlan_rules() ]),
			      0750);
	&enable_module($EXEC_INSTANCE, 1);
	&enable_module($LDAP_INSTANCE, 0);
	}
}

# backend_files()
# Alle Dateien, die beim Uebernehmen der VLAN-Regeln geaendert werden koennen
sub backend_files
{
return ( &vlan_policy_file(),
	 &raddb_file("mods-available/$EXEC_INSTANCE"),
	 &raddb_file("mods-enabled/$EXEC_INSTANCE"),
	 &raddb_file("mods-available/$LDAP_INSTANCE"),
	 &raddb_file("mods-enabled/$LDAP_INSTANCE"),
	 &groups_helper_file(),
	 &inner_tunnel_file() );
}

# write_vlan_policy()
sub write_vlan_policy
{
my @rules = &list_vlan_rules();
&write_group_backend();
&write_generated_file(&vlan_policy_file(), &generate_vlan_policy(\@rules),
		      0640);
}

# vlan_policy_current(&rules)
# Prueft, ob die erzeugten Dateien dem Stand der Regeln und des Moduls
# entsprechen (nach einem Modul-Update muessen sie neu erzeugt werden)
sub vlan_policy_current
{
my ($rules) = @_;
return 0 if (&read_file_contents(&vlan_policy_file()) ne
	     &generate_vlan_policy($rules));
return 1 if (&group_method() eq 'ldap');
return &read_file_contents(&groups_helper_file()) eq
       &generate_groups_helper($rules) ? 1 : 0;
}

# inner_tunnel_file()
# Liefert die tatsaechliche Datei des inner-tunnel-Servers
sub inner_tunnel_file
{
my $link = &raddb_file("sites-enabled/inner-tunnel");
if (-l $link) {
	my $t = readlink($link);
	$t = &raddb_file("sites-enabled/$t") if ($t !~ /^\//);
	while ($t =~ s/\/[^\/]+\/\.\.\//\//) { }
	return $t;
	}
return -e $link ? $link : &raddb_file("sites-available/inner-tunnel");
}

# find_server_section(&lines, section)
# Findet einen Abschnitt (z.B. post-auth) der obersten Server-Ebene
sub find_server_section
{
my ($lref, $sect) = @_;
foreach my $b (&find_blocks($lref, qr/^\s*(\Q$sect\E)\s*\{/)) {
	return $b if ($b->{'depth'} <= 1);
	}
return undef;
}

# has_inner_call()
# Prueft, ob der inner-tunnel die VLAN-Policy in post-auth aufruft
sub has_inner_call
{
my $file = &inner_tunnel_file();
my $lref = &read_file_lines($file, 1);
my $b = &find_server_section($lref, "post-auth");
return 0 if (!$b);
for(my $i=$b->{'start'}+1; $i<$b->{'end'}; $i++) {
	return 1 if ($lref->[$i] =~ /^\s*-?\Q$POLICY_NAME\E\s*(#.*)?$/);
	}
return 0;
}

# add_inner_call()
sub add_inner_call
{
my $file = &inner_tunnel_file();
&lock_file($file);
my $lref = &read_file_lines($file);
my $b = &find_server_section($lref, "post-auth");
&error($text{'vlan_epostauth'}) if (!$b);
splice(@$lref, $b->{'start'}+1, 0,
       "\t# VLAN-Zuweisung (Webmin-Modul $module_name)",
       "\t$POLICY_NAME", "");
&flush_file_lines($file);
&unlock_file($file);
}

# has_session_state_copy()
# Prueft, ob der default-Server session-state in die Antwort kopiert
sub has_session_state_copy
{
my $file = &raddb_file("sites-enabled/default");
$file = &raddb_file("sites-available/default") if (!-e $file);
my $lref = &read_file_lines($file, 1);
foreach my $l (@$lref) {
	return 1 if (&conf_code($l) =~ /&?reply:\s*\+=\s*&?session-state:/);
	}
return 0;
}

# account_name(user)
# Kontoname (sAMAccountName) zu DOM\name, name@realm oder host/pc.example.com,
# wie in der erzeugten Policy
sub account_name
{
my ($user) = @_;
$user =~ s/^[^\\]*\\//;
$user =~ s/@.*$//;
$user =~ s/^host\/([^.]+).*$/$1\$/i;
return $user;
}

# evaluate_vlan_rules(user, &groups, ssid, [group-lookup-failed], [nas],
#		      [wochentag, minute])
# Wertet die Regeln in Perl aus (fuer die Vorschau). Gibt (regel, index,
# gescheitert) zurueck; bei gescheitert = 1 wird wegen der nicht moeglichen
# Gruppenabfrage abgelehnt.
sub evaluate_vlan_rules
{
my ($user, $groups, $ssid, $failed, $nas, $wday, $min) = @_;
if (!defined($wday)) {
	my @tm = localtime(time());
	($wday, $min) = ($tm[6], $tm[2]*60 + $tm[1]);
	}
$user = &account_name($user);
my %g = map { &fold_name($_), 1 } @$groups;
my @rules = &list_vlan_rules();
for(my $i=0; $i<@rules; $i++) {
	my $r = $rules[$i];
	next if ($r->{'ssid'} ne '' && $ssid !~ /:\Q$r->{'ssid'}\E$/i &&
		 lc($ssid) ne lc($r->{'ssid'}));
	next if ($r->{'nas'} ne '' &&
		 &nas_shortname($r->{'nas'}) ne &nas_shortname($nas));
	next if (!&rule_time_matches($r->{'time'}, $wday, $min));
	if ($r->{'type'} eq 'user') {
		return ($r, $i) if (lc($user) eq lc($r->{'value'}));
		}
	else {
		return ($r, $i, 1) if ($failed && &group_fail() eq 'reject');
		my @want = &rule_groups($r);
		return ($r, $i) if (@want && !grep { !$g{&fold_name($_)} } @want);
		}
	}
return (undef, -1);
}

# get_user_groups(user)
# Ermittelt die AD-Gruppen eines Benutzers per winbind. Gibt (&gruppen,
# gescheitert) zurueck, &gruppen ist undef bei unbekannten Benutzern.
sub get_user_groups
{
my ($user) = @_;
my $wbinfo = $config{'wbinfo'} || "wbinfo";
return (undef, 1) if (!&has_command($wbinfo));
return (undef, 1) if (&group_method() eq 'ldap' && &check_ldap_login());
my $out = &backquote_command(quotemeta($wbinfo)." --name-to-sid ".
			     quotemeta($user)." 2>/dev/null", 1);
my ($sid) = $out =~ /^(S-[\d\-]+)/;
if (!$sid) {
	# unbekannt oder kein DC erreichbar?
	&backquote_with_timeout(quotemeta($wbinfo)." --ping-dc 2>&1 </dev/null", 10, 1);
	return (undef, $? ? 1 : 0);
	}
# Vor der ersten Anmeldung kennt winbind nur die direkten Gruppen. Den
# vollstaendigen Satz wie bei der Anmeldung liefert tokenGroups im AD.
$out = "";
if (&has_command("net")) {
	$out = &backquote_with_timeout("net ads sid ".quotemeta($sid).
				       " tokenGroups memberOf primaryGroupID -P".
				       " 2>/dev/null </dev/null", 10, 1);
	}
my @sids = $out =~ /^tokenGroups:\s*(S-[\d\-]+)/mg;
if (@sids && &group_method() eq 'ldap') {
	# Die LDAP-Abfrage findet die primaere Gruppe nicht und verschachtelte
	# Gruppen nur, wenn das eingeschaltet ist
	if (!$config{'ldap_nested'}) {
		return ([ map { s/\\([0-9a-f]{2})/chr(hex($1))/gie; s/\\(.)/$1/g; $_ }
			     $out =~ /^memberOf:\s*CN=((?:\\.|[^,\\])+)/mgi ], 0);
		}
	my ($pg) = $out =~ /^primaryGroupID:\s*(\d+)/m;
	@sids = grep { !/^S-1-5-21-.*-\Q$pg\E$/ } @sids if ($pg);
	}
if (!@sids) {
	$out = &backquote_command(quotemeta($wbinfo)." --user-sids ".
				  quotemeta($sid)." 2>/dev/null", 1);
	@sids = grep { /^S-[\d\-]+$/ && $_ ne $sid } split(/\s+/, $out);
	}
my @groups;
foreach my $gsid (@sids) {
	my $n = &backquote_command(quotemeta($wbinfo)." --sid-to-name ".
				   quotemeta($gsid)." 2>/dev/null", 1);
	chomp($n);
	$n =~ s/\s+\d+$//;
	$n =~ s/^.*\\//;
	push(@groups, $n) if ($n ne '');
	}
return (\@groups, @groups ? 0 : 1);
}

#############################################################################
# AD / ntlm_auth
#############################################################################

sub mschap_file
{
return &raddb_file("mods-available/mschap");
}

# get_ntlm_auth()
# Liefert die aktive ntlm_auth-Zeile des mschap-Moduls (ohne Passwortaenderung)
sub get_ntlm_auth
{
my $lref = &read_file_lines(&mschap_file(), 1);
my ($b) = grep { $_->{'depth'} == 0 }
	       &find_blocks($lref, qr/^\s*(mschap)(?:\s+\S+)?\s*\{/);
return undef if (!$b);
my ($ln, $v) = &find_directive($lref, "ntlm_auth", $b->{'start'}, $b->{'end'});
return defined($ln) ? $v : undef;
}

# ntlm_auth_command()
# Erzeugt die empfohlene ntlm_auth-Zeile
sub ntlm_auth_command
{
my $cmd = ($config{'ntlm_auth'} || "/usr/bin/ntlm_auth").
	  " --request-nt-key --allow-mschapv2".
	  " --username=%{mschap:User-Name}";
$cmd .= " --domain=%{%{mschap:NT-Domain}:-".$config{'nt_domain'}."}"
	if ($config{'nt_domain'} ne '');
$cmd .= " --challenge=%{%{mschap:Challenge}:-00}".
	" --nt-response=%{%{mschap:NT-Response}:-00}";
return $cmd;
}

# set_ntlm_auth(command)
# Traegt die ntlm_auth-Zeile im Hauptblock des mschap-Moduls ein
sub set_ntlm_auth
{
my ($cmd) = @_;
my $file = &mschap_file();
&lock_file($file);
my $lref = &read_file_lines($file);
my ($b) = grep { $_->{'depth'} == 0 }
	       &find_blocks($lref, qr/^\s*(mschap)(?:\s+\S+)?\s*\{/);
&error($text{'ad_emschap'}) if (!$b);
my $quoted = "\"".$cmd."\"";
my ($ln) = &find_directive($lref, "ntlm_auth", $b->{'start'}, $b->{'end'});
if (defined($ln)) {
	$lref->[$ln] = "\tntlm_auth = ".$quoted;
	}
else {
	# Auskommentierte Vorlage ersetzen, sonst am Blockanfang einfuegen
	my $done = 0;
	for(my $i=$b->{'start'}+1; $i<$b->{'end'}; $i++) {
		if ($lref->[$i] =~ /^\s*#\s*ntlm_auth\s*=.*--request-nt-key/) {
			$lref->[$i] = "\tntlm_auth = ".$quoted;
			$done = 1;
			last;
			}
		}
	splice(@$lref, $b->{'start'}+1, 0, "\tntlm_auth = ".$quoted)
		if (!$done);
	}
&flush_file_lines($file);
&unlock_file($file);
}

# radius_user_in_group()
# Prueft, ob der RADIUS-Benutzer Mitglied der winbind-Gruppe ist
sub radius_user_in_group
{
my $grp = $config{'winbind_group'};
return undef if ($grp eq '');
my @gr = getgrnam($grp);
return undef if (!@gr);
my @pw = getpwnam($config{'radius_user'});
return 0 if (!@pw);
return 1 if ($pw[3] == $gr[2]);
return (grep { $_ eq $config{'radius_user'} } split(/\s+/, $gr[3])) ? 1 : 0;
}

# add_radius_user_to_group()
sub add_radius_user_to_group
{
my $out = &backquote_logged("usermod -a -G ".quotemeta($config{'winbind_group'}).
			    " ".quotemeta($config{'radius_user'})." 2>&1");
return $? ? $out : undef;
}

# winbind_status()
# Gibt die Ausgabe von "wbinfo -t" zurueck (ok, text)
sub winbind_status
{
my $wbinfo = $config{'wbinfo'} || "wbinfo";
return (0, $text{'ad_nowbinfo'}) if (!&has_command($wbinfo));
my $out = &backquote_with_timeout(quotemeta($wbinfo)." -t 2>&1", 10, 1);
my $ok = $out =~ /succeeded/i ? 1 : 0;
return ($ok, $out);
}

# dc_ntlm_auth()
# Wert von "ntlm auth" aus smb.conf, wenn dieser Server selbst ein
# Domaenencontroller ist, sonst undef
sub dc_ntlm_auth
{
return undef if (!&has_command("testparm"));
my $role = &backquote_command("testparm -s --parameter-name='server role'".
			      " 2>/dev/null </dev/null", 1);
return undef if ($role !~ /domain controller/i);
my $v = &backquote_command("testparm -s --parameter-name='ntlm auth'".
			   " 2>/dev/null </dev/null", 1);
$v =~ s/^\s+|\s+$//g;
return $v eq '' ? undef : $v;
}

#############################################################################
# EAP / Zertifikate
#############################################################################

sub eap_file
{
return &raddb_file("mods-available/eap");
}

our @eap_tls_keys = ( 'private_key_file', 'private_key_password',
		      'certificate_file', 'ca_file', 'tls_min_version' );

# get_eap_settings()
sub get_eap_settings
{
my $lref = &read_file_lines(&eap_file(), 1);
my %rv;
my ($eap) = grep { $_->{'depth'} == 0 }
		 &find_blocks($lref, qr/^\s*(eap)(?:\s+\S+)?\s*\{/);
return \%rv if (!$eap);
(undef, $rv{'default_eap_type'}) = &find_directive($lref, "default_eap_type",
						   $eap->{'start'}, $eap->{'end'});
my ($tls) = grep { $_->{'start'} > $eap->{'start'} &&
		   $_->{'end'} < $eap->{'end'} }
	    &find_blocks($lref, qr/^\s*(tls-config)\s+(\S+)\s*\{/);
if ($tls) {
	foreach my $k (@eap_tls_keys) {
		(undef, $rv{$k}) = &find_directive($lref, $k, $tls->{'start'},
						   $tls->{'end'});
		}
	$rv{'tls_block'} = $tls->{'match'}->[1];
	}
my ($peap) = grep { $_->{'start'} > $eap->{'start'} &&
		    $_->{'end'} < $eap->{'end'} }
	     &find_blocks($lref, qr/^\s*(peap)\s*\{/);
$rv{'peap'} = $peap ? 1 : 0;
return \%rv;
}

# save_eap_settings(&settings)
sub save_eap_settings
{
my ($s) = @_;
my $file = &eap_file();
&lock_file($file);
my $lref = &read_file_lines($file);
my ($eap) = grep { $_->{'depth'} == 0 }
		 &find_blocks($lref, qr/^\s*(eap)(?:\s+\S+)?\s*\{/);
&error($text{'eap_eblock'}) if (!$eap);
my ($tls) = grep { $_->{'start'} > $eap->{'start'} &&
		   $_->{'end'} < $eap->{'end'} }
	    &find_blocks($lref, qr/^\s*(tls-config)\s+(\S+)\s*\{/);
&error($text{'eap_etls'}) if (!$tls);
# Zuerst die Direktiven im tls-Block (spaetere Zeilen), dann default_eap_type
foreach my $k (@eap_tls_keys) {
	next if (!exists($s->{$k}));
	my $v = $s->{$k};
	my $val = $k eq 'tls_min_version' ? "\"$v\"" :
		  $v =~ /^[\w.\-\/\$\{\}]+$/ && $k ne 'private_key_password' ?
			$v : &quote_conf_value($v);
	&set_directive($lref, $k, $val, $tls->{'start'}, $tls->{'end'});
	}
# tls_max_version (Vorgabe 1.2) darf nicht unter der Mindestversion liegen.
# Eine dafuer angehobene Obergrenze wird spaeter wieder zurueckgenommen.
if ($s->{'tls_min_version'}) {
	my $mark = "\t# wegen tls_min_version (Webmin)";
	($tls) = grep { $_->{'start'} > $eap->{'start'} }
		      &find_blocks($lref, qr/^\s*(tls-config)\s+(\S+)\s*\{/);
	my ($ln, $max) = &find_directive($lref, 'tls_max_version',
					 $tls->{'start'}, $tls->{'end'});
	$max = "1.2" if (!defined($ln) || $lref->[$ln] =~ /\Q$mark\E$/);
	my $new = $max < $s->{'tls_min_version'} ?
			"\"$s->{'tls_min_version'}\"".$mark : "\"$max\"";
	&set_directive($lref, 'tls_max_version', $new, $tls->{'start'}, $tls->{'end'})
		if (defined($ln) || $new =~ /\Q$mark\E$/);
	}
if ($s->{'default_eap_type'}) {
	&set_directive($lref, "default_eap_type", $s->{'default_eap_type'},
		       $eap->{'start'}, $eap->{'end'});
	}
&flush_file_lines($file);
&unlock_file($file);
}

# expand_raddb_path(path)
# Ersetzt die ueblichen FreeRADIUS-Variablen in Pfaden
sub expand_raddb_path
{
my ($p) = @_;
my $raddb = $config{'raddb'};
$p =~ s/\$\{(certdir|cadir)\}/$raddb\/certs/g;
$p =~ s/\$\{(confdir|raddbdir)\}/$raddb/g;
return $p;
}

# cert_info(file)
# Liefert Infos zu einem Zertifikat: subject, issuer, notafter, days, error
sub cert_info
{
my ($file) = @_;
my $path = &expand_raddb_path($file);
return { 'error' => $text{'eap_nofile'} } if (!-r $path);
my $openssl = $config{'openssl'} || "openssl";
my $out = &backquote_command(quotemeta($openssl)." x509 -noout -subject -issuer".
			     " -enddate -startdate -in ".quotemeta($path).
			     " 2>&1", 1);
return { 'error' => $out } if ($?);
my %rv;
$rv{'subject'} = $1 if ($out =~ /^subject\s*=\s*(.*)$/m);
$rv{'issuer'} = $1 if ($out =~ /^issuer\s*=\s*(.*)$/m);
$rv{'notafter'} = $1 if ($out =~ /^notAfter\s*=\s*(.*)$/m);
$rv{'notbefore'} = $1 if ($out =~ /^notBefore\s*=\s*(.*)$/m);
my $ck = &backquote_command(quotemeta($openssl)." x509 -noout -checkend 0 -in ".
			    quotemeta($path)." 2>&1", 1);
$rv{'expired'} = $? ? 1 : 0;
$ck = &backquote_command(quotemeta($openssl)." x509 -noout -checkend 2592000".
			 " -in ".quotemeta($path)." 2>&1", 1);
$rv{'expiring'} = $? ? 1 : 0;
my $cnt = () = &read_file_contents($path) =~ /BEGIN CERTIFICATE/g;
$rv{'count'} = $cnt;
my $san = &backquote_command(quotemeta($openssl)." x509 -noout -ext subjectAltName".
			     " -in ".quotemeta($path)." 2>/dev/null", 1);
my @names = $san =~ /DNS:([^,\s]+)/g;
$rv{'names'} = \@names;
return \%rv;
}

# check_key_matches(certfile, keyfile, password)
# Gibt 1 zurueck, wenn der private Schluessel zum Zertifikat passt, 0 wenn
# nicht, undef wenn die Pruefung nicht moeglich war.
sub check_key_matches
{
my ($cert, $key, $pass) = @_;
$cert = &expand_raddb_path($cert);
$key = &expand_raddb_path($key);
return undef if (!-r $cert || !-r $key);
my $openssl = $config{'openssl'} || "openssl";
my $c = &backquote_command(quotemeta($openssl)." x509 -noout -pubkey -in ".
			   quotemeta($cert)." 2>/dev/null", 1);
return undef if ($? || !$c);
local $ENV{'FR_KEY_PASS'} = $pass;
my $k = &backquote_command(quotemeta($openssl)." pkey -pubout -in ".
			   quotemeta($key)." -passin env:FR_KEY_PASS".
			   " 2>/dev/null", 1);
return undef if ($? || !$k);
return $c eq $k ? 1 : 0;
}

#############################################################################
# Let's Encrypt
#
# FreeRADIUS laeuft als eigener Benutzer und kann die nur fuer root lesbaren
# Schluessel unter /etc/letsencrypt nicht lesen. Das Modul kopiert daher das
# gewaehlte Zertifikat nach raddb/certs/letsencrypt (root:<radius-gruppe>,
# 0640). Ein Sync-Skript haelt die Kopie aktuell; es wird von certbot nach
# jeder Erneuerung (deploy-Hook) und zusaetzlich taeglich per Cron aufgerufen
# und startet FreeRADIUS nur neu, wenn sich etwas geaendert hat.
#############################################################################

# le_live_dir()
sub le_live_dir
{
my $d = $config{'le_dir'} || "/etc/letsencrypt";
return -d "$d/live" ? "$d/live" : $d;
}

# list_le_certs()
# Liefert alle Zertifikate mit Kette und Schluessel: die von certbot
# (Lineages unter le_dir/live) und die des Webmin-Moduls acme-cert (unter
# acme_dir, Schluessel key.pem). Namen von acme-cert beginnen mit "acme:".
sub list_le_certs
{
my @rv;
my $live = &le_live_dir();
if (opendir(my $dh, $live)) {
	foreach my $n (sort readdir($dh)) {
		next if ($n =~ /^\./);
		my $d = "$live/$n";
		next if (!-d $d || !-r "$d/fullchain.pem" || !-r "$d/privkey.pem");
		push(@rv, &le_cert_entry($n, $d, 'privkey.pem', 'certbot'));
		}
	closedir($dh);
	}
my $acme = &acme_cert_dir();
if ($acme && opendir(my $dh, $acme)) {
	foreach my $n (sort readdir($dh)) {
		next if ($n =~ /^\./);
		my $d = "$acme/$n";
		next if (!-d $d || !-r "$d/fullchain.pem" || !-r "$d/key.pem");
		push(@rv, &le_cert_entry("acme:$n", $d, 'key.pem', 'acme'));
		}
	closedir($dh);
	}
return @rv;
}

# le_cert_entry(name, dir, key-file-name, type)
sub le_cert_entry
{
my ($name, $d, $key, $type) = @_;
my $ci = &cert_info("$d/fullchain.pem");
$ci->{'name'} = $name;
$ci->{'dir'} = $d;
$ci->{'key'} = $key;
$ci->{'type'} = $type;
$ci->{'has_chain'} = -r "$d/chain.pem" ? 1 : 0;
return $ci;
}

# acme_cert_dir()
# Ablage der Zertifikate des Moduls acme-cert, falls vorhanden
sub acme_cert_dir
{
my $d = $config{'acme_dir'} || "/etc/ssl/acme-cert";
return -d $d ? $d : undef;
}

# le_source(name)
# Verzeichnis, Name der Schluesseldatei und Typ der gewaehlten Quelle
sub le_source
{
my ($name) = @_;
$name = $config{'le_domain'} if (!defined($name));
if ($name =~ /^acme:(.+)$/) {
	my $d = ($config{'acme_dir'} || "/etc/ssl/acme-cert")."/$1";
	return ($d, 'key.pem', 'acme');
	}
return (&le_live_dir()."/".$name, 'privkey.pem', 'certbot');
}

sub le_target_dir
{
return &raddb_file("certs/letsencrypt");
}

sub le_sync_script
{
return &raddb_file("webmin-le-sync.sh");
}

sub le_cron_file
{
return "/etc/cron.daily/webmin-freeradius-cert";
}

# le_hook_file()
# Aufruf nach jeder Erneuerung: deploy-Hook von certbot bzw. Hook-Ordner von
# acme-cert (nur wenn das jeweilige Verzeichnis existiert)
sub le_hook_file
{
my (undef, undef, $type) = &le_source();
if ($type eq 'acme') {
	my $d = "/etc/webmin/acme-cert";
	return -d $d ? "$d/hooks.d/webmin-freeradius" : undef;
	}
my $d = ($config{'le_dir'} || "/etc/letsencrypt")."/renewal-hooks/deploy";
return -d $d ? "$d/webmin-freeradius" : undef;
}

# le_all_hook_files()
# Hooks beider Quellen (zum Aufraeumen beim Wechsel)
sub le_all_hook_files
{
return grep { -e $_ || -l $_ }
	(($config{'le_dir'} || "/etc/letsencrypt")."/renewal-hooks/deploy/webmin-freeradius",
	 "/etc/webmin/acme-cert/hooks.d/webmin-freeradius");
}

# le_files()
# Alle Dateien, die beim Einrichten von Let's Encrypt angelegt werden
sub le_files
{
my %seen;
return grep { $_ && !$seen{$_}++ }
	( &le_sync_script(), &le_cron_file(), &le_hook_file(), &le_all_hook_files() );
}

# le_eap_settings(&cert)
# Die EAP-Einstellungen fuer die Kopie des Zertifikats
sub le_eap_settings
{
my ($ci) = @_;
my $t = &le_target_dir();
return { 'certificate_file' => "$t/fullchain.pem",
	 'private_key_file' => "$t/privkey.pem",
	 'private_key_password' => '',
	 'ca_file' => $ci->{'has_chain'} ? "$t/chain.pem"
					 : "/etc/ssl/certs/ca-certificates.crt" };
}

# generate_le_sync_script(source-dir, [key-file-name])
sub generate_le_sync_script
{
my ($src, $key) = @_;
my %v = ( 'SRC' => $src, 'KEY' => $key || 'privkey.pem', 'DST' => &le_target_dir(),
	  'GROUP' => $config{'radius_group'}, 'RADIUSD' => $config{'radiusd'},
	  'RADDB' => $config{'raddb'}, 'SERVICE' => $config{'service'} );
my $vars = join("", map { my $x = $v{$_}; $x =~ s/'//g; "$_='$x'\n" }
		       ('SRC', 'KEY', 'DST', 'GROUP', 'RADIUSD', 'RADDB', 'SERVICE'));
return <<EOF . $vars . <<'EOF2';
#!/bin/sh
# $GEN_MARKER
#
# Kopiert das Let's-Encrypt-Zertifikat fuer FreeRADIUS (lesbar fuer die
# Gruppe des RADIUS-Dienstes) und startet FreeRADIUS neu, wenn es sich
# geaendert hat. Aufruf nach jeder Erneuerung (Hook von certbot bzw.
# acme-cert) und taeglich per Cron.
#   --no-restart   nur kopieren
#   --force        auch ohne Aenderung pruefen und neu starten
EOF
# Quelle -> Kopie (der Schluessel heisst in der Kopie immer privkey.pem)
FILES='fullchain.pem privkey.pem chain.pem'
src() { if [ "$1" = privkey.pem ]; then echo "$SRC/$KEY"; else echo "$SRC/$1"; fi; }
log() { logger -t webmin-freeradius "$*" 2>/dev/null; echo "$*"; }

if [ ! -r "$SRC/fullchain.pem" ] || [ ! -r "$SRC/$KEY" ]; then
	log "Zertifikat nicht gefunden: $SRC"
	exit 1
fi
umask 027
mkdir -p "$DST" && chgrp "$GROUP" "$DST" && chmod 750 "$DST" || exit 1

changed=0
for f in $FILES; do
	[ -r "$(src $f)" ] || continue
	if ! cmp -s "$(src $f)" "$DST/$f"; then
		changed=1
	fi
done
[ "$changed" = 1 ] || [ "$1" = "--force" ] || exit 0

# Alte Dateien sichern, neue Dateien atomar einspielen
for f in $FILES; do
	[ -f "$DST/$f" ] && cp -p "$DST/$f" "$DST/$f.bak"
	if [ -r "$(src $f)" ]; then
		cp -L "$(src $f)" "$DST/$f.new" && chgrp "$GROUP" "$DST/$f.new" &&
		chmod 640 "$DST/$f.new" && mv -f "$DST/$f.new" "$DST/$f" || exit 1
	fi
done

if [ "$1" = "--no-restart" ]; then
	rm -f "$DST"/*.bak
	log "Zertifikat nach $DST kopiert"
	exit 0
fi

if "$RADIUSD" -XC -d "$RADDB" >/dev/null 2>&1; then
	rm -f "$DST"/*.bak
	if command -v systemctl >/dev/null 2>&1; then
		if systemctl is-active --quiet "$SERVICE"; then
			systemctl restart "$SERVICE" && log "Zertifikat aktualisiert, FreeRADIUS neu gestartet"
		else
			log "Zertifikat aktualisiert (FreeRADIUS laeuft nicht)"
		fi
	else
		service "$SERVICE" restart && log "Zertifikat aktualisiert, FreeRADIUS neu gestartet"
	fi
else
	# Neues Zertifikat wird nicht akzeptiert: alten Stand wiederherstellen
	for f in $FILES; do
		[ -f "$DST/$f.bak" ] && mv -f "$DST/$f.bak" "$DST/$f"
	done
	log "FEHLER: Konfigurationstest mit neuem Zertifikat fehlgeschlagen - altes Zertifikat bleibt aktiv"
	exit 1
fi
exit 0
EOF2
}

# setup_le(&cert)
# Schreibt Sync-Skript, Cron-Job und certbot-Hook und kopiert das Zertifikat
# (ohne Neustart). Gibt bei Fehler die Ausgabe zurueck.
sub setup_le
{
my ($ci) = @_;
$config{'le_domain'} = $ci->{'name'};	# bestimmt den passenden Hook
my $script = &le_sync_script();
&write_generated_file($script, &generate_le_sync_script($ci->{'dir'}, $ci->{'key'}), 0700);
chown(0, 0, $script);
(my $qs = $script) =~ s/'//g;
my $caller = "#!/bin/sh\n# $GEN_MARKER\nexec '$qs' \"\$\@\"\n";
&write_generated_file(&le_cron_file(), $caller, 0755);
chown(0, 0, &le_cron_file());
my $hook = &le_hook_file();
foreach my $h (&le_all_hook_files()) {
	&unlink_file($h) if (!$hook || $h ne $hook);
	}
if ($hook) {
	(my $hd = $hook) =~ s/\/[^\/]+$//;
	&make_dir($hd, 0755) if (!-d $hd);
	&write_generated_file($hook, $caller, 0755);
	chown(0, 0, $hook);
	}
my $out = &backquote_logged(quotemeta($script)." --no-restart 2>&1 </dev/null");
return $? ? ($out || "exit ".($? >> 8)) : undef;
}

# remove_le()
# Entfernt Sync-Skript, Cron-Job und Hook (die Zertifikatskopie bleibt)
sub remove_le
{
foreach my $f (&le_files()) {
	&unlink_file($f) if (-e $f || -l $f);
	}
}

# le_status()
# Prueft, ob die Kopie aktuell ist und Hook/Cron vorhanden sind
sub le_status
{
my %rv;
my ($src, $key, $type) = &le_source();
$rv{'source'} = $src;
$rv{'type'} = $type;
$rv{'source_ok'} = -r "$src/fullchain.pem" && -r "$src/$key" ? 1 : 0;
my $dst = &le_target_dir();
$rv{'insync'} = $rv{'source_ok'} &&
		&read_file_contents("$src/fullchain.pem") eq
		&read_file_contents("$dst/fullchain.pem") ? 1 : 0;
$rv{'script'} = -x &le_sync_script() ? 1 : 0;
$rv{'cron'} = -x &le_cron_file() ? 1 : 0;
my $hook = &le_hook_file();
$rv{'hook'} = $hook && -x $hook ? 1 : 0;
$rv{'certbot'} = $hook ? 1 : 0;	# Hook-Verzeichnis vorhanden
my @st = stat("$dst/fullchain.pem");
$rv{'copied'} = $st[9];
return \%rv;
}

#############################################################################
# Synchronisierung mit weiteren RADIUS-Servern (Webmin-RPC)
#
# Synchronisiert werden die RADIUS-Clients (ausser Loopback-Clients wie
# localhost, die je Server lokal bleiben) und die VLAN-Regeln samt
# Standardaktion. Die Gegenstellen werden im Modul "Webmin-Server-Index" mit
# Login eingetragen; auf ihnen muss dieses Modul ebenfalls installiert sein.
# Der Server, auf dem gespeichert wird, gibt den Stand vor (Spiegelung).
#############################################################################

our @sync_client_attrs = grep { $_ ne 'ipv4addr' && $_ ne 'ipv6addr' }
			      @client_attrs;

# is_local_client(&client)
# Loopback-Clients werden nicht synchronisiert
sub is_local_client
{
my ($c) = @_;
my $a = &client_address($c);
return $a =~ /^127\./ || $a =~ /^::1(\/128)?$/ || $a eq 'localhost' ? 1 : 0;
}

# get_sync_data()
# Liefert den zu synchronisierenden Stand
sub get_sync_data
{
my @clients;
foreach my $c (&list_clients()) {
	next if (&is_local_client($c));
	my %a = map { $_, $c->{'attrs'}->{$_} } @sync_client_attrs;
	$a{'ipaddr'} = &client_address($c);
	push(@clients, { 'name' => $c->{'name'}, 'comment' => $c->{'comment'},
			 'attrs' => \%a });
	}
my @rules = map { { %$_ } } &list_vlan_rules();
# Format 2 lehnen Module vor 1.8 ab: sie wuerden die neuen Bedingungen
# weglassen und die Regeln dann immer anwenden
my $new = grep { $_->{'time'} ne '' || $_->{'nas'} ne '' ||
		 &rule_groups($_) > 1 } @rules;
return { 'format' => $new ? 2 : 1,
	 'clients' => \@clients,
	 'vlan_rules' => \@rules,
	 'vlan_default' => $config{'vlan_default'} || 'none',
	 'vlan_default_id' => $config{'vlan_default_id'},
	 'vlan_groupfail' => &group_fail() };
}

# sync_digest([&data])
# Pruefsumme des zu synchronisierenden Stands (zum Vergleich der Server)
sub sync_digest
{
my ($d) = @_;
$d ||= &get_sync_data();
my @parts;
foreach my $c (sort { $a->{'name'} cmp $b->{'name'} } @{$d->{'clients'}}) {
	push(@parts, join("\0", "client", $c->{'name'}, $c->{'comment'},
			  map { $_."=".$c->{'attrs'}->{$_} } @sync_client_attrs));
	}
foreach my $r (@{$d->{'vlan_rules'}}) {
	push(@parts, join("\0", "rule", map { $r->{$_} }
			  ('type', 'value', 'ssid', 'action', 'vlan', 'comment'),
			  # nur wenn benutzt, damit die Pruefsumme sonst zu
			  # aelteren Modulversionen passt
			  $r->{'time'} ne '' || $r->{'nas'} ne '' ? ('time', 'nas') : ()));
	}
push(@parts, join("\0", "default", $d->{'vlan_default'},
		  $d->{'vlan_default_id'},
		  $d->{'vlan_groupfail'} eq 'continue' ? ('continue') : ()));
eval "use Digest::MD5";
return $@ ? join("\n", @parts) : Digest::MD5::md5_hex(join("\n", @parts));
}

# get_sync_status()
# Wird per RPC aufgerufen: Pruefsumme, Modulversion und Anzahl
sub get_sync_status
{
my $d = &get_sync_data();
my %minfo = &get_module_info($module_name);
return { 'digest' => &sync_digest($d),
	 'version' => $minfo{'version'},
	 'clients' => scalar(@{$d->{'clients'}}),
	 'rules' => scalar(@{$d->{'vlan_rules'}}),
	 'running' => &is_freeradius_running() };
}

# client_differs(&old-client, &sync-client)
sub client_differs
{
my ($old, $c) = @_;
return 1 if ($old->{'comment'} ne $c->{'comment'});
return 1 if (&client_address($old) ne $c->{'attrs'}->{'ipaddr'});
foreach my $k (@sync_client_attrs) {
	next if ($k eq 'ipaddr');
	return 1 if ($old->{'attrs'}->{$k} ne $c->{'attrs'}->{$k});
	}
return 0;
}

# apply_sync_data(&data)
# Wird per RPC auf der Gegenstelle aufgerufen. Spiegelt Clients und
# VLAN-Regeln, prueft die Konfiguration (mit Ruecksetzung bei Fehlern) und
# startet FreeRADIUS ggf. neu. Gibt undef bei Erfolg, sonst den Fehler zurueck.
sub apply_sync_data
{
my ($d) = @_;
return "Ungueltige Daten" if (ref($d) ne 'HASH' || $d->{'format'} !~ /^[12]$/);
# Sender vor 1.8 kennen die Einstellung nicht
$d->{'vlan_groupfail'} = &group_fail() if (!defined($d->{'vlan_groupfail'}));
local $main::error_must_die = 1;
my $err = &check_freeradius();
return $err if ($err);
my $cfile = &get_clients_file();
my $bak = &backup_files($cfile, &backend_files(), &vlan_rules_file());
my %oldconfig = %config;
my $changed = 0;
eval {
	# Clients spiegeln
	&lock_file($cfile);
	my %want = map { $_->{'name'}, $_ } @{$d->{'clients'}};
	foreach my $c (&list_clients()) {
		next if (&is_local_client($c) || $want{$c->{'name'}});
		my ($cur) = grep { $_->{'name'} eq $c->{'name'} } &list_clients();
		&delete_client($cur);
		$changed++;
		}
	foreach my $w (@{$d->{'clients'}}) {
		$w->{'name'} =~ /^[A-Za-z0-9][\w.\-]*$/ || die "Ungueltiger Client-Name\n";
		my ($cur) = grep { $_->{'name'} eq $w->{'name'} } &list_clients();
		next if ($cur && !&client_differs($cur, $w));
		my %attrs = %{$w->{'attrs'}};
		$attrs{'ipv4addr'} = $attrs{'ipv6addr'} = '';
		&save_client($cur, { 'name' => $w->{'name'},
				     'comment' => $w->{'comment'},
				     'attrs' => \%attrs });
		$changed++;
		}
	&unlock_file($cfile);

	# VLAN-Regeln
	foreach my $r (@{$d->{'vlan_rules'}}) {
		$r->{'type'} =~ /^(group|user)$/ &&
		$r->{'action'} =~ /^(vlan|reject)$/ &&
		$r->{'vlan'} =~ /^\d{0,4}$/ && $r->{'value'} ne '' &&
		$r->{'nas'} =~ /^[\w.\-]*$/ &&
		($r->{'time'} eq '' || &parse_rule_time($r->{'time'})) ||
			die "Ungueltige VLAN-Regel\n";
		}
	$d->{'vlan_default'} =~ /^(none|vlan|reject)$/ &&
	    $d->{'vlan_default_id'} =~ /^\d{0,4}$/ &&
	    $d->{'vlan_groupfail'} =~ /^(reject|continue)$/ ||
		die "Ungueltige VLAN-Standardaktion\n";
	my $newd = { %$d, 'clients' => [ ] };
	my $oldd = { %{&get_sync_data()}, 'clients' => [ ] };
	if (&sync_digest($newd) ne &sync_digest($oldd) ||
	    # auch nach Modul-Updates und geaenderten Kurznamen neu erzeugen
	    @{$d->{'vlan_rules'}} && !&vlan_policy_current($d->{'vlan_rules'})) {
		&save_vlan_rules($d->{'vlan_rules'});
		$config{'vlan_default'} = $d->{'vlan_default'};
		$config{'vlan_default_id'} = $d->{'vlan_default_id'};
		$config{'vlan_groupfail'} = $d->{'vlan_groupfail'};
		&write_vlan_policy();
		&add_inner_call() if (!&has_inner_call());
		$changed++;
		}
	};
if ($@) {
	my $e = $@;
	&restore_files($bak);
	%config = %oldconfig;
	$e =~ s/<[^>]*>//g;
	return $e;
	}
return undef if (!$changed);
my ($ok, $out) = &test_config();
if (!$ok) {
	&restore_files($bak);
	%config = %oldconfig;
	return $text{'apply_echeck'}."\n".&config_error_excerpt($out);
	}
&lock_file("$module_config_directory/config");
&save_module_config();
&unlock_file("$module_config_directory/config");
my $rerr;
eval { &restart_if_running(); };
if ($@) {
	($rerr = $@) =~ s/<[^>]*>//g;
	return $rerr;
	}
&webmin_log("sync", "remote");
return undef;
}

# list_sync_candidates()
# Server aus dem Webmin-Server-Index, die per RPC erreichbar sind
sub list_sync_candidates
{
&foreign_installed("servers") || return ();
&foreign_require("servers", "servers-lib.pl");
return grep { $_->{'user'} || $_->{'sameuser'} }
	    &servers::list_servers_sorted();
}

# list_sync_servers()
# Die fuer die Synchronisierung ausgewaehlten Server
sub list_sync_servers
{
my %want = map { $_, 1 } split(/\s+/, $config{'sync_servers'});
return grep { $want{$_->{'id'}} } &list_sync_candidates();
}

our $sync_rpc_error;
sub sync_rpc_error_handler
{
$sync_rpc_error = join("", @_);
}

# remote_sync_call(&server, function, [args])
# Ruft eine Funktion dieses Moduls auf der Gegenstelle auf.
# Gibt (ergebnis, fehler) zurueck.
sub remote_sync_call
{
my ($s, $func, @args) = @_;
$sync_rpc_error = undef;
&remote_error_setup(\&sync_rpc_error_handler);
my $rv;
eval {
	local $main::error_must_die = 1;
	if (!&remote_foreign_check($s, $module_name)) {
		$sync_rpc_error ||= $text{'sync_enomodule'};
		die "\n";
		}
	&remote_foreign_require($s, $module_name, "freeradius-lib.pl");
	die "\n" if ($sync_rpc_error);
	$rv = &remote_foreign_call($s, $module_name, $func, @args);
	};
my $err = $sync_rpc_error;
if (!$err && $@ && $@ ne "\n") {
	$err = $@;
	}
&remote_error_setup(undef);
$err =~ s/<[^>]*>//g if ($err);
return ($rv, $err);
}

# sync_to_servers([&servers])
# Uebertraegt den lokalen Stand an alle Sync-Server. Gibt eine Liste von
# [ server, fehler|undef ] zurueck.
sub sync_to_servers
{
my ($servers) = @_;
my @servers = $servers ? @$servers : &list_sync_servers();
my $data = &get_sync_data();
my @rv;
foreach my $s (@servers) {
	my ($res, $err) = &remote_sync_call($s, "apply_sync_data", $data);
	$res = $text{'sync_eoldversion'} if ($res eq "Ungueltige Daten");
	push(@rv, [ $s, $err || $res ]);
	}
&webmin_log("sync", "push", undef, { 'servers' => scalar(@servers) })
	if (@servers);
return @rv;
}

# server_label(&server)
sub server_label
{
my ($s) = @_;
return $s->{'desc'} ? "$s->{'desc'} ($s->{'host'})" : $s->{'host'};
}

# finish_with_sync(redirect-url)
# Nach dem lokalen Speichern: automatisch synchronisieren (falls aktiviert)
# und weiterleiten bzw. bei Fehlern eine Seite mit den Problemen zeigen.
sub finish_with_sync
{
my ($url) = @_;
if ($config{'sync_auto'} && $config{'sync_servers'} ne '') {
	my @res = &sync_to_servers();
	my @failed = grep { $_->[1] } @res;
	if (@failed) {
		&ui_print_header(undef, $text{'sync_title'}, "");
		print &ui_alert_box($text{'sync_partial'}, 'warn');
		&print_sync_results(\@res);
		&ui_print_footer($url, $text{'sync_continue'});
		return;
		}
	}
&redirect($url);
}

# print_sync_results(&results)
sub print_sync_results
{
my ($res) = @_;
print &ui_columns_start([ $text{'sync_server'}, $text{'sync_result'} ]);
foreach my $r (@$res) {
	print &ui_columns_row([
		&html_escape(&server_label($r->[0])),
		$r->[1] ? "<font color=red>".&html_escape($r->[1])."</font>"
			: "<font color=green>$text{'sync_ok'}</font>" ]);
	}
print &ui_columns_end();
}

#############################################################################
# Logging
#############################################################################

sub radiusd_conf_file
{
return &raddb_file("radiusd.conf");
}

# get_auth_logging()
# Liefert den Wert von "auth" im log-Abschnitt von radiusd.conf
sub get_auth_logging
{
my $lref = &read_file_lines(&radiusd_conf_file(), 1);
my ($b) = grep { $_->{'depth'} == 0 }
	       &find_blocks($lref, qr/^\s*(log)\s*\{/);
return undef if (!$b);
my (undef, $v) = &find_directive($lref, "auth", $b->{'start'}, $b->{'end'});
return $v;
}

# set_auth_logging(yes|no)
sub set_auth_logging
{
my ($v) = @_;
my $file = &radiusd_conf_file();
&lock_file($file);
my $lref = &read_file_lines($file);
my ($b) = grep { $_->{'depth'} == 0 }
	       &find_blocks($lref, qr/^\s*(log)\s*\{/);
&error($text{'log_eblock'}) if (!$b);
&set_directive($lref, "auth", $v, $b->{'start'}, $b->{'end'});
&flush_file_lines($file);
&unlock_file($file);
}

# tail_log(lines)
sub tail_log
{
my ($n) = @_;
my $file = $config{'log_file'};
return undef if (!-r $file);
my $out = &backquote_command("tail -n ".int($n)." ".quotemeta($file).
			     " 2>/dev/null", 1);
return [ split(/\r?\n/, $out) ];
}

#############################################################################
# Tests
#############################################################################

# radclient_escape(string)
sub radclient_escape
{
my ($s) = @_;
$s =~ s/(["\\])/\\$1/g;
return "\"".$s."\"";
}

# run_radclient(user, pass, method, server, port, secret, called-station-id)
# Fuehrt eine Testanmeldung mit radclient durch. Gibt (ok, ausgabe) zurueck.
sub run_radclient
{
my ($user, $pass, $method, $server, $port, $secret, $csi) = @_;
my $radclient = $config{'radclient'} || "radclient";
my $in = &transname();
my $sec = &transname();
my $attr = $method eq 'chap' ? 'CHAP-Password' :
	   $method eq 'mschap' ? 'MS-CHAP-Password' : 'User-Password';
my $data = "User-Name = ".&radclient_escape($user)."\n".
	   "$attr = ".&radclient_escape($pass)."\n".
	   "NAS-IP-Address = 127.0.0.1\n".
	   "Message-Authenticator = 0x00\n";
$data .= "Called-Station-Id = ".&radclient_escape($csi)."\n" if ($csi ne '');
&open_tempfile(my $fh, ">$in", 0, 1);
&print_tempfile($fh, $data);
&close_tempfile($fh);
chmod(0600, $in);
&open_tempfile(my $sh, ">$sec", 0, 1);
&print_tempfile($sh, $secret."\n");
&close_tempfile($sh);
chmod(0600, $sec);
my $out = &backquote_with_timeout(quotemeta($radclient)." -x -r 1 -t 5 -S ".
				  quotemeta($sec)." -f ".quotemeta($in)." ".
				  quotemeta("$server:$port")." auth 2>&1", 20);
&unlink_file($in);
&unlink_file($sec);
my $ok = $out =~ /Received Access-Accept/i ? 1 :
	 $out =~ /Received Access-Reject/i ? 0 : undef;
return ($ok, $out);
}

# run_eapol_test(user, pass, server, port, secret, called-station-id)
sub run_eapol_test
{
my ($user, $pass, $server, $port, $secret, $csi) = @_;
my $conf = &transname();
# wpa_supplicant kennt in Strings keine Escapes: die Identitaet wird daher
# hexadezimal uebergeben, das Passwort darf keine Anfuehrungszeichen enthalten
my $data = "network={\n".
	   "\tkey_mgmt=WPA-EAP\n".
	   "\teap=PEAP\n".
	   "\tidentity=".unpack("H*", $user)."\n".
	   "\tanonymous_identity=\"anonymous\"\n".
	   "\tpassword=\"".$pass."\"\n".
	   "\tphase1=\"peaplabel=0\"\n".
	   "\tphase2=\"auth=MSCHAPV2\"\n".
	   "}\n";
&open_tempfile(my $fh, ">$conf", 0, 1);
&print_tempfile($fh, $data);
&close_tempfile($fh);
chmod(0600, $conf);
my $cmd = quotemeta($config{'eapol_test'} || "eapol_test").
	  " -c ".quotemeta($conf)." -a ".quotemeta($server).
	  " -p ".int($port || 1812)." -s ".quotemeta($secret)." -r 0 -t 10";
$cmd .= " -N ".quotemeta("30:s:$csi") if ($csi ne '');
my $out = &backquote_with_timeout("$cmd 2>&1", 30);
&unlink_file($conf);
# FAILURE meldet eapol_test auch, wenn der Server gar nicht antwortet
my $ok = $out =~ /^SUCCESS\s*$/m ? 1 :
	 $out !~ /Received RADIUS message/i ? undef :
	 $out =~ /^FAILURE\s*$/m ? 0 : undef;
return ($ok, $out);
}

# run_ntlm_test(user, pass)
# Prueft Benutzername/Passwort direkt mit ntlm_auth (squid-basic-Protokoll,
# damit das Passwort nicht in der Prozessliste erscheint)
sub run_ntlm_test
{
my ($user, $pass) = @_;
my $ntlm = $config{'ntlm_auth'} || "ntlm_auth";
my $in = &transname();
my $u = $user;
my $dom;
if ($u =~ /^([^\\]+)\\(.+)$/) {
	($dom, $u) = ($1, $2);
	}
$dom = $config{'nt_domain'} if ($dom eq '' && $config{'nt_domain'} ne '');
&open_tempfile(my $fh, ">$in", 0, 1);
&print_tempfile($fh, &urlize($u)." ".&urlize($pass)."\n");
&close_tempfile($fh);
chmod(0600, $in);
my $cmd = quotemeta($ntlm)." --helper-protocol=squid-2.5-basic";
$cmd .= " --domain=".quotemeta($dom) if ($dom ne '');
my $out = &backquote_with_timeout("$cmd < ".quotemeta($in)." 2>&1", 15);
&unlink_file($in);
my $ok = $out =~ /^OK/m ? 1 : $out =~ /^ERR/m ? 0 : undef;
return ($ok, $out);
}

# localhost_secret()
# Liefert das Secret des Clients fuer 127.0.0.1 (fuer Tests)
sub localhost_secret
{
foreach my $c (&list_clients()) {
	my $a = &client_address($c);
	return $c->{'attrs'}->{'secret'}
		if ($a eq '127.0.0.1' || $a eq '127.0.0.1/32' ||
		    $c->{'name'} eq 'localhost');
	}
return undef;
}

#############################################################################
# Hinweise fuer die Startseite
#############################################################################

# get_warnings()
# Liefert eine Liste von [ typ, text ] mit Konfigurationshinweisen
sub get_warnings
{
my @rv;
my $ntlm = &get_ntlm_auth();
if (!defined($ntlm)) {
	push(@rv, [ 'warn', $text{'warn_nontlm'} ]);
	}
elsif ($ntlm =~ /\/path\/to\//) {
	push(@rv, [ 'warn', $text{'warn_ntlmpath'} ]);
	}
if (defined($ntlm) && &radius_user_in_group() eq '0') {
	push(@rv, [ 'warn', &text('warn_group', "<tt>$config{'radius_user'}</tt>",
				  "<tt>$config{'winbind_group'}</tt>") ]);
	}
if (defined($ntlm) && defined(my $na = &dc_ntlm_auth())) {
	push(@rv, [ 'warn', &text('warn_dcntlm', "<tt>".&html_escape($na)."</tt>") ])
		if ($na !~ /^(mschapv2-and-ntlmv2-only|ntlmv1-permitted|yes|true|1)$/i);
	}
my @rules = &list_vlan_rules();
if ((@rules || $config{'vlan_default'} =~ /^(vlan|reject)$/) &&
    !-r &vlan_policy_file()) {
	push(@rv, [ 'warn', $text{'warn_nopolicy'} ]);
	}
elsif (-r &vlan_policy_file() && !&vlan_policy_current(\@rules)) {
	push(@rv, [ 'warn', $text{'warn_oldpolicy'} ]);
	}
if (-r &vlan_policy_file() && !&has_inner_call()) {
	push(@rv, [ 'warn', $text{'warn_noinner'} ]);
	}
if (-r &vlan_policy_file() && !&has_session_state_copy()) {
	push(@rv, [ 'warn', $text{'warn_nocopy'} ]);
	}
if ($config{'cert_source'} eq 'le') {
	my $st = &le_status();
	if (!$st->{'source_ok'}) {
		push(@rv, [ 'danger', &text('warn_le_nosource',
				"<tt>".&html_escape($st->{'source'})."</tt>") ]);
		}
	elsif (!$st->{'insync'}) {
		push(@rv, [ 'warn', $text{'warn_le_outdated'} ]);
		}
	if (!$st->{'script'} || !$st->{'cron'}) {
		push(@rv, [ 'warn', $text{'warn_le_nohook'} ]);
		}
	}
my $eap = &get_eap_settings();
if ($eap->{'default_eap_type'} eq 'md5') {
	push(@rv, [ 'info', $text{'warn_md5'} ]);
	}
if ($eap->{'certificate_file'} =~ /snakeoil/ ||
    &expand_raddb_path($eap->{'certificate_file'}) =~ /certs\/server\.pem$/) {
	push(@rv, [ 'warn', $text{'warn_snakeoil'} ]);
	}
elsif ($eap->{'certificate_file'}) {
	my $ci = &cert_info($eap->{'certificate_file'});
	if ($ci->{'expired'}) {
		push(@rv, [ 'danger', $text{'warn_certexpired'} ]);
		}
	elsif ($ci->{'expiring'}) {
		push(@rv, [ 'warn', &text('warn_certexpiring',
					  &html_escape($ci->{'notafter'})) ]);
		}
	}
return @rv;
}

1;
