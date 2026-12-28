#!/usr/bin/perl
# Delete a password settings object -- asks first
require './samba-users-lib.pl';
&ReadParse();
my ($err, @l) = &list_psos();
&show_cmd_error($err) if ($err);
my ($p) = grep { $_->{'name'} eq $in{'name'} } @l;
&error(&text('err_notfound', &html_escape($in{'name'}))) if (!$p);
if (!$in{'confirm'}) {
	&ui_print_header(&html_escape($p->{'name'}), $text{'pso_delete'}, "");
	print "<p>", &text('pso_delete_q', &html_escape($p->{'name'})), "</p>\n";
	print &ui_form_start("delete_pso.cgi", "post"), &ui_hidden("name", $p->{'name'}), &ui_hidden("confirm", 1);
	print &ui_form_end([ [ undef, $text{'delete'} ] ]);
	&ui_print_footer("pwpolicy.cgi", $text{'pol_title'});
	exit;
	}
my ($rv, $out) = &run_samba('domain', 'passwordsettings', 'pso', 'delete', $p->{'name'});
&show_cmd_error($out) if ($rv);
&webmin_log('delete', 'pso', $p->{'name'});
&redirect("pwpolicy.cgi");
