#!/usr/bin/perl
# Manual comparison: fetch both sides, show diff with checkboxes
require './udm-ad-dns-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'compare_title'}, "");

my ($diff, $err, $skipped) = &compute_diff(\%config);
if ($err) {
	print "<p><b>", $text{'compare_err'}, "</b></p>\n";
	print "<pre>", &html_escape($err), "</pre>\n";
	&ui_print_footer("index.cgi?view=manual", $text{'index_return'});
	exit;
	}

if (@$skipped) {
	print "<p>", &text('skipped_foreign', &html_escape($config{'ad_zone'}),
			   &html_escape(join(', ', @$skipped))), "</p>\n";
	}

if (!@$diff) {
	print "<p>", $text{'no_diff'}, "</p>\n";
	&ui_print_footer("index.cgi?view=manual", $text{'index_return'});
	exit;
	}

print "<p>", &text('diff_count', scalar(@$diff)), "</p>\n";

print &ui_form_start("apply.cgi", "post");
print &ui_links_row([ &select_all_link("sel", 0), &select_invert_link("sel", 0) ]);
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
		// keep bulk select-all / select-invert from acting on hidden (filtered-out) rows
		var cbs = rows[i].querySelectorAll('input[type=checkbox]');
		for (var j = 0; j < cbs.length; j++) {
			cbs[j].disabled = !show;
			if (!show) { cbs[j].checked = false; }
			}
		}
	}
</script>
WM_FILTER_JS
print "<p><input type=\"text\" size=40 onkeyup=\"wm_filter_rows(this, null)\" placeholder=\"" . &html_escape($text{'search'}) . "\"></p>\n";
print &ui_columns_start([ "", $text{'col_udm_key'}, $text{'col_name'}, $text{'col_type'},
			   $text{'col_udm_value'}, $text{'col_status'}, $text{'col_ad_value'} ], 100);

foreach my $d (@$diff) {
	my $selval = join("\x01", &html_escape($d->{'name'}), &html_escape($d->{'type'}),
			   &html_escape($d->{'value'}), &html_escape($d->{'replace'}), &html_escape($d->{'status'}));
	my $status = $d->{'status'} eq 'missing' ?
		"<span style='color:#c00'>" . $text{'status_missing'} . "</span>" :
		"<span style='color:#c60'>" . $text{'status_differs'} . "</span>";
	print &ui_checked_columns_row(
		[ &html_escape($d->{'udm_key'}), &html_escape($d->{'name'} eq '' ? '@' : $d->{'name'}),
		  &html_escape($d->{'type'}), &html_escape($d->{'value'}), $status, &html_escape($d->{'existing'}) ],
		undef, "sel", $selval, 1);
	}
print &ui_columns_end();
print "<p><i>", $text{'apply_hint'}, "</i></p>\n";
print "<input type=submit value='", $text{'apply_selected'}, "'>\n";
print &ui_form_end();

&ui_print_footer("index.cgi?view=manual", $text{'index_return'});
