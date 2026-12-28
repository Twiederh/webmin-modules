#!/usr/bin/perl
# Full replication report for one DC (tables and the text of samba-tool)
require './samba-repl-lib.pl';
&ReadParse();
my $dc = &find_dc($in{'dc'});
&error($text{'bad_dc'}) if (!$dc);

&ui_print_header(&dc_label($dc), $text{'detail_title'}, "");

print "<p><a href='replicate.cgi?dest=", &urlize($dc->{'name'}), "'>", $text{'replicate_now'}, "</a> | ",
      "<a href='kcc.cgi?dc=", &urlize($dc->{'name'}), "'>", $text{'trigger_kcc'}, "</a></p>\n";

my ($info, $err) = &repl_report($dc);
if (!$info) {
	print "<p><b>", $text{'query_failed'}, "</b></p>\n";
	print "<pre>", &html_escape($err), "</pre>\n";
	&ui_print_footer("index.cgi", $text{'index_return'});
	exit;
	}

print &filter_box();
foreach my $section ([ 'inbound', $text{'dir_in'} ], [ 'outbound', $text{'dir_out'} ]) {
	my ($key, $dirlabel) = @$section;
	print "<h3>", $dirlabel, "</h3>\n";
	if (!@{$info->{$key}}) {
		print "<p>", $text{'no_partners'}, "</p>\n";
		next;
		}
	print &ui_columns_start([ $text{'col_nc'}, $text{'col_partner'}, $text{'col_status'},
				   $text{'col_failures'}, $text{'col_last_attempt'}, $text{'col_last_success'} ], 100);
	foreach my $e (@{$info->{$key}}) {
		print &ui_columns_row([
			&html_escape($e->{'nc'}), &html_escape($e->{'partner'}), &status_html($e),
			$e->{'failures'}, &html_escape($e->{'last_attempt'}), &html_escape($e->{'last_success'}),
			]);
		}
	print &ui_columns_end();
	}

my ($rv, $out) = &show_repl($dc->{'local'} ? '' : $dc->{'name'});
print "<h3>", $text{'raw_output'}, "</h3><pre>", &html_escape($out), "</pre>\n";

&ui_print_footer("index.cgi", $text{'index_return'});
