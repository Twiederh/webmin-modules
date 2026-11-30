#!/usr/bin/perl
require './samba-sites-lib.pl';
&ReadParse();

$config{'samba_tool'} = $in{'samba_tool'};
$config{'ldbsearch'}  = $in{'ldbsearch'};
$config{'ldbmodify'}  = $in{'ldbmodify'};
$config{'ldbadd'}     = $in{'ldbadd'};
$config{'ldbdel'}     = $in{'ldbdel'};
$config{'ldbrename'}  = $in{'ldbrename'};
$config{'ldb_path'}   = $in{'ldb_path'};

&save_module_config();
&redirect("configure.cgi");
