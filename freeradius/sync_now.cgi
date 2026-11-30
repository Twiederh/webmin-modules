#!/usr/local/bin/perl
# Uebertraegt Clients und VLAN-Regeln sofort an alle Sync-Server

use strict;
use warnings;
no warnings 'redefine';
no warnings 'uninitialized';
require './freeradius-lib.pl';
our (%text, %config);
&error_setup($text{'sync_err'});

my @servers = &list_sync_servers();
@servers || &error($text{'sync_enoservers'});

&ui_print_header(undef, $text{'sync_title'}, "");
my @res = &sync_to_servers(\@servers);
my @failed = grep { $_->[1] } @res;
print &ui_alert_box(@failed ? $text{'sync_now_partial'} : $text{'sync_allok'},
		    @failed ? 'warn' : 'success');
&print_sync_results(\@res);
&ui_print_footer("sync.cgi", $text{'sync_return'});
