#!/usr/bin/perl
# Create or modify a group
require './samba-users-lib.pl';
&ReadParse();
my ($group, $name) = ($in{'group'}, $in{'name'});
$name =~ s/^\s+|\s+$//g;
&error($text{'noGroup'}) if ($name eq '');
if ($name ne $group) {
	my $serr = &check_sam($name, 64);
	&error($serr) if ($serr);
	}

if ($group eq '') {
	my ($rv, $out) = &create_group($name, 'description' => $in{'description'},
		'scope' => $in{'scope'}, 'type' => $in{'type'},
		'ou' => $in{'ou'} ne '' ? &relative_dn($in{'ou'}) : '');
	&show_cmd_error($out) if ($rv);
	&webmin_log('create', 'group', $name);
	}

my ($err, $dn, $attrs) = &find_object('group', $group ne '' ? $group : $name);
&error(&html_escape($err)) if ($err);
my %changes;
foreach my $a ('description', 'mail') {
	$changes{$a} = $in{$a} if ($in{$a} ne &ldif_val($attrs, $a));
	}
$changes{'sAMAccountName'} = $name if ($group ne '' && $name ne $group);
my ($scope, $type, $builtin) = &group_kind($attrs);
if ($group ne '' && !$builtin && $GROUP_SCOPES{$in{'scope'}}) {
	my $want = $GROUP_SCOPES{$in{'scope'}} - ($in{'type'} eq 'Security' ? 2147483648 : 0);
	if ($want != &ldif_val($attrs, 'groupType')) {
		# AD only changes between global and domain local by way of universal
		if ("$scope$in{'scope'}" =~ /^(GlobalDomain|DomainGlobal)$/) {
			my ($rv, $out) = &apply_ldb_changes($dn, 'groupType' => 8 - ($type eq 'Security' ? 2147483648 : 0));
			&show_cmd_error($out) if ($rv);
			}
		$changes{'groupType'} = $want;
		}
	}
if (%changes) {
	my ($rv, $out) = &apply_ldb_changes($dn, %changes);
	&show_cmd_error($out) if ($rv);
	&webmin_log('modify', 'group', $name, { 'attrs' => join(' ', sort keys %changes) }) if ($group ne '');
	}
&redirect("group_view.cgi?group=" . &urlize($name));
