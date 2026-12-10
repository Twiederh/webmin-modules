#!/usr/bin/perl
# make_profile.cgi -- turn the own credentials of a certificate into a
# credential profile and let the certificate use it
require './acme-cert-lib.pl';
our (%text, %config, %in);
&ReadParse();
&error_setup($text{'profile_err'});
my $c = &ac_get_cert($in{'id'}) || &error($text{'edit_egone'});
($c->{'challenge'} || '') eq 'dns' && !$c->{'profile'} || &error($text{'mkprof_enot'});

if (!$in{'confirm'}) {
	&ui_print_header(undef, $text{'mkprof_title'}, "");
	print "<p>", &text('mkprof_desc', "<tt>" . &html_escape($c->{'name'} || $c->{'id'}) . "</tt>"), "</p>\n";
	print &ui_form_start("make_profile.cgi", "post");
	print &ui_hidden("id", $c->{'id'}), &ui_hidden("confirm", 1);
	print &ui_table_start(undef, undef, 2);
	print &ui_table_row($text{'profiles_name'}, &ui_textbox("name", &ac_dns_label($c->{'dns'}), 40));
	print &ui_table_end();
	print &ui_form_end([ [ "go", $text{'mkprof_ok'} ] ]);
	&ui_print_footer("edit.cgi?id=" . &urlize($c->{'id'}), $text{'mkprof_return'});
	exit;
	}

$in{'name'} =~ s/^\s+|\s+$//g;
$in{'name'} ne '' && $in{'name'} !~ /[\r\n]/ || &error($text{'profile_ename'});
foreach my $o (&ac_list_profiles()) {
	&error($text{'profile_eclash'}) if (lc($o->{'name'}) eq lc($in{'name'}));
	}
my $p = { 'id' => &ac_new_profile_id($in{'name'}), 'name' => $in{'name'}, 'dns' => $c->{'dns'},
	  'central' => '', 'updated' => time() };
&ac_save_profile($p, &ac_get_cred($c->{'id'})) || &error("$!");
$c->{'profile'} = $p->{'id'};
&ac_save_cert($c);
&ac_save_cred($c->{'id'}, {});
&webmin_log("create", "profile", $p->{'id'}, { 'from' => $c->{'id'} });
my @servers = &ac_dist_selected();
&ac_distribute(@servers) if (@servers);
&redirect("profiles.cgi");
