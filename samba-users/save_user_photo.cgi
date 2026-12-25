#!/usr/bin/perl
# Store the pictures scaled by user_photo.cgi in photo and/or thumbnailPhoto
require './samba-users-lib.pl';
&ReadParse();
my $user = $in{'user'};
&error($text{'noUser'}) if ($user eq '');

my %photos;
foreach my $attr (grep { $in{'set_' . $_} } @USER_PHOTO_ATTRS) {
	my ($err, $data) = &check_photo($attr, $in{'data_' . $attr});
	&error($err) if ($err);
	$photos{$attr} = $data;
	}
&error($text{'photo_err_target'}) if (!%photos);

my ($rv, $out) = &show_user($user);
&error("<pre>" . &html_escape($out) . "</pre>") if ($rv);
my ($dn) = &parse_ldif($out);
&error($text{'photo_err_dn'}) if (!$dn);

($rv, $out) = &set_user_photos($dn, %photos);
&error("<pre>" . &html_escape($out) . "</pre>") if ($rv);
&webmin_log("modify", "photo", $user);
&redirect("user_photo.cgi?user=" . &urlize($user));
