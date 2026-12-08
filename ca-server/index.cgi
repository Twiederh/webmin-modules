#!/usr/bin/perl
# Certificate lists, like the folders of the Microsoft CA console:
# issued, revoked, pending and failed requests
require './ca-server-lib.pl';
&ReadParse();
&ca_require();
&ca_refresh_crl();
my $mode = $in{'mode'} =~ /^(issued|revoked|pending|failed)$/ ? $in{'mode'} : 'issued';
my $ca = &ca_info();

&ui_print_header(&html_escape($ca->{'cn'}), $text{'index_title'}, "", undef, 1, 1);
&ca_nav($mode);

my $idx = &ca_read_index();
my @reqs = &ca_list_requests();
my @rows;

print <<'WM_FILTER_JS';
<script type="text/javascript">
function wm_filter_rows(input) {
	var filter = input.value.toLowerCase();
	var rows = document.querySelectorAll('tr.ui_columns_row, tr.ui_checked_columns');
	for (var i = 0; i < rows.length; i++) {
		rows[i].style.display = (filter === '' ||
			rows[i].textContent.toLowerCase().indexOf(filter) > -1) ? '' : 'none';
		}
	}
</script>
WM_FILTER_JS
print "<p><input type=\"text\" size=40 onkeyup=\"wm_filter_rows(this)\" placeholder=\"",
      $text{'search'}, "\"></p>\n";

my $link = sub {
	my ($r) = @_;
	return "<a href='view_request.cgi?id=$r->{'id'}'>$r->{'id'}</a>";
	};

if ($mode eq 'issued' || $mode eq 'revoked') {
	my @list = grep { $_->{'status'} eq 'issued' && $idx->{$_->{'serial'}} &&
			  (($idx->{$_->{'serial'}}->{'status'} eq 'R') == ($mode eq 'revoked')) } @reqs;
	my @head = ($text{'col_id'}, $text{'col_name'}, $text{'col_template'},
		    $text{'col_serial'}, $text{'col_from'}, $text{'col_to'});
	push(@head, $mode eq 'revoked' ? ($text{'col_revoked'}, $text{'col_reason'})
				       : ($text{'col_source'}));
	print &ui_columns_start(\@head, 100);
	foreach my $r (@list) {
		my $e = $idx->{$r->{'serial'}};
		my $to = &ca_fmt_time($r->{'notafter'});
		$to = "<font color=red>$to</font>" if ($r->{'notafter'} < time());
		my @row = ($link->($r), &html_escape($r->{'cn'} || $r->{'subject'}),
			   &html_escape(&ca_template_name($r->{'template'})),
			   "<a href='view_cert.cgi?serial=$r->{'serial'}'><tt>$r->{'serial'}</tt></a>",
			   &ca_fmt_time($r->{'notbefore'}), $to);
		push(@row, $mode eq 'revoked' ? (&ca_fmt_time($e->{'revoked'}), &ca_reason_name($e->{'reason'}))
					      : ($text{'source_' . ($r->{'source'} || 'web')}));
		print &ui_columns_row(\@row);
		}
	print &ui_columns_end();
	print "<p>", $text{'index_none'}, "</p>\n" if (!@list);
	}
elsif ($mode eq 'pending') {
	my @list = grep { $_->{'status'} eq 'pending' } @reqs;
	print &ui_columns_start([ $text{'col_id'}, $text{'col_name'}, $text{'col_requester'},
				  $text{'col_submitted'}, $text{'col_template'}, '' ], 100);
	foreach my $r (@list) {
		print &ui_columns_row([ $link->($r), &html_escape($r->{'cn'} || $r->{'subject'}),
			&html_escape($r->{'requester'}), &ca_fmt_time($r->{'submitted'}),
			&html_escape(&ca_template_name($r->{'template'})),
			"<a href='view_request.cgi?id=$r->{'id'}'>" . $text{'pending_decide'} . "</a>" ]);
		}
	print &ui_columns_end();
	print "<p>", $text{'index_none'}, "</p>\n" if (!@list);
	}
else {
	my @list = grep { $_->{'status'} eq 'failed' || $_->{'status'} eq 'denied' } @reqs;
	print &ui_columns_start([ $text{'col_id'}, $text{'col_name'}, $text{'col_requester'},
				  $text{'col_submitted'}, $text{'col_status'}, $text{'col_error'} ], 100);
	foreach my $r (@list) {
		print &ui_columns_row([ $link->($r), &html_escape($r->{'cn'} || $r->{'subject'}),
			&html_escape($r->{'requester'}), &ca_fmt_time($r->{'submitted'}),
			$text{'status_' . $r->{'status'}}, &html_escape($r->{'error'}) ]);
		}
	print &ui_columns_end();
	print "<p>", $text{'index_none'}, "</p>\n" if (!@list);
	}

&ui_print_footer("/", $text{'index'});
