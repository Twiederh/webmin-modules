#!/usr/bin/perl
# Create the self-signed root CA
require './ca-server-lib.pl';
&ReadParse();
&error_setup($text{'setup_err'});
&error($text{'setup_exists'}) if (&ca_exists());

my %dn;
foreach my $f (@DN_FIELDS) {
	$dn{$f} = $in{$f};
	$dn{$f} =~ s/^\s+|\s+$//g;
	&error(&text('setup_ebad', $text{"dn_$f"})) if ($dn{$f} =~ /[\r\n]/);
	}
&error($text{'setup_ecn'}) if ($dn{'CN'} eq '');
&error($text{'setup_ec'}) if ($dn{'C'} ne '' && $dn{'C'} !~ /^[A-Za-z]{2}$/);
$dn{'C'} = uc($dn{'C'});
&error($text{'setup_eyears'}) if ($in{'years'} !~ /^\d+$/ || $in{'years'} < 1 || $in{'years'} > 50);
&error($text{'setup_ekeytype'}) if ($in{'keytype'} !~ /^(rsa2048|rsa3072|rsa4096|ec256|ec384)$/);

my $err = &ca_create('dn' => \%dn, 'keytype' => $in{'keytype'}, 'md' => $in{'md'},
		     'days' => int($in{'years'} * 365.25), 'scep' => $in{'scep'});
&error("<pre>" . &html_escape($err) . "</pre>") if ($err);
&webmin_log("create", "ca", $dn{'CN'});
&redirect("ca.cgi");
