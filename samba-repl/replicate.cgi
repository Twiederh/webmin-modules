#!/usr/bin/perl
# Form to force one-way replication of a naming context between two DCs
require './samba-repl-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'replicate_title'}, "");

# Pre-fill NC / partner suggestions from the local DC's current report
my ($rv, $out) = &show_repl(undef);
my (@ncs, @partners);
if (!$rv) {
	my $info = &parse_showrepl($out);
	@ncs = &ncs_from_report($info);
	@partners = &partners_from_report($info);
	}

print "<p><i>", $text{'replicate_hint'}, "</i></p>\n";

print "<form action=do_replicate.cgi method=post>\n<table>\n";

print "<tr><td>", $text{'f_dest'}, "</td><td>";
print "<input type=text name=dest value='", &html_escape($in{'dest'}), "' size=35 list=dclist_dest>";
print "</td></tr>\n";

print "<tr><td>", $text{'f_source'}, "</td><td>";
print "<input type=text name=source size=35 list=dclist_source>";
print "</td></tr>\n";

print "<tr><td>", $text{'f_nc'}, "</td><td>";
print "<input type=text name=nc size=55 list=nclist>";
print "</td></tr>\n";

print "</table>\n";

# Datalists for convenience (browser autocomplete); free text is still allowed
print "<datalist id=dclist_dest>\n";
print "<option value='", &html_escape($_), "'>\n" foreach (@partners);
print "</datalist>\n";
print "<datalist id=dclist_source>\n";
print "<option value='", &html_escape($_), "'>\n" foreach (@partners);
print "</datalist>\n";
print "<datalist id=nclist>\n";
print "<option value='", &html_escape($_), "'>\n" foreach (@ncs);
print "</datalist>\n";

print "<input type=submit value='", $text{'replicate_now'}, "'>\n";
print "</form>\n";

&ui_print_footer("index.cgi", $text{'index_return'});
