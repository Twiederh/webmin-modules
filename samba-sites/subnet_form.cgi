#!/usr/bin/perl
require './samba-sites-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'add_subnet_title'}, "");

my @sites = &list_sites();

print "<form action=save_subnet.cgi method=post>\n<table>\n";
print "<tr><td>", $text{'col_subnet'}, "</td><td><input type=text name=cidr size=30 placeholder='192.168.1.0/24'></td></tr>\n";
print "<tr><td>", $text{'col_site'}, "</td><td><select name=site>\n";
foreach my $s (@sites) {
	print "<option value='", &html_escape($s->{'cn'}), "'>", &html_escape($s->{'cn'}), "</option>\n";
	}
print "</select></td></tr>\n";
print "<tr><td>", $text{'col_description'}, "</td><td><input type=text name=description size=50></td></tr>\n";
print "</table>\n";
print "<input type=submit value='", $text{'save'}, "'>\n";
print "</form>\n";

&ui_print_footer("index.cgi?view=subnets", $text{'subnets_return'});
