#!/usr/bin/perl
# Quick connectivity test: list users via samba-tool, and check ldbmodify
require './samba-users-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'test_title'}, "");

print "<h3>samba-tool (user list)</h3>\n";
my ($rv, $out) = &run_samba('user', 'list');
print "<pre>", &html_escape($out), "</pre>\n";
print "<p><b>", ($rv ? $text{'test_fail'} : $text{'test_ok'}), "</b></p>\n";

print "<h3>ldbmodify (--help)</h3>\n";
my ($rv2, $out2) = &run_cmd(&ldbmodify_path(), '--help');
print "<pre>", &html_escape($out2), "</pre>\n";
print "<p><b>", ($rv2 ? $text{'test_fail'} : $text{'test_ok'}), "</b></p>\n";

&ui_print_footer("configure.cgi", $text{'config_title'});
