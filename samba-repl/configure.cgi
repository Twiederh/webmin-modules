#!/usr/bin/perl
require './samba-repl-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'config_title'}, "");

print "<form action=save_configure.cgi method=post>\n<table>\n";

print "<tr><td valign=top>", $text{'cfg_samba_tool'}, "</td><td>",
      "<input type=text name=samba_tool value='",
      &html_escape($config{'samba_tool'} || '/usr/bin/samba-tool'), "' size=50></td></tr>\n";

print "<tr><td valign=top>", $text{'cfg_dc_list'}, "</td><td>",
      "<textarea name=dc_list rows=6 cols=45>", &html_escape($config{'dc_list'}), "</textarea><br>",
      "<i>", $text{'cfg_dc_list_hint'}, "</i></td></tr>\n";

print "<tr><td colspan=2><hr></td></tr>\n";

print "<tr><td valign=top>", $text{'cfg_admin_user'}, "</td><td>",
      "<input type=text name=admin_user value='",
      &html_escape($config{'admin_user'}), "' size=30></td></tr>\n";

print "<tr><td valign=top>", $text{'cfg_admin_pass'}, "</td><td>",
      "<input type=password name=admin_pass value='' size=30 autocomplete=new-password> ",
      (defined($config{'admin_pass'}) && $config{'admin_pass'} ne '' ? "<i>$text{'cfg_pass_keep'}</i>" : ""), "<br>",
      "<i>", $text{'cfg_pass_hint'}, "</i></td></tr>\n";

print "</table>\n";
print "<input type=submit value='", $text{'save'}, "'>\n";
print "</form>\n";

print "<p><a href='testconn.cgi'>", $text{'test_conn'}, "</a></p>\n";

&ui_print_footer("index.cgi", $text{'index_return'});
