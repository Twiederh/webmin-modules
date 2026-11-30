#!/usr/bin/perl
require './samba-repl-lib.pl';
&ReadParse();
my $dest = $in{'dest'};
my $source = $in{'source'};
my $nc = $in{'nc'};
&error($text{'need_replicate_fields'}) if ($dest eq '' || $source eq '' || $nc eq '');

my ($rv, $out) = &force_replicate($dest, $source, $nc);
&ui_print_header(undef, $text{'replicate_title'}, "");
print "<pre>", &html_escape($out), "</pre>\n";
print "<p><b>", ($rv ? $text{'replicate_failed'} : $text{'replicate_ok'}), "</b></p>\n";
print "<p><a href='dc_detail.cgi?dc=", &urlize($dest), "'>", $text{'detail_title'}, "</a></p>\n";
&ui_print_footer("index.cgi", $text{'index_return'});
