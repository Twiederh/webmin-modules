#!/usr/bin/perl
require './samba-users-lib.pl';
&ReadParse();
my $name = uc($in{'name'});
$name =~ s/^\s+|[\s\$]+$//g;
&error($text{'noComputer'}) if ($name eq '');
&error($text{'err_computername'}) if ($name !~ /^[A-Z0-9]([A-Z0-9_-]{0,13}[A-Z0-9])?$/ || $name =~ /^\d+$/);

my ($rv, $out) = &create_computer($name, 'description' => $in{'description'},
	'ou' => $in{'ou'} ne '' ? &relative_dn($in{'ou'}) : '');
&show_cmd_error($out) if ($rv);
&webmin_log('create', 'computer', $name);
&redirect("computer_view.cgi?computer=" . &urlize($name));
