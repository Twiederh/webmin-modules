#!/usr/bin/perl
require './samba-users-lib.pl';
&ReadParse();
my $username = $in{'username'};
&error($text{'noUser'}) if ($username eq '');
&error($text{'need_password'}) if ($in{'password'} eq '');

my ($rv, $out) = &create_user($username, $in{'password'},
	'given' => $in{'given'}, 'surname' => $in{'surname'},
	'display' => $in{'display'}, 'mail' => $in{'mail'},
	'description' => $in{'description'}, 'mustchange' => $in{'mustchange'});

if ($rv) {
	&error("<pre>" . &html_escape($out) . "</pre>");
	}
else {
	&redirect("user_view.cgi?user=" . &urlize($username));
	}
