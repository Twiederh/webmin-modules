#!/usr/bin/perl
# Seize all FSMO roles onto the DC this module works against, so that an
# orphaned role holder can then be removed.
require './samba-users-lib.pl';
&ReadParse();
my $name = uc($in{'dc'});
my $own = &own_dc_name();

if (!$in{'confirm'}) {
	&ui_print_header(undef, $text{'dc_seize'}, "");
	print "<p>", &text('dc_seize_confirm', &html_escape($own), &html_escape($name)), "</p>\n";
	print "<form action=seize_fsmo.cgi method=post>\n";
	print "<input type=hidden name=dc value='", &html_escape($name), "'>\n";
	print "<input type=hidden name=confirm value=1>\n";
	print "<input type=submit value='", $text{'dc_seize'}, "'>\n";
	print "</form>\n";
	&ui_print_footer("dc_view.cgi?dc=" . &urlize($name), $text{'dc_return'});
	exit;
	}

my ($rv, $out) = &seize_all_roles();
&ui_print_header(undef, $text{'dc_seize'}, "");
print "<p><b>", ($rv ? $text{'dc_seize_failed'} : &text('dc_seize_done', &html_escape($own))), "</b></p>\n";
print "<pre>", &html_escape($out), "</pre>\n";
&webmin_log("seize", "fsmo", $own) if (!$rv);
&ui_print_footer("dc_view.cgi?dc=" . &urlize($name), $text{'dc_return'});
