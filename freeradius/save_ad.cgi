#!/usr/local/bin/perl
# Speichert die Active-Directory-Einstellungen

use strict;
use warnings;
no warnings 'redefine';
no warnings 'uninitialized';
require './freeradius-lib.pl';
our (%text, %in, %config, $module_config_directory);
&ReadParse();
&error_setup($text{'ad_err'});

my %oldconfig = %config;

# Eingaben pruefen
if ($in{'nt_domain_def'}) {
	$config{'nt_domain'} = '';
	}
else {
	$in{'nt_domain'} =~ /^[A-Za-z0-9][A-Za-z0-9.\-]{0,62}$/ ||
		&error($text{'ad_edomain'});
	$config{'nt_domain'} = uc($in{'nt_domain'});
	}

$config{'group_method'} = $in{'group_method'} eq 'ldap' ? 'ldap' : 'winbind';
$in{'ldap_server'} =~ s/^\s+|\s+$//g;
$in{'ldap_server'} =~ s/[\s,;]+/ /g;
if ($config{'group_method'} eq 'ldap') {
	$in{'ldap_server'} ne '' || &error($text{'ad_eserver'});
	foreach my $s (split(/\s+/, $in{'ldap_server'})) {
		$s =~ /^((ldaps?):\/\/)?[A-Za-z0-9.\-]+(:\d+)?$/ ||
			&error(&text('ad_eserver2', &html_escape($s)));
		}
	$in{'ldap_port'} =~ /^\d+$/ && $in{'ldap_port'} > 0 &&
	    $in{'ldap_port'} < 65536 || &error($text{'ad_eport'});
	$in{'ldap_base'} =~ /=/ || &error($text{'ad_ebase'});
	$in{'ldap_identity'} ne '' || &error($text{'ad_eidentity'});
	$in{'ldap_password'} ne '' || $config{'ldap_password'} ne '' ||
		&error($text{'ad_epassword'});
	!$in{'ldap_cafile'} || -r $in{'ldap_cafile'} ||
		&error($text{'ad_ecafile'});
	}
foreach my $k ('ldap_server', 'ldap_port', 'ldap_base', 'ldap_identity',
	       'ldap_cafile') {
	$in{$k} !~ /[\r\n'\\]/ || &error(&text('ad_echars', $text{'ad_'.$k}));
	$config{$k} = $in{$k};
	}
$in{'ldap_password'} !~ /[\r\n]/ || &error($text{'ad_epassword'});
$config{'ldap_password'} = $in{'ldap_password'} if ($in{'ldap_password'} ne '');
$config{'ldap_starttls'} = $in{'ldap_starttls'} ? 1 : 0;
$config{'ldap_nested'} = $in{'ldap_nested'} ? 1 : 0;
$config{'ldap_require_cert'} = $in{'ldap_require_cert'} =~ /^(demand|hard|try|allow|never)$/ ?
				$in{'ldap_require_cert'} : 'demand';

# Bind-Konto pruefen: sonst scheitert spaeter jede Gruppenabfrage
if ($config{'group_method'} eq 'ldap' && !$in{'ldap_nocheck'}) {
	my $err = &check_ldap_login();
	if ($err) {
		%config = %oldconfig;
		&error(&text($err =~ /Invalid credentials/i ? 'ad_ebind' : 'ad_econnect',
			     "<pre>".&html_escape($err)."</pre>"));
		}
	}

# Aenderungen schreiben (mit Sicherung fuer den Fall eines Fehlers)
my $bak = &backup_files(&backend_files(), &mschap_file());
if ($in{'setntlm'}) {
	&has_command($config{'ntlm_auth'}) ||
		&error(&text('ad_entlm', "<tt>".&html_escape($config{'ntlm_auth'})."</tt>"));
	&set_ntlm_auth(&ntlm_auth_command());
	}
if (-r &vlan_policy_file() || &list_vlan_rules()) {
	&write_vlan_policy();
	}
elsif ($config{'group_method'} eq 'ldap') {
	&write_group_backend();
	}

my ($ok, $out) = &test_config();
if (!$ok) {
	&restore_files($bak);
	%config = %oldconfig;
	&error($text{'apply_echeck'}."<pre>".
	       &html_escape(&config_error_excerpt($out))."</pre>");
	}

if ($in{'addgroup'} && defined(&radius_user_in_group()) &&
    !&radius_user_in_group()) {
	my $err = &add_radius_user_to_group();
	&error(&text('ad_eaddgroup', "<pre>".&html_escape($err)."</pre>")) if ($err);
	}

&lock_file("$module_config_directory/config");
&save_module_config();
&unlock_file("$module_config_directory/config");
&restart_if_running();
&webmin_log("save", "ad");
&redirect("");
