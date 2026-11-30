#!/usr/bin/perl
require './samba-sites-lib.pl';
&ReadParse();
my $site = $in{'site'};
&error($text{'noSite'}) if ($site eq '');
&ui_print_header(&html_escape($site), $text{'edit_site_title'}, "");

my ($desc) = map { $_->{'description'} } grep { $_->{'cn'} eq $site } &list_sites();

print "<form action=save_site_edit.cgi method=post>\n";
print "<input type=hidden name=site value='", &html_escape($site), "'>\n";
print "<table>\n";
print "<tr><td>", $text{'col_description'}, "</td><td><input type=text name=description value='",
      &html_escape($desc), "' size=50></td></tr>\n";
print "</table>\n";
print "<input type=submit value='", $text{'save'}, "'>\n";
print "</form>\n";

&ui_print_footer("site_view.cgi?site=" . &urlize($site), $text{'site_return'});
