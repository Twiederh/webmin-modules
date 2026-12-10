#!/usr/bin/perl
# edit.cgi -- create or edit a certificate
require './acme-cert-lib.pl';
our (%text, %config, %in, @AC_DNS);
&ReadParse();

my $c;
if ($in{'new'}) {
	$c = { 'challenge' => 'dns', 'dns' => 'dns_kas', 'http_mode' => 'nginx',
	       'keylength' => 'ec-256', 'webmin' => &ac_webmin_cert() ? 0 : 1,
	       'nginx' => 0 };
	if ($in{'from_certbot'}) {
		# taking over a certbot certificate: Webmin and Samba follow
		# with "Verweise umstellen" on the certbot page
		$c->{'domains'} = join(" ", grep { /^[\w.*-]+$/ } split(/\s+/, $in{'domains'}));
		($c->{'name'} = $c->{'domains'}) =~ s/\s.*//;
		$c->{'webmin'} = 0;
		}
	}
else {
	$c = &ac_get_cert($in{'id'}) || &error($text{'edit_egone'});
	}
my $cred = $in{'new'} ? {} : &ac_get_cred($c->{'id'});

&ui_print_header(undef, $in{'new'} ? $text{'edit_title_new'} : $text{'edit_title'}, "");

print &ui_form_start("save.cgi", "post");
print &ui_hidden("id", $c->{'id'}) if (!$in{'new'});
print &ui_hidden("new", 1) if ($in{'new'});
print &ui_table_start($text{'edit_header'}, "width=100%", 2);

print &ui_table_row($text{'edit_name'}, &ui_textbox("name", $c->{'name'}, 40));
print &ui_table_row($text{'edit_domains'},
	&ui_textarea("domains", join("\n", &ac_domains($c)), 4, 50) .
	"<br><small>$text{'edit_domains_desc'}</small>");

# --- Challenge ----------------------------------------------------------
my $is_dns = ($c->{'challenge'} || '') eq 'dns';
print &ui_table_row($text{'edit_challenge'},
	&ui_radio("challenge", $is_dns ? 'dns' : 'http',
		  [ [ 'http', $text{'edit_challenge_http'}, "onclick='ac_toggle()'" ],
		    [ 'dns', $text{'edit_challenge_dns'}, "onclick='ac_toggle()'" ] ]));

my $mode = $c->{'http_mode'} || 'nginx';
print &ui_table_row($text{'edit_http_mode'},
	&ui_radio_table("http_mode", $mode, [
		[ 'nginx', $text{'http_mode_nginx'} ],
		[ 'standalone', $text{'http_mode_standalone'} ],
		[ 'webroot', $text{'http_mode_webroot'},
		  &ui_textbox("webroot_path", $c->{'webroot_path'}, 40) ],
		]), undef, undef, [ "id='row_http'" ]);

# Credential profile, or the certificate's own provider and credentials
my @profiles = &ac_list_profiles();
my $prof = $in{'new'} ? (@profiles ? $profiles[0]->{'id'} : '') : ($c->{'profile'} || '');
print &ui_table_row($text{'edit_profile'},
	&ui_select("profile", $prof,
		   [ (map { [ $_->{'id'}, &html_escape($_->{'name'}) . " (" .
				&html_escape(&ac_dns_label($_->{'dns'})) . ")" ] } @profiles),
		     [ '', $text{'edit_profile_own'} ] ], 1, 0, 0, 0,
		   "onchange='ac_toggle()' id='profile_select'") .
	" <a href='profiles.cgi'>$text{'edit_profiles_link'}</a>",
	undef, [ "id='row_profile'" ]);
my ($dnshtml, $credhtml) = &ac_dns_inputs($c->{'profile'} ? '' : $c->{'dns'}, $c->{'profile'} ? {} : $cred);
print &ui_table_row($text{'edit_dns'}, $dnshtml, undef, [ "id='row_dns'" ]);
print &ui_table_row($text{'edit_cred'}, $credhtml .
	(!$in{'new'} && !$c->{'profile'} && ($c->{'challenge'} || '') eq 'dns'
	 ? "<br><a href='make_profile.cgi?id=" . &urlize($c->{'id'}) . "'>$text{'mkprof_title'}</a>" : ""),
	undef, [ "id='row_cred'" ]);
print &ui_table_row($text{'edit_dnssleep'},
	&ui_opt_textbox("dnssleep", $c->{'dnssleep'}, 5, $text{'edit_dnssleep_auto'}) .
	" $text{'edit_seconds'}", undef, [ "id='row_sleep'" ]);

# --- Key and use --------------------------------------------------------
print &ui_table_row($text{'edit_keylength'},
	&ui_select("keylength", $c->{'keylength'} || 'ec-256',
		   [ [ 'ec-256', 'ECDSA P-256' ], [ 'ec-384', 'ECDSA P-384' ],
		     [ '2048', 'RSA 2048' ], [ '3072', 'RSA 3072' ], [ '4096', 'RSA 4096' ] ]));
print &ui_table_row($text{'edit_staging'},
	&ui_yesno_radio("staging", $c->{'staging'} ? 1 : 0) . "<br><small>$text{'edit_staging_desc'}</small>");
print &ui_table_row($text{'edit_webmin'},
	&ui_yesno_radio("webmin", $c->{'webmin'} ? 1 : 0) . "<br><small>$text{'edit_webmin_desc'}</small>");
if (&ac_samba_present(\%config)) {
	print &ui_table_row($text{'edit_samba'},
		&ui_yesno_radio("samba", $c->{'samba'} ? 1 : 0) . "<br><small>" .
		&text('edit_samba_desc', "<tt>" . &html_escape(&ac_samba_conf(\%config)) . "</tt>") . "</small>");
	}
print &ui_table_row($text{'edit_nginx'},
	&ui_yesno_radio("nginx", $c->{'nginx'} ? 1 : 0) . "<br><small>" .
	&text('edit_nginx_desc', "<tt>" . &html_escape(&ac_webmin_upstream()) . "</tt>") .
	(&ac_nginx_bin() ? "" : " " . $text{'edit_nginx_install'}) . "</small>");
print &ui_table_row($text{'edit_reload_cmd'},
	&ui_textbox("reload_cmd", $c->{'reload_cmd'}, 60) . "<br><small>$text{'edit_reload_cmd_desc'}</small>");

if (!$in{'new'}) {
	my $p = &ac_cert_paths(\%config, $c);
	print &ui_table_row($text{'edit_files'},
		join("<br>", map { "<tt>" . &html_escape($p->{$_}) . "</tt>" }
			     ('key', 'cert', 'chain', 'fullchain')));
	}
print &ui_table_end();

my @buttons = ([ "save", $text{'edit_save'} ], [ "issue", $text{'edit_save_issue'} ]);
push(@buttons, [ "delete", $text{'edit_delete'} ]) if (!$in{'new'});
print &ui_form_end(\@buttons);

print &ac_dns_script();
print <<'EOF2';
<script type="text/javascript">
function ac_val(name) {
	var r = document.getElementsByName(name);
	for (var i = 0; i < r.length; i++) { if (r[i].checked) { return r[i].value; } }
	return '';
	}
function ac_show(id, on) {
	var e = document.getElementById(id);
	if (e) { e.style.display = on ? '' : 'none'; }
	}
function ac_row(id, on) {
	var e = document.getElementById(id);
	if (!e) { return; }
	while (e && e.tagName != 'TR') { e = e.parentNode; }
	if (e) { e.style.display = on ? '' : 'none'; }
	}
function ac_toggle() {
	var dns = ac_val('challenge') == 'dns';
	ac_row('row_http', !dns);
	var ps = document.getElementById('profile_select');
	var own = !ps || ps.value == '';
	ac_row('row_profile', dns);
	ac_row('row_dns', dns && own);
	ac_row('row_cred', dns && own);
	ac_row('row_sleep', dns);
	ac_dns_toggle();
	}
ac_toggle();
</script>
EOF2

&ui_print_footer("index.cgi", $text{'index_return'});
