#!/usr/bin/perl
# Replication dashboard: local DC plus every DC configured in dc_list
require './samba-repl-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'index_title'}, "");

print "<p><a href='configure.cgi'>", $text{'config'}, "</a> | ",
      "<a href='replicate.cgi'>", $text{'replicate_now'}, "</a></p>\n";

my @dcs = ('local', &dc_list());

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
print &ui_columns_start([ $text{'col_dc'}, $text{'col_nc'}, $text{'col_partner'}, $text{'col_dir'},
			   $text{'col_status'}, $text{'col_failures'}, $text{'col_last_success'} ], 100);

foreach my $dc (@dcs) {
	my $label = ($dc eq 'local') ? $text{'this_dc'} : $dc;
	my $dclink = "<a href='dc_detail.cgi?dc=" . &urlize($dc) . "'>" . &html_escape($label) . "</a>";
	my ($rv, $out) = &show_repl($dc eq 'local' ? undef : $dc);
	if ($rv) {
		print &ui_columns_row([ $dclink,
			"<span style='color:#c00'><b>" . $text{'query_failed'} . "</b></span> &ndash; " .
			"<a href='dc_detail.cgi?dc=" . &urlize($dc) . "'>" . $text{'show_raw'} . "</a>",
			'', '', '', '', '' ]);
		next;
		}
	my $info = &parse_showrepl($out);
	my @rows;
	foreach my $e (@{$info->{'inbound'}}) { push(@rows, [ $e, $text{'dir_in'} ]); }
	foreach my $e (@{$info->{'outbound'}}) { push(@rows, [ $e, $text{'dir_out'} ]); }

	if (!@rows) {
		print &ui_columns_row([ $dclink, $text{'no_partners'}, '', '', '', '', '' ]);
		next;
		}

	my $first = 1;
	foreach my $r (@rows) {
		my ($e, $dir) = @$r;
		my $status = $e->{'success'} ?
			"<span style='color:#080'><b>OK</b></span>" :
			"<span style='color:#c00'><b>" . $text{'status_error'} . "</b></span>" .
			($e->{'result'} ne '' ? " (" . &html_escape($e->{'result'}) . ")" : "");
		print &ui_columns_row([
			$first ? $dclink : '',
			&html_escape($e->{'nc'}), &html_escape($e->{'partner'}), $dir, $status,
			($e->{'failures'} || 0), &html_escape($e->{'last_success'}),
			]);
		$first = 0;
		}
	}
print &ui_columns_end();

print "<p><i>", $text{'index_hint'}, "</i></p>\n";

&ui_print_footer("/", $text{'return_webmin'});
