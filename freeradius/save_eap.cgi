#!/usr/local/bin/perl
# Speichert die EAP-Einstellungen (eigene Zertifikatsdateien oder Let's Encrypt)

use strict;
use warnings;
no warnings 'redefine';
no warnings 'uninitialized';
require './freeradius-lib.pl';
our (%text, %in, %config, $module_config_directory);
&ReadParse();
&error_setup($text{'eap_err'});

my %s;
$in{'default_eap_type'} =~ /^[a-z0-9\-]+$/ || &error($text{'eap_etype'});
$s{'default_eap_type'} = $in{'default_eap_type'};
$in{'tls_min_version'} =~ /^1\.[0-3]$/ || &error($text{'eap_etlsmin'});
$s{'tls_min_version'} = $in{'tls_min_version'};

my %oldconfig = %config;
my $file = &eap_file();
my $bak;

if ($in{'source'} eq 'le') {
	# Let's Encrypt: Zertifikat kopieren und Aktualisierung einrichten
	my ($ci) = grep { $_->{'name'} eq $in{'le_domain'} } &list_le_certs();
	$ci || &error($text{'le_enocert'});
	$ci->{'expired'} && &error($text{'le_eexpired'});
	my $m = &check_key_matches("$ci->{'dir'}/fullchain.pem",
				   "$ci->{'dir'}/$ci->{'key'}", "");
	defined($m) && !$m && &error($text{'eap_ekeymatch'});
	$bak = &backup_files($file, &le_files());
	my $err = &setup_le($ci);
	if ($err) {
		&restore_files($bak);
		&error(&text('le_ecopy', "<pre>".&html_escape($err)."</pre>"));
		}
	%s = ( %s, %{&le_eap_settings($ci)} );
	$config{'cert_source'} = 'le';
	$config{'le_domain'} = $ci->{'name'};
	}
else {
	# Eigene Dateien
	foreach my $k ('certificate_file', 'private_key_file', 'ca_file') {
		$in{$k} =~ s/^\s+|\s+$//g;
		$in{$k} ne '' || &error($text{'eap_e'.$k});
		$in{$k} !~ /['"\\\r\n]/ || &error($text{'eap_e'.$k});
		-r &expand_raddb_path($in{$k}) ||
			&error(&text('eap_enofile', "<tt>".&html_escape($in{$k})."</tt>"));
		$s{$k} = $in{$k};
		}
	if ($in{'clearpass'}) {
		$s{'private_key_password'} = '';
		}
	elsif ($in{'private_key_password'} ne '') {
		$in{'private_key_password'} !~ /[\r\n]/ || &error($text{'eap_ekeypass'});
		$s{'private_key_password'} = $in{'private_key_password'};
		}
	my $old = &get_eap_settings();
	my $pass = exists($s{'private_key_password'}) ? $s{'private_key_password'}
						      : $old->{'private_key_password'};
	my $m = &check_key_matches($s{'certificate_file'}, $s{'private_key_file'},
				   $pass);
	defined($m) && !$m && &error($text{'eap_ekeymatch'});
	$bak = &backup_files($file, &le_files());
	&remove_le() if ($config{'cert_source'} eq 'le');
	$config{'cert_source'} = 'files';
	}

&save_eap_settings(\%s);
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
&webmin_log("save", "eap");
&redirect("edit_eap.cgi");
