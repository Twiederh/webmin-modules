#!/usr/bin/perl
# Save the settings of the automatic enrollment
require './ca-server-lib.pl';
&ReadParse();
&ca_require();
&error_setup($text{'enroll_err'});

foreach my $k ('fqdn', 'realm', 'dcs', 'account', 'suffixes', 'port', 'max_day') {
	$in{$k} =~ s/^\s+|\s+$//g;
	}
&error($text{'enroll_efqdn'}) if (!&enroll_valid_host($in{'fqdn'}));
&error($text{'enroll_erealm'}) if (!&enroll_valid_host($in{'realm'}));
my @dcs = split(/[\s,]+/, $in{'dcs'});
&error($text{'enroll_edcs'}) if (!@dcs || grep { !&enroll_valid_host($_) || /^[\d.]+$/ } @dcs);
&error($text{'enroll_eaccount'}) if ($in{'account'} !~ /^[A-Za-z][A-Za-z0-9_-]{0,19}$/);
&error($text{'scep_eport'}) if ($in{'port'} !~ /^\d+$/ || $in{'port'} < 1 || $in{'port'} > 65535);
&error($text{'scep_ebind'}) if (!$in{'bind_def'} && $in{'bind'} !~ /^[0-9A-Fa-f.:]+$/);
my @suf = split(/[\s,]+/, $in{'suffixes'});
&error($text{'enroll_esuffixes'}) if (grep { !&enroll_valid_host($_) } @suf);
&error($text{'enroll_emax_day'}) if ($in{'max_day'} !~ /^\d+$/ || $in{'max_day'} < 1);

&lock_file("$module_config_directory/config");
my $newname = lc($config{'enroll_fqdn'} || '') ne lc($in{'fqdn'});
$config{'enroll_fqdn'} = lc($in{'fqdn'});
$config{'enroll_realm'} = uc($in{'realm'});
$config{'enroll_dcs'} = lc(join(' ', @dcs));
$config{'enroll_account'} = $in{'account'};
$config{'enroll_port'} = $in{'port'};
$config{'enroll_bind'} = $in{'bind_def'} ? '' : $in{'bind'};
$config{'enroll_suffixes'} = lc(join(' ', @suf));
$config{'enroll_max_day'} = $in{'max_day'};
$config{'enroll_cbt'} = $in{'cbt'} ? 1 : 0;
$config{'enroll_policyid'} ||= &enroll_guid();
&save_module_config();
&unlock_file("$module_config_directory/config");

# A certificate for another name is of no use any more
unlink(&enroll_path('tls.crt'), &enroll_path('tls.key')) if ($newname);
if (&service_active(&enroll_service())) {
	my $e = &service_action(&enroll_service(), &enroll_missing() ? 'stop' : 'restart');
	&error("<pre>" . &html_escape($e) . "</pre>") if ($e);
	}
&webmin_log("save", "enroll");
&redirect("enroll.cgi");
