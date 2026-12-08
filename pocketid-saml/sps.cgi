#!/usr/bin/perl
# Relying party trusts (SAML service providers)
require './pocketid-saml-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'sps_title'}, "");
&ps_nav('sps');

my $list = &sp_list();
print "<p><a href='sp_edit.cgi?new=1'>", $text{'sps_add'}, "</a></p>\n";
if (@$list) {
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
	print "<p><input type=\"text\" size=40 onkeyup=\"wm_filter_rows(this, null)\" placeholder=\"", $text{'search'}, "\"></p>\n";
	my @rows;
	foreach my $sp (@$list) {
		my $test = &sc_base_url() && $sp->{'enabled'}
			? &ui_link(&sc_idp_init_url($sp), $text{'sps_test'}, undef, "target=_blank") : "";
		push(@rows, [
			&ui_link("sp_edit.cgi?id=" . &urlize($sp->{'id'}), &html_escape($sp->{'name'})),
			"<tt>" . &html_escape($sp->{'entity_id'}) . "</tt>",
			scalar(@{$sp->{'acs'} || []}),
			$text{"nameid_" . ($sp->{'nameid_format'} || 'transient')},
			$sp->{'enabled'} ? $text{'yes'} : &ps_bad($text{'no'}),
			$test ]);
		}
	print &ui_columns_table([ $text{'sp_name'}, $text{'sp_entity'}, $text{'sps_acs_count'},
				  $text{'sp_nameid'}, $text{'sp_enabled'}, "" ],
				"100%", \@rows);
	}
else {
	print "<p>", $text{'sps_none'}, "</p>\n";
	}

print "<h3>", $text{'sps_import'}, "</h3>\n";
print "<p>", $text{'sps_import_hint'}, "</p>\n";
print &ui_form_start("sp_import.cgi", "form-data");
print &ui_table_start(undef, "width=100%", 2);
print &ui_table_row($text{'sps_import_file'}, &ui_upload("file", 40));
print &ui_table_row($text{'sps_import_paste'}, &ui_textarea("xml", "", 8, 80));
print &ui_table_end();
print &ui_form_end([ [ "import", $text{'sps_import_btn'} ] ]);

&ui_print_footer("index.cgi", $text{'index_return'});
