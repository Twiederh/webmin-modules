#!/usr/bin/perl
# Katalog der verfügbaren Module neu laden
require './module-deploy-lib.pl';
&error_setup($text{'refresh_err'});
my ($err, $count, $label) = &refresh_catalog();
&error($err) if ($err);
&webmin_log("refresh", undef, $label);
&redirect("index.cgi?msg=".&urlize(&text('refresh_done', $count, $label)));
