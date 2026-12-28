#!/usr/bin/perl
# Delete several DNS records at once, with confirmation
require './samba-dns-lib.pl';
&ReadParse();
my $zone = $in{'zone'};
&error($text{'noZone'}) if ($zone eq '');

my @sel = defined($in{'sel'}) ? split(/\0/, $in{'sel'}) : ();

if (!@sel) {
	&ui_print_header(undef, $text{'delete_selected_title'}, "");
	print "<p>", $text{'none_selected'}, "</p>\n";
	&ui_print_footer("zone.cgi?zone=" . &urlize($zone), $text{'zone_return'});
	exit;
	}

my @entries;
foreach my $s (@sel) {
	my ($name, $type, $key) = split(/ /, $s, 3);
	my @f = &key_fields($key);
	push(@entries, { 'name' => &un_urlize($name), 'type' => $type, 'fields' => \@f,
			 'data' => &format_data($type, @f) });
	}

if (!$in{'confirm'}) {
	&ui_print_header(undef, $text{'delete_selected_title'}, "");
	print "<p>", &text('delete_selected_confirm', scalar(@entries)), "</p>\n";
	print &ui_columns_start([ $text{'rec_name'}, $text{'rec_type'}, $text{'rec_data'} ]);
	foreach my $e (@entries) {
		print &ui_columns_row([
			&html_escape($e->{'name'} eq '' ? '@' : $e->{'name'}),
			&html_escape($e->{'type'}), &html_escape($e->{'data'}),
			]);
		}
	print &ui_columns_end();
	print "<form action=delete_selected.cgi method=post>\n";
	print "<input type=hidden name=zone value='", &html_escape($zone), "'>\n";
	foreach my $s (@sel) {
		print "<input type=hidden name=sel value='", &html_escape($s), "'>\n";
		}
	print "<input type=hidden name=confirm value=1>\n";
	print "<input type=submit value='", $text{'delete'}, "'>\n";
	print "</form>\n";
	&ui_print_footer("zone.cgi?zone=" . &urlize($zone), $text{'zone_return'});
	}
else {
	&ui_print_header(undef, $text{'delete_selected_title'}, "");
	print &ui_columns_start([ $text{'rec_name'}, $text{'rec_type'}, $text{'rec_data'}, $text{'result'} ]);
	foreach my $e (@entries) {
		my ($rv, $out) = &delete_record($zone, $e->{'name'}, $e->{'type'}, $e->{'fields'});
		&webmin_log('delete', 'record', &fixname($e->{'name'}) . " $e->{'type'}",
			    { 'zone' => $zone, 'data' => $e->{'data'} }) if (!$rv);
		my $result = $rv ?
			"<span style='color:#c00'>" . $text{'failed'} . "</span>: " . &helper_error($out) :
			"<span style='color:#080'>" . $text{'ok'} . "</span>";
		print &ui_columns_row([
			&html_escape($e->{'name'} eq '' ? '@' : $e->{'name'}),
			&html_escape($e->{'type'}), &html_escape($e->{'data'}), $result,
			]);
		}
	print &ui_columns_end();
	&ui_print_footer("zone.cgi?zone=" . &urlize($zone), $text{'zone_return'});
	}
