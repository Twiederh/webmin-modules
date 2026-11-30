#!/usr/bin/perl
# Enable or disable a user account
require './samba-users-lib.pl';
&ReadParse();
my $user = $in{'user'};
my $action = $in{'action'};
&error($text{'noUser'}) if ($user eq '');

my ($rv, $out);
if ($action eq 'enable') {
	($rv, $out) = &enable_user($user);
	}
else {
	($rv, $out) = &disable_user($user);
	}

if ($rv) {
	&error("<pre>" . &html_escape($out) . "</pre>");
	}
else {
	&redirect("user_view.cgi?user=" . &urlize($user));
	}
