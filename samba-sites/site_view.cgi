#!/usr/bin/perl
require './samba-sites-lib.pl';
&ReadParse();
my $site = $in{'site'};
&error($text{'noSite'}) if ($site eq '');
&ui_print_header(&html_escape($site), $text{'site_title'}, "");

my ($desc) = map { $_->{'description'} } grep { $_->{'cn'} eq $site } &list_sites();

print "<table>\n";
print "<tr><td><b>", $text{'col_site'}, "</b></td><td>", &html_escape($site), "</td></tr>\n";
print "<tr><td><b>", $text{'col_description'}, "</b></td><td>", &html_escape($desc), "</td></tr>\n";
print "</table>\n";

print "<h3>", $text{'subnets_in_site'}, "</h3>\n";
my @subnets = grep { $_->{'site'} eq $site } &list_subnets();
if (!@subnets) {
	print "<p>", $text{'none'}, "</p>\n";
	}
else {
	print "<ul>\n";
	foreach my $s (@subnets) {
		print "<li><a href='subnet_edit.cgi?subnet=", &urlize($s->{'cn'}), "'>", &html_escape($s->{'cn'}), "</a></li>\n";
		}
	print "</ul>\n";
	}

print "<h3>", $text{'servers_in_site'}, "</h3>\n";
my @servers = &list_servers_in_site($site);
if (!@servers) {
	print "<p>", $text{'none'}, "</p>\n";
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
	print &ui_columns_start([ $text{'col_server'}, $text{'col_dnshostname'}, $text{'col_gc'}, $text{'actions'} ], 100);
	foreach my $sv (@servers) {
		print &ui_columns_row([
			&html_escape($sv->{'cn'}), &html_escape($sv->{'dnsHostName'}),
			$sv->{'ntds'} ? ($sv->{'gc'} ? $text{'gc_yes'} : $text{'gc_no'}) :
				"<b>$text{'no_ntds'}</b>",
			"<a href='move_server.cgi?server=" . &urlize($sv->{'cn'}) . "&from=" . &urlize($site) . "'>" .
				$text{'move_server'} . "</a>",
			]);
		}
	print &ui_columns_end();
	}

print "<p>\n";
print "<a href='site_edit.cgi?site=", &urlize($site), "'>", $text{'edit'}, "</a> | ";
print "<a href='delete_site.cgi?site=", &urlize($site), "'>", $text{'delete'}, "</a>\n";
print "</p>\n";

&ui_print_footer("index.cgi?view=sites", $text{'sites_return'});
