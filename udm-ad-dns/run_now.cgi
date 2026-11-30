#!/usr/bin/perl
# Trigger one automatic sync pass immediately (same logic as the cron job)
require './udm-ad-dns-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'run_now'}, "");

my $summary = &run_sync_and_log(\%config, &log_file());
print "<p><b>", &html_escape($summary), "</b></p>\n";

my @log = &tail_log(50);
print "<pre>", &html_escape(join('', @log)), "</pre>\n";

&ui_print_footer("index.cgi?view=auto", $text{'index_return'});
