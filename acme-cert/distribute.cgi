#!/usr/bin/perl
# distribute.cgi -- remember the servers for distribution and send all
# local profiles to them
require './acme-cert-lib.pl';
our (%text, %config, %in);
&ReadParse();
&error_setup($text{'dist_err'});

my %ok = map { $_->{'host'} => 1 } &ac_dist_servers();
my @hosts = grep { $ok{$_} } split(/\0/, $in{'server'});
$config{'dist_servers'} = join(" ", @hosts);
&ac_save_config();
&webmin_log("distribute", "profiles", undef, { 'servers' => $config{'dist_servers'} });

&ui_print_header(undef, $text{'dist_title'}, "");
my @servers = &ac_dist_selected();
if (!@servers) {
	print "<p>$text{'dist_nonesel'}</p>\n";
	}
else {
	my @res = &ac_distribute(@servers);
	print &ui_columns_start([ $text{'dist_server'}, $text{'dist_last'} ], 100);
	print &ui_columns_row([ &html_escape($_->{'label'}),
		$_->{'ok'} ? &ac_ok(&html_escape($_->{'msg'})) : &ac_bad(&html_escape($_->{'msg'})) ])
		foreach (@res);
	print &ui_columns_end();
	}
&ui_print_footer("profiles.cgi", $text{'profiles_return'});
