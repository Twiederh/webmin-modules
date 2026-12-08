#!/usr/bin/perl
# Save SCEP settings and restart the service if it is running
require './ca-server-lib.pl';
&ReadParse();
&ca_require();
&error_setup($text{'scep_err'});

&error($text{'scep_eport'}) if ($in{'port'} !~ /^\d+$/ || $in{'port'} < 1 || $in{'port'} > 65535);
&error($text{'scep_ebind'}) if (!$in{'bind_def'} && $in{'bind'} !~ /^[0-9A-Fa-f.:]+$/);
&error($text{'scep_eminutes'}) if ($in{'otp_minutes'} !~ /^\d+$/ || $in{'otp_minutes'} < 1);
&error($text{'scep_epassword'}) if (!$in{'password_def'} && ($in{'password'} eq '' || $in{'password'} =~ /[\r\n]/));
&ca_get_template($in{'template'}) || &error($text{'req_etemplate'});

&lock_file("$module_config_directory/config");
$config{'scep_port'} = $in{'port'};
$config{'scep_bind'} = $in{'bind_def'} ? '' : $in{'bind'};
$config{'scep_template'} = $in{'template'};
$config{'scep_policy'} = $in{'policy'} eq 'pending' ? 'pending' : 'reject';
$config{'scep_password'} = $in{'password_def'} ? '' : $in{'password'};
$config{'scep_otp_minutes'} = $in{'otp_minutes'};
&save_module_config();
&unlock_file("$module_config_directory/config");

&scep_service_action('restart') if (&scep_service_installed() && &scep_service_active());
&webmin_log("save", "scep");
&redirect("scep.cgi");
