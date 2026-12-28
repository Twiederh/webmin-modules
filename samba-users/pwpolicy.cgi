#!/usr/bin/perl
# Password policy of the domain, and the password settings objects that
# override it for some groups and users (fine-grained password policies)
require './samba-users-lib.pl';
&ReadParse();

if ($in{'save'}) {
	my ($err, @args) = &policy_args(0, \%in);
	&error($err) if ($err);
	my ($rv, $out) = &run_samba('domain', 'passwordsettings', 'set', @args);
	&show_cmd_error($out) if ($rv);
	&webmin_log('pwpolicy', undef, undef, { 'settings' => join(' ', @args) });
	&redirect("pwpolicy.cgi");
	exit;
	}

&ui_print_header(undef, $text{'pol_title'}, "");
my ($err, $p) = &domain_policy();
if ($err) {
	print "<p><b>", $text{'list_err'}, "</b></p><pre>", &html_escape($err), "</pre>\n";
	&ui_print_footer("index.cgi", $text{'index_return'});
	exit;
	}
print "<p>", $text{'pol_intro'}, "</p>\n";
print "<p><b>", $text{'pol_gpo_applies'}, "</b></p>\n" if (&gpo_sets_policy());
print &ui_form_start("pwpolicy.cgi", "post"), &ui_hidden("save", 1);
print &ui_table_start($text{'pol_domain'}, undef, 2), &policy_rows($p), &ui_table_end();
print &ui_form_end([ [ undef, $text{'save'} ] ]);

print "<h3>", $text{'pso_title'}, "</h3>\n<p>", $text{'pso_intro'}, "</p>\n";
print &link_row([ "pso.cgi", $text{'pso_new'} ]);
my ($perr, @psos) = &list_psos();
if ($perr) {
	print "<p>", $text{'pso_denied'}, "</p><pre>", &html_escape($perr), "</pre>\n";
	}
elsif (!@psos) {
	print "<p>", $text{'pso_none'}, "</p>\n";
	}
else {
	print &ui_columns_start([ $text{'pso_name'}, $text{'pso_precedence'}, $text{'pol_minlen'}, $text{'pol_maxage'},
				  $text{'pol_threshold'}, $text{'pso_applies'}, $text{'actions'} ], 100);
	foreach my $o (@psos) {
		my $u = &urlize($o->{'name'});
		print &ui_columns_row([ "<a href='pso.cgi?name=$u'>" . &html_escape($o->{'name'}) . "</a>", $o->{'precedence'},
			$o->{'minlen'}, $o->{'maxage'} || $text{'pol_never'}, $o->{'threshold'} || $text{'pol_never'},
			join("<br>", map { &html_escape((&dn_split($_))[0]) } @{$o->{'applies'}}) || '-',
			"<a href='pso.cgi?name=$u'>$text{'edit'}</a> | <a href='delete_pso.cgi?name=$u'>$text{'delete'}</a>" ]);
		}
	print &ui_columns_end();
	}
&ui_print_footer("index.cgi", $text{'index_return'});
