#!/usr/bin/perl
require './samba-users-lib.pl';
&ReadParse();
my $user = $in{'user'};
&error($text{'noUser'}) if ($user eq '');

my ($rv, $out) = &setexpiry_user($user, $in{'days'}, $in{'noexpiry'});
if ($rv) {
	&error("<pre>" . &html_escape($out) . "</pre>");
	}
else {
	&redirect("user_view.cgi?user=" . &urlize($user));
	}
