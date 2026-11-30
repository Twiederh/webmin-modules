#!/usr/bin/perl
# Quick check: can we find the Configuration NC and list sites?
require './samba-sites-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'test_title'}, "");

my $nc = &configuration_nc();
print "<p>", $text{'test_config_nc'}, ": <b>", &html_escape($nc || $text{'test_not_found'}), "</b></p>\n";

if ($nc) {
	my @sites = &list_sites();
	print "<p>", $text{'test_sites_found'}, ": <b>", scalar(@sites), "</b></p>\n";
	print "<ul>\n";
	print "<li>", &html_escape($_->{'cn'}), "</li>\n" foreach (@sites);
	print "</ul>\n";
	print "<p><b>", $text{'test_ok'}, "</b></p>\n";
	}
else {
	print "<p><b>", $text{'test_fail'}, "</b></p>\n";
	}

&ui_print_footer("configure.cgi", $text{'config_title'});
