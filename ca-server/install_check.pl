# install_check.pl
do 'ca-server-lib.pl';

# 1 if openssl is available, 2 once the CA has been created
sub is_installed
{
return 0 if (!&has_command($config{'openssl'} || 'openssl'));
return &ca_exists() ? 2 : 1;
}
1;
