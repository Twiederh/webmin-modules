#!/usr/bin/perl
# Form to create a new user
require './samba-users-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'add_user_title'}, "");

print &ui_form_start("save_user.cgi", "post");
print &ui_table_start($text{'add_user_title'}, undef, 2);
print &ui_table_row($text{'f_container'}, &container_select("ou", $in{'ou'} || "CN=Users," . &domain_nc()));
print &ui_table_row($text{'f_username'}, &ui_textbox("username", "", 30, 0, 20));
print &ui_table_row($text{'f_given'}, &ui_textbox("given", "", 30));
print &ui_table_row($text{'f_surname'}, &ui_textbox("surname", "", 30));
print &ui_table_row($text{'f_display'}, &ui_textbox("display", "", 40) . " <i>$text{'display_hint'}</i>");
print &ui_table_row($text{'f_password'}, &ui_password("password", "", 30));
print &ui_table_row($text{'f_password2'}, &ui_password("password2", "", 30));
print &ui_table_row("", &ui_checkbox("mustchange", 1, $text{'f_mustchange'}, 1) . "<br>" .
	&ui_checkbox("noexpire", 1, $text{'uac_noexpire'}, 0) . "<br>" .
	&ui_checkbox("disabled", 1, $text{'uac_disabled'}, 0));
print &ui_table_row($text{'f_phone'}, &ui_textbox("phone", "", 30));
print &ui_table_row($text{'f_mail'}, &ui_textbox("mail", "", 40));
print &ui_table_row($text{'f_description'}, &ui_textbox("description", "", 50));
print &ui_table_end();
print &ui_form_end([ [ undef, $text{'save'} ] ]);

&ui_print_footer("index.cgi?view=users", $text{'users_return'});
