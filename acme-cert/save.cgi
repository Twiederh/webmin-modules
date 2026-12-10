#!/usr/bin/perl
# save.cgi -- save a certificate (and optionally issue it right away)
require './acme-cert-lib.pl';
our (%text, %config, %in, @AC_DNS);
&ReadParse();
&error_setup($text{'save_err'});

if ($in{'delete'}) {
	&redirect("delete.cgi?id=" . &urlize($in{'id'}));
	exit;
	}

my ($c, $oldcred);
if ($in{'new'}) {
	$c = { };
	$oldcred = {};
	}
else {
	$c = &ac_get_cert($in{'id'}) || &error($text{'edit_egone'});
	$oldcred = &ac_get_cred($c->{'id'});
	}

# Domains
my @domains;
my %seen;
foreach my $d (split(/[\s,;]+/, lc($in{'domains'}))) {
	next if ($d eq '' || $seen{$d}++);
	&ac_valid_domain($d) || &error(&text('save_edomain', &html_escape($d)));
	push(@domains, $d);
	}
@domains || &error($text{'save_enodomains'});
@domains <= 100 || &error($text{'save_etoomany'});
$c->{'domains'} = join(" ", @domains);
$c->{'name'} = $in{'name'};
$c->{'name'} =~ s/[\r\n]//g;

# Challenge
$c->{'challenge'} = $in{'challenge'} eq 'dns' ? 'dns' : 'http';
my %cred;
if ($c->{'challenge'} eq 'http') {
	&error($text{'save_ewildcard'}) if (grep { /^\*/ } @domains);
	$c->{'http_mode'} = $in{'http_mode'} =~ /^(nginx|standalone|webroot)$/ ? $1 : 'nginx';
	if ($c->{'http_mode'} eq 'webroot') {
		$in{'webroot_path'} =~ /^\/\S+$/ && -d $in{'webroot_path'} ||
			&error($text{'save_ewebroot'});
		$c->{'webroot_path'} = $in{'webroot_path'};
		}
	%cred = %$oldcred;
	}
else {
	my $hook = $in{'dns'};
	my $prov = &ac_dns_provider($hook);
	if (!$prov) {
		$hook = $in{'dns_other'};
		$hook =~ s/^\s+|\s+$//g;
		$hook = "dns_$hook" if ($hook ne '' && $hook !~ /^dns_/);
		$hook =~ /^dns_[a-z0-9_]+$/i || &error($text{'save_ehook'});
		}
	my $same = ($c->{'dns'} || '') eq $hook;
	if ($prov) {
		foreach my $f (@{$prov->[2]}) {
			my ($var, $secret) = @$f;
			my $v = $in{"cred_${hook}_$var"};
			$v =~ s/^\s+|\s+$//g;
			$v = $oldcred->{$var} if ($secret && $v eq '' && $same);
			$v =~ /[\r\n]/ && &error(&text('save_ecred', $var));
			$cred{$var} = $v if (defined($v) && $v ne '');
			}
		my @secret = grep { $_->[1] } @{$prov->[2]};
		$cred{$secret[0]->[0]} || &error(&text('save_enocred', $secret[0]->[0])) if (@secret);
		}
	else {
		if ($in{'cred_other'} =~ /\S/) {
			foreach my $l (split(/\r?\n/, $in{'cred_other'})) {
				next if ($l !~ /\S/ || $l =~ /^\s*#/);
				$l =~ /^\s*(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*?)\s*$/ ||
					&error(&text('save_ecredline', &html_escape($l)));
				my ($k, $v) = ($1, $2);
				$v =~ s/^(["'])(.*)\1$/$2/;
				$cred{$k} = $v;
				}
			}
		elsif ($same) {
			%cred = %$oldcred;
			}
		}
	$c->{'dns'} = $hook;
	if ($in{'dnssleep_def'}) { $c->{'dnssleep'} = ''; }
	else {
		$in{'dnssleep'} =~ /^\d+$/ && $in{'dnssleep'} <= 3600 || &error($text{'save_esleep'});
		$c->{'dnssleep'} = $in{'dnssleep'};
		}
	}

$c->{'keylength'} = $in{'keylength'} =~ /^(ec-256|ec-384|2048|3072|4096)$/ ? $1 : 'ec-256';
$c->{'staging'} = $in{'staging'} ? 1 : 0;
$c->{'webmin'} = $in{'webmin'} ? 1 : 0;
$c->{'nginx'} = $in{'nginx'} ? 1 : 0;
$in{'reload_cmd'} =~ /[\r\n]/ && &error($text{'save_ecmd'});
$c->{'reload_cmd'} = $in{'reload_cmd'};
$c->{'reload_cmd'} =~ s/^\s+|\s+$//g;
$c->{"nginx"} && $c->{"challenge"} eq "http" && $c->{"http_mode"} eq "standalone" &&
	&error($text{"save_estandalone"});

# A domain may be served by nginx for one certificate only
if ($c->{'nginx'} || ($c->{'challenge'} eq 'http' && $c->{'http_mode'} eq 'nginx')) {
	foreach my $o (&ac_nginx_certs()) {
		next if ($c->{'id'} && $o->{'id'} eq $c->{'id'});
		my %od = map { $_ => 1 } &ac_domains($o);
		foreach my $d (@domains) {
			&error(&text('save_edup', &html_escape($d), &html_escape($o->{'name'} || $o->{'id'})))
				if ($od{$d});
			}
		}
	}

$c->{'id'} ||= &ac_new_id($domains[0]);
&lock_file(&ac_certs_dir() . "/$c->{'id'}.conf");
if ($c->{'webmin'}) {
	# only one certificate can be Webmin's
	foreach my $o (&ac_list_certs()) {
		next if ($o->{'id'} eq $c->{'id'} || !$o->{'webmin'});
		$o->{'webmin'} = 0;
		&ac_save_cert($o);
		}
	}
&ac_save_cert($c) || &error("$!");
&ac_save_cred($c->{'id'}, \%cred) || &error("$!");
&unlock_file(&ac_certs_dir() . "/$c->{'id'}.conf");
&webmin_log($in{'new'} ? "create" : "modify", "cert", $c->{'id'}, { 'domains' => $c->{'domains'} });

if ($in{'issue'}) {
	&redirect("issue.cgi?id=" . &urlize($c->{'id'}));
	exit;
	}

# Without new issue: nginx, Webmin and cron follow the changed flags
my ($restart, @err) = &ac_sync_all();
&error(join("<br>", map { "<pre>" . &html_escape($_) . "</pre>" } @err)) if (@err);
&ac_restart_webmin_later() if ($restart);
&redirect("index.cgi");
