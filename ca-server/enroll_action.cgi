#!/usr/bin/perl
# Steps of the setup: script for the domain controller, keytab, check of the
# connection to Active Directory, certificate of the service
require './ca-server-lib.pl';
# only the form with the upload is sent as form-data
($ENV{'CONTENT_TYPE'} || '') =~ /^multipart\/form-data/i ? &ReadParseMime() : &ReadParse();
&ca_require();
&error_setup($text{'enroll_err'});
&error($text{'enroll_notready'}) if (grep { $_ eq 'config' } &enroll_missing());

if ($in{'script'}) {
	my $s = &enroll_setup_script($module_root_directory);
	&error($text{'enroll_escript'}) if (!defined($s));
	&webmin_log("script", "enroll");
	print "Content-Disposition: attachment; filename=\"webmin-ca-ad-setup.py\"\n";
	print "Content-Length: ", length($s), "\n";
	print "Content-type: text/x-python\n\n";
	print $s;
	exit;
	}
elsif ($in{'upload'}) {
	&error($text{'enroll_ekeytab_none'}) if (!length($in{'keytab'}));
	my $e = &enroll_save_keytab($in{'keytab'});
	&error($e eq 'format' ? $text{'enroll_ekeytab'} : &text('enroll_ekeytab_princ', &html_escape($e))) if ($e);
	&service_action(&enroll_service(), 'restart') if (&service_active(&enroll_service()));
	&webmin_log("keytab", "enroll");
	}
elsif ($in{'tls'}) {
	my $e = &enroll_tls_create($remote_user);
	&error("<pre>" . &html_escape($e) . "</pre>") if ($e);
	&webmin_log("tls", "enroll");
	}
elsif ($in{'check'}) {
	&ui_print_header(undef, $text{'enroll_check'}, "");
	&ca_nav('enroll');
	unlink(&enroll_path('ccache'));
	my ($r, $err) = &enroll_ldap(&enroll_base_dn(), 'sub',
		'(sAMAccountName=' . &enroll_filter(&enroll_account()) . ')', 'servicePrincipalName');
	if (!$r || !@$r) {
		print "<p><font color=red><b>", $text{'enroll_check_fail'}, "</b></font></p><pre>",
		      &html_escape($err || ''), "</pre>\n";
		}
	else {
		print "<p><font color=green><b>", &text('enroll_check_ok', &html_escape($r->[0]->{'dn'})),
		      "</b></font></p>\n";
		my $spn = 'HTTP/' . $config{'enroll_fqdn'};
		print "<p><font color=red>", &text('enroll_check_spn', &html_escape($spn)), "</font></p>\n"
			if (!grep { lc($_) eq lc($spn) } @{$r->[0]->{'serviceprincipalname'} || []});
		}
	&ui_print_footer("enroll.cgi", $text{'enroll_title'});
	exit;
	}
&redirect("enroll.cgi");
