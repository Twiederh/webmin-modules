#!/usr/bin/perl
require './samba-sites-lib.pl';
&ReadParse();
my $site = $in{'site'};
&error($text{'noSite'}) if ($site eq '');

if (!$in{'confirm'}) {
	&ui_print_header(undef, $text{'delete_site_title'}, "");
	print "<p>", &text('delete_site_confirm', &html_escape($site)), "</p>\n";
	print "<form action=delete_site.cgi method=post>\n";
	print "<input type=hidden name=site value='", &html_escape($site), "'>\n";
	print "<input type=hidden name=confirm value=1>\n";
	print "<input type=submit value='", $text{'delete'}, "'>\n";
	print "</form>\n";
	&ui_print_footer("site_view.cgi?site=" . &urlize($site), $text{'site_return'});
	}
else {
	my ($rv, $out) = &delete_site($site);
	if ($rv) {
		&error("<pre>" . &html_escape($out) . "</pre>");
		}
	else {
		&redirect("index.cgi?view=sites");
		}
	}
