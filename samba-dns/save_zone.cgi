#!/usr/bin/perl
# Create a new DNS zone
require './samba-dns-lib.pl';
&ReadParse();
my $zone = $in{'zone'};
&error($text{'noZone'}) if ($zone eq '');
$zone =~ s/^\s+|[\s.]+$//g;
# A network ID stands for its reverse lookup zone
my $rev = &reverse_zone_name($zone);
&error($text{'bad_net'}) if (defined($rev) && $rev eq '');
$zone = $rev if ($rev);
&error($text{'bad_zone'}) if ($zone !~ /^[^\s.\/,"@]+(\.[^\s.\/,"@]+)*$/ || $zone =~ /^-/);
my ($rv, $out) = &create_zone($zone);
if ($rv) {
	&error(&helper_error($out));
	}
else {
	&webmin_log('create', 'zone', $zone);
	&redirect("index.cgi");
	}
