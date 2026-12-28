#!/usr/bin/perl
# Create or change a password settings object, and say who it applies to
require './samba-users-lib.pl';
&ReadParse();
my $p;
if ($in{'name'} ne '' && !$in{'new'}) {
	my ($err, @l) = &list_psos();
	&show_cmd_error($err) if ($err);
	($p) = grep { $_->{'name'} eq $in{'name'} } @l;
	&error(&text('err_notfound', &html_escape($in{'name'}))) if (!$p);
	}

if ($in{'save'}) {
	my $name = $in{'name'};
	$name =~ s/^\s+|\s+$//g;
	&error($text{'pso_badname'}) if ($name !~ /^[^\-\s,+"\\<>;=\/#\0-\x1f][^,+"\\<>;=\/#\0-\x1f]{0,63}$/);
	&error($text{'pso_badprec'}) if ($in{'precedence'} !~ /^\d{1,9}$/ || $in{'precedence'} < 1);
	my ($err, @args) = &policy_args(1, \%in);
	&error($err) if ($err);
	# Who it applies to: check all names before anything is changed
	my %have = map { lc($_) => $_ } @{$p ? $p->{'applies'} : []};
	my (%want, @add);
	foreach my $n (grep { $_ ne '' } map { s/^\s+|\s+$//gr } split(/[,;\r\n]+/, $in{'applies'})) {
		my ($nerr, $dn) = &resolve_name($n);
		&error(&html_escape($nerr)) if ($nerr);
		my ($rv, $out, @e) = &ldb_search($dn, 'base', '(objectClass=*)', 'objectClass', 'groupType', 'sAMAccountName');
		&show_cmd_error($out) if ($rv || !@e);
		my %c = map { lc($_) => 1 } @{$e[0]->[1]->{'objectClass'} || []};
		# As on Windows: users and global security groups
		&error(&text('pso_badtarget', &html_escape($n)))
			if (!($c{'user'} && !$c{'computer'}) && !($c{'group'} && (&ldif_val($e[0]->[1], 'groupType') & 0xffffffff) == 0x80000002));
		push(@add, &ldif_val($e[0]->[1], 'sAMAccountName')) if (!$have{lc($dn)} && !$want{lc($dn)});
		$want{lc($dn)} = 1;
		}
	my ($rv, $out) = &run_samba('domain', 'passwordsettings', 'pso',
		$p ? ('set', $name, "--precedence=$in{'precedence'}") : ('create', $name, $in{'precedence'}), @args);
	&show_cmd_error($out) if ($rv);
	foreach my $n (@add) {
		($rv, $out) = &run_samba('domain', 'passwordsettings', 'pso', 'apply', $name, $n);
		&show_cmd_error($out) if ($rv);
		}
	foreach my $dn (map { $have{$_} } grep { !$want{$_} } keys %have) {
		($rv, $out) = &change_values('delete', $p->{'dn'}, 'msDS-PSOAppliesTo', $dn);
		&show_cmd_error($out) if ($rv);
		}
	&webmin_log($p ? 'modify' : 'create', 'pso', $name);
	&redirect("pwpolicy.cgi");
	exit;
	}

my $v = $p;
if (!$v) {
	# Start from what applies now
	my ($err, $d) = &domain_policy();
	&show_cmd_error($err) if ($err);
	$v = { %$d, 'precedence' => 10, 'applies' => [] };
	}
my @names;
foreach my $dn (@{$v->{'applies'}}) {
	my ($rv, $out, @e) = &ldb_search($dn, 'base', '(objectClass=*)', 'sAMAccountName');
	push(@names, @e ? &ldif_val($e[0]->[1], 'sAMAccountName') : (&dn_split($dn))[0]);
	}
&ui_print_header($p ? &html_escape($p->{'name'}) : undef, $text{$p ? 'pso_edit' : 'pso_new'}, "");
print &ui_form_start("pso.cgi", "post"), &ui_hidden("save", 1);
print $p ? &ui_hidden("name", $p->{'name'}) : &ui_hidden("new", 1);
print &ui_table_start($text{'pso_title'}, undef, 2);
print &ui_table_row($text{'pso_name'}, $p ? &html_escape($p->{'name'}) : &ui_textbox("name", "", 40));
print &ui_table_row($text{'pso_precedence'}, &ui_textbox("precedence", $v->{'precedence'}, 6) . " <i>$text{'pso_precedence_hint'}</i>");
print &policy_rows($v);
print &ui_table_row($text{'pso_applies'}, &ui_textarea("applies", join("\n", @names), 5, 50) . "<br><i>$text{'pso_applies_hint'}</i>");
print &ui_table_end(), &ui_form_end([ [ undef, $text{'save'} ] ]);
&ui_print_footer("pwpolicy.cgi", $text{'pol_title'});
