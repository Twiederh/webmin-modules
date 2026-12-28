#!/usr/bin/perl
# delete.cgi -- delete a certificate (from acme.sh, files, nginx, Webmin)
require './acme-cert-lib.pl';
our (%text, %config, %in);
&ReadParse();
&error_setup($text{'delete_err'});
my $c = &ac_get_cert($in{'id'}) || &error($text{'edit_egone'});

# Sites of others with these files would keep nginx from starting
my @uses = grep { $_ ne &ac_nginx_conf_file(\%config) }
	   &ac_nginx_enabled_only(&ac_nginx_uses(\%config, $c));
@uses && &error(&text('delete_eused', join("<br>", map { "<tt>" . &html_escape($_) . "</tt>" } @uses)));

&ac_confirm("delete.cgi", $text{'delete_title'},
	&text('delete_rusure', "<tt>" . &html_escape(join(", ", &ac_domains($c))) . "</tt>") .
	($c->{'webmin'} ? "<br>" . $text{'delete_webmin'} : "") .
	($c->{'samba'} ? "<br>" . $text{'delete_samba'} : "") .
	($c->{'nginx'} ? "<br>" . $text{'delete_nginx'} : ""),
	$text{'delete_ok'}, { 'id' => $c->{'id'} });

&lock_file(&ac_certs_dir() . "/$c->{'id'}.conf");
&ac_delete_cert_record($c->{'id'});
&unlock_file(&ac_certs_dir() . "/$c->{'id'}.conf");
# Webmin and nginx first move away from the files, then they are deleted
my ($restart, @err) = &ac_sync_all();
&ac_remove_cert(\%config, $c);
&webmin_log("delete", "cert", $c->{'id'}, { 'domains' => $c->{'domains'} });
&error(join("<br>", map { "<pre>" . &html_escape($_) . "</pre>" } @err)) if (@err);
&ac_restart_webmin_later() if ($restart);
&redirect("index.cgi");
