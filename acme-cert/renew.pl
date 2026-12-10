#!/usr/bin/perl
# renew.pl -- daily renewal, run by /etc/cron.d/acme-cert outside Webmin.
# Renews every certificate that is due, each with its own credentials.
# acme.sh runs deploy.pl after a successful renewal.
#   renew.pl [--force] [id ...]
use strict;
use warnings;
use FindBin;

our ($AC_CONFIG_DIR, $AC_MODULE_DIR);
$AC_MODULE_DIR = $FindBin::Bin;
$AC_CONFIG_DIR = $ENV{'ACME_CERT_CONFIG_DIR'} || '/etc/webmin/acme-cert';
require "$AC_MODULE_DIR/acme-core.pl";

my $force = 0;
my @ids = grep { $_ eq '--force' ? (($force = 1), 0) : 1 } @ARGV;
my $cfg = &ac_load_config();
my $rv = 0;
foreach my $c (&ac_list_certs()) {
	next if (@ids && !grep { $_ eq $c->{'id'} } @ids);
	next if (!$c->{'issued_main'});
	my ($st, $out) = &ac_renew($cfg, $c, $force, undef);
	&ac_log("$c->{'id'}: $st");
	if ($st eq 'error') {
		$rv = 1;
		my @l = grep { /\S/ } split(/\n/, $out);
		&ac_log("$c->{'id'}:   $_") foreach (@l > 15 ? @l[-15 .. -1] : @l);
		print STDERR "$c->{'id'}: renewal failed\n$out\n";
		}
	}
exit($rv);
