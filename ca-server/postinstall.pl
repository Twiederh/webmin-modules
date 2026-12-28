# postinstall.pl
# Run by Webmin after the module was installed or updated (also through
# module-deploy): running services still have the old code loaded.
use WebminCore;

sub module_install
{
&init_config();
return if (!&has_command("systemctl"));
foreach my $service ('webmin-ca-scep', 'webmin-ca-enroll') {
	next if (!-r "/etc/systemd/system/$service.service");
	&system_logged("systemctl try-restart $service >/dev/null 2>&1");
	}
}

1;
