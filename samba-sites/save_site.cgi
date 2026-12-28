#!/usr/bin/perl
require './samba-sites-lib.pl';
&ReadParse();
my $name = $in{'name'};
&error($text{'noSite'}) if ($name eq '');

&error($text{'bad_site'}) if (!&valid_site_name($name));
my ($rv, $out) = &create_site($name);
if ($rv) {
	&error("<pre>" . &html_escape($out) . "</pre>");
	}
else {
	&webmin_log('create', 'site', $name);
	if ($in{'description'} ne '') {
		my ($drv, $dout) = &apply_ldb_changes(&site_dn($name), 'description' => $in{'description'});
		&error("<pre>" . &html_escape($dout) . "</pre>") if ($drv);
		}
	&redirect("site_view.cgi?site=" . &urlize($name));
	}
