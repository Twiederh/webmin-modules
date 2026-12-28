#!/usr/bin/perl
# Module configuration : samba-tool path, DC server, credentials
require './samba-dns-lib.pl';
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

print "<tr><td>", $text{'cfg_dc_server'}, "</td><td>",
      "<input type=text name=dc_server value='",
      &html_escape($config{'dc_server'}), "' size=40> <i>",
      &text('cfg_dc_found', &html_escape(&sad_dc_server())), "</i><br><i>",
      $text{'cfg_dc_hint'}, "</i></td></tr>\n";

print "<tr><td>", $text{'cfg_auth_method'}, "</td><td>";
print "<select name=auth_method>\n";
foreach my $m ('login', 'password', 'kerberos') {
	print "<option value='$m'", (&sad_auth_method() eq $m ? " selected" : ""), ">",
	      $text{"cfg_auth_$m"}, "</option>\n";
	}
print "</select></td></tr>\n";

print "<tr><td>", $text{'cfg_realm'}, "</td><td>",
      "<input type=text name=realm value='",
      &html_escape($config{'realm'}), "' size=30> <i>", $text{'cfg_realm_hint'}, "</i></td></tr>\n";

print "<tr><td>", $text{'cfg_admin_user'}, "</td><td>",
      "<input type=text name=admin_user value='",
      &html_escape($config{'admin_user'} || 'Administrator'), "' size=30></td></tr>\n";

print "<tr><td>", $text{'cfg_admin_pass'}, "</td><td>",
      "<input type=password name=admin_pass value='' size=30 autocomplete=new-password> ",
      &pass_note(), "<i>", $text{'cfg_pass_hint'}, "</i></td></tr>\n";

print "</table>\n";
print "<input type=submit value='", $text{'save'}, "'>\n";
print "</form>\n";

print "<p><a href='testconn.cgi'>", $text{'test_conn'}, "</a></p>\n";

&ui_print_footer("index.cgi", $text{'index_return'});
