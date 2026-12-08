#!/usr/bin/perl
# Remove an orphaned domain controller with
# 'samba-tool domain demote --remove-other-dead-server'
require './samba-users-lib.pl';
&ReadParse();
my $name = uc($in{'dc'});
&error($text{'noDc'}) if ($name eq '');

my ($err, $d) = &get_dc($name);
&error("<pre>" . &html_escape($err) . "</pre>") if ($err);
&error($text{'dc_notfound'}) if (!$d);
&error($text{'dc_remove_own'}) if ($d->{'own'});
&error(&text('dc_remove_roles', &html_escape(join(", ", @{$d->{'roles'}})),
	     &html_escape(&own_dc_name()))) if (@{$d->{'roles'}});

if (!$in{'confirm'}) {
	&ui_print_header(undef, $text{'dc_remove_title'}, "");
	print "<p>", &text('dc_remove_confirm', &html_escape($name)), "</p>\n";
	print "<p>", $text{'dc_remove_desc'}, "</p>\n";
	if ($d->{'reachable'}) {
		print "<p><font color=red><b>", $text{'dc_remove_reachable'}, "</b></font></p>\n";
		}
	print "<form action=delete_dc.cgi method=post>\n";
	print "<input type=hidden name=dc value='", &html_escape($name), "'>\n";
	print "<input type=hidden name=confirm value=1>\n";
	if ($d->{'reachable'}) {
		print "<p><input type=checkbox name=force value=1> ", $text{'dc_remove_force'}, "</p>\n";
		}
	print "<p>", $text{'dc_remove_type'}, " <input type=text name=typed size=20 autocomplete=off></p>\n";
	print "<input type=submit value='", $text{'dc_remove'}, "'>\n";
	print "</form>\n";
	&ui_print_footer("dc_view.cgi?dc=" . &urlize($name), $text{'dc_return'});
	exit;
	}

&error($text{'dc_remove_typed'}) if (uc($in{'typed'}) ne $name);
&error($text{'dc_remove_reachable'}) if ($d->{'reachable'} && !$in{'force'});

my ($rv, $out) = &remove_dead_dc($name);
&ui_print_header(undef, $text{'dc_remove_title'}, "");
print "<p><b>", ($rv ? $text{'dc_remove_failed'} : &text('dc_remove_done', &html_escape($name))),
      "</b></p>\n";
print "<pre>", &html_escape($out), "</pre>\n";
&webmin_log("delete", "dc", $name) if (!$rv);
&ui_print_footer("index.cgi?view=dcs", $text{'dcs_return'});
