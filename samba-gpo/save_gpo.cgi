#!/usr/bin/perl
# Create a new group policy object
require './samba-gpo-lib.pl';
&ReadParse();

my $name = $in{'name'};
$name =~ s/^\s+|\s+$//g if (defined($name));
&valid_name($name) || &error($text{'err_badname'});

my ($rv, $out) = &create_gpo($name);
&error($text{'err_failed'} . "<pre>" . &html_escape($out) . "</pre>") if ($rv);

&webmin_log('create', 'gpo', $name);
&redirect('index.cgi');
