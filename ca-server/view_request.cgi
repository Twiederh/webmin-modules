#!/usr/bin/perl
# Details of a request; pending requests can be issued or denied here
require './ca-server-lib.pl';
&ReadParse();
&ca_require();
my $r = &ca_get_request($in{'id'}) || &error($text{'req_enotfound'});
if ($r->{'status'} eq 'issued') {
	&redirect("view_cert.cgi?serial=$r->{'serial'}");
	exit;
	}

&ui_print_header(undef, &text('view_req_title', $r->{'id'}), "");
&ca_nav($r->{'status'} eq 'pending' ? 'pending' : 'failed');

my $pem = &ca_request_csr($r->{'id'});
my $info = &ca_csr_info($pem);
print &ui_table_start($text{'view_req_details'}, undef, 2);
print &ui_table_row($text{'col_id'}, $r->{'id'});
print &ui_table_row($text{'col_status'}, $text{'status_' . $r->{'status'}});
print &ui_table_row($text{'col_subject'}, &html_escape($info->{'subject'}));
print &ui_table_row($text{'col_csr_sans'},
	@{$info->{'sans'}} ? &html_escape(join(", ", @{$info->{'sans'}})) : "-");
print &ui_table_row($text{'col_key'}, &html_escape($info->{'keyalg'}) .
	($info->{'keybits'} ? " ($info->{'keybits'} Bit)" : ""));
print &ui_table_row($text{'col_requester'}, &html_escape($r->{'requester'}));
print &ui_table_row($text{'col_source'}, $text{'source_' . ($r->{'source'} || 'web')});
print &ui_table_row($text{'col_submitted'}, &ca_fmt_time($r->{'submitted'}));
print &ui_table_row($text{'col_error'}, &html_escape($r->{'error'})) if ($r->{'error'});
print &ui_table_end();

if ($r->{'status'} eq 'pending') {
	my $t = &ca_get_template($r->{'template'});
	my @tmpl = map { [ $_->{'id'}, $_->{'name'} ] } &ca_list_templates();
	print &ui_form_start("request_action.cgi", "post");
	print &ui_hidden("id", $r->{'id'});
	print &ui_table_start($text{'view_req_decide'}, undef, 2);
	print &ui_table_row($text{'req_template'}, &ui_select("template", $r->{'template'}, \@tmpl));
	print &ui_table_row($text{'view_req_sans'},
		&ui_textarea("sans", join("\n", &ca_default_sans($r, $t)), 4, 50) .
		"<br><i>" . $text{'view_req_sans_hint'} . "</i>");
	print &ui_table_row($text{'view_req_reason'}, &ui_textbox("reason", "", 50));
	print &ui_table_end();
	print &ui_form_end([ [ "issue", $text{'view_req_issue'} ], [ "deny", $text{'view_req_deny'} ] ]);
	}

print "<h3>", $text{'view_req_csr'}, "</h3>\n";
print "<pre>", &html_escape($pem), "</pre>\n";
print "<details><summary>", $text{'show_text'}, "</summary><pre>",
      &html_escape($info->{'text'}), "</pre></details>\n";

&ui_print_footer("index.cgi?mode=" . ($r->{'status'} eq 'pending' ? 'pending' : 'failed'),
		 $text{'index_return'});
