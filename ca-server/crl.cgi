#!/usr/bin/perl
# Publish a new CRL now
require './ca-server-lib.pl';
&ReadParse();
&ca_require();
&error_setup($text{'ca_crl_err'});
my $e = &ca_gencrl();
&error("<pre>" . &html_escape($e) . "</pre>") if ($e);
&webmin_log("publish", "crl");
&redirect("ca.cgi");
