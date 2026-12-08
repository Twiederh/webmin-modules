#!/usr/bin/perl
# Download a certificate, the CA certificate or the CRL.
#   what=cert|ca|crl, serial=..., enc=b64|der
#   cert=1      certificate only (.cer)
#   chain=1     certificate chain as PKCS#7 (.p7b)
#   chain_pem=1 certificate + CA certificate as one PEM file
require './ca-server-lib.pl';
&ReadParse();
&ca_require();
&error_setup($text{'dl_err'});

my $der = $in{'enc'} eq 'der';
my $format = $in{'chain'} ? ($der ? 'p7b_der' : 'p7b') :
	     $in{'chain_pem'} ? 'chain_pem' :
	     $der ? 'der' : 'pem';
$format = $der ? 'der' : 'pem' if ($in{'what'} eq 'crl');
my ($data, $type, $name) = &ca_export($in{'what'}, uc($in{'serial'}), $format);
&error(&html_escape($type)) if (!defined($data));

print "Content-Disposition: attachment; filename=\"$name\"\n";
print "Content-Length: ", length($data), "\n";
print "Content-type: $type\n\n";
print $data;
