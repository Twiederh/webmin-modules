#!/usr/bin/perl
# Show one group policy object, and link or unlink it at a container
require './samba-gpo-lib.pl';
&ReadParse();

my $guid = $in{'guid'};
&valid_guid($guid) || &error($text{'err_badguid'});

my ($rv, $out) = &show_gpo($guid);

&ui_print_header(undef, $text{'gpo_title'}, "");

print "<p><a href='index.cgi'>", $text{'index_return'}, "</a></p><hr>\n";

print "<h3>", $text{'gpo_details'}, "</h3>\n";
if ($rv) {
	print "<p><b>", $text{'err_failed'}, "</b></p>\n";
	}
print "<pre>", &html_escape($out ne '' ? $out : $text{'no_output'}), "</pre>\n";

# Link a GPO to a container (OU or domain)
print &ui_form_start("save_link.cgi", "post");
print &ui_hidden("guid", $guid);
print &ui_table_start($text{'link_title'}, "width=100%", 2);
print &ui_table_row($text{'link_container'}, &ui_textbox("container", "", 70));
print &ui_table_row($text{'link_options'},
	&ui_checkbox("enforced", 1, $text{'link_enforced'}, 0) . " " .
	&ui_checkbox("disabled", 1, $text{'link_disabled'}, 0));
print &ui_table_end();
print &ui_form_end([ [ "add", $text{'link_add'} ] ]);

# Remove the link from a container (asks first)
print &ui_form_start("unlink.cgi", "post");
print &ui_hidden("guid", $guid);
print &ui_table_start($text{'unlink_title'}, "width=100%", 2);
print &ui_table_row($text{'link_container'}, &ui_textbox("container", "", 70));
print &ui_table_end();
print &ui_form_end([ [ "unlink", $text{'unlink_btn'} ] ]);

# Show the links of a container
print "<p><a href='links.cgi'>", $text{'links_show'}, "</a></p>\n";

print "<p><a href='delete_gpo.cgi?guid=", &urlize($guid), "'>", $text{'delete'}, "</a></p>\n";

&ui_print_footer("index.cgi", $text{'index_return'});
