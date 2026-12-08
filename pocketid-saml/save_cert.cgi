#!/usr/bin/perl
require './pocketid-saml-lib.pl';
&ReadParse();
&error_setup($text{'cert_err'});
$in{'years'} =~ /^\d+$/ && $in{'years'} >= 1 && $in{'years'} <= 30 || &error($text{'cert_err_years'});
$in{'bits'} =~ /^(2048|3072|4096)$/ || &error("bits");
if (&cert_exists()) {
	&ps_confirm("save_cert.cgi", $text{'cert_renew'}, $text{'cert_renew_confirm'}, $text{'cert_renew_btn'},
		    { 'cn' => $in{'cn'}, 'years' => $in{'years'}, 'bits' => $in{'bits'} });
	}
my $err = &cert_generate($in{'cn'}, $in{'years'}, $in{'bits'});
&error(&html_escape($err)) if ($err);
&webmin_log("cert");
&redirect("cert.cgi");
