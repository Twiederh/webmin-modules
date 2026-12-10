# postinstall.pl
# Run by Webmin after the module was installed or updated (also through
# module-deploy): installs acme.sh system-wide if it is missing and
# (re)writes the cron job, whose path points into the module directory.
#
# Webmin runs this in the context of the installing module (e.g. "acl"),
# so %config and save_module_config() belong to that module: this file
# reads and writes /etc/webmin/acme-cert/config itself. The core library
# is loaded through the path of this file.

use WebminCore;

my $ac_postinstall_dir = __FILE__;
$ac_postinstall_dir =~ s/\/[^\/]+$//;

sub module_install
{
&init_config();
our ($AC_CONFIG_DIR, $AC_MODULE_DIR);
$AC_CONFIG_DIR = ($config_directory || '/etc/webmin') . '/acme-cert';
$AC_MODULE_DIR = $ac_postinstall_dir;
do "$ac_postinstall_dir/acme-core.pl";
return if (!defined(&ac_install_acme));
my $file = "$AC_CONFIG_DIR/config";
my %cfg;
&read_file($file, \%cfg);
if (!defined($cfg{'cron_min'}) || $cfg{'cron_min'} eq '') {
	$cfg{'cron_min'} = int(rand(60));
	&lock_file($file);
	&write_file($file, \%cfg);
	&unlock_file($file);
	}
eval {
	if (!&ac_acme_installed(\%cfg)) {
		if (!&ac_which('curl') && !&ac_which('wget') && &foreign_check('software')) {
			&foreign_require('software', 'software-lib.pl');
			&software::update_system_install('curl')
				if (defined(&software::update_system_install) && $software::update_system);
			}
		&ac_install_acme(\%cfg, undef);
		}
	&ac_write_cron(\%cfg);
	};
}

1;
