#!/usr/bin/perl
# OIDC client in Pocket ID: create, link, secret, allowed groups
require './pocketid-saml-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'client_title'}, "");
&ps_nav('client');

if (!&sc_pocketid_url() || !$config{'pocketid_api_key'} || !&sc_base_url()) {
	print "<p>", $text{'client_need_settings'}, "</p>\n";
	&ui_print_footer("index.cgi", $text{'index_return'});
	exit;
	}

my ($groups, $gerr) = &pid_list_groups();
print "<p>", &ps_bad(&text('client_api_err', &html_escape($gerr))), "</p>\n" if ($gerr);
$groups ||= [];
my $group_opts = [ map { [ $_->{'id'}, &html_escape(($_->{'friendlyName'} || $_->{'name'}) .
						      " ($_->{'name'})") ] } @$groups ];

if (!$config{'client_id'}) {
	print "<p>", $text{'client_none'}, "</p>\n";
	print &ui_form_start("save_client.cgi", "post");
	print &ui_hidden("action", "create");
	print &ui_table_start($text{'client_create'}, "width=100%", 2);
	print &ui_table_row($text{'client_name'},
		&ui_textbox("name", $config{'client_name'} || 'SAML-Bridge (CUCM)', 40));
	print &ps_url_row($text{'url_callback'}, &sc_callback_url());
	print &ui_table_row($text{'client_groups'},
		(@$group_opts ? &ui_select("groups", [], $group_opts, 6, 1) : $text{'client_no_groups'}) .
		"<br><i>" . $text{'client_groups_hint'} . "</i>");
	print &ui_table_end();
	print &ui_form_end([ [ "create", $text{'client_create_btn'} ] ]);

	print &ui_form_start("save_client.cgi", "post");
	print &ui_hidden("action", "link");
	print &ui_table_start($text{'client_link'}, "width=100%", 2);
	print &ui_table_row($text{'client_id'}, &ui_textbox("client_id", "", 40));
	print &ui_table_row($text{'client_secret'}, &ui_password("client_secret", "", 40) .
		"<br><i>" . $text{'client_secret_hint'} . "</i>");
	print &ui_table_end();
	print &ui_form_end([ [ "link", $text{'client_link_btn'} ] ]);
	&ui_print_footer("index.cgi", $text{'index_return'});
	exit;
	}

my ($c, $err) = &pid_get_client($config{'client_id'});
if ($err) {
	print "<p>", &ps_bad(&text('client_get_err', &html_escape($err))), "</p>\n";
	}
print &ui_table_start($text{'client_current'}, "width=100%", 2);
print &ui_table_row($text{'client_id'}, "<tt>" . &html_escape($config{'client_id'}) . "</tt>");
if ($c) {
	print &ui_table_row($text{'client_name'}, &html_escape($c->{'name'}));
	my $cb = &sc_callback_url();
	my @cbs = @{$c->{'callbackURLs'} || []};
	print &ui_table_row($text{'client_callbacks'},
		join("<br>", map { "<tt>" . &html_escape($_) . "</tt>" } @cbs) .
		((grep { $_ eq $cb } @cbs) ? "" : "<br>" . &ps_bad(&text('client_cb_mismatch', "<tt>" . &html_escape($cb) . "</tt>"))));
	my @sec = @{($c->{'credentials'} || {})->{'secrets'} || []};
	print &ui_table_row($text{'client_secrets'},
		(@sec ? join("<br>", map { &html_escape(($_->{'prefix'} || '?') . "… " . ($_->{'createdAt'} || '')) .
					   ($_->{'isActive'} || !exists($_->{'isActive'}) ? "" : " (" . $text{'client_inactive'} . ")") } @sec)
		      : "-") .
		"<br>" . ($config{'client_secret'} ? &ps_ok($text{'client_secret_stored'}) : &ps_bad($text{'index_nosecret'})));
	print &ui_table_row($text{'client_pkce'}, $c->{'pkceEnabled'} ? $text{'yes'} : $text{'no'});
	}
print &ui_table_end();

if ($c) {
	my @sel = map { $_->{'id'} } @{$c->{'allowedUserGroups'} || []};
	print &ui_form_start("save_client.cgi", "post");
	print &ui_hidden("action", "groups");
	print &ui_table_start($text{'client_groups'}, "width=100%", 2);
	print &ui_table_row($text{'client_groups'},
		(@$group_opts ? &ui_select("groups", \@sel, $group_opts, 6, 1) : $text{'client_no_groups'}) .
		"<br><i>" . $text{'client_groups_hint'} . "</i>");
	print &ui_table_end();
	print &ui_form_end([ [ "groups", $text{'client_groups_btn'} ] ]);
	}

print &ui_buttons_start();
print &ui_buttons_row("save_client.cgi", $text{'client_secret_btn'}, $text{'client_secret_desc'},
		      &ui_hidden("action", "secret"));
print &ui_buttons_row("save_client.cgi", $text{'client_sync_btn'}, $text{'client_sync_desc'},
		      &ui_hidden("action", "sync")) if ($c);
print &ui_buttons_row("save_client.cgi", $text{'client_unlink_btn'}, $text{'client_unlink_desc'},
		      &ui_hidden("action", "unlink"));
print &ui_buttons_row("save_client.cgi", $text{'client_delete_btn'}, $text{'client_delete_desc'},
		      &ui_hidden("action", "delete"));
print &ui_buttons_end();

&ui_print_footer("index.cgi", $text{'index_return'});
