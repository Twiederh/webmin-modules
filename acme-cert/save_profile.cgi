#!/usr/bin/perl
# save_profile.cgi -- save or delete a credential profile; a changed
# profile is sent to the servers selected for distribution
require './acme-cert-lib.pl';
our (%text, %config, %in);
&ReadParse();
&error_setup($text{'profile_err'});

my ($p, $oldcred);
if ($in{'new'}) {
	$p = { };
	$oldcred = {};
	}
else {
	$p = &ac_get_profile($in{'id'}) || &error($text{'profile_egone'});
	$oldcred = &ac_get_profile_cred($p->{'id'});
	}

if ($in{'delete'}) {
	!&ac_profile_users($p->{'id'}) || &error($text{'profile_eused'});
	&ac_confirm("save_profile.cgi", $text{'profile_delete_title'},
		&text('profile_delete_rusure', "<tt>" . &html_escape($p->{'name'}) . "</tt>"),
		$text{'edit_delete'}, { 'id' => $p->{'id'}, 'delete' => 1 });
	&ac_delete_profile($p->{'id'});
	&webmin_log("delete", "profile", $p->{'id'});
	}
else {
	$in{'name'} =~ s/^\s+|\s+$//g;
	$in{'name'} ne '' && $in{'name'} !~ /[\r\n]/ || &error($text{'profile_ename'});
	foreach my $o (&ac_list_profiles()) {
		&error($text{'profile_eclash'})
			if (lc($o->{'name'}) eq lc($in{'name'}) && $o->{'id'} ne ($p->{'id'} || ''));
		}
	my ($hook, $cred) = &ac_parse_dns_inputs($p->{'dns'}, $oldcred);
	$p->{'name'} = $in{'name'};
	$p->{'dns'} = $hook;
	$p->{'id'} ||= &ac_new_profile_id($in{'name'});
	# changed on this server: from now on a local profile
	$p->{'central'} = '';
	$p->{'updated'} = time();
	&ac_save_profile($p, $cred) || &error("$!");
	&webmin_log($in{'new'} ? "create" : "modify", "profile", $p->{'id'});
	}

# Send to the selected servers
my @servers = &ac_dist_selected();
if (@servers) {
	my @res = &ac_distribute(@servers);
	if (grep { !$_->{'ok'} } @res) {
		&ui_print_header(undef, $text{'dist_title'}, "");
		print "<p>$text{'profile_saved_dist'}</p>\n";
		print &ui_columns_start([ $text{'dist_server'}, $text{'dist_last'} ], 100);
		print &ui_columns_row([ &html_escape($_->{'label'}),
			$_->{'ok'} ? &ac_ok(&html_escape($_->{'msg'})) : &ac_bad(&html_escape($_->{'msg'})) ])
			foreach (@res);
		print &ui_columns_end();
		&ui_print_footer("profiles.cgi", $text{'profiles_return'});
		exit;
		}
	}
&redirect("profiles.cgi");
