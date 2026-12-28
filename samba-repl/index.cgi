#!/usr/bin/perl
# Replication dashboard of all domain controllers, like repadmin /replsummary
require './samba-repl-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'index_title'}, "");

print "<p><a href='configure.cgi'>", $text{'config'}, "</a> | ",
      "<a href='replicate.cgi'>", $text{'replicate_now'}, "</a></p>\n";

my @dcs = &all_dcs();
if (!@dcs) {
	print "<p>", $text{'no_dcs'}, "</p>\n";
	&ui_print_footer("/", $text{'return_webmin'});
	exit;
	}

my ($bad, $total, @table) = (0, 0);
foreach my $dc (@dcs) {
	my $dclink = "<a href='dc_detail.cgi?dc=" . &urlize($dc->{'name'}) . "'>" . &dc_label($dc) . "</a>";
	my ($info, $err) = &repl_report($dc);
	if (!$info) {
		$bad++;
		$err =~ s/\s+$//;
		$err =~ s/^.*\n//s;
		push(@table, [ $dclink, "<span style='color:#c00'><b>" . $text{'query_failed'} . "</b></span>: " .
			&html_escape($err), '', '', '', '', '' ]);
		next;
		}
	my @rows = ((map { [ $_, $text{'dir_in'} ] } @{$info->{'inbound'}}),
		    (map { [ $_, $text{'dir_out'} ] } @{$info->{'outbound'}}));
	push(@table, [ $dclink, $text{'no_partners'}, '', '', '', '', '' ]) if (!@rows);
	foreach my $r (@rows) {
		my ($e, $dir) = @$r;
		$total++;
		$bad++ if (!$e->{'success'});
		# The DC in every row, or the search would lose it
		push(@table, [ $dclink, &html_escape($e->{'nc'}), &html_escape($e->{'partner'}), $dir,
			&status_html($e), $e->{'failures'}, &html_escape($e->{'last_success'}) ]);
		}
	}

print "<p><b style='color:", ($bad ? "#c00" : "#080"), "'>",
      ($bad ? &text('summary_bad', $bad) : &text('summary_ok', $total, scalar(@dcs))), "</b></p>\n";
print &filter_box();
print &ui_columns_start([ $text{'col_dc'}, $text{'col_nc'}, $text{'col_partner'}, $text{'col_dir'},
			   $text{'col_status'}, $text{'col_failures'}, $text{'col_last_success'} ], 100);
print &ui_columns_row($_) foreach (@table);
print &ui_columns_end();

print "<p><i>", $text{'index_hint'}, "</i></p>\n";

&ui_print_footer("/", $text{'return_webmin'});
