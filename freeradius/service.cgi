#!/usr/local/bin/perl
# Dienst starten, stoppen, neu starten oder Konfiguration pruefen

use strict;
use warnings;
no warnings 'redefine';
no warnings 'uninitialized';
require './freeradius-lib.pl';
our (%text, %in);
&ReadParse();

my $act = $in{'action'};
if ($act eq 'check') {
	my ($ok, $out) = &test_config();
	&ui_print_header(undef, $text{'check_title'}, "");
	print &ui_alert_box($ok ? $text{'check_ok'} : $text{'check_failed'},
			    $ok ? 'success' : 'danger');
	print &ui_hidden_start($text{'check_output'}, "output", !$ok);
	print "<pre style='max-height:40em;overflow:auto'>",
	      &html_escape($ok ? $out : &config_error_excerpt($out)."\n\n----\n\n".$out),
	      "</pre>\n";
	print &ui_hidden_end("output");
	&ui_print_footer("", $text{'index_return'});
	exit;
	}

$act =~ /^(start|stop|restart)$/ || &error($text{'service_eaction'});
&error_setup($text{'service_err'});
if ($act ne 'stop') {
	my ($ok, $out) = &test_config();
	&error($text{'apply_echeck'}."<pre>".
	       &html_escape(&config_error_excerpt($out))."</pre>") if (!$ok);
	}
my $err = &service_action($act);
&error("<pre>".&html_escape($err)."</pre>") if ($err);
&webmin_log($act);
&redirect("");
