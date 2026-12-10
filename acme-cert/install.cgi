#!/usr/bin/perl
# install.cgi -- install acme.sh or missing packages
require './acme-cert-lib.pl';
our (%text, %config, %in);
&ReadParse();
&error_setup($text{'install_err'});

my $cb = &ac_stream_start($text{'install_title'});
my ($ok, $err) = (1, undef);
if ($in{'what'} eq 'acme') {
	($ok, $err) = &ac_install_acme(\%config, $cb);
	&ac_write_cron(\%config) if ($ok);
	&webmin_log("install", "acme", $config{'acme_version'});
	}
elsif ($in{'what'} eq 'packages' || $in{'what'} eq 'nginx') {
	my @pkgs = $in{'what'} eq 'nginx' ? ('nginx') : &ac_needed_packages();
	print "</pre>\n";
	if (!@pkgs) { }
	elsif (!&ac_install_packages(@pkgs)) {
		($ok, $err) = (0, &text('issue_nopkgs', join(" ", @pkgs)));
		}
	print "<pre>";
	&webmin_log("install", "packages", join(" ", @pkgs));
	}
&ac_stream_end();
print "<p>", $ok ? &ac_ok($text{'install_done'}) : &ac_bad(&html_escape($err)), "</p>\n";
&ui_print_footer("index.cgi", $text{'index_return'});
