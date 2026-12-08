#!/usr/bin/perl
# udm-ad-dns-lib.pl
# Webmin CGI-context wrapper around udm-ad-dns-core.pl.

BEGIN { push(@INC, ".."); };
use WebminCore;
&init_config();
require './wm-buttons.pl';
require './udm-ad-dns-core.pl';

our (%text, %config, %in);

# The module's on-disk config directory (fixed Webmin convention), used for
# the cron file and to point the standalone sync.pl script at the same
# config file WebminCore just loaded into %config.
sub module_config_dir { return '/etc/webmin/udm-ad-dns'; }
sub cron_file { return '/etc/cron.d/udm-ad-dns-sync'; }
sub log_file { return &module_config_dir() . '/sync.log'; }

# Directory this module is actually installed in, determined at runtime so
# the generated cron line always points at the right place regardless of
# how/where the .wbm.gz was installed.
sub module_dir
{
require Cwd;
my $dir = Cwd::abs_path('.');
return $dir;
}

sub tail_log
{
my ($n) = @_;
$n ||= 50;
my $file = &log_file();
return () if (!-e $file);
open(my $fh, '<', $file) or return ();
my @lines = <$fh>;
close($fh);
return @lines > $n ? @lines[-$n .. -1] : @lines;
}

1;
