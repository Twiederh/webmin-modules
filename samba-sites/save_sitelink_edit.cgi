#!/usr/bin/perl
require './samba-sites-lib.pl';
&ReadParse();
my $link = $in{'link'};
&error($text{'noSitelink'}) if ($link eq '');
my $base = &sitelinks_dn();
&error($text{'no_config_nc'}) if (!$base);

my @sites = split(/\0/, $in{'sites'});
# With a single site the default link has only that one
&error($text{'need_two_sites'}) if (@sites < 2 && (!@sites || &list_sites() > 1));
my $sitedns = &sitelink_member_dns(\@sites);

my $cerr = &check_sitelink($in{'cost'}, $in{'interval'});
&error($cerr) if ($cerr);

my ($rv, $out) = &apply_ldb_changes("CN=" . &dn_escape($link) . ",$base",
	'siteList' => $sitedns,
	'cost' => $in{'cost'},
	'replInterval' => $in{'interval'},
	'description' => $in{'description'});

if ($rv) {
	&error("<pre>" . &html_escape($out) . "</pre>");
	}
else {
	&webmin_log('modify', 'sitelink', $link);
	&redirect("sitelink_view.cgi?link=" . &urlize($link));
	}
