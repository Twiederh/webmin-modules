#!/usr/local/bin/perl
# Speichert die VLAN-Regeln und erzeugt die FreeRADIUS-Policy

use strict;
use warnings;
no warnings 'redefine';
no warnings 'uninitialized';
require './freeradius-lib.pl';
our (%text, %in, %config, $module_config_directory);
&ReadParse();
&error_setup($text{'vlan_err'});

my @rules;
for(my $i=0; $i<$in{'count'}; $i++) {
	my $v = $in{"value_$i"};
	$v =~ s/^\s+|\s+$//g;
	next if ($v eq '');
	my $r = { 'order' => $in{"order_$i"},
		  'type' => $in{"type_$i"} eq 'user' ? 'user' : 'group',
		  'value' => $v,
		  'ssid' => $in{"ssid_$i"},
		  'action' => $in{"action_$i"} eq 'reject' ? 'reject' : 'vlan',
		  'vlan' => $in{"vlan_$i"},
		  'comment' => $in{"comment_$i"} };
	$r->{'ssid'} =~ s/^\s+|\s+$//g;
	$r->{'vlan'} =~ s/^\s+|\s+$//g;
	$r->{'order'} =~ /^\d+$/ || &error(&text('vlan_eorder', &html_escape($v)));
	$v !~ /[\r\n\t|]/ || &error(&text('vlan_evalue', &html_escape($v)));
	if ($r->{'action'} eq 'vlan') {
		$r->{'vlan'} =~ /^\d+$/ && $r->{'vlan'} >= 1 &&
		    $r->{'vlan'} <= 4094 ||
			&error(&text('vlan_evlan', &html_escape($v)));
		}
	else {
		$r->{'vlan'} = '';
		}
	$r->{'ssid'} !~ /[\r\n\t]/ || &error($text{'vlan_essid'});
	push(@rules, $r);
	}
@rules = sort { $a->{'order'} <=> $b->{'order'} } @rules;

$in{'default'} =~ /^(none|vlan|reject)$/ || &error($text{'vlan_edefault'});
if ($in{'default'} eq 'vlan') {
	$in{'default_vlan'} =~ /^\d+$/ && $in{'default_vlan'} >= 1 &&
	    $in{'default_vlan'} <= 4094 || &error($text{'vlan_edefvlan'});
	}

# Sicherung des alten Zustands
my $bak = &backup_files(&backend_files(), &vlan_rules_file());
my %oldconfig = %config;

$config{'vlan_default'} = $in{'default'};
$config{'vlan_default_id'} = $in{'default'} eq 'vlan' ? $in{'default_vlan'} : '';
&save_vlan_rules(\@rules);
&write_vlan_policy();
&add_inner_call() if ($in{'addinner'} && !&has_inner_call());

my ($ok, $out) = &test_config();
if (!$ok) {
	&restore_files($bak);
	%config = %oldconfig;
	&error($text{'apply_echeck'}."<pre>".
	       &html_escape(&config_error_excerpt($out))."</pre>");
	}
&lock_file("$module_config_directory/config");
&save_module_config();
&unlock_file("$module_config_directory/config");
&restart_if_running();
&webmin_log("save", "vlan");
&finish_with_sync("list_vlan.cgi");
