#!/usr/bin/perl
# Ausgewählte Installationen, Updates und Entfernungen ausführen
require './module-deploy-lib.pl';
&ReadParse();
&error_setup($text{'run_err'});
my %do = map { $_, 1 } split(/\0/, $in{'do'});
%do || &error($text{'run_none'});

my @servers = &list_deploy_servers();
my @catalog = &read_catalog();
my ($assign) = &effective_assign(\@servers, \@catalog);
my @plan = grep { $do{&step_key($_)} }
		&compute_plan(\@servers, \@catalog, $assign, undef,
			      $config{'remove_allowed'});
@plan || &error($text{'run_stale'});

&ui_print_unbuffered_header(undef, $text{'run_title'}, "");
my ($ok, $bad) = (0, 0);
foreach my $p (@plan) {
	print &html_escape(&server_label($p->{'server'})), ": ",
	      &html_escape(&step_text($p)), " ... ";
	my $err = &run_step($p);
	if ($err) {
		$bad++;
		print "<span style='color:#c9302c'>", &text('run_failed',
			&html_escape($err)), "</span><br>\n";
		}
	else {
		$ok++;
		print "<span style='color:#3c763d'>$text{'run_ok'}</span><br>\n";
		}
	&webmin_log($p->{'action'}, $p->{'mod'}->{'name'},
		    &server_short($p->{'server'}),
		    { 'error' => $err || '', 'version' => $p->{'to'} || $p->{'from'} });
	}
&remote_finished();
print "<p><b>", &text('run_done', $ok, $bad), "</b></p>\n";
&ui_print_footer("index.cgi", $text{'index_back'});
