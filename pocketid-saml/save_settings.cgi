#!/usr/bin/perl
require './pocketid-saml-lib.pl';
&ReadParse();
&error_setup($text{'settings_err'});

my $url = $in{'pocketid_url'};
$url =~ s/^\s+|\s+$//g;
$url =~ s/\/+$//;
$url =~ /^https?:\/\/[^\s\/]+/ || &error($text{'set_err_pocketid_url'});
my $base = $in{'base_url'};
$base =~ s/^\s+|\s+$//g;
$base =~ s/\/+$//;
$base =~ /^https?:\/\/[^\s\/]+(\/\S*)?$/ || &error($text{'set_err_base_url'});
$in{'listen_port'} =~ /^\d+$/ && $in{'listen_port'} > 0 && $in{'listen_port'} < 65536 ||
	&error($text{'set_err_port'});
$in{'listen_bind'} =~ /^[\w.:\-]*$/ || &error($text{'set_err_bind'});
$in{'assertion_minutes'} =~ /^\d+$/ && $in{'assertion_minutes'} >= 1 || &error($text{'set_err_minutes'});
$in{'session_hours'} =~ /^\d+$/ && $in{'session_hours'} >= 1 || &error($text{'set_err_hours'});
if (!$in{'entity_id_def'}) {
	$in{'entity_id'} =~ /^\S+$/ || &error($text{'set_err_entity'});
	}
foreach my $f ('tls_cert', 'tls_key') {
	$in{$f} eq '' || -r $in{$f} || &error(&text('set_err_file', &html_escape($in{$f})));
	}
($in{'tls_cert'} eq '') == ($in{'tls_key'} eq '') || &error($text{'set_err_tls_pair'});

my $old_base = &sc_base_url();
my $old_listen = join(':', $config{'listen_bind'}, $config{'listen_port'}, $config{'tls_cert'}, $config{'tls_key'});
$config{'pocketid_url'} = $url;
$config{'pocketid_api_key'} = $in{'pocketid_api_key'} if ($in{'pocketid_api_key'} ne '');
$config{'pocketid_insecure'} = $in{'pocketid_insecure'} ? 1 : 0;
$config{'base_url'} = $base;
$config{'entity_id'} = $in{'entity_id_def'} ? '' : $in{'entity_id'};
$config{'display_name'} = $in{'display_name'};
$config{'listen_bind'} = $in{'listen_bind'};
$config{'listen_port'} = $in{'listen_port'};
$config{'tls_cert'} = $in{'tls_cert'};
$config{'tls_key'} = $in{'tls_key'};
$config{'trust_proxy'} = $in{'trust_proxy'} ? 1 : 0;
$config{'uid_claim'} = $in{'uid_claim'};
$config{'assertion_minutes'} = $in{'assertion_minutes'};
$config{'session_hours'} = $in{'session_hours'};
$config{'short_claims_only'} = $in{'short_claims_only'} ? 1 : 0;
$config{'wsfed_roles'} = $in{'wsfed_roles'} ? 1 : 0;
$config{'sign_metadata'} = $in{'sign_metadata'} ? 1 : 0;
$config{'contact_email'} = $in{'contact_email'};
&ps_save_config();

my @msg;
# keep the callback URL in Pocket ID in step with the base URL
if ($config{'client_id'} && $old_base ne &sc_base_url() && $config{'pocketid_api_key'}) {
	my $err = &pid_sync_callback();
	push(@msg, $err ? &text('set_sync_err', &html_escape($err)) : $text{'set_sync_ok'});
	}
my $new_listen = join(':', $config{'listen_bind'}, $config{'listen_port'}, $config{'tls_cert'}, $config{'tls_key'});
if ($new_listen ne $old_listen && &ps_service_installed()) {
	my $err = &ps_service_action('restart');
	push(@msg, $err ? &text('svc_err', &html_escape($err)) : $text{'set_restarted'});
	}
&webmin_log("settings");

if ($in{'test'} || @msg) {
	&ui_print_header(undef, $text{'settings_title'}, "");
	&ps_nav('settings');
	print "<p>$_</p>\n" foreach (@msg);
	if ($in{'test'}) {
		print "<h3>", $text{'set_test'}, "</h3>\n";
		my ($d, $err) = &oidc_discovery();
		print "<p>", $err ? &ps_bad(&text('test_discovery_err', &html_escape($err)))
				  : &ps_ok(&text('test_discovery_ok', &html_escape($d->{'issuer'}))), "</p>\n";
		my ($g, $gerr) = &pid_list_groups();
		print "<p>", $gerr ? &ps_bad(&text('test_api_err', &html_escape($gerr)))
				   : &ps_ok(&text('test_api_ok', scalar(@$g))), "</p>\n";
		if ($config{'client_id'}) {
			my ($c, $cerr) = &pid_get_client($config{'client_id'});
			print "<p>", $cerr ? &ps_bad(&text('test_client_err', &html_escape($cerr)))
					   : &ps_ok(&text('test_client_ok', &html_escape($c->{'name'}))), "</p>\n";
			}
		}
	&ui_print_footer("settings.cgi", $text{'settings_return'});
	exit;
	}
&redirect("settings.cgi");
