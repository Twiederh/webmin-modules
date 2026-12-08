#!/usr/bin/perl
require './samba-users-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'config_title'}, "");

print "<form action=save_configure.cgi method=post>\n<table>\n";

print "<tr><td>", $text{'cfg_samba_tool'}, "</td><td>",
      "<input type=text name=samba_tool value='",
      &html_escape($config{'samba_tool'} || '/usr/bin/samba-tool'), "' size=50></td></tr>\n";

print "<tr><td>", $text{'cfg_mode'}, "</td><td><select name=mode id=modesel onchange=\"updateMode()\">\n";
foreach my $m ('local', 'remote') {
	print "<option value='$m'", (($config{'mode'} || 'local') eq $m ? " selected" : ""), ">",
	      $text{"cfg_mode_$m"}, "</option>\n";
	}
print "</select> <i>", $text{'cfg_mode_hint'}, "</i></td></tr>\n";

print "<tr id=row_server><td>", $text{'cfg_dc_server'}, "</td><td>",
      "<input type=text name=dc_server value='",
      &html_escape($config{'dc_server'} || 'localhost'), "' size=40></td></tr>\n";

print "<tr id=row_user><td>", $text{'cfg_admin_user'}, "</td><td>",
      "<input type=text name=admin_user value='",
      &html_escape($config{'admin_user'} || 'Administrator'), "' size=30></td></tr>\n";

print "<tr id=row_pass><td>", $text{'cfg_admin_pass'}, "</td><td>",
      "<input type=password name=admin_pass value='",
      &html_escape($config{'admin_pass'}), "' size=30></td></tr>\n";

print "<tr><td colspan=2><hr></td></tr>\n";

print "<tr><td>", $text{'cfg_ldbsearch'}, "</td><td>",
      "<input type=text name=ldbsearch value='",
      &html_escape($config{'ldbsearch'} || &ldbsearch_path()), "' size=50></td></tr>\n";

print "<tr><td>", $text{'cfg_ldbmodify'}, "</td><td>",
      "<input type=text name=ldbmodify value='",
      &html_escape($config{'ldbmodify'} || '/usr/bin/ldbmodify'), "' size=50></td></tr>\n";

print "<tr><td>", $text{'cfg_ldb_path'}, "</td><td>",
      "<input type=text name=ldb_path value='",
      &html_escape($config{'ldb_path'} || '/var/lib/samba/private/sam.ldb'), "' size=50> ",
      "<i>", $text{'cfg_ldb_hint'}, "</i></td></tr>\n";

print "</table>\n";
print "<input type=submit value='", $text{'save'}, "'>\n";
print "</form>\n";

print "<p><a href='testconn.cgi'>", $text{'test_conn'}, "</a></p>\n";

print <<EOF;
<script>
function updateMode() {
  var m = document.getElementById('modesel').value;
  var show = (m == 'remote') ? '' : 'none';
  document.getElementById('row_server').style.display = show;
  document.getElementById('row_user').style.display = show;
  document.getElementById('row_pass').style.display = show;
}
updateMode();
</script>
EOF

&ui_print_footer("index.cgi", $text{'index_return'});
