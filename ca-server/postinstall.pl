# postinstall.pl
# Run by Webmin after the module was installed or updated (also through
# module-deploy): a running SCEP service still has the old code loaded.
use WebminCore;

sub module_install
{
&init_config();
my $service = 'webmin-ca-scep';
return if (!-r "/etc/systemd/system/$service.service" || !&has_command("systemctl"));
&system_logged("systemctl try-restart $service >/dev/null 2>&1");
}

1;
