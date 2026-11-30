#!/usr/local/bin/perl
# Liste der RADIUS-Clients (NAS) aus clients.conf

use strict;
use warnings;
no warnings 'redefine';
no warnings 'uninitialized';
require './freeradius-lib.pl';
our (%text);

&ui_print_header(undef, $text{'clients_title'}, "");

my @clients = &list_clients();
my @links = ( &ui_link("edit_client.cgi?new=1", $text{'clients_add'}) );
print &ui_links_row(\@links);
if (@clients) {
	print &ui_columns_start([ $text{'clients_name'}, $text{'clients_addr'},
				  $text{'clients_shortname'},
				  $text{'clients_nastype'},
				  $text{'clients_ma'},
				  $text{'clients_comment'} ], 100, 0, undef,
				undef);
	foreach my $c (@clients) {
		my $a = $c->{'attrs'};
		my $ma = $a->{'require_message_authenticator'};
		print &ui_columns_row([
			&ui_link("edit_client.cgi?name=".&urlize($c->{'name'}),
				 &html_escape($c->{'name'})),
			"<tt>".&html_escape(&client_address($c))."</tt>",
			&html_escape($a->{'shortname'}),
			&html_escape($a->{'nas_type'}),
			$ma eq '' ? $text{'clients_default'} : &html_escape($ma),
			&html_escape($c->{'comment'}),
			]);
		}
	print &ui_columns_end();
	print &ui_links_row(\@links);
	}
else {
	print "<b>$text{'clients_none'}</b><p>\n";
	}
print "<p>",&text('clients_file', "<tt>".&html_escape(&get_clients_file())."</tt>"),
      "</p>\n";

&ui_print_footer("", $text{'index_return'});
