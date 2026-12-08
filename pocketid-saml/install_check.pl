# install_check.pl
do 'pocketid-saml-lib.pl';

# 1 if xmlsec1 and openssl are available, 2 once the bridge is set up
sub is_installed
{
return 0 if (!&has_command(&sc_xmlsec()) || !&has_command(&sc_openssl()));
return &sc_problems() ? 1 : 2;
}
1;
