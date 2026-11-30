#!/usr/bin/perl
require './samba-users-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'add_group_title'}, "");

print "<form action=save_group.cgi method=post>\n<table>\n";
print "<tr><td>", $text{'f_groupname'}, "</td><td><input type=text name=name size=30></td></tr>\n";
print "<tr><td>", $text{'f_description'}, "</td><td><input type=text name=description size=50></td></tr>\n";
print "<tr><td>", $text{'f_scope'}, "</td><td><select name=scope>\n";
foreach my $s ('Global', 'DomainLocal', 'Universal') {
	print "<option value='$s'", ($s eq 'Global' ? " selected" : ""), ">$s</option>\n";
	}
print "</select></td></tr>\n";
print "<tr><td>", $text{'f_gtype'}, "</td><td><select name=type>\n";
foreach my $t ('Security', 'Distribution') {
	print "<option value='$t'", ($t eq 'Security' ? " selected" : ""), ">$t</option>\n";
	}
print "</select></td></tr>\n";
print "</table>\n";
print "<input type=submit value='", $text{'save'}, "'>\n";
print "</form>\n";

&ui_print_footer("index.cgi?view=groups", $text{'groups_return'});
