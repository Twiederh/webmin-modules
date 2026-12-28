#!/usr/bin/perl
require './samba-sites-lib.pl';
&ReadParse();
my $server = $in{'server'};
my $from = $in{'from'};
my $to = $in{'to'};
&error($text{'noServer'}) if ($server eq '' || $from eq '' || $to eq '');

my ($rv, $out) = &move_server($server, $from, $to);
&ui_print_header(undef, $text{'move_server_title'}, "");
print "<pre>", &html_escape($out), "</pre>\n";
if ($rv) {
	print "<p><b>", $text{'move_server_failed'}, "</b></p>\n";
	}
else {
	&webmin_log('move', 'server', $server, { 'from' => $from, 'to' => $to });
	print "<p><b>", $text{'move_server_ok'}, "</b></p>\n";
	print "<p>", $text{'move_server_followup'}, "</p>\n";
	}
&ui_print_footer("site_view.cgi?site=" . &urlize($to), $text{'site_return'},
		 "index.cgi?view=sites", $text{'sites_return'});
