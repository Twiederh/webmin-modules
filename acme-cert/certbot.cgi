#!/usr/bin/perl
# certbot.cgi -- certificates and installation of certbot, for the move
# to acme.sh
require './acme-cert-lib.pl';
our (%text, %config, %in);
&ReadParse();
&ui_print_header(undef, $text{'certbot_title'}, "");
&ac_nav('certbot');

my $s = &ac_certbot_status();
my @certs = &ac_certbot_certs();

print "<p>$text{'certbot_desc'}</p>\n";
print &ui_table_start($text{'certbot_install'}, "width=100%", 2);
print &ui_table_row($text{'certbot_bin'}, $s->{'bin'} ? "<tt>" . &html_escape($s->{'bin'}) . "</tt>" : "-");
my @how;
push(@how, "pipx: <tt>" . &html_escape(join(" ", @{$s->{'pipx_pkgs'}})) . "</tt>") if ($s->{'pipx'});
push(@how, $text{'certbot_pkg'}) if ($s->{'pkg'});
push(@how, "snap") if ($s->{'snap'});
print &ui_table_row($text{'certbot_how'}, join(", ", @how) || "-");
my @start;
push(@start, map { "<tt>$_</tt>" } @{$s->{'timers'} || []});
push(@start, "<tt>$s->{'crond'}</tt>") if ($s->{'crond'});
push(@start, map { "crontab: <tt>" . &html_escape($_) . "</tt>" } @{$s->{'cronlines'} || []});
print &ui_table_row($text{'certbot_start'}, join("<br>", @start) || "-");
print &ui_table_end();

print &ui_subheading($text{'certbot_certs'});
if (!@certs) {
	print "<p>$text{'certbot_none'}</p>\n";
	}
else {
	print &ui_columns_start([ $text{'certbot_name'}, $text{'index_domains'}, $text{'index_valid'},
				  $text{'certbot_replaced'}, $text{'certbot_refs'}, $text{'index_actions'} ], 100);
	foreach my $cb (@certs) {
		my $cov = &ac_covered_by(@{$cb->{'names'}});
		my @refs = &ac_certbot_refs($cb->{'name'});
		print &ui_columns_row([
			&html_escape($cb->{'name'}),
			join("<br>", map { &html_escape($_) } @{$cb->{'names'}}),
			$cb->{'notafter'} ? &ac_date($cb->{'notafter'}) : "-",
			$cov ? &ac_ok(&html_escape($cov->{'name'} || $cov->{'id'})) : &ac_warn_html($text{'certbot_notreplaced'}),
			@refs ? &ac_warn_html(join("<br>", map { "<tt>" . &html_escape($_) . "</tt>" } @refs)) : "-",
			join(" | ",
			     !$cov ? ("<a href='edit.cgi?new=1&from_certbot=1&domains=" . &urlize(join(" ", @{$cb->{'names'}})) .
				      "'>$text{'certbot_create'}</a>") : (),
			     $cov && @refs ? ("<a href='certbot_switch.cgi?name=" . &urlize($cb->{'name'}) . "'>$text{'certbot_switch'}</a>") : (),
			     @refs ? () : ("<a href='certbot_delete.cgi?name=" . &urlize($cb->{'name'}) . "'>$text{'certbot_delete'}</a>")) || "-",
			]);
		}
	print &ui_columns_end();
	print "<p><small>$text{'certbot_refs_desc'}</small></p>\n";
	}

if ($s->{'bin'} || $s->{'pipx'} || @{$s->{'timers'} || []} || $s->{'crond'} || @{$s->{'cronlines'} || []}) {
	print &ui_hr();
	print &ui_buttons_start();
	print &ui_buttons_row("certbot_remove.cgi", $text{'certbot_remove'},
		@certs ? &ac_warn_html(&text('certbot_remove_left', scalar(@certs))) . " " . $text{'certbot_remove_desc'}
		       : $text{'certbot_remove_desc'});
	print &ui_buttons_end();
	}
&ui_print_footer("index.cgi", $text{'index_return'});
