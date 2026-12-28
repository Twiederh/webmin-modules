#!/usr/local/bin/perl
# Testanmeldung: radclient, eapol_test (PEAP), ntlm_auth und VLAN-Vorschau

use strict;
use warnings;
no warnings 'redefine';
no warnings 'uninitialized';
require './freeradius-lib.pl';
our (%text, %in, %config, @day_codes);
&ReadParse();

&ui_print_header(undef, $text{'test_title'}, "");

my $has_eapol = &has_command($config{'eapol_test'} || "eapol_test");
my @modes = ( [ 'mschap', $text{'test_mode_mschap'} ],
	      [ 'pap', $text{'test_mode_pap'} ],
	      [ 'chap', $text{'test_mode_chap'} ] );
push(@modes, [ 'eapol', $text{'test_mode_eapol'} ]) if ($has_eapol);
push(@modes, [ 'ntlm', $text{'test_mode_ntlm'} ],
	     [ 'vlan', $text{'test_mode_vlan'} ]);

my $mode = $in{'mode'} || ($has_eapol ? 'eapol' : 'mschap');
my $server = $in{'server'} || $config{'test_server'} || '127.0.0.1';
my $port = $in{'port'} || $config{'test_port'} || 1812;

# Test ausfuehren
if ($in{'run'}) {
	&error_setup($text{'test_err'});
	$in{'user'} ne '' || &error($text{'test_euser'});
	$in{'user'} !~ /[\r\n]/ || &error($text{'test_euser'});
	$in{'pass'} !~ /[\r\n]/ || &error($text{'test_epass'});
	$in{'ssid'} !~ /[\r\n"]/ || &error($text{'test_essid'});
	$server =~ /^[A-Za-z0-9.\-:]+$/ || &error($text{'test_eserver'});
	$port =~ /^\d+$/ || &error($text{'test_eport'});
	my $secret = $in{'secret'} ne '' ? $in{'secret'} : &localhost_secret();
	my $csi = $in{'ssid'} ne '' ? "02-00-00-00-00-01:".$in{'ssid'} : "";
	my ($ok, $out, $extra);
	if ($mode eq 'pap' || $mode eq 'chap' || $mode eq 'mschap') {
		$in{'pass'} ne '' || &error($text{'test_epass'});
		$secret ne '' || &error($text{'test_esecret'});
		($ok, $out) = &run_radclient($in{'user'}, $in{'pass'}, $mode,
					     $server, $port, $secret, $csi);
		}
	elsif ($mode eq 'eapol') {
		$in{'pass'} ne '' || &error($text{'test_epass'});
		$in{'pass'} !~ /"/ || &error($text{'test_epassquote'});
		$secret ne '' || &error($text{'test_esecret'});
		($ok, $out) = &run_eapol_test($in{'user'}, $in{'pass'}, $server,
					      $port, $secret, $csi);
		# Bei eapol_test sind nur die letzten Zeilen interessant
		my @l = split(/\n/, $out);
		$out = join("\n", @l > 200 ? @l[-200 .. -1] : @l);
		}
	elsif ($mode eq 'ntlm') {
		$in{'pass'} ne '' || &error($text{'test_epass'});
		&has_command($config{'ntlm_auth'}) ||
			&error(&text('ad_entlm', "<tt>".&html_escape($config{'ntlm_auth'})."</tt>"));
		($ok, $out) = &run_ntlm_test($in{'user'}, $in{'pass'});
		}
	elsif ($mode eq 'vlan') {
		my @tm = localtime(time());
		my ($wday, $min) = ($tm[6], $tm[2]*60 + $tm[1]);
		$wday = $in{'day'} if ($in{'day'} =~ /^[0-6]$/);
		if ($in{'time'} ne '') {
			$in{'time'} =~ /^\s*(\d{1,2}):(\d\d)\s*$/ && $1 < 24 && $2 < 60 ||
				&error($text{'test_etime'});
			$min = $1*60 + $2;
			}
		my $user = $in{'user'};
		my ($groups, $gfail) = &get_user_groups(&account_name($user));
		if ($gfail) {
			$out = $text{'test_vlan_gfail'};
			$groups = [ ];
			}
		elsif (!$groups) {
			$out = $text{'test_vlan_nogroups'};
			$groups = [ ];
			}
		else {
			$out = $text{'test_vlan_groups'}." ".join(", ", @$groups);
			}
		my ($r, $idx, $rfail) = &evaluate_vlan_rules($user, $groups, $csi,
					$gfail, $in{'nas'}, $wday, $min);
		if ($rfail) {
			$ok = 0;
			$extra = &text('test_vlan_rfail', $idx+1,
				       &html_escape($r->{'value'}));
			}
		elsif ($r) {
			$ok = $r->{'action'} eq 'reject' ? 0 : 1;
			$extra = &text('test_vlan_match', $idx+1,
				       &html_escape($r->{'value'})).": ".
				 ($r->{'action'} eq 'reject' ? $text{'vlan_action_reject'}
				   : "VLAN ".&html_escape($r->{'vlan'}));
			}
		elsif ($config{'vlan_default'} eq 'vlan') {
			$ok = 1;
			$extra = $text{'test_vlan_default'}." VLAN ".
				 &html_escape($config{'vlan_default_id'});
			}
		elsif ($config{'vlan_default'} eq 'reject') {
			$ok = 0;
			$extra = $text{'test_vlan_default'}." ".
				 $text{'vlan_action_reject'};
			}
		else {
			$ok = undef;
			$extra = $text{'test_vlan_nomatch'};
			}
		}
	else {
		&error($text{'test_emode'});
		}

	# Ergebnis anzeigen
	my $msg;
	if ($mode eq 'vlan') {
		$msg = $extra;
		}
	elsif ($mode eq 'ntlm') {
		$msg = $ok ? $text{'test_ntlm_ok'} : defined($ok) ?
			$text{'test_ntlm_failed'} : $text{'test_unknown'};
		}
	else {
		$msg = $ok ? $text{'test_ok'} : defined($ok) ? $text{'test_failed'}
							     : $text{'test_unknown'};
		$msg .= "<br>".$extra if ($extra);
		}
	my $vlan;
	if ($mode eq 'eapol' &&
	    $out =~ /Attribute 81 \(Tunnel-Private-Group-Id\)[^\n]*\n\s*Value:\s*([0-9a-f]+)/i) {
		# eapol_test zeigt den Wert hexadezimal (ggf. mit Tag-Byte)
		$vlan = pack("H*", $1);
		$vlan =~ s/^[\x00-\x1f]//;
		}
	elsif ($mode ne 'vlan' &&
	       $out =~ /Tunnel-Private-Group-Id(?::\d+)?\s*=\s*"?([^"\s]+)/i) {
		$vlan = $1;
		}
	$msg .= "<br>".&text('test_vlan_reply', &html_escape($vlan))
		if (defined($vlan) && $ok);
	print &ui_alert_box($msg, $ok ? 'success' : defined($ok) ? 'danger' : 'warn');
	print &ui_hidden_start($text{'test_output'}, "output", 1);
	print "<pre style='max-height:40em;overflow:auto'>",
	      &html_escape($out),"</pre>\n";
	print &ui_hidden_end("output");
	}

print &ui_form_start("test.cgi", "post");
print &ui_hidden("run", 1);
print &ui_table_start($text{'test_header'}, "width=100%", 2);
print &ui_table_row($text{'test_mode'},
	&ui_radio("mode", $mode, [ map { [ $_->[0], $_->[1]."<br>" ] } @modes ]));
print &ui_table_row($text{'test_user'},
	&ui_textbox("user", $in{'user'}, 30)." ".$text{'test_user_hint'});
print &ui_table_row($text{'test_pass'},
	&ui_password("pass", "", 30, 0, undef, "autocomplete='off'"));
print &ui_table_row($text{'test_ssid'},
	&ui_textbox("ssid", $in{'ssid'}, 20)." ".$text{'test_ssid_hint'});
print &ui_table_row($text{'test_nas'},
	&ui_select("nas", $in{'nas'}, [ [ '', $text{'test_nas_none'} ],
		   map { [ $_->{'name'}, $_->{'name'} ] } &list_clients() ]).
	" ".$text{'test_preview_only'});
print &ui_table_row($text{'test_time'},
	&ui_select("day", $in{'day'}, [ [ '', $text{'test_now'} ],
		   map { [ $_, $text{'day_'.lc($day_codes[$_])} ] } (1 .. 6, 0) ]).
	" ".&ui_textbox("time", $in{'time'}, 5)." ".$text{'test_time_hint'});
print &ui_table_row($text{'test_server'},
	&ui_textbox("server", $server, 20)." ".$text{'test_port'}." ".
	&ui_textbox("port", $port, 6));
print &ui_table_row($text{'test_secret'},
	&ui_password("secret", "", 30, 0, undef, "autocomplete='off'")." ".
	$text{'test_secret_hint'});
print &ui_table_end();
print &ui_form_end([ [ "test", $text{'test_run'} ] ]);
print "<p>$text{'test_eapol_missing'}</p>\n" if (!$has_eapol);
print "<p>$text{'test_desc'}</p>\n";

&ui_print_footer("", $text{'index_return'});
