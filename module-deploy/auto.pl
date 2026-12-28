#!/usr/bin/perl
# auto.pl -- per Cron (Webmin-Cron-Wrapper) aufgerufen: Katalog laden,
# Server abfragen, zugeordnete Module aktualisieren und auf Wunsch fehlende
# installieren. Entfernt nie etwas.
$no_acl_check++;
require './module-deploy-lib.pl';
our (%config, %text);

exit(0) if (!$config{'auto_enabled'});

my ($err, $count, $label) = &refresh_catalog();
if ($err) {
	&auto_log("$text{'autolog_catalog_err'}: $err");
	exit(1);
	}
my @servers = &list_deploy_servers();
my @catalog = &read_catalog();
&query_all_servers(\@servers, \@catalog);

my $assign = &read_assign();
if (!$assign) {
	&auto_log($text{'autolog_noassign'});
	exit(0);
	}
my @skipped;
my @plan = grep { $_->{'action'} eq 'update' ||
		  ($_->{'action'} eq 'install' && $config{'auto_install'}) }
	&compute_plan(\@servers, \@catalog, $assign, \@skipped, 0);

foreach my $s (@skipped) {
	my $st = &read_status($s->{'id'});
	&auto_log(&server_short($s).": ".($st ? $st->{'error'} : $text{'state_unknown'}));
	}
if (!@plan) {
	&auto_log(&text('autolog_nothing', $label)) if (!@skipped);
	exit(0);
	}
foreach my $p (@plan) {
	my $e = &run_step($p);
	&auto_log(&server_short($p->{'server'}).": ".&step_text($p)." - ".
		  ($e ? &text('run_failed', $e) : $text{'run_ok'}));
	&webmin_log($p->{'action'}, $p->{'mod'}->{'name'},
		    &server_short($p->{'server'}),
		    { 'error' => $e || '', 'version' => $p->{'to'}, 'auto' => 1 });
	}
&remote_finished();
exit(0);
