#!/usr/local/bin/perl
# Synchronisierung mit weiteren RADIUS-Servern: Status und Einstellungen

use strict;
use warnings;
no warnings 'redefine';
no warnings 'uninitialized';
require './freeradius-lib.pl';
our (%text, %config, %in, $module_name);
&ReadParse();

&ui_print_header(undef, $text{'sync_title'}, "");
print "<p>$text{'sync_desc'}</p>\n";

my @cands = &list_sync_candidates();
my @servers = &list_sync_servers();

# Status der Gegenstellen
if (@servers) {
	my $local = &get_sync_data();
	my $digest = &sync_digest($local);
	print &ui_columns_start([ $text{'sync_server'}, $text{'sync_state'},
				  $text{'sync_counts'}, $text{'sync_version'} ],
				100, 0, undef, $text{'sync_status'});
	print &ui_columns_row([
		"<b>$text{'sync_local'}</b>",
		"-",
		&text('sync_counts_val', scalar(@{$local->{'clients'}}),
		      scalar(@{$local->{'vlan_rules'}})),
		do { my %m = &get_module_info($module_name); $m{'version'} } ]);
	foreach my $s (@servers) {
		my ($st, $err) = &remote_sync_call($s, "get_sync_status");
		my $state;
		if ($err || ref($st) ne 'HASH') {
			$state = "<font color=red>".&html_escape($err ||
				$text{'sync_eversion'})."</font>";
			}
		elsif ($st->{'digest'} eq $digest) {
			$state = "<font color=green>$text{'sync_insync'}</font>";
			}
		else {
			$state = "<font color=orange>$text{'sync_differs'}</font>";
			}
		print &ui_columns_row([
			&html_escape(&server_label($s)),
			$state,
			ref($st) eq 'HASH' ?
			    &text('sync_counts_val', $st->{'clients'}, $st->{'rules'}) : "",
			ref($st) eq 'HASH' ? &html_escape($st->{'version'}) : "",
			]);
		}
	print &ui_columns_end();
	print &ui_buttons_start();
	print &ui_buttons_row("sync_now.cgi", $text{'sync_now'},
			      $text{'sync_now_desc'});
	print &ui_buttons_end();
	}

# Einstellungen
print &ui_form_start("save_sync.cgi", "post");
print &ui_table_start($text{'sync_settings'}, "width=100%", 2);
if (@cands) {
	my %sel = map { $_, 1 } split(/\s+/, $config{'sync_servers'});
	print &ui_table_row($text{'sync_servers'},
		join("<br>\n", map { &ui_checkbox("server", $_->{'id'},
				    &html_escape(&server_label($_)),
				    $sel{$_->{'id'}}) } @cands));
	}
else {
	print &ui_table_row($text{'sync_servers'},
		"<i>".&text('sync_nocands', "../servers/")."</i>");
	}
print &ui_table_row($text{'sync_auto'},
	&ui_yesno_radio("auto", $config{'sync_auto'} ? 1 : 0)."<br>".
	$text{'sync_auto_hint'});
print &ui_table_end();
print &ui_form_end([ [ "save", $text{'save'} ] ]);

print "<p>$text{'sync_howto'}</p>\n";

&ui_print_footer("", $text{'index_return'});
