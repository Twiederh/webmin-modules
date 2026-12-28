#!/usr/bin/perl
require './samba-users-lib.pl';
&ReadParse();
my $user = $in{'user'};
&error($text{'noUser'}) if ($user eq '');
my ($err, $dn, $attrs) = &find_object('user', $user);
&error(&html_escape($err)) if ($err);

# Only what was changed is written, so attributes with several values keep
# the others unless their field was edited
my %changes;
foreach my $attr (@USER_EDIT_ATTRS) {
	next if (!defined($in{"attr_$attr"}));
	my $v = $in{"attr_$attr"};
	$v =~ s/\r\n/\n/g;
	$v =~ s/^\s+|\s+$//g;
	if ($attr eq 'manager' && $v ne '' && $v !~ /=/) {
		(my $rerr, $v) = &resolve_name($v);
		&error(&html_escape($rerr)) if ($rerr);
		}
	(my $old = &ldif_val($attrs, $attr)) =~ s/\r\n/\n/g;
	$changes{$attr} = $v if ($v ne $old);
	}
if (%changes) {
	my ($rv, $out) = &apply_ldb_changes($dn, %changes);
	&show_cmd_error($out) if ($rv);
	&webmin_log('modify', 'user', $user, { 'attrs' => join(' ', sort keys %changes) });
	}
&redirect("user_view.cgi?user=" . &urlize($user));
