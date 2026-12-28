# postinstall.pl
# Run by Webmin after the module was installed or updated (also through
# module-deploy): a running bridge still has the old code loaded. Units
# written by version 1.0 kept the bridge from writing its login state
# (ProtectSystem=full makes /etc read-only); the missing line is added.
use WebminCore;

sub module_install
{
&init_config();
my $service = 'webmin-pocketid-saml';
my $file = "/etc/systemd/system/$service.service";
return if (!-r $file || !&has_command("systemctl"));
my $unit = &read_file_contents($file);
if ($unit !~ /^ReadWritePaths=/m &&
    $unit =~ /^Environment=POCKETID_SAML_CONFIG=(.+)\/config$/m) {
	my $dir = $1;
	$unit =~ s/^(ProtectSystem=.*\n)/$1ReadWritePaths=$dir\n/m;
	&open_lock_tempfile(my $fh, ">$file");
	&print_tempfile($fh, $unit);
	&close_tempfile($fh);
	&system_logged("systemctl daemon-reload >/dev/null 2>&1");
	}
&system_logged("systemctl try-restart $service >/dev/null 2>&1");
}

1;
