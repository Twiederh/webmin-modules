#!/usr/bin/perl
# Delete a DNS zone, with confirmation
require './samba-dns-lib.pl';
&ReadParse();
my $zone = $in{'zone'};
&error($text{'noZone'}) if ($zone eq '');

if (!$in{'confirm'}) {
	&ui_print_header(undef, $text{'delete_zone_title'}, "");
	print "<p>", &text('delete_zone_confirm', &html_escape($zone)), "</p>\n";
	print "<form action=delete_zone.cgi method=post>\n";
	print "<input type=hidden name=zone value='", &html_escape($zone), "'>\n";
	print "<input type=hidden name=confirm value=1>\n";
	print "<input type=submit value='", $text{'delete'}, "'>\n";
	print "</form>\n";
	&ui_print_footer("index.cgi", $text{'index_return'});
	}
else {
	my ($rv, $out) = &delete_zone($zone);
	if ($rv) {
		&error("<pre>" . &html_escape($out) . "</pre>");
		}
	else {
		&redirect("index.cgi");
		}
	}
