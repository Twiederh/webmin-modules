#!/usr/bin/perl
require './pocketid-saml-lib.pl';
&ReadParse();
&error_setup($text{'service_err'});
my $a = $in{'action'};
my $err;
if ($a eq 'install') {
	$err = &ps_install_service();
	}
elsif ($a eq 'remove') {
	&ps_confirm("save_service.cgi", $text{'service_remove'}, $text{'service_remove_confirm'},
		    $text{'service_remove'}, { 'action' => 'remove' });
	&ps_remove_service();
	}
else {
	$err = &ps_service_action($a);
	}
&error("<pre>" . &html_escape($err) . "</pre>") if ($err);
&webmin_log("service", $a);
&redirect("service.cgi");
