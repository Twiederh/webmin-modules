#!/usr/bin/perl
# Full replication report for one DC (parsed tables + raw samba-tool output)
require './samba-repl-lib.pl';
&ReadParse();
my $dc = $in{'dc'} || 'local';
my $label = ($dc eq 'local') ? $text{'this_dc'} : $dc;

&ui_print_header(&html_escape($label), $text{'detail_title'}, "");

my ($rv, $out) = &show_repl($dc eq 'local' ? undef : $dc);
if ($rv) {
	print "<p><b>", $text{'query_failed'}, "</b></p>\n";
	print "<pre>", &html_escape($out), "</pre>\n";
	&ui_print_footer("index.cgi", $text{'index_return'});
	exit;
	}

my $info = &parse_showrepl($out);
print "<p><b>", &html_escape($info->{'header'}), "</b></p>\n";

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

foreach my $section (['inbound', $text{'dir_in'}, 'repl_in_list'], ['outbound', $text{'dir_out'}, 'repl_out_list']) {
	my ($key, $dirlabel, $scope_id) = @$section;
	print "<h3>", $dirlabel, "</h3>\n";
	if (!@{$info->{$key}}) {
		print "<p>", $text{'no_partners'}, "</p>\n";
		next;
		}
	print "<div id=\"$scope_id\">\n";
	print "<p><input type=\"text\" size=40 onkeyup=\"wm_filter_rows(this, '$scope_id')\" placeholder=\"Suchen...\"></p>\n";
	print &ui_columns_start([ $text{'col_nc'}, $text{'col_partner'}, $text{'col_status'},
				   $text{'col_failures'}, $text{'col_last_attempt'}, $text{'col_last_success'} ], 100);
	foreach my $e (@{$info->{$key}}) {
		my $status = $e->{'success'} ?
			"<span style='color:#080'><b>OK</b></span>" :
			"<span style='color:#c00'><b>" . $text{'status_error'} . "</b></span>" .
			($e->{'result'} ne '' ? " (" . &html_escape($e->{'result'}) . ")" : "");
		print &ui_columns_row([
			&html_escape($e->{'nc'}), &html_escape($e->{'partner'}), $status,
			($e->{'failures'} || 0), &html_escape($e->{'last_attempt'}), &html_escape($e->{'last_success'}),
			]);
		}
	print &ui_columns_end();
	print "</div>\n";
	}

print "<p>\n";
print "<a href='kcc.cgi?dc=", &urlize($dc), "'>", $text{'trigger_kcc'}, "</a> | ";
print "<a href='replicate.cgi?dest=", &urlize($dc eq 'local' ? '' : $dc), "'>", $text{'replicate_now'}, "</a>\n";
print "</p>\n";

print "<h3>", $text{'raw_output'}, "</h3><pre>", &html_escape($out), "</pre>\n";

&ui_print_footer("index.cgi", $text{'index_return'});
