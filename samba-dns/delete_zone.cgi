#!/usr/bin/perl
# Delete a DNS zone, with confirmation
require './samba-dns-lib.pl';
&ReadParse();
my $zone = $in{'zone'};
&error($text{'noZone'}) if ($zone eq '');

if (!$in{'confirm'}) {
	&ui_print_header(undef, $text{'delete_zone_title'}, "");
	print "<p>", &text('delete_zone_confirm', &html_escape($zone)), "</p>\n";
	my ($zrv, $zout) = &list_zones_raw();
	print "<p style='color:#c00'><b>", $text{'delete_zone_ad'}, "</b></p>\n"
		if (&is_ad_zone($zone, $zrv ? () : &parse_zonelist($zout)));
	print "<form action=delete_zone.cgi method=post>\n";
	print "<input type=hidden name=zone value='", &html_escape($zone), "'>\n";
	print "<input type=hidden name=confirm value=1>\n";
	print "<p>", $text{'delete_zone_type'}, " ", &ui_textbox("typed", "", 40), "</p>\n";
	print "<input type=submit value='", $text{'delete'}, "'>\n";
	print "</form>\n";
	&ui_print_footer("index.cgi", $text{'index_return'});
	}
else {
	$in{'typed'} =~ s/^\s+|\s+$//g;
	&error($text{'delete_zone_mismatch'}) if (lc($in{'typed'}) ne lc($zone));
	my ($rv, $out) = &delete_zone($zone);
	if ($rv) {
		&error(&helper_error($out));
		}
	else {
		&webmin_log('delete', 'zone', $zone);
		&redirect("index.cgi");
		}
	}
