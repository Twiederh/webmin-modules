#!/usr/bin/perl
# Form for "Replicate now": one naming context or all, from one DC to another
require './samba-repl-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'replicate_title'}, "");

my @dcs = grep { $_->{'name'} ne 'local' } &all_dcs();
if (@dcs < 2) {
	print "<p>", $text{'need_two_dcs'}, "</p>\n";
	&ui_print_footer("index.cgi", $text{'index_return'});
	exit;
	}
my ($dest) = grep { lc($_->{'name'}) eq lc($in{'dest'} || '') } @dcs;
$dest ||= $dcs[0];
my ($source) = grep { $_ ne $dest } @dcs;
my ($info) = &repl_report($dest);
my @ncs = $info ? &naming_contexts($info) : ();
my @opts = map { [ $_->{'name'}, &dc_label($_) ] } @dcs;

print "<p><i>", $text{'replicate_hint'}, "</i></p>\n";
print &ui_form_start("do_replicate.cgi", "post");
print &ui_table_start($text{'replicate_title'}, undef, 2);
print &ui_table_row($text{'f_source'}, &ui_select("source", $source->{'name'}, \@opts));
print &ui_table_row($text{'f_dest'}, &ui_select("dest", $dest->{'name'}, \@opts));
print &ui_table_row($text{'f_nc'}, @ncs ?
	&ui_select("nc", "", [ [ "", $text{'all_ncs'} ], map { [ $_, &html_escape($_) ] } @ncs ]) :
	&ui_textbox("nc", "", 60));
print &ui_table_end();
print &ui_form_end([ [ undef, $text{'replicate_now'} ] ]);

&ui_print_footer("index.cgi", $text{'index_return'});
