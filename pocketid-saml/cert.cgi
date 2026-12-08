#!/usr/bin/perl
# Token-signing certificate
require './pocketid-saml-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'cert_title'}, "");
&ps_nav('cert');

my $ci = &cert_info();
if ($ci) {
	print &ui_table_start($text{'cert_current'}, "width=100%", 2);
	print &ui_table_row($text{'cert_subject'}, &html_escape($ci->{'subject'}));
	print &ui_table_row($text{'cert_serial'}, "<tt>" . &html_escape($ci->{'serial'}) . "</tt>");
	print &ui_table_row($text{'cert_from'}, &html_escape($ci->{'not_before'}));
	print &ui_table_row($text{'cert_until'}, &html_escape($ci->{'not_after'}));
	print &ui_table_row($text{'cert_sha1'}, "<tt>" . $ci->{'sha1'} . "</tt>");
	print &ui_table_row($text{'cert_sha256'}, "<tt>" . $ci->{'sha256'} . "</tt>");
	print &ui_table_end();
	print "<p>", $text{'cert_renew_warn'}, "</p>\n";
	}
else {
	print "<p>", $text{'cert_none'}, "</p>\n";
	}

my $host = &sc_base_url();
$host =~ s/^\w+:\/\///;
$host =~ s/[\/:].*$//;
print &ui_form_start("save_cert.cgi", "post");
print &ui_table_start($ci ? $text{'cert_renew'} : $text{'cert_create'}, "width=100%", 2);
print &ui_table_row($text{'cert_cn'},
	&ui_textbox("cn", "Token-Signing - " . ($host || &get_system_hostname()), 50));
print &ui_table_row($text{'cert_years'}, &ui_textbox("years", 10, 4));
print &ui_table_row($text{'cert_bits'},
	&ui_select("bits", 3072, [ [ 2048, "RSA 2048" ], [ 3072, "RSA 3072" ], [ 4096, "RSA 4096" ] ]));
print &ui_table_end();
print &ui_form_end([ [ "create", $ci ? $text{'cert_renew_btn'} : $text{'cert_create_btn'} ] ]);

&ui_print_footer("index.cgi", $text{'index_return'});
