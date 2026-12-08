#!/usr/bin/perl
# Issue or deny a pending request
require './ca-server-lib.pl';
&ReadParse();
&ca_require();
&error_setup($text{'req_err'});
my $r = &ca_get_request($in{'id'}) || &error($text{'req_enotfound'});

if ($in{'deny'}) {
	my $e = &ca_deny($r->{'id'}, $in{'reason'} || $text{'view_req_denied_default'}, $remote_user);
	&error(&html_escape($e)) if ($e);
	&webmin_log("deny", "cert", $r->{'id'});
	&redirect("index.cgi?mode=failed");
	}
else {
	my @sans = grep { $_ ne '' } map { s/^\s+|\s+$//g; $_ } split(/[\r\n]+/, $in{'sans'});
	foreach my $s (@sans) {
		&error(&text('view_req_esan', &html_escape($s))) if (!&ca_valid_san($s));
		}
	my $e = &ca_issue($r->{'id'}, $in{'template'}, \@sans, $remote_user);
	&error(&html_escape($e)) if ($e);
	&webmin_log("issue", "cert", $r->{'id'});
	$r = &ca_get_request($r->{'id'});
	&redirect("view_cert.cgi?serial=$r->{'serial'}&new=1");
	}
