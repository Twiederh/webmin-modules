#!/usr/bin/perl
require './samba-sites-lib.pl';
&ReadParse();
my $name = $in{'name'};
&error($text{'noSitelink'}) if ($name eq '');
my @sites = split(/\0/, $in{'sites'});
&error($text{'need_two_sites'}) if (@sites < 2);

my ($rv, $out) = &create_sitelink($name, \@sites, $in{'cost'}, $in{'interval'}, $in{'description'});
if ($rv) {
	&error("<pre>" . &html_escape($out) . "</pre>");
	}
else {
	&redirect("sitelink_view.cgi?link=" . &urlize($name));
	}
