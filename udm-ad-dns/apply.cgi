#!/usr/bin/perl
# Create/update the selected AD DNS records
require './udm-ad-dns-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'apply_title'}, "");

my @sel = split(/\0/, $in{'sel'});
if (!@sel) {
	print "<p>", $text{'none_selected'}, "</p>\n";
	&ui_print_footer("index.cgi?view=manual", $text{'index_return'});
	exit;
	}

print &ui_columns_start([ $text{'col_name'}, $text{'col_type'}, $text{'col_udm_value'}, $text{'result'} ], 100);

foreach my $s (@sel) {
	my ($name, $type, $value, $existing, $status) = split(/\x01/, $s);
	my $entry = { 'name' => $name, 'type' => $type, 'value' => $value,
		      'existing' => $existing, 'status' => $status };
	my ($rv, $out) = &apply_diff_entry(\%config, $entry);
	my $result = $rv ?
		"<span style='color:#c00'>" . $text{'failed'} . "</span>: <tt>" . &html_escape($out) . "</tt>" :
		"<span style='color:#080'>" . $text{'ok'} . "</span>";
	print &ui_columns_row([
		&html_escape($name eq '' ? '@' : $name), &html_escape($type), &html_escape($value), $result,
		]);
	}
print &ui_columns_end();

&ui_print_footer("index.cgi?view=manual", $text{'index_return'});
