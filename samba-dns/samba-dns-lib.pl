#!/usr/bin/perl
# samba-dns-lib.pl
# Library functions for the Samba DNS Webmin module.
# All communication with Samba happens via the 'samba-tool dns' command,
# which is the same DNS management interface RSAT's DNS Manager talks to
# when pointed at a Samba Active Directory domain controller.
# Credentials and the DC to talk to come from samba-ad-auth.pl, so the module
# also runs on a member server: either with a domain sign-in inside the module
# (Kerberos ticket per Webmin user), a stored account, or root's own ticket.

BEGIN { push(@INC, ".."); };
use WebminCore;
&init_config();
require './wm-buttons.pl';
require './samba-ad-auth.pl';

our (%text, %config, %in);

# ---------------------------------------------------------------------
# Basic config accessors
# ---------------------------------------------------------------------

sub samba_tool_path
{
return $config{'samba_tool'} && $config{'samba_tool'} ne '' ?
	$config{'samba_tool'} : '/usr/bin/samba-tool';
}

# Configured DC; on a member server without one the DC 'net ads info' finds
sub dns_server
{
return &sad_dc_server();
}

# Returns the -U .. / --use-kerberos=.. arguments to append to samba-tool
sub auth_args
{
return &sad_auth_args();
}

# ---------------------------------------------------------------------
# Command execution (no shell involved -- arguments are passed as an
# array directly to exec(), so record data containing spaces or quotes
# is safe and needs no escaping).
# ---------------------------------------------------------------------

sub run_cmd
{
my (@args) = @_;
my %env = &sad_env();
local @ENV{keys %env} = values %env;
my $pid = open(my $fh, "-|");
if (!defined($pid)) {
	return (-1, "fork() failed: $!");
	}
if ($pid == 0) {
	# Child : merge stderr into stdout and exec
	open(STDERR, ">&STDOUT");
	exec(@args) or exit(127);
	}
local $/ = undef;
my $out = <$fh>;
close($fh);
my $rv = $? >> 8;
return ($rv, $out);
}

sub run_dns_cmd
{
my (@subargs) = @_;
my @cmd = ( &samba_tool_path(), 'dns', @subargs, &auth_args() );
return &run_cmd(@cmd);
}

# ---------------------------------------------------------------------
# Zones
# ---------------------------------------------------------------------

sub list_zones_raw
{
return &run_dns_cmd('zonelist', &dns_server());
}

sub parse_zonelist
{
my ($out) = @_;
my @zones;
foreach my $block (split(/\n\s*\n/, $out)) {
	if ($block =~ /pszZoneName\s*:\s*(\S+)/) {
		my $name = $1;
		my ($type) = $block =~ /ZoneType\s*:\s*(\S+)/;
		push(@zones, { 'name' => $name, 'type' => $type || '' });
		}
	}
return @zones;
}

sub create_zone
{
my ($zone) = @_;
return &run_dns_cmd('zonecreate', &dns_server(), $zone);
}

sub delete_zone
{
my ($zone) = @_;
return &run_dns_cmd('zonedelete', &dns_server(), $zone);
}

# ---------------------------------------------------------------------
# Records
# ---------------------------------------------------------------------

# samba-tool dns query <server> <zone> @ ALL lists every node/record
# in the zone (not just the apex). Output looks like :
#   Name=, Records=2, Children=1
#     SOA: ns1.example.com. hostmaster.example.com. 1 900 600 86400 3600 (flags=..., serial=1, ttl=3600)
#     NS: ns1.example.com. (flags=..., serial=1, ttl=900)
#   Name=ns1, Records=1, Children=0
#     A: 10.0.0.1 (flags=..., serial=1, ttl=900)
sub list_records_raw
{
my ($zone) = @_;
return &run_dns_cmd('query', &dns_server(), $zone, '@', 'ALL');
}

sub parse_records
{
my ($out) = @_;
my @recs;
my $curname;
foreach my $line (split(/\n/, $out)) {
	if ($line =~ /^\s*Name=([^,]*),\s*Records=(\d+),\s*Children=(\d+)/) {
		$curname = $1;
		}
	elsif (defined($curname) && $line =~ /^\s*([A-Za-z0-9_]+):\s*(.*)$/) {
		my ($type, $rest) = ($1, $2);
		my $ttl;
		if ($rest =~ /^(.*?)\s*\(flags=.*?ttl=(\d+)\)\s*$/) {
			$rest = $1;
			$ttl = $2;
			}
		push(@recs, { 'name' => $curname, 'type' => $type,
			      'data' => $rest, 'ttl' => $ttl });
		}
	}
return @recs;
}

# Samba's CLI wants '@' for the zone apex, not an empty string
sub fixname
{
my ($name) = @_;
return ($name eq '' ? '@' : $name);
}

# 'samba-tool dns query' prints MX and SRV data in another form than 'add',
# 'update' and 'delete' accept:
#   MX   printed: target (prio)                 wanted: target prio
#   SRV  printed: target (port, prio, weight)   wanted: target port prio weight
# Both forms are understood here.
# Returns (target, prio) or an empty list
sub parse_mx
{
my ($data) = @_;
return $data =~ /^\s*(\S+)\s+\(?(\d+)\)?\s*$/ ? ($1, $2) : ();
}

# Returns (target, port, prio, weight) or an empty list
sub parse_srv
{
my ($data) = @_;
return $data =~ /^\s*(\S+)\s+\(?(\d+)[,\s]\s*(\d+)[,\s]\s*(\d+)\)?\s*$/ ?
	($1, $2, $3, $4) : ();
}

# Record data in the form samba-tool accepts as an argument
sub samba_data
{
my ($type, $data) = @_;
my @f = uc($type) eq 'MX' ? &parse_mx($data) :
	uc($type) eq 'SRV' ? &parse_srv($data) : ();
return @f ? join(' ', @f) : $data;
}

sub add_record
{
my ($zone, $name, $type, $data, $ttl) = @_;
my @extra = ($ttl && $ttl =~ /^\d+$/) ? ("--ttl=$ttl") : ();
return &run_dns_cmd('add', &dns_server(), $zone, &fixname($name), $type, &samba_data($type, $data), @extra);
}

sub update_record
{
my ($zone, $name, $type, $olddata, $newdata, $ttl) = @_;
my @extra = ($ttl && $ttl =~ /^\d+$/) ? ("--ttl=$ttl") : ();
return &run_dns_cmd('update', &dns_server(), $zone, &fixname($name), $type,
		    &samba_data($type, $olddata), &samba_data($type, $newdata), @extra);
}

sub delete_record
{
my ($zone, $name, $type, $data) = @_;
return &run_dns_cmd('delete', &dns_server(), $zone, &fixname($name), $type, &samba_data($type, $data));
}

# Programs this module needs off the DC, and the notice when some are missing
sub needed_tools { return (!&sad_is_dc(), 'samba-tool'); }
sub missing_tools_html { my ($return) = @_; my ($r, @b) = &needed_tools(); return &sad_missing_html($r, $return, @b); }

# Domain sign-in mode without a valid ticket -> login page
&sad_require_login(1);

1;
