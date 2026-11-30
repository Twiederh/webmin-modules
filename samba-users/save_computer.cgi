#!/usr/bin/perl
require './samba-users-lib.pl';
&ReadParse();
my $name = $in{'name'};
&error($text{'noComputer'}) if ($name eq '');

my ($rv, $out) = &create_computer($name, 'description' => $in{'description'});
if ($rv) {
	&error("<pre>" . &html_escape($out) . "</pre>");
	}
else {
	&redirect("computer_view.cgi?computer=" . &urlize($name));
	}
