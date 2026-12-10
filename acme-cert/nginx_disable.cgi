#!/usr/bin/perl
# nginx_disable.cgi -- switch off another nginx site that uses the names
# of the module's nginx file (it would win over the module's site)
require './acme-cert-lib.pl';
our (%text, %config, %in);
&ReadParse();
&error_setup($text{'disable_err'});
my %ok = map { $_->[0] => 1 } &ac_nginx_conflicts(\%config);
$ok{$in{'file'}} || &error($text{'disable_enot'});
my $f = $in{'file'};
my $how = -l $f ? &text('disable_link', "<tt>" . &html_escape(readlink($f)) . "</tt>")
		: $text{'disable_file'};

&ac_confirm("nginx_disable.cgi", $text{'disable_title'},
	&text('disable_rusure', "<tt>" . &html_escape($f) . "</tt>") . " " . $how,
	$text{'disable_button'}, { 'file' => $f });

my $out = &ac_stream_start($text{'disable_title'});
my ($res, $err) = &ac_nginx_disable_site(\%config, $f, $out);
&ac_stream_end();
&webmin_log("disable", "nginx", $f);
print "<p>", ($res ? &ac_ok($text{'disable_done'}) : &ac_bad($text{'disable_failed'})), "</p>\n";
print "<pre>", &html_escape($err), "</pre>\n" if ($err);
&ui_print_footer("index.cgi", $text{'index_return'});
