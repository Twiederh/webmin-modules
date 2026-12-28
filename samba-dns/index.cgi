#!/usr/bin/perl
# List all DNS zones known to the Samba DC
require './samba-dns-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'index_title'}, "");
print &sad_status_html(1);
print &missing_tools_html('index.cgi');

print &ui_form_start("save_zone.cgi", "post");
print $text{'new_zone'}, " : ", &ui_textbox("zone", "", 35), " ",
      &ui_submit($text{'create'}), "<br><i>", $text{'new_zone_hint'}, "</i>\n";
print &ui_form_end();

my ($rv, $out) = &list_zones_raw();
if ($rv) {
	print "<p><b>", &text('index_err', $rv), "</b></p>\n";
	print "<pre>", &html_escape($out), "</pre>\n";
	}
else {
	my @zones = &parse_zonelist($out);
	if (!@zones) {
		print "<p>", $text{'no_zones'}, "</p>\n";
		}
	else {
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
		print "<p><input type=\"text\" size=40 onkeyup=\"wm_filter_rows(this, null)\" placeholder=\"", &html_escape($text{'search'}), "\"></p>\n";
		print &ui_columns_start([ $text{'zone_name'}, $text{'zone_kind'}, $text{'zone_type'}, $text{'zone_update'}, $text{'actions'} ], 100);
		foreach my $z (@zones) {
			print &ui_columns_row([
				"<a href='zone.cgi?zone=" . &urlize($z->{'name'}) . "'>" .
					&html_escape($z->{'name'}) . "</a>",
				$text{$z->{'reverse'} ? 'zone_reverse' : 'zone_forward'},
				&html_escape(&zone_type_text($z)), &zone_update_text($z),
				"<a href='delete_zone.cgi?zone=" . &urlize($z->{'name'}) . "'>" .
					$text{'delete'} . "</a>",
				]);
			}
		print &ui_columns_end();
		}
	}

print "<p><a href='configure.cgi'>", $text{'config'}, "</a></p>\n";

&ui_print_footer("/", $text{'return_webmin'});
