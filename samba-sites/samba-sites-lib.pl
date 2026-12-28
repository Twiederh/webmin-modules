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
# Long lines are folded (continuation lines start with one space), "attr:: "
# marks base64, used for everything with umlauts
$out =~ s/\r?\n //g;
my @entries;
foreach my $block (split(/\n\s*\n/, $out)) {
	my ($dn, %attrs);
	foreach my $line (split(/\n/, $block)) {
		next if ($line =~ /^\s*#/ || $line !~ /^([A-Za-z][A-Za-z0-9;.-]*)(::?)\s?(.*)$/);
		my ($k, $sep, $v) = ($1, $2, $3);
		if ($sep eq '::') {
			require MIME::Base64;
			$v = MIME::Base64::decode_base64($v);
			}
		if (lc($k) eq 'dn') { $dn = $v; }
		else { push(@{$attrs{$k}}, $v); }
		}
	push(@entries, [ $dn, \%attrs ]) if (defined($dn));
	}
return @entries;
}

# One LDIF line; values plain LDIF cannot carry go as base64
sub ldif_line
{
my ($attr, $val) = @_;
return "$attr: $val\n" if ($val !~ /^[\s:<]|[^\x20-\x7e]|\s$/);
require MIME::Base64;
return "${attr}:: " . MIME::Base64::encode_base64($val, '') . "\n";
}

# A name as part of a DN
sub dn_escape
{
my ($v) = @_;
$v =~ s/([,+"\\<>;=])/\\$1/g;
$v =~ s/^([ #])/\\$1/;
$v =~ s/ $/\\ /;
return $v;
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

# First name of a DN, without its escapes
sub dn_cn
{
my ($dn) = @_;
return $dn if ($dn !~ /^[A-Za-z]+=((?:\\.|[^,\\])*)/);
my $cn = $1;
$cn =~ s/\\([0-9A-Fa-f]{2})|\\(.)/defined($1) ? chr(hex($1)) : $2/ge;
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
sub servers_dn     { my ($site) = @_; my $nc = &configuration_nc(); return $nc ? "CN=Servers,CN=" . &dn_escape($site) . ",CN=Sites,$nc" : undef; }
sub site_dn        { my ($site) = @_; my $b = &sites_dn(); return $b ? "CN=" . &dn_escape($site) . ",$b" : undef; }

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
# Everything that refers to the site by a link (subnets, site links, servers)
# follows a rename by itself
sub rename_site
{
my ($old, $new) = @_;
my ($from, $to) = (&site_dn($old), &site_dn($new));
return (1, "Configuration naming context not found") if (!$from || !$to);
return &run_cmd(&ldbrename_path(), '-H', &ldb_path(), $from, $to);
}

# The name becomes part of DNS names (_ldap._tcp.<site>._sites...)
sub valid_site_name { return $_[0] =~ /^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?$/ ? 1 : 0; }

sub delete_site { my ($name) = @_; return &run_cmd(&samba_tool_path(), 'sites', 'remove', $name); }

sub list_servers_in_site
{
my ($site) = @_;
my $base = &servers_dn($site);
return () if (!$base);
my ($rv, $out) = &run_cmd(&ldbsearch_path(), '-H', &ldb_path(),
	'-b', $base, '-s', 'one', '(objectClass=server)', 'cn', 'dNSHostName');
return () if ($rv);
# "NTDS Settings" below the server object : there on every working DC, bit 1
# of its options makes the DC a global catalog
my ($nrv, $nout) = &run_cmd(&ldbsearch_path(), '-H', &ldb_path(),
	'-b', $base, '-s', 'sub', '(objectClass=nTDSDSA)', 'options');
my %ntds;
foreach my $e ($nrv ? () : &parse_ldif_multi($nout)) {
	my ($dn, $attrs) = @$e;
	$dn =~ s/^[^,]*,//;
	$ntds{lc($dn)} = (&ldif_val($attrs, 'options') || 0) & 1 ? 2 : 1;
	}
my @out;
foreach my $e (&parse_ldif_multi($out)) {
	my ($dn, $attrs) = @$e;
	push(@out, { 'cn' => &ldif_val($attrs, 'cn') || &dn_cn($dn),
		     'ntds' => $ntds{lc($dn)} ? 1 : 0,
		     'gc' => ($ntds{lc($dn)} || 0) == 2 ? 1 : 0,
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

# Checks a subnet as typed. Returns (error, network ID in the form AD wants)
sub check_subnet
{
my ($cidr) = @_;
$cidr =~ s/\s+//g;
require Socket;
my ($ip, $len) = $cidr =~ /^([0-9a-f:.]+)\/(\d{1,3})$/i;
return ($text{'bad_subnet'}) if (!defined($len));
my $fam = $ip =~ /:/ ? Socket::AF_INET6() : Socket::AF_INET();
my $bin = Socket::inet_pton($fam, $ip);
return ($text{'bad_subnet'}) if (!$bin || $len > 8 * length($bin) || $len < 1);
my $bits = unpack('B*', $bin);
my $net = Socket::inet_ntop($fam, pack('B*', substr($bits, 0, $len) . '0' x (length($bits) - $len)));
return (&text('bad_subnet_host', "$net/$len")) if (Socket::inet_pton($fam, $net) ne $bin);
return (undef, "$net/$len");
}

# Checks cost and replication interval against the ranges of Windows
sub check_sitelink
{
my ($cost, $interval) = @_;
return $text{'bad_cost'} if ($cost !~ /^\d{1,5}$/ || $cost < 1);
return $text{'bad_interval'} if ($interval !~ /^\d{1,5}$/ || $interval < 15 ||
				 $interval > 10080 || $interval % 15);
return undef;
}

sub create_subnet { my ($cidr, $site) = @_; return &run_cmd(&samba_tool_path(), 'sites', 'subnet', 'create', $cidr, $site); }
sub delete_subnet { my ($cidr) = @_; return &run_cmd(&samba_tool_path(), 'sites', 'subnet', 'remove', $cidr); }

# ---------------------------------------------------------------------
# Site links (no samba-tool support at all -- ldb-tools only)
# ---------------------------------------------------------------------

sub list_sitelinks
{
my $base = &sitelinks_dn();
return () if (!$base);
my ($rv, $out) = &run_cmd(&ldbsearch_path(), '-H', &ldb_path(),
	'-b', $base, '-s', 'one', '(objectClass=siteLink)',
	'cn', 'description', 'cost', 'replInterval', 'siteList', 'schedule');
return () if ($rv);
my @out;
foreach my $e (&parse_ldif_multi($out)) {
	my ($dn, $attrs) = @$e;
	my @sites = map { &dn_cn($_) } &ldif_vals($attrs, 'siteList');
	push(@out, { 'dn' => $dn, 'cn' => &ldif_val($attrs, 'cn') || &dn_cn($dn),
		     'description' => &ldif_val($attrs, 'description'),
		     'cost' => &ldif_val($attrs, 'cost'),
		     'replInterval' => &ldif_val($attrs, 'replInterval'),
		     'schedule' => &ldif_val($attrs, 'schedule'),
		     'sites' => \@sites });
	}
return sort { lc($a->{'cn'}) cmp lc($b->{'cn'}) } @out;
}

# The schedule attribute (SCHEDULE structure of Windows) has one byte per hour
# from Sunday 0:00 UTC on, whose lower four bits are its quarters (8 = first). Returns the
# 672 quarters of the week in local time; without the attribute all are open.
sub schedule_bits
{
my ($v) = @_;
my @b = (1) x 672;
if (length($v) >= 20) {
	my ($n) = unpack('x8 V', $v);
	foreach my $i (0 .. ($n > 8 ? 8 : $n) - 1) {
		last if (length($v) < 20 + 8 * $i + 8);
		my ($type, $off) = unpack('V2', substr($v, 12 + 8 * $i, 8));
		next if ($type != 0 || length($v) < $off + 168);	# 0 = interval
		@b = map { my $h = $_; map { ($h >> (3 - $_)) & 1 } 0 .. 3 } unpack('C168', substr($v, $off, 168));
		last;
		}
	}
my $shift = &utc_quarters();
return map { $b[($_ - $shift) % 672] } 0 .. 671;
}

# The attribute for these quarters; '' (no attribute) if all of them are open
sub schedule_value
{
my (@l) = @_;
return '' if (!grep { !$_ } @l);
my $shift = &utc_quarters();
my @b = map { $l[($_ + $shift) % 672] } 0 .. 671;
return pack('V5 C168', 188, 0, 1, 0, 20,
	    map { my $h = $_; my $v = 0; $v |= 8 >> $_ foreach (grep { $b[$h * 4 + $_] } 0 .. 3); $v } 0 .. 167);
}

# Samba up to at least 4.22 decodes the wrong attribute when a site link has a
# schedule (SiteLink.load_sitelink in samba/kcc/kcc_utils.py). Its KCC then
# fails for the whole forest topology, on every Samba DC with that bug.
sub kcc_schedule_bug
{
my @path;
if (open(my $fh, "<", &samba_tool_path())) {
	while (my $l = <$fh>) {
		last if ($. > 60);
		push(@path, $1) if ($l =~ /^\s*sys\.path\.insert\(0,\s*["'](\/[^"']+)["']\)/);
		}
	close($fh);
	}
local $ENV{'PYTHONPATH'} = join(':', @path) if (@path);
my ($rv, $out) = &run_cmd('/usr/bin/python3', '-c',
	"import inspect\nfrom samba.kcc import kcc_utils as k\n" .
	"print('BUG' if 'drsblobs.schedule, value)' in inspect.getsource(k.SiteLink.load_sitelink) else 'FINE')");
# Not to be told: rather no schedule than no replication topology
return $out =~ /^FINE/m ? 0 : 1;
}

# Difference of local time from UTC in quarters of an hour. As on Windows the
# schedule stays fixed in UTC and moves by an hour with daylight saving time
sub utc_quarters
{
require Time::Local;
my $t = time();
return int((Time::Local::timegm(localtime($t)) - $t) / 900);
}

sub utc_offset_text
{
my $m = &utc_quarters() * 15;
return sprintf("UTC%s%d:%02d", $m < 0 ? '-' : '+', abs($m) / 60, abs($m) % 60);
}

sub create_sitelink
{
my ($name, $sitesref, $cost, $interval, $desc) = @_;
my $base = &sitelinks_dn();
return (1, "Configuration naming context not found") if (!$base);
my $ldif = &ldif_line('dn', "CN=" . &dn_escape($name) . ",$base") .
	   "objectClass: top\nobjectClass: siteLink\n";
foreach my $s (@$sitesref) {
	my $sdn = &site_dn($s);
	$ldif .= &ldif_line('siteList', $sdn) if ($sdn);
	}
$ldif .= "cost: $cost\n" if ($cost ne '');
$ldif .= "replInterval: $interval\n" if ($interval ne '');
$ldif .= &ldif_line('description', $desc) if ($desc ne '');
return &run_ldb_input($ldif, &ldbadd_path());
}

sub delete_sitelink
{
my ($name) = @_;
my $base = &sitelinks_dn();
return (1, "Configuration naming context not found") if (!$base);
return &run_cmd(&ldbdel_path(), '-H', &ldb_path(), "CN=" . &dn_escape($name) . ",$base");
}

# ---------------------------------------------------------------------
# Generic attribute edits (description, cost, replInterval, siteList, ...)
# via ldbmodify. $changes{attr} may be a scalar (single value, '' deletes
# the attribute) or an arrayref (multi-valued replace).
# ---------------------------------------------------------------------

sub apply_ldb_changes
{
my ($dn, %changes) = @_;
my $ldif = &ldif_line('dn', $dn) . "changetype: modify\n";
foreach my $attr (sort keys %changes) {
	my $val = $changes{$attr};
	$ldif .= "replace: $attr\n";
	if (ref($val) eq 'ARRAY') {
		foreach my $v (@$val) {
			$ldif .= &ldif_line($attr, $v) if ($v ne '');
			}
		}
	elsif ($val ne '') {
		$ldif .= &ldif_line($attr, $val);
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
my $olddn = "CN=" . &dn_escape($server_cn) . ",$fromparent";
my $newdn = "CN=" . &dn_escape($server_cn) . ",$toparent";
return &run_cmd(&ldbrename_path(), '-H', &ldb_path(), $olddn, $newdn);
}

1;
