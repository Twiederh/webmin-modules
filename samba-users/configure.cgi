#!/usr/bin/perl
require './samba-users-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'config_title'}, "");

# The stored password never goes into the page
sub pass_note
{
return "" if (!defined($config{'admin_pass'}) || $config{'admin_pass'} eq '');
return "<i>$text{'cfg_pass_keep'}</i> " . &ui_checkbox("pass_clear", 1, $text{'cfg_pass_clear'}, 0) . " ";
}

print "<form action=save_configure.cgi method=post>\n<table>\n";

print "<tr><td>", $text{'cfg_samba_tool'}, "</td><td>",
      "<input type=text name=samba_tool value='",
      &html_escape($config{'samba_tool'} || '/usr/bin/samba-tool'), "' size=50></td></tr>\n";

print "<tr><td>", $text{'cfg_mode'}, "</td><td><select name=mode id=modesel onchange=\"updateMode()\">\n";
foreach my $m ('', 'local', 'remote') {
	print "<option value='$m'", (($config{'mode'} || '') eq $m ? " selected" : ""), ">",
	      ($m eq '' ? &text('cfg_mode_auto', $text{&is_remote() ? 'cfg_mode_remote' : 'cfg_mode_local'})
			: $text{"cfg_mode_$m"}), "</option>\n";
	}
print "</select> <i>", $text{'cfg_mode_hint'}, "</i></td></tr>\n";

print "<tr id=row_server><td>", $text{'cfg_dc_server'}, "</td><td>",
      "<input type=text name=dc_server value='",
      &html_escape($config{'dc_server'}), "' size=40> <i>",
      &text('cfg_dc_found', &html_escape(&sad_dc_server())), "</i><br><i>",
      $text{'cfg_dc_hint'}, "</i></td></tr>\n";

print "<tr id=row_auth><td>", $text{'cfg_auth_method'}, "</td><td>",
      "<select name=auth_method id=authsel onchange=\"updateMode()\">\n";
foreach my $a ('login', 'password', 'kerberos') {
	print "<option value='$a'", (&sad_auth_method() eq $a ? " selected" : ""), ">",
	      $text{"cfg_auth_$a"}, "</option>\n";
	}
print "</select></td></tr>\n";

print "<tr id=row_realm><td>", $text{'cfg_realm'}, "</td><td>",
      "<input type=text name=realm value='",
      &html_escape($config{'realm'}), "' size=30> <i>", $text{'cfg_realm_hint'}, "</i></td></tr>\n";

print "<tr id=row_user><td>", $text{'cfg_admin_user'}, "</td><td>",
      "<input type=text name=admin_user value='",
      &html_escape($config{'admin_user'} || 'Administrator'), "' size=30></td></tr>\n";

print "<tr id=row_pass><td>", $text{'cfg_admin_pass'}, "</td><td>",
      "<input type=password name=admin_pass value='' size=30 autocomplete=new-password> ",
      &pass_note(), "</td></tr>\n";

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

printf <<EOF, (&sad_is_dc() ? 'false' : 'true');
<script>
var autoRemote = %s;
function updateMode() {
  var m = document.getElementById('modesel').value;
  var remote = (m == 'remote' || (m == '' && autoRemote));
  var a = document.getElementById('authsel').value;
  var show = remote ? '' : 'none';
  var pw = (remote && a == 'password') ? '' : 'none';
  document.getElementById('row_server').style.display = show;
  document.getElementById('row_auth').style.display = show;
  document.getElementById('row_realm').style.display = (remote && a == 'login') ? '' : 'none';
  document.getElementById('row_user').style.display = pw;
  document.getElementById('row_pass').style.display = pw;
}
updateMode();
</script>
EOF

&ui_print_footer("index.cgi", $text{'index_return'});
