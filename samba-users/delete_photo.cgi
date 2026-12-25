#!/usr/bin/perl
# Remove photo or thumbnailPhoto from a user, after confirmation
require './samba-users-lib.pl';
&ReadParse();
my $user = $in{'user'};
my ($attr) = grep { $_ eq $in{'attr'} } @USER_PHOTO_ATTRS;
&error($text{'noUser'}) if ($user eq '');
&error($text{'photo_err_attr'}) if (!$attr);

if (!$in{'confirm'}) {
	&ui_print_header(undef, $text{'photo_delete_title'}, "");
	print "<p>", &text('photo_delete_confirm', &html_escape($user), $attr), "</p>\n";
	print "<form action=delete_photo.cgi method=post>\n";
	print "<input type=hidden name=user value='", &html_escape($user), "'>\n";
	print "<input type=hidden name=attr value='", $attr, "'>\n";
	print "<input type=hidden name=confirm value=1>\n";
	print "<input type=submit value='", $text{'delete'}, "'>\n";
	print "</form>\n";
	&ui_print_footer("user_photo.cgi?user=" . &urlize($user), $text{'photo_return'});
	exit;
	}

my ($rv, $out) = &show_user($user);
&error("<pre>" . &html_escape($out) . "</pre>") if ($rv);
my ($dn) = &parse_ldif($out);
&error($text{'photo_err_dn'}) if (!$dn);

($rv, $out) = &set_user_photos($dn, $attr => '');
&error("<pre>" . &html_escape($out) . "</pre>") if ($rv);
&webmin_log("delete", "photo", $user);
&redirect("user_photo.cgi?user=" . &urlize($user));
