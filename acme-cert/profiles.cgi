#!/usr/bin/perl
# profiles.cgi -- credential profiles and their distribution to other
# Webmin servers
require './acme-cert-lib.pl';
our (%text, %config, %in);
&ReadParse();
&ui_print_header(undef, $text{'profiles_title'}, "");
&ac_nav('profiles');

print "<p>$text{'profiles_desc'}</p>\n";
print "<p><a href='edit_profile.cgi?new=1'>$text{'profiles_new'}</a></p>\n";
my @profiles = &ac_list_profiles();
if (!@profiles) {
	print "<p>$text{'profiles_none'}</p>\n";
	}
else {
	print &ui_columns_start([ $text{'profiles_name'}, $text{'edit_dns'}, $text{'profiles_used'},
				  $text{'profiles_origin'} ], 100);
	foreach my $p (@profiles) {
		my @users = &ac_profile_users($p->{'id'});
		print &ui_columns_row([
			"<a href='edit_profile.cgi?id=" . &urlize($p->{'id'}) . "'>" .
				&html_escape($p->{'name'}) . "</a>",
			&html_escape(&ac_dns_label($p->{'dns'})),
			join("<br>", map { &html_escape($_->{'name'} || $_->{'id'}) } @users) || "-",
			$p->{'central'} ? &text('profiles_from', &html_escape($p->{'central'})) : $text{'profiles_local'},
			]);
		}
	print &ui_columns_end();
	}

# --- Distribution -----------------------------------------------------
print &ui_subheading($text{'dist_title'});
my @servers = &ac_dist_servers();
if (!@servers) {
	print "<p>$text{'dist_noservers'}</p>\n";
	}
else {
	my %want = map { $_ => 1 } split(/\s+/, $config{'dist_servers'} || '');
	my %st;
	&read_file("$module_config_directory/dist.status", \%st);
	print "<p>$text{'dist_desc'}</p>\n";
	print &ui_form_start("distribute.cgi", "post");
	print &ui_columns_start([ "", $text{'dist_server'}, $text{'dist_last'} ], 100);
	foreach my $s (@servers) {
		my ($t, $ok, $msg) = split(/\t/, $st{$s->{'host'}} || '', 3);
		print &ui_columns_row([
			&ui_checkbox("server", $s->{'host'}, "", $want{$s->{'host'}}),
			&html_escape(&ac_server_label($s)),
			$t ? &ac_datetime($t) . " " . ($ok ? &ac_ok(&html_escape($msg)) : &ac_bad(&html_escape($msg))) : "-",
			]);
		}
	print &ui_columns_end();
	print &ui_form_end([ [ "save", $text{'dist_save'} ] ]);
	}
&ui_print_footer("index.cgi", $text{'index_return'});
