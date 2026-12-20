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

# Starts a command and returns a handle to read its output from, or undef
sub start_cmd
{
my (@args) = @_;
my %env = &sad_env();
local @ENV{keys %env} = values %env;
my $pid = open(my $fh, "-|");
return undef if (!defined($pid));
if ($pid == 0) {
	# Child : merge stderr into stdout and exec
	open(STDERR, ">&STDOUT");
	exec(@args) or exit(127);
	}
return $fh;
}

# Waits for a command from start_cmd, returns (exit status, output)
sub finish_cmd
{
my ($fh) = @_;
return (-1, "fork() failed") if (!$fh);
local $/ = undef;
my $out = <$fh>;
close($fh);
my $rv = $? >> 8;
return ($rv, $out);
}

sub run_cmd
{
my (@args) = @_;
return &finish_cmd(&start_cmd(@args));
}

sub dns_cmd
{
my (@subargs) = @_;
return ( &samba_tool_path(), 'dns', @subargs, &auth_args() );
}

sub run_dns_cmd
{
my (@subargs) = @_;
return &run_cmd(&dns_cmd(@subargs));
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

# samba-tool dns query <server> <zone> <name> ALL lists the records of that
# name (printed with an empty Name=) and of its direct children only. A child
# that has children itself is printed with Records=0, even if it has records.
# For the apex (name '@') the output looks like :
#   Name=, Records=2, Children=1
#     SOA: ns1.example.com. hostmaster.example.com. 1 900 600 86400 3600 (flags=..., serial=1, ttl=3600)
#     NS: ns1.example.com. (flags=..., serial=1, ttl=900)
#   Name=ns1, Records=1, Children=0
#     A: 10.0.0.1 (flags=..., serial=1, ttl=900)
#   Name=_udp, Records=0, Children=1
# Every name with children therefore needs a query of its own. Those of one
# level run side by side, as each samba-tool call takes a while to start.
our $MAX_PARALLEL_QUERIES = 6;

# Returns (exit status, raw output, \@records, \@errors) for a whole zone.
# The status is that of the apex query, errors are those of deeper names.
sub list_zone_records
{
my ($zone) = @_;
my ($rv, $raw) = &run_dns_cmd('query', &dns_server(), $zone, '@', 'ALL');
return ($rv, $raw, [], []) if ($rv);
my ($recs, $todo) = &parse_records($raw, '');
my (@recs, @errs, %seen);
push(@recs, @$recs);
my @todo = grep { !$seen{lc($_)}++ } @$todo;
while (@todo) {
	my @batch = splice(@todo, 0, $MAX_PARALLEL_QUERIES);
	my $server = &dns_server();
	my @fhs = map { &start_cmd(&dns_cmd('query', $server, $zone, $_, 'ALL')) } @batch;
	foreach my $name (@batch) {
		my ($nrv, $out) = &finish_cmd(shift(@fhs));
		$raw .= "\n--- $name ---\n$out";
		if ($nrv) {
			# Deleted since its parent was listed : not an error
			push(@errs, "$name: $out") if ($out !~ /does[ _]not[ _]exist/i);
			next;
			}
		my ($nrecs, $children) = &parse_records($out, $name);
		push(@recs, @$nrecs);
		push(@todo, grep { !$seen{lc($_)}++ } @$children);
		}
	}
# Names below their parent : compare label by label from the right
foreach my $r (@recs) {
	$r->{'sort'} = join("\0", reverse(split(/\./, lc($r->{'name'}))));
	}
@recs = sort { $a->{'sort'} cmp $b->{'sort'} } @recs;
return ($rv, $raw, \@recs, \@errs);
}

# Parses the output of a query for $parent ('' = apex). Returns the records
# with names relative to the zone, and the names that have children.
sub parse_records
{
my ($out, $parent) = @_;
my (@recs, @deeper);
my $curname;
foreach my $line (split(/\n/, $out)) {
	if ($line =~ /^\s*Name=([^,]*),\s*Records=(\d+),\s*Children=(\d+)/) {
		my ($child, $children) = ($1, $3);
		$curname = $child eq '' ? $parent :
			   $parent eq '' ? $child : "$child.$parent";
		push(@deeper, $curname) if ($child ne '' && $children > 0);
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
return (\@recs, \@deeper);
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
