#!/usr/local/bin/perl
# Speichert, erstellt oder loescht einen RADIUS-Client

use strict;
use warnings;
no warnings 'redefine';
no warnings 'uninitialized';
require './freeradius-lib.pl';
our (%text, %in);
&ReadParse();
&error_setup($text{'client_err'});

my @clients = &list_clients();
my $old;
if (!$in{'new'}) {
	($old) = grep { $_->{'name'} eq $in{'old'} } @clients;
	$old || &error($text{'client_egone'});
	}

my $file = &get_clients_file();
my $bak = &backup_files($file, &backend_files(), &vlan_rules_file());
my @rules = &list_vlan_rules();
&lock_file($file);

if ($in{'delete'}) {
	(grep { $_->{'nas'} eq $old->{'name'} } @rules) && &error($text{'client_einrule'});
	&delete_client($old);
	&unlock_file($file);
	&apply_and_check($bak);
	&webmin_log("delete", "client", $old->{'name'});
	&finish_with_sync("list_clients.cgi");
	exit;
	}

# Eingaben pruefen
$in{'name'} =~ /^[A-Za-z0-9][\w.\-]*$/ || &error($text{'client_ename'});
my ($clash) = grep { $_->{'name'} eq $in{'name'} &&
		     (!$old || $_->{'name'} ne $old->{'name'}) } @clients;
$clash && &error($text{'client_eclash'});
$in{'addr'} =~ s/^\s+|\s+$//g;
&valid_client_address($in{'addr'}) || &error($text{'client_eaddr'});

my $secret = $in{'gensecret'} ? &random_secret(32) : $in{'secret'};
$secret ne '' || &error($text{'client_esecret'});
$secret =~ /^[\x21-\x7e]+$/ && $secret !~ /['"\\]/ ||
	&error($text{'client_esecret2'});
length($secret) >= 8 || &error($text{'client_esecret3'});

$in{'shortname'} =~ /^[\w.\-]*$/ || &error($text{'client_eshortname'});
$in{'nas_type'} =~ /^[\w\-]*$/ || &error($text{'client_enastype'});
foreach my $k ('require_message_authenticator', 'limit_proxy_state') {
	$in{$k} =~ /^(|yes|no|auto)$/ || &error($text{'client_ema'});
	}
$in{'comment'} =~ s/[\r\n]+/ /g;

my $c = { 'name' => $in{'name'},
	  'comment' => $in{'comment'},
	  'attrs' => { 'ipaddr' => $in{'addr'},
		       'ipv4addr' => '',
		       'ipv6addr' => '',
		       'secret' => $secret,
		       'shortname' => $in{'shortname'},
		       'nas_type' => $in{'nas_type'},
		       'require_message_authenticator' =>
				$in{'require_message_authenticator'},
		       'limit_proxy_state' => $in{'limit_proxy_state'} } };
&save_client($old, $c);
&unlock_file($file);
if ($old && (grep { $_->{'nas'} eq $old->{'name'} } @rules)) {
	# Name bzw. Kurzname steht in den VLAN-Regeln und der Policy
	foreach my $r (@rules) {
		$r->{'nas'} = $c->{'name'} if ($r->{'nas'} eq $old->{'name'});
		}
	&save_vlan_rules(\@rules);
	&write_vlan_policy();
	}
&apply_and_check($bak);
&webmin_log($old ? "modify" : "create", "client", $c->{'name'});
&finish_with_sync("list_clients.cgi");
