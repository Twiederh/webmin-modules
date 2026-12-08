#!/usr/bin/perl
# Submit a certificate request (paste or upload a CSR), like the
# "advanced certificate request" page of Microsoft's web enrollment
require './ca-server-lib.pl';
&ReadParse();
&ca_require();

&ui_print_header(undef, $text{'req_title'}, "");
&ca_nav('request');
print "<p>", $text{'req_desc'}, "</p>\n";

my @tmpl = map { [ $_->{'id'}, $_->{'name'} ] } &ca_list_templates();
print &ui_form_start("save_request.cgi", "form-data");
print &ui_table_start($text{'req_title'}, undef, 2);
print &ui_table_row($text{'req_csr'},
	&ui_textarea("csr", "", 14, 70, undef, undef,
		     "placeholder='-----BEGIN CERTIFICATE REQUEST-----'"));
print &ui_table_row($text{'req_upload'}, &ui_upload("csrfile", 40));
print &ui_table_row($text{'req_template'}, &ui_select("template", "WebServer", \@tmpl));
print &ui_table_row($text{'req_mode'},
	&ui_radio("issue", 1, [ [ 1, $text{'req_issue_now'} ], [ 0, $text{'req_pending'} ] ]));
print &ui_table_end();
print &ui_form_end([ [ undef, $text{'req_submit'} ] ]);

&ui_print_footer("index.cgi", $text{'index_return'});
