#!/usr/bin/perl
# Pre-stage a computer account (like "Add a computer to the domain" in ADUC)
require './samba-users-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'add_computer_title'}, "");

print "<p><i>", $text{'add_computer_hint'}, "</i></p>\n";
print &ui_form_start("save_computer.cgi", "post");
print &ui_table_start($text{'add_computer_title'}, undef, 2);
print &ui_table_row($text{'f_container'}, &container_select("ou", $in{'ou'} || "CN=Computers," . &domain_nc()));
print &ui_table_row($text{'f_computername'}, &ui_textbox("name", "", 30, 0, 15));
print &ui_table_row($text{'f_description'}, &ui_textbox("description", "", 50));
print &ui_table_end();
print &ui_form_end([ [ undef, $text{'save'} ] ]);

&ui_print_footer("index.cgi?view=computers", $text{'computers_return'});
