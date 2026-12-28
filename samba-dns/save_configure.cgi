#!/usr/bin/perl
require './samba-dns-lib.pl';
&ReadParse();

$config{'samba_tool'}  = $in{'samba_tool'};
$config{'dc_server'}   = $in{'dc_server'};
$config{'auth_method'} = $in{'auth_method'};
$config{'realm'}       = $in{'realm'};
$config{'admin_user'}  = $in{'admin_user'};
# The field is always empty: nothing typed keeps the stored password
if ($in{'admin_pass'} ne '') {
	$config{'admin_pass'} = $in{'admin_pass'};
	}
elsif ($in{'pass_clear'}) {
	delete($config{'admin_pass'});
	}

&save_module_config();
&redirect("configure.cgi");
