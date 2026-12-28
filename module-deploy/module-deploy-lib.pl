#!/usr/bin/perl
# module-deploy-lib.pl
# Zentrale Verteilung eigener Webmin-Module auf die Server aus dem
# Webmin-Server-Index (Modul "servers"). Installation, Update und Entfernen
# laufen über Webmin-RPC (remote_foreign_call), genau wie im Webmin-eigenen
# Cluster-Modul. Auf dem lokalen Server werden die Funktionen direkt aufgerufen.

BEGIN { push(@INC, ".."); };
use WebminCore;
&init_config();
require './wm-buttons.pl';

our (%text, %config, %in, %gconfig, $module_name, $module_config_directory,
     $current_lang, $base_remote_user, $remote_error_msg);

# ---------------------------------------------------------------------------
# Dateien im Konfigurationsverzeichnis des Moduls
# ---------------------------------------------------------------------------
sub assign_file { return "$module_config_directory/assign"; }
sub catalog_file { return "$module_config_directory/catalog"; }
sub catalog_info_file { return "$module_config_directory/catalog.info"; }
sub cache_dir { return "$module_config_directory/cache"; }
sub status_dir { return "$module_config_directory/status"; }
sub auto_log_file { return "$module_config_directory/auto.log"; }
sub auto_cron_cmd { return "$module_config_directory/auto.pl"; }

# ---------------------------------------------------------------------------
# Hilfsfunktionen
# ---------------------------------------------------------------------------

# Befehl ohne Shell ausführen, gibt (Exitcode, Ausgabe) zurück
sub run_cmd
{
my (@argv) = @_;
my $pid = open(my $fh, '-|');
if (!defined($pid)) {
	return (-1, "fork: $!");
	}
if (!$pid) {
	open(STDERR, '>&', \*STDOUT);
	exec { $argv[0] } @argv;
	print "exec $argv[0]: $!\n";
	exit(127);
	}
local $/;
my $out = <$fh>;
close($fh);
return ($? >> 8, defined($out) ? $out : '');
}

# Versionen vergleichen (1.10 > 1.9), Ergebnis wie <=>
sub version_cmp
{
my ($a, $b) = @_;
my @a = split(/[.\-]/, defined($a) ? $a : '');
my @b = split(/[.\-]/, defined($b) ? $b : '');
while (@a || @b) {
	my $x = shift(@a);
	my $y = shift(@b);
	$x = 0 if (!defined($x) || $x eq '');
	$y = 0 if (!defined($y) || $y eq '');
	my $c = ($x =~ /^\d+$/ && $y =~ /^\d+$/) ? ($x <=> $y) : ($x cmp $y);
	return $c if ($c);
	}
return 0;
}

sub module_desc
{
my ($info) = @_;
return $info->{"desc_$current_lang"} || $info->{'desc'} || $info->{'name'};
}

# URL nach Datei herunterladen (folgt Weiterleitungen), gibt Fehler oder undef
sub download_url
{
my ($url, $dest, $headers) = @_;
if ($url !~ /^(https?):\/\/([^\/:]+)(:(\d+))?(\/.*)?$/) {
	return &text('err_url', $url);
	}
my ($proto, $host, $port, $page) = ($1, $2, $4, $5 || '/');
my $ssl = $proto eq 'https' ? 1 : 0;
$port ||= $ssl ? 443 : 80;
my $error;
&http_download($host, $port, $page, $dest, \$error, undef, $ssl,
	       undef, undef, 60, 0, 1, $headers);
return $error;
}

# ---------------------------------------------------------------------------
# Server
# ---------------------------------------------------------------------------

# Liste aller verwaltbaren Server: dieser Server (id 0) und alle Einträge
# des Webmin-Server-Index mit hinterlegtem Login.
sub list_deploy_servers
{
my @rv = ( { 'id' => 0, 'local' => 1, 'host' => &get_system_hostname(),
	     'desc' => $text{'server_this'} } );
if (&foreign_check("servers")) {
	&foreign_require("servers", "servers-lib.pl");
	foreach my $s (sort { lc($a->{'desc'} || $a->{'host'}) cmp
			      lc($b->{'desc'} || $b->{'host'}) }
		       &servers::list_servers()) {
		$s->{'nologin'} = 1 if (!$s->{'user'} && !$s->{'sameuser'});
		push(@rv, $s);
		}
	}
return @rv;
}

sub server_label
{
my ($s) = @_;
return $s->{'desc'} ? "$s->{'desc'} ($s->{'host'})" : $s->{'host'};
}

sub server_short
{
my ($s) = @_;
return $s->{'local'} ? $s->{'host'} : ($s->{'desc'} || $s->{'host'});
}

# ---------------------------------------------------------------------------
# Zuordnung Server -> Module
# ---------------------------------------------------------------------------

# Gibt Hashref {id}{modul}=1 zurück, undef wenn noch nie gespeichert
sub read_assign
{
my $file = &assign_file();
return undef if (!-e $file);
my %rv;
open(my $fh, '<', $file) or return undef;
while (my $l = <$fh>) {
	chomp($l);
	next if ($l =~ /^\s*(#|$)/);
	my ($id, $mod) = split(/\s+/, $l);
	$rv{$id}{$mod} = 1 if (defined($mod));
	}
close($fh);
return \%rv;
}

sub save_assign
{
my ($assign) = @_;
&lock_file(&assign_file());
&open_tempfile(my $fh, '>'.&assign_file());
foreach my $id (sort keys %$assign) {
	foreach my $mod (sort keys %{$assign->{$id}}) {
		&print_tempfile($fh, "$id $mod\n") if ($assign->{$id}{$mod});
		}
	}
&close_tempfile($fh);
&unlock_file(&assign_file());
}

# Soll-Zuordnung, ersatzweise (noch nie gespeichert) der Ist-Zustand
sub effective_assign
{
my ($servers, $catalog) = @_;
my $assign = &read_assign();
return ($assign, 1) if ($assign);
my %rv;
foreach my $s (@$servers) {
	my $st = &read_status($s->{'id'});
	foreach my $c (@$catalog) {
		$rv{$s->{'id'}}{$c->{'name'}} = 1
			if ($st && $st->{'m_'.$c->{'name'}});
		}
	}
return (\%rv, 0);
}

# ---------------------------------------------------------------------------
# Katalog der verfügbaren Module
# ---------------------------------------------------------------------------

sub read_catalog
{
my @rv;
open(my $fh, '<', &catalog_file()) or return ();
while (my $l = <$fh>) {
	chomp($l);
	my ($name, $version, $desc, $desc_de, $asset) = split(/\t/, $l);
	next if (!$name);
	my $c = { 'name' => $name, 'version' => $version, 'desc' => $desc,
		  'desc_de' => $desc_de, 'asset' => $asset,
		  'file' => &cache_dir()."/$name.wbm.gz" };
	push(@rv, $c) if (-r $c->{'file'});
	}
close($fh);
return sort { $a->{'name'} cmp $b->{'name'} } @rv;
}

sub read_catalog_info
{
my %info;
&read_file(&catalog_info_file(), \%info);
return \%info;
}

# module.info aus einem .wbm.gz lesen (ohne Shell)
sub archive_module_info
{
my ($file) = @_;
my ($rv, $list) = &run_cmd('tar', '-tzf', $file);
return (undef, $list) if ($rv);
my %dirs;
foreach my $f (split(/\n/, $list)) {
	$f =~ s/^\.\///;
	$dirs{$1}++ if ($f =~ /^([^\/]+)\//);
	}
my @dirs = keys %dirs;
return (undef, $text{'err_onemod'}) if (@dirs != 1);
my $name = $dirs[0];
my $member = $list =~ /^\.\/\Q$name\E\/module\.info$/m ? "./$name/module.info"
						      : "$name/module.info";
my ($rv2, $out) = &run_cmd('tar', '-xzOf', $file, $member);
return (undef, $text{'err_noinfo'}) if ($rv2 || $out !~ /\S/);
my %info = ( 'name' => $name );
foreach my $l (split(/\n/, $out)) {
	$info{$1} = $2 if ($l =~ /^([^=#\s]+)=(.*)$/);
	}
return (\%info, undef);
}

# Katalog neu laden. Gibt (Fehler, Anzahl, Bezeichnung der Quelle) zurück.
sub refresh_catalog
{
&make_dir(&cache_dir(), 0700) if (!-d &cache_dir());
my %old = map { $_->{'name'}, $_ } &read_catalog();
my @found;	# [ name, quelldatei/url, asset-kennung ]
my $label;
if ($config{'source'} eq 'dir') {
	my $dir = $config{'source_dir'};
	return (&text('err_dir', &html_escape($dir))) if (!$dir || !-d $dir);
	opendir(my $dh, $dir) or return (&text('err_dir', &html_escape($dir)));
	foreach my $f (sort readdir($dh)) {
		next if ($f !~ /^([\w.\-]+)\.wbm\.gz$/);
		my @st = stat("$dir/$f");
		push(@found, [ $1, "$dir/$f", "$st[7]-$st[9]" ]);
		}
	closedir($dh);
	$label = $dir;
	}
else {
	my $repo = $config{'github_repo'};
	return (&text('err_repo', &html_escape($repo)))
		if ($repo !~ /^[\w.\-]+\/[\w.\-]+$/);
	my $tmp = &transname();
	my $err = &download_url(
		"https://api.github.com/repos/$repo/releases/latest", $tmp,
		{ 'Accept' => 'application/vnd.github+json' });
	if ($err) {
		unlink($tmp);
		return (&text('err_github', $err));
		}
	my $json = &read_file_contents($tmp);
	unlink($tmp);
	require JSON::PP;
	my $rel = eval { JSON::PP->new->utf8->decode($json) };
	return (&text('err_github', $@ || 'JSON')) if (!$rel || ref($rel) ne 'HASH');
	foreach my $a (@{$rel->{'assets'} || []}) {
		next if ($a->{'name'} !~ /^([\w.\-]+)\.wbm\.gz$/);
		push(@found, [ $1, $a->{'browser_download_url'},
			       "$a->{'id'}-$a->{'size'}" ]);
		}
	$label = "$repo $rel->{'tag_name'}";
	}
return ($text{'err_empty'}) if (!@found);

my @cat;
foreach my $f (@found) {
	my ($name, $src, $asset) = @$f;
	my $dest = &cache_dir()."/$name.wbm.gz";
	if ($old{$name} && $old{$name}->{'asset'} eq $asset && -r $dest) {
		push(@cat, $old{$name});
		next;
		}
	my $tmp = &transname("$name.wbm.gz");
	if ($src =~ /^https?:/) {
		my $err = &download_url($src, $tmp);
		if ($err) {
			unlink($tmp);
			return (&text('err_download', $name, $err));
			}
		}
	else {
		&copy_source_dest($src, $tmp) ||
			return (&text('err_download', $name, $!));
		}
	my ($info, $err) = &archive_module_info($tmp);
	if (!$info) {
		unlink($tmp);
		return (&text('err_archive', $name, $err));
		}
	if ($info->{'name'} ne $name) {
		unlink($tmp);
		return (&text('err_archive', $name,
			      &text('err_wrongdir', $info->{'name'})));
		}
	&rename_file($tmp, $dest) || &copy_source_dest($tmp, $dest);
	unlink($tmp);
	push(@cat, { 'name' => $name, 'version' => $info->{'version'},
		     'desc' => $info->{'desc'}, 'desc_de' => $info->{'desc_de'},
		     'asset' => $asset, 'file' => $dest });
	}

# Nicht mehr angebotene Archive aus dem Cache entfernen
my %now = map { $_->[0], 1 } @found;
foreach my $n (keys %old) {
	unlink(&cache_dir()."/$n.wbm.gz") if (!$now{$n});
	}

&open_tempfile(my $fh, '>'.&catalog_file());
foreach my $c (@cat) {
	my @f = map { my $v = defined($_) ? $_ : ''; $v =~ s/[\t\n]/ /g; $v }
		($c->{'name'}, $c->{'version'}, $c->{'desc'}, $c->{'desc_de'},
		 $c->{'asset'});
	&print_tempfile($fh, join("\t", @f), "\n");
	}
&close_tempfile($fh);
&write_file(&catalog_info_file(), { 'time' => time(), 'source' => $label });
return (undef, scalar(@cat), $label);
}

# ---------------------------------------------------------------------------
# Status der Server (installierte Versionen)
# ---------------------------------------------------------------------------

sub read_status
{
my ($id) = @_;
my %st;
&read_file(&status_dir()."/$id", \%st) || return undef;
return \%st;
}

sub save_status
{
my ($id, $st) = @_;
&make_dir(&status_dir(), 0700) if (!-d &status_dir());
&write_file(&status_dir()."/$id", $st);
}

# RPC-Fehler abfangen statt abzubrechen
sub rpc_error_handler
{
$remote_error_msg = join('', @_);
return undef;
}

sub setup_remote
{
my ($s) = @_;
$remote_error_msg = undef;
&remote_error_setup(\&rpc_error_handler);
&remote_foreign_require($s, "webmin", "webmin-lib.pl");
return $remote_error_msg;
}

# Installierte Versionen der Katalogmodule auf einem Server ermitteln
sub query_server
{
my ($s, $catalog) = @_;
my %st = ( 'checked' => time() );
my @infos;
if ($s->{'local'}) {
	&foreign_require("webmin", "webmin-lib.pl");
	$st{'webmin'} = &get_webmin_version();
	@infos = &get_all_module_infos(1);
	}
elsif ($s->{'nologin'}) {
	$st{'error'} = $text{'err_nologin'};
	return \%st;
	}
else {
	my $err = &setup_remote($s);
	if ($err) {
		$st{'error'} = $err;
		return \%st;
		}
	$st{'webmin'} = &remote_foreign_call($s, "webmin", "get_webmin_version");
	@infos = &remote_foreign_call($s, "webmin", "get_all_module_infos", 1);
	if ($remote_error_msg) {
		$st{'error'} = $remote_error_msg;
		return \%st;
		}
	}
my %want = map { $_->{'name'}, 1 } @$catalog;
foreach my $i (@infos) {
	next if ($i->{'clone'} || !$want{$i->{'dir'}});
	$st{'m_'.$i->{'dir'}} = $i->{'version'} || '0';
	}
return \%st;
}

# Alle Server parallel abfragen und Status speichern. Gibt {id => status} zurück.
sub query_all_servers
{
my ($servers, $catalog) = @_;
my (%pipes, %rv);
foreach my $s (@$servers) {
	my ($rh, $wh);
	pipe($rh, $wh);
	my $pid = fork();
	if (!defined($pid)) {
		$rv{$s->{'id'}} = { 'checked' => time(), 'error' => "fork: $!" };
		next;
		}
	if (!$pid) {
		close($rh);
		my $st = eval { &query_server($s, $catalog) };
		$st ||= { 'checked' => time(), 'error' => $@ || 'unknown' };
		print $wh &serialise_variable($st), "\n";
		close($wh);
		&remote_finished();
		exit(0);
		}
	close($wh);
	$pipes{$s->{'id'}} = [ $rh, $pid ];
	}
foreach my $id (keys %pipes) {
	my ($rh, $pid) = @{$pipes{$id}};
	my $line = <$rh>;
	close($rh);
	waitpid($pid, 0);
	my $st = $line ? &unserialise_variable($line) : undef;
	$st = { 'checked' => time(), 'error' => $text{'err_noanswer'} }
		if (!$st || ref($st) ne 'HASH');
	$rv{$id} = $st;
	}
foreach my $id (keys %rv) {
	&save_status($id, $rv{$id});
	}
return \%rv;
}

# ---------------------------------------------------------------------------
# Plan und Ausführung
# ---------------------------------------------------------------------------

# Liste der nötigen Schritte: { 'server', 'mod' (Katalogeintrag), 'action'
# (install|update|remove), 'from', 'to' }. Server mit unbekanntem Status
# oder Fehler werden in @$skipped gemeldet.
sub compute_plan
{
my ($servers, $catalog, $assign, $skipped, $with_remove) = @_;
my @plan;
foreach my $s (@$servers) {
	my $st = &read_status($s->{'id'});
	my $want = $assign->{$s->{'id'}} || { };
	if (!$st || $st->{'error'}) {
		push(@$skipped, $s) if ($skipped && (%$want || !$st));
		next;
		}
	foreach my $c (@$catalog) {
		my $have = $st->{'m_'.$c->{'name'}};
		if ($want->{$c->{'name'}}) {
			if (!defined($have)) {
				push(@plan, { 'server' => $s, 'mod' => $c,
					      'action' => 'install',
					      'to' => $c->{'version'} });
				}
			elsif (&version_cmp($c->{'version'}, $have) > 0) {
				push(@plan, { 'server' => $s, 'mod' => $c,
					      'action' => 'update',
					      'from' => $have,
					      'to' => $c->{'version'} });
				}
			}
		elsif (defined($have) && $with_remove &&
		       !($s->{'local'} && $c->{'name'} eq $module_name)) {
			push(@plan, { 'server' => $s, 'mod' => $c,
				      'action' => 'remove', 'from' => $have });
			}
		}
	}
return @plan;
}

sub grant_list
{
my ($s) = @_;
my @g = split(/\s+/, $config{'grant_users'} || '');
push(@g, $s->{'user'}) if (!$s->{'local'} && $s->{'user'});
push(@g, $base_remote_user) if ($s->{'local'} && $base_remote_user);
my %seen;
return [ grep { $_ ne '' && !$seen{$_}++ } @g ];
}

# Modul auf einem Server installieren bzw. aktualisieren. Fehler oder undef.
sub install_on_server
{
my ($s, $c) = @_;
my $grant = &grant_list($s);
my $rv;
if ($s->{'local'}) {
	&foreign_require("webmin", "webmin-lib.pl");
	$rv = &webmin::install_webmin_module($c->{'file'}, 0, 0, $grant);
	}
else {
	# Dateien überträgt Webmin nur im schnellen RPC-Modus
	return $text{'err_fast'} if (!$s->{'fast'});
	my $err = &setup_remote($s);
	return $err if ($err);
	my $rfile = &remote_write($s, $c->{'file'}, undef, "$c->{'name'}.wbm.gz");
	return $remote_error_msg || $text{'err_write'} if (!$rfile);
	$rv = &remote_foreign_call($s, "webmin", "install_webmin_module",
				   $rfile, 1, 0, $grant);
	return $remote_error_msg if ($remote_error_msg);
	}
return ref($rv) ? undef : ($rv || $text{'err_install'});
}

sub remove_on_server
{
my ($s, $c) = @_;
my $rv;
if ($s->{'local'}) {
	&foreign_require("webmin", "webmin-lib.pl");
	$rv = &webmin::delete_webmin_module($c->{'name'}, 1);
	}
else {
	my $err = &setup_remote($s);
	return $err if ($err);
	$rv = &remote_foreign_call($s, "webmin", "delete_webmin_module",
				   $c->{'name'}, 1);
	return $remote_error_msg if ($remote_error_msg);
	}
return $rv ? undef : $text{'err_remove'};
}

# Einen Planschritt ausführen und den Status des Servers fortschreiben
sub run_step
{
my ($step) = @_;
my $s = $step->{'server'};
my $c = $step->{'mod'};
my $err = $step->{'action'} eq 'remove' ? &remove_on_server($s, $c)
					 : &install_on_server($s, $c);
if (!$err) {
	my $st = &read_status($s->{'id'}) || { };
	if ($step->{'action'} eq 'remove') {
		delete($st->{'m_'.$c->{'name'}});
		}
	else {
		$st->{'m_'.$c->{'name'}} = $c->{'version'};
		}
	&save_status($s->{'id'}, $st);
	}
return $err;
}

sub step_text
{
my ($step) = @_;
my $name = $step->{'mod'}->{'name'};
return $step->{'action'} eq 'install' ? &text('act_install', $name, $step->{'to'}) :
       $step->{'action'} eq 'update'  ? &text('act_update', $name, $step->{'from'}, $step->{'to'}) :
					&text('act_remove', $name, $step->{'from'});
}

sub step_key
{
my ($step) = @_;
return join('|', $step->{'server'}->{'id'}, $step->{'mod'}->{'name'},
		 $step->{'action'});
}

# ---------------------------------------------------------------------------
# Automatik (Cron über das Webmin-Cron-Modul)
# ---------------------------------------------------------------------------

sub setup_auto_cron
{
&foreign_require("cron", "cron-lib.pl");
my $cmd = &auto_cron_cmd();
my ($job) = grep { $_->{'user'} eq 'root' && $_->{'command'} eq $cmd }
		 &cron::list_cron_jobs();
if ($config{'auto_enabled'}) {
	&cron::create_wrapper($cmd, $module_name, "auto.pl");
	my $hour = $config{'auto_hour'} =~ /^\d+$/ && $config{'auto_hour'} < 24
			? $config{'auto_hour'} : 4;
	if ($job) {
		$job->{'hours'} = $hour;
		$job->{'mins'} = 17;
		$job->{'active'} = 1;
		&cron::change_cron_job($job);
		}
	else {
		&cron::create_cron_job({ 'user' => 'root', 'active' => 1,
			'command' => $cmd, 'mins' => 17, 'hours' => $hour,
			'days' => '*', 'months' => '*', 'weekdays' => '*' });
		}
	}
elsif ($job) {
	&cron::delete_cron_job($job);
	}
}

sub auto_log
{
my (@msg) = @_;
my $file = &auto_log_file();
my @t = localtime();
my $ts = sprintf("%04d-%02d-%02d %02d:%02d", $t[5]+1900, $t[4]+1, $t[3],
		 $t[2], $t[1]);
open(my $fh, '>>', $file) or return;
print $fh "$ts $_\n" foreach (@msg);
close($fh);
# Protokoll auf 500 Zeilen begrenzen
my @lines = split(/\n/, &read_file_contents($file));
if (@lines > 500) {
	open($fh, '>', $file) or return;
	print $fh join("\n", @lines[-500 .. -1]), "\n";
	close($fh);
	}
}

sub tail_auto_log
{
my ($n) = @_;
my $data = &read_file_contents(&auto_log_file());
return () if (!defined($data));
my @lines = split(/\n/, $data);
return @lines > $n ? @lines[-$n .. -1] : @lines;
}

1;
