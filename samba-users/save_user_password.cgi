#!/usr/bin/perl
require './samba-users-lib.pl';
&ReadParse();
my $user = $in{'user'};
&error($text{'noUser'}) if ($user eq '');
&error($text{'need_password'}) if ($in{'password'} eq '');

my ($rv, $out) = &setpassword_user($user, $in{'password'}, $in{'mustchange'});
if ($rv) {
	&error("<pre>" . &html_escape($out) . "</pre>");
	}
else {
	&redirect("user_view.cgi?user=" . &urlize($user));
	}
