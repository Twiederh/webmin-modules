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

# Provider and its credentials; the fields of all providers are in the
# page, ac_toggle() shows those of the selected one.
my $sel = $c->{'dns'} || 'dns_kas';
my $known = &ac_dns_provider($sel) ? 1 : 0;
my @opts = map { [ $_->[0], $_->[1] ] } @AC_DNS;
push(@opts, [ 'other', $text{'edit_dns_other'} ]);
my $html = &ui_select("dns", $known ? $sel : 'other', \@opts, 1, 0, 0, 0,
		      "onchange='ac_toggle()' id='dns_select'");
$html .= " <span id='dns_hook_other'>" . $text{'edit_dns_hook'} . " " .
	 &ui_textbox("dns_other", $known ? '' : $sel, 20) . "</span>";
print &ui_table_row($text{'edit_dns'}, $html, undef, [ "id='row_dns'" ]);

my $credhtml = '';
foreach my $p (@AC_DNS) {
	$credhtml .= "<table class='ac_cred' id='cred_$p->[0]' style='display:none'>";
	foreach my $f (@{$p->[2]}) {
		my ($var, $secret) = @$f;
		my $val = $sel eq $p->[0] ? $cred->{$var} : '';
		my $field = $secret
			? &ui_password("cred_$p->[0]_$var", '', 40, 0, undef,
				       defined($val) && $val ne '' ? "placeholder='$text{'edit_stored'}'" : "")
			: &ui_textbox("cred_$p->[0]_$var", $val, 40);
		$credhtml .= "<tr><td><tt>$var</tt></td><td>$field</td></tr>";
		}
	$credhtml .= "</table>";
	}
my @othervars = $known ? () : sort keys %$cred;
$credhtml .= "<div id='cred_other' style='display:none'>" .
	&ui_textarea("cred_other", "", 4, 50) . "<br><small>$text{'edit_cred_other_desc'}" .
	(@othervars ? " " . &text('edit_cred_other_stored', "<tt>" . join(" ", @othervars) . "</tt>") : "") .
	"</small></div>";
$credhtml .= "<small>$text{'edit_cred_desc'}</small>";
print &ui_table_row($text{'edit_cred'}, $credhtml, undef, [ "id='row_cred'" ]);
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
	ac_row('row_dns', dns);
	ac_row('row_cred', dns);
	ac_row('row_sleep', dns);
	var sel = document.getElementById('dns_select');
	var p = sel ? sel.value : '';
	var t = document.getElementsByClassName('ac_cred');
	for (var i = 0; i < t.length; i++) { t[i].style.display = t[i].id == 'cred_' + p ? '' : 'none'; }
	ac_show('cred_other', p == 'other');
	ac_show('dns_hook_other', p == 'other');
	}
ac_toggle();
</script>
EOF2

&ui_print_footer("index.cgi", $text{'index_return'});
