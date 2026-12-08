#!/usr/bin/perl
# SCEP: service, enrollment URLs, approval policy and challenge passwords
# (the latter like NDES's mscep_admin page)
require './ca-server-lib.pl';
&ReadParse();
&ca_require();
my $ca = &ca_info();

&ui_print_header(undef, $text{'scep_title'}, "");
&ca_nav('scep');

if ($in{'otp'}) {
	my ($pw, $exp) = &ca_otp_create($config{'scep_otp_minutes'});
	&webmin_log("otp", "scep");
	print "<div style='border:1px solid #888; padding:10px; margin-bottom:10px'>",
	      &text('scep_otp_msg', "<tt style='font-size:150%'>$pw</tt>",
		    $config{'scep_otp_minutes'} || 60, &ca_fmt_time($exp)), "</div>\n";
	}
if (!&ca_is_rsa()) {
	print "<p><font color=red><b>", $text{'scep_enorsa'}, "</b></font></p>\n";
	}

# Service
my $inst = &scep_service_installed();
my $active = $inst && &scep_service_active();
print &ui_form_start("scep_service.cgi", "post");
print &ui_table_start($text{'scep_service'}, undef, 2);
print &ui_table_row($text{'scep_status'},
	!$inst ? $text{'scep_notinstalled'} :
	$active ? "<font color=green>" . $text{'scep_running'} . "</font>" :
		  "<font color=red>" . $text{'scep_stopped'} . "</font>");
my ($u1, $u2, $base) = &scep_urls();
print &ui_table_row($text{'scep_url'}, "<tt>" . &html_escape($u1) . "</tt><br><tt>" .
	&html_escape($u2) . "</tt><br><i>" . $text{'scep_url_hint'} . "</i>");
print &ui_table_row($text{'scep_aia'}, "<tt>" . &html_escape("$base/ca.crt") . "</tt>, <tt>" .
	&html_escape("$base/crl.crl") . "</tt>");
print &ui_table_row($text{'scep_fp'}, "MD5 <tt>$ca->{'fp_md5'}</tt><br>SHA-1 <tt>$ca->{'fp_sha1'}</tt><br>" .
	"SHA-256 <tt>$ca->{'fp_sha256'}</tt>");
print &ui_table_end();
print &ui_form_end(!$inst ? [ [ "install", $text{'scep_install'} ] ] :
		   [ $active ? ([ "restart", $text{'scep_restart'} ], [ "stop", $text{'scep_stop'} ])
			     : ([ "start", $text{'scep_start'} ]),
		     [ "remove", $text{'scep_remove'} ] ]);

# One-time passwords
my @otp = &ca_otp_list();
print &ui_form_start("scep.cgi", "post");
print &ui_hidden("otp", 1);
print &ui_table_start($text{'scep_otp'}, undef, 2);
print &ui_table_row(undef, &text('scep_otp_desc', scalar(@otp)), 2);
print &ui_table_end();
print &ui_form_end([ [ undef, $text{'scep_otp_create'} ] ]);

# Settings
my @tmpl = map { [ $_->{'id'}, $_->{'name'} ] } &ca_list_templates();
print &ui_form_start("save_scep.cgi", "post");
print &ui_table_start($text{'scep_settings'}, undef, 2);
print &ui_table_row($text{'scep_port'}, &ui_textbox("port", $config{'scep_port'} || 8080, 6));
print &ui_table_row($text{'scep_bind'}, &ui_opt_textbox("bind", $config{'scep_bind'}, 20, $text{'scep_bind_all'}));
print &ui_table_row($text{'scep_template'}, &ui_select("template", $config{'scep_template'} || 'Computer', \@tmpl));
print &ui_table_row($text{'scep_policy'},
	&ui_radio("policy", $config{'scep_policy'} || 'reject',
		  [ [ 'reject', $text{'scep_policy_reject'} ], [ 'pending', $text{'scep_policy_pending'} ] ]));
print &ui_table_row($text{'scep_password'},
	&ui_opt_textbox("password", $config{'scep_password'}, 30, $text{'scep_password_none'}) .
	"<br><i>" . $text{'scep_password_hint'} . "</i>");
print &ui_table_row($text{'scep_otp_minutes'}, &ui_textbox("otp_minutes", $config{'scep_otp_minutes'} || 60, 5));
print &ui_table_end();
print &ui_form_end([ [ undef, $text{'save'} ] ]);

# Log
my $log = &ca_read_file(&ca_path('scep.log'));
if ($log) {
	my @l = split(/\n/, $log);
	@l = @l[-30 .. -1] if (@l > 30);
	print "<h3>", $text{'scep_log'}, "</h3><pre>", &html_escape(join("\n", reverse(@l))), "</pre>\n";
	}

&ui_print_footer("index.cgi", $text{'index_return'});
