#!/usr/bin/perl
require './samba-gpo-lib.pl';
&ReadParse();

$config{'samba_tool'} = $in{'samba_tool'};
$config{'admin_user'} = $in{'admin_user'};
# Keep the stored password unless a new one was typed (the field is shown
# filled in by configure.cgi, so re-saving must not blank it).
if ($in{'admin_pass'} ne '') {
	$config{'admin_pass'} = $in{'admin_pass'};
	}

&save_module_config();
&redirect("configure.cgi");
