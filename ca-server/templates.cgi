#!/usr/bin/perl
# List of certificate templates
require './ca-server-lib.pl';
&ReadParse();
&ca_require();

&ui_print_header(undef, $text{'tmpl_title'}, "");
&ca_nav('templates');
print "<p>", $text{'tmpl_desc'}, "</p>\n";

print &ui_columns_start([ $text{'tmpl_name'}, $text{'tmpl_id'}, $text{'tmpl_days'},
			  $text{'tmpl_eku'}, $text{'tmpl_ku'} ], 100);
foreach my $t (&ca_list_templates()) {
	print &ui_columns_row([
		"<a href='edit_template.cgi?id=" . &urlize($t->{'id'}) . "'>" . &html_escape($t->{'name'}) . "</a>",
		&html_escape($t->{'id'}), $t->{'days'},
		&html_escape($t->{'ca'} ? $text{'tmpl_isca'} : $t->{'eku'}),
		&html_escape($t->{'ku'}) ]);
	}
print &ui_columns_end();
print "<p><a href='edit_template.cgi?new=1'>", $text{'tmpl_new'}, "</a></p>\n";

&ui_print_footer("index.cgi", $text{'index_return'});
