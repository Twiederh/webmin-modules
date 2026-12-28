#!/usr/bin/perl
# List sites, subnets or site links depending on ?view=
require './samba-sites-lib.pl';
&ReadParse();
my $view = $in{'view'} || 'sites';

&ui_print_header(undef, $text{'index_title'}, "");

print "<p>";
print "<a href='index.cgi?view=sites'><b>", $text{'tab_sites'}, "</b></a> | ";
print "<a href='index.cgi?view=subnets'><b>", $text{'tab_subnets'}, "</b></a> | ";
print "<a href='index.cgi?view=sitelinks'><b>", $text{'tab_sitelinks'}, "</b></a>";
print " &nbsp; | &nbsp; <a href='configure.cgi'>", $text{'config'}, "</a>";
print "</p><hr>\n";

if (!&configuration_nc()) {
	print "<p><b>", $text{'no_config_nc'}, "</b></p>\n";
	print "<p><a href='configure.cgi'>", $text{'config'}, "</a></p>\n";
	&ui_print_footer("/", $text{'return_webmin'});
	exit;
	}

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

if ($view eq 'subnets') {
	my @subnets = &list_subnets();
	print "<p><a href='subnet_form.cgi'>", $text{'new_subnet'}, "</a></p>\n";
	print "<p><input type=\"text\" size=40 onkeyup=\"wm_filter_rows(this, null)\" placeholder=\"", &html_escape($text{'search'}), "\"></p>\n";
	print &ui_columns_start([ $text{'col_subnet'}, $text{'col_site'}, $text{'col_description'} ], 100);
	foreach my $s (@subnets) {
		print &ui_columns_row([
			"<a href='subnet_edit.cgi?subnet=" . &urlize($s->{'cn'}) . "'>" . &html_escape($s->{'cn'}) . "</a>",
			$s->{'site'} ne '' ?
				"<a href='site_view.cgi?site=" . &urlize($s->{'site'}) . "'>" . &html_escape($s->{'site'}) . "</a>" : "<b>$text{'no_site'}</b>",
			&html_escape($s->{'description'}),
			]);
		}
	print &ui_columns_end();
	}
elsif ($view eq 'sitelinks') {
	my @links = &list_sitelinks();
	print "<p><a href='sitelink_form.cgi'>", $text{'new_sitelink'}, "</a></p>\n";
	print "<p><input type=\"text\" size=40 onkeyup=\"wm_filter_rows(this, null)\" placeholder=\"", &html_escape($text{'search'}), "\"></p>\n";
	print &ui_columns_start([ $text{'col_sitelink'}, $text{'col_sites'}, $text{'col_cost'}, $text{'col_interval'} ], 100);
	foreach my $l (@links) {
		print &ui_columns_row([
			"<a href='sitelink_view.cgi?link=" . &urlize($l->{'cn'}) . "'>" . &html_escape($l->{'cn'}) . "</a>",
			&html_escape(join(', ', @{$l->{'sites'}})),
			&html_escape($l->{'cost'}), &html_escape($l->{'replInterval'}),
			]);
		}
	print &ui_columns_end();
	}
else {
	my @sites = &list_sites();
	print "<p><a href='site_form.cgi'>", $text{'new_site'}, "</a></p>\n";
	print "<p><input type=\"text\" size=40 onkeyup=\"wm_filter_rows(this, null)\" placeholder=\"", &html_escape($text{'search'}), "\"></p>\n";
	print &ui_columns_start([ $text{'col_site'}, $text{'col_description'} ], 100);
	foreach my $s (@sites) {
		print &ui_columns_row([
			"<a href='site_view.cgi?site=" . &urlize($s->{'cn'}) . "'>" . &html_escape($s->{'cn'}) . "</a>",
			&html_escape($s->{'description'}),
			]);
		}
	print &ui_columns_end();
	}

&ui_print_footer("/", $text{'return_webmin'});
