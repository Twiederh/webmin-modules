#!/usr/bin/perl
require './samba-sites-lib.pl';
&ReadParse();
my $link = $in{'link'};
&error($text{'noSitelink'}) if ($link eq '');
&ui_print_header(&html_escape($link), $text{'sitelink_title'}, "");

my ($cur) = grep { $_->{'cn'} eq $link } &list_sitelinks();
&error($text{'show_err'}) if (!$cur);

my @allsites = &list_sites();
my %issel = map { $_ => 1 } @{$cur->{'sites'}};

print "<form action=save_sitelink_edit.cgi method=post>\n";
print "<input type=hidden name=link value='", &html_escape($link), "'>\n";
print "<table>\n";
print "<tr><td>", $text{'col_sitelink'}, "</td><td>", &html_escape($link), "</td></tr>\n";
print "<tr><td valign=top>", $text{'col_sites'}, "</td><td>";
foreach my $s (@allsites) {
	print "<input type=checkbox name=sites value='", &html_escape($s->{'cn'}), "'",
	      ($issel{$s->{'cn'}} ? " checked" : ""), "> ", &html_escape($s->{'cn'}), "<br>\n";
	}
print "<i>", $text{'sitelink_members_hint'}, "</i></td></tr>\n";
print "<tr><td>", $text{'col_cost'}, "</td><td><input type=text name=cost value='",
      &html_escape($cur->{'cost'}), "' size=8></td></tr>\n";
print "<tr><td>", $text{'col_interval'}, "</td><td><input type=text name=interval value='",
      &html_escape($cur->{'replInterval'}), "' size=8> ", $text{'minutes'}, "</td></tr>\n";
print "<tr><td>", $text{'col_description'}, "</td><td><input type=text name=description value='",
      &html_escape($cur->{'description'}), "' size=50></td></tr>\n";
print "</table>\n";
print "<input type=submit value='", $text{'save'}, "'>\n";
print "</form>\n";

my $open = grep { $_ } &schedule_bits($cur->{'schedule'});
print "<p>", $text{'sched_now'}, " ", $open == 672 ? $text{'sched_always'} : &text('sched_hours', $open / 4), "</p>\n";
print "<p><a href='schedule.cgi?link=", &urlize($link), "'>", $text{'sched_edit'}, "</a></p>\n";
print "<p><a href='delete_sitelink.cgi?link=", &urlize($link), "'>", $text{'delete'}, "</a></p>\n";

&ui_print_footer("index.cgi?view=sitelinks", $text{'sitelinks_return'});
