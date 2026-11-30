#!/usr/bin/perl
# Save the automatic-sync schedule and (re)write/remove the cron file
require './udm-ad-dns-lib.pl';
&ReadParse();

my $enabled = $in{'enabled'} ? 1 : 0;
my $interval = $in{'interval'};
$interval = 15 if ($interval !~ /^\d+$/ || $interval < 1);

$config{'auto_enabled'} = $enabled;
$config{'auto_interval'} = $interval;
&save_module_config();

if ($enabled) {
	my $schedule;
	if ($interval < 60) {
		$schedule = "*/$interval * * * *";
		}
	elsif ($interval % 60 == 0) {
		my $hours = $interval / 60;
		$schedule = "0 */$hours * * *";
		}
	else {
		$schedule = "*/$interval * * * *";  # best effort for unusual values
		}
	my $dir = &module_dir();
	my $line = "$schedule root cd $dir && ./sync.pl >/dev/null 2>&1\n";
	if (open(my $fh, '>', &cron_file())) {
		print $fh "# Managed by the Webmin 'udm-ad-dns' module -- do not edit by hand,\n";
		print $fh "# changes are overwritten whenever the schedule is saved.\n";
		print $fh $line;
		close($fh);
		}
	else {
		&error(&text('cron_write_failed', &cron_file(), $!));
		}
	}
else {
	unlink(&cron_file()) if (-e &cron_file());
	}

&redirect("index.cgi?view=auto");
