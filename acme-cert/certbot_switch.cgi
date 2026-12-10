#!/usr/bin/perl
# certbot_switch.cgi -- point everything that uses a certbot certificate
# at the certificate of this module that replaces it: nginx sites are
# rewritten, Webmin and Samba get the certificate through their options.
require './acme-cert-lib.pl';
our (%text, %config, %in);
&ReadParse();
&error_setup($text{'switch_err'});
$in{'name'} =~ /^[\w.\-]+$/ || &error($text{'certbot_ename'});
my ($cb) = grep { $_->{'name'} eq $in{'name'} } &ac_certbot_certs();
$cb || &error($text{'certbot_ename'});
my $c = &ac_covered_by(@{$cb->{'names'}}) || &error($text{'certbot_delete_notreplaced'});
my $p = &ac_cert_paths(\%config, $c);
-s $p->{'fullchain'} && -s $p->{'key'} || &error($text{'switch_enofiles'});

my $le = &ac_le_dir();
my $smb = &ac_samba_present(\%config) ? &ac_samba_conf(\%config) : '';
my (@nginx, @webmin, @samba, @other);
foreach my $f (&ac_certbot_refs($cb->{'name'})) {
	my $live = index(&ac_read_file($f), "$le/live/$cb->{'name'}/") >= 0;
	my $nd = &ac_nginx_dir();
	if ($f =~ /^\Q$nd\E\// && $live) { push(@nginx, $f); }
	elsif ($f eq ($ENV{'MINISERV_CONFIG'} || "$config_directory/miniserv.conf") ||
	       $f eq '/etc/webmin/miniserv.conf') { push(@webmin, $f); }
	elsif ($smb && $f eq $smb) { push(@samba, $f); }
	else { push(@other, $f); }
	}
my $tt = sub { join("<br>", map { "<tt>" . &html_escape($_) . "</tt>" } @_) };
my $cname = "<tt>" . &html_escape($c->{'name'} || $c->{'id'}) . "</tt>";
my @steps;
push(@steps, &text('switch_step_nginx', $tt->(@nginx))) if (@nginx);
push(@steps, &text('switch_step_webmin', $cname)) if (@webmin);
push(@steps, &text('switch_step_samba', "<tt>" . &html_escape($smb) . "</tt>")) if (@samba);
&error($text{'switch_nothing'} . (@other ? "<br>" . $text{'switch_other'} . "<br>" . $tt->(@other) : ""))
	if (!@steps);

&ac_confirm("certbot_switch.cgi", $text{'switch_title'},
	&text('switch_rusure', "<tt>" . &html_escape($cb->{'name'}) . "</tt>", $cname) .
	"<ul>" . join("", map { "<li>$_</li>" } @steps) . "</ul>" .
	(@other ? $text{'switch_other'} . "<br>" . $tt->(@other) : "") .
	((grep { /webmin-le-sync\.sh$/ } @other) ? "<br>" . $text{'switch_freeradius'} : ""),
	$text{'switch_ok'}, { 'name' => $cb->{'name'} });

my $out = &ac_stream_start($text{'switch_title'});
my @err;
if (@nginx) {
	my ($changed, $err) = &ac_certbot_switch_nginx(\%config, $cb->{'name'}, $c, $out);
	push(@err, $err) if ($err);
	print &html_escape(&text('switch_changed', $_)), "\n" foreach (@$changed);
	}
# nginx failed: leave Webmin and Samba as they are, too
if (!@err && (@webmin || @samba)) {
	foreach my $o (&ac_list_certs()) {
		my $ch = 0;
		if ($o->{'id'} eq $c->{'id'}) {
			$o->{'webmin'} = 1, $ch = 1 if (@webmin && !$o->{'webmin'});
			$o->{'samba'} = 1, $ch = 1 if (@samba && !$o->{'samba'});
			}
		else {
			$o->{'webmin'} = 0, $ch = 1 if (@webmin && $o->{'webmin'});
			$o->{'samba'} = 0, $ch = 1 if (@samba && $o->{'samba'});
			}
		&ac_save_cert($o) if ($ch);
		}
	}
my ($restart, @serr) = &ac_sync_all($out);
push(@err, @serr);
&ac_stream_end();
&webmin_log("switch", "certbot", $cb->{'name'}, { 'cert' => $c->{'id'} });

my $nginx_failed = @nginx && @err && $err[0] =~ /nginx -t/;
print "<p>", ($nginx_failed ? &ac_bad($text{'switch_failed'}) : @err ? &ac_bad($text{'switch_done_warn'})
	      : &ac_ok($text{'switch_done'})), "</p>\n";
print "<pre>", &html_escape($_), "</pre>\n" foreach (@err);
print "<p>", $text{'switch_other'}, "<br>", $tt->(@other), "</p>\n" if (@other);
print "<p>", $text{'switch_freeradius'}, "</p>\n" if (grep { /webmin-le-sync\.sh$/ } @other);
&ui_print_footer("certbot.cgi", $text{'certbot_return'});
&ac_restart_webmin_later() if ($restart);
