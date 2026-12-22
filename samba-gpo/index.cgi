#!/usr/bin/perl
# List the group policy objects of the domain
require './samba-gpo-lib.pl';
&ReadParse();

&ui_print_header(undef, $text{'index_title'}, "");

print "<p><a href='configure.cgi'>", $text{'config'}, "</a></p><hr>\n";

print "<p><a href='gpo_form.cgi'>", $text{'new_gpo'}, "</a></p>\n";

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

my ($rv, $out, $gpos) = &list_gpos();
if ($rv) {
	print "<p><b>", $text{'list_failed'}, "</b></p>\n";
	print "<pre>", &html_escape($out), "</pre>\n";
	}
elsif (!@$gpos) {
	print "<p>", $text{'gpo_none'}, "</p>\n";
	}
else {
	print "<p><input type=\"text\" size=40 onkeyup=\"wm_filter_rows(this, null)\" placeholder=\"", $text{'filter'}, "\"></p>\n";
	print &ui_columns_start([ $text{'col_name'}, $text{'col_guid'}, $text{'col_version'}, $text{'col_flags'} ], 100);
	foreach my $g (@$gpos) {
		my $name = $g->{'display name'} ne '' ? $g->{'display name'} : $g->{'guid'};
		print &ui_columns_row([
			"<a href='gpo_view.cgi?guid=" . &urlize($g->{'guid'}) . "'>" . &html_escape($name) . "</a>",
			&html_escape($g->{'guid'}),
			&html_escape($g->{'version'}),
			&html_escape($g->{'flags'}),
			]);
		}
	print &ui_columns_end();
	}

&ui_print_footer("/", $text{'return_webmin'});
