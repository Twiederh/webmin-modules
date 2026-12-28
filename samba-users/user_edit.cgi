#!/usr/bin/perl
# Edit free-form attributes of an existing user (via ldbmodify, locally on
# the DC or over LDAP in remote mode)
require './samba-users-lib.pl';
&ReadParse();
my $user = $in{'user'};
&error($text{'noUser'}) if ($user eq '');
my ($err, $dn, $attrs) = &find_object('user', $user);
&error(&html_escape($err)) if ($err);

&ui_print_header(&html_escape($user), $text{'edit_user_title'}, "");
print "<p><i>", $text{'edit_attrs_hint'}, "</i></p>\n";
print &ui_form_start("save_user_edit.cgi", "post");
print &ui_hidden("user", $user);
foreach my $tab (@USER_EDIT_TABS) {
	my ($name, @attrs) = @$tab;
	print &ui_table_start($text{"tab_$name"}, "width=100%", 2);
	foreach my $a (@attrs) {
		my $v = &ldif_val($attrs, $a);
		if ($a eq 'manager' && $v ne '') {
			my ($rv, $out, @e) = &ldb_search($v, 'base', '(objectClass=*)', 'sAMAccountName');
			$v = $rv || !@e ? $v : &object_name($e[0]);
			}
		print &ui_table_row(&attr_label($a), $a =~ /^(info|streetAddress)$/ ?
			&ui_textarea("attr_$a", $v, 3, 45) : &ui_textbox("attr_$a", $v, 45) .
				($a eq 'manager' ? " <i>$text{'manager_hint'}</i>" : ""));
		}
	print &ui_table_end();
	}
print &ui_form_end([ [ undef, $text{'save'} ] ]);
&ui_print_footer("user_view.cgi?user=" . &urlize($user), $text{'user_return'});
