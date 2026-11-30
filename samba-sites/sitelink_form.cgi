#!/usr/bin/perl
require './samba-sites-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'add_sitelink_title'}, "");

my @allsites = &list_sites();

print "<form action=save_sitelink.cgi method=post>\n<table>\n";
print "<tr><td>", $text{'col_sitelink'}, "</td><td><input type=text name=name size=30></td></tr>\n";
print "<tr><td valign=top>", $text{'col_sites'}, "</td><td>";
foreach my $s (@allsites) {
	print "<input type=checkbox name=sites value='", &html_escape($s->{'cn'}), "'> ", &html_escape($s->{'cn'}), "<br>\n";
	}
print "<i>", $text{'sitelink_members_hint'}, "</i></td></tr>\n";
print "<tr><td>", $text{'col_cost'}, "</td><td><input type=text name=cost value=100 size=8></td></tr>\n";
print "<tr><td>", $text{'col_interval'}, "</td><td><input type=text name=interval value=180 size=8> ", $text{'minutes'}, "</td></tr>\n";
print "<tr><td>", $text{'col_description'}, "</td><td><input type=text name=description size=50></td></tr>\n";
print "</table>\n";
print "<input type=submit value='", $text{'save'}, "'>\n";
print "</form>\n";

&ui_print_footer("index.cgi?view=sitelinks", $text{'sitelinks_return'});
