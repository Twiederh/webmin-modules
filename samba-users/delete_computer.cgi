#!/usr/bin/perl
require './samba-users-lib.pl';
&ReadParse();
my $computer = $in{'computer'};
$computer =~ s/\$$//;
&error($text{'noComputer'}) if ($computer eq '');
my ($err, $dn, $attrs) = &find_object('computer', $computer);
&error(&html_escape($err)) if ($err);
&error($text{'computer_is_dc'}) if ((&ldif_val($attrs, 'userAccountControl') + 0) & (8192 | 67108864));

if (!$in{'confirm'}) {
	&ui_print_header(undef, $text{'delete_computer_title'}, "");
	print "<p>", &text('delete_computer_confirm', &html_escape($computer)), "</p>\n";
	print "<form action=delete_computer.cgi method=post>\n";
	print "<input type=hidden name=computer value='", &html_escape($computer), "'>\n";
	print "<input type=hidden name=confirm value=1>\n";
	print "<input type=submit value='", $text{'delete'}, "'>\n";
	print "</form>\n";
	&ui_print_footer("computer_view.cgi?computer=" . &urlize($computer), $text{'computer_return'});
	}
else {
	my ($rv, $out) = &delete_computer($computer);
	if ($rv) {
		&error("<pre>" . &html_escape($out) . "</pre>");
		}
	else {
		&webmin_log('delete', 'computer', $computer);
		&redirect("index.cgi?view=computers");
		}
	}
