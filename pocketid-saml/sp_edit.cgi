#!/usr/bin/perl
# Edit one relying party trust
require './pocketid-saml-lib.pl';
&ReadParse();
my $sp = $in{'new'} ? { 'enabled' => 1, 'nameid_format' => 'transient', 'sign_mode' => 'assertion', 'acs' => [] }
		    : &sp_get($in{'id'});
$sp || &error($text{'sp_notfound'});
&ui_print_header(undef, $in{'new'} ? $text{'sp_create'} : $text{'sp_edit'}, "");
&ps_nav('sps');

my $acs = join("\n", map { $_->{'url'} . (($_->{'binding'} || $B_POST) eq $B_POST ? "" : " " . $_->{'binding'}) }
		     @{$sp->{'acs'} || []});
print &ui_form_start("sp_save.cgi", "post");
print &ui_hidden("id", $sp->{'id'}) if (!$in{'new'});
print &ui_table_start($text{'sp_details'}, "width=100%", 2);
print &ui_table_row($text{'sp_name'}, &ui_textbox("name", $sp->{'name'}, 40));
print &ui_table_row($text{'sp_enabled'}, &ui_yesno_radio("enabled", $sp->{'enabled'} ? 1 : 0));
print &ui_table_row($text{'sp_entity'}, &ui_textbox("entity_id", $sp->{'entity_id'}, 60) .
	"<br><i>" . $text{'sp_entity_hint'} . "</i>");
print &ui_table_row($text{'sp_acs'}, &ui_textarea("acs", $acs, 4, 80) .
	"<br><i>" . $text{'sp_acs_hint'} . "</i>");
print &ui_table_row($text{'sp_slo'}, &ui_textbox("slo_url", $sp->{'slo_url'}, 60));
print &ui_table_row($text{'sp_nameid'}, &ui_select("nameid_format", $sp->{'nameid_format'}, &ps_nameid_options()) .
	"<br><i>" . $text{'sp_nameid_hint'} . "</i>");
print &ui_table_row($text{'sp_uid_claim'},
	&ui_select("uid_claim", $sp->{'uid_claim'} || '', [ [ '', $text{'sp_uid_default'} ], @{&ps_uid_options()} ]));
print &ui_table_row($text{'sp_sign'}, &ui_select("sign_mode", $sp->{'sign_mode'}, &ps_sign_options()));
print &ui_table_row($text{'sp_reqsig'}, !@{$sp->{'certs'} || []} ? $text{'sp_reqsig_none'} :
	$sp->{'authn_requests_signed'} ? $text{'sp_reqsig_required'} : $text{'sp_reqsig_optional'});
print &ui_table_row($text{'sp_group'}, &ui_textbox("required_group", $sp->{'required_group'}, 30) .
	"<br><i>" . $text{'sp_group_hint'} . "</i>");
print &ui_table_end();
my @b = ([ "save", $text{'save'} ]);
push(@b, [ "delete", $text{'delete'} ]) if (!$in{'new'});
print &ui_form_end(\@b);

if (!$in{'new'} && &sc_base_url()) {
	print "<p>", $text{'sp_test_hint'}, " ",
	      &ui_link(&sc_idp_init_url($sp), &html_escape(&sc_idp_init_url($sp)), undef, "target=_blank"), "</p>\n";
	}
&ui_print_footer("sps.cgi", $text{'sps_return'});
