#!/usr/bin/perl
# Module settings
require './samba-gpo-lib.pl';
&ReadParse();

&ui_print_header(undef, $text{'config_title'}, "");

print "<form action=save_configure.cgi method=post>\n<table>\n";
print "<tr><td>", $text{'cfg_samba_tool'}, "</td><td>",
      "<input type=text name=samba_tool value='",
      &html_escape($config{'samba_tool'} || '/usr/bin/samba-tool'), "' size=50></td></tr>\n";
print "<tr><td>", $text{'cfg_admin_user'}, "</td><td>",
      "<input type=text name=admin_user value='",
      &html_escape($config{'admin_user'}), "' size=30> <i>", $text{'cfg_admin_hint'}, "</i></td></tr>\n";
print "<tr><td>", $text{'cfg_admin_pass'}, "</td><td>",
      "<input type=password name=admin_pass value='",
      &html_escape($config{'admin_pass'}), "' size=30> <i>", $text{'cfg_pass_hint'}, "</i></td></tr>\n";
print "<tr><td colspan=2><hr>", $text{'cfg_hint'}, "</td></tr>\n";
print "</table>\n";
print "<input type=submit value='", $text{'save'}, "'>\n";
print "</form>\n";

&ui_print_footer("index.cgi", $text{'index_return'});
