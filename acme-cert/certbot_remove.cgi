#!/usr/bin/perl
# certbot_remove.cgi -- stop certbot's renewal and uninstall the pipx
# installation (with plugins such as certbot-dns-kasserver). Certificates
# under /etc/letsencrypt are kept. Packages of the distribution are removed too.
require './acme-cert-lib.pl';
our (%text, %config, %in);
&ReadParse();
&error_setup($text{'certbot_remove_err'});
my $s = &ac_certbot_status();
my @certs = &ac_certbot_certs();

my @steps;
push(@steps, &text('certbot_step_timer', "<tt>$_</tt>")) foreach (@{$s->{'timers'} || []});
push(@steps, &text('certbot_step_crond', "<tt>$s->{'crond'}</tt>")) if ($s->{'crond'});
push(@steps, $text{'certbot_step_crontab'}) if (@{$s->{'cronlines'} || []});
push(@steps, &text('certbot_step_pipx', "<tt>" . join(" ", @{$s->{'pipx_pkgs'}}) . "</tt>")) if ($s->{'pipx'});
push(@steps, &text('certbot_step_pkg', "<tt>" . &html_escape($s->{'pkg'}) . "</tt>")) if ($s->{'pkg'});
my $msg = $text{'certbot_remove_rusure'} . "<ul>" . join("", map { "<li>$_</li>" } @steps) . "</ul>";
$msg .= &ac_warn_html(&text('certbot_remove_left', scalar(@certs))) . "<br>" if (@certs);
$msg .= $text{'certbot_remove_keep'};
&ac_confirm("certbot_remove.cgi", $text{'certbot_remove_title'}, $msg, $text{'certbot_remove'}, {});

my $cb = &ac_stream_start($text{'certbot_remove_title'});
foreach my $t (@{$s->{'timers'} || []}) {
	&ac_run(undef, undef, $cb, 'systemctl', 'disable', '--now', $t);
	}
if ($s->{'crond'}) {
	my $bak = "$module_config_directory/cron.d-certbot.bak";
	rename($s->{'crond'}, $bak) || system('mv', $s->{'crond'}, $bak);
	print &html_escape(&text('certbot_moved', $s->{'crond'}, $bak)), "\n";
	}
if (@{$s->{'cronlines'} || []}) {
	my ($rc, $tab) = &ac_run(undef, undef, undef, 'crontab', '-l', '-u', 'root');
	if ($rc == 0) {
		&ac_write_file("$module_config_directory/crontab-root.bak", $tab, 0600);
		my $new = join("", map { "$_\n" } grep { !/certbot/ || /^\s*#/ } split(/\n/, $tab));
		my $tmp = &transname();
		&ac_write_file($tmp, $new, 0600);
		&ac_run(undef, undef, $cb, 'crontab', '-u', 'root', $tmp);
		unlink($tmp);
		print &html_escape(&text('certbot_crontab_done', "$module_config_directory/crontab-root.bak")), "\n";
		}
	}
if ($s->{'pipx'}) {
	foreach my $p (@{$s->{'pipx_pkgs'}}) {
		&ac_run(undef, undef, $cb, $s->{'pipx'}, 'uninstall', $p);
		}
	}
my $pkgerr;
if ($s->{'pkgs'}) {
	my ($rc) = $s->{'pkgtool'} eq 'apt'
		? &ac_run({ 'DEBIAN_FRONTEND' => 'noninteractive' }, undef, $cb,
			  'apt-get', '-y', 'remove', @{$s->{'pkgs'}})
		: &ac_run(undef, undef, $cb, $s->{'pkgtool'}, '-y', 'remove', @{$s->{'pkgs'}});
	$pkgerr = $rc != 0;
	}
&ac_stream_end();
&webmin_log("remove", "certbot");
print "<p>", ($pkgerr ? &ac_bad(&text('certbot_remove_pkgfail', "<tt>" . &html_escape($s->{'pkg'}) . "</tt>"))
		      : &ac_ok($text{'certbot_removed'})), "</p>\n";
# nothing of certbot left: its tab is gone, so back to the overview
&ui_print_footer(&ac_certbot_present() ? ("certbot.cgi", $text{'certbot_return'})
					 : ("index.cgi", $text{'index_return'}));
