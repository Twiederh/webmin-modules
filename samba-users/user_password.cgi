#!/usr/bin/perl
require './samba-users-lib.pl';
&ReadParse();
my $user = $in{'user'};
&error($text{'noUser'}) if ($user eq '');
&ui_print_header(&html_escape($user), $text{'set_password'}, "");
my ($err, $dn) = &find_object('user', $user);

print &ui_form_start("save_user_password.cgi", "post");
print &ui_hidden("user", $user);
print &ui_table_start($text{'set_password'}, undef, 2);
print &ui_table_row($text{'f_password'}, &ui_password("password", "", 30));
print &ui_table_row($text{'f_password2'}, &ui_password("password2", "", 30));
my $locked = $dn && &account_locked(&account_state($dn));
print &ui_table_row("", &ui_checkbox("mustchange", 1, $text{'f_mustchange'}, 0) .
	($locked ? "<br>" . &ui_checkbox("unlock", 1, $text{'unlock_too'}, 1) : ""));
print &ui_table_end();
print &ui_form_end([ [ undef, $text{'save'} ] ]);

&ui_print_footer("user_view.cgi?user=" . &urlize($user), $text{'user_return'});
