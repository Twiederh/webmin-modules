#!/usr/bin/perl
# deploy.pl <id> [config dir] -- acme.sh "reloadcmd" of every certificate. Runs after the
# certificate files were copied to deploy_dir: reloads nginx, runs the
# certificate's own reload command and restarts Webmin if it uses it
# (not when started from a Webmin page, which restarts Webmin itself).
use strict;
use warnings;
use FindBin;

our ($AC_CONFIG_DIR, $AC_MODULE_DIR);
$AC_MODULE_DIR = $FindBin::Bin;
my $id = shift(@ARGV);
$AC_CONFIG_DIR = $ARGV[0] && -d $ARGV[0] ? $ARGV[0] : '/etc/webmin/acme-cert';
require "$AC_MODULE_DIR/acme-core.pl";
my $cfg = &ac_load_config();
my $c = &ac_get_cert($id);
if (!$c) {
	print STDERR "acme-cert: unknown certificate $id\n";
	exit(1);
	}
my ($ok, $err) = &ac_deploy($cfg, $c, sub { print $_[0] });
&ac_log("$id: deployed" . ($ok ? "" : " with errors: $err"));
print STDERR "$err\n" if (!$ok);
exit($ok ? 0 : 1);
