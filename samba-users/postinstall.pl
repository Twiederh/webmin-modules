# postinstall.pl
# Run by Webmin after the module was installed or updated. Off the domain
# controller (member server) the module needs some programs that are not
# part of a member server's Samba installation; install the missing ones
# through Webmin's "Software Packages" module.
#
# Webmin loads this file from its own module directory, so the module
# library (which requires its helpers relative to the current directory)
# is not loaded here; only the self-contained samba-ad-auth.pl.

use WebminCore;

my $sad_postinstall_dir = __FILE__;
$sad_postinstall_dir =~ s/\/[^\/]+$//;

sub module_install
{
&init_config();
do "$sad_postinstall_dir/samba-ad-auth.pl";
return if (!defined(&sad_install_missing));
my $m = $config{"mode"} || ""; my $remote = $m eq "remote" ? 1 : $m eq "local" ? 0 : !&sad_is_dc();
eval { &sad_install_missing($remote, 'samba-tool', 'ldbsearch', 'ldbmodify', 'ildap'); };
}

1;
