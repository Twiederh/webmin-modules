#!/usr/bin/perl
# Install, start, stop or remove the SCEP service
require './ca-server-lib.pl';
&ReadParse();
&ca_require();
&error_setup($text{'scep_service_err'});
&has_command("systemctl") || &error($text{'scep_esystemd'});

my $e;
if ($in{'install'}) { $e = &scep_install_service(); }
elsif ($in{'remove'}) { &scep_remove_service(); }
elsif ($in{'start'}) { $e = &scep_service_action('start'); }
elsif ($in{'stop'}) { $e = &scep_service_action('stop'); }
elsif ($in{'restart'}) { $e = &scep_service_action('restart'); }
&error("<pre>" . &html_escape($e) . "</pre>") if ($e);
&webmin_log("service", "scep");
&redirect("scep.cgi");
