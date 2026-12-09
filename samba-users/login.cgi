#!/usr/bin/perl
# Sign in to the domain: fetch a Kerberos ticket for this Webmin user
require './samba-users-lib.pl';
&ReadParse();
my $return = &sad_safe_return($in{'return'});
my $err;

if ($in{'login'}) {
	$err = &sad_login($in{'user'}, $in{'pass'});
	if (!defined($err)) {
		my $princ = &sad_logged_in();
		&webmin_log('login', 'domain', $princ);
		&redirect($return);
		exit(0);
		}
	}

&ui_print_header(undef, $text{'auth_title'}, "");

if (&sad_auth_method() ne 'login') {
	print "<p>", $text{'auth_not_needed'}, "</p>\n";
	&ui_print_footer("index.cgi", $text{'index_return'});
	exit(0);
	}

print &missing_tools_html('login.cgi');
print "<p>", &text('auth_intro', &html_escape(&sad_dc_server())), "</p>\n";
if (defined($err)) {
	print "<p><b>", $text{'auth_err_failed'}, "</b></p>\n";
	print "<pre>", &html_escape($err), "</pre>\n";
	}

print &ui_form_start("login.cgi", "post");
print &ui_hidden("return", $return);
print &ui_hidden("login", 1);
print &ui_table_start($text{'auth_title'}, undef, 2);
print &ui_table_row($text{'auth_user'},
	&ui_textbox("user", $in{"user"}, 30) .
	" <i>" . $text{'auth_user_hint'} . "</i>");
print &ui_table_row($text{'auth_pass'}, &ui_password("pass", "", 30));
print &ui_table_end();
print &ui_form_end([ [ undef, $text{'auth_login'} ] ]);

&ui_print_footer("/", $text{'return_webmin'});
