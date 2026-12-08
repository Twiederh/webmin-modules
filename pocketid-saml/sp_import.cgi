#!/usr/bin/perl
# Import SP metadata: XML or CUCM's SPMetadata ZIP (one file per node)
require './pocketid-saml-lib.pl';
&ReadParseMime();
&error_setup($text{'sps_import_err'});
my $data = $in{'file'} ne '' ? $in{'file'} : $in{'xml'};
$data =~ /\S/ || &error($text{'sps_import_empty'});
my $sps = &sp_parse_upload($data);
@$sps || &error($text{'sps_import_nothing'});
&ui_print_header(undef, $text{'sps_import'}, "");
&ps_nav('sps');
print "<ul>\n";
foreach my $sp (@$sps) {
	my $old = &sp_by_entity($sp->{'entity_id'});
	my $err = &sp_store($sp);
	&error(&html_escape($err)) if ($err);
	print "<li>", &text($old ? 'sps_import_updated' : 'sps_import_added',
			    "<tt>" . &html_escape($sp->{'entity_id'}) . "</tt>",
			    scalar(@{$sp->{'acs'}})), "</li>\n";
	&webmin_log("import", "sp", $sp->{'entity_id'});
	}
print "</ul>\n";
&ui_print_footer("sps.cgi", $text{'sps_return'});
