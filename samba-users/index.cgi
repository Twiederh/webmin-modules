#!/usr/bin/perl
# List users, groups or computers depending on ?view=
require './samba-users-lib.pl';
&ReadParse();
my $view = $in{'view'} || 'users';

&ui_print_header(undef, $text{'index_title'}, "");
print &sad_status_html(&is_remote());
print &missing_tools_html('index.cgi');

print "<p>";
print "<a href='index.cgi?view=users'><b>", $text{'tab_users'}, "</b></a> | ";
print "<a href='index.cgi?view=groups'><b>", $text{'tab_groups'}, "</b></a> | ";
print "<a href='index.cgi?view=computers'><b>", $text{'tab_computers'}, "</b></a> | ";
print "<a href='index.cgi?view=dcs'><b>", $text{'tab_dcs'}, "</b></a>";
print " &nbsp; | &nbsp; <a href='configure.cgi'>", $text{'config'}, "</a>";
print "</p><hr>\n";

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

if ($view eq 'groups') {
	my ($rv, $out) = &list_groups();
	if ($rv) {
		print "<p><b>", $text{'list_err'}, "</b></p><pre>", &html_escape($out), "</pre>\n";
		}
	else {
		my @names = &parse_list($out);
		print "<p><input type=\"text\" size=40 onkeyup=\"wm_filter_rows(this, null)\" placeholder=\"Suchen...\"></p>\n";
		print &ui_columns_start([ $text{'group_name'} ], 100);
		foreach my $n (@names) {
			print &ui_columns_row([
				"<a href='group_view.cgi?group=" . &urlize($n) . "'>" . &html_escape($n) . "</a>",
				]);
			}
		print &ui_columns_end();
		}
	print "<p><a href='group_form.cgi'>", $text{'new_group'}, "</a></p>\n";
	}
elsif ($view eq 'dcs') {
	print "<p>", $text{'dcs_intro'}, "</p>\n";
	my ($err, @dcs) = &list_dcs();
	if ($err) {
		print "<p><b>", $text{'list_err'}, "</b></p><pre>", &html_escape($err), "</pre>\n";
		}
	elsif (!@dcs) {
		print "<p>", $text{'dcs_none'}, "</p>\n";
		}
	else {
		print &ui_columns_start([ $text{'dc_name'}, $text{'dc_site'}, $text{'dc_dnshost'},
					  $text{'dc_roles'}, $text{'dc_state'} ], 100);
		foreach my $d (@dcs) {
			my @p = &dc_problems($d);
			my $name = "<a href='dc_view.cgi?dc=" . &urlize($d->{'name'}) . "'>" .
				   &html_escape($d->{'name'}) . "</a>";
			$name .= " <i>(" . $text{'dc_own'} . ")</i>" if ($d->{'own'});
			$name .= " <i>(RODC)</i>" if ($d->{'rodc'});
			my $state = @p ? "<font color=red><b>" . $text{'dc_orphan'} . "</b></font>: " .
					 &html_escape(join(", ", @p))
				       : "<font color=green>" . $text{'dc_ok'} . "</font>";
			print &ui_columns_row([ $name, &html_escape($d->{'site'}),
				&html_escape($d->{'dnshost'}),
				scalar(@{$d->{'roles'}}) ? &html_escape(join(", ", @{$d->{'roles'}})) : '-',
				$state ]);
			}
		print &ui_columns_end();
		}
	}
elsif ($view eq 'computers') {
	my ($rv, $out) = &list_computers();
	if ($rv) {
		print "<p><b>", $text{'list_err'}, "</b></p><pre>", &html_escape($out), "</pre>\n";
		}
	else {
		my @names = &parse_list($out);
		print "<p><input type=\"text\" size=40 onkeyup=\"wm_filter_rows(this, null)\" placeholder=\"Suchen...\"></p>\n";
		print &ui_columns_start([ $text{'computer_name'} ], 100);
		foreach my $n (@names) {
			print &ui_columns_row([
				"<a href='computer_view.cgi?computer=" . &urlize($n) . "'>" . &html_escape($n) . "</a>",
				]);
			}
		print &ui_columns_end();
		}
	print "<p><a href='computer_form.cgi'>", $text{'new_computer'}, "</a></p>\n";
	}
else {
	my ($rv, $out) = &list_users();
	if ($rv) {
		print "<p><b>", $text{'list_err'}, "</b></p><pre>", &html_escape($out), "</pre>\n";
		}
	else {
		my @names = &parse_list($out);
		print "<p><input type=\"text\" size=40 onkeyup=\"wm_filter_rows(this, null)\" placeholder=\"Suchen...\"></p>\n";
		print &ui_columns_start([ $text{'user_name'} ], 100);
		foreach my $n (@names) {
			print &ui_columns_row([
				"<a href='user_view.cgi?user=" . &urlize($n) . "'>" . &html_escape($n) . "</a>",
				]);
			}
		print &ui_columns_end();
		}
	print "<p><a href='user_form.cgi'>", $text{'new_user'}, "</a></p>\n";
	}

&ui_print_footer("/", $text{'return_webmin'});
