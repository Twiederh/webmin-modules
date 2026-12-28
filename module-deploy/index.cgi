#!/usr/bin/perl
# Übersicht: Server, Zuordnung der Module und Automatik
require './module-deploy-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'index_title'}, "", undef, 1, 1);

my @servers = &list_deploy_servers();
my @catalog = &read_catalog();
my $cinfo = &read_catalog_info();

# Aktionen über den Listen
print "<p><a href='refresh.cgi'>$text{'index_refresh'}</a></p>\n";
print "<p><a href='status.cgi'>$text{'index_status'}</a></p>\n" if (@catalog);

if ($in{'msg'}) {
	print "<p><b>", &html_escape($in{'msg'}), "</b></p>\n";
	}

if (!@catalog) {
	print "<p>$text{'index_nocatalog'}</p>\n";
	&ui_print_footer("/", $text{'index_return'});
	exit;
	}
print "<p>", &text('index_catalog', scalar(@catalog),
		   &html_escape($cinfo->{'source'}),
		   $cinfo->{'time'} ? &make_date($cinfo->{'time'}) : '-'), "</p>\n";

# --- Server ---------------------------------------------------------------
print &ui_subheading($text{'index_servers'});
print &ui_columns_start([ $text{'col_server'}, $text{'col_webmin'},
			  $text{'col_checked'}, $text{'col_state'} ], 100);
my %status;
foreach my $s (@servers) {
	my $st = &read_status($s->{'id'});
	$status{$s->{'id'}} = $st;
	my $state = !$st ? "<i>$text{'state_unknown'}</i>" :
		    $st->{'error'} ? "<span style='color:#c9302c'>".
				     &html_escape($st->{'error'})."</span>" :
		    "<span style='color:#3c763d'>$text{'state_ok'}</span>";
	print &ui_columns_row([
		&html_escape(&server_label($s)),
		$st ? &html_escape($st->{'webmin'} || '-') : '-',
		$st ? &make_date($st->{'checked'}) : '-',
		$state ]);
	}
print &ui_columns_end();
print "<p>$text{'index_servers_hint'} <a href='/servers/'>$text{'index_servers_link'}</a></p>\n";

# --- Zuordnung ------------------------------------------------------------
my ($assign, $saved) = &effective_assign(\@servers, \@catalog);
print &ui_subheading($text{'index_assign'});
print "<p>", ($saved ? $text{'index_assign_hint'} : $text{'index_assign_first'}), "</p>\n";
print "<p>$text{'legend'}</p>\n";
# Assigned earlier, but no longer offered by the source: nothing is changed
my %incat = map { $_->{'name'}, 1 } @catalog;
my %gone;
foreach my $s (@servers) {
	push(@{$gone{$_}}, &server_short($s))
		foreach (grep { !$incat{$_} } keys %{$assign->{$s->{'id'}} || { }});
	}
if (%gone) {
	print "<p>", &text('index_gone', join("; ", map { "<b>".&html_escape($_)."</b> (".
		&html_escape(join(", ", @{$gone{$_}})).")" } sort keys %gone)), "</p>\n";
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
		}
	}
</script>
WM_FILTER_JS
print "<p><input type=\"text\" size=40 onkeyup=\"wm_filter_rows(this, 'assign_table')\" placeholder=\"$text{'search'}\"></p>\n";

print &ui_form_start("save_assign.cgi", "post");
print "<div id='assign_table'>\n";
print &ui_columns_start([ $text{'col_module'}, $text{'col_version'},
			  map { &html_escape(&server_short($_)) } @servers ], 100);
foreach my $c (@catalog) {
	my @row = ( "<b>".&html_escape($c->{'name'})."</b><br><small>".
		    &html_escape(&module_desc($c))."</small>",
		    &html_escape($c->{'version'}) );
	foreach my $s (@servers) {
		my $st = $status{$s->{'id'}};
		my $have = $st && !$st->{'error'} ? $st->{'m_'.$c->{'name'}} : undef;
		my $want = $assign->{$s->{'id'}}{$c->{'name'}};
		my $label;
		if (!$st || $st->{'error'}) {
			$label = "<span style='color:#999'>?</span>";
			}
		elsif (!defined($have)) {
			$label = $want ? "<span style='color:#31708f'>$text{'cell_missing'}</span>"
				       : "<span style='color:#999'>&ndash;</span>";
			}
		elsif (&version_cmp($c->{'version'}, $have) > 0) {
			$label = "<span style='color:#c77c02'>".&html_escape($have).
				 " &rarr; ".&html_escape($c->{'version'})."</span>";
			}
		else {
			$label = "<span style='color:#3c763d'>".&html_escape($have)."</span>";
			}
		if (defined($have) && !$want) {
			$label .= " <span style='color:#c9302c'>$text{'cell_unassigned'}</span>";
			}
		push(@row, &ui_checkbox("a_$s->{'id'}_$c->{'name'}", 1, $label, $want));
		}
	print &ui_columns_row(\@row);
	}
print &ui_columns_end();
print "</div>\n";
print &ui_form_end([ [ 'save', $text{'index_save'} ],
		     [ 'plan', $text{'index_saveplan'} ] ]);

# --- Automatik ------------------------------------------------------------
print &ui_subheading($text{'auto_title'});
print "<p>$text{'auto_hint'}</p>\n";
print &ui_form_start("auto_save.cgi", "post");
print &ui_table_start(undef, undef, 2);
print &ui_table_row($text{'auto_enabled'},
	&ui_yesno_radio('enabled', $config{'auto_enabled'} ? 1 : 0));
print &ui_table_row($text{'auto_hour'},
	&ui_select('hour', $config{'auto_hour'} =~ /^\d+$/ ? $config{'auto_hour'} : 4,
		   [ map { [ $_, sprintf("%02d:17", $_) ] } (0 .. 23) ]));
print &ui_table_row($text{'auto_install'},
	&ui_yesno_radio('install', $config{'auto_install'} ? 1 : 0));
print &ui_table_end();
print &ui_form_end([ [ 'save', $text{'auto_save'} ] ]);

my @log = &tail_auto_log(30);
print "<p><b>$text{'auto_log'}</b></p>\n";
print @log ? "<pre>".&html_escape(join("\n", @log))."</pre>\n"
	   : "<p><i>$text{'auto_nolog'}</i></p>\n";

&ui_print_footer("/", $text{'index_return'});
