#!/usr/bin/perl
# samba-sites-lib.pl
# Library functions for the Samba Sites & Services Webmin module.
#
# Sites and subnets are created/removed with 'samba-tool sites ...', which
# takes care of scaffolding all the linked AD objects correctly. Site links
# have no samba-tool subcommands at all, and editing attributes of existing
# objects (description, cost, replication interval, subnet-to-site
# assignment) isn't exposed by samba-tool either -- both go straight to the
# local database with the ldb-tools (ldbsearch/ldbadd/ldbmodify/ldbdel/
# ldbrename), the same approach the companion Users module uses for editing
# user attributes. All of this only works when Webmin runs directly on the
# domain controller, since the ldb tools operate on the local sam.ldb file.

BEGIN { push(@INC, ".."); };
use WebminCore;
&init_config();
require './wm-buttons.pl';

our (%text, %config, %in);
our $CONFIG_NC_CACHE;

# ---------------------------------------------------------------------
# Config accessors
# ---------------------------------------------------------------------

sub samba_tool_path { return $config{'samba_tool'} && $config{'samba_tool'} ne '' ? $config{'samba_tool'} : '/usr/bin/samba-tool'; }
sub ldbsearch_path  { return $config{'ldbsearch'}  && $config{'ldbsearch'}  ne '' ? $config{'ldbsearch'}  : '/usr/bin/ldbsearch'; }
sub ldbmodify_path  { return $config{'ldbmodify'}  && $config{'ldbmodify'}  ne '' ? $config{'ldbmodify'}  : '/usr/bin/ldbmodify'; }
sub ldbadd_path     { return $config{'ldbadd'}     && $config{'ldbadd'}     ne '' ? $config{'ldbadd'}     : '/usr/bin/ldbadd'; }
sub ldbdel_path     { return $config{'ldbdel'}     && $config{'ldbdel'}     ne '' ? $config{'ldbdel'}     : '/usr/bin/ldbdel'; }
sub ldbrename_path  { return $config{'ldbrename'}  && $config{'ldbrename'}  ne '' ? $config{'ldbrename'}  : '/usr/bin/ldbrename'; }
sub ldb_path        { return $config{'ldb_path'}   && $config{'ldb_path'}   ne '' ? $config{'ldb_path'}   : '/var/lib/samba/private/sam.ldb'; }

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

# Like run_cmd, but also feeds $input on the child's stdin (used for
# ldbadd/ldbmodify, which read an LDIF record from stdin).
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
	# Webmin ties STDIN/STDOUT of in-process CGIs; reopening a tied handle
	# fails, so release them first (as Webmin's own execute_command does)
	untie(*STDIN); untie(*STDOUT); untie(*STDERR);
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

sub run_ldb_input
{
my ($ldif, @tool) = @_;
my @cmd = ( @tool, '-H', &ldb_path() );
return &run_cmd_input($ldif, @cmd);
}

# ---------------------------------------------------------------------
# LDIF parsing -- ldbsearch prints one or more blank-line separated
# "dn: ...\nattr: value\n..." blocks, with '#'-prefixed comment lines
# (record markers, result counts) mixed in.
# ---------------------------------------------------------------------

sub parse_ldif_multi
{
my ($out) = @_;
my @entries;
my $dn;
my %attrs;
my $have_entry = 0;
foreach my $line (split(/\n/, $out)) {
	if ($line =~ /^\s*$/) {
		if ($have_entry) {
			push(@entries, [ $dn, { %attrs } ]);
			}
		$dn = undef;
		%attrs = ();
		$have_entry = 0;
		next;
		}
	next if ($line =~ /^\s*#/);
	if ($line =~ /^([A-Za-z][A-Za-z0-9;.-]*):\s?(.*)$/) {
		my ($k, $v) = ($1, $2);
		if (lc($k) eq 'dn') {
			$dn = $v;
			$have_entry = 1;
			next;
			}
		push(@{$attrs{$k}}, $v);
		$have_entry = 1;
		}
	}
if ($have_entry) {
	push(@entries, [ $dn, { %attrs } ]);
	}
return @entries;
}

sub ldif_val
{
my ($attrs, $key) = @_;
return $attrs->{$key} && @{$attrs->{$key}} ? $attrs->{$key}[0] : '';
}

sub ldif_vals
{
my ($attrs, $key) = @_;
return $attrs->{$key} ? @{$attrs->{$key}} : ();
}

sub dn_cn
{
my ($dn) = @_;
my $cn = $dn;
$cn =~ s/^CN=([^,]*),.*$/$1/i;
return $cn;
}

# ---------------------------------------------------------------------
# Configuration naming context + well-known container DNs
# ---------------------------------------------------------------------

sub configuration_nc
{
return $CONFIG_NC_CACHE if (defined($CONFIG_NC_CACHE));
my ($rv, $out) = &run_cmd(&ldbsearch_path(), '-H', &ldb_path(),
	'-b', '', '-s', 'base', '(objectClass=*)', 'configurationNamingContext');
return undef if ($rv);
my @entries = &parse_ldif_multi($out);
return undef if (!@entries);
my (undef, $attrs) = @{$entries[0]};
my $nc = &ldif_val($attrs, 'configurationNamingContext');
$CONFIG_NC_CACHE = $nc ne '' ? $nc : undef;
return $CONFIG_NC_CACHE;
}

sub sites_dn      { my $nc = &configuration_nc(); return $nc ? "CN=Sites,$nc" : undef; }
sub subnets_dn     { my $nc = &configuration_nc(); return $nc ? "CN=Subnets,CN=Sites,$nc" : undef; }
sub sitelinks_dn   { my $nc = &configuration_nc(); return $nc ? "CN=IP,CN=Inter-Site Transports,CN=Sites,$nc" : undef; }
sub servers_dn     { my ($site) = @_; my $nc = &configuration_nc(); return $nc ? "CN=Servers,CN=$site,CN=Sites,$nc" : undef; }
sub site_dn        { my ($site) = @_; my $b = &sites_dn(); return $b ? "CN=$site,$b" : undef; }

# ---------------------------------------------------------------------
# Sites
# ---------------------------------------------------------------------

sub list_sites
{
my $base = &sites_dn();
return () if (!$base);
my ($rv, $out) = &run_cmd(&ldbsearch_path(), '-H', &ldb_path(),
	'-b', $base, '-s', 'one', '(objectClass=site)', 'cn', 'description');
return () if ($rv);
my @out;
foreach my $e (&parse_ldif_multi($out)) {
	my ($dn, $attrs) = @$e;
	push(@out, { 'dn' => $dn, 'cn' => &ldif_val($attrs, 'cn') || &dn_cn($dn),
		     'description' => &ldif_val($attrs, 'description') });
	}
return sort { lc($a->{'cn'}) cmp lc($b->{'cn'}) } @out;
}

sub create_site { my ($name) = @_; return &run_cmd(&samba_tool_path(), 'sites', 'create', $name); }
sub delete_site { my ($name) = @_; return &run_cmd(&samba_tool_path(), 'sites', 'remove', $name); }

sub list_servers_in_site
{
my ($site) = @_;
my $base = &servers_dn($site);
return () if (!$base);
my ($rv, $out) = &run_cmd(&ldbsearch_path(), '-H', &ldb_path(),
	'-b', $base, '-s', 'one', '(objectClass=server)', 'cn', 'dNSHostName');
return () if ($rv);
my @out;
foreach my $e (&parse_ldif_multi($out)) {
	my ($dn, $attrs) = @$e;
	push(@out, { 'cn' => &ldif_val($attrs, 'cn') || &dn_cn($dn),
		     'dnsHostName' => &ldif_val($attrs, 'dNSHostName') });
	}
return sort { lc($a->{'cn'}) cmp lc($b->{'cn'}) } @out;
}

# ---------------------------------------------------------------------
# Subnets
# ---------------------------------------------------------------------

sub list_subnets
{
my $base = &subnets_dn();
return () if (!$base);
my ($rv, $out) = &run_cmd(&ldbsearch_path(), '-H', &ldb_path(),
	'-b', $base, '-s', 'one', '(objectClass=subnet)', 'cn', 'description', 'siteObject');
return () if ($rv);
my @out;
foreach my $e (&parse_ldif_multi($out)) {
	my ($dn, $attrs) = @$e;
	my $siteobj = &ldif_val($attrs, 'siteObject');
	push(@out, { 'dn' => $dn, 'cn' => &ldif_val($attrs, 'cn') || &dn_cn($dn),
		     'description' => &ldif_val($attrs, 'description'),
		     'site' => $siteobj ne '' ? &dn_cn($siteobj) : '' });
	}
return sort { lc($a->{'cn'}) cmp lc($b->{'cn'}) } @out;
}

sub create_subnet { my ($cidr, $site) = @_; return &run_cmd(&samba_tool_path(), 'sites', 'subnet-create', $cidr, $site); }
sub delete_subnet { my ($cidr) = @_; return &run_cmd(&samba_tool_path(), 'sites', 'subnet-remove', $cidr); }

# ---------------------------------------------------------------------
# Site links (no samba-tool support at all -- ldb-tools only)
# ---------------------------------------------------------------------

sub list_sitelinks
{
my $base = &sitelinks_dn();
return () if (!$base);
my ($rv, $out) = &run_cmd(&ldbsearch_path(), '-H', &ldb_path(),
	'-b', $base, '-s', 'one', '(objectClass=siteLink)',
	'cn', 'description', 'cost', 'replInterval', 'siteList');
return () if ($rv);
my @out;
foreach my $e (&parse_ldif_multi($out)) {
	my ($dn, $attrs) = @$e;
	my @sites = map { &dn_cn($_) } &ldif_vals($attrs, 'siteList');
	push(@out, { 'dn' => $dn, 'cn' => &ldif_val($attrs, 'cn') || &dn_cn($dn),
		     'description' => &ldif_val($attrs, 'description'),
		     'cost' => &ldif_val($attrs, 'cost'),
		     'replInterval' => &ldif_val($attrs, 'replInterval'),
		     'sites' => \@sites });
	}
return sort { lc($a->{'cn'}) cmp lc($b->{'cn'}) } @out;
}

sub create_sitelink
{
my ($name, $sitesref, $cost, $interval, $desc) = @_;
my $base = &sitelinks_dn();
return (1, "Configuration naming context not found") if (!$base);
my $dn = "CN=$name,$base";
my $ldif = "dn: $dn\nobjectClass: top\nobjectClass: siteLink\ncn: $name\n";
foreach my $s (@$sitesref) {
	my $sdn = &site_dn($s);
	$ldif .= "siteList: $sdn\n" if ($sdn);
	}
$ldif .= "cost: $cost\n" if ($cost ne '');
$ldif .= "replInterval: $interval\n" if ($interval ne '');
$ldif .= "description: $desc\n" if ($desc ne '');
return &run_ldb_input($ldif, &ldbadd_path());
}

sub delete_sitelink
{
my ($name) = @_;
my $base = &sitelinks_dn();
return (1, "Configuration naming context not found") if (!$base);
return &run_cmd(&ldbdel_path(), '-H', &ldb_path(), "CN=$name,$base");
}

# ---------------------------------------------------------------------
# Generic attribute edits (description, cost, replInterval, siteList, ...)
# via ldbmodify. $changes{attr} may be a scalar (single value, '' deletes
# the attribute) or an arrayref (multi-valued replace).
# ---------------------------------------------------------------------

sub apply_ldb_changes
{
my ($dn, %changes) = @_;
my $ldif = "dn: $dn\nchangetype: modify\n";
foreach my $attr (sort keys %changes) {
	my $val = $changes{$attr};
	$ldif .= "replace: $attr\n";
	if (ref($val) eq 'ARRAY') {
		foreach my $v (@$val) {
			$ldif .= "$attr: $v\n" if ($v ne '');
			}
		}
	elsif ($val ne '') {
		$ldif .= "$attr: $val\n";
		}
	$ldif .= "-\n";
	}
return &run_ldb_input($ldif, &ldbmodify_path());
}

sub sitelink_member_dns
{
my ($sitesref) = @_;
return [ grep { $_ } map { &site_dn($_) } @$sitesref ];
}

# ---------------------------------------------------------------------
# Moving a server between sites (advanced / risky -- renames the whole
# server subtree, including its NTDS Settings child, to a new parent)
# ---------------------------------------------------------------------

sub move_server
{
my ($server_cn, $from_site, $to_site) = @_;
my $fromparent = &servers_dn($from_site);
my $toparent = &servers_dn($to_site);
return (1, "Configuration naming context not found") if (!$fromparent || !$toparent);
my $olddn = "CN=$server_cn,$fromparent";
my $newdn = "CN=$server_cn,$toparent";
return &run_cmd(&ldbrename_path(), '-H', &ldb_path(), $olddn, $newdn);
}

1;
