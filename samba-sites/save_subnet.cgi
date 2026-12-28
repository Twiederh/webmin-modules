#!/usr/bin/perl
require './samba-sites-lib.pl';
&ReadParse();
my $cidr = $in{'cidr'};
my $site = $in{'site'};
&error($text{'need_subnet_fields'}) if ($cidr eq '' || $site eq '');

(my $cerr, $cidr) = &check_subnet($cidr);
&error($cerr) if ($cerr);

my ($rv, $out) = &create_subnet($cidr, $site);
if ($rv) {
	&error("<pre>" . &html_escape($out) . "</pre>");
	}
&webmin_log('create', 'subnet', $cidr);

if ($in{'description'} ne '') {
	my $base = &subnets_dn();
	my ($rv2, $out2) = &apply_ldb_changes("CN=$cidr,$base", 'description' => $in{'description'});
	if ($rv2) {
		&error("<pre>" . &html_escape($out2) . "</pre>");
		}
	}

&redirect("index.cgi?view=subnets");
