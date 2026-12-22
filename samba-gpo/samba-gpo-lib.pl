#!/usr/bin/perl
# samba-gpo-lib.pl
# Library functions for the Samba Group Policy Webmin module.
#
# All work goes through 'samba-tool gpo ...' on the domain controller, which
# creates the AD objects (CN={GUID},CN=Policies,...) and the SYSVOL folders.
# Commands run without a shell: arguments go straight to exec().

BEGIN { push(@INC, ".."); };
use WebminCore;
&init_config();
require './wm-buttons.pl';

our (%text, %config, %in);

# ---------------------------------------------------------------------
# Config accessors
# ---------------------------------------------------------------------

sub samba_tool_path
{
return $config{'samba_tool'} && $config{'samba_tool'} ne '' ? $config{'samba_tool'} : '/usr/bin/samba-tool';
}

# ---------------------------------------------------------------------
# Command execution -- no shell
# ---------------------------------------------------------------------

sub run_cmd
{
my ($env, @args) = @_;
my $pid = open(my $fh, "-|");
if (!defined($pid)) {
	return (-1, "fork() failed: $!");
	}
if ($pid == 0) {
	# Webmin ties the CGI's STDIN/STDOUT; release them before reopening
	untie(*STDIN); untie(*STDOUT); untie(*STDERR);
	open(STDIN, "<", "/dev/null");
	open(STDERR, ">&STDOUT");
	foreach my $k (keys %$env) { $ENV{$k} = $env->{$k}; }
	exec(@args) or exit(127);
	}
local $/ = undef;
my $out = <$fh>;
close($fh);
my $rv = $? >> 8;
return ($rv, defined($out) ? $out : '');
}

# Credentials for the write commands: a domain admin account with its
# password, passed in the PASSWD environment variable (not on the command
# line). Without an admin account, samba-tool uses the machine account.
sub gpo_cmd
{
my (@args) = @_;
my %env;
my @auth;
if ($config{'admin_user'} && $config{'admin_user'} ne '') {
	@auth = ('-U', $config{'admin_user'});
	$env{'PASSWD'} = $config{'admin_pass'} if (defined($config{'admin_pass'}) && $config{'admin_pass'} ne '');
	}
return &run_cmd(\%env, &samba_tool_path(), 'gpo', @args, @auth);
}

# ---------------------------------------------------------------------
# Input checks -- values are passed as arguments, but reject odd input early
# ---------------------------------------------------------------------

sub valid_guid
{
my ($g) = @_;
return defined($g) && $g =~ /^\{?[0-9A-Fa-f]{8}-(?:[0-9A-Fa-f]{4}-){3}[0-9A-Fa-f]{12}\}?$/;
}

sub valid_dn
{
my ($dn) = @_;
return defined($dn) && length($dn) < 1000 &&
	$dn =~ /^[A-Za-z]+=[^\x00-\x1f]+(,[A-Za-z]+=[^\x00-\x1f]+)*$/;
}

sub valid_name
{
my ($n) = @_;
return defined($n) && $n =~ /\S/ && length($n) <= 200 &&
	$n !~ /[\x00-\x1f]/ && $n !~ /^-/;
}

# ---------------------------------------------------------------------
# samba-tool gpo wrappers
# ---------------------------------------------------------------------

# Returns (rv, raw output, \@gpos). Each GPO is a hash with the keys
# guid, 'display name', path, dn, version, flags (as samba-tool prints them).
sub list_gpos
{
my ($rv, $out) = &gpo_cmd('listall');
return ($rv, $out, []) if ($rv);
my @gpos;
my $cur;
foreach my $line (split(/\r?\n/, $out)) {
	next if ($line !~ /^\s*(\S.*?)\s+:\s?(.*?)\s*$/);
	my ($k, $v) = (lc($1), $2);
	if ($k eq 'gpo') {
		$cur = { 'guid' => $v };
		push(@gpos, $cur);
		}
	elsif ($cur) {
		$cur->{$k} = $v;
		}
	}
return (0, $out, \@gpos);
}

sub show_gpo    { return &gpo_cmd('show', $_[0]); }
sub get_links   { return &gpo_cmd('getlink', $_[0]); }
sub create_gpo  { return &gpo_cmd('create', $_[0]); }
sub delete_gpo  { return &gpo_cmd('del', $_[0]); }
sub del_link    { return &gpo_cmd('dellink', $_[0], $_[1]); }

sub set_link
{
my ($container, $guid, $enforced, $disabled) = @_;
my @args = ('setlink', $container, $guid);
push(@args, '--enforce') if ($enforced);
push(@args, '--disable') if ($disabled);
return &gpo_cmd(@args);
}

1;
