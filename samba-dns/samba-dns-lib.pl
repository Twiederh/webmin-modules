#!/usr/bin/perl
# samba-dns-lib.pl
# Library functions for the Samba DNS Webmin module.
# Zones are handled with 'samba-tool dns', records with dns-helper.py. Both
# use the DNS management interface RSAT's DNS Manager talks to as well.
# Credentials and the DC to talk to come from samba-ad-auth.pl, so the module
# also runs on a member server: either with a domain sign-in inside the module
# (Kerberos ticket per Webmin user), a stored account, or root's own ticket.

BEGIN { push(@INC, ".."); };
use Socket ();
use WebminCore;
&init_config();
require './wm-buttons.pl';
require './samba-ad-auth.pl';

our (%text, %config, %in, $module_root_directory);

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
		my $z = { 'name' => $1 };
		($z->{'type'}) = $block =~ /ZoneType\s*:\s*(\S+)/;
		($z->{'flags'}) = $block =~ /^\s*Flags\s*:\s*(.*)$/m;
		($z->{'partition'}) = $block =~ /pszDpFqdn\s*:\s*(\S+)/;
		$z->{'reverse'} = $z->{'name'} =~ /\.(in-addr|ip6)\.arpa$/i ? 1 : 0;
		push(@zones, $z);
		}
	}
return sort { $a->{'reverse'} <=> $b->{'reverse'} || lc($a->{'name'}) cmp lc($b->{'name'}) } @zones;
}

# Type and update mode of a zone in words
sub zone_type_text
{
my ($z) = @_;
my $t = $z->{'type'} || '';
my $f = $z->{'flags'} || '';
$t = $text{'ztype_' . lc($1)} || $t if ($t =~ /^DNS_ZONE_TYPE_(\w+)$/);
$t .= ', ' . $text{'ztype_ad'} if ($f =~ /DSINTEGRATED/);
return $t;
}

sub zone_update_text
{
my ($z) = @_;
my $f = $z->{'flags'} || '';
return $f =~ /UPDATE_SECURE/ ? $text{'zupd_secure'} :
       $f =~ /UPDATE_UNSECURE/ ? $text{'zupd_all'} : $text{'zupd_none'};
}

# The zones Active Directory itself lives in: without them no client finds a
# domain controller any more
sub is_ad_zone
{
my ($zone, @zones) = @_;
return 1 if ($zone =~ /^_msdcs\./i);
return scalar(grep { lc($_->{'name'}) eq lc("_msdcs.$zone") ||
		     ($_->{'partition'} || '') =~ /^DomainDnsZones\.\Q$zone\E$/i } @zones) ? 1 : 0;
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

# Records are read and written by dns-helper.py (see there for the reasons).
# A record is a hash with
#   name    relative to the zone, '' = the zone itself
#   type    A, MX, ... or TYPE<n>
#   fields  its data in zone file order (MX: priority, target; ...)
#   ttl, stamp (hours since 1601 of the last dynamic update, 0 = static)
#   conflict  set for the losing copy of a replication conflict; label is then
#             the name without the CNF:<guid> part

our @RECORD_TYPES = qw(A AAAA CNAME MX NS PTR SRV TXT);

# The Python samba-tool itself runs with, and where it finds Samba's modules
sub helper_python
{
my ($python, @path) = ('/usr/bin/python3');
if (open(my $fh, "<", &samba_tool_path())) {
	while (my $l = <$fh>) {
		last if ($. > 60);
		$python = $1 if ($. == 1 && $l =~ /^#!\s*(\S*python[\d.]*)\s*$/);
		push(@path, $1) if ($l =~ /^\s*sys\.path\.insert\(0,\s*["'](\/[^"']+)["']\)/);
		}
	close($fh);
	}
return ($python, join(':', @path));
}

# Runs dns-helper.py, returns (exit status, output)
sub run_helper
{
my ($opts, @args) = @_;
my ($python, $path) = &helper_python();
local $ENV{'PYTHONPATH'} = $path if ($path);
return &run_cmd($python, "$module_root_directory/dns-helper.py",
		&auth_args(), @$opts, '--', @args);
}

# Returns (exit status, output, \@records) for a whole zone
sub list_zone_records
{
my ($zone) = @_;
my ($rv, $out) = &run_helper([], 'list', &dns_server(), $zone);
return ($rv, $out, []) if ($rv);
my @recs;
foreach my $l (split(/\n/, $out)) {
	next if ($l !~ /^R\t/);
	my (undef, $name, $type, $ttl, $stamp, @f) = map { &un_urlize($_) } split(/\t/, $l, -1);
	my $r = { 'name' => $name, 'type' => $type, 'ttl' => $ttl,
		  'stamp' => $stamp, 'fields' => \@f, 'label' => $name };
	$r->{'conflict'} = 1 if ($r->{'label'} =~ s/\nCNF:[0-9a-f-]+//i);
	# Names below their parent : compare label by label from the right
	$r->{'sort'} = join("\0", reverse(split(/\./, lc($name))));
	push(@recs, $r);
	}
@recs = sort { $a->{'sort'} cmp $b->{'sort'} || $a->{'type'} cmp $b->{'type'} } @recs;
return ($rv, $out, \@recs);
}

# Fields <-> one string for links and form fields
sub fields_key { return join(',', map { &urlize($_) } @_); }
sub key_fields { return map { &un_urlize($_) } split(/,/, $_[0], -1); }

# Record data for display, in the form Windows' DNS Manager shows
sub format_data
{
my ($type, @f) = @_;
return "[$f[0]] $f[1]" if ($type eq 'MX' && @f == 2);
return "[$f[0]][$f[1]][$f[2]] $f[3]" if ($type eq 'SRV' && @f == 4);
return "[$f[2]], $f[0], $f[1]" if ($type eq 'SOA' && @f == 7);
return join(' ', map { my $s = $_; $s =~ s/(["\\])/\\$1/g; "\"$s\"" } @f) if ($type eq 'TXT');
return join(' ', @f);
}

# Checks a record name as typed, returns it relative to the zone or undef
sub check_name
{
my ($name, $zone) = @_;
$name =~ s/^\s+|\s+$//g;
$name = '' if ($name eq '@' || lc($name) eq lc("$zone."));
$name =~ s/\.\Q$zone\E\.$//i;
return undef if ($name =~ /[\s\0-\x1f,"\\\/@]|\.\.|^\.|\.$/);
foreach my $l (split(/\./, $name)) { return undef if (length($l) > 63); }
return $name;
}

# Checks the fields of a new record. Returns an error text or undef
sub check_fields
{
my ($type, @f) = @_;
return $text{'need_data'} if (!@f || grep { !defined($_) || $_ eq '' } @f);
if ($type eq 'A' || $type eq 'AAAA') {
	return &text($type eq 'A' ? 'bad_ipv4' : 'bad_ipv6', &html_escape($f[0]))
		if (!&packed_ip($type, $f[0]));
	return undef;
	}
return undef if ($type eq 'TXT');
my @num = $type eq 'MX' ? @f[0] : $type eq 'SRV' ? @f[0..2] : $type eq 'SOA' ? @f[2..6] : ();
my $top = $type eq 'SOA' ? 4294967295 : 65535;
foreach my $n (@num) {
	return &text('bad_number', &html_escape($n), $top) if ($n !~ /^\d{1,10}$/ || $n > $top);
	}
foreach my $h ($type eq 'SOA' ? @f[0,1] : $f[$#f]) {
	next if ($h eq '.' && $type =~ /^(MX|SRV)$/);
	# A single label would become a top level domain of its own
	return &text('bad_target', &html_escape($h))
		if ($h =~ /[\s,"\/@]|\.\.|^\./ || $h !~ /\../);
	}
return undef;
}

sub packed_ip
{
my ($type, $ip) = @_;
return Socket::inet_pton($type eq 'A' ? Socket::AF_INET() : Socket::AF_INET6(), $ip);
}

sub ttl_opt { return defined($_[0]) && $_[0] =~ /^\d+$/ ? ("--ttl=$_[0]") : (); }

sub add_record
{
my ($zone, $name, $type, $fields, $ttl) = @_;
return &run_helper([ (map { "--new=$_" } @$fields), &ttl_opt($ttl) ],
		   'add', &dns_server(), $zone, &fixname($name), $type);
}

# Name and type may change too: the new record is written before the old one
# is removed, so a refused change never loses the old record
sub change_record
{
my ($zone, $name, $type, $old, $newname, $newtype, $new, $ttl) = @_;
return &run_helper([ (map { "--old=$_" } @$old), (map { "--new=$_" } @$new),
		     '--newname=' . &fixname($newname), "--newtype=$newtype", &ttl_opt($ttl) ],
		   'change', &dns_server(), $zone, &fixname($name), $type);
}

sub delete_record
{
my ($zone, $name, $type, $fields) = @_;
return &run_helper([ map { "--old=$_" } @$fields ],
		   'delete', &dns_server(), $zone, &fixname($name), $type);
}

# '@' stands for the zone itself
sub fixname
{
my ($name) = @_;
return ($name eq '' ? '@' : $name);
}

# Error output of the helper in the user's words, as HTML
sub helper_error
{
my ($out) = @_;
foreach my $e ([ 'RECORD_NOT_FOUND', 'err_notfound' ], [ 'CNAME_COLLISION', 'err_cname' ],
	       [ 'RECORD_ALREADY_EXISTS', 'err_exists' ], [ 'ZONE_ALREADY_EXISTS', 'err_zone_exists' ],
	       [ 'ACCESS_DENIED|INSUFFICIENT_ACCESS', 'err_denied' ], [ 'ZONE_NOT_FOUND', 'err_zone_missing' ],
	       [ 'Could not set Aging', 'err_noaging' ]) {
	return $text{$e->[1]} if ($out =~ /$e->[0]/);
	}
return "<pre>" . &html_escape($out) . "</pre>";
}

# ---------------------------------------------------------------------
# Reverse lookup
# ---------------------------------------------------------------------

# Full PTR name of an address
sub ptr_name
{
my ($type, $ip) = @_;
my $p = &packed_ip($type, $ip);
return undef if (!$p);
return $type eq 'A' ? join('.', reverse(unpack('C4', $p))) . '.in-addr.arpa' :
	join('.', reverse(split(//, unpack('H32', $p)))) . '.ip6.arpa';
}

# Reverse zone of a network ID like 192.0.2.0/24, 192.0.2 or 2001:db8::/32.
# Returns undef for anything that is no network ID, '' for a prefix that does
# not end at a label
sub reverse_zone_name
{
my ($net) = @_;
if ($net =~ /^(\d{1,3}(?:\.\d{1,3}){0,3})\.?(?:\/(\d+))?$/) {
	my ($prefix, @o) = ($2, split(/\./, $1));
	return '' if (grep { $_ > 255 } @o);
	$prefix = 8 * @o if (!defined($prefix));
	return '' if ($prefix % 8 || $prefix < 8 || $prefix > 32);
	push(@o, (0) x (4 - @o));
	return join('.', reverse(@o[0 .. $prefix/8 - 1])) . '.in-addr.arpa';
	}
if ($net =~ /^([0-9a-f:]*:[0-9a-f:]*)\/(\d+)$/i) {
	my ($ip, $prefix) = ($1, $2);
	my $p = &packed_ip('AAAA', $ip);
	return '' if (!$p || $prefix % 4 || $prefix < 4 || $prefix > 128);
	return join('.', reverse(split(//, substr(unpack('H32', $p), 0, $prefix/4)))) . '.ip6.arpa';
	}
return undef;
}

# Reverse zone on this server for a PTR name: (zone, name in it)
sub find_reverse_zone
{
my ($ptr) = @_;
my ($rv, $out) = &list_zones_raw();
return () if ($rv);
my ($best) = sort { length($b) <=> length($a) }
	     grep { lc(substr($ptr, -length($_) - 1)) eq lc(".$_") }
	     map { $_->{'name'} } &parse_zonelist($out);
return $best ? ($best, substr($ptr, 0, length($ptr) - length($best) - 1)) : ();
}

sub fqdn
{
my ($name, $zone) = @_;
return ($name eq '' ? '' : "$name.") . "$zone.";
}

# Keeps the PTR record in step with a host record. $old and $new are
# [ type, address, name ] or undef. Returns an error (HTML) or undef
sub sync_ptr
{
my ($zone, $old, $new, $ttl) = @_;
my $err;
if ($old && (!$new || $old->[1] ne $new->[1] || lc($old->[2]) ne lc($new->[2]))) {
	my ($rz, $rn) = &find_reverse_zone(&ptr_name($old->[0], $old->[1]));
	if ($rz) {
		my ($rv, $out) = &delete_record($rz, $rn, 'PTR', [ &fqdn($old->[2], $zone) ]);
		if (!$rv) {
			&webmin_log('delete', 'record', "$rn.$rz PTR");
			}
		elsif ($out !~ /RECORD_NOT_FOUND/) {
			$err = &helper_error($out);
			}
		}
	}
if ($new) {
	my $ptr = &ptr_name($new->[0], $new->[1]);
	my ($rz, $rn) = &find_reverse_zone($ptr);
	return &text('ptr_nozone', &html_escape($ptr)) if (!$rz);
	my ($rv, $out) = &add_record($rz, $rn, 'PTR', [ &fqdn($new->[2], $zone) ], $ttl);
	if (!$rv) {
		&webmin_log('create', 'record', "$rn.$rz PTR");
		}
	elsif ($out !~ /ALREADY_EXISTS/) {
		$err = &helper_error($out);
		}
	}
return $err;
}

# Programs this module needs off the DC, and the notice when some are missing
sub needed_tools { return (!&sad_is_dc(), 'samba-tool'); }
sub missing_tools_html { my ($return) = @_; my ($r, @b) = &needed_tools(); return &sad_missing_html($r, $return, @b); }

# Domain sign-in mode without a valid ticket -> login page
&sad_require_login(1);

# ---------------------------------------------------------------------
# Aging and scavenging
# ---------------------------------------------------------------------

# (exit status, output, { aging, norefresh, refresh }), intervals in hours
sub zone_aging
{
my ($zone) = @_;
my ($rv, $out) = &run_dns_cmd('zoneinfo', &dns_server(), $zone);
return ($rv, $out) if ($rv);
my %z;
$z{'aging'} = $out =~ /^\s*fAging\s*:\s*TRUE/mi ? 1 : 0;
($z{'norefresh'}) = $out =~ /^\s*dwNoRefreshInterval\s*:\s*(\d+)/mi;
($z{'refresh'}) = $out =~ /^\s*dwRefreshInterval\s*:\s*(\d+)/mi;
return (0, $out, \%z);
}

sub set_zone_aging
{
my ($zone, $aging, $norefresh, $refresh) = @_;
return &run_dns_cmd('zoneoptions', &dns_server(), $zone, "--aging=" . ($aging ? 1 : 0),
		    "--norefreshinterval=$norefresh", "--refreshinterval=$refresh");
}

# Records nobody refreshed within both intervals; static ones have no stamp
sub stale_records
{
my ($hours, @recs) = @_;
my $limit = &stamp_limit($hours);
return grep { $_->{'stamp'} && $_->{'stamp'} <= $limit } @recs;
}

# Records clients find the domain controllers with, as far as they have a time
# stamp. Samba registers them once and never refreshes the stamp, so scavenging
# would delete them although they are in use.
sub dc_records
{
my ($zone, @recs) = @_;
return grep { $_->{'stamp'} } @recs if ($zone =~ /^_msdcs\./i);
my %host = map { $_ => 1 } ('', '@', 'gc', 'domaindnszones', 'forestdnszones');
foreach my $r (@recs) {
	my $t = $r->{'type'} eq 'NS' && $r->{'name'} =~ /^\@?$/ ? $r->{'fields'}->[0] :
		$r->{'type'} eq 'SRV' && $r->{'name'} =~ /^_ldap\._tcp/i ? $r->{'fields'}->[3] : undef;
	next if (!defined($t));
	$t =~ s/\.$//;
	$host{lc($t)} = 1 if ($t =~ s/\.\Q$zone\E$//i);
	}
return grep { $_->{'stamp'} && ($_->{'name'} =~ /(^|\.)_/ || $host{lc($_->{'name'})}) } @recs;
}

sub make_static
{
my ($zone, $before, @recs) = @_;
my %n = map { ($_->{'name'} eq '' ? '@' : $_->{'name'}) => 1 } @recs;
return (0, '') if (!%n);
return &run_helper([ defined($before) ? "--before=$before" : () ], 'static', &dns_server(), $zone, sort keys %n);
}

sub stamp_limit { return int((time() + 11644473600) / 3600) - $_[0]; }

sub stamp_date { return &make_date($_[0] * 3600 - 11644473600); }

sub smb_conf { return $config{'smb_conf'} || '/etc/samba/smb.conf'; }

# Does this domain controller scavenge by itself? undef on other servers
sub auto_scavenging
{
return undef if (!&sad_is_dc());
my $out = &backquote_command("testparm -s --parameter-name='dns zone scavenging' " .
			     quotemeta(&smb_conf()) . " 2>/dev/null </dev/null");
return $out =~ /^\s*(yes|true|1)\s*$/mi ? 1 : 0;
}

# Changes "dns zone scavenging" in the [global] section, returns an error text
sub set_auto_scavenging
{
my ($on) = @_;
my $file = &smb_conf();
&lock_file($file);
my $old = &read_file_contents($file);
my @l = split(/^/, $old);
my ($global, $line);
for (my $i = 0; $i < @l; $i++) {
	if ($l[$i] =~ /^\s*\[\s*(.*?)\s*\]/) {
		last if (defined($global));
		$global = $i if (lc($1) eq 'global');
		}
	elsif (defined($global) && $l[$i] =~ /^\s*dns\s*zone\s*scavenging\s*=/i) {
		$line = $i;
		}
	}
if (!defined($global)) {
	&unlock_file($file);
	return &text('err_smbconf', $file);
	}
my $new = "\tdns zone scavenging = " . ($on ? "yes" : "no") . "\n";
if (defined($line)) { $l[$line] = $new; }
else { splice(@l, $global + 1, 0, $new); }
my $write = sub {
	&open_tempfile(my $fh, ">$file");
	&print_tempfile($fh, $_[0]);
	&close_tempfile($fh);
	};
&$write(join('', @l));
# An include further down or a damaged file: leave everything as it was
my $ok = &auto_scavenging() == ($on ? 1 : 0);
&$write($old) if (!$ok);
&unlock_file($file);
return $ok ? undef : &text('err_smbconf', $file);
}

1;
