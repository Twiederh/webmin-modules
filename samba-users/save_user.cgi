#!/usr/bin/perl
require './samba-users-lib.pl';
&ReadParse();
my $username = $in{'username'};
$username =~ s/^\s+|\s+$//g;
&error($text{'noUser'}) if ($username eq '');
my $err = &check_sam($username, 20);
&error($err) if ($err);
&error($text{'need_password'}) if ($in{'password'} eq '');
&error($text{'password_mismatch'}) if ($in{'password'} ne $in{'password2'});
&error($text{'mustchange_noexpire'}) if ($in{'mustchange'} && $in{'noexpire'});

my ($rv, $out) = &create_user($username, $in{'password'},
	'given' => $in{'given'}, 'surname' => $in{'surname'},
	'phone' => $in{'phone'}, 'mail' => $in{'mail'},
	'description' => $in{'description'},
	'ou' => $in{'ou'} ne '' ? &relative_dn($in{'ou'}) : '');
&show_cmd_error($out) if ($rv);
&webmin_log('create', 'user', $username);

# samba-tool user create has no options for these: set them afterwards. It has
# one for the password change, but that fails in an OU with a comma in its name.
my ($ferr, $dn, $attrs) = &find_object('user', $username);
&error(&html_escape($ferr)) if ($ferr);
my $display = $in{'display'} ne '' ? $in{'display'} :
	      join(' ', grep { $_ ne '' } $in{'given'}, $in{'surname'});
my $uac = &ldif_val($attrs, 'userAccountControl') + 0;
my $new = $uac | ($in{'noexpire'} ? 0x10000 : 0) | ($in{'disabled'} ? 2 : 0);
my %changes;
$changes{'displayName'} = $display if ($display ne '' && $display ne &ldif_val($attrs, 'displayName'));
$changes{'userAccountControl'} = $new if ($new != $uac);
$changes{'pwdLastSet'} = 0 if ($in{'mustchange'});
if (%changes) {
	($rv, $out) = &apply_ldb_changes($dn, %changes);
	&show_cmd_error($out) if ($rv);
	}
&redirect("user_view.cgi?user=" . &urlize($username));
