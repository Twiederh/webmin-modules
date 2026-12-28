#!/usr/bin/perl
# Delete an empty organizational unit
require './samba-users-lib.pl';
&ReadParse();
my $dn = $in{'ou'};
&error($text{'show_err'}) if ($dn !~ /^OU=/i);
my ($rv, $out, @e) = &ldb_search($dn, 'one', '(objectClass=*)', 'objectClass');
&show_cmd_error($out) if ($rv);

if (@e || !$in{'confirm'}) {
	&ui_print_header(&html_escape(&container_path($dn)), $text{'delete_ou_title'}, "");
	if (@e) {
		# ADUC deletes the whole branch after one more question. Too easy a
		# way to lose accounts for good, so here it has to be emptied first
		print "<p><b>", &text('delete_ou_full', scalar(@e)), "</b></p>\n<ul>\n";
		print "<li>", &html_escape((&dn_split($_->[0]))[0]), "</li>\n" foreach (@e > 20 ? @e[0..19] : @e);
		print "</ul>\n";
		}
	else {
		print "<p>", &text('delete_ou_confirm', &html_escape(&container_label($dn))), "</p>\n";
		print &ui_form_start("delete_ou.cgi", "post");
		print &ui_hidden("ou", $dn), &ui_hidden("confirm", 1);
		print &ui_form_end([ [ undef, $text{'delete'} ] ]);
		}
	&ui_print_footer("index.cgi?view=ous", $text{'index_return'});
	exit;
	}
($rv, $out) = &run_samba('ou', 'delete', $dn);
&show_cmd_error($out) if ($rv);
&webmin_log('delete', 'ou', $dn);
&redirect("index.cgi?view=ous");
