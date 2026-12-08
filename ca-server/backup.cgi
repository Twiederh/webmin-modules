#!/usr/bin/perl
# Download CA key and certificate as password protected PKCS#12
require './ca-server-lib.pl';
&ReadParse();
&ca_require();
&error_setup($text{'ca_backup_err'});
&error($text{'ca_backup_eshort'}) if (length($in{'pass'}) < 8);
&error($text{'ca_backup_ematch'}) if ($in{'pass'} ne $in{'pass2'});
my ($data, $err) = &ca_backup_p12($in{'pass'});
&error("<pre>" . &html_escape($err) . "</pre>") if (!defined($data));
&webmin_log("backup", "ca");
my $name = &ca_safe_filename(&ca_info()->{'cn'}) . ".p12";
print "Content-Disposition: attachment; filename=\"$name\"\n";
print "Content-Length: ", length($data), "\n";
print "Content-type: application/x-pkcs12\n\n";
print $data;
