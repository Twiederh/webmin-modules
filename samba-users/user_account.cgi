#!/usr/bin/perl
# Logon names, account options and expiry ("Account" tab of ADUC)
require './samba-users-lib.pl';
&ReadParse();
my $user = $in{'user'};
&error($text{'noUser'}) if ($user eq '');
my ($err, $dn, $attrs) = &find_object('user', $user);
&error(&html_escape($err)) if ($err);
my $uac = &ldif_val($attrs, 'userAccountControl') + 0;

if ($in{'save'}) {
	my %changes;
	my $sam = $in{'sam'};
	my $upn = $in{'upn'};
	foreach ($sam, $upn) { s/^\s+|\s+$//g; }
	if ($sam ne $user) {
		my $serr = &check_sam($sam, 20);
		&error($serr) if ($serr);
		$changes{'sAMAccountName'} = $sam;
		}
	if ($upn ne &ldif_val($attrs, 'userPrincipalName')) {
		&error($text{'err_upn'}) if ($upn ne '' && $upn !~ /^[^\s\@]+\@[^\s\@]+$/);
		if ($upn ne '') {
			my ($rv, $out, @e) = &ldb_search(&domain_nc(), 'sub',
				"(userPrincipalName=" . &filter_escape($upn) . ")", 'sAMAccountName');
			&error(&text('err_upn_used', &html_escape(&object_name($e[0])))) if (@e && lc($e[0]->[0]) ne lc($dn));
			}
		$changes{'userPrincipalName'} = $upn;
		}
	my $new = $uac;
	foreach my $o (@UAC_OPTIONS) {
		$new = $in{"uac_$o->[0]"} ? $new | $o->[1] : $new & ~$o->[1];
		}
	$changes{'userAccountControl'} = $new if ($new != $uac);
	my $was0 = &ldif_val($attrs, 'pwdLastSet') eq '0';
	&error($text{'mustchange_noexpire'}) if ($in{'mustchange'} && ($new & 0x10000));
	# -1 stands for "now"
	$changes{'pwdLastSet'} = $in{'mustchange'} ? '0' : '-1' if (($in{'mustchange'} ? 1 : 0) != ($was0 ? 1 : 0));
	my $date = $in{'expmode'} ? $in{'expdate'} : '';
	$date =~ s/\s//g;
	&error($text{'err_date'}) if ($in{'expmode'} && $date eq '');
	if ($date ne &expiry_date(&ldif_val($attrs, 'accountExpires'))) {
		my $v = &expiry_value($date);
		&error($text{'err_date'}) if (!defined($v));
		$changes{'accountExpires'} = $v;
		}
	if (%changes) {
		my ($rv, $out) = &apply_ldb_changes($dn, %changes);
		&show_cmd_error($out) if ($rv);
		&webmin_log('modify', 'user', $user, { 'attrs' => join(' ', sort keys %changes) });
		}
	&redirect("user_view.cgi?user=" . &urlize($sam));
	exit;
	}

&ui_print_header(&html_escape($user), $text{'edit_account'}, "");
print &ui_form_start("user_account.cgi", "post");
print &ui_hidden("user", $user), &ui_hidden("save", 1);
print &ui_table_start($text{'tab_account'}, undef, 2);
print &ui_table_row($text{'f_username'}, &ui_textbox("sam", $user, 30, 0, 20) . " <i>$text{'sam_hint'}</i>");
print &ui_table_row($text{'f_upn'}, &ui_textbox("upn", &ldif_val($attrs, 'userPrincipalName'), 45));
print &ui_table_row($text{'f_options'}, join("<br>",
	&ui_checkbox("mustchange", 1, $text{'f_mustchange'}, &ldif_val($attrs, 'pwdLastSet') eq '0'),
	map { &ui_checkbox("uac_$_->[0]", 1, $text{"uac_$_->[0]"}, $uac & $_->[1]) } @UAC_OPTIONS));
my $date = &expiry_date(&ldif_val($attrs, 'accountExpires'));
print &ui_table_row($text{'f_expires'},
	&ui_radio("expmode", $date eq '' ? 0 : 1, [ [ 0, $text{'never'} . "<br>" ], [ 1, $text{'expires_at'} ] ]) .
	" <input type=date name=expdate value='" . &html_escape($date) . "'>");
print &ui_table_end();
print &ui_form_end([ [ undef, $text{'save'} ] ]);
&ui_print_footer("user_view.cgi?user=" . &urlize($user), $text{'user_return'});
