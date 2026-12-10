#!/usr/bin/perl
# edit_profile.cgi -- create or edit a credential profile
require './acme-cert-lib.pl';
our (%text, %config, %in);
&ReadParse();

my ($p, $cred);
if ($in{'new'}) {
	$p = { 'dns' => 'dns_kas' };
	$cred = {};
	}
else {
	$p = &ac_get_profile($in{'id'}) || &error($text{'profile_egone'});
	$cred = &ac_get_profile_cred($p->{'id'});
	}
&ui_print_header(undef, $in{'new'} ? $text{'profile_title_new'} : $text{'profile_title'}, "");

if ($p->{'central'}) {
	print "<p>", &ac_warn_html(&text('profile_central', "<tt>" . &html_escape($p->{'central'}) . "</tt>")),
	      "</p>\n";
	}
print &ui_form_start("save_profile.cgi", "post");
print &ui_hidden("id", $p->{'id'}) if (!$in{'new'});
print &ui_hidden("new", 1) if ($in{'new'});
print &ui_table_start($text{'profile_header'}, "width=100%", 2);
print &ui_table_row($text{'profiles_name'}, &ui_textbox("name", $p->{'name'}, 40));
my ($dnshtml, $credhtml) = &ac_dns_inputs($p->{'dns'}, $cred);
print &ui_table_row($text{'edit_dns'}, $dnshtml);
print &ui_table_row($text{'edit_cred'}, $credhtml);
my @users = $in{'new'} ? () : &ac_profile_users($p->{'id'});
print &ui_table_row($text{'profiles_used'},
	join("<br>", map { &html_escape($_->{'name'} || $_->{'id'}) } @users)) if (@users);
print &ui_table_end();
my @buttons = ([ "save", $text{'edit_save'} ]);
push(@buttons, [ "delete", $text{'edit_delete'} ]) if (!$in{'new'} && !@users);
print &ui_form_end(\@buttons);
print &ac_dns_script();
print "<script type='text/javascript'>ac_dns_toggle();</script>\n";
&ui_print_footer("profiles.cgi", $text{'profiles_return'});
