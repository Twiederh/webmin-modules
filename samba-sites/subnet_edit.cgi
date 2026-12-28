#!/usr/bin/perl
require './samba-sites-lib.pl';
&ReadParse();
my $subnet = $in{'subnet'};
&error($text{'noSubnet'}) if ($subnet eq '');
&ui_print_header(&html_escape($subnet), $text{'edit_subnet_title'}, "");

my @sites = &list_sites();
my ($cur) = grep { $_->{'cn'} eq $subnet } &list_subnets();

print "<form action=save_subnet_edit.cgi method=post>\n";
print "<input type=hidden name=subnet value='", &html_escape($subnet), "'>\n";
print "<table>\n";
print "<tr><td>", $text{'col_subnet'}, "</td><td>", &html_escape($subnet), "</td></tr>\n";
print "<tr><td>", $text{'col_site'}, "</td><td><select name=site>\n";
print "<option value='' selected>", $text{'no_site'}, "</option>\n" if ($cur && $cur->{'site'} eq '');
foreach my $s (@sites) {
	print "<option value='", &html_escape($s->{'cn'}), "'",
	      ($cur && $cur->{'site'} eq $s->{'cn'} ? " selected" : ""), ">", &html_escape($s->{'cn'}), "</option>\n";
	}
print "</select></td></tr>\n";
print "<tr><td>", $text{'col_description'}, "</td><td><input type=text name=description value='",
      &html_escape($cur ? $cur->{'description'} : ''), "' size=50></td></tr>\n";
print "</table>\n";
print "<input type=submit value='", $text{'save'}, "'>\n";
print "</form>\n";

print "<p><a href='delete_subnet.cgi?subnet=", &urlize($subnet), "'>", $text{'delete'}, "</a></p>\n";

&ui_print_footer("index.cgi?view=subnets", $text{'subnets_return'});
