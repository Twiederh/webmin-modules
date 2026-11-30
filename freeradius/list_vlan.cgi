#!/usr/local/bin/perl
# VLAN-Regeln: Zuweisung nach AD-Gruppe oder Benutzer, optional je SSID

use strict;
use warnings;
no warnings 'redefine';
no warnings 'uninitialized';
require './freeradius-lib.pl';
our (%text, %config, $POLICY_NAME);

&ui_print_header(undef, $text{'vlan_title'}, "");

my @rules = &list_vlan_rules();
my $method = &group_method();

# Status der Einbindung
my $policy_ok = -r &vlan_policy_file();
my $inner_ok = &has_inner_call();
my $copy_ok = &has_session_state_copy();
print &ui_table_start($text{'vlan_status'}, "width=100%", 2);
print &ui_table_row($text{'vlan_method'},
	$text{'ad_method_'.$method}." (".&ui_link("edit_ad.cgi",
						  $text{'vlan_change'}).")");
print &ui_table_row($text{'vlan_policyfile'},
	"<tt>".&html_escape(&vlan_policy_file())."</tt> - ".
	($policy_ok ? $text{'vlan_present'} : "<font color=red>".
		      $text{'vlan_missing'}."</font>"));
print &ui_table_row($text{'vlan_inner'},
	$inner_ok ? $text{'vlan_inner_ok'} :
		"<font color=red>".&text('vlan_inner_missing',
			"<tt>".&html_escape(&inner_tunnel_file())."</tt>",
			"<tt>$POLICY_NAME</tt>")."</font>");
print &ui_table_row($text{'vlan_copy'},
	$copy_ok ? $text{'vlan_copy_ok'} :
		"<font color=red>$text{'vlan_copy_missing'}</font>");
print &ui_table_end();
print "<p>$text{'vlan_desc'}</p>\n";

print &ui_form_start("save_vlan.cgi", "post");
my @tds = ( "width=5%", "width=12%", "width=22%", "width=15%",
	    "width=12%", "width=8%", "width=26%" );
print &ui_columns_start([ $text{'vlan_order'}, $text{'vlan_type'},
			  $text{'vlan_value'}, $text{'vlan_ssid'},
			  $text{'vlan_action'}, $text{'vlan_vlan'},
			  $text{'vlan_comment'} ], 100, 0, \@tds);
my @types = ( [ 'group', $text{'vlan_type_group'} ],
	      [ 'user', $text{'vlan_type_user'} ] );
my @actions = ( [ 'vlan', $text{'vlan_action_vlan'} ],
		[ 'reject', $text{'vlan_action_reject'} ] );
my $i = 0;
foreach my $r (@rules, ( { 'type' => 'group', 'action' => 'vlan' } ) x 3) {
	print &ui_columns_row([
		&ui_textbox("order_$i", ($i+1)*10, 3),
		&ui_select("type_$i", $r->{'type'}, \@types),
		&ui_textbox("value_$i", $r->{'value'}, 25),
		&ui_textbox("ssid_$i", $r->{'ssid'}, 15),
		&ui_select("action_$i", $r->{'action'}, \@actions),
		&ui_textbox("vlan_$i", $r->{'vlan'}, 5),
		&ui_textbox("comment_$i", $r->{'comment'}, 30),
		], \@tds);
	$i++;
	}
print &ui_columns_end();
print &ui_hidden("count", $i);
print "<p>$text{'vlan_rows_hint'}</p>\n";

print &ui_table_start($text{'vlan_defaults'}, "width=100%", 2);
print &ui_table_row($text{'vlan_default'},
	&ui_radio("default", $config{'vlan_default'} || 'none',
		  [ [ 'none', $text{'vlan_default_none'}."<br>" ],
		    [ 'vlan', $text{'vlan_default_vlan'}." ".
			      &ui_textbox("default_vlan",
					  $config{'vlan_default_id'}, 5)."<br>" ],
		    [ 'reject', $text{'vlan_default_reject'} ] ]));
if (!$inner_ok) {
	print &ui_table_row($text{'vlan_addinner'},
		&ui_yesno_radio("addinner", 1));
	}
print &ui_table_end();
print &ui_form_end([ [ "save", $text{'vlan_apply'} ] ]);

# Vorschau der erzeugten Policy
print &ui_hidden_start($text{'vlan_preview'}, "preview", 0);
print "<pre>",&html_escape(&generate_vlan_policy(\@rules)),"</pre>\n";
print &ui_hidden_end("preview");

&ui_print_footer("", $text{'index_return'});
