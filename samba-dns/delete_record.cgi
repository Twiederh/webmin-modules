#!/usr/bin/perl
# Delete a DNS record, with confirmation
require './samba-dns-lib.pl';
&ReadParse();
my $zone = $in{'zone'};
&error($text{'noZone'}) if ($zone eq '');
my $name = defined($in{'name'}) ? $in{'name'} : '';
my $type = $in{'type'};
my $data = $in{'data'};

if (!$in{'confirm'}) {
	&ui_print_header(undef, $text{'delete_title'}, "");
	print "<p>", &text('delete_confirm',
			    &html_escape($name eq '' ? '@' : $name),
			    &html_escape($type),
			    &html_escape($data)), "</p>\n";
	print "<form action=delete_record.cgi method=post>\n";
	print "<input type=hidden name=zone value='", &html_escape($zone), "'>\n";
	print "<input type=hidden name=name value='", &html_escape($name), "'>\n";
	print "<input type=hidden name=type value='", &html_escape($type), "'>\n";
	print "<input type=hidden name=data value='", &html_escape($data), "'>\n";
	print "<input type=hidden name=confirm value=1>\n";
	print "<input type=submit value='", $text{'delete'}, "'>\n";
	print "</form>\n";
	&ui_print_footer("zone.cgi?zone=" . &urlize($zone), $text{'zone_return'});
	}
else {
	my ($rv, $out) = &delete_record($zone, $name, $type, $data);
	if ($rv) {
		&error("<pre>" . &html_escape($out) . "</pre>");
		}
	else {
		&redirect("zone.cgi?zone=" . &urlize($zone));
		}
	}
