#!/usr/bin/perl
# Create a new DNS zone
require './samba-dns-lib.pl';
&ReadParse();
my $zone = $in{'zone'};
&error($text{'noZone'}) if ($zone eq '');
my ($rv, $out) = &create_zone($zone);
if ($rv) {
	&error("<pre>" . &html_escape($out) . "</pre>");
	}
else {
	&redirect("index.cgi");
	}
