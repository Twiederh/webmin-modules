#!/usr/bin/perl
require './samba-users-lib.pl';
&ReadParse();
my $group = $in{'group'};
&error($text{'noGroup'}) if ($group eq '');

if (!$in{'confirm'}) {
	&ui_print_header(undef, $text{'delete_group_title'}, "");
	print "<p>", &text('delete_group_confirm', &html_escape($group)), "</p>\n";
	print "<form action=delete_group.cgi method=post>\n";
	print "<input type=hidden name=group value='", &html_escape($group), "'>\n";
	print "<input type=hidden name=confirm value=1>\n";
	print "<input type=submit value='", $text{'delete'}, "'>\n";
	print "</form>\n";
	&ui_print_footer("group_view.cgi?group=" . &urlize($group), $text{'group_return'});
	}
else {
	my ($rv, $out) = &delete_group($group);
	if ($rv) {
		&error("<pre>" . &html_escape($out) . "</pre>");
		}
	else {
		&webmin_log('delete', 'group', $group);
		&redirect("index.cgi?view=groups");
		}
	}
