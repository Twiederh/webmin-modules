#!/usr/local/bin/perl
# Active-Directory-Anbindung: ntlm_auth, winbind-Rechte und Gruppenabfrage

use strict;
use warnings;
no warnings 'redefine';
no warnings 'uninitialized';
require './freeradius-lib.pl';
our (%text, %config);

&ui_print_header(undef, $text{'ad_title'}, "");

# Status
my ($wbok, $wbout) = &winbind_status();
my $ntlm = &get_ntlm_auth();
my $ingroup = &radius_user_in_group();
print &ui_table_start($text{'ad_status'}, "width=100%", 2);
print &ui_table_row($text{'ad_winbind'},
	($wbok ? "<font color=green>$text{'ad_ok'}</font>" :
		 "<font color=red>$text{'ad_failed'}</font>").
	"<br><tt>".&html_escape($wbout)."</tt>");
print &ui_table_row($text{'ad_ntlm'},
	defined($ntlm) ? "<tt>".&html_escape($ntlm)."</tt>" :
		"<font color=red>$text{'ad_ntlm_none'}</font>");
print &ui_table_row(&text('ad_group', "<tt>".&html_escape($config{'radius_user'})."</tt>",
			  "<tt>".&html_escape($config{'winbind_group'})."</tt>"),
	!defined($ingroup) ? $text{'ad_group_nogroup'} :
	$ingroup ? "<font color=green>$text{'yes'}</font>" :
		   "<font color=red>$text{'no'}</font>");
print &ui_table_end();

print &ui_form_start("save_ad.cgi", "post");

# ntlm_auth
print &ui_table_start($text{'ad_ntlm_header'}, "width=100%", 2);
print &ui_table_row($text{'ad_ntlm_set'},
	&ui_yesno_radio("setntlm", defined($ntlm) &&
				   $ntlm !~ /\/path\/to\// ? 0 : 1)."<br>".
	$text{'ad_ntlm_set_hint'}."<br><tt>".
	&html_escape(&ntlm_auth_command())."</tt>");
print &ui_table_row($text{'ad_domain'},
	&ui_opt_textbox("nt_domain", $config{'nt_domain'}, 20,
			$text{'ad_domain_smb'})." ".$text{'ad_domain_hint'});
if (defined($ingroup) && !$ingroup) {
	print &ui_table_row(&text('ad_addgroup',
			"<tt>".&html_escape($config{'radius_user'})."</tt>",
			"<tt>".&html_escape($config{'winbind_group'})."</tt>"),
		&ui_yesno_radio("addgroup", 1));
	}
print &ui_table_end();

# Gruppenabfrage
print &ui_table_start($text{'ad_groups_header'}, "width=100%", 2);
print &ui_table_row($text{'ad_method'},
	&ui_radio("group_method", &group_method(),
		  [ [ 'winbind', $text{'ad_method_winbind'}."<br>" ],
		    [ 'ldap', $text{'ad_method_ldap'} ] ]).
	"<br>".$text{'ad_method_hint'});
print &ui_table_row($text{'ad_ldap_server'},
	&ui_textbox("ldap_server", $config{'ldap_server'}, 60)."<br>".
	$text{'ad_ldap_server_hint'});
print &ui_table_row($text{'ad_ldap_port'},
	&ui_textbox("ldap_port", $config{'ldap_port'} || 636, 6));
print &ui_table_row($text{'ad_ldap_starttls'},
	&ui_yesno_radio("ldap_starttls", $config{'ldap_starttls'} ? 1 : 0));
print &ui_table_row($text{'ad_ldap_base'},
	&ui_textbox("ldap_base", $config{'ldap_base'}, 40)."<br>".
	$text{'ad_ldap_base_hint'});
print &ui_table_row($text{'ad_ldap_identity'},
	&ui_textbox("ldap_identity", $config{'ldap_identity'}, 60));
print &ui_table_row($text{'ad_ldap_password'},
	&ui_password("ldap_password", "", 30, 0, undef,
		     "autocomplete='new-password'")." ".
	($config{'ldap_password'} ne '' ? $text{'ad_ldap_password_keep'} : ""));
print &ui_table_row($text{'ad_ldap_cafile'},
	&ui_textbox("ldap_cafile", $config{'ldap_cafile'}, 50));
print &ui_table_row($text{'ad_ldap_require_cert'},
	&ui_select("ldap_require_cert", $config{'ldap_require_cert'} || 'demand',
		   [ map { [ $_, $text{'ad_rc_'.$_} ] }
			 ('demand', 'hard', 'try', 'allow', 'never') ]));
print &ui_table_row($text{'ad_ldap_nested'},
	&ui_yesno_radio("ldap_nested", $config{'ldap_nested'} ? 1 : 0)."<br>".
	$text{'ad_ldap_nested_hint'});
print &ui_table_row($text{'ad_ldap_check'},
	&ui_checkbox("ldap_nocheck", 1, $text{'ad_ldap_nocheck'}, 0));
print &ui_table_end();

print &ui_form_end([ [ "save", $text{'save'} ] ]);

&ui_print_footer("", $text{'index_return'});
