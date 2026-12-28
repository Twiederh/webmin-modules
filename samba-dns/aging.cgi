#!/usr/bin/perl
# Aging of a zone, its outdated records, and scavenging ("Zone Aging/Scavenging
# Properties" and "Scavenge Stale Resource Records" of the DNS Manager)
require './samba-dns-lib.pl';
&ReadParse();
my $zone = $in{'zone'};
&error($text{'noZone'}) if ($zone eq '');
my $self = "aging.cgi?zone=" . &urlize($zone);

my ($rv, $out, $z) = &zone_aging($zone);
&error(&helper_error($out)) if ($rv);
my ($lrv, $lout, $recs) = &list_zone_records($zone);
&error(&helper_error($lout)) if ($lrv);

sub stale_table
{
my (@s) = @_;
my $h = &ui_columns_start([ $text{'rec_name'}, $text{'rec_type'}, $text{'rec_data'}, $text{'rec_stamp'} ], 100);
foreach my $r (@s) {
	$h .= &ui_columns_row([ &html_escape(&fixname($r->{'label'})), &html_escape($r->{'type'}),
		&html_escape(&format_data($r->{'type'}, @{$r->{'fields'}})), &stamp_date($r->{'stamp'}) ]);
	}
return $h . &ui_columns_end();
}

my @dc = &dc_records($zone, @$recs);
if ($in{'op'} eq 'protect') {
	($rv, $out) = &make_static($zone, undef, @dc);
	&error(&helper_error($out)) if ($rv);
	&webmin_log('protect', 'zone', $zone);
	&redirect($self);
	exit;
	}
if ($in{'op'} eq 'save') {
	&error(&text('aging_dcfirst', scalar(@dc))) if ($in{'aging'} && @dc);
	my %v;
	foreach my $k ('norefresh', 'refresh') {
		my $n = $in{$k};
		&error($text{'aging_badnum'}) if ($n !~ /^\d{1,5}$/ || $n < 1);
		$v{$k} = $n * ($in{"${k}_unit"} eq 'h' ? 1 : 24);
		&error($text{'aging_badnum'}) if ($v{$k} > 87600);
		}
	my @stale = $in{'aging'} ? &stale_records($v{'norefresh'} + $v{'refresh'}, @$recs) : ();
	if (@stale && !$in{'confirm'}) {
		&ui_print_header(&html_escape($zone), $text{'aging_title'}, "");
		print "<p><b>", &text('aging_confirm', scalar(@stale)), "</b></p>\n", &stale_table(@stale);
		print "<p>", $text{'aging_confirm2'}, "</p>\n";
		print &ui_form_start("aging.cgi", "post"), &ui_hidden("zone", $zone), &ui_hidden("op", "save"), &ui_hidden("aging", 1),
		      (map { &ui_hidden($_, $v{$_}) . &ui_hidden("${_}_unit", "h") } keys %v), &ui_hidden("confirm", 1);
		print &ui_form_end([ [ undef, $text{'save'} ] ]);
		&ui_print_footer($self, $text{'aging_title'});
		exit;
		}
	($rv, $out) = &set_zone_aging($zone, $in{'aging'}, $v{'norefresh'}, $v{'refresh'});
	&error(&helper_error($out)) if ($rv);
	&webmin_log('aging', 'zone', $zone, { 'aging' => $in{'aging'} ? 1 : 0, %v });
	&redirect($self);
	exit;
	}
my @stale = &stale_records($z->{'norefresh'} + $z->{'refresh'}, @$recs);
if ($in{'op'} eq 'static') {
	($rv, $out) = &make_static($zone, &stamp_limit($z->{'norefresh'} + $z->{'refresh'}), @stale);
	&error(&helper_error($out)) if ($rv);
	&webmin_log('static', 'zone', $zone);
	&redirect($self);
	exit;
	}
if ($in{'op'} eq 'auto') {
	&error($text{'aging_notdc'}) if (!&sad_is_dc());
	my $err = &set_auto_scavenging($in{'on'});
	&error($err) if ($err);
	&webmin_log('autoscavenge', undef, $in{'on'} ? 'on' : 'off');
	&redirect($self);
	exit;
	}
if ($in{'op'} eq 'scavenge') {
	&error($text{'aging_notdc'}) if (!&sad_is_dc());
	# Samba scavenges all zones with aging at once, so show all of them
	my ($zrv, $zout) = &list_zones_raw();
	&error(&helper_error($zout)) if ($zrv);
	my (@all, @bad);
	foreach my $n (map { $_->{'name'} } &parse_zonelist($zout)) {
		my ($arv, $aout, $a) = &zone_aging($n);
		next if ($arv || !$a->{'aging'});
		my ($rrv, $rout, $r) = &list_zone_records($n);
		&error(&helper_error($rout)) if ($rrv);
		push(@bad, $n) if (&dc_records($n, @$r));
		push(@all, [ $n, &stale_records($a->{'norefresh'} + $a->{'refresh'}, @$r) ]);
		}
	&error(&text('scav_dcfirst', &html_escape(join(", ", @bad)))) if (@bad);
	if (!$in{'confirm'}) {
		&ui_print_header(&html_escape($zone), $text{'scav_title'}, "");
		print "<p>", $text{@all ? 'scav_intro' : 'scav_nozone'}, "</p>\n";
		my $n = 0;
		foreach my $a (@all) {
			my ($name, @s) = @$a;
			$n += @s;
			print "<h4>", &html_escape($name), "</h4>\n", @s ? &stale_table(@s) : "<p>$text{'aging_nostale'}</p>\n";
			}
		if ($n) {
			print &ui_form_start("aging.cgi", "post"), &ui_hidden("zone", $zone), &ui_hidden("op", "scavenge"),
			      &ui_hidden("confirm", 1);
			print &ui_form_end([ [ undef, &text('scav_btn', $n) ] ]);
			}
		&ui_print_footer($self, $text{'aging_title'});
		exit;
		}
	($rv, $out) = &run_helper([], 'scavenge');
	&error(&helper_error($out)) if ($rv);
	&webmin_log('scavenge', undef, undef, { 'records' => join("\n", map { my ($n, @s) = @$_; map { "$_->{'name'}.$n $_->{'type'}" } @s } @all) });
	&redirect($self);
	exit;
	}

&ui_print_header(&html_escape($zone), $text{'aging_title'}, "");
if ($zone =~ /^_msdcs\./i && !$z->{'aging'}) {
	print "<p>", $text{'aging_msdcs'}, "</p>\n";
	&ui_print_footer("zone.cgi?zone=" . &urlize($zone), $text{'zone_return'});
	exit;
	}
print "<p>", $text{'aging_intro'}, "</p>\n";
sub interval
{
my ($k) = @_;
my $h = $z->{$k};
my $days = $h && $h % 24 == 0;
return &ui_textbox($k, $days ? $h / 24 : $h, 6) . " " .
       &ui_select("${k}_unit", $days ? 'd' : 'h', [ [ 'd', $text{'unit_days'} ], [ 'h', $text{'unit_hours'} ] ]);
}
if (@dc) {
	print "<p><b style='color:#c00'>", &text($z->{'aging'} ? 'aging_dcwarn' : 'aging_dcfirst', scalar(@dc)), "</b></p>\n";
	print &ui_form_start("aging.cgi", "post"), &ui_hidden("zone", $zone), &ui_hidden("op", "protect");
	print &ui_form_end([ [ undef, $text{'aging_protect'} ] ]), "<p><i>", $text{'aging_protect_hint'}, "</i></p>\n";
	}
print &ui_form_start("aging.cgi", "post"), &ui_hidden("zone", $zone), &ui_hidden("op", "save");
print &ui_table_start($text{'aging_title'}, undef, 2);
print &ui_table_row($text{'aging_on'}, &ui_yesno_radio("aging", $z->{'aging'}));
print &ui_table_row($text{'aging_norefresh'}, &interval('norefresh') . " <i>$text{'aging_norefresh_hint'}</i>");
print &ui_table_row($text{'aging_refresh'}, &interval('refresh') . " <i>$text{'aging_refresh_hint'}</i>");
print &ui_table_end(), &ui_form_end([ [ undef, $text{'save'} ] ]);

print "<h3>", $text{'aging_stale'}, "</h3>\n";
if (@stale) {
	print "<p>", &text($z->{'aging'} ? 'aging_stale_on' : 'aging_stale_off', scalar(@stale)), "</p>\n", &stale_table(@stale);
	print &ui_form_start("aging.cgi", "post"), &ui_hidden("zone", $zone), &ui_hidden("op", "static");
	print &ui_form_end([ [ undef, $text{'aging_static'} ] ]), "<p><i>", $text{'aging_static_hint'}, "</i></p>\n";
	}
else {
	print "<p>", $text{'aging_nostale'}, "</p>\n";
	}

print "<h3>", $text{'scav_title'}, "</h3>\n";
my $auto = &auto_scavenging();
if (!defined($auto)) {
	print "<p>", $text{'aging_notdc'}, "</p>\n";
	}
else {
	print "<p>", $text{$auto ? 'scav_auto_on' : 'scav_auto_off'}, "</p>\n";
	print &ui_form_start("aging.cgi", "post"), &ui_hidden("zone", $zone), &ui_hidden("op", "auto"), &ui_hidden("on", $auto ? 0 : 1);
	print &ui_form_end([ [ undef, $text{$auto ? 'scav_disable' : 'scav_enable'} ] ]);
	print "<p><i>", $text{'scav_restart'}, "</i></p>\n";
	print &ui_form_start("aging.cgi", "post"), &ui_hidden("zone", $zone), &ui_hidden("op", "scavenge");
	print &ui_form_end([ [ undef, $text{'scav_now'} ] ]);
	}
&ui_print_footer("zone.cgi?zone=" . &urlize($zone), $text{'zone_return'});
