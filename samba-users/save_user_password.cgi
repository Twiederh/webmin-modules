#!/usr/bin/perl
require './samba-users-lib.pl';
&ReadParse();
my $user = $in{'user'};
&error($text{'noUser'}) if ($user eq '');
&error($text{'need_password'}) if ($in{'password'} eq '');
&error($text{'password_mismatch'}) if ($in{'password'} ne $in{'password2'});

my ($rv, $out) = &setpassword_user($user, $in{'password'}, $in{'mustchange'});
&show_cmd_error($out) if ($rv);
&webmin_log('password', 'user', $user);
if ($in{'unlock'}) {
	($rv, $out) = &unlock_user($user);
	&show_cmd_error($out) if ($rv);
	&webmin_log('unlock', 'user', $user);
	}
&redirect("user_view.cgi?user=" . &urlize($user));
