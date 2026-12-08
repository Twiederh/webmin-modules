#!/usr/bin/perl
# Details of one domain controller, with removal of orphaned DCs
require './samba-users-lib.pl';
&ReadParse();
my $name = $in{'dc'};
&error($text{'noDc'}) if ($name eq '');
&ui_print_header(&html_escape($name), $text{'dc_title'}, "");

my ($err, $d) = &get_dc($name);
if ($err || !$d) {
	print "<p><b>", $text{'show_err'}, "</b></p><pre>", &html_escape($err), "</pre>\n";
	&ui_print_footer("index.cgi?view=dcs", $text{'dcs_return'});
	exit;
	}

my $yn = sub { $_[0] ? $text{'yes'} : "<font color=red><b>" . $text{'no'} . "</b></font>" };
my $reach = !defined($d->{'reachable'}) ? $text{'dc_unknown'} : $yn->($d->{'reachable'});
print "<table>\n";
foreach my $row (
	[ $text{'dc_name'}, &html_escape($d->{'name'}) . ($d->{'own'} ? " <i>(" . $text{'dc_own'} . ")</i>" : "") ],
	[ $text{'dc_dnshost'}, &html_escape($d->{'dnshost'}) ],
	[ $text{'dc_site'}, &html_escape($d->{'site'}) ],
	[ $text{'f_os'}, &html_escape($d->{'os'}) ],
	[ $text{'dc_type'}, $d->{'rodc'} ? 'RODC' : 'DC' . ($d->{'gc'} ? ' + ' . $text{'dc_gc'} : '') ],
	[ $text{'dc_roles'}, @{$d->{'roles'}} ? &html_escape(join(", ", @{$d->{'roles'}})) : '-' ],
	[ $text{'dc_has_server'}, $yn->($d->{'has_server'}) ],
	[ $text{'dc_has_ntds'}, $yn->($d->{'has_ntds'}) ],
	[ $text{'dc_has_account'}, $yn->($d->{'has_account'}) ],
	[ $text{'dc_reachable'}, $reach ],
	) {
	print "<tr><td><b>", $row->[0], "</b></td><td>", $row->[1], "</td></tr>\n";
	}
print "</table>\n";

my @p = &dc_problems($d);
print "<p>", (@p ? "<font color=red><b>" . $text{'dc_orphan'} . "</b></font>: " .
		   &html_escape(join(", ", @p)) : $text{'dc_healthy'}), "</p>\n";

print "<h3>", $text{'dc_remove_title'}, "</h3>\n";
if ($d->{'own'}) {
	print "<p>", $text{'dc_remove_own'}, "</p>\n";
	}
elsif (@{$d->{'roles'}}) {
	print "<p>", &text('dc_remove_roles', &html_escape(join(", ", @{$d->{'roles'}})),
			   &html_escape(&own_dc_name())), "</p>\n";
	print "<p><a href='seize_fsmo.cgi?dc=", &urlize($d->{'name'}), "'>",
	      $text{'dc_seize'}, "</a></p>\n";
	}
else {
	print "<p>", $text{'dc_remove_desc'}, "</p>\n";
	print "<p><a href='delete_dc.cgi?dc=", &urlize($d->{'name'}), "'>",
	      $text{'dc_remove'}, "</a></p>\n";
	}

&ui_print_footer("index.cgi?view=dcs", $text{'dcs_return'});
