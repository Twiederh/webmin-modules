#!/usr/bin/perl
# Overview: status of all parts, endpoints and recent logins
require './pocketid-saml-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'index_title'}, "", undef, 0, 1);
&ps_nav('index');

if (!&has_command(&sc_xmlsec())) {
	print "<p>", &ps_bad(&text('index_noxmlsec', "<tt>xmlsec1</tt>")), "</p>\n";
	}

my @p = &sc_problems();
push(@p, 'service') if (!&ps_service_installed() || !&ps_service_active());
if (@p) {
	print "<p><b>", $text{'index_todo'}, "</b></p><ol>\n";
	my %link = ('base_url' => 'settings.cgi', 'pocketid' => 'settings.cgi',
		    'client' => 'client.cgi', 'cert' => 'cert.cgi', 'sps' => 'sps.cgi',
		    'service' => 'service.cgi');
	foreach my $k (qw(base_url pocketid client cert sps service)) {
		next if (!grep { $_ eq $k } @p);
		print "<li><a href='$link{$k}'>", $text{"todo_$k"}, "</a></li>\n";
		}
	print "</ol>\n";
	}

print &ui_table_start($text{'index_status'}, "width=100%", 2);
print &ui_table_row($text{'index_pocketid'},
	&sc_pocketid_url() ? &html_escape(&sc_pocketid_url()) : &ps_bad($text{'index_unset'}));
print &ui_table_row($text{'index_client'},
	$config{'client_id'} ? "<tt>" . &html_escape($config{'client_id'}) . "</tt>" .
			       ($config{'client_secret'} ? "" : " " . &ps_bad($text{'index_nosecret'}))
			     : &ps_bad($text{'index_unset'}));
my $ci = &cert_info();
print &ui_table_row($text{'index_cert'},
	$ci ? &html_escape($ci->{'subject'}) . " &ndash; " . &text('index_valid_until', &html_escape($ci->{'not_after'}))
	    : &ps_bad($text{'index_unset'}));
my $svc = !&ps_service_installed() ? &ps_bad($text{'svc_not_installed'})
	: &ps_service_active() ? &ps_ok($text{'svc_running'}) : &ps_bad($text{'svc_stopped'});
print &ui_table_row($text{'index_service'}, $svc);
print &ui_table_row($text{'index_sps'}, scalar(@{&sp_list()}));
print &ui_table_end();

if (&sc_base_url()) {
	print &ui_table_start($text{'index_endpoints'}, "width=100%", 2);
	print &ps_url_row($text{'url_entity'}, &sc_entity_id());
	print &ps_url_row($text{'url_metadata'}, &sc_metadata_url());
	print &ps_url_row($text{'url_sso'}, &sc_sso_url());
	print &ps_url_row($text{'url_callback'}, &sc_callback_url());
	print &ui_table_end();
	}

if (&cert_exists() && &sc_base_url()) {
	print &ui_buttons_start();
	print &ui_buttons_row("download.cgi", $text{'index_download'}, $text{'index_download_desc'},
			      &ui_hidden("what", "metadata"));
	print &ui_buttons_row("download.cgi", $text{'index_download_cert'}, $text{'index_download_cert_desc'},
			      &ui_hidden("what", "cert"));
	print &ui_buttons_end();
	}

my @log = &sc_tail_log(25);
print "<h3>", $text{'index_log'}, "</h3>\n";
print @log ? "<pre>" . &html_escape(join('', reverse @log)) . "</pre>\n"
	   : "<p>" . $text{'index_log_empty'} . "</p>\n";

&ui_print_footer("/", $text{'index'});
