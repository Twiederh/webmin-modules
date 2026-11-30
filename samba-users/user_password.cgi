#!/usr/bin/perl
require './samba-users-lib.pl';
&ReadParse();
my $user = $in{'user'};
&error($text{'noUser'}) if ($user eq '');
&ui_print_header(&html_escape($user), $text{'set_password'}, "");

print "<form action=save_user_password.cgi method=post>\n";
print "<input type=hidden name=user value='", &html_escape($user), "'>\n";
print "<table>\n";
print "<tr><td>", $text{'f_password'}, "</td><td><input type=password name=password size=30></td></tr>\n";
print "<tr><td>", $text{'f_mustchange'}, "</td><td><input type=checkbox name=mustchange value=1></td></tr>\n";
print "</table>\n";
print "<input type=submit value='", $text{'save'}, "'>\n";
print "</form>\n";

&ui_print_footer("user_view.cgi?user=" . &urlize($user), $text{'user_return'});
