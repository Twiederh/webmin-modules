#!/usr/bin/perl
# Einstellungen der automatischen Aktualisierung speichern
require './module-deploy-lib.pl';
&ReadParse();
&error_setup($text{'auto_err'});
$in{'hour'} =~ /^\d+$/ && $in{'hour'} < 24 || &error($text{'auto_ehour'});

&lock_file("$module_config_directory/config");
$config{'auto_enabled'} = $in{'enabled'} ? 1 : 0;
$config{'auto_hour'} = $in{'hour'};
$config{'auto_install'} = $in{'install'} ? 1 : 0;
&save_module_config();
&unlock_file("$module_config_directory/config");
&setup_auto_cron();
&webmin_log("auto", undef, $config{'auto_enabled'} ? 'on' : 'off');
&redirect("index.cgi");
