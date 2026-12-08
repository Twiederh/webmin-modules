#!/usr/bin/perl
# samba-repl-lib.pl
# Library functions for the Samba Replication Monitor Webmin module.
#
# Everything goes through 'samba-tool drs ...'. Checking the local DC's own
# replication status (no DC name given) talks to the local database directly
# and needs no credentials, just like 'samba-tool user/group/computer' in the
# companion module. Checking a *named* DC always goes over the network (DRS
# RPC), so that always uses the configured admin credentials, if any were set.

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
return $config{'samba_tool'} && $config{'samba_tool'} ne '' ?
	$config{'samba_tool'} : '/usr/bin/samba-tool';
}

# List of DC names/addresses configured for the dashboard (one per line,
# blank lines and '#' comments ignored)
sub dc_list
{
my @dcs;
foreach my $line (split(/\n/, $config{'dc_list'})) {
	$line =~ s/^\s+//; $line =~ s/\s+$//;
	next if ($line eq '' || $line =~ /^#/);
	push(@dcs, $line);
	}
return @dcs;
}

# ---------------------------------------------------------------------
# Command execution -- no shell, arguments go straight to exec()
# ---------------------------------------------------------------------

sub run_cmd
{
my (@args) = @_;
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

# Runs 'samba-tool drs <subargs>'. If $dc is set (and not 'local'/''), the DC
# name is appended as the first positional argument and credentials (if
# configured) are added, since talking to a named DC always means DRS RPC
# over the network. With no $dc, samba-tool talks to the local DC directly.
sub run_drs
{
my ($dc, @subargs) = @_;
my @cmd = ( &samba_tool_path(), 'drs', @subargs );
if ($dc && $dc ne 'local') {
	push(@cmd, $dc);
	if ($config{'admin_user'} && $config{'admin_user'} ne '') {
		push(@cmd, '-U', $config{'admin_user'});
		}
	}
local $ENV{'PASSWD'} = $config{'admin_pass'}
	if ($dc && $dc ne 'local' && defined($config{'admin_pass'}) && $config{'admin_pass'} ne '');
return &run_cmd(@cmd);
}

sub show_repl { my ($dc) = @_; return &run_drs($dc, 'showrepl'); }
sub trigger_kcc { my ($dc) = @_; return &run_drs($dc, 'kcc'); }

sub force_replicate
{
my ($dest, $source, $nc) = @_;
my @cmd = ( &samba_tool_path(), 'drs', 'replicate', $dest, $source, $nc );
if ($config{'admin_user'} && $config{'admin_user'} ne '') {
	push(@cmd, '-U', $config{'admin_user'});
	}
local $ENV{'PASSWD'} = $config{'admin_pass'}
	if (defined($config{'admin_pass'}) && $config{'admin_pass'} ne '');
return &run_cmd(@cmd);
}

# ---------------------------------------------------------------------
# Parsing of 'samba-tool drs showrepl' output
# ---------------------------------------------------------------------
#
# Returns a hashref:
#   { header => "Site\DCName", inbound => [ {...}, ... ], outbound => [ {...}, ... ] }
# Each neighbor entry: { nc, partner, transport, success (0/1), last_attempt,
#                        result, failures, last_success }

sub parse_showrepl
{
my ($out) = @_;
my @lines = split(/\n/, $out);
my %info = ( 'header' => '', 'inbound' => [], 'outbound' => [] );

# First non-empty line of the whole report is the local DSA identity
foreach my $line (@lines) {
	next if ($line =~ /^\s*$/);
	$info{'header'} = $line;
	last;
	}

my $section = '';
my $cur_nc;
my $cur;
foreach my $line (@lines) {
	if ($line =~ /^====\s*INBOUND NEIGHBORS\s*====/) { $section = 'inbound'; $cur_nc = undef; $cur = undef; next; }
	if ($line =~ /^====\s*OUTBOUND NEIGHBORS\s*====/) { $section = 'outbound'; $cur_nc = undef; $cur = undef; next; }
	if ($line =~ /^====\s*KCC CONNECTION OBJECTS\s*====/) { $section = 'kcc'; $cur_nc = undef; $cur = undef; next; }

	next if ($section ne 'inbound' && $section ne 'outbound');

	if ($line =~ /^\s*$/) {
		next;
		}
	if ($line !~ /^[ \t]/) {
		# Naming context DN header (no leading whitespace)
		$cur_nc = $line;
		$cur_nc =~ s/\s+$//;
		$cur = undef;
		next;
		}
	if ($line =~ /^\t(\S.*?)\s+via\s+(\S+)\s*$/) {
		$cur = { 'nc' => $cur_nc, 'partner' => $1, 'transport' => $2,
			 'success' => 1, 'failures' => 0,
			 'last_attempt' => '', 'result' => '', 'last_success' => '' };
		push(@{$info{$section}}, $cur);
		next;
		}
	next if (!$cur);
	if ($line =~ /Last attempt\s*@\s*(.+?)\s+was\s+(successful|unsuccessful)/) {
		$cur->{'last_attempt'} = $1;
		$cur->{'success'} = ($2 eq 'successful') ? 1 : 0;
		}
	elsif ($line =~ /Result(?:\s*\(\d+\))?\s*:\s*(.+)$/) {
		$cur->{'result'} = $1;
		}
	elsif ($line =~ /(\d+)\s+consecutive failure/) {
		$cur->{'failures'} = $1;
		}
	elsif ($line =~ /Last success\s*@\s*(.+)$/) {
		$cur->{'last_success'} = $1;
		}
	}
return \%info;
}

# Unique naming contexts mentioned in a parsed report (for the "replicate
# now" form's NC dropdown)
sub ncs_from_report
{
my ($info) = @_;
my %seen;
foreach my $e (@{$info->{'inbound'}}, @{$info->{'outbound'}}) {
	$seen{$e->{'nc'}} = 1 if ($e->{'nc'} ne '');
	}
return sort keys %seen;
}

# Unique partner DC names mentioned in a parsed report (for quick links /
# the "replicate now" form's source/dest suggestions)
sub partners_from_report
{
my ($info) = @_;
my %seen;
foreach my $e (@{$info->{'inbound'}}, @{$info->{'outbound'}}) {
	$seen{$e->{'partner'}} = 1 if ($e->{'partner'} ne '');
	}
return sort keys %seen;
}

1;
