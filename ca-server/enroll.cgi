#!/usr/bin/perl
# Automatic enrollment for domain members (CEP/CES with Kerberos): setup in
# steps, settings, service, templates and log
require './ca-server-lib.pl';
&ReadParse();
&ca_require();

&ui_print_header(undef, $text{'enroll_title'}, "");
&ca_nav('enroll');
print "<p>", $text{'enroll_desc'}, "</p>\n";

my @soft = &enroll_missing_software();
my %miss = map { $_ => 1 } &enroll_missing();
if (@soft) {
	print "<p><font color=red><b>", &text('enroll_software', &html_escape(join(", ", @soft))),
	      "</b></font><br><tt>apt-get install libgssapi-perl libio-socket-ssl-perl krb5-user ",
	      "ldap-utils libsasl2-modules-gssapi-mit</tt></p>\n";
	}

# Step 1: settings
my $host = lc(&get_system_hostname());
my ($dom) = $host =~ /^[^.]+\.(.+)$/;
my $first = !$config{'enroll_realm'};
print &ui_form_start("save_enroll.cgi", "post");
print &ui_table_start("1. " . $text{'enroll_settings'}, undef, 2);
print &ui_table_row($text{'enroll_fqdn'}, &ui_textbox("fqdn", $first ? $host : $config{'enroll_fqdn'}, 40) .
	"<br><i>" . $text{'enroll_fqdn_hint'} . "</i>");
print &ui_table_row($text{'enroll_realm'}, &ui_textbox("realm", $first ? uc($dom || '') : $config{'enroll_realm'}, 40));
print &ui_table_row($text{'enroll_dcs'}, &ui_textbox("dcs", $config{'enroll_dcs'}, 60) .
	"<br><i>" . $text{'enroll_dcs_hint'} . "</i>");
print &ui_table_row($text{'enroll_account'}, &ui_textbox("account", &enroll_account(), 20));
print &ui_table_row($text{'enroll_port'}, &ui_textbox("port", &enroll_port(), 6) .
	" <i>" . $text{'enroll_port_hint'} . "</i>");
print &ui_table_row($text{'scep_bind'}, &ui_opt_textbox("bind", $config{'enroll_bind'}, 20, $text{'scep_bind_all'}));
print &ui_table_row($text{'enroll_suffixes'}, &ui_textbox("suffixes", $config{'enroll_suffixes'}, 40) .
	"<br><i>" . $text{'enroll_suffixes_hint'} . "</i>");
print &ui_table_row($text{'enroll_max_day'}, &ui_textbox("max_day", $config{'enroll_max_day'} || 10, 5));
print &ui_table_row($text{'enroll_cbt'}, &ui_yesno_radio("cbt", $config{'enroll_cbt'} ? 1 : 0) .
	"<br><i>" . $text{'enroll_cbt_hint'} . "</i>");
print &ui_table_end();
print &ui_form_end([ [ undef, $text{'save'} ] ]);

if (!$miss{'config'}) {
	# Step 2: Active Directory
	print &ui_form_start("enroll_action.cgi", "form-data");
	print &ui_table_start("2. " . $text{'enroll_ad'}, undef, 2);
	print &ui_table_row(undef, $text{'enroll_ad_desc'} .
		"<pre>python3 webmin-ca-ad-setup.py          # " . $text{'enroll_ad_nolink'} . "\n" .
		"python3 webmin-ca-ad-setup.py --link   # " . $text{'enroll_ad_link'} . "\n" .
		"python3 webmin-ca-ad-setup.py --remove # " . $text{'enroll_ad_remove'} . "</pre>", 2);
	print &ui_table_row($text{'enroll_keytab'}, $miss{'keytab'} ?
		"<font color=red>" . $text{'enroll_keytab_none'} . "</font>" :
		"<font color=green>" . &text('enroll_keytab_ok', &ca_fmt_time((stat(&enroll_keytab()))[9])) . "</font>");
	print &ui_table_row($text{'enroll_keytab_upload'}, &ui_upload("keytab"));
	print &ui_table_end();
	print &ui_form_end([ [ "script", $text{'enroll_script'} ], [ "upload", $text{'enroll_upload'} ],
			     $miss{'keytab'} ? () : [ "check", $text{'enroll_check'} ] ]);

	# Step 3: certificate of the service
	my $ti = &enroll_tls_info();
	print &ui_form_start("enroll_action.cgi", "post");
	print &ui_table_start("3. " . $text{'enroll_tls'}, undef, 2);
	print &ui_table_row($text{'scep_status'}, $ti ?
		&text('enroll_tls_ok', &html_escape(join(", ", @{$ti->{'sans'}})), &ca_fmt_time($ti->{'notafter'})) :
		"<font color=red>" . $text{'enroll_tls_none'} . "</font>");
	print &ui_table_end();
	print &ui_form_end([ [ "tls", $text{'enroll_tls_create'} ] ]);
	}

# Step 4: templates
print "<h3>4. ", $text{'enroll_templates'}, "</h3>\n";
print "<p>", $text{'enroll_templates_desc'}, "</p>\n";
print &ui_columns_start([ $text{'tmpl_name'}, $text{'tmpl_ae'}, $text{'tmpl_ae_type'}, $text{'tmpl_ae_groups'} ], 100);
foreach my $t (&ca_list_templates()) {
	my $on = $t->{'ae'} && !&enroll_template_problem($t);
	print &ui_columns_row([
		"<a href='edit_template.cgi?id=" . &urlize($t->{'id'}) . "'>" . &html_escape($t->{'name'}) . "</a>",
		$on ? "<font color=green>" . $text{'yes'} . "</font>" : $text{'no'},
		$on ? $text{"tmpl_ae_$t->{'ae_type'}"} : "",
		$on ? &html_escape(join(", ", map { $_->{'name'} } &enroll_groups($t))) : "" ]);
	}
print &ui_columns_end();

# Step 5: service
if (!%miss && !@soft) {
	my $inst = &service_installed(&enroll_service());
	my $active = $inst && &service_active(&enroll_service());
	print &ui_form_start("enroll_service.cgi", "post");
	print &ui_table_start("5. " . $text{'enroll_service'}, undef, 2);
	print &ui_table_row($text{'scep_status'}, &service_status($inst, $active));
	print &ui_table_row($text{'enroll_url'}, "<tt>" . &html_escape(&enroll_cep_url()) . "</tt><br><tt>" .
		&html_escape(&enroll_ces_url()) . "</tt>");
	print &ui_table_end();
	print &ui_form_end(&service_buttons($inst, $active));
	}
else {
	print "<h3>5. ", $text{'enroll_service'}, "</h3><p>", $text{'enroll_notready'}, "</p>\n";
	}

my $log = &ca_read_file(&ca_path('enroll.log'));
if ($log) {
	my @l = split(/\n/, $log);
	@l = @l[-40 .. -1] if (@l > 40);
	print "<h3>", $text{'enroll_log'}, "</h3><pre>", &html_escape(join("\n", reverse(@l))), "</pre>\n";
	}

&ui_print_footer("index.cgi", $text{'index_return'});
