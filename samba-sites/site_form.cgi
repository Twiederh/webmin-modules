#!/usr/bin/perl
require './samba-sites-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'add_site_title'}, "");

print "<form action=save_site.cgi method=post>\n<table>\n";
print "<tr><td>", $text{'col_site'}, "</td><td><input type=text name=name size=30></td></tr>\n";
print "<tr><td>", $text{'col_description'}, "</td><td><input type=text name=description size=50></td></tr>\n";
print "</table>\n";
print "<input type=submit value='", $text{'save'}, "'>\n";
print "</form>\n";
print "<p><i>", $text{'site_name_hint'}, "</i></p>\n";

&ui_print_footer("index.cgi?view=sites", $text{'sites_return'});
