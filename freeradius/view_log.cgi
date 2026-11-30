#!/usr/local/bin/perl
# Zeigt die letzten Zeilen der FreeRADIUS-Logdatei

use strict;
use warnings;
no warnings 'redefine';
no warnings 'uninitialized';
require './freeradius-lib.pl';
our (%text, %in, %config);
&ReadParse();

&ui_print_header(undef, $text{'log_title'}, "");

my $lines = $in{'lines'} =~ /^\d+$/ ? $in{'lines'} : ($config{'log_lines'} || 200);
$lines = 5000 if ($lines > 5000);

# Protokollierung der Anmeldungen
my $auth = &get_auth_logging();
print &ui_form_start("save_log.cgi", "post");
print &ui_table_start($text{'log_settings'}, "width=100%", 2);
print &ui_table_row($text{'log_auth'},
	&ui_yesno_radio("auth", $auth eq 'yes' ? 1 : 0)."<br>".
	$text{'log_auth_hint'});
print &ui_table_end();
print &ui_form_end([ [ "save", $text{'save'} ] ]);

# Filter
print &ui_form_start("view_log.cgi", "get");
print $text{'log_show'}," ",&ui_textbox("lines", $lines, 5)," ",
      $text{'log_lines'}," ",$text{'log_filter'}," ",
      &ui_textbox("filter", $in{'filter'}, 25)," ",
      &ui_submit($text{'log_refresh'});
print &ui_form_end();

my $log = &tail_log($in{'filter'} ne '' ? 20000 : $lines);
if (!$log) {
	print "<b>",&text('log_nofile', "<tt>".&html_escape($config{'log_file'})."</tt>"),
	      "</b><p>\n";
	}
else {
	my @l = @$log;
	if ($in{'filter'} ne '') {
		@l = grep { index(lc($_), lc($in{'filter'})) >= 0 } @l;
		@l = @l[-$lines .. -1] if (@l > $lines);
		}
	print "<pre style='white-space:pre-wrap'>";
	foreach my $line (reverse @l) {
		my $h = &html_escape($line);
		if ($line =~ /Login OK/i) {
			$h = "<font color=green>$h</font>";
			}
		elsif ($line =~ /Login incorrect|Error|ERROR|failed/) {
			$h = "<font color=red>$h</font>";
			}
		elsif ($line =~ /Warning|WARNING/) {
			$h = "<font color=orange>$h</font>";
			}
		print $h,"\n";
		}
	print "</pre>\n";
	print "<i>",$text{'log_none'},"</i><p>\n" if (!@l);
	}

&ui_print_footer("", $text{'index_return'});
