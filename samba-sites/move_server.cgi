#!/usr/bin/perl
require './samba-sites-lib.pl';
&ReadParse();
my $server = $in{'server'};
my $from = $in{'from'};
&error($text{'noServer'}) if ($server eq '' || $from eq '');
&ui_print_header(&html_escape($server), $text{'move_server_title'}, "");

print "<p style='color:#c00'><b>", $text{'move_server_warning'}, "</b></p>\n";

my @sites = grep { $_->{'cn'} ne $from } &list_sites();

print "<form action=save_move_server.cgi method=post>\n";
print "<input type=hidden name=server value='", &html_escape($server), "'>\n";
print "<input type=hidden name=from value='", &html_escape($from), "'>\n";
print "<table>\n";
print "<tr><td>", $text{'col_server'}, "</td><td>", &html_escape($server), "</td></tr>\n";
print "<tr><td>", $text{'move_from'}, "</td><td>", &html_escape($from), "</td></tr>\n";
print "<tr><td>", $text{'move_to'}, "</td><td><select name=to>\n";
foreach my $s (@sites) {
	print "<option value='", &html_escape($s->{'cn'}), "'>", &html_escape($s->{'cn'}), "</option>\n";
	}
print "</select></td></tr>\n";
print "</table>\n";
print "<input type=submit value='", $text{'move_server'}, "'>\n";
print "</form>\n";

&ui_print_footer("site_view.cgi?site=" . &urlize($from), $text{'site_return'});
