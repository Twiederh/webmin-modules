#!/usr/bin/perl
require './samba-users-lib.pl';
&ReadParse();
my $group = $in{'group'};
&error($text{'noGroup'}) if ($group eq '');
my $members = $in{'members'};
$members =~ s/^\s+//;
$members =~ s/\s+$//;
&error($text{'need_members'}) if ($members eq '');
# Normalise whitespace-separated input to samba-tool's comma-separated form
$members =~ s/[\s,]+/,/g;

my ($rv, $out);
if ($in{'op'} eq 'remove') {
	($rv, $out) = &remove_group_members($group, $members);
	}
else {
	($rv, $out) = &add_group_members($group, $members);
	}

if ($rv) {
	&error("<pre>" . &html_escape($out) . "</pre>");
	}
else {
	&redirect("group_view.cgi?group=" . &urlize($group));
	}
