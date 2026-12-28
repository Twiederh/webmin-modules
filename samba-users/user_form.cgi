#!/usr/bin/perl
# Form to create a new user
require './samba-users-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'add_user_title'}, "");

print "<form action=save_user.cgi method=post>\n<table>\n";
print "<tr><td>", $text{'f_username'}, "</td><td><input type=text name=username size=30></td></tr>\n";
print "<tr><td>", $text{'f_password'}, "</td><td><input type=password name=password size=30></td></tr>\n";
print "<tr><td>", $text{'f_given'}, "</td><td><input type=text name=given size=30></td></tr>\n";
print "<tr><td>", $text{'f_surname'}, "</td><td><input type=text name=surname size=30></td></tr>\n";
print "<tr><td>", $text{'f_display'}, "</td><td><input type=text name=display size=40></td></tr>\n";
print "<tr><td>", $text{'f_phone'}, "</td><td><input type=text name=phone size=30></td></tr>\n";
print "<tr><td>", $text{'f_mail'}, "</td><td><input type=text name=mail size=40></td></tr>\n";
print "<tr><td>", $text{'f_description'}, "</td><td><input type=text name=description size=50></td></tr>\n";
print "<tr><td>", $text{'f_mustchange'}, "</td><td><input type=checkbox name=mustchange value=1 checked></td></tr>\n";
print "</table>\n";
print "<input type=submit value='", $text{'save'}, "'>\n";
print "</form>\n";

&ui_print_footer("index.cgi?view=users", $text{'users_return'});
