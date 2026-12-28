#!/usr/bin/perl
require './samba-users-lib.pl';
&ReadParse();
my $username = $in{'username'};
&error($text{'noUser'}) if ($username eq '');
&error($text{'need_password'}) if ($in{'password'} eq '');

my ($rv, $out) = &create_user($username, $in{'password'},
	'given' => $in{'given'}, 'surname' => $in{'surname'},
	'phone' => $in{'phone'}, 'mail' => $in{'mail'},
	'description' => $in{'description'}, 'mustchange' => $in{'mustchange'});

if ($rv) {
	&error("<pre>" . &html_escape($out) . "</pre>");
	}

# samba-tool user create has no option for the display name: set it afterwards
if ($in{'display'} ne '') {
	my ($srv, $sout) = &show_user($username);
	my ($dn) = &parse_ldif($sout);
	&error("<pre>" . &html_escape($sout) . "</pre>") if ($srv || !$dn);
	my ($erv, $eout) = &edit_user_attrs($dn, 'displayName' => $in{'display'});
	&error("<pre>" . &html_escape($eout) . "</pre>") if ($erv);
	}

&redirect("user_view.cgi?user=" . &urlize($username));
