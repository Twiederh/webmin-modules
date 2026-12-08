#!/usr/bin/perl
# Bridge service: install, start, stop, status
require './pocketid-saml-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'service_title'}, "");
&ps_nav('service');

my $inst = &ps_service_installed();
my $act = $inst && &ps_service_active();
print &ui_table_start($text{'service_status'}, "width=100%", 2);
print &ui_table_row($text{'service_unit'}, "<tt>" . &ps_service() . "</tt>");
print &ui_table_row($text{'service_state'},
	!$inst ? &ps_bad($text{'svc_not_installed'}) : $act ? &ps_ok($text{'svc_running'}) : &ps_bad($text{'svc_stopped'}));
print &ui_table_row($text{'service_listen'},
	&html_escape(($config{'listen_bind'} || '*') . ':' . ($config{'listen_port'} || 8443)) . " " .
	($config{'tls_cert'} ? "(HTTPS)" : "(HTTP)"));
if ($act) {
	my $err = &ps_service_probe();
	print &ui_table_row($text{'service_probe'}, $err ? &ps_bad(&html_escape($err)) : &ps_ok("OK"));
	}
print &ui_table_end();
print "<p>", $text{'service_proxy_hint'}, "</p>\n";
print "<pre>", &html_escape(&ps_proxy_example()), "</pre>\n" if (!$config{'tls_cert'});

print &ui_buttons_start();
if (!$inst) {
	print &ui_buttons_row("save_service.cgi", $text{'service_install'}, $text{'service_install_desc'},
			      &ui_hidden("action", "install"));
	}
else {
	print &ui_buttons_row("save_service.cgi", $act ? $text{'service_restart'} : $text{'service_start'}, "",
			      &ui_hidden("action", $act ? "restart" : "start"));
	print &ui_buttons_row("save_service.cgi", $text{'service_stop'}, "",
			      &ui_hidden("action", "stop")) if ($act);
	print &ui_buttons_row("save_service.cgi", $text{'service_reinstall'}, $text{'service_reinstall_desc'},
			      &ui_hidden("action", "install"));
	print &ui_buttons_row("save_service.cgi", $text{'service_remove'}, "",
			      &ui_hidden("action", "remove"));
	}
print &ui_buttons_end();

if ($inst) {
	print "<h3>", $text{'service_journal'}, "</h3>\n";
	print "<pre>", &html_escape(&ps_service_log()), "</pre>\n";
	}
&ui_print_footer("index.cgi", $text{'index_return'});

sub ps_proxy_example
{
my $host = &sc_base_url();
$host =~ s/^\w+:\/\///;
$host =~ s/[\/:].*$//;
$host ||= 'sso.example.com';
my $port = $config{'listen_port'} || 8443;
my $me = &get_system_hostname();
return "# Traefik (dynamic.yml)\n" .
       "http:\n  routers:\n    pocketid-saml:\n      rule: \"Host(`$host`)\"\n" .
       "      entryPoints: [websecure]\n      tls:\n        certResolver: letsencrypt\n" .
       "      service: pocketid-saml\n  services:\n    pocketid-saml:\n      loadBalancer:\n" .
       "        servers:\n          - url: \"http://$me:$port\"\n";
}
