#!/usr/bin/perl
# Pre-stage a computer account (like "Add a computer to the domain" in ADUC)
require './samba-users-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'add_computer_title'}, "");

print "<p><i>", $text{'add_computer_hint'}, "</i></p>\n";
print "<form action=save_computer.cgi method=post>\n<table>\n";
print "<tr><td>", $text{'f_computername'}, "</td><td><input type=text name=name size=30></td></tr>\n";
print "<tr><td>", $text{'f_description'}, "</td><td><input type=text name=description size=50></td></tr>\n";
print "</table>\n";
print "<input type=submit value='", $text{'save'}, "'>\n";
print "</form>\n";

&ui_print_footer("index.cgi?view=computers", $text{'computers_return'});
