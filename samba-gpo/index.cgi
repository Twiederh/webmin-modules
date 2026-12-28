#!/usr/bin/perl
# Group Policy Management view: the domain as a tree on the left (the GPO
# collection, the OUs and the GPOs linked to each of them), the details of
# the selected item on the right.
require './samba-gpo-lib.pl';
&ReadParse();

# GUID without braces and in upper case, for comparing links and GPOs
sub nguid { my $g = uc($_[0]); $g =~ s/[{}]//g; return $g; }

sub find_node
{
my ($n, $dn) = @_;
return $n if ($n->{'dn'} eq $dn);
foreach my $k (@{$n->{'kids'}}) {
	my $r = &find_node($k, $dn);
	return $r if ($r);
	}
return undef;
}

sub render_node
{
my ($n, $sel_dn, $sel_gpo, $gname) = @_;
my $icon = $n->{'root'} ? "&#127760;" : "&#128193;";
my $bold = (!$sel_gpo && $n->{'dn'} eq $sel_dn) ? "font-weight:bold;" : "";
print "<li><a style='$bold' href='index.cgi?dn=", &urlize($n->{'dn'}), "'>",
      "$icon ", &html_escape($n->{'label'}), "</a>\n";
print "<ul style='list-style:none;padding-left:16px'>\n";
if ($n->{'root'}) {
	print "<li><a href='index.cgi?view=gpos'>&#9881; ", $text{'tree_gpos'}, "</a></li>\n";
	}
if ($n->{'linkerr'}) {
	print "<li><i>", $text{'err_links'}, "</i></li>\n";
	}
foreach my $l (@{$n->{'links'}}) {
	my $key = &nguid($l->{'guid'});
	my $name = $l->{'name'} ne '' ? $l->{'name'} : ($gname->{$key} || $l->{'guid'});
	my $tag = $l->{'enforced'} ? "&#128274; " : "&#128196; ";
	my $note = $l->{'disabled'} ? " <i>(" . $text{'link_disabled'} . ")</i>" : "";
	my $bold2 = ($sel_gpo && &nguid($sel_gpo) eq $key) ? "font-weight:bold;" : "";
	print "<li><a style='$bold2' href='index.cgi?gpo=", &urlize($l->{'guid'}), "'>$tag",
	      &html_escape($name), "</a>$note</li>\n";
	}
foreach my $k (@{$n->{'kids'}}) {
	&render_node($k, $sel_dn, $sel_gpo, $gname);
	}
print "</ul></li>\n";
}

&ui_print_header(undef, $text{'index_title'}, "");

print "<p><a href='gpo_form.cgi'>", $text{'new_gpo'}, "</a> &nbsp;|&nbsp; ",
      "<a href='index.cgi?view=gpos'>", $text{'view_all'}, "</a> &nbsp;|&nbsp; ",
      "<a href='configure.cgi'>", $text{'config'}, "</a></p><hr>\n";

my ($rv, $out, $gpos) = &list_gpos();
if ($rv) {
	print "<p><b>", $text{'list_failed'}, "</b></p>\n";
	print "<pre>", &html_escape($out), "</pre>\n";
	&ui_print_footer("/", $text{'return_webmin'});
	exit;
	}

my %gname;
foreach my $g (@$gpos) {
	my $k = &nguid($g->{'guid'});
	$gname{$k} = $g->{'display name'};
	}

# --- Full list of all GPOs -------------------------------------------------
if (($in{'view'} || '') eq 'gpos') {
	print <<'WM_FILTER_JS';
<script type="text/javascript">
function wm_filter_rows(input, scopeId) {
	var filter = input.value.toLowerCase();
	var rows = document.querySelectorAll('tr.ui_columns_row, tr.ui_checked_columns');
	for (var i = 0; i < rows.length; i++) {
		rows[i].style.display = (filter === '' || rows[i].textContent.toLowerCase().indexOf(filter) > -1) ? '' : 'none';
		}
	}
</script>
WM_FILTER_JS
	print "<p><input type=\"text\" size=40 onkeyup=\"wm_filter_rows(this, null)\" placeholder=\"", $text{'filter'}, "\"></p>\n";
	print &ui_columns_start([ $text{'col_name'}, $text{'col_guid'}, $text{'col_version'}, $text{'col_flags'} ], 100);
	foreach my $g (@$gpos) {
		my $name = $g->{'display name'} ne '' ? $g->{'display name'} : $g->{'guid'};
		print &ui_columns_row([
			"<a href='gpo_view.cgi?guid=" . &urlize($g->{'guid'}) . "'>" . &html_escape($name) . "</a>",
			&html_escape($g->{'guid'}), &html_escape($g->{'version'}), &html_escape($g->{'flags'}),
			]);
		}
	print &ui_columns_end();
	&ui_print_footer("index.cgi", $text{'index_return'});
	exit;
	}

my ($ous, $ouout) = &list_ous();
my $domain = &domain_dn_of($gpos);
if (!$ous || !$domain) {
	print "<p><b>", $text{'err_tree'}, "</b></p>\n";
	print "<pre>", &html_escape($ouout), "</pre>\n";
	&ui_print_footer("/", $text{'return_webmin'});
	exit;
	}

my $tree = &build_tree($domain, $ous);
&load_links($tree);

my $sel_gpo = $in{'gpo'};
my $sel_dn = (defined($in{'dn'}) && $in{'dn'} ne '') ? $in{'dn'} : $domain;

print "<table width=100% cellpadding=0 cellspacing=0><tr>\n";
print "<td valign=top width=32% style='border-right:1px solid #ccc;padding-right:8px'>\n";
print "<ul style='list-style:none;padding-left:0'>\n";
&render_node($tree, $sel_dn, $sel_gpo, \%gname);
print "</ul></td>\n";
print "<td valign=top style='padding-left:12px'>\n";

if ($sel_gpo) {
	# --- A GPO: its name, version and containers -----------------------
	if (!&valid_guid($sel_gpo)) {
		print "<p><b>", $text{'err_badguid'}, "</b></p>\n";
		}
	else {
		my ($g) = grep { &nguid($_->{'guid'}) eq &nguid($sel_gpo) } @$gpos;
		print "<h3>", &html_escape($g ? $g->{'display name'} : $sel_gpo), "</h3>\n";
		print "<p>", $text{'col_guid'}, ": ", &html_escape($sel_gpo), "<br>",
		      $text{'col_version'}, ": ", &html_escape($g ? $g->{'version'} : ''), "</p>\n";
		my ($crv, $cout, @dns) = &containers_of($sel_gpo);
		print "<h4>", $text{'gpo_containers'}, "</h4>\n";
		if ($crv) {
			print "<pre>", &html_escape($cout), "</pre>\n";
			}
		elsif (!@dns) {
			print "<p>", $text{'no_containers'}, "</p>\n";
			}
		else {
			print "<ul>\n";
			foreach my $d (@dns) {
				print "<li><a href='index.cgi?dn=", &urlize($d), "'>", &html_escape($d), "</a></li>\n";
				}
			print "</ul>\n";
			}
		my ($srv, $sout) = &show_gpo($sel_gpo);
		print "<h4>", $text{'gpo_details'}, "</h4>\n";
		print "<pre>", &html_escape($sout ne '' ? $sout : $text{'no_output'}), "</pre>\n";
		print "<p><a href='delete_gpo.cgi?guid=", &urlize($sel_gpo), "'>", $text{'delete'}, "</a></p>\n";
		# --- Registry values of the GPO (Registry.pol) -------------------
		print "<h4>", $text{'pol_title'}, "</h4>\n";
		my ($prv, $pout, $pols) = &read_registry_policies($sel_gpo);
		if ($prv) {
			print "<p><b>", $text{'pol_read_failed'}, "</b></p>\n";
			print "<pre>", &html_escape($pout), "</pre>\n";
			}
		elsif (!@$pols) {
			print "<p>", $text{'pol_none'}, "</p>\n";
			}
		else {
			print &ui_columns_start([ $text{'pol_class'}, $text{'pol_keyname'}, $text{'pol_valuename'},
				$text{'pol_type'}, $text{'pol_data'}, $text{'col_action'} ], 100);
			foreach my $e (@$pols) {
				my $d = ref($e->{'data'}) eq 'ARRAY' ? join(', ', @{$e->{'data'}}) : $e->{'data'};
				print &ui_columns_row([
					&html_escape($e->{'class'}), &html_escape($e->{'keyname'}), &html_escape($e->{'valuename'}),
					&html_escape($e->{'type'}), &html_escape($d),
					"<a href='delete_policy.cgi?guid=" . &urlize($sel_gpo) .
					"&class=" . &urlize($e->{'class'}) . "&keyname=" . &urlize($e->{'keyname'}) .
					"&valuename=" . &urlize($e->{'valuename'}) . "'>" . $text{'unlink_short'} . "</a>",
					]);
				}
			print &ui_columns_end();
			}

		# Preset: which servers Edge and Chrome may use for Windows sign-in
		print &ui_form_start("save_policy.cgi", "post");
		print &ui_hidden("guid", $sel_gpo), &ui_hidden("mode", "preset");
		print &ui_table_start($text{'pol_preset_title'}, "width=100%", 2);
		print &ui_table_row($text{'pol_preset_s1'}, &ui_textbox("servers1", "", 50));
		print &ui_table_row($text{'pol_preset_s2'}, &ui_textbox("servers2", "", 50));
		print &ui_table_row($text{'pol_preset_more'}, &ui_textbox("servers_more", "", 70) .
			" <i>" . $text{'pol_preset_hint'} . "</i>");
		print &ui_table_end();
		print &ui_form_end([ [ "preset", $text{'pol_preset_btn'} ] ]);

		# Any single value
		print &ui_form_start("save_policy.cgi", "post");
		print &ui_hidden("guid", $sel_gpo), &ui_hidden("mode", "single");
		print &ui_table_start($text{'pol_add_title'}, "width=100%", 2);
		print &ui_table_row($text{'pol_class'}, &ui_select("class", "MACHINE", [
			[ "MACHINE", $text{'pol_class_machine'} ], [ "USER", $text{'pol_class_user'} ], [ "BOTH", $text{'pol_class_both'} ] ]));
		print &ui_table_row($text{'pol_keyname'}, &ui_textbox("keyname", "", 70));
		print &ui_table_row($text{'pol_valuename'}, &ui_textbox("valuename", "", 40));
		print &ui_table_row($text{'pol_type'}, &ui_select("type", "REG_SZ", [
			[ "REG_SZ", "REG_SZ" ], [ "REG_EXPAND_SZ", "REG_EXPAND_SZ" ], [ "REG_DWORD", "REG_DWORD" ] ]));
		print &ui_table_row($text{'pol_data'}, &ui_textbox("data", "", 70));
		print &ui_table_end();
		print &ui_form_end([ [ "single", $text{'pol_add_btn'} ] ]);
		}
	}
else {
	# --- A container (domain or OU): its links and a form to add one ----
	if (!&valid_dn($sel_dn)) {
		print "<p><b>", $text{'err_baddn'}, "</b></p>\n";
		}
	else {
		my $node = &find_node($tree, $sel_dn);
		my @links;
		if ($node) {
			@links = @{$node->{'links'}};
			}
		else {
			my ($lrv, $lout, @l) = &links_of($sel_dn);
			@links = @l;
			}
		my $label = $node ? $node->{'label'} : $sel_dn;
		print "<h3>", &html_escape($label), "</h3>\n";
		print "<p><i>", &html_escape($sel_dn), "</i></p>\n";

		print &ui_columns_start([ $text{'col_name'}, $text{'col_enforced'}, $text{'col_disabled'}, $text{'col_action'} ], 100);
		foreach my $l (@links) {
			my $key = &nguid($l->{'guid'});
			my $name = $l->{'name'} ne '' ? $l->{'name'} : ($gname{$key} || $l->{'guid'});
			print &ui_columns_row([
				"<a href='index.cgi?gpo=" . &urlize($l->{'guid'}) . "'>" . &html_escape($name) . "</a>",
				$l->{'enforced'} ? $text{'yes'} : $text{'no'},
				$l->{'disabled'} ? $text{'yes'} : $text{'no'},
				"<a href='unlink.cgi?guid=" . &urlize($l->{'guid'}) . "&container=" . &urlize($sel_dn) . "'>" . $text{'unlink_short'} . "</a>",
				]);
			}
		print &ui_columns_end();
		print "<p>", $text{'pane_nolinks'}, "</p>\n" if (!@links);

		print &ui_form_start("save_link.cgi", "post");
		print &ui_hidden("container", $sel_dn);
		print &ui_table_start($text{'link_title'}, "width=100%", 2);
		print &ui_table_row($text{'link_pick'},
			&ui_select("guid", undef, [ map { [ $_->{'guid'}, $_->{'display name'} ne '' ? $_->{'display name'} : $_->{'guid'} ] }
				sort { lc($a->{'display name'}) cmp lc($b->{'display name'}) } @$gpos ]));
		print &ui_table_row($text{'link_options'},
			&ui_checkbox("enforced", 1, $text{'link_enforced'}, 0) . " " .
			&ui_checkbox("disabled", 1, $text{'link_disabled'}, 0));
		print &ui_table_end();
		print &ui_form_end([ [ "add", $text{'link_add'} ] ]);
		}
	}

print "</td></tr></table>\n";

&ui_print_footer("/", $text{'return_webmin'});
