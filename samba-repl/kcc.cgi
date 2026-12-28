#!/usr/bin/perl
# Trigger the KCC (Knowledge Consistency Checker) on a DC, with confirmation
require './samba-repl-lib.pl';
&ReadParse();
my $entry = &find_dc($in{'dc'});
&error($text{'bad_dc'}) if (!$entry);
my ($dc, $label) = ($entry->{'name'}, &dc_label($entry));

if (!$in{'confirm'}) {
	&ui_print_header(undef, $text{'kcc_title'}, "");
	print "<p>", &text('kcc_confirm', $label), "</p>\n";
	print "<form action=kcc.cgi method=post>\n";
	print "<input type=hidden name=dc value='", &html_escape($dc), "'>\n";
	print "<input type=hidden name=confirm value=1>\n";
	print "<input type=submit value='", $text{'trigger_kcc'}, "'>\n";
	print "</form>\n";
	&ui_print_footer("dc_detail.cgi?dc=" . &urlize($dc), $text{'detail_title'});
	}
else {
	my ($rv, $out) = &trigger_kcc($entry->{'local'} ? '' : $dc);
	&webmin_log('kcc', 'dc', $dc) if (!$rv);
	&ui_print_header(undef, $text{'kcc_title'}, "");
	print "<pre>", &html_escape($out), "</pre>\n";
	print "<p><b>", ($rv ? $text{'kcc_failed'} : $text{'kcc_ok'}), "</b></p>\n";
	print "<p><a href='dc_detail.cgi?dc=", &urlize($dc), "'>", $text{'detail_title'}, "</a></p>\n";
	&ui_print_footer("index.cgi", $text{'index_return'});
	}
