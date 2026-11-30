#!/usr/local/bin/perl
# Speichert die Einstellungen der Synchronisierung

use strict;
use warnings;
no warnings 'redefine';
no warnings 'uninitialized';
require './freeradius-lib.pl';
our (%text, %in, %config, $module_config_directory);
&ReadParse();
&error_setup($text{'sync_err'});

my %valid = map { $_->{'id'}, 1 } &list_sync_candidates();
my @ids = grep { $valid{$_} } split(/\0/, $in{'server'});
$config{'sync_servers'} = join(" ", @ids);
$config{'sync_auto'} = $in{'auto'} ? 1 : 0;
&lock_file("$module_config_directory/config");
&save_module_config();
&unlock_file("$module_config_directory/config");
&webmin_log("save", "sync");
&redirect("sync.cgi");
