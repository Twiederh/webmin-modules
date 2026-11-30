#!/usr/bin/perl
require './samba-users-lib.pl';
&ReadParse();
my $name = $in{'name'};
&error($text{'noGroup'}) if ($name eq '');

my ($rv, $out) = &create_group($name, 'description' => $in{'description'},
	'scope' => $in{'scope'}, 'type' => $in{'type'});
if ($rv) {
	&error("<pre>" . &html_escape($out) . "</pre>");
	}
else {
	&redirect("group_view.cgi?group=" . &urlize($name));
	}
