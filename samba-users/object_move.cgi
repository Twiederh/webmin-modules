#!/usr/bin/perl
# Rename an object in the directory and/or move it to another container
require './samba-users-lib.pl';
&ReadParse();
my %view = ('user' => 'users', 'group' => 'groups', 'computer' => 'computers', 'ou' => 'ous');
my ($kind, $name) = ($in{'kind'}, $in{'name'});
&error($text{'show_err'}) if (!$view{$kind} || $name eq '');
my ($err, $dn, $attrs) = $kind eq 'ou' ? (undef, $name, {}) : &find_object($kind, $name);
&error(&html_escape($err)) if ($err);
my ($cn, $parent) = &dn_split($dn);
my $back = $kind eq 'ou' ? "index.cgi?view=ous" : "${kind}_view.cgi?$kind=" . &urlize($name);

if ($in{'save'}) {
	my $new = $in{'cn'};
	$new =~ s/^\s+|\s+$//g;
	&error($text{'need_cn'}) if ($new eq '' || length($new) > 64);
	&error($text{'ou_into_self'}) if ($kind eq 'ou' && lc($in{'parent'}) =~ /(^|,)\Q@{[lc($dn)]}\E$/);
	if ($new ne $cn || lc($in{'parent'}) ne lc($parent)) {
		my ($rv, $out) = &move_object($dn, $new, $in{'parent'});
		&show_cmd_error($out) if ($rv);
		&webmin_log('move', $kind, $name, { 'cn' => $new, 'parent' => $in{'parent'} });
		}
	&redirect($back);
	exit;
	}

&ui_print_header(&html_escape($cn), $text{'move'}, "");
print "<p><i>", $text{$kind eq 'user' ? 'move_hint_user' : 'move_hint'}, "</i></p>\n" if ($kind ne 'ou');
print &ui_form_start("object_move.cgi", "post");
print &ui_hidden("kind", $kind), &ui_hidden("name", $name), &ui_hidden("save", 1);
print &ui_table_start($text{'move'}, undef, 2);
print &ui_table_row($text{'f_cn'}, $kind eq 'computer' ? &html_escape($cn) . &ui_hidden("cn", $cn) :
	&ui_textbox("cn", $cn, 40, 0, 64));
my @c = grep { $kind ne 'ou' || $_->[0] !~ /(^|,)\Q$dn\E$/i && $_->[0] =~ /^OU=/i } &list_containers();
unshift(@c, [ &domain_nc(), &container_label(&domain_nc()) ]) if ($kind eq 'ou');
print &ui_table_row($text{'f_container'}, &ui_select("parent", $parent, \@c, 1, 0, 1));
print &ui_table_end();
print &ui_form_end([ [ undef, $text{'save'} ] ]);
&ui_print_footer($back, $text{'index_return'});
