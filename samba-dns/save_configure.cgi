#!/usr/bin/perl
require './samba-dns-lib.pl';
&ReadParse();

$config{'samba_tool'}  = $in{'samba_tool'};
$config{'dc_server'}   = $in{'dc_server'};
$config{'auth_method'} = $in{'auth_method'};
$config{'realm'}       = $in{'realm'};
$config{'admin_user'}  = $in{'admin_user'};
# Only overwrite the stored password if a new one was actually typed,
# so re-saving the form without touching the password field doesn't
# blank it out again (the field is shown filled-in by configure.cgi,
# but if you want to clear it, submit a single space and save again).
if ($in{'admin_pass'} ne '') {
	$config{'admin_pass'} = $in{'admin_pass'};
	}

&save_module_config();
&redirect("configure.cgi");
