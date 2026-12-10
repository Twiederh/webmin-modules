# install_check.pl
do 'acme-cert-lib.pl';

# 1 if acme.sh can be used, 2 once a certificate has been issued
sub is_installed
{
return 0 if (!&ac_acme_installed(\%config));
return (grep { $_->{'issued_key'} } &ac_list_certs()) ? 2 : 1;
}
1;
