#!/usr/bin/perl
# issue.cgi -- issue (or renew) a certificate and install it, with the
# output of acme.sh shown while it runs
require './acme-cert-lib.pl';
our (%text, %config, %in, $ac_samba_restarted);
&ReadParse();
&error_setup($text{'issue_err'});
my $c = &ac_get_cert($in{'id'}) || &error($text{'edit_egone'});

my $cb = &ac_stream_start($text{'issue_title'});
print "</pre><p>", &text('issue_doing', "<tt>" . &html_escape(join(", ", &ac_domains($c))) . "</tt>"),
      "</p><pre style='white-space:pre-wrap'>";

my $ok = 1;
my $err;
# Missing programs (nginx, socat, curl) first
my @pkgs = &ac_needed_packages();
if (@pkgs) {
	print "</pre><p><b>", &text('issue_pkgs', join(" ", @pkgs)), "</b></p>\n";
	if (!&ac_install_packages(@pkgs)) {
		($ok, $err) = (0, &text('issue_nopkgs', join(" ", @pkgs)));
		}
	@pkgs = &ac_needed_packages();
	($ok, $err) = (0, &text('issue_nopkgs', join(" ", @pkgs))) if ($ok && @pkgs);
	print "<pre style='white-space:pre-wrap'>";
	}
# acme.sh itself
if ($ok && !&ac_acme_installed(\%config)) {
	print "</pre><p><b>$text{'issue_acme'}</b></p><pre style='white-space:pre-wrap'>";
	($ok, $err) = &ac_install_acme(\%config, $cb);
	}
if ($ok) {
	print "</pre><p><b>$text{'issue_run'}</b></p><pre style='white-space:pre-wrap'>";
	($ok, $err) = &ac_issue(\%config, $c, $in{'force'} ? 1 : 0, $cb, 1);
	}
my ($restart, @serr) = (0);
if ($ok) {
	print "</pre><p><b>$text{'issue_sync'}</b></p><pre style='white-space:pre-wrap'>";
	($restart, @serr) = &ac_sync_all($cb);
	# the certificate itself changed: Webmin must load it again
	$restart = 1 if ($c->{'webmin'});
	if ($c->{'samba'} && !$ac_samba_restarted && &ac_samba_present(\%config)) {
		my ($sok, $serr) = &ac_samba_restart($cb);
		push(@serr, $serr) if (!$sok);
		}
	}
&ac_stream_end();

if ($ok && !@serr) {
	print "<p>", &ac_ok($text{'issue_done'}), "</p>\n";
	}
elsif ($ok) {
	print "<p>", &ac_bad($text{'issue_done_warn'}), "</p>\n";
	print "<pre>", &html_escape($_), "</pre>\n" foreach (@serr);
	}
else {
	print "<p>", &ac_bad(&html_escape($err)), "</p>\n";
	print "<p>$text{'issue_hint_dns'}</p>\n" if (($c->{'challenge'} || '') eq 'dns');
	print "<p>$text{'issue_hint_http'}</p>\n" if (($c->{'challenge'} || '') ne 'dns');
	}
foreach my $cf (&ac_nginx_conflicts(\%config)) {
	print "<p>", &ac_warn_html(&text('index_conflict', "<tt>" . &html_escape($cf->[1]) . "</tt>",
					 "<tt>" . &html_escape($cf->[0]) . "</tt>")), "</p>\n";
	}
if ($ok && $c->{'nginx'}) {
	my ($d) = grep { !/\*/ } &ac_domains($c);
	print "<p>", &text('issue_url', "<a href='https://$d/' target=_top>https://" .
				&html_escape($d) . "/</a>"), "</p>\n" if ($d);
	}
print "<p>$text{'issue_restart'}</p>\n" if ($restart);
&webmin_log("issue", "cert", $c->{'id'}, { 'ok' => $ok ? 1 : 0 });
&ui_print_footer("index.cgi", $text{'index_return'});
&ac_restart_webmin_later() if ($restart);
