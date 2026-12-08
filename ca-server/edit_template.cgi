#!/usr/bin/perl
# Create or edit a certificate template
require './ca-server-lib.pl';
&ReadParse();
&ca_require();
my $t = $in{'new'} ? { 'days' => 365, 'ku' => 'digitalSignature,keyEncipherment',
		       'eku' => 'clientAuth', 'ca' => 0, 'cn_as_san' => 0 }
		   : (&ca_get_template($in{'id'}) || &error($text{'tmpl_enotfound'}));

&ui_print_header(undef, $in{'new'} ? $text{'tmpl_create'} : $text{'tmpl_edit'}, "");
&ca_nav('templates');

my %ku = map { $_ => 1 } split(/,/, $t->{'ku'});
my %eku = map { $_ => 1 } split(/,/, $t->{'eku'});
my @other = grep { my $e = $_; !grep { $_ eq $e } @EXT_KEY_USAGES } split(/,/, $t->{'eku'});

print &ui_form_start("save_template.cgi", "post");
print &ui_hidden("new", 1) if ($in{'new'});
print &ui_hidden("old", $t->{'id'}) if (!$in{'new'});
print &ui_table_start($text{'tmpl_title'}, undef, 2);
print &ui_table_row($text{'tmpl_id'}, $in{'new'} ? &ui_textbox("id", "", 30) . " <i>" .
	$text{'tmpl_id_hint'} . "</i>" : "<tt>" . &html_escape($t->{'id'}) . "</tt>");
print &ui_table_row($text{'tmpl_name'}, &ui_textbox("name", $t->{'name'}, 40));
print &ui_table_row($text{'tmpl_days'}, &ui_textbox("days", $t->{'days'}, 6));
print &ui_table_row($text{'tmpl_isca'}, &ui_yesno_radio("ca", $t->{'ca'} ? 1 : 0));
print &ui_table_row($text{'tmpl_ku'}, join("<br>", map {
	&ui_checkbox("ku", $_, $text{"ku_$_"} . " (<tt>$_</tt>)", $ku{$_}) } @KEY_USAGES));
print &ui_table_row($text{'tmpl_eku'}, join("<br>", map {
	&ui_checkbox("eku", $_, $text{"eku_$_"} . " (<tt>$_</tt>)", $eku{$_}) } @EXT_KEY_USAGES) .
	"<br>" . $text{'tmpl_eku_other'} . " " . &ui_textbox("eku_other", join(",", @other), 40));
print &ui_table_row($text{'tmpl_cn_as_san'}, &ui_yesno_radio("cn_as_san", $t->{'cn_as_san'} ? 1 : 0));
print &ui_table_end();
print &ui_form_end([ [ "save", $text{'save'} ], $in{'new'} ? () : [ "delete", $text{'delete'} ] ]);

&ui_print_footer("templates.cgi", $text{'tmpl_return'});
