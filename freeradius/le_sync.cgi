#!/usr/local/bin/perl
# Synchronisiert das Let's-Encrypt-Zertifikat sofort

use strict;
use warnings;
no warnings 'redefine';
no warnings 'uninitialized';
require './freeradius-lib.pl';
our (%text, %config);
&error_setup($text{'le_sync_err'});

$config{'cert_source'} eq 'le' || &error($text{'le_enotactive'});
my $script = &le_sync_script();
-x $script || &error($text{'warn_le_nohook'});

&ui_print_header(undef, $text{'le_sync_title'}, "");
my $out = &backquote_logged(quotemeta($script)." --force 2>&1 </dev/null");
my $ok = $? ? 0 : 1;
print &ui_alert_box($ok ? $text{'le_sync_ok'} : $text{'le_sync_failed'},
		    $ok ? 'success' : 'danger');
print "<pre>",&html_escape($out || $text{'le_sync_nochange'}),"</pre>\n";
&webmin_log("lesync");
&ui_print_footer("edit_eap.cgi", $text{'eap_return'});
