#!/usr/bin/perl
# Server abfragen und nötige Änderungen zur Auswahl anzeigen
require './module-deploy-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'plan_title'}, "");

my @servers = &list_deploy_servers();
my @catalog = &read_catalog();
&query_all_servers(\@servers, \@catalog);
my ($assign) = &effective_assign(\@servers, \@catalog);
my @skipped;
my @plan = &compute_plan(\@servers, \@catalog, $assign, \@skipped,
			 $config{'remove_allowed'});

foreach my $s (@skipped) {
	my $st = &read_status($s->{'id'});
	print "<p><span style='color:#c9302c'>", &text('plan_skipped',
		&html_escape(&server_label($s)),
		&html_escape($st ? $st->{'error'} : $text{'state_unknown'})),
	      "</span></p>\n";
	}

if (!@plan) {
	print "<p><b>$text{'plan_none'}</b></p>\n";
	}
else {
	print "<p>$text{'plan_hint'}</p>\n";
	print &ui_form_start("run.cgi", "post");
	print &ui_columns_start([ '', $text{'col_server'}, $text{'col_action'} ], 100);
	foreach my $p (@plan) {
		my $color = $p->{'action'} eq 'remove' ? '#c9302c' :
			    $p->{'action'} eq 'update' ? '#c77c02' : '#3c763d';
		print &ui_columns_row([
			&ui_checkbox('do', &step_key($p), '',
				     $p->{'action'} ne 'remove'),
			&html_escape(&server_label($p->{'server'})),
			"<span style='color:$color'>".
				&html_escape(&step_text($p))."</span>" ]);
		}
	print &ui_columns_end();
	print &ui_form_end([ [ 'run', $text{'plan_run'} ] ]);
	}

&ui_print_footer("index.cgi", $text{'index_back'});
