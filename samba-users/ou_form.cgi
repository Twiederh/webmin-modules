#!/usr/bin/perl
# Create an organizational unit
require './samba-users-lib.pl';
&ReadParse();
if ($in{'save'}) {
	my $name = $in{'name'};
	$name =~ s/^\s+|\s+$//g;
	&error($text{'need_cn'}) if ($name eq '' || length($name) > 64);
	my $dn = "OU=" . &dn_escape($name) . ",$in{'parent'}";
	my ($rv, $out) = &run_samba('ou', 'add', $dn,
		$in{'description'} ne '' ? ("--description=$in{'description'}") : ());
	&show_cmd_error($out) if ($rv);
	&webmin_log('create', 'ou', $dn);
	&redirect("index.cgi?view=ous");
	exit;
	}

&ui_print_header(undef, $text{'new_ou'}, "");
print &ui_form_start("ou_form.cgi", "post");
print &ui_hidden("save", 1);
print &ui_table_start($text{'new_ou'}, undef, 2);
print &ui_table_row($text{'f_cn'}, &ui_textbox("name", "", 40, 0, 64));
print &ui_table_row($text{'ou_parent'}, &ui_select("parent", &domain_nc(),
	[ [ &domain_nc(), &container_label(&domain_nc()) ], grep { $_->[0] =~ /^OU=/i } &list_containers() ]));
print &ui_table_row($text{'f_description'}, &ui_textbox("description", "", 50));
print &ui_table_end();
print &ui_form_end([ [ undef, $text{'save'} ] ]);
&ui_print_footer("index.cgi?view=ous", $text{'index_return'});
