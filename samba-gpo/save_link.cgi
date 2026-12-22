#!/usr/bin/perl
# Link a group policy object to a container
require './samba-gpo-lib.pl';
&ReadParse();

my $guid = $in{'guid'};
&valid_guid($guid) || &error($text{'err_badguid'});
my $container = $in{'container'};
$container =~ s/^\s+|\s+$//g if (defined($container));
&valid_dn($container) || &error($text{'err_baddn'});

my ($rv, $out) = &set_link($container, $guid, $in{'enforced'}, $in{'disabled'});
&error($text{'err_failed'} . "<pre>" . &html_escape($out) . "</pre>") if ($rv);

&webmin_log('link', 'gpo', $guid, { 'container' => $container });
&redirect("index.cgi?dn=" . &urlize($container));
