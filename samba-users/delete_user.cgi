#!/usr/bin/perl
require './samba-users-lib.pl';
&ReadParse();
my $user = $in{'user'};
&error($text{'noUser'}) if ($user eq '');

if (!$in{'confirm'}) {
	&ui_print_header(undef, $text{'delete_user_title'}, "");
	print "<p>", &text('delete_user_confirm', &html_escape($user)), "</p>\n";
	print "<form action=delete_user.cgi method=post>\n";
	print "<input type=hidden name=user value='", &html_escape($user), "'>\n";
	print "<input type=hidden name=confirm value=1>\n";
	print "<input type=submit value='", $text{'delete'}, "'>\n";
	print "</form>\n";
	&ui_print_footer("user_view.cgi?user=" . &urlize($user), $text{'user_return'});
	}
else {
	my ($rv, $out) = &delete_user($user);
	if ($rv) {
		&error("<pre>" . &html_escape($out) . "</pre>");
		}
	else {
		&webmin_log('delete', 'user', $user);
		&redirect("index.cgi?view=users");
		}
	}
