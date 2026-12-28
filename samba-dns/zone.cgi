#!/usr/bin/perl
# List all records inside one DNS zone
require './samba-dns-lib.pl';
&ReadParse();
my $zone = $in{'zone'};
&error($text{'noZone'}) if ($zone eq '');
&ui_print_header(&html_escape($zone), $text{'zone_title'}, "");

print "<p><a href='record_form.cgi?zone=", &urlize($zone), "'>", $text{'new_record'}, "</a> | ",
      "<a href='aging.cgi?zone=", &urlize($zone), "'>", $text{'aging_title'}, "</a></p>\n";

my ($rv, $out, $recs) = &list_zone_records($zone);
if ($rv) {
	print "<p><b>", $text{'zone_err'}, "</b></p>\n";
	print &helper_error($out), "\n";
	}
else {
	my @recs = @$recs;
	print "<p><b>", &text('conflict_note', scalar(grep { $_->{'conflict'} } @recs)), "</b></p>\n"
		if (grep { $_->{'conflict'} } @recs);
	print &ui_form_start("delete_selected.cgi", "post");
	print "<input type=hidden name=zone value='", &html_escape($zone), "'>\n";
	print &ui_links_row([ &select_all_link("sel", 0), &select_invert_link("sel", 0) ]);
	print <<'WM_FILTER_JS';
<script type="text/javascript">
function wm_filter_records() {
	var filter = document.getElementById('wm_search').value.toLowerCase();
	var type = document.getElementById('wm_type').value;
	var rows = document.querySelectorAll('tr.ui_columns_row, tr.ui_checked_columns');
	for (var i = 0; i < rows.length; i++) {
		var cell = rows[i].querySelector('.wm_rectype');
		var show = (filter === '' || rows[i].textContent.toLowerCase().indexOf(filter) > -1) &&
			   (type === '' || (cell && cell.textContent === type));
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
	my %count;
	foreach my $r (@recs) { $count{$r->{'type'}}++; }
	print "<p><input type=\"text\" id=\"wm_search\" size=40 oninput=\"wm_filter_records()\" placeholder=\"",
	      &html_escape($text{'search'}), "\"> ", $text{'rec_type'},
	      " <select id=\"wm_type\" onchange=\"wm_filter_records()\">",
	      "<option value=\"\">", $text{'all_types'}, " (", scalar(@recs), ")</option>";
	foreach my $t (sort keys %count) {
		print "<option value=\"", &html_escape($t), "\">", &html_escape($t), " ($count{$t})</option>";
		}
	print "</select></p>\n";
	print &ui_columns_start([ "", $text{'rec_name'}, $text{'rec_type'}, $text{'rec_data'},
				   $text{'rec_ttl'}, $text{'rec_stamp'}, $text{'actions'} ], 100);
	foreach my $r (@recs) {
		my $disp = &html_escape(&fixname($r->{'label'}));
		$disp .= " <span style='color:#c00'>(" . $text{'conflict'} . ")</span>" if ($r->{'conflict'});
		my $key = &fields_key(@{$r->{'fields'}});
		my $args = "zone=" . &urlize($zone) . "&name=" . &urlize($r->{'name'}) .
			   "&type=" . &urlize($r->{'type'}) . "&key=" . &urlize($key);
		my $known = $r->{'type'} eq 'SOA' || grep { $_ eq $r->{'type'} } @RECORD_TYPES;
		my @actions;
		push(@actions, "<a href='record_form.cgi?$args&ttl=$r->{'ttl'}'>" . $text{'edit'} . "</a>")
			if ($known && !$r->{'conflict'});
		push(@actions, "<a href='delete_record.cgi?$args'>" . $text{'delete'} . "</a>")
			if ($known && $r->{'type'} ne 'SOA');
		my @cols = ( $disp, "<span class='wm_rectype'>" . &html_escape($r->{'type'}) . "</span>",
			     &html_escape(&format_data($r->{'type'}, @{$r->{'fields'}})), $r->{'ttl'},
			     $r->{'stamp'} ? &make_date($r->{'stamp'} * 3600 - 11644473600) : $text{'static'},
			     join(" | ", @actions) );
		print $known && $r->{'type'} ne 'SOA' ?
			&ui_checked_columns_row(\@cols, undef, "sel", join(" ", &urlize($r->{'name'}), $r->{'type'}, $key)) :
			&ui_columns_row([ "", @cols ]);
		}
	print &ui_columns_end();
	print "<p><input type=submit value='", $text{'delete_selected'}, "'></p>\n";
	print &ui_form_end();
	# The browser may restore an earlier selection when going back
	print "<script type=\"text/javascript\">wm_filter_records(); window.addEventListener('pageshow', wm_filter_records);</script>\n";
	}

&ui_print_footer("index.cgi", $text{'index_return'});
