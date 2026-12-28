#!/usr/bin/perl
# Install, start, stop or remove the service for automatic enrollment
require './ca-server-lib.pl';
&ReadParse();
&ca_require();
&error_setup($text{'enroll_service_err'});
&has_command("systemctl") || &error($text{'scep_esystemd'});
my $s = &enroll_service();

my $e;
if ($in{'remove'}) { &service_remove($s); }
elsif ($in{'stop'}) { $e = &service_action($s, 'stop'); }
else {
	&error($text{'enroll_notready'}) if (&enroll_missing() || &enroll_missing_software());
	if ($in{'install'}) { $e = &service_install($s); }
	elsif ($in{'start'}) { $e = &service_action($s, 'start'); }
	elsif ($in{'restart'}) { $e = &service_action($s, 'restart'); }
	# A port in use or a similar problem shows only after the start
	if (!$e) {
		sleep(2);
		$e = &backquote_command("journalctl -u $s -n 10 --no-pager 2>&1")
			if (!&service_active($s));
		}
	}
&error("<pre>" . &html_escape($e) . "</pre>") if ($e);
&webmin_log("service", "enroll");
&redirect("enroll.cgi");
