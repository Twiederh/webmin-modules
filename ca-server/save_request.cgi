#!/usr/bin/perl
# Store a submitted CSR as a request and optionally issue it right away
require './ca-server-lib.pl';
&ReadParseMime();
&ca_require();
&error_setup($text{'req_err'});

my $data = $in{'csrfile'} ne '' ? $in{'csrfile'} : $in{'csr'};
&error($text{'req_enone'}) if (!defined($data) || $data !~ /\S/);
my ($pem, $err) = &ca_normalize_csr($data);
&error($text{'req_einvalid'} . "<pre>" . &html_escape($err) . "</pre>") if (!$pem);
my $info = &ca_csr_info($pem);
&error($text{'req_esig'}) if (!$info->{'valid'});
my $t = &ca_get_template($in{'template'}) || &error($text{'req_etemplate'});

my $r = &ca_new_request($pem, 'source' => 'web', 'requester' => $remote_user,
			'template' => $t->{'id'});
&webmin_log("request", "cert", $r->{'id'});
if ($in{'issue'}) {
	my $e = &ca_issue($r->{'id'}, $t->{'id'}, [ &ca_default_sans($r, $t) ], $remote_user);
	&error(&html_escape($e)) if ($e);
	&webmin_log("issue", "cert", $r->{'id'});
	$r = &ca_get_request($r->{'id'});
	&redirect("view_cert.cgi?serial=$r->{'serial'}&new=1");
	}
else {
	&redirect("view_request.cgi?id=$r->{'id'}");
	}
