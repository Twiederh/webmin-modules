#!/usr/bin/perl
# Test both sides independently and show raw output for troubleshooting
require './udm-ad-dns-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'test_title'}, "");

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

print "<h3>", $text{'test_udm'}, "</h3>\n";
my ($udm_records, $uerr, $uraw) = &udm_fetch_dns(\%config);
if ($uerr) {
	print "<p><b>", $text{'test_fail'}, "</b></p><pre>", &html_escape($uerr), "</pre>\n";
	}
else {
	print "<p><b>", $text{'test_ok'}, "</b> (", &text('records_found', scalar(@$udm_records)), ")</p>\n";
	print "<div id=\"udm_list\">\n";
	print "<p><input type=\"text\" size=40 onkeyup=\"wm_filter_rows(this, 'udm_list')\" placeholder=\"" . &html_escape($text{'search'}) . "\"></p>\n";
	print &ui_columns_start([ $text{'col_udm_key'}, $text{'col_type'}, $text{'col_udm_value'} ], 100);
	foreach my $r (@$udm_records) {
		print &ui_columns_row([
			&html_escape($r->{'key'}), &html_escape($r->{'type'}), &html_escape($r->{'value'}),
			]);
		}
	print &ui_columns_end();
	print "</div>\n";
	print "<p><a href='#' onclick=\"document.getElementById('udmraw').style.display='';return false;\">",
	      $text{'show_raw'}, "</a></p>\n";
	print "<pre id=udmraw style='display:none'>", &html_escape($uraw), "</pre>\n";
	}

print "<h3>", $text{'test_ad'}, "</h3>\n";
my ($ad_records, $aerr, $araw) = &ad_list_records(\%config);
if ($aerr) {
	print "<p><b>", $text{'test_fail'}, "</b></p><pre>", &html_escape($aerr), "</pre>\n";
	}
else {
	print "<p><b>", $text{'test_ok'}, "</b> (", &text('records_found', scalar(@$ad_records)), ")</p>\n";
	print "<div id=\"ad_list\">\n";
	print "<p><input type=\"text\" size=40 onkeyup=\"wm_filter_rows(this, 'ad_list')\" placeholder=\"" . &html_escape($text{'search'}) . "\"></p>\n";
	print &ui_columns_start([ $text{'col_name'}, $text{'col_type'}, $text{'col_ad_value'} ], 100);
	foreach my $r (@$ad_records) {
		print &ui_columns_row([
			&html_escape($r->{'name'} eq '' ? '@' : $r->{'name'}), &html_escape($r->{'type'}), &html_escape($r->{'data'}),
			]);
		}
	print &ui_columns_end();
	print "</div>\n";
	print "<p><a href='#' onclick=\"document.getElementById('adraw').style.display='';return false;\">",
	      $text{'show_raw'}, "</a></p>\n";
	print "<pre id=adraw style='display:none'>", &html_escape($araw), "</pre>\n";
	}

&ui_print_footer("index.cgi", $text{'index_return'});
