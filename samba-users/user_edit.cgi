#!/usr/bin/perl
# Edit free-form attributes of an existing user (via ldbmodify against the
# local database -- requires Webmin to run directly on the domain controller)
require './samba-users-lib.pl';
&ReadParse();
my $user = $in{'user'};
&error($text{'noUser'}) if ($user eq '');

my ($rv, $out) = &show_user($user);
&error("<pre>" . &html_escape($out) . "</pre>") if ($rv);
my ($dn, $attrs) = &parse_ldif($out);

&ui_print_header(&html_escape($user), $text{'edit_user_title'}, "");

print "<p><i>", $text{'edit_attrs_hint'}, "</i></p>\n";

print "<form action=save_user_edit.cgi method=post>\n";
print "<input type=hidden name=user value='", &html_escape($user), "'>\n";
print "<input type=hidden name=dn value='", &html_escape($dn), "'>\n";
print "<table>\n";

my %labels = (
	'displayName' => $text{'f_display'},
	'givenName' => $text{'f_given'},
	'sn' => $text{'f_surname'},
	'mail' => $text{'f_mail'},
	'description' => $text{'f_description'},
	'telephoneNumber' => $text{'f_phone'},
	'physicalDeliveryOfficeName' => $text{'f_office'},
	'department' => $text{'f_department'},
	'company' => $text{'f_company'},
	'title' => $text{'f_title'},
);

foreach my $attr (@USER_EDIT_ATTRS) {
	print "<tr><td>", $labels{$attr}, "</td><td>",
	      "<input type=text name='attr_", $attr, "' value='",
	      &html_escape(&ldif_val($attrs, $attr)), "' size=45></td></tr>\n";
	}
print "</table>\n";
print "<input type=submit value='", $text{'save'}, "'>\n";
print "</form>\n";

&ui_print_footer("user_view.cgi?user=" . &urlize($user), $text{'user_return'});
