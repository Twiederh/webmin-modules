#!/usr/bin/perl
# Enable, disable or unlock a user account
require './samba-users-lib.pl';
&ReadParse();
my $user = $in{'user'};
my $action = $in{'action'};
&error($text{'noUser'}) if ($user eq '');

my ($rv, $out) = $action eq 'enable' ? &enable_user($user) :
		 $action eq 'disable' ? &disable_user($user) :
		 $action eq 'unlock' ? &unlock_user($user) : (1, 'action?');
&show_cmd_error($out) if ($rv);
&webmin_log($action, 'user', $user);
&redirect("user_view.cgi?user=" . &urlize($user));
