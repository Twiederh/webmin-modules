#!/usr/bin/perl
# List users, groups, computers, organizational units or domain controllers
# depending on ?view=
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
print "<a href='index.cgi?view=ous'><b>", $text{'tab_ous'}, "</b></a> | ";
print "<a href='index.cgi?view=dcs'><b>", $text{'tab_dcs'}, "</b></a> | ";
print "<a href='pwpolicy.cgi'><b>", $text{'pol_title'}, "</b></a>";
print " &nbsp; | &nbsp; <a href='configure.cgi'>", $text{'config'}, "</a>";
print "</p><hr>\n";

sub search_box
{
return "<p><input type=\"text\" size=40 onkeyup=\"wm_filter_rows(this, null)\" placeholder=\"" .
       &html_escape($text{'search'}) . "\"></p>\n";
}

# Disabled, expired or probably locked (the lockout may have run out since)
sub status_html
{
my ($at) = @_;
my $exp = &ldif_val($at, 'accountExpires') || 0;
return &user_account_disabled($at) ? "<b>$text{'status_disabled'}</b>" :
       $exp > 0 && $exp < 9223372036854775807 && $exp / 10000000 - 11644473600 < time() ?
		"<b>$text{'status_expired'}</b>" :
       (&ldif_val($at, 'lockoutTime') || 0) > 0 ? $text{'status_lockout'} : $text{'status_enabled'};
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

if ($view eq 'dcs') {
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
elsif ($view eq 'ous') {
	print &link_row([ "ou_form.cgi", $text{'new_ou'} ]);
	my ($err, @ous) = &list_objects('ou');
	if ($err) {
		print "<p><b>", $text{'list_err'}, "</b></p><pre>", &html_escape($err), "</pre>\n";
		}
	else {
		print &search_box();
		print &ui_columns_start([ $text{'ou_path'}, $text{'f_description'}, $text{'ou_show'}, $text{'actions'} ], 100);
		foreach my $o (sort { lc(&container_path($a->[0])) cmp lc(&container_path($b->[0])) } @ous) {
			my $u = &urlize($o->[0]);
			print &ui_columns_row([
				&container_html($o->[0]),
				&html_escape(&ldif_val($o->[1], 'description')),
				join(" | ", map { "<a href='index.cgi?view=$_&ou=$u'>" . $text{"tab_$_"} . "</a>" }
					    qw(users groups computers)),
				$o->[0] =~ /^OU=Domain Controllers,DC=/i ? '' :
				"<a href='object_move.cgi?kind=ou&name=$u'>" . $text{'move'} . "</a> | " .
				"<a href='delete_ou.cgi?ou=$u'>" . $text{'delete'} . "</a>",
				]);
			}
		print &ui_columns_end();
		}
	}
else {
	my $kind = $view eq 'groups' ? 'group' : $view eq 'computers' ? 'computer' : 'user';
	my $ou = $in{'ou'};
	print &link_row([ "${kind}_form.cgi" . ($ou ne '' ? "?ou=" . &urlize($ou) : ''), $text{"new_$kind"} ]);
	if ($ou ne '') {
		print "<p>", &text('ou_only', "<b>" . &html_escape(&container_path($ou)) . "</b> (<tt>" . &html_escape($ou) . "</tt>)"),
		      " <a href='index.cgi?view=$view'>", $text{'ou_all'}, "</a></p>\n";
		}
	my ($err, @objs) = &list_objects($kind, $ou,
		$kind eq 'user' ? ('displayName', 'userAccountControl', 'lockoutTime', 'accountExpires') :
		$kind eq 'group' ? ('groupType') :
		('operatingSystem', 'userAccountControl', 'lastLogonTimestamp'));
	if ($err) {
		print "<p><b>", $text{'list_err'}, "</b></p><pre>", &html_escape($err), "</pre>\n";
		}
	else {
		print &search_box();
		print &ui_columns_start([ $text{"${kind}_name"},
			$kind eq 'user' ? $text{'f_display'} : $kind eq 'group' ? $text{'f_gtype'} : $text{'f_os'},
			$text{'f_description'}, $text{'f_container'},
			$kind eq 'group' ? () : ($text{'f_status'}),
			$kind eq 'computer' ? ($text{'f_lastlogon'}) : () ], 100);
		foreach my $o (@objs) {
			my ($dn, $at) = @$o;
			my $n = &object_name($o);
			(my $shown = $n) =~ s/\$$// if ($kind eq 'computer');
			$shown = $n if ($kind ne 'computer');
			print &ui_columns_row([
				"<a href='${kind}_view.cgi?$kind=" . &urlize($n) . "'>" . &html_escape($shown) . "</a>",
				$kind eq 'group' ? &group_kind_text($at) :
					&html_escape(&ldif_val($at, $kind eq 'user' ? 'displayName' : 'operatingSystem')),
				&html_escape(&ldif_val($at, 'description')),
				&container_short_html((&dn_split($dn))[1]),
				$kind eq 'group' ? () : (&status_html($at)),
				$kind eq 'computer' ? (&filetime(&ldif_val($at, 'lastLogonTimestamp')) || '-') : (),
				]);
			}
		print &ui_columns_end();
		}
	}

&ui_print_footer("/", $text{'return_webmin'});
