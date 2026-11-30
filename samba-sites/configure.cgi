#!/usr/bin/perl
require './samba-sites-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'config_title'}, "");

print "<form action=save_configure.cgi method=post>\n<table>\n";

print "<tr><td>", $text{'cfg_samba_tool'}, "</td><td>",
      "<input type=text name=samba_tool value='",
      &html_escape($config{'samba_tool'} || '/usr/bin/samba-tool'), "' size=50></td></tr>\n";

print "<tr><td colspan=2><hr>", $text{'cfg_ldbtools_hint'}, "</td></tr>\n";

foreach my $row (
	[ 'ldbsearch', '/usr/bin/ldbsearch', $text{'cfg_ldbsearch'} ],
	[ 'ldbmodify', '/usr/bin/ldbmodify', $text{'cfg_ldbmodify'} ],
	[ 'ldbadd',    '/usr/bin/ldbadd',    $text{'cfg_ldbadd'} ],
	[ 'ldbdel',    '/usr/bin/ldbdel',    $text{'cfg_ldbdel'} ],
	[ 'ldbrename', '/usr/bin/ldbrename', $text{'cfg_ldbrename'} ],
	) {
	my ($key, $default, $label) = @$row;
	print "<tr><td>", $label, "</td><td>",
	      "<input type=text name='", $key, "' value='",
	      &html_escape($config{$key} || $default), "' size=50></td></tr>\n";
	}

print "<tr><td>", $text{'cfg_ldb_path'}, "</td><td>",
      "<input type=text name=ldb_path value='",
      &html_escape($config{'ldb_path'} || '/var/lib/samba/private/sam.ldb'), "' size=50></td></tr>\n";

print "</table>\n";
print "<input type=submit value='", $text{'save'}, "'>\n";
print "</form>\n";

print "<p><a href='testconn.cgi'>", $text{'test_conn'}, "</a></p>\n";

&ui_print_footer("index.cgi", $text{'index_return'});
