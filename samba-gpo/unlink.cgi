#!/usr/bin/perl
# Remove the link of a group policy object from a container -- asks first
require './samba-gpo-lib.pl';
&ReadParse();

my $guid = $in{'guid'};
&valid_guid($guid) || &error($text{'err_badguid'});
my $container = $in{'container'};
$container =~ s/^\s+|\s+$//g if (defined($container));
&valid_dn($container) || &error($text{'err_baddn'});

if ($ENV{'REQUEST_METHOD'} ne 'POST' || !$in{'confirm'}) {
	&ui_print_header(undef, $text{'unlink_title'}, "");
	print "<form action=unlink.cgi method=post>\n";
	print &ui_hidden("guid", $guid), "\n";
	print &ui_hidden("container", $container), "\n";
	print "<input type=hidden name=confirm value=1>\n";
	print "<p><b>", &text('unlink_question', &html_escape($guid), &html_escape($container)), "</b></p>\n";
	print "<input type=submit value='", $text{'unlink_btn'}, "'>\n";
	print "</form>\n";
	&ui_print_footer("gpo_view.cgi?guid=" . &urlize($guid), $text{'index_return'});
	exit;
	}

my ($rv, $out) = &del_link($container, $guid);
&error($text{'err_failed'} . "<pre>" . &html_escape($out) . "</pre>") if ($rv);

&webmin_log('unlink', 'gpo', $guid, { 'container' => $container });
&redirect("gpo_view.cgi?guid=" . &urlize($guid));
