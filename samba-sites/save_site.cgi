#!/usr/bin/perl
require './samba-sites-lib.pl';
&ReadParse();
my $name = $in{'name'};
&error($text{'noSite'}) if ($name eq '');

my ($rv, $out) = &create_site($name);
if ($rv) {
	&error("<pre>" . &html_escape($out) . "</pre>");
	}
else {
	&redirect("site_view.cgi?site=" . &urlize($name));
	}
