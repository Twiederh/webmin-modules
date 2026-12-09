#!/usr/bin/perl
# Sign out of the domain: destroy this Webmin user's Kerberos ticket
require './samba-users-lib.pl';
&ReadParse();
my $princ = &sad_logged_in();
&sad_logout();
&webmin_log('logout', 'domain', $princ) if ($princ);
&redirect("login.cgi");
