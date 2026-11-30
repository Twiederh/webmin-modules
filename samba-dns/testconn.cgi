#!/usr/bin/perl
# Quick connectivity/credentials test : samba-tool dns serverinfo
require './samba-dns-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'test_title'}, "");

my ($rv, $out) = &run_dns_cmd('serverinfo', &dns_server());
print "<pre>", &html_escape($out), "</pre>\n";
print "<p><b>", ($rv ? $text{'test_fail'} : $text{'test_ok'}), "</b></p>\n";

&ui_print_footer("configure.cgi", $text{'config_title'});
