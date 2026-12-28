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
sub samba_cmd
{
my (@args) = @_;
my %env;
my @auth;
if ($config{'admin_user'} && $config{'admin_user'} ne '') {
	@auth = ('-U', $config{'admin_user'});
	$env{'PASSWD'} = $config{'admin_pass'} if (defined($config{'admin_pass'}) && $config{'admin_pass'} ne '');
	}
return &run_cmd(\%env, &samba_tool_path(), @args, @auth);
}

sub gpo_cmd { my (@args) = @_; return &samba_cmd('gpo', @args); }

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

# Domain DN, taken from the DN of any GPO (CN={GUID},CN=Policies,CN=System,DC=...)
sub domain_dn_of
{
my ($gpos) = @_;
foreach my $g (@$gpos) {
	return $1 if (defined($g->{'dn'}) && $g->{'dn'} =~ /,CN=Policies,CN=System,(DC=.*)$/i);
	}
return undef;
}

# OUs as relative DNs without the domain part, e.g. "OU=Demo,OU=wiederhold"
sub list_ous
{
my ($rv, $out) = &samba_cmd('ou', 'list');
return (undef, $out) if ($rv);
my @ous;
foreach my $l (split(/\r?\n/, $out)) {
	$l =~ s/^\s+|\s+$//g;
	push(@ous, $l) if ($l ne '');
	}
return (\@ous, $out);
}

# "GPO : {guid}", "Name : ...", "Options : GPLINK_OPT_ENFORCE|GPLINK_OPT_DISABLE"
sub parse_links
{
my ($out) = @_;
my @links;
my $cur;
foreach my $line (split(/\r?\n/, $out)) {
	if ($line =~ /^\s*GPO\s*:\s*(\S+)/) {
		$cur = { 'guid' => $1 };
		push(@links, $cur);
		}
	elsif ($cur && $line =~ /^\s*Name\s*:\s*(.*?)\s*$/) {
		$cur->{'name'} = $1;
		}
	elsif ($cur && $line =~ /^\s*Options\s*:\s*(.*?)\s*$/) {
		$cur->{'enforced'} = ($1 =~ /ENFORCE/ ? 1 : 0);
		$cur->{'disabled'} = ($1 =~ /DISABLE/ ? 1 : 0);
		}
	}
return @links;
}

# Links of one container: (rv, raw output, @links)
sub links_of
{
my ($dn) = @_;
my ($rv, $out) = &gpo_cmd('getlink', $dn);
return ($rv, $out) if ($rv);
return (0, $out, &parse_links($out));
}

# Containers that use one GPO: (rv, raw output, @dns)
sub containers_of
{
my ($guid) = @_;
my ($rv, $out) = &gpo_cmd('listcontainers', $guid);
return ($rv, $out) if ($rv);
my @dns;
foreach my $l (split(/\r?\n/, $out)) {
	push(@dns, $1) if ($l =~ /^\s*DN:\s*(.*?)\s*$/);
	}
return (0, $out, @dns);
}

# Tree rooted at the domain: { dn, label, root, kids => [...] }. Each node
# gets its links later (load_links). OUs go under their parent OU, or under
# the domain if the parent is not an OU.
sub build_tree
{
my ($domain, $ous) = @_;
my $dlabel = join('.', map { my $x = $_; $x =~ s/^DC=//i; $x } split(/,/, $domain));
my %node;
$node{$domain} = { 'dn' => $domain, 'label' => $dlabel, 'root' => 1, 'kids' => [] };
foreach my $rel (@$ous) {
	my $dn = "$rel,$domain";
	my ($label) = $rel =~ /^OU=([^,]+)/i;
	$node{$dn} = { 'dn' => $dn, 'label' => defined($label) ? $label : $rel, 'kids' => [] };
	}
foreach my $dn (sort keys %node) {
	next if ($node{$dn}->{'root'});
	my $parent = $dn;
	$parent =~ s/^[^,]+,//;
	my $p = exists($node{$parent}) ? $parent : $domain;
	push(@{$node{$p}->{'kids'}}, $node{$dn});
	}
foreach my $n (values %node) {
	$n->{'kids'} = [ sort { lc($a->{'label'}) cmp lc($b->{'label'}) } @{$n->{'kids'}} ];
	}
return $node{$domain};
}

# Fill in the links of every node of the tree
sub load_links
{
my ($n) = @_;
my ($rv, $out, @links) = &links_of($n->{'dn'});
$n->{'links'} = \@links;
$n->{'linkerr'} = $rv ? $out : undef;
foreach my $k (@{$n->{'kids'}}) { &load_links($k); }
}

sub show_gpo    { return &gpo_cmd('show', $_[0]); }

# ---------------------------------------------------------------------
# Registry policies (Registry.pol) of a GPO, through 'gpo show' (read),
# 'gpo load' (merge: sets or changes the given values, keeps the others)
# and 'gpo remove' (deletes the given values). Entries are hashes with
# keyname, valuename, class (MACHINE|USER|BOTH), type, data.
# ---------------------------------------------------------------------

# Returns (rv, raw output, \@entries)
sub read_registry_policies
{
my ($guid) = @_;
my ($rv, $out) = &show_gpo($guid);
return ($rv, $out, []) if ($rv);
my ($json) = $out =~ /^Policies\s*:\s*\n(.*)\z/ms;
return (0, $out, []) if (!defined($json) || $json =~ /^\s*$/);
require JSON::PP;
my $data = eval { JSON::PP->new->decode($json) };
return (-1, "JSON: $@", []) if (!$data || ref($data) ne 'ARRAY');
return (0, $out, $data);
}

# Writes the entries to a JSON file only root can read; returns its path
sub write_policy_file
{
my ($entries) = @_;
require JSON::PP;
require Fcntl;
my $file = &transname("gpo-policy.json");
sysopen(my $fh, $file, Fcntl::O_WRONLY() | Fcntl::O_CREAT() | Fcntl::O_TRUNC(), 0600) || return undef;
print $fh JSON::PP->new->pretty->canonical->encode($entries);
close($fh);
return $file;
}

# Merge (default) or remove the entries of a GPO: (rv, raw output)
sub change_registry_policies
{
my ($guid, $entries, $remove) = @_;
my $file = &write_policy_file($entries);
return (-1, "cannot write temporary file") if (!$file);
my ($rv, $out) = &gpo_cmd($remove ? 'remove' : 'load', $guid, "--content=$file");
unlink($file);
return ($rv, $out);
}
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
