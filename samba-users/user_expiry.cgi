#!/usr/bin/perl
require './samba-users-lib.pl';
&ReadParse();
my $user = $in{'user'};
&error($text{'noUser'}) if ($user eq '');
&ui_print_header(&html_escape($user), $text{'set_expiry'}, "");

print "<form action=save_user_expiry.cgi method=post>\n";
print "<input type=hidden name=user value='", &html_escape($user), "'>\n";
print "<table>\n";
print "<tr><td>", $text{'f_days'}, "</td><td><input type=text name=days size=6 value=90> ",
      "<i>", $text{'days_hint'}, "</i></td></tr>\n";
print "<tr><td>", $text{'f_noexpiry'}, "</td><td><input type=checkbox name=noexpiry value=1></td></tr>\n";
print "</table>\n";
print "<input type=submit value='", $text{'save'}, "'>\n";
print "</form>\n";

&ui_print_footer("user_view.cgi?user=" . &urlize($user), $text{'user_return'});
