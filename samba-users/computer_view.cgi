#!/usr/bin/perl
require './samba-users-lib.pl';
&ReadParse();
my $computer = $in{'computer'};
&error($text{'noComputer'}) if ($computer eq '');
(my $shown = $computer) =~ s/\$$//;
&ui_print_header(&html_escape($shown), $text{'computer_title'}, "");

my ($err, $dn, $attrs) = &find_object('computer', $computer);
if ($err) {
	print "<p><b>", $text{'show_err'}, "</b></p><pre>", &html_escape($err), "</pre>\n";
	&ui_print_footer("index.cgi?view=computers", $text{'computers_return'});
	exit;
	}
$computer = &ldif_val($attrs, 'sAMAccountName');
my $c = &urlize($computer);
my $disabled = &user_account_disabled($attrs);
# Bits of a (read-only) domain controller
my $is_dc = (&ldif_val($attrs, 'userAccountControl') + 0) & (8192 | 67108864);

print &ui_table_start($text{'computer_title'}, "width=100%", 4);
foreach my $row (
	[ $text{'f_computername'}, &html_escape($shown) ],
	[ $text{'f_status'}, $disabled ? "<b>$text{'status_disabled'}</b>" : $text{'status_enabled'} ],
	[ $text{'f_dnshostname'}, &html_escape(&ldif_val($attrs, 'dNSHostName')) ],
	[ $text{'f_container'}, &html_escape(&container_path((&dn_split($dn))[1])) ],
	[ $text{'f_os'}, &html_escape(&ldif_val($attrs, 'operatingSystem')) ],
	[ $text{'f_osversion'}, &html_escape(&ldif_val($attrs, 'operatingSystemVersion')) ],
	[ $text{'f_description'}, &html_escape(&ldif_val($attrs, 'description')) ],
	[ $text{'dc_type'}, $text{$is_dc ? 'type_dc' : 'type_member'} ],
	[ $text{'f_lastlogon'}, &filetime(&ldif_val($attrs, 'lastLogonTimestamp')) || $text{'never'} ],
	[ $text{'f_pwdlast'}, &filetime(&ldif_val($attrs, 'pwdLastSet')) || $text{'never'} ],
	[ $text{'f_created'}, &gentime(&ldif_val($attrs, 'whenCreated')) ],
	) {
	print &ui_table_row($row->[0], $row->[1]);
	}
print &ui_table_end();

# Changing the account of a domain controller here would cut it off from the
# domain; removing one is the job of the "Domain controllers" tab
if ($is_dc) {
	print "<p><i>", $text{'computer_is_dc'}, "</i></p>\n";
	}
else {
	print &link_row(
		[ "toggle_computer.cgi?computer=$c&action=" . ($disabled ? 'enable' : 'disable'),
		  $text{$disabled ? 'enable' : 'disable'} ],
		[ "toggle_computer.cgi?computer=$c&action=reset", $text{'reset_computer'} ],
		[ "object_move.cgi?kind=computer&name=$c", $text{'move_only'} ],
		[ "delete_computer.cgi?computer=$c", $text{'delete'} ]);
	}
print &groups_html('computer', $computer, $dn, $attrs);

if ($in{'raw'}) {
	my ($rv, $out) = &show_computer($computer);
	print "<pre>", &html_escape($out), "</pre>\n";
	}
else {
	print "<p><a href='computer_view.cgi?computer=$c&raw=1'>", $text{'show_raw'}, "</a></p>\n";
	}

&ui_print_footer("index.cgi?view=computers", $text{'computers_return'});
