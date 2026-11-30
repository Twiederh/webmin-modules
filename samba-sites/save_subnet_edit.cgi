#!/usr/bin/perl
require './samba-sites-lib.pl';
&ReadParse();
my $subnet = $in{'subnet'};
&error($text{'noSubnet'}) if ($subnet eq '');
my $base = &subnets_dn();
&error($text{'no_config_nc'}) if (!$base);

my %changes = ('description' => $in{'description'});
my $sitedn = &site_dn($in{'site'});
$changes{'siteObject'} = $sitedn if ($sitedn);

my ($rv, $out) = &apply_ldb_changes("CN=$subnet,$base", %changes);
if ($rv) {
	&error("<pre>" . &html_escape($out) . "</pre>");
	}
else {
	&redirect("index.cgi?view=subnets");
	}
