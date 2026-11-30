#!/usr/local/bin/perl
# Formular zum Anlegen oder Bearbeiten eines RADIUS-Clients

use strict;
use warnings;
no warnings 'redefine';
no warnings 'uninitialized';
require './freeradius-lib.pl';
our (%text, %in, @client_attrs);
&ReadParse();

my $c;
if ($in{'new'}) {
	&ui_print_header(undef, $text{'client_create'}, "");
	$c = { 'attrs' => { 'secret' => &random_secret(32),
			    'nas_type' => 'other' } };
	}
else {
	($c) = grep { $_->{'name'} eq $in{'name'} } &list_clients();
	$c || &error($text{'client_egone'});
	&ui_print_header(undef, $text{'client_edit'}, "");
	}
my $a = $c->{'attrs'};

print &ui_form_start("save_client.cgi", "post");
print &ui_hidden("new", $in{'new'});
print &ui_hidden("old", $c->{'name'});
print &ui_table_start($text{'client_header'}, "width=100%", 2);

print &ui_table_row($text{'client_name'},
	&ui_textbox("name", $c->{'name'}, 30)." ".$text{'client_name_hint'});

print &ui_table_row($text{'client_addr'},
	&ui_textbox("addr", $in{'new'} ? "" : &client_address($c), 40)."<br>".
	$text{'client_addr_hint'});

print &ui_table_row($text{'client_secret'},
	&ui_textbox("secret", $a->{'secret'}, 40, 0, undef,
		    "autocomplete='off' spellcheck='false'").
	" ".&ui_checkbox("gensecret", 1, $text{'client_gensecret'}, 0));

print &ui_table_row($text{'client_shortname'},
	&ui_textbox("shortname", $a->{'shortname'}, 30));

my @types = map { [ $_, $_ ] }
	    ( 'other', 'cisco', 'juniper', 'livingston', 'computone',
	      'max40xx', 'multitech', 'netserver', 'pathras', 'patton',
	      'portslave', 'tc', 'usrhiper' );
print &ui_table_row($text{'client_nastype'},
	&ui_select("nas_type", $a->{'nas_type'},
		   [ [ "", $text{'clients_default'} ], @types ], 1, 0, 1));

my @ma = ( [ "", $text{'clients_default'} ], [ "yes", $text{'yes'} ],
	   [ "no", $text{'no'} ], [ "auto", $text{'client_auto'} ] );
print &ui_table_row($text{'client_ma'},
	&ui_select("require_message_authenticator",
		   $a->{'require_message_authenticator'}, \@ma, 1, 0, 1).
	"<br>".$text{'client_ma_hint'});
print &ui_table_row($text{'client_lps'},
	&ui_select("limit_proxy_state", $a->{'limit_proxy_state'}, \@ma,
		   1, 0, 1));

print &ui_table_row($text{'client_comment'},
	&ui_textbox("comment", $c->{'comment'}, 60));

if (!$in{'new'}) {
	my @other = grep { &indexof($_, @client_attrs) < 0 } sort keys %$a;
	if (@other) {
		print &ui_table_row($text{'client_other'},
			join("<br>", map { "<tt>".&html_escape("$_ = $a->{$_}").
					   "</tt>" } @other));
		}
	}

print &ui_table_end();
if ($in{'new'}) {
	print &ui_form_end([ [ "save", $text{'create'} ] ]);
	}
else {
	print &ui_form_end([ [ "save", $text{'save'} ],
			     [ "delete", $text{'delete'} ] ]);
	}

&ui_print_footer("list_clients.cgi", $text{'clients_return'});
