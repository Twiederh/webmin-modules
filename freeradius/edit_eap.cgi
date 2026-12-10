#!/usr/local/bin/perl
# EAP-Einstellungen und Serverzertifikat (eigene Dateien oder Let's Encrypt)

use strict;
use warnings;
no warnings 'redefine';
no warnings 'uninitialized';
require './freeradius-lib.pl';
our (%text, %config, $module_name);

&ui_print_header(undef, $text{'eap_title'}, "");

my $s = &get_eap_settings();
my @le = &list_le_certs();
my $source = $config{'cert_source'} eq 'le' ? 'le' : 'files';

# Zertifikatsinformationen
foreach my $k ('certificate_file', 'ca_file') {
	next if ($s->{$k} eq '');
	my $ci = &cert_info($s->{$k});
	print &ui_table_start($text{'eap_info_'.$k}, "width=100%", 2);
	print &ui_table_row($text{'eap_file'},
		"<tt>".&html_escape(&expand_raddb_path($s->{$k}))."</tt>");
	if ($ci->{'error'}) {
		print &ui_table_row($text{'eap_error'},
			"<font color=red>".&html_escape($ci->{'error'})."</font>");
		}
	elsif ($k eq 'ca_file' && $ci->{'count'} > 5) {
		print &ui_table_row($text{'eap_bundle'},
			&text('eap_bundle_desc', $ci->{'count'}));
		}
	else {
		print &ui_table_row($text{'eap_subject'},
			&html_escape($ci->{'subject'}));
		print &ui_table_row($text{'eap_names'},
			&html_escape(join(", ", @{$ci->{'names'}})))
			if (@{$ci->{'names'} || []});
		print &ui_table_row($text{'eap_issuer'},
			&html_escape($ci->{'issuer'}));
		print &ui_table_row($text{'eap_valid'},
			&html_escape($ci->{'notbefore'})." - ".
			($ci->{'expired'} ? "<font color=red>" :
			 $ci->{'expiring'} ? "<font color=orange>" : "<font>").
			&html_escape($ci->{'notafter'})."</font>");
		if ($k eq 'certificate_file') {
			my $m = &check_key_matches($s->{'certificate_file'},
				$s->{'private_key_file'},
				$s->{'private_key_password'});
			print &ui_table_row($text{'eap_keymatch'},
				!defined($m) ? $text{'eap_keymatch_unknown'} :
				$m ? "<font color=green>$text{'yes'}</font>" :
				     "<font color=red>$text{'eap_keymatch_no'}</font>");
			}
		}
	print &ui_table_end();
	}

# Status der Let's-Encrypt-Synchronisation
if ($source eq 'le') {
	my $st = &le_status();
	my $ok = "<font color=green>$text{'yes'}</font>";
	my $no = "<font color=red>$text{'no'}</font>";
	print &ui_table_start($text{'le_status'}, "width=100%", 2);
	print &ui_table_row($text{'le_source'},
		"<tt>".&html_escape($st->{'source'})."</tt>".
		($st->{'source_ok'} ? "" : " - $no"));
	print &ui_table_row($text{'le_target'},
		"<tt>".&html_escape(&le_target_dir())."</tt>");
	print &ui_table_row($text{'le_insync'}, $st->{'insync'} ? $ok : $no);
	print &ui_table_row($text{'le_copied'},
		$st->{'copied'} ? &make_date($st->{'copied'}) : "-");
	print &ui_table_row($text{'le_hook'},
		!$st->{'certbot'} ? $text{'le_hook_nocertbot'} :
		$st->{'hook'} ? $ok." <tt>".&html_escape(&le_hook_file())."</tt>" : $no);
	print &ui_table_row($text{'le_cron'},
		$st->{'cron'} ? $ok." <tt>".&html_escape(&le_cron_file())."</tt>" : $no);
	print &ui_table_end();
	print &ui_buttons_start();
	print &ui_buttons_row("le_sync.cgi", $text{'le_sync'}, $text{'le_sync_desc'});
	print &ui_buttons_end();
	}

print &ui_form_start("save_eap.cgi", "post");
print &ui_table_start($text{'eap_header'}, "width=100%", 2);
my @types = map { [ $_, $text{'eap_type_'.$_} || $_ ] }
		( 'peap', 'ttls', 'tls', 'mschapv2', 'md5', 'gtc', 'pwd' );
print &ui_table_row($text{'eap_default'},
	&ui_select("default_eap_type", $s->{'default_eap_type'}, \@types,
		   1, 0, 1)."<br>".$text{'eap_default_hint'});
print &ui_table_row($text{'eap_tlsmin'},
	&ui_select("tls_min_version", $s->{'tls_min_version'} || "1.2",
		   [ [ "1.0", "TLS 1.0" ], [ "1.1", "TLS 1.1" ],
		     [ "1.2", "TLS 1.2" ], [ "1.3", "TLS 1.3" ] ], 1, 0, 1).
	"<br>".$text{'eap_tlsmin_hint'});
print &ui_table_end();

# Zertifikatsquelle
print &ui_table_start($text{'eap_source'}, "width=100%", 2);
my $leinput;
if (@le) {
	my @opts = map {
		my $c = $_;
		(my $n = $c->{'name'}) =~ s/^acme://;
		my $desc = $n;
		$desc .= " (".join(", ", @{$c->{'names'}}).")"
			if (@{$c->{'names'} || []} &&
			    join(",", @{$c->{'names'}}) ne $n);
		$desc .= " - ".$text{'le_from_'.$c->{'type'}};
		$desc .= " - ".&text('le_until', $c->{'notafter'})
			if ($c->{'notafter'});
		$desc .= " - ".$text{'le_expired'} if ($c->{'expired'});
		[ $c->{'name'}, $desc ] } @le;
	$leinput = &ui_select("le_domain", $config{'le_domain'}, \@opts);
	}
else {
	$leinput = "<i>".&text('le_none', "<tt>".&html_escape(&le_live_dir())."</tt>",
			       "../config.cgi?$module_name")."</i>";
	}
print &ui_table_row($text{'eap_source'},
	&ui_radio("source", @le ? $source : 'files',
		  [ [ 'le', $text{'eap_source_le'}." ".$leinput."<br>",
		      @le ? undef : "disabled" ],
		    [ 'files', $text{'eap_source_files'} ] ])."<br>".
	$text{'le_desc'});
print &ui_table_row($text{'eap_cert'},
	&ui_textbox("certificate_file", $s->{'certificate_file'}, 60));
print &ui_table_row($text{'eap_key'},
	&ui_textbox("private_key_file", $s->{'private_key_file'}, 60));
print &ui_table_row($text{'eap_keypass'},
	&ui_password("private_key_password", "", 30, 0, undef,
		     "autocomplete='new-password'")." ".
	&ui_checkbox("clearpass", 1, $text{'eap_keypass_clear'}, 0)."<br>".
	$text{'eap_keypass_hint'});
print &ui_table_row($text{'eap_ca'},
	&ui_textbox("ca_file", $s->{'ca_file'}, 60)."<br>".
	$text{'eap_ca_hint'});
print &ui_table_end();
print &ui_form_end([ [ "save", $text{'save'} ] ]);

print "<p>",&text('eap_file_desc', "<tt>".&html_escape(&eap_file())."</tt>",
		  "<tt>".&html_escape($s->{'tls_block'})."</tt>"),"</p>\n";
print "<p>$text{'le_clients'}</p>\n" if ($source eq 'le' || @le);

&ui_print_footer("", $text{'index_return'});
