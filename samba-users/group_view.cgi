#!/usr/bin/perl
# Show group details and members, and allow adding/removing members
require './samba-users-lib.pl';
&ReadParse();
my $group = $in{'group'};
&error($text{'noGroup'}) if ($group eq '');
&ui_print_header(&html_escape($group), $text{'group_title'}, "");

my ($err, $dn, $attrs) = &find_object('group', $group);
if ($err) {
	print "<p><b>", $text{'show_err'}, "</b></p><pre>", &html_escape($err), "</pre>\n";
	&ui_print_footer("index.cgi?view=groups", $text{'groups_return'});
	exit;
	}
my $g = &urlize($group);

print &ui_table_start($text{'group_title'}, "width=100%", 2);
print &ui_table_row($text{'f_groupname'}, &html_escape(&ldif_val($attrs, 'sAMAccountName')));
print &ui_table_row($text{'f_description'}, &html_escape(&ldif_val($attrs, 'description')));
print &ui_table_row($text{'f_mail'}, &html_escape(&ldif_val($attrs, 'mail'))) if (&ldif_val($attrs, 'mail') ne '');
print &ui_table_row($text{'f_gtype'}, &group_kind_text($attrs));
print &ui_table_row($text{'f_container'}, &html_escape(&container_path((&dn_split($dn))[1])));
my @parents = &groups_of($dn, {});
print &ui_table_row($text{'f_groups'}, join(", ", map { &object_link($_) } @parents)) if (@parents);
print &ui_table_end();
print &link_row([ "group_form.cgi?group=$g", $text{'edit'} ],
		[ "object_move.cgi?kind=group&name=$g", $text{'move'} ],
		[ "delete_group.cgi?group=$g", $text{'delete'} ]);

print "<h3>", $text{'f_members'}, "</h3>\n";
print &ui_form_start("save_group_members.cgi", "post");
print &ui_hidden("group", $group), &ui_hidden("op", "add");
print $text{'members_hint'}, "<br>\n", &ui_textbox("members", "", 60), " ", &ui_submit($text{'op_add'});
print &ui_form_end();

my ($merr, @members) = &group_members($dn, $attrs);
if ($merr) {
	print "<pre>", &html_escape($merr), "</pre>\n";
	}
elsif (!@members) {
	print "<p>", $text{'no_members'}, "</p>\n";
	}
else {
	print &ui_columns_start([ $text{'f_name'}, $text{'f_display'}, $text{'f_container'}, $text{'actions'} ], 100);
	foreach my $m (@members) {
		my ($mdn, $at) = @$m;
		print &ui_columns_row([ &object_link($m), &html_escape(&ldif_val($at, 'displayName')),
			&html_escape(&container_path((&dn_split($mdn))[1])),
			$at->{'primary'} ? "<i>$text{'primary_group'}</i>" :
			"<a href='save_group_members.cgi?op=remove&group=$g&member_dn=" . &urlize($mdn) . "'>" .
				$text{'op_remove'} . "</a>" ]);
		}
	print &ui_columns_end();
	}

&ui_print_footer("index.cgi?view=groups", $text{'groups_return'});
