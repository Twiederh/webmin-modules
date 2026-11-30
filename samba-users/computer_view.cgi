#!/usr/bin/perl
require './samba-users-lib.pl';
&ReadParse();
my $computer = $in{'computer'};
&error($text{'noComputer'}) if ($computer eq '');
&ui_print_header(&html_escape($computer), $text{'computer_title'}, "");

my ($rv, $out) = &show_computer($computer);
if ($rv) {
	print "<p><b>", $text{'show_err'}, "</b></p><pre>", &html_escape($out), "</pre>\n";
	&ui_print_footer("index.cgi?view=computers", $text{'computers_return'});
	exit;
	}

my ($dn, $attrs) = &parse_ldif($out);
my $disabled = &user_account_disabled($attrs);

print "<table>\n";
foreach my $row (
	[ $text{'f_computername'}, &ldif_val($attrs, 'sAMAccountName') || $computer ],
	[ $text{'f_dnshostname'}, &ldif_val($attrs, 'dNSHostName') ],
	[ $text{'f_os'}, &ldif_val($attrs, 'operatingSystem') ],
	[ $text{'f_osversion'}, &ldif_val($attrs, 'operatingSystemVersion') ],
	[ $text{'f_description'}, &ldif_val($attrs, 'description') ],
	[ $text{'f_created'}, &ldif_val($attrs, 'whenCreated') ],
	) {
	print "<tr><td><b>", $row->[0], "</b></td><td>", &html_escape($row->[1]), "</td></tr>\n";
	}
print "<tr><td><b>", $text{'f_status'}, "</b></td><td>",
      ($disabled ? "<b>".$text{'status_disabled'}."</b>" : $text{'status_enabled'}), "</td></tr>\n";
print "</table>\n";

print "<p><a href='delete_computer.cgi?computer=", &urlize($computer), "'>", $text{'delete'}, "</a></p>\n";

print "<p><a href='computer_view.cgi?computer=", &urlize($computer), "&raw=1'>", $text{'show_raw'}, "</a></p>\n"
	if (!$in{'raw'});
print "<pre>", &html_escape($out), "</pre>\n" if ($in{'raw'});

&ui_print_footer("index.cgi?view=computers", $text{'computers_return'});
