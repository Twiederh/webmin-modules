#!/usr/bin/perl
# save_settings.cgi
require './acme-cert-lib.pl';
our (%text, %config, %in);
&ReadParse();
&error_setup($text{'settings_err'});

$in{'email'} =~ s/^\s+|\s+$//g;
$in{'email'} eq '' || $in{'email'} =~ /^[^\s@]+@[^\s@]+\.[^\s@]+$/ || &error($text{'settings_eemail'});
$in{'acme_version'} =~ /^(master|\d+\.\d+(\.\d+)?)$/ || &error($text{'settings_eversion'});
$in{'cron_hour'} =~ /^\d+$/ && $in{'cron_hour'} < 24 || &error($text{'settings_ehour'});

my $mailchanged = ($config{'email'} || '') ne $in{'email'};
$config{'email'} = $in{'email'};
$config{'acme_version'} = $in{'acme_version'};
$config{'webmin_bind'} = $in{'webmin_bind'} eq 'local' ? 'local' : 'all';
$config{'cron'} = $in{'cron'} ? 1 : 0;
$config{'cron_hour'} = $in{'cron_hour'};
$config{'cron_min'} = int(rand(60)) if (!defined($config{'cron_min'}) || $config{'cron_min'} eq '');
&ac_save_config();

if ($mailchanged && $config{'email'} && &ac_acme_installed(\%config)) {
	my ($ok, $out) = &ac_update_account(\%config);
	&error("<pre>" . &html_escape($out) . "</pre>") if (!$ok);
	}
my ($restart, @err) = &ac_sync_all();
&webmin_log("settings");
&error(join("<br>", map { "<pre>" . &html_escape($_) . "</pre>" } @err)) if (@err);
&ac_restart_webmin_later() if ($restart);
&redirect("index.cgi");
