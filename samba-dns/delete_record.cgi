#!/usr/bin/perl
# Delete a DNS record, with confirmation
require './samba-dns-lib.pl';
&ReadParse();
my $zone = $in{'zone'};
&error($text{'noZone'}) if ($zone eq '');
my $name = defined($in{'name'}) ? $in{'name'} : '';
my $type = $in{'type'};
my @f = &key_fields($in{'key'});
my $back = "zone.cgi?zone=" . &urlize($zone);

if (!$in{'confirm'}) {
	&ui_print_header(&html_escape($zone), $text{'delete_title'}, "");
	print "<p>", &text('delete_confirm', &html_escape(&fixname($name)), &html_escape($type),
			   &html_escape(&format_data($type, @f))), "</p>\n";
	print "<p><b>", $text{'delete_ns_warn'}, "</b></p>\n" if ($type eq 'NS' && $name eq '');
	print &ui_form_start("delete_record.cgi", "post");
	foreach my $k (qw(zone name type key)) { print &ui_hidden($k, $in{$k}); }
	print &ui_hidden("confirm", 1);
	print "<p>", &ui_checkbox("ptr", 1, $text{'ptr_delete'}, 0), "</p>\n"
		if ($type eq 'A' || $type eq 'AAAA');
	print &ui_form_end([ [ undef, $text{'delete'} ] ]);
	&ui_print_footer($back, $text{'zone_return'});
	}
else {
	my ($rv, $out) = &delete_record($zone, $name, $type, \@f);
	&error(&helper_error($out)) if ($rv);
	&webmin_log('delete', 'record', &fixname($name) . " $type",
		    { 'zone' => $zone, 'data' => &format_data($type, @f) });
	if ($in{'ptr'} && $type =~ /^A(AAA)?$/) {
		my $perr = &sync_ptr($zone, [ $type, $f[0], $name ], undef);
		&error($perr) if ($perr);
		}
	&redirect($back);
	}
