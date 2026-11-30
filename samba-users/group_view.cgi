#!/usr/bin/perl
# Show group details and members, and allow adding/removing members
require './samba-users-lib.pl';
&ReadParse();
my $group = $in{'group'};
&error($text{'noGroup'}) if ($group eq '');
&ui_print_header(&html_escape($group), $text{'group_title'}, "");

my ($rv, $out) = &show_group($group);
if ($rv) {
	print "<p><b>", $text{'show_err'}, "</b></p><pre>", &html_escape($out), "</pre>\n";
	&ui_print_footer("index.cgi?view=groups", $text{'groups_return'});
	exit;
	}
my ($dn, $attrs) = &parse_ldif($out);

print "<table>\n";
print "<tr><td><b>", $text{'f_groupname'}, "</b></td><td>", &html_escape(&ldif_val($attrs, 'sAMAccountName') || $group), "</td></tr>\n";
print "<tr><td><b>", $text{'f_description'}, "</b></td><td>", &html_escape(&ldif_val($attrs, 'description')), "</td></tr>\n";
print "</table>\n";

my ($mrv, $mout) = &group_members_raw($group);
my @members = $mrv ? () : &parse_list($mout);

print "<h3>", $text{'f_members'}, "</h3>\n";
if ($mrv) {
	print "<pre>", &html_escape($mout), "</pre>\n";
	}
elsif (!@members) {
	print "<p>", $text{'no_members'}, "</p>\n";
	}
else {
	print "<ul>\n";
	foreach my $m (@members) {
		print "<li><a href='user_view.cgi?user=", &urlize($m), "'>", &html_escape($m), "</a></li>\n";
		}
	print "</ul>\n";
	}

print "<h3>", $text{'manage_members'}, "</h3>\n";
print "<form action=save_group_members.cgi method=post>\n";
print "<input type=hidden name=group value='", &html_escape($group), "'>\n";
print $text{'members_hint'}, "<br>\n";
print "<input type=text name=members size=50> \n";
print "<select name=op>\n";
print "<option value=add>", $text{'op_add'}, "</option>\n";
print "<option value=remove>", $text{'op_remove'}, "</option>\n";
print "</select> \n";
print "<input type=submit value='", $text{'apply'}, "'>\n";
print "</form>\n";

print "<p><a href='delete_group.cgi?group=", &urlize($group), "'>", $text{'delete'}, "</a></p>\n";

&ui_print_footer("index.cgi?view=groups", $text{'groups_return'});
