#!/usr/bin/perl
require './samba-sites-lib.pl';
&ReadParse();
my $site = $in{'site'};
&error($text{'noSite'}) if ($site eq '');
my $dn = &site_dn($site);
&error($text{'no_config_nc'}) if (!$dn);

my ($rv, $out) = &apply_ldb_changes($dn, 'description' => $in{'description'});
if ($rv) {
	&error("<pre>" . &html_escape($out) . "</pre>");
	}
else {
	&redirect("site_view.cgi?site=" . &urlize($site));
	}
