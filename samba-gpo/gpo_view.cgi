#!/usr/bin/perl
# Old detail page: everything is now shown in the tree view (index.cgi)
require './samba-gpo-lib.pl';
&ReadParse();

my $guid = $in{'guid'};
&valid_guid($guid) || &error($text{'err_badguid'});
&redirect("index.cgi?gpo=" . &urlize($guid));
