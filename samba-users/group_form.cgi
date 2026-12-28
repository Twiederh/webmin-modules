#!/usr/bin/perl
# Create a group, or edit description, scope and type of an existing one
require './samba-users-lib.pl';
&ReadParse();
my $group = $in{'group'};
my ($err, $dn, $attrs, $scope, $type, $builtin) = (undef, undef, {}, 'Global', 'Security');
if ($group ne '') {
	($err, $dn, $attrs) = &find_object('group', $group);
	&error(&html_escape($err)) if ($err);
	($scope, $type, $builtin) = &group_kind($attrs);
	}
my $title = $group ne '' ? $text{'edit_group_title'} : $text{'add_group_title'};
&ui_print_header($group ne '' ? &html_escape($group) : undef, $title, "");

print &ui_form_start("save_group.cgi", "post");
print &ui_hidden("group", $group) if ($group ne '');
print &ui_table_start($title, undef, 2);
print &ui_table_row($text{'f_container'}, &container_select("ou", $in{'ou'} || "CN=Users," . &domain_nc()))
	if ($group eq '');
print &ui_table_row($text{'f_groupname'}, &ui_textbox("name", $group, 40));
print &ui_table_row($text{'f_description'}, &ui_textbox("description", &ldif_val($attrs, 'description'), 50));
print &ui_table_row($text{'f_mail'}, &ui_textbox("mail", &ldif_val($attrs, 'mail'), 40));
if ($builtin) {
	print &ui_table_row($text{'f_gtype'}, &group_kind_text($attrs));
	}
else {
	print &ui_table_row($text{'f_scope'}, &ui_radio("scope", $scope,
		[ map { [ $_, $text{"scope_$_"} ] } ('Domain', 'Global', 'Universal') ]));
	print &ui_table_row($text{'f_gtype'}, &ui_radio("type", $type,
		[ map { [ $_, $text{"gtype_$_"} ] } ('Security', 'Distribution') ]));
	}
print &ui_table_end();
print &ui_form_end([ [ undef, $text{'save'} ] ]);

&ui_print_footer($group ne '' ? ("group_view.cgi?group=" . &urlize($group), $text{'group_return'}) :
			       ("index.cgi?view=groups", $text{'groups_return'}));
