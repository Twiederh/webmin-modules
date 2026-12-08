#!/usr/bin/perl
# Settings: Pocket ID connection, public address and SAML options
require './pocketid-saml-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'settings_title'}, "");
&ps_nav('settings');

print &ui_form_start("save_settings.cgi", "post");
print &ui_table_start($text{'settings_pocketid'}, "width=100%", 2);
print &ui_table_row($text{'set_pocketid_url'},
	&ui_textbox("pocketid_url", $config{'pocketid_url'}, 50) . "<br><i>" . $text{'set_pocketid_url_hint'} . "</i>");
print &ui_table_row($text{'set_api_key'},
	&ui_password("pocketid_api_key", "", 50) . "<br><i>" .
	($config{'pocketid_api_key'} ? $text{'set_api_key_set'} : $text{'set_api_key_hint'}) . "</i>");
print &ui_table_row($text{'set_insecure'},
	&ui_yesno_radio("pocketid_insecure", $config{'pocketid_insecure'} ? 1 : 0));
print &ui_table_end();

my $host = &get_system_hostname();
print &ui_table_start($text{'settings_bridge'}, "width=100%", 2);
print &ui_table_row($text{'set_base_url'},
	&ui_textbox("base_url", $config{'base_url'}, 50) . "<br><i>" .
	&text('set_base_url_hint', "<tt>https://sso.example.com</tt>") . "</i>");
print &ui_table_row($text{'set_entity_id'},
	&ui_opt_textbox("entity_id", $config{'entity_id'}, 50, $text{'set_entity_default'} .
			(&sc_base_url() ? " (<tt>" . &html_escape(&sc_base_url() . '/adfs/services/trust') . "</tt>)" : "")) .
	"<br><i>" . $text{'set_entity_id_hint'} . "</i>");
print &ui_table_row($text{'set_display_name'}, &ui_textbox("display_name", $config{'display_name'}, 30));
print &ui_table_row($text{'set_listen'},
	&ui_textbox("listen_bind", $config{'listen_bind'}, 20) . " : " .
	&ui_textbox("listen_port", $config{'listen_port'} || 8443, 6) .
	"<br><i>" . $text{'set_listen_hint'} . "</i>");
print &ui_table_row($text{'set_tls'},
	$text{'set_tls_cert'} . " " . &ui_filebox("tls_cert", $config{'tls_cert'}, 40) . "<br>" .
	$text{'set_tls_key'} . " " . &ui_filebox("tls_key", $config{'tls_key'}, 40) .
	"<br><i>" . $text{'set_tls_hint'} . "</i>");
print &ui_table_row($text{'set_trust_proxy'},
	&ui_yesno_radio("trust_proxy", $config{'trust_proxy'} ? 1 : 0));
print &ui_table_end();

print &ui_table_start($text{'settings_saml'}, "width=100%", 2);
print &ui_table_row($text{'set_uid_claim'},
	&ui_select("uid_claim", $config{'uid_claim'} || 'preferred_username', &ps_uid_options()) .
	"<br><i>" . $text{'set_uid_claim_hint'} . "</i>");
print &ui_table_row($text{'set_assertion_minutes'},
	&ui_textbox("assertion_minutes", $config{'assertion_minutes'} || 60, 5) . " " . $text{'minutes'});
print &ui_table_row($text{'set_session_hours'},
	&ui_textbox("session_hours", $config{'session_hours'} || 8, 5) . " " . $text{'hours'});
print &ui_table_row($text{'set_short_claims'},
	&ui_yesno_radio("short_claims_only", $config{'short_claims_only'} ? 1 : 0) .
	"<br><i>" . $text{'set_short_claims_hint'} . "</i>");
print &ui_table_row($text{'set_wsfed_roles'},
	&ui_yesno_radio("wsfed_roles", !defined($config{'wsfed_roles'}) || $config{'wsfed_roles'} ? 1 : 0) .
	"<br><i>" . $text{'set_wsfed_roles_hint'} . "</i>");
print &ui_table_row($text{'set_sign_metadata'},
	&ui_yesno_radio("sign_metadata", !defined($config{'sign_metadata'}) || $config{'sign_metadata'} ? 1 : 0));
print &ui_table_row($text{'set_contact'}, &ui_textbox("contact_email", $config{'contact_email'}, 30));
print &ui_table_end();
print &ui_form_end([ [ "save", $text{'save'} ], [ "test", $text{'set_test'} ] ]);

&ui_print_footer("index.cgi", $text{'index_return'});
