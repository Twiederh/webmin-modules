#!/usr/bin/perl
require './samba-repl-lib.pl';
&ReadParse();
&error($text{'need_replicate_fields'}) if ($in{'dest'} eq '' || $in{'source'} eq '');
my ($dest, $source) = (&find_dc($in{'dest'}), &find_dc($in{'source'}));
&error($text{'bad_dc'}) if (!$dest || !$source);
&error($text{'same_dc'}) if ($dest->{'name'} eq $source->{'name'});
my @ncs = ($in{'nc'});
if ($in{'nc'} eq '') {
	my ($info, $err) = &repl_report($dest);
	&error("<pre>" . &html_escape($err) . "</pre>") if (!$info);
	@ncs = &naming_contexts($info);
	&error($text{'need_nc'}) if (!@ncs);
	}
&error($text{'need_nc'}) if (grep { !/^(DC|CN)=/i } @ncs);

&ui_print_header(undef, $text{'replicate_title'}, "");
print &ui_columns_start([ $text{'col_nc'}, $text{'col_status'}, $text{'col_result'} ], 100);
my $failed = 0;
foreach my $nc (@ncs) {
	my ($rv, $out) = &force_replicate($dest->{'name'}, $source->{'name'}, $nc);
	$failed++ if ($rv);
	print &ui_columns_row([ &html_escape($nc), &status_html({ 'success' => !$rv, 'result' => '' }),
				"<pre>" . &html_escape($out) . "</pre>" ]);
	}
print &ui_columns_end();
print "<p><b>", ($failed ? $text{'replicate_failed'} : $text{'replicate_ok'}), "</b></p>\n";
&webmin_log('replicate', 'dc', $dest->{'name'}, { 'source' => $source->{'name'}, 'nc' => $in{'nc'}, 'failed' => $failed });
&ui_print_footer("dc_detail.cgi?dc=" . &urlize($dest->{'name'}), $text{'detail_title'},
		 "index.cgi", $text{'index_return'});
