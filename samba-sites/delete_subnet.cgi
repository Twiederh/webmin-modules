#!/usr/bin/perl
require './samba-sites-lib.pl';
&ReadParse();
my $subnet = $in{'subnet'};
&error($text{'noSubnet'}) if ($subnet eq '');

if (!$in{'confirm'}) {
	&ui_print_header(undef, $text{'delete_subnet_title'}, "");
	print "<p>", &text('delete_subnet_confirm', &html_escape($subnet)), "</p>\n";
	print "<form action=delete_subnet.cgi method=post>\n";
	print "<input type=hidden name=subnet value='", &html_escape($subnet), "'>\n";
	print "<input type=hidden name=confirm value=1>\n";
	print "<input type=submit value='", $text{'delete'}, "'>\n";
	print "</form>\n";
	&ui_print_footer("index.cgi?view=subnets", $text{'subnets_return'});
	}
else {
	my ($rv, $out) = &delete_subnet($subnet);
	if ($rv) {
		&error("<pre>" . &html_escape($out) . "</pre>");
		}
	else {
		&webmin_log('delete', 'subnet', $subnet);
		&redirect("index.cgi?view=subnets");
		}
	}
