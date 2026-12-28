#!/usr/bin/perl
# When a site link may be used for replication: the week as a grid of hours,
# like "Change Schedule" of AD Sites and Services
require './samba-sites-lib.pl';
&ReadParse();
my $link = $in{'link'};
&error($text{'noSitelink'}) if ($link eq '');
my ($cur) = grep { $_->{'cn'} eq $link } &list_sitelinks();
&error($text{'show_err'}) if (!$cur);
my @bits = &schedule_bits($cur->{'schedule'});

my $bug = &kcc_schedule_bug();

if ($in{'save'}) {
	my %on = map { $_ => 1 } split(/\0/, $in{'h'});
	foreach my $h (0 .. 167) {
		my $have = grep { $_ } @bits[$h * 4 .. $h * 4 + 3];
		# Hours only partly open (set with other tools) stay as they
		# are unless they were ticked
		next if (!$on{$h} && $have && $have < 4);
		@bits[$h * 4 .. $h * 4 + 3] = ($on{$h} ? 1 : 0) x 4;
		}
	&error($text{'sched_bug'}) if ($bug && grep { !$_ } @bits);
	&error($text{'sched_empty'}) if (!grep { $_ } @bits);
	my ($rv, $out) = &apply_ldb_changes($cur->{'dn'}, 'schedule' => &schedule_value(@bits));
	&error("<pre>" . &html_escape($out) . "</pre>") if ($rv);
	&webmin_log('schedule', 'sitelink', $link);
	&redirect("sitelink_view.cgi?link=" . &urlize($link));
	exit;
	}

&ui_print_header(&html_escape($link), $text{'sched_title'}, "");
if ($bug) {
	print "<p><b>", $text{'sched_bug'}, "</b></p>\n";
	if ($cur->{'schedule'} ne '') {
		print "<p><b style='color:#c00'>", $text{'sched_bug_set'}, "</b></p>\n";
		print &ui_form_start("schedule.cgi", "post"), &ui_hidden("link", $link), &ui_hidden("save", 1),
		      (map { &ui_hidden("h", $_) } 0 .. 167);
		print &ui_form_end([ [ undef, $text{'sched_remove'} ] ]);
		}
	&ui_print_footer("sitelink_view.cgi?link=" . &urlize($link), $text{'sitelink_return'});
	exit;
	}
print "<p>", &text('sched_intro', &utc_offset_text()), "</p>\n";
print <<'EOJS';
<style>
table.wm_sched { border-collapse: collapse; }
table.wm_sched td, table.wm_sched th { border: 1px solid #ccc; padding: 2px 3px; text-align: center; }
table.wm_sched th { cursor: pointer; font-weight: normal; }
table.wm_sched td.part { background: #fff0c0; }
</style>
<script type="text/javascript">
function wm_sched(sel) {
	var b = document.querySelectorAll(sel), on = true, i;
	for (i = 0; i < b.length; i++) { on = on && b[i].checked; }
	for (i = 0; i < b.length; i++) { b[i].checked = !on; }
	}
</script>
EOJS
print "<form action=schedule.cgi method=post>\n", &ui_hidden("link", $link), &ui_hidden("save", 1);
print "<table class=wm_sched><tr><th onclick=\"wm_sched('.wm_h')\">$text{'sched_all'}</th>",
      (map { "<th onclick=\"wm_sched('.wm_c$_')\">$_</th>" } 0 .. 23), "</tr>\n";
my $part = 0;
# Weeks start on Sunday in the data and on Monday here
foreach my $d (1 .. 6, 0) {
	print "<tr><th onclick=\"wm_sched('.wm_d$d')\">", $text{"day_$d"}, "</th>";
	foreach my $c (0 .. 23) {
		my $h = $d * 24 + $c;
		my $have = grep { $_ } @bits[$h * 4 .. $h * 4 + 3];
		my $p = $have && $have < 4;
		$part ||= $p;
		print "<td", ($p ? " class=part" : ""), "><input type=checkbox name=h value=$h class='wm_h wm_d$d wm_c$c' title='",
		      $text{"day_$d"}, " $c:00'", ($have == 4 ? " checked" : ""), "></td>";
		}
	print "</tr>\n";
	}
print "</table>\n<p>", $text{'sched_hint'}, "</p>\n";
print "<p>", $text{'sched_part'}, "</p>\n" if ($part);
print "<p><i>", $text{'sched_samba'}, "</i></p>\n";
print "<input type=submit value='", $text{'save'}, "'>\n</form>\n";
&ui_print_footer("sitelink_view.cgi?link=" . &urlize($link), $text{'sitelink_return'});
