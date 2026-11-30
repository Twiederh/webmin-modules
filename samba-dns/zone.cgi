#!/usr/bin/perl
# List all records inside one DNS zone
require './samba-dns-lib.pl';
&ReadParse();
my $zone = $in{'zone'};
&error($text{'noZone'}) if ($zone eq '');
&ui_print_header(&html_escape($zone), $text{'zone_title'}, "");

print "<p><a href='record_form.cgi?zone=", &urlize($zone), "'>", $text{'new_record'}, "</a></p>\n";

my ($rv, $out) = &list_records_raw($zone);
if ($rv) {
	print "<p><b>", $text{'zone_err'}, "</b></p>\n";
	print "<pre>", &html_escape($out), "</pre>\n";
	}
else {
	my @recs = &parse_records($out);
	print &ui_form_start("delete_selected.cgi", "post");
	print "<input type=hidden name=zone value='", &html_escape($zone), "'>\n";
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
	print "<p><input type=\"text\" size=40 onkeyup=\"wm_filter_rows(this, null)\" placeholder=\"Suchen...\"></p>\n";
	print &ui_columns_start([ "", $text{'rec_name'}, $text{'rec_type'}, $text{'rec_data'},
				   $text{'rec_ttl'}, $text{'actions'} ], 100);
	foreach my $r (@recs) {
		my $dispname = $r->{'name'} eq '' ? '@' : $r->{'name'};
		my $selval = join("\x01", &html_escape($r->{'name'}), &html_escape($r->{'type'}), &html_escape($r->{'data'}));
		my $actions =
			"<a href='record_form.cgi?zone=" . &urlize($zone) .
			"&name=" . &urlize($r->{'name'}) .
			"&type=" . &urlize($r->{'type'}) .
			"&data=" . &urlize($r->{'data'}) . "'>" . $text{'edit'} . "</a>" .
			" | " .
			"<a href='delete_record.cgi?zone=" . &urlize($zone) .
			"&name=" . &urlize($r->{'name'}) .
			"&type=" . &urlize($r->{'type'}) .
			"&data=" . &urlize($r->{'data'}) . "'>" . $text{'delete'} . "</a>";
		print &ui_checked_columns_row(
			[ &html_escape($dispname), &html_escape($r->{'type'}),
			  &html_escape($r->{'data'}), &html_escape($r->{'ttl'}), $actions ],
			undef, "sel", $selval);
		}
	print &ui_columns_end();
	print "<p><input type=submit value='", $text{'delete_selected'}, "'></p>\n";
	print &ui_form_end();
	}

if ($in{'raw'}) {
	print "<h3>", $text{'raw_output'}, "</h3><pre>", &html_escape($out), "</pre>\n";
	}
else {
	print "<p><a href='zone.cgi?zone=", &urlize($zone), "&raw=1'>", $text{'show_raw'}, "</a></p>\n";
	}

&ui_print_footer("index.cgi", $text{'index_return'});
