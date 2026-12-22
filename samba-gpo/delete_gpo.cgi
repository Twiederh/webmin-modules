#!/usr/bin/perl
# Delete a group policy object -- asks for confirmation first
require './samba-gpo-lib.pl';
&ReadParse();

my $guid = $in{'guid'};
&valid_guid($guid) || &error($text{'err_badguid'});

if ($ENV{'REQUEST_METHOD'} ne 'POST' || !$in{'confirm'}) {
	&ui_print_header(undef, $text{'delete_title'}, "");
	print "<form action=delete_gpo.cgi method=post>\n";
	print &ui_hidden("guid", $guid), "\n";
	print "<input type=hidden name=confirm value=1>\n";
	print "<p><b>", &text('delete_question', &html_escape($guid)), "</b></p>\n";
	print "<input type=submit value='", $text{'delete_confirm_btn'}, "'>\n";
	print "</form>\n";
	&ui_print_footer("gpo_view.cgi?guid=" . &urlize($guid), $text{'index_return'});
	exit;
	}

my ($rv, $out) = &delete_gpo($guid);
&error($text{'err_failed'} . "<pre>" . &html_escape($out) . "</pre>") if ($rv);

&webmin_log('delete', 'gpo', $guid);
&redirect('index.cgi');
