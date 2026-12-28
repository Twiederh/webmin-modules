#!/usr/bin/perl
# Remove one registry value from a GPO -- asks first
require './samba-gpo-lib.pl';
&ReadParse();

my $guid = $in{'guid'};
&valid_guid($guid) || &error($text{'err_badguid'});
my $class = $in{'class'};
&error($text{'pol_bad_class'}) if (!defined($class) || $class !~ /^(MACHINE|USER|BOTH)$/);
my $keyname = defined($in{'keyname'}) ? $in{'keyname'} : '';
my $valuename = defined($in{'valuename'}) ? $in{'valuename'} : '';
&error($text{'pol_bad_key'}) if ($keyname eq '' || $valuename eq '' || $keyname =~ /[\x00-\x1f]/ || $valuename =~ /[\x00-\x1f]/);

my $entry = { 'keyname' => $keyname, 'valuename' => $valuename, 'class' => $class };

if ($ENV{'REQUEST_METHOD'} ne 'POST' || !$in{'confirm'}) {
	&ui_print_header(undef, $text{'pol_del_title'}, "");
	print "<form action=delete_policy.cgi method=post>\n";
	print &ui_hidden("guid", $guid), "\n";
	print &ui_hidden("class", $class), "\n";
	print &ui_hidden("keyname", $keyname), "\n";
	print &ui_hidden("valuename", $valuename), "\n";
	print "<input type=hidden name=confirm value=1>\n";
	print "<p><b>", &text('pol_del_question', &html_escape($keyname), &html_escape($valuename)), "</b></p>\n";
	print "<input type=submit value='", $text{'pol_del_btn'}, "'>\n";
	print "</form>\n";
	&ui_print_footer("index.cgi?gpo=" . &urlize($guid), $text{'index_return'});
	exit;
	}

my ($rv, $out) = &change_registry_policies($guid, [ $entry ], 1);
&error($text{'err_failed'} . "<pre>" . &html_escape($out) . "</pre>") if ($rv);

&webmin_log('policy-remove', 'gpo', $guid, { 'keyname' => $keyname, 'valuename' => $valuename });
&redirect("index.cgi?gpo=" . &urlize($guid));
