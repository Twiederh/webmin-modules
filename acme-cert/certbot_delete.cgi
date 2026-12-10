#!/usr/bin/perl
# certbot_delete.cgi -- delete one certbot certificate
require './acme-cert-lib.pl';
our (%text, %config, %in);
&ReadParse();
&error_setup($text{'certbot_delete_err'});
$in{'name'} =~ /^[\w.\-]+$/ || &error($text{'certbot_ename'});
my ($cb) = grep { $_->{'name'} eq $in{'name'} } &ac_certbot_certs();
$cb || &error($text{'certbot_ename'});
my @refs = &ac_certbot_refs($cb->{'name'});
my $cov = &ac_covered_by(@{$cb->{'names'}});

&ac_confirm("certbot_delete.cgi", $text{'certbot_delete_title'},
	&text('certbot_delete_rusure', "<tt>" . &html_escape($cb->{'name'}) . "</tt>",
	      &html_escape(join(", ", @{$cb->{'names'}}))) .
	($cov ? "" : "<br>" . &ac_warn_html($text{'certbot_delete_notreplaced'})) .
	(@refs ? "<br>" . &ac_bad($text{'certbot_delete_refs'}) . "<br>" .
		 join("<br>", map { "<tt>" . &html_escape($_) . "</tt>" } @refs) : ""),
	$text{'certbot_delete'}, { 'name' => $cb->{'name'} });

my $cbk = &ac_stream_start($text{'certbot_delete_title'});
my $le = &ac_le_dir();
my $ok;
if (my $bin = &ac_certbot_bin()) {
	my ($rc) = &ac_run(undef, undef, $cbk, $bin, 'delete', '--cert-name', $cb->{'name'}, '--non-interactive');
	$ok = $rc == 0;
	}
else {
	# certbot is gone already: remove its files by hand
	unlink("$le/renewal/$cb->{'name'}.conf");
	system('rm', '-rf', "$le/live/$cb->{'name'}", "$le/archive/$cb->{'name'}");
	$ok = !-e "$le/renewal/$cb->{'name'}.conf";
	}
&ac_stream_end();
&webmin_log("delete", "certbot", $cb->{'name'});
print "<p>", $ok ? &ac_ok($text{'certbot_deleted'}) : &ac_bad($text{'certbot_delete_err'}), "</p>\n";
&ui_print_footer("certbot.cgi", $text{'certbot_return'});
