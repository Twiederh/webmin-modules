#!/usr/local/bin/perl
# Startseite: Status, Hinweise und Symbole fuer die einzelnen Bereiche

use strict;
use warnings;
no warnings 'redefine';
no warnings 'uninitialized';
require './freeradius-lib.pl';
our (%text, %config, $module_name);

my $err = &check_freeradius();
if ($err) {
	&ui_print_header(undef, $text{'index_title'}, "", undef, 1, 1);
	print &text('index_echeck', $err, "../config.cgi?$module_name"),"<p>\n";
	&ui_print_footer("/", $text{'index_return'});
	exit;
	}

my $ver = &get_freeradius_version();
my $running = &is_freeradius_running();
&ui_print_header($ver ? &text('index_version', $ver) : undef,
		 $text{'index_title'}, "", undef, 1, 1);

# Status
print &ui_alert_box($running ? $text{'index_running'} : $text{'index_stopped'},
		    $running ? 'success' : 'danger');

# Hinweise
foreach my $w (&get_warnings()) {
	print &ui_alert_box($w->[1], $w->[0]);
	}

# Symbole
my @links = ( "list_clients.cgi", "list_vlan.cgi", "edit_ad.cgi",
	      "edit_eap.cgi", "test.cgi", "view_log.cgi", "sync.cgi" );
my @titles = ( $text{'clients_title'}, $text{'vlan_title'}, $text{'ad_title'},
	       $text{'eap_title'}, $text{'test_title'}, $text{'log_title'},
	       $text{'sync_title'} );
my @icons = ( "images/clients.gif", "images/vlan.gif", "images/ad.gif",
	      "images/eap.gif", "images/test.gif", "images/log.gif",
	      "images/sync.gif" );
&icons_table(\@links, \@titles, \@icons, 3);

# Dienststeuerung als Buttons
print &ui_hr();
print &ui_buttons_start();
my @acts = $running ? ( 'restart', 'stop' ) : ( 'start' );
foreach my $a (@acts, 'check') {
	print &ui_buttons_row("service.cgi", $text{'index_'.$a},
			      $text{'index_'.$a.'desc'},
			      &ui_hidden("action", $a));
	}
print &ui_buttons_end();

&ui_print_footer("/", $text{'index_return'});
