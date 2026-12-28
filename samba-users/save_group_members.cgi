#!/usr/bin/perl
# Add members to a group or remove them (removal after confirmation)
require './samba-users-lib.pl';
&ReadParse();
my $group = $in{'group'};
$group =~ s/^\s+|\s+$//g;
&error($text{'noGroup'}) if ($group eq '');
my $remove = $in{'op'} eq 'remove';
my $back = $in{'back'} =~ /^(user|computer)$/ ? "$1_view.cgi?$1=" . &urlize($in{'members'}) :
	   "group_view.cgi?group=" . &urlize($group);

my ($err, $gdn) = &find_object('group', $group);
&error(&html_escape($err)) if ($err);

# Names may contain blanks ("Domain Admins"), so only , ; and line breaks
# separate them
my (@dns, @names);
if ($in{'member_dn'} ne '') {
	@dns = ($in{'member_dn'});
	@names = ((&dn_split($dns[0]))[0]);
	}
else {
	@names = grep { $_ ne '' } map { s/^\s+|\s+$//gr } split(/[,;\r\n]+/, $in{'members'});
	&error($text{'need_members'}) if (!@names);
	foreach my $n (@names) {
		my ($nerr, $dn) = &resolve_name($n);
		&error(&html_escape($nerr)) if ($nerr);
		push(@dns, $dn);
		}
	}

if ($remove && !$in{'confirm'}) {
	&ui_print_header(&html_escape($group), $text{'remove_member_title'}, "");
	print "<p>", &text('remove_member_confirm', &html_escape(join(", ", @names)), &html_escape($group)), "</p>\n";
	print &ui_form_start("save_group_members.cgi", "post");
	foreach my $k (qw(group op back members member_dn)) { print &ui_hidden($k, $in{$k}) if (defined($in{$k})); }
	print &ui_hidden("confirm", 1);
	print &ui_form_end([ [ undef, $text{'op_remove'} ] ]);
	&ui_print_footer($back, $text{'group_return'});
	exit;
	}

my ($rv, $out) = &change_values($remove ? 'delete' : 'add', $gdn, 'member', @dns);
&error($text{'err_already_member'}) if ($rv && !$remove && $out =~ /already exists|already set|ENTRY_EXISTS|Attribute or value exists/i);
&show_cmd_error($out) if ($rv);
&webmin_log($remove ? 'remove' : 'add', 'member', join(", ", @names), { 'group' => $group });
&redirect($back);
