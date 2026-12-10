#!/usr/bin/perl
# index.cgi -- status and list of certificates
require './acme-cert-lib.pl';
our (%text, %config, %in);
&ReadParse();

&ui_print_header(undef, $text{'index_title'}, "", undef, 1, 1);
&ac_nav('index');

my @certs = &ac_list_certs();

# --- Status -----------------------------------------------------------
print &ui_table_start($text{'index_status'}, "width=100%", 2);
my $ver = &ac_acme_version(\%config);
my $acme = $ver ? &ac_ok(&html_escape($ver)) . " <tt>" . &html_escape(&ac_acme_bin(\%config)) . "</tt>"
		: &ac_bad($text{'index_noacme'}) .
		  " &nbsp; <a href='install.cgi?what=acme'>$text{'index_install_acme'}</a>";
print &ui_table_row($text{'index_acme'}, $acme);
print &ui_table_row($text{'index_email'}, $config{'email'} ? &html_escape($config{'email'})
	: $text{'index_noemail'} . " (<a href='settings.cgi'>$text{'nav_settings'}</a>)");
my $ng = !&ac_nginx_bin() ? ($text{'index_nginx_none'} .
		(&ac_nginx_needed(\%config) ? " " . &ac_bad($text{'index_nginx_needed'}) : ""))
	: &ac_nginx_active() ? &ac_ok($text{'index_nginx_active'})
	: &ac_warn_html($text{'index_nginx_inactive'});
print &ui_table_row($text{'index_nginx'}, $ng);
my %m;
&get_miniserv_config(\%m);
my $wc = &ac_webmin_cert();
my $wtxt = $wc ? &text('index_webmin_uses', &html_escape($wc->{'name'} || $wc->{'id'}))
	       : &text('index_webmin_other', "<tt>" . &html_escape($m{'keyfile'} || '-') . "</tt>");
print &ui_table_row($text{'index_webmin'}, $wtxt);
my $port = $m{'port'} || 10000;
if (&ac_samba_present(\%config)) {
	my $sc = &ac_samba_cert();
	my $tls = &ac_samba_get_tls(\%config);
	my $kf = $tls->{'tlskeyfile'} || '';
	print &ui_table_row($text{'index_samba'}, $sc
		? &text('index_webmin_uses', &html_escape($sc->{'name'} || $sc->{'id'}))
		: $kf ne '' ? &text('index_webmin_other', "<tt>" . &html_escape($kf) . "</tt>") .
		  (-e $kf ? "" : " " . &ac_bad($text{'index_samba_missing'}))
		: $text{'index_samba_none'});
	}
print &ui_table_row($text{'index_bind'}, &ac_webmin_local_only()
	? &text('index_bind_local', $port) : &text('index_bind_all', $port));
print &ui_table_row($text{'index_cron'}, $config{'cron'} && -e &ac_cron_file()
	? &text('index_cron_on', sprintf("%02d:%02d", $config{'cron_hour'} || 3,
					  defined($config{'cron_min'}) ? $config{'cron_min'} : 17))
	: &ac_warn_html($text{'index_cron_off'}));
print &ui_table_end();

my @pkgs = &ac_needed_packages();
if (@pkgs) {
	print "<p>", &ac_bad(&text('index_missing', "<tt>" . join(" ", @pkgs) . "</tt>")), "</p>\n";
	if (&ac_can_install_packages()) {
		print &ui_form_start("install.cgi", "post"), &ui_hidden("what", "packages"),
		      &ui_form_end([ [ "go", $text{'index_install_pkgs'} ] ]);
		}
	}

# --- Warnings -----------------------------------------------------------
foreach my $cf (&ac_nginx_conflicts(\%config)) {
	print "<p>", &ac_warn_html(&text('index_conflict', "<tt>" . &html_escape($cf->[1]) . "</tt>",
					 "<tt>" . &html_escape($cf->[0]) . "</tt>")), "</p>\n";
	}
my @cb = &ac_certbot_certs();
if (@cb || &ac_certbot_bin()) {
	print "<p>", &text('index_certbot', scalar(@cb), "certbot.cgi"), "</p>\n";
	}

# --- Certificates -------------------------------------------------------
print &ui_subheading($text{'index_certs'});
print "<p><a href='edit.cgi?new=1'>$text{'index_new'}</a></p>\n";
if (!@certs) {
	print "<p>$text{'index_none'}</p>\n";
	}
else {
	if (@certs > 5) {
		print <<'WM_FILTER_JS';
<script type="text/javascript">
function wm_filter_rows(input, scopeId) {
	var filter = input.value.toLowerCase();
	var scope = scopeId ? document.getElementById(scopeId) : document;
	if (!scope) { return; }
	var rows = scope.querySelectorAll('tr.ui_columns_row, tr.ui_checked_columns');
	for (var i = 0; i < rows.length; i++) {
		var show = filter === '' || rows[i].textContent.toLowerCase().indexOf(filter) > -1;
		rows[i].style.display = show ? '' : 'none';
		}
	}
</script>
WM_FILTER_JS
		print "<p><input type=\"text\" size=40 onkeyup=\"wm_filter_rows(this, null)\" ",
		      "placeholder=\"$text{'index_search'}\"></p>\n";
		}
	print &ui_columns_start([ $text{'index_name'}, $text{'index_domains'}, $text{'index_challenge'},
				  $text{'index_valid'}, $text{'index_use'}, $text{'index_state'},
				  $text{'index_actions'} ], 100);
	foreach my $c (@certs) {
		my $p = &ac_cert_paths(\%config, $c);
		my $i = &ac_cert_info($p->{'cert'});
		my $days = &ac_days_left($i);
		my $valid = !$i ? "-" :
			&ac_date($i->{'notafter'}) . " " .
			($days < 0 ? &ac_bad(&text('index_expired', -$days))
			 : $days < 14 ? &ac_warn_html(&text('index_days', $days)) : &text('index_days', $days));
		$valid .= "<br><small>" . &html_escape($i->{'issuer_cn'} || '') . "</small>" if ($i);
		my @use;
		push(@use, $text{'index_use_webmin'}) if ($c->{'webmin'});
		push(@use, $text{'index_use_nginx'}) if ($c->{'nginx'});
		push(@use, $text{'index_use_samba'}) if ($c->{'samba'});
		push(@use, $text{'index_use_cmd'}) if ($c->{'reload_cmd'});
		my $state = !$c->{'issued_key'} ? &ac_warn_html($text{'index_state_new'})
			: &ac_needs_issue($c) ? &ac_warn_html($text{'index_state_changed'})
			: ($c->{'last_status'} || '') eq 'error' ? &ac_bad($text{'index_state_error'})
			: &ac_ok($text{'index_state_ok'});
		$state .= " <small>($text{'index_staging'})</small>" if ($c->{'staging'});
		$state .= "<br><small>" . &ac_datetime($c->{'last_run'}) . "</small>" if ($c->{'last_run'});
		my $act = !$c->{'issued_key'} || &ac_needs_issue($c)
			? "<a href='issue.cgi?id=" . &urlize($c->{'id'}) . "'>$text{'index_issue'}</a>"
			: "<a href='issue.cgi?id=" . &urlize($c->{'id'}) . "&force=1'>$text{'index_renew'}</a>";
		$act .= " | <a href='edit.cgi?id=" . &urlize($c->{'id'}) . "'>$text{'index_edit'}</a>";
		print &ui_columns_row([
			"<a href='edit.cgi?id=" . &urlize($c->{'id'}) . "'>" .
				&html_escape($c->{'name'} || $c->{'id'}) . "</a>",
			join("<br>", map { &html_escape($_) } &ac_domains($c)),
			&ac_challenge_text($c),
			$valid,
			join(", ", @use) || "-",
			$state,
			$act,
			]);
		}
	print &ui_columns_end();
	}

&ui_print_footer("/", $text{'index'});
