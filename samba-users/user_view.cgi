#!/usr/bin/perl
# Show details of one user
require './samba-users-lib.pl';
&ReadParse();
my $user = $in{'user'};
&error($text{'noUser'}) if ($user eq '');
&ui_print_header(&html_escape($user), $text{'user_title'}, "");

my ($err, $dn, $attrs) = &find_object('user', $user);
if ($err) {
	print "<p><b>", $text{'show_err'}, "</b></p><pre>", &html_escape($err), "</pre>\n";
	&ui_print_footer("index.cgi?view=users", $text{'users_return'});
	exit;
	}
$user = &ldif_val($attrs, 'sAMAccountName');
my $u = &urlize($user);
my $state = &account_state($dn);
my $disabled = &user_account_disabled($attrs);
my $locked = &account_locked($state);
my $uac = &ldif_val($attrs, 'userAccountControl') + 0;
my $expires = &ldif_val($attrs, 'accountExpires') || 0;
my $expdate = &expiry_date($expires);

# The large picture if there is one browsers can show, else the thumbnail
my ($pic) = grep { &image_type($_) } map { &ldif_val($attrs, $_) } @USER_PHOTO_ATTRS;
print "<p>", &photo_html($pic, 160), "</p>\n" if ($pic);

my @status = ($disabled ? "<b>$text{'status_disabled'}</b>" : $text{'status_enabled'});
push(@status, "<b style='color:#c00'>$text{'status_locked'}</b>") if ($locked);
push(@status, "<b>$text{'status_expired'}</b>")
	if ($expdate ne '' && $expires / 10000000 - 11644473600 < time());

print &ui_table_start($text{'tab_account'}, "width=100%", 4);
my $pwdlast = &ldif_val($attrs, 'pwdLastSet');
my $pwdexp = &ldif_val($state, 'msDS-UserPasswordExpiryTimeComputed');
foreach my $row (
	[ $text{'f_username'}, &html_escape($user) ],
	[ $text{'f_status'}, join(", ", @status) ],
	[ $text{'f_upn'}, &html_escape(&ldif_val($attrs, 'userPrincipalName')) ],
	[ $text{'f_container'}, &html_escape(&container_path((&dn_split($dn))[1])) ],
	[ $text{'f_expires'}, $expdate eq '' ? $text{'never'} : &text('expires_end', $expdate) ],
	[ $text{'f_lastlogon'}, &filetime(&ldif_val($attrs, 'lastLogonTimestamp')) || $text{'never'} ],
	[ $text{'f_pwdlast'}, $pwdlast eq '0' ? "<b>$text{'pwd_mustchange'}</b>" : &filetime($pwdlast) ],
	[ $text{'f_pwdexpires'}, $uac & 0x10000 ? $text{'never'} :
		$pwdlast eq '0' ? '-' : &filetime($pwdexp) || $text{'never'} ],
	[ $text{'f_created'}, &gentime(&ldif_val($attrs, 'whenCreated')) ],
	[ $text{'f_options'}, join("<br>", map { $text{"uac_$_->[0]"} } grep { $uac & $_->[1] } @UAC_OPTIONS) || '-' ],
	) {
	print &ui_table_row($row->[0], $row->[1]);
	}
print &ui_table_end();

foreach my $tab (@USER_EDIT_TABS) {
	my ($name, @attrs) = @$tab;
	@attrs = grep { &ldif_val($attrs, $_) ne '' } @attrs;
	next if (!@attrs);
	print &ui_table_start($text{"tab_$name"}, "width=100%", 4);
	foreach my $a (@attrs) {
		my $v = &ldif_val($attrs, $a);
		$v = (&dn_split($v))[0] if ($a eq 'manager');
		$v = &html_escape($v);
		$v =~ s/\n/<br>/g;
		print &ui_table_row(&attr_label($a), $v);
		}
	print &ui_table_end();
	}

print &link_row(
	[ "user_edit.cgi?user=$u", $text{'edit_attrs'} ],
	[ "user_account.cgi?user=$u", $text{'edit_account'} ],
	[ "user_photo.cgi?user=$u", $text{'photo_edit'} ],
	[ "user_password.cgi?user=$u", $text{'set_password'} ],
	$locked ? ([ "toggle_user.cgi?user=$u&action=unlock", $text{'unlock'} ]) : (),
	[ "toggle_user.cgi?user=$u&action=" . ($disabled ? 'enable' : 'disable'), $text{$disabled ? 'enable' : 'disable'} ],
	[ "object_move.cgi?kind=user&name=$u", $text{'move'} ],
	[ "delete_user.cgi?user=$u", $text{'delete'} ]);

print &groups_html('user', $user, $dn, $attrs);

if ($in{'raw'}) {
	my ($rv, $out) = &show_user($user);
	print "<pre>", &html_escape(&shorten_photos($out)), "</pre>\n";
	}
else {
	print "<p><a href='user_view.cgi?user=$u&raw=1'>", $text{'show_raw'}, "</a></p>\n";
	}

&ui_print_footer("index.cgi?view=users", $text{'users_return'});
