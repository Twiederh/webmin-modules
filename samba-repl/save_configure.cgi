#!/usr/bin/perl
require './samba-repl-lib.pl';
&ReadParse();

$config{'samba_tool'} = $in{'samba_tool'};
$config{'dc_list'}    = $in{'dc_list'};
$config{'admin_user'} = $in{'admin_user'};
if ($in{'admin_pass'} ne '') {
	$config{'admin_pass'} = $in{'admin_pass'};
	}

&save_module_config();
&redirect("configure.cgi");
