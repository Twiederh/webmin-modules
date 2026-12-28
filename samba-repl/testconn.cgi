#!/usr/bin/perl
# Ask every known DC for its replication status
require './samba-repl-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'test_title'}, "");
my @dcs = &all_dcs();
print "<p>", $text{'no_dcs'}, "</p>\n" if (!@dcs);
print &ui_columns_start([ $text{'col_dc'}, $text{'col_result'} ], 100) if (@dcs);
foreach my $dc (@dcs) {
	my ($info, $err) = &repl_report($dc);
	print &ui_columns_row([ &dc_label($dc), $info ? $text{'test_ok'} :
		"<b>$text{'test_fail'}</b><pre>" . &html_escape($err) . "</pre>" ]);
	}
print &ui_columns_end() if (@dcs);
&ui_print_footer("configure.cgi", $text{'config_title'});
