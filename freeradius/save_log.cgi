#!/usr/local/bin/perl
# Aktiviert oder deaktiviert die Protokollierung von Anmeldungen

use strict;
use warnings;
no warnings 'redefine';
no warnings 'uninitialized';
require './freeradius-lib.pl';
our (%text, %in);
&ReadParse();
&error_setup($text{'log_err'});

my $file = &radiusd_conf_file();
my $bak = &backup_files($file);
&set_auth_logging($in{'auth'} ? "yes" : "no");
&apply_and_check($bak);
&webmin_log("logauth");
&redirect("view_log.cgi");
