#!/usr/bin/perl
# sync.pl -- standalone script invoked by cron for the automatic UDM -> AD
# DNS sync. Deliberately does NOT use WebminCore (a bare cron process has
# no Webmin session), so it reads the module's config file itself and then
# shares the exact same comparison/apply logic as the CGI pages via
# udm-ad-dns-core.pl.
use strict;
use warnings;
use FindBin;

my $MODULE_DIR = $FindBin::Bin;
my $CONFIG_FILE = '/etc/webmin/udm-ad-dns/config';
my $LOG_FILE = '/etc/webmin/udm-ad-dns/sync.log';

require "$MODULE_DIR/udm-ad-dns-core.pl";

sub load_config
{
my ($file) = @_;
my %cfg;
open(my $fh, '<', $file) or return %cfg;
while (my $line = <$fh>) {
	chomp($line);
	next if ($line =~ /^\s*#/ || $line =~ /^\s*$/);
	if ($line =~ /^([^=]+)=(.*)$/) {
		$cfg{$1} = $2;
		}
	}
close($fh);
return %cfg;
}

my %config = load_config($CONFIG_FILE);

if (!$config{'auto_enabled'}) {
	# Defensive: auto_save.cgi removes the cron file when disabled, but
	# don't do anything destructive if this ever runs anyway.
	exit(0);
	}

&run_sync_and_log(\%config, $LOG_FILE);
exit(0);
