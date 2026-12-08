#!/usr/bin/perl
# Details of an issued certificate: download, revoke, reinstate
require './ca-server-lib.pl';
&ReadParse();
&ca_require();
my $serial = uc($in{'serial'});
my $file = &ca_cert_path($serial) || &error($text{'cert_enotfound'});
my $ci = &ca_cert_info($file);
my $r = &ca_find_request('serial', $serial);
my $e = &ca_read_index()->{$serial} || {};

&ui_print_header(&html_escape($ci->{'cn'}), $text{'cert_title'}, "");
&ca_nav($e->{'status'} eq 'R' ? 'revoked' : 'issued');
print "<p><b>", $text{'cert_issued_msg'}, "</b></p>\n" if ($in{'new'});

print &ui_table_start($text{'cert_general'}, undef, 2);
print &ui_table_row($text{'col_subject'}, &html_escape($ci->{'subject'}));
print &ui_table_row($text{'col_sans'}, @{$ci->{'sans'}} ? &html_escape(join(", ", @{$ci->{'sans'}})) : "-");
print &ui_table_row($text{'col_issuer'}, &html_escape($ci->{'issuer'}));
print &ui_table_row($text{'col_serial'}, "<tt>$serial</tt>");
print &ui_table_row($text{'col_from'}, &ca_fmt_time($ci->{'notbefore'}));
print &ui_table_row($text{'col_to'}, &ca_fmt_time($ci->{'notafter'}) .
	($ci->{'notafter'} < time() ? " <font color=red>(" . $text{'cert_expired'} . ")</font>" : ""));
if ($r) {
	print &ui_table_row($text{'col_id'}, $r->{'id'});
	print &ui_table_row($text{'col_template'}, &html_escape(&ca_template_name($r->{'template'})));
	print &ui_table_row($text{'col_requester'}, &html_escape($r->{'requester'}));
	print &ui_table_row($text{'col_issued_by'}, &html_escape($r->{'issued_by'}));
	}
print &ui_table_row($text{'col_status'}, $e->{'status'} eq 'R' ?
	"<font color=red><b>" . $text{'cert_revoked'} . "</b></font> (" .
	&ca_fmt_time($e->{'revoked'}) . ", " . &ca_reason_name($e->{'reason'}) . ")" :
	$text{'cert_valid'});
print &ui_table_row("SHA-1", "<tt>$ci->{'fp_sha1'}</tt>");
print &ui_table_row("SHA-256", "<tt>$ci->{'fp_sha256'}</tt>");
print &ui_table_end();

&ca_download_box('cert', $serial);

if ($e->{'status'} eq 'R') {
	if ($e->{'reason'} eq 'certificateHold') {
		print &ui_form_start("revoke.cgi", "post");
		print &ui_hidden("serial", $serial);
		print &ui_form_end([ [ "unrevoke", $text{'cert_unrevoke'} ] ]);
		}
	}
else {
	print &ui_form_start("revoke.cgi", "post");
	print &ui_hidden("serial", $serial);
	print &ui_table_start($text{'cert_revoke_title'}, undef, 2);
	print &ui_table_row($text{'col_reason'},
		&ui_select("reason", "unspecified", [ map { [ $_, &ca_reason_name($_) ] } @REVOKE_REASONS ]));
	print &ui_table_end();
	print &ui_form_end([ [ "revoke", $text{'cert_revoke'} ] ]);
	}

print "<details><summary>", $text{'show_text'}, "</summary><pre>",
      &html_escape($ci->{'text'}), "</pre></details>\n";

&ui_print_footer("index.cgi?mode=" . ($e->{'status'} eq 'R' ? 'revoked' : 'issued'),
		 $text{'index_return'});
