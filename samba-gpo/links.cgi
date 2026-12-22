#!/usr/bin/perl
# Show which group policy objects are linked to a container
require './samba-gpo-lib.pl';
&ReadParse();

&ui_print_header(undef, $text{'links_title'}, "");

print &ui_form_start("links.cgi", "get");
print &ui_table_start($text{'links_title'}, "width=100%", 2);
print &ui_table_row($text{'link_container'}, &ui_textbox("container", $in{'container'}, 70));
print &ui_table_end();
print &ui_form_end([ [ "show", $text{'links_show'} ] ]);

if (defined($in{'container'}) && $in{'container'} ne '') {
	my $container = $in{'container'};
	$container =~ s/^\s+|\s+$//g;
	&valid_dn($container) || &error($text{'err_baddn'});
	my ($rv, $out) = &get_links($container);
	print "<pre>", &html_escape($rv ? $text{'err_failed'} . "\n" . $out : ($out ne '' ? $out : $text{'no_output'})), "</pre>\n";
	}

&ui_print_footer("index.cgi", $text{'index_return'});
