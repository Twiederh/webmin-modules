#!/usr/bin/perl
# Revoke a certificate, or reinstate one that is on hold
require './ca-server-lib.pl';
&ReadParse();
&ca_require();
&error_setup($text{'revoke_err'});
my $serial = uc($in{'serial'});
&ca_cert_path($serial) || &error($text{'cert_enotfound'});

my $e;
if ($in{'unrevoke'}) {
	$e = &ca_unrevoke($serial);
	&webmin_log("unrevoke", "cert", $serial) if (!$e);
	}
else {
	$e = &ca_revoke($serial, $in{'reason'});
	&webmin_log("revoke", "cert", $serial) if (!$e);
	}
&error(&html_escape($e)) if ($e);
&redirect("view_cert.cgi?serial=$serial");
