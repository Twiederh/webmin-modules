#!/usr/bin/perl
# Show details of one user
require './samba-users-lib.pl';
&ReadParse();
my $user = $in{'user'};
&error($text{'noUser'}) if ($user eq '');
&ui_print_header(&html_escape($user), $text{'user_title'}, "");

my ($rv, $out) = &show_user($user);
if ($rv) {
	print "<p><b>", $text{'show_err'}, "</b></p><pre>", &html_escape($out), "</pre>\n";
	&ui_print_footer("index.cgi?view=users", $text{'users_return'});
	exit;
	}

my ($dn, $attrs) = &parse_ldif($out);
my $disabled = &user_account_disabled($attrs);

# The large picture if there is one browsers can show, else the thumbnail
my ($pic) = grep { &image_type($_) } map { &ldif_val($attrs, $_) } @USER_PHOTO_ATTRS;
print "<p>", &photo_html($pic, 160), "</p>\n" if ($pic);

print "<table>\n";
foreach my $row (
	[ $text{'f_username'}, &ldif_val($attrs, 'sAMAccountName') || $user ],
	[ $text{'f_display'}, &ldif_val($attrs, 'displayName') ],
	[ $text{'f_given'}, &ldif_val($attrs, 'givenName') ],
	[ $text{'f_surname'}, &ldif_val($attrs, 'sn') ],
	[ $text{'f_upn'}, &ldif_val($attrs, 'userPrincipalName') ],
	[ $text{'f_mail'}, &ldif_val($attrs, 'mail') ],
	[ $text{'f_description'}, &ldif_val($attrs, 'description') ],
	[ $text{'f_office'}, &ldif_val($attrs, 'physicalDeliveryOfficeName') ],
	[ $text{'f_phone'}, &ldif_val($attrs, 'telephoneNumber') ],
	[ $text{'f_department'}, &ldif_val($attrs, 'department') ],
	[ $text{'f_company'}, &ldif_val($attrs, 'company') ],
	[ $text{'f_title'}, &ldif_val($attrs, 'title') ],
	[ $text{'f_created'}, &ldif_val($attrs, 'whenCreated') ],
	) {
	print "<tr><td><b>", $row->[0], "</b></td><td>", &html_escape($row->[1]), "</td></tr>\n";
	}
print "<tr><td><b>", $text{'f_status'}, "</b></td><td>",
      ($disabled ? "<b>".$text{'status_disabled'}."</b>" : $text{'status_enabled'}), "</td></tr>\n";
print "</table>\n";

if ($attrs->{'memberOf'}) {
	print "<h3>", $text{'f_groups'}, "</h3><ul>\n";
	foreach my $g (@{$attrs->{'memberOf'}}) {
		my $cn = $g;
		$cn =~ s/^CN=([^,]*),.*$/$1/;
		print "<li><a href='group_view.cgi?group=", &urlize($cn), "'>", &html_escape($cn), "</a></li>\n";
		}
	print "</ul>\n";
	}

print "<p>\n";
print "<a href='user_edit.cgi?user=", &urlize($user), "'>", $text{'edit_attrs'}, "</a> | ";
print "<a href='user_photo.cgi?user=", &urlize($user), "'>", $text{'photo_edit'}, "</a> | ";
print "<a href='user_password.cgi?user=", &urlize($user), "'>", $text{'set_password'}, "</a> | ";
print "<a href='user_expiry.cgi?user=", &urlize($user), "'>", $text{'set_expiry'}, "</a> | ";
if ($disabled) {
	print "<a href='toggle_user.cgi?user=", &urlize($user), "&action=enable'>", $text{'enable'}, "</a> | ";
	}
else {
	print "<a href='toggle_user.cgi?user=", &urlize($user), "&action=disable'>", $text{'disable'}, "</a> | ";
	}
print "<a href='delete_user.cgi?user=", &urlize($user), "'>", $text{'delete'}, "</a>\n";
print "</p>\n";

print "<p><a href='user_view.cgi?user=", &urlize($user), "&raw=1'>", $text{'show_raw'}, "</a></p>\n"
	if (!$in{'raw'});
print "<pre>", &html_escape(&shorten_photos($out)), "</pre>\n" if ($in{'raw'});

&ui_print_footer("index.cgi?view=users", $text{'users_return'});
