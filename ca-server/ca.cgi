#!/usr/bin/perl
# CA certificate, certificate chain and CRL (like "Download a CA
# certificate, certificate chain, or CRL"), plus CRL publishing and backup
require './ca-server-lib.pl';
&ReadParse();
&ca_require();
&ca_refresh_crl();
my $ca = &ca_info();
my $crl = &ca_crl_info();

&ui_print_header(&html_escape($ca->{'cn'}), $text{'ca_title'}, "", undef, 1, 1);
&ca_nav('ca');

print &ui_table_start($text{'ca_cert'}, undef, 2);
print &ui_table_row($text{'col_subject'}, &html_escape($ca->{'subject'}));
print &ui_table_row($text{'col_serial'}, "<tt>$ca->{'serial'}</tt>");
print &ui_table_row($text{'col_from'}, &ca_fmt_time($ca->{'notbefore'}));
print &ui_table_row($text{'col_to'}, &ca_fmt_time($ca->{'notafter'}));
print &ui_table_row($text{'col_key'}, &ca_is_rsa() ? "RSA" : "ECDSA");
print &ui_table_row("SHA-1", "<tt>$ca->{'fp_sha1'}</tt>");
print &ui_table_row("SHA-256", "<tt>$ca->{'fp_sha256'}</tt>");
print &ui_table_row("MD5", "<tt>$ca->{'fp_md5'}</tt>");
print &ui_table_end();

&ca_download_box('ca');

print &ui_form_start("crl.cgi", "post");
print &ui_table_start($text{'ca_crl'}, undef, 2);
if ($crl) {
	print &ui_table_row($text{'ca_crl_number'}, $crl->{'number'});
	print &ui_table_row($text{'ca_crl_last'}, &ca_fmt_time($crl->{'last'}));
	print &ui_table_row($text{'ca_crl_next'}, &ca_fmt_time($crl->{'next'}));
	}
print &ui_table_row($text{'ca_crl_dl'},
	"<a href='download.cgi?what=crl&enc=der'>" . $text{'ca_crl_der'} . "</a> | " .
	"<a href='download.cgi?what=crl&enc=b64'>" . $text{'ca_crl_b64'} . "</a>");
print &ui_table_row($text{'ca_crl_url'},
	$config{'base_url'} ? "<tt>" . &html_escape($config{'base_url'}) . "/crl.crl</tt>"
			    : "<i>" . $text{'ca_crl_nourl'} . "</i>");
print &ui_table_end();
print &ui_form_end([ [ undef, $text{'ca_crl_publish'} ] ]);

print &ui_form_start("backup.cgi", "post");
print &ui_table_start($text{'ca_backup'}, undef, 2);
print &ui_table_row(undef, $text{'ca_backup_desc'}, 2);
print &ui_table_row($text{'ca_backup_pass'}, &ui_password("pass", "", 30));
print &ui_table_row($text{'ca_backup_pass2'}, &ui_password("pass2", "", 30));
print &ui_table_end();
print &ui_form_end([ [ undef, $text{'ca_backup_dl'} ] ]);

&ui_print_footer("index.cgi", $text{'index_return'});
