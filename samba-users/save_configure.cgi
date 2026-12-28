#!/usr/bin/perl
require './samba-users-lib.pl';
&ReadParse();

$config{'samba_tool'} = $in{'samba_tool'};
$config{'mode'}       = $in{'mode'};
$config{'dc_server'}  = $in{'dc_server'};
$config{'auth_method'} = $in{'auth_method'};
$config{'realm'}      = $in{'realm'};
$config{'admin_user'} = $in{'admin_user'};
if ($in{'admin_pass'} ne '') {
	$config{'admin_pass'} = $in{'admin_pass'};
	}
elsif ($in{'pass_clear'}) {
	delete($config{'admin_pass'});
	}
$config{'ldbsearch'} = $in{'ldbsearch'};
$config{'ldbmodify'} = $in{'ldbmodify'};
$config{'ldb_path'}  = $in{'ldb_path'};

&save_module_config();
&redirect("configure.cgi");
