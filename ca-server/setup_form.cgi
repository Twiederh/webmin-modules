#!/usr/bin/perl
# Form for creating the self-signed root CA
require './ca-server-lib.pl';
&ReadParse();
&redirect("index.cgi") if (&ca_exists());

&ui_print_header(undef, $text{'setup_title'}, "", undef, 1, 1);
print "<p>", $text{'setup_desc'}, "</p>\n";

my $host = &get_system_hostname();
my $dom = $host =~ /^[^.]+\.(.+)$/ ? $1 : $host;
my $cn = join('-', map { ucfirst } split(/\./, $dom)) . " Root CA";

print &ui_form_start("setup.cgi", "post");
print &ui_table_start($text{'setup_name'}, undef, 2);
print &ui_table_row($text{'dn_CN'}, &ui_textbox("CN", $cn, 50));
print &ui_table_row($text{'dn_O'}, &ui_textbox("O", "", 50));
print &ui_table_row($text{'dn_OU'}, &ui_textbox("OU", "", 50));
print &ui_table_row($text{'dn_L'}, &ui_textbox("L", "", 30));
print &ui_table_row($text{'dn_ST'}, &ui_textbox("ST", "", 30));
print &ui_table_row($text{'dn_C'}, &ui_textbox("C", "DE", 3));
print &ui_table_row($text{'dn_emailAddress'}, &ui_textbox("emailAddress", "", 40));
print &ui_table_end();

print &ui_table_start($text{'setup_crypto'}, undef, 2);
print &ui_table_row($text{'setup_keytype'},
	&ui_select("keytype", "rsa4096", [ [ "rsa2048", "RSA 2048" ], [ "rsa3072", "RSA 3072" ],
					   [ "rsa4096", "RSA 4096" ], [ "ec256", "ECDSA P-256" ],
					   [ "ec384", "ECDSA P-384" ] ]) .
	" <i>" . $text{'setup_keytype_hint'} . "</i>");
print &ui_table_row($text{'setup_md'},
	&ui_select("md", "sha256", [ [ "sha256", "SHA-256" ], [ "sha384", "SHA-384" ],
				     [ "sha512", "SHA-512" ] ]));
print &ui_table_row($text{'setup_years'}, &ui_textbox("years", 20, 4));
print &ui_table_row($text{'setup_scep'}, &ui_yesno_radio("scep", 1));
print &ui_table_end();
print &ui_form_end([ [ undef, $text{'setup_create'} ] ]);

&ui_print_footer("/", $text{'index'});
