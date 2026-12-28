#!/usr/bin/perl
# Enable, disable or reset a computer account
require './samba-users-lib.pl';
&ReadParse();
my ($computer, $action) = ($in{'computer'}, $in{'action'});
&error($text{'noComputer'}) if ($computer eq '' || $action !~ /^(enable|disable|reset)$/);
my ($err, $dn, $attrs) = &find_object('computer', $computer);
&error(&html_escape($err)) if ($err);
my $uac = &ldif_val($attrs, 'userAccountControl') + 0;
&error($text{'computer_is_dc'}) if ($uac & (8192 | 67108864));
my $sam = &ldif_val($attrs, 'sAMAccountName');
(my $shown = $sam) =~ s/\$$//;

if ($action ne 'enable' && !$in{'confirm'}) {
	my $button = $text{$action eq 'reset' ? 'reset_computer' : 'disable'};
	&ui_print_header(&html_escape($shown), $button, "");
	print "<p>", &text("computer_${action}_confirm", &html_escape($shown)), "</p>\n";
	print &ui_form_start("toggle_computer.cgi", "post");
	print &ui_hidden("computer", $sam), &ui_hidden("action", $action), &ui_hidden("confirm", 1);
	print &ui_form_end([ [ undef, $button ] ]);
	&ui_print_footer("computer_view.cgi?computer=" . &urlize($sam), $text{'computer_return'});
	exit;
	}
my ($rv, $out) = $action eq 'reset' ? &reset_computer($sam) :
	&apply_ldb_changes($dn, 'userAccountControl' => $action eq 'enable' ? $uac & ~2 : $uac | 2);
&show_cmd_error($out) if ($rv);
&webmin_log($action, 'computer', $shown);
&redirect("computer_view.cgi?computer=" . &urlize($sam));
