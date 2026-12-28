#!/usr/bin/perl
require './samba-sites-lib.pl';
&ReadParse();
my $site = $in{'site'};
&error($text{'noSite'}) if ($site eq '');
my $dn = &site_dn($site);
&error($text{'no_config_nc'}) if (!$dn);

my $new = $in{'name'};
$new =~ s/^\s+|\s+$//g;
my $rename = $new ne '' && $new ne $site;
&error($text{'bad_site'}) if ($rename && !&valid_site_name($new));

my ($rv, $out) = &apply_ldb_changes($dn, 'description' => $in{'description'});
if ($rv) {
	&error("<pre>" . &html_escape($out) . "</pre>");
	}
else {
	&webmin_log('modify', 'site', $site);
	if ($rename) {
		my ($rrv, $rout) = &rename_site($site, $new);
		&error("<pre>" . &html_escape($rout) . "</pre>") if ($rrv);
		&webmin_log('rename', 'site', $site, { 'to' => $new });
		$site = $new;
		}
	&redirect("site_view.cgi?site=" . &urlize($site));
	}
