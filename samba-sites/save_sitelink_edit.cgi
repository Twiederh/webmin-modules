#!/usr/bin/perl
require './samba-sites-lib.pl';
&ReadParse();
my $link = $in{'link'};
&error($text{'noSitelink'}) if ($link eq '');
my $base = &sitelinks_dn();
&error($text{'no_config_nc'}) if (!$base);

my @sites = split(/\0/, $in{'sites'});
&error($text{'need_two_sites'}) if (@sites < 2);
my $sitedns = &sitelink_member_dns(\@sites);

my ($rv, $out) = &apply_ldb_changes("CN=$link,$base",
	'siteList' => $sitedns,
	'cost' => $in{'cost'},
	'replInterval' => $in{'interval'},
	'description' => $in{'description'});

if ($rv) {
	&error("<pre>" . &html_escape($out) . "</pre>");
	}
else {
	&redirect("sitelink_view.cgi?link=" . &urlize($link));
	}
