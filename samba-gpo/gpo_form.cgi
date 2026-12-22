#!/usr/bin/perl
# Form for a new group policy object
require './samba-gpo-lib.pl';
&ReadParse();

&ui_print_header(undef, $text{'create_title'}, "");

print &ui_form_start("save_gpo.cgi", "post");
print &ui_table_start($text{'create_title'}, "width=100%", 2);
print &ui_table_row($text{'name_label'}, &ui_textbox("name", "", 60));
print &ui_table_end();
print &ui_form_end([ [ "create", $text{'create'} ] ]);

&ui_print_footer("index.cgi", $text{'index_return'});
