#!/usr/bin/perl
require './samba-users-lib.pl';
&ReadParse();
my $user = $in{'user'};
my $dn = $in{'dn'};
&error($text{'noUser'}) if ($user eq '' || $dn eq '');

my %changes;
foreach my $attr (@USER_EDIT_ATTRS) {
	$changes{$attr} = $in{'attr_' . $attr};
	}

my ($rv, $out) = &edit_user_attrs($dn, %changes);
if ($rv) {
	&error("<pre>" . &html_escape($out) . "</pre>");
	}
else {
	&redirect("user_view.cgi?user=" . &urlize($user));
	}
