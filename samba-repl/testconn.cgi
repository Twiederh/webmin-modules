#!/usr/bin/perl
# Quick connectivity test: 'samba-tool drs showrepl' against the local DC
require './samba-repl-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'test_title'}, "");

my ($rv, $out) = &show_repl(undef);
print "<pre>", &html_escape($out), "</pre>\n";
print "<p><b>", ($rv ? $text{'test_fail'} : $text{'test_ok'}), "</b></p>\n";

&ui_print_footer("configure.cgi", $text{'config_title'});
