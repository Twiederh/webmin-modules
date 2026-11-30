#!/usr/bin/perl
require './udm-ad-dns-lib.pl';
&ReadParse();
my $view = $in{'view'} || 'manual';

&ui_print_header(undef, $text{'index_title'}, "");

print "<p>";
print "<a href='index.cgi?view=manual'><b>", $text{'tab_manual'}, "</b></a> | ";
print "<a href='index.cgi?view=auto'><b>", $text{'tab_auto'}, "</b></a>";
print " &nbsp; | &nbsp; <a href='configure.cgi'>", $text{'config'}, "</a>";
print " &nbsp; | &nbsp; <a href='testconn.cgi'>", $text{'test_conn'}, "</a>";
print "</p><hr>\n";

if (!$config{'udm_host'} || !$config{'ad_zone'}) {
	print "<p><b>", $text{'not_configured'}, "</b></p>\n";
	print "<p><a href='configure.cgi'>", $text{'config'}, "</a></p>\n";
	&ui_print_footer("/", $text{'return_webmin'});
	exit;
	}

if ($view eq 'auto') {
	my $enabled = $config{'auto_enabled'} ? 1 : 0;
	my $interval = $config{'auto_interval'} || 15;

	print "<h3>", $text{'auto_title'}, "</h3>\n";
	print "<p>", $text{'auto_hint'}, "</p>\n";

	print "<form action=auto_save.cgi method=post>\n<table>\n";
	print "<tr><td>", $text{'f_enabled'}, "</td><td><input type=checkbox name=enabled value=1",
	      ($enabled ? " checked" : ""), "></td></tr>\n";
	print "<tr><td>", $text{'f_interval'}, "</td><td><input type=text name=interval value='",
	      &html_escape($interval), "' size=6> ", $text{'minutes'}, "<br><i>", $text{'interval_hint'}, "</i></td></tr>\n";
	print "</table>\n";
	print "<input type=submit value='", $text{'save'}, "'>\n";
	print "</form>\n";

	print "<p><a href='run_now.cgi'>", $text{'run_now'}, "</a></p>\n";

	print "<h3>", $text{'log_title'}, "</h3>\n";
	my @log = &tail_log(50);
	if (!@log) {
		print "<p>", $text{'log_empty'}, "</p>\n";
		}
	else {
		print "<pre>", &html_escape(join('', @log)), "</pre>\n";
		}
	}
else {
	print "<h3>", $text{'manual_title'}, "</h3>\n";
	print "<p>", $text{'manual_hint'}, "</p>\n";
	print "<p><a href='compare.cgi'><b>", $text{'compare_now'}, "</b></a></p>\n";
	}

&ui_print_footer("/", $text{'return_webmin'});
