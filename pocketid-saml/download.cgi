#!/usr/bin/perl
# Downloads: FederationMetadata.xml and the signing certificate
require './pocketid-saml-lib.pl';
&ReadParse();
if ($in{'what'} eq 'cert') {
	&error($text{'cert_none'}) if (!&cert_exists());
	my $pem = &read_file_contents(&sc_cert_file());
	print "Content-Type: application/x-pem-file\n";
	print "Content-Disposition: attachment; filename=\"pocketid-saml-signing.crt\"\n\n";
	print $pem;
	exit;
	}
my ($xml, $err) = &metadata_xml();
&error(&text('download_err', &html_escape($err))) if ($err);
print "Content-Type: application/xml\n";
print "Content-Disposition: attachment; filename=\"FederationMetadata.xml\"\n\n";
print $xml;
