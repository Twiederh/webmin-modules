#!/usr/bin/perl
require './udm-ad-dns-lib.pl';
&ReadParse();

$config{'udm_host'} = $in{'udm_host'};
$config{'udm_scheme'} = $in{'udm_scheme'};
$config{'udm_verify_ssl'} = $in{'udm_verify_ssl'} ? 1 : 0;
$config{'udm_auth_mode'} = $in{'udm_auth_mode'} eq 'apikey' ? 'apikey' : 'legacy';
$config{'udm_user'} = $in{'udm_user'};
if ($in{'udm_pass'} ne '') {
	$config{'udm_pass'} = $in{'udm_pass'};
	}
elsif ($in{'clear_udm_pass'}) {
	$config{'udm_pass'} = '';
	}
if ($in{'udm_api_key'} ne '') {
	$config{'udm_api_key'} = $in{'udm_api_key'};
	}
elsif ($in{'clear_udm_api_key'}) {
	$config{'udm_api_key'} = '';
	}
$config{'udm_site'} = $in{'udm_site'};
$config{'udm_api_path'} = $in{'udm_api_path'};

$config{'samba_tool'} = $in{'samba_tool'};
$config{'ad_dc_server'} = $in{'ad_dc_server'};
$config{'ad_zone'} = $in{'ad_zone'};
$config{'ad_auth_method'} = $in{'ad_auth_method'};
$config{'ad_admin_user'} = $in{'ad_admin_user'};
if ($in{'ad_admin_pass'} ne '') {
	$config{'ad_admin_pass'} = $in{'ad_admin_pass'};
	}
elsif ($in{'clear_ad_admin_pass'}) {
	$config{'ad_admin_pass'} = '';
	}

my @types;
foreach my $t ('A', 'AAAA', 'CNAME', 'MX', 'SRV', 'TXT') {
	push(@types, $t) if ($in{"type_$t"});
	}
$config{'sync_types'} = @types ? join(',', @types) : 'A,AAAA,CNAME';

&save_module_config();
&redirect("configure.cgi");
