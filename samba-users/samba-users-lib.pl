#!/usr/bin/perl
# samba-users-lib.pl
# Library functions for the Samba Users/Groups/Computers Webmin module.
#
# User/group/computer management goes through 'samba-tool user|group|computer ...'.
# When run locally as root on the domain controller, samba-tool talks to the
# local database directly and needs no credentials at all -- that's the
# default ("local") mode here. An optional "remote" mode adds -H ldap://<server>
# and -U <user> (password passed via the PASSWD environment variable) for
# managing a DC from a different machine.
#
# Editing arbitrary attributes of an existing user (mail, description, ...) is
# not exposed as dedicated samba-tool subcommands, so that feature uses
# 'ldbmodify' directly against the local sam.ldb -- which, like samba-tool in
# local mode, needs no credentials when run as root on the DC itself.

BEGIN { push(@INC, ".."); };
use WebminCore;
&init_config();

our (%text, %config, %in);

# ---------------------------------------------------------------------
# Config accessors
# ---------------------------------------------------------------------

sub samba_tool_path
{
return $config{'samba_tool'} && $config{'samba_tool'} ne '' ?
	$config{'samba_tool'} : '/usr/bin/samba-tool';
}

sub ldbmodify_path
{
return $config{'ldbmodify'} && $config{'ldbmodify'} ne '' ?
	$config{'ldbmodify'} : '/usr/bin/ldbmodify';
}

sub ldb_path
{
return $config{'ldb_path'} && $config{'ldb_path'} ne '' ?
	$config{'ldb_path'} : '/var/lib/samba/private/sam.ldb';
}

sub is_remote
{
return (($config{'mode'} || 'local') eq 'remote');
}

# -H ldap://server -U user, only added in "remote" mode. In local mode
# (the default, for Webmin running on the DC itself) samba-tool operates
# directly on the local database and no arguments are needed here.
sub target_args
{
my @a;
if (&is_remote()) {
	my $srv = $config{'dc_server'} && $config{'dc_server'} ne '' ?
		$config{'dc_server'} : 'localhost';
	push(@a, '-H', "ldap://$srv");
	my $user = $config{'admin_user'} && $config{'admin_user'} ne '' ?
		$config{'admin_user'} : 'Administrator';
	push(@a, '-U', $user);
	}
return @a;
}

# ---------------------------------------------------------------------
# Command execution -- no shell involved, arguments go straight to exec()
# ---------------------------------------------------------------------

sub run_cmd
{
my (@args) = @_;
local $ENV{'PASSWD'} = $config{'admin_pass'}
	if (&is_remote() && defined($config{'admin_pass'}) && $config{'admin_pass'} ne '');
my $pid = open(my $fh, "-|");
if (!defined($pid)) {
	return (-1, "fork() failed: $!");
	}
if ($pid == 0) {
	open(STDERR, ">&STDOUT");
	exec(@args) or exit(127);
	}
local $/ = undef;
my $out = <$fh>;
close($fh);
my $rv = $? >> 8;
return ($rv, $out);
}

# Like run_cmd, but also feeds $input on the child's stdin (used for
# ldbmodify, which reads an LDIF changerecord from stdin).
sub run_cmd_input
{
my ($input, @args) = @_;
pipe(my $out_rd, my $out_wr) or return (-1, "pipe() failed: $!");
pipe(my $in_rd, my $in_wr) or return (-1, "pipe() failed: $!");
my $pid = fork();
if (!defined($pid)) {
	return (-1, "fork() failed: $!");
	}
if ($pid == 0) {
	close($out_rd);
	close($in_wr);
	open(STDOUT, ">&", $out_wr) or exit(126);
	open(STDERR, ">&", $out_wr) or exit(126);
	open(STDIN, "<&", $in_rd) or exit(126);
	close($out_wr);
	close($in_rd);
	exec(@args) or exit(127);
	}
close($out_wr);
close($in_rd);
print $in_wr $input;
close($in_wr);
local $/ = undef;
my $out = <$out_rd>;
close($out_rd);
waitpid($pid, 0);
my $rv = $? >> 8;
return ($rv, $out);
}

sub run_samba
{
my (@subargs) = @_;
my @cmd = ( &samba_tool_path(), @subargs, &target_args() );
return &run_cmd(@cmd);
}

sub run_ldb_input
{
my ($ldif) = @_;
my @cmd = ( &ldbmodify_path(), '-H', &ldb_path() );
return &run_cmd_input($ldif, @cmd);
}

# ---------------------------------------------------------------------
# Parsing helpers
# ---------------------------------------------------------------------

# Plain "one name per line" output (user/group/computer list)
sub parse_list
{
my ($out) = @_;
my @names;
foreach my $line (split(/\n/, $out)) {
	$line =~ s/^\s+//; $line =~ s/\s+$//;
	push(@names, $line) if ($line ne '');
	}
return sort { lc($a) cmp lc($b) } @names;
}

# LDIF output of 'samba-tool user|group|computer show'. Returns
# ($dn, \%attrs) where %attrs maps attribute name -> arrayref of values.
sub parse_ldif
{
my ($out) = @_;
my $dn;
my %attrs;
foreach my $line (split(/\n/, $out)) {
	next if ($line =~ /^\s*#/ || $line =~ /^\s*$/);
	if ($line =~ /^([A-Za-z][A-Za-z0-9;.-]*):\s?(.*)$/) {
		my ($k, $v) = ($1, $2);
		if (lc($k) eq 'dn') {
			$dn = $v;
			next;
			}
		push(@{$attrs{$k}}, $v);
		}
	}
return ($dn, \%attrs);
}

sub ldif_val
{
my ($attrs, $key) = @_;
return $attrs->{$key} && @{$attrs->{$key}} ? $attrs->{$key}[0] : '';
}

sub user_account_disabled
{
my ($attrs) = @_;
my $uac = &ldif_val($attrs, 'userAccountControl');
return ($uac ne '' && ($uac + 0) & 2) ? 1 : 0;
}

# ---------------------------------------------------------------------
# Users
# ---------------------------------------------------------------------

sub list_users { return &run_samba('user', 'list'); }
sub show_user { my ($u) = @_; return &run_samba('user', 'show', $u); }
sub delete_user { my ($u) = @_; return &run_samba('user', 'delete', $u); }
sub enable_user { my ($u) = @_; return &run_samba('user', 'enable', $u); }
sub disable_user { my ($u) = @_; return &run_samba('user', 'disable', $u); }

sub create_user
{
my ($username, $password, %opts) = @_;
my @args = ('user', 'create', $username, $password);
push(@args, '--given-name=' . $opts{'given'}) if ($opts{'given'} ne '');
push(@args, '--surname=' . $opts{'surname'}) if ($opts{'surname'} ne '');
push(@args, '--display-name=' . $opts{'display'}) if ($opts{'display'} ne '');
push(@args, '--mail-address=' . $opts{'mail'}) if ($opts{'mail'} ne '');
push(@args, '--description=' . $opts{'description'}) if ($opts{'description'} ne '');
push(@args, '--must-change-at-next-login') if ($opts{'mustchange'});
return &run_samba(@args);
}

sub setpassword_user
{
my ($u, $pw, $mustchange) = @_;
my @args = ('user', 'setpassword', $u, '--newpassword=' . $pw);
push(@args, '--must-change-at-next-login') if ($mustchange);
return &run_samba(@args);
}

sub setexpiry_user
{
my ($u, $days, $noexpiry) = @_;
my @args = ('user', 'setexpiry', $u);
push(@args, $noexpiry ? '--noexpiry' : ('--days=' . $days));
return &run_samba(@args);
}

# Editable free-form attributes for an existing user, via ldbmodify
our @USER_EDIT_ATTRS = ('displayName', 'givenName', 'sn', 'mail', 'description',
			 'telephoneNumber', 'physicalDeliveryOfficeName',
			 'department', 'company', 'title');

sub edit_user_attrs
{
my ($dn, %changes) = @_;
return &apply_ldb_changes($dn, %changes);
}

sub apply_ldb_changes
{
my ($dn, %changes) = @_;
my $ldif = "dn: $dn\nchangetype: modify\n";
foreach my $attr (sort keys %changes) {
	my $val = $changes{$attr};
	$ldif .= "replace: $attr\n";
	$ldif .= "$attr: $val\n" if ($val ne '');
	$ldif .= "-\n";
	}
return &run_ldb_input($ldif);
}

# ---------------------------------------------------------------------
# Groups
# ---------------------------------------------------------------------

sub list_groups { return &run_samba('group', 'list'); }
sub show_group { my ($g) = @_; return &run_samba('group', 'show', $g); }
sub group_members_raw { my ($g) = @_; return &run_samba('group', 'listmembers', $g); }
sub delete_group { my ($g) = @_; return &run_samba('group', 'delete', $g); }

sub create_group
{
my ($name, %opts) = @_;
my @args = ('group', 'add', $name);
push(@args, '--description=' . $opts{'description'}) if ($opts{'description'} ne '');
push(@args, '--group-scope=' . $opts{'scope'}) if ($opts{'scope'} ne '');
push(@args, '--group-type=' . $opts{'type'}) if ($opts{'type'} ne '');
return &run_samba(@args);
}

sub add_group_members
{
my ($g, $members) = @_;
return &run_samba('group', 'addmembers', $g, $members);
}

sub remove_group_members
{
my ($g, $members) = @_;
return &run_samba('group', 'removemembers', $g, $members);
}

# ---------------------------------------------------------------------
# Computers
# ---------------------------------------------------------------------

sub list_computers { return &run_samba('computer', 'list'); }
sub show_computer { my ($c) = @_; return &run_samba('computer', 'show', $c); }
sub delete_computer { my ($c) = @_; return &run_samba('computer', 'delete', $c); }

sub create_computer
{
my ($name, %opts) = @_;
my @args = ('computer', 'create', $name);
push(@args, '--description=' . $opts{'description'}) if ($opts{'description'} ne '');
return &run_samba(@args);
}

1;
