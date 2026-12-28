#!/usr/bin/perl
require './samba-sites-lib.pl';
&ReadParse();
my $link = $in{'link'};
&error($text{'noSitelink'}) if ($link eq '');

if (!$in{'confirm'}) {
	&ui_print_header(undef, $text{'delete_sitelink_title'}, "");
	print "<p>", &text('delete_sitelink_confirm', &html_escape($link)), "</p>\n";
	print "<form action=delete_sitelink.cgi method=post>\n";
	print "<input type=hidden name=link value='", &html_escape($link), "'>\n";
	print "<input type=hidden name=confirm value=1>\n";
	print "<input type=submit value='", $text{'delete'}, "'>\n";
	print "</form>\n";
	&ui_print_footer("index.cgi?view=sitelinks", $text{'sitelinks_return'});
	}
else {
	my ($rv, $out) = &delete_sitelink($link);
	if ($rv) {
		&error("<pre>" . &html_escape($out) . "</pre>");
		}
	else {
		&webmin_log('delete', 'sitelink', $link);
		&redirect("index.cgi?view=sitelinks");
		}
	}
