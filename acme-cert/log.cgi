#!/usr/bin/perl
# log.cgi -- renewal log
require './acme-cert-lib.pl';
our (%text, %config, %in);
&ReadParse();
&ui_print_header(undef, $text{'log_title'}, "");
&ac_nav('log');
my $file = "$module_config_directory/renew.log";
my @lines;
if (open(my $fh, '<', $file)) { @lines = <$fh>; close($fh); }
@lines = @lines[-200 .. -1] if (@lines > 200);
if (@lines) {
	print "<pre>", &html_escape(join("", reverse(@lines))), "</pre>\n";
	}
else {
	print "<p>$text{'log_empty'}</p>\n";
	}
&ui_print_footer("index.cgi", $text{'index_return'});
