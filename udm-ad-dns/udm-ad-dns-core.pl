#!/usr/bin/perl
# udm-ad-dns-core.pl
#
# Pure logic for comparing UniFi UDM "local DNS records" against Samba AD
# DNS, with no dependency on WebminCore. This lets both the Webmin CGI pages
# (udm-ad-dns-lib.pl, which loads WebminCore first) and the standalone cron
# script (sync.pl, which runs outside any Webmin session) share exactly the
# same code. Every function takes an explicit $cfg hashref instead of
# reading a global config -- callers build that hash however suits them
# (WebminCore's %config for the CGI pages, a hand-rolled file reader for
# sync.pl).
#
# UDM side: authenticates against the UniFi OS API gateway
# (POST /api/auth/login, which sets a TOKEN cookie and returns an
# X-CSRF-Token response header), then reads the classic REST resource
# /proxy/network/api/s/<site>/rest/dnsrecord ("Local DNS Records" in the
# UniFi Network app). This endpoint is not officially documented by
# Ubiquiti -- it is the same one used by long-standing community API
# clients -- so the path is configurable in the module's settings in case a
# particular controller version differs; the raw JSON response is always
# available for troubleshooting via the "raw output" views.
#
# AD side: reuses the same 'samba-tool dns query/add/update' approach as
# the companion samba-dns module.

use strict;
use warnings;
use JSON::PP ();
use LWP::UserAgent ();
use Socket ();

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

# ---------------------------------------------------------------------
# UDM side
# ---------------------------------------------------------------------

sub udm_scheme    { my ($cfg) = @_; return $cfg->{'udm_scheme'} && $cfg->{'udm_scheme'} ne '' ? $cfg->{'udm_scheme'} : 'https'; }
sub udm_site      { my ($cfg) = @_; return $cfg->{'udm_site'}   && $cfg->{'udm_site'}   ne '' ? $cfg->{'udm_site'}   : 'default'; }
sub udm_auth_mode { my ($cfg) = @_; return $cfg->{'udm_auth_mode'} && $cfg->{'udm_auth_mode'} eq 'apikey' ? 'apikey' : 'legacy'; }
sub udm_api_path
{
my ($cfg) = @_;
my $path = $cfg->{'udm_api_path'} && $cfg->{'udm_api_path'} ne '' ?
	$cfg->{'udm_api_path'} : '/proxy/network/v2/api/site/{site}/static-dns';
my $site = &udm_site($cfg);
$path =~ s/\{site\}/$site/;
return $path;
}

sub udm_new_ua
{
my ($cfg) = @_;
my $verify = $cfg->{'udm_verify_ssl'} ? 1 : 0;
return LWP::UserAgent->new(
	'timeout'  => 15,
	'ssl_opts' => { 'verify_hostname' => $verify, 'SSL_verify_mode' => $verify ? 0x01 : 0x00 },
	);
}

# ---- Legacy cookie/CSRF session auth (older Network app, pre-~10.3.58) ----

sub udm_login
{
my ($cfg) = @_;
return (undef, undef, "UDM-Host nicht konfiguriert") if (!$cfg->{'udm_host'});
my $ua = &udm_new_ua($cfg);
$ua->cookie_jar({});
my $json = JSON::PP->new->utf8;
my $url = &udm_scheme($cfg) . "://$cfg->{'udm_host'}/api/auth/login";
my $body = $json->encode({ 'username' => $cfg->{'udm_user'}, 'password' => $cfg->{'udm_pass'} });
my $resp = eval { $ua->post($url, 'Content-Type' => 'application/json', 'Content' => $body); };
if ($@) {
	return (undef, undef, "Login-Anfrage fehlgeschlagen: $@");
	}
if (!$resp->is_success) {
	return (undef, undef, "Login fehlgeschlagen: " . $resp->status_line . " - " . $resp->decoded_content);
	}
my $csrf = $resp->header('X-CSRF-Token') || $resp->header('x-csrf-token') || '';
return ($ua, $csrf, undef);
}

# Returns (\@sites, $error). Each site: { name, desc }. Requires an already
# logged-in $ua/$csrf (see udm_login). Used purely for diagnostics -- to
# turn a bare "Site does not exist" into something actionable -- so
# failures here are swallowed by the caller rather than surfaced on their
# own.
sub udm_list_sites
{
my ($cfg, $ua, $csrf) = @_;
my $url = &udm_scheme($cfg) . "://$cfg->{'udm_host'}/proxy/network/api/self/sites";
my $resp = eval { $ua->get($url, 'X-CSRF-Token' => $csrf); };
return (undef, "$@") if ($@);
return (undef, $resp->status_line) if (!$resp->is_success);
my $json = JSON::PP->new->utf8;
my $data = eval { $json->decode($resp->decoded_content) };
return (undef, "$@") if ($@ || !defined($data));
my $list = (ref($data) eq 'HASH' && ref($data->{'data'}) eq 'ARRAY') ? $data->{'data'} : [];
my @sites;
foreach my $s (@$list) {
	next if (ref($s) ne 'HASH' || !defined($s->{'name'}));
	push(@sites, { 'name' => $s->{'name'}, 'desc' => $s->{'desc'} // $s->{'name'} });
	}
return (\@sites, undef);
}

# Returns (\@records, $error, $raw). Each record: { key, type, value, ttl, raw }
sub udm_fetch_dns_legacy
{
my ($cfg) = @_;
my ($ua, $csrf, $err) = &udm_login($cfg);
return (undef, $err) if ($err);

my $url = &udm_scheme($cfg) . "://$cfg->{'udm_host'}" . &udm_api_path($cfg);
my $resp = eval { $ua->get($url, 'X-CSRF-Token' => $csrf); };
if ($@) {
	return (undef, "Abruf fehlgeschlagen: $@");
	}
if (!$resp->is_success) {
	my $msg = "Abruf fehlgeschlagen: " . $resp->status_line . " - " . $resp->decoded_content;
	# The most common cause of a 404/"Site does not exist" here is a wrong
	# 'udm_site' setting (the value must be the site's short internal
	# name, e.g. 'default' -- which is not always what the UI shows in the
	# address bar on multi-site or renamed-site controllers). We're
	# already authenticated at this point, so try to look up the real
	# list of sites and append it to the error to make this diagnosable
	# without a separate manual curl session. Note: on a controller where
	# the legacy v2 "static-dns" route has been retired entirely (Network
	# app has moved DNS records to the newer Integration API -- see
	# udm_fetch_dns_apikey below), this same "Site does not exist" message
	# can appear even for a perfectly correct site, because the site
	# actually IS valid -- only the dns sub-route under it is gone. If the
	# site shown below matches what's already configured, switch the
	# "Auth-Modus" setting to "API-Key" instead of chasing the site name
	# further.
	my ($sites, $serr) = &udm_list_sites($cfg, $ua, $csrf);
	if (!$serr && $sites && @$sites) {
		$msg .= " -- verfuegbare Sites (Feld 'name' in den Einstellungen eintragen): " .
			join(', ', map { "$_->{'name'}" . ($_->{'desc'} && $_->{'desc'} ne $_->{'name'} ? " ($_->{'desc'})" : '') } @$sites);
		}
	return (undef, $msg);
	}

my $json = JSON::PP->new->utf8;
my $data = eval { $json->decode($resp->decoded_content) };
if ($@ || !defined($data)) {
	return (undef, "Antwort konnte nicht als JSON gelesen werden: " . $resp->decoded_content);
	}

my $list;
if (ref($data) eq 'HASH' && ref($data->{'data'}) eq 'ARRAY') { $list = $data->{'data'}; }
elsif (ref($data) eq 'ARRAY') { $list = $data; }
else { $list = []; }

my @records;
foreach my $r (@$list) {
	next if (ref($r) ne 'HASH');
	next if (exists($r->{'enabled'}) && !$r->{'enabled'});
	my $key  = $r->{'key'} // $r->{'record'} // $r->{'hostname'} // '';
	my $type = uc($r->{'record_type'} // $r->{'type'} // '');
	my $val  = $r->{'value'} // $r->{'target'} // '';
	next if ($key eq '' || $type eq '' || $val eq '');
	# MX/SRV: 'value' is only the target, the numbers are separate fields
	if ($type eq 'MX' && $val !~ /\s/) {
		$val = &mx_data($val, $r->{'priority'});
		}
	elsif ($type eq 'SRV' && $val !~ /\s/) {
		$val = &srv_data($val, $r->{'port'}, $r->{'priority'}, $r->{'weight'});
		}
	elsif ($type eq 'TXT') {
		$val = &txt_data($val);
		}
	push(@records, { 'key' => $key, 'type' => $type, 'value' => $val,
			  'ttl' => $r->{'ttl'} // '', 'raw' => $r });
	}
return (\@records, undef, $resp->decoded_content);
}

# ---- Official "Integration API" auth (X-API-Key, no login step; required
# on Network 10.3.58+ now that the legacy v2 site router no longer serves
# DNS records) ----

sub udm_apikey_get
{
my ($cfg, $ua, $path) = @_;
my $url = &udm_scheme($cfg) . "://$cfg->{'udm_host'}" . $path;
my $resp = eval { $ua->get($url, 'X-API-Key' => $cfg->{'udm_api_key'}, 'Accept' => 'application/json'); };
return (undef, "$@", undef) if ($@);
return (undef, $resp->status_line . " - " . $resp->decoded_content, $resp->decoded_content) if (!$resp->is_success);
my $json = JSON::PP->new->utf8;
my $data = eval { $json->decode($resp->decoded_content) };
return (undef, "Antwort konnte nicht als JSON gelesen werden: " . $resp->decoded_content, $resp->decoded_content) if ($@ || !defined($data));
return ($data, undef, $resp->decoded_content);
}

# Paginated collection GET against the Integration API (envelope
# {offset,limit,count,totalCount,data:[...]}) -- follows 'offset' until all
# pages are consumed. Returns (\@items, $error, $raw_of_last_page).
sub udm_apikey_get_all
{
my ($cfg, $ua, $path) = @_;
my @items;
my $offset = 0;
my $limit = 200;
my $raw;
while (1) {
	my $sep = ($path =~ /\?/) ? '&' : '?';
	my ($data, $err, $r) = &udm_apikey_get($cfg, $ua, "$path${sep}offset=$offset&limit=$limit");
	return (undef, $err, $raw) if ($err);
	$raw = $r;
	my $page = (ref($data) eq 'HASH' && ref($data->{'data'}) eq 'ARRAY') ? $data->{'data'} :
		   (ref($data) eq 'ARRAY' ? $data : []);
	push(@items, @$page);
	my $total = (ref($data) eq 'HASH' && defined($data->{'totalCount'})) ? $data->{'totalCount'} : scalar(@items);
	$offset += scalar(@$page);
	last if (!@$page || $offset >= $total);
	}
return (\@items, undef, $raw);
}

# Returns ($site_id, $error). Matches the configured 'udm_site' against
# either a site's short slug ('internalReference') or its display name
# ('name'), case-insensitively, since both are commonly what a user might
# have entered. On no match, the error lists what's actually there.
sub udm_apikey_resolve_site
{
my ($cfg, $ua) = @_;
my ($sites, $err) = &udm_apikey_get_all($cfg, $ua, '/proxy/network/integration/v1/sites');
return (undef, "Site-Liste konnte nicht abgerufen werden: $err") if ($err);
my $want = lc(&udm_site($cfg));
foreach my $s (@$sites) {
	next if (ref($s) ne 'HASH');
	my $ref  = defined($s->{'internalReference'}) ? lc($s->{'internalReference'}) : '';
	my $name = defined($s->{'name'}) ? lc($s->{'name'}) : '';
	if ($ref eq $want || $name eq $want) {
		return ($s->{'id'}, undef);
		}
	}
my @avail = map { ($_->{'internalReference'} // '?') . ($_->{'name'} && $_->{'name'} ne ($_->{'internalReference'}//'') ? " ($_->{'name'})" : '') } @$sites;
return (undef, "Site '" . &udm_site($cfg) . "' nicht gefunden -- verfuegbare Sites: " . join(', ', @avail));
}

# Returns (\@records, $error, $raw). Each record: { key, type, value, ttl, raw }
sub udm_fetch_dns_apikey
{
my ($cfg) = @_;
return (undef, "UDM-Host nicht konfiguriert") if (!$cfg->{'udm_host'});
return (undef, "Kein API-Key konfiguriert (Auth-Modus 'API-Key')") if (!$cfg->{'udm_api_key'});
my $ua = &udm_new_ua($cfg);

my ($site_id, $serr) = &udm_apikey_resolve_site($cfg, $ua);
return (undef, $serr) if ($serr);

my ($policies, $err, $raw) = &udm_apikey_get_all($cfg, $ua, "/proxy/network/integration/v1/sites/$site_id/dns/policies");
return (undef, "Abruf fehlgeschlagen: $err") if ($err);

my @records;
foreach my $p (@$policies) {
	next if (ref($p) ne 'HASH');
	next if (exists($p->{'enabled'}) && !$p->{'enabled'});
	my $type = uc($p->{'type'} // '');
	$type =~ s/_RECORD$//;
	my $key = $p->{'domain'} // '';
	my $val;
	if    ($type eq 'A')     { $val = $p->{'ipv4Address'}; }
	elsif ($type eq 'AAAA')  { $val = $p->{'ipv6Address'}; }
	elsif ($type eq 'CNAME') { $val = $p->{'targetDomain'}; }
	elsif ($type eq 'MX')    { $val = &mx_data($p->{'mailServerDomain'}, $p->{'priority'}); }
	elsif ($type eq 'TXT')   { $val = &txt_data($p->{'text'}); }
	elsif ($type eq 'SRV')   {
		$val = &srv_data($p->{'serverDomain'}, $p->{'port'}, $p->{'priority'}, $p->{'weight'});
		# Service and protocol are fields of their own, not part of 'domain'
		my $prefix = join('.', grep { defined($_) && $_ ne '' } $p->{'service'}, $p->{'protocol'});
		$key = $key eq '' ? $prefix : "$prefix.$key"
			if ($prefix ne '' && $key !~ /^\Q$prefix\E(\.|$)/i);
		}
	else { next; }  # FORWARD_DOMAIN and any future/unknown policy types
	next if ($key eq '' || !defined($val) || $val eq '');
	push(@records, { 'key' => $key, 'type' => $type, 'value' => $val,
			  'ttl' => $p->{'ttlSeconds'} // '', 'raw' => $p });
	}
return (\@records, undef, $raw);
}

# MX, SRV and TXT data in the form samba-tool takes as an argument:
#   MX   target priority
#   SRV  target port priority weight
#   TXT  "string" ["string" ...]
sub mx_data
{
my ($target, $prio) = @_;
return undef if (!defined($target) || $target eq '');
return join(' ', $target, $prio // 0);
}

sub srv_data
{
my ($target, $port, $prio, $weight) = @_;
return undef if (!defined($target) || $target eq '' || !defined($port));
return join(' ', $target, $port, $prio // 0, $weight // 0);
}

# samba-tool splits TXT data like a shell, so an unquoted value would end up as
# one string per word. A single string holds at most 255 bytes, longer values
# (e.g. DKIM keys) are stored as several strings.
sub txt_data
{
my ($text) = @_;
return undef if (!defined($text) || $text eq '');
$text = $1 if ($text =~ /^"([^"]*)"$/);
my @parts;
my $cur = '';
foreach my $c (split(//, $text)) {
	my $new = $cur . $c;
	utf8::encode($new) if (utf8::is_utf8($new));
	if (length($new) > 255) {
		push(@parts, $cur);
		$cur = '';
		}
	$cur .= $c;
	}
my $data = &txt_join(@parts, $cur);
utf8::encode($data) if (utf8::is_utf8($data));
return $data;
}

sub txt_join
{
return join(' ', map { my $s = $_; $s =~ s/(["\\])/\\$1/g; "\"$s\"" } @_);
}

# The strings of TXT data in argument form, i.e. the reverse of txt_join
sub txt_strings
{
my ($data) = @_;
my @parts;
while ($data =~ /"((?:[^"\\]|\\.)*)"/gs) {
	my $s = $1;
	$s =~ s/\\(.)/$1/gs;
	push(@parts, $s);
	}
return @parts ? @parts : ($data);
}

# 'samba-tool dns query' prints "target (prio)" and "target (port, prio, weight)",
# and TXT as "string","string" (without escaping), which it does not accept back
# as an argument -- convert to the form above
sub samba_data
{
my ($type, $data) = @_;
if (uc($type) eq 'MX' && $data =~ /^(\S+)\s+\((\d+)\)$/) {
	return "$1 $2";
	}
if (uc($type) eq 'SRV' && $data =~ /^(\S+)\s+\((\d+),\s*(\d+),\s*(\d+)\)$/) {
	return "$1 $2 $3 $4";
	}
if (uc($type) eq 'TXT' && $data =~ /^"(.*)"$/s) {
	return &txt_join(split(/","/, $1, -1));
	}
return $data;
}

# Dispatches to the configured auth mode. See udm_auth_mode() above.
sub udm_fetch_dns
{
my ($cfg) = @_;
return &udm_auth_mode($cfg) eq 'apikey' ? &udm_fetch_dns_apikey($cfg) : &udm_fetch_dns_legacy($cfg);
}

# ---------------------------------------------------------------------
# AD side (samba-tool dns)
# ---------------------------------------------------------------------

sub samba_tool_path { my ($cfg) = @_; return $cfg->{'samba_tool'} && $cfg->{'samba_tool'} ne '' ? $cfg->{'samba_tool'} : '/usr/bin/samba-tool'; }
sub ad_dc_server    { my ($cfg) = @_; return $cfg->{'ad_dc_server'} && $cfg->{'ad_dc_server'} ne '' ? $cfg->{'ad_dc_server'} : 'localhost'; }

sub ad_auth_args
{
my ($cfg) = @_;
my @a;
if (($cfg->{'ad_auth_method'} || 'password') eq 'kerberos') {
	push(@a, '--use-kerberos=required');
	}
else {
	my $user = $cfg->{'ad_admin_user'} && $cfg->{'ad_admin_user'} ne '' ? $cfg->{'ad_admin_user'} : 'Administrator';
	push(@a, '-U', $user);
	}
return @a;
}

sub run_dns_cmd
{
my ($cfg, @subargs) = @_;
local $ENV{'PASSWD'} = $cfg->{'ad_admin_pass'}
	if (($cfg->{'ad_auth_method'} || 'password') ne 'kerberos' &&
	    defined($cfg->{'ad_admin_pass'}) && $cfg->{'ad_admin_pass'} ne '');
my @cmd = ( &samba_tool_path($cfg), 'dns', @subargs, &ad_auth_args($cfg) );
return &run_cmd(@cmd);
}

sub ad_list_zones_raw { my ($cfg) = @_; return &run_dns_cmd($cfg, 'zonelist', &ad_dc_server($cfg)); }

sub ad_list_zones
{
my ($cfg) = @_;
my ($rv, $out) = &ad_list_zones_raw($cfg);
return (undef, "Zonenliste fehlgeschlagen (rc=$rv): $out") if ($rv);
my @zones;
foreach my $block (split(/\n\s*\n/, $out)) {
	push(@zones, $1) if ($block =~ /pszZoneName\s*:\s*(\S+)/);
	}
return (\@zones, undef);
}

sub ad_list_records_raw
{
my ($cfg) = @_;
my $zone = $cfg->{'ad_zone'};
return (1, "Keine AD-Zone konfiguriert") if (!$zone);
return &run_dns_cmd($cfg, 'query', &ad_dc_server($cfg), $zone, '@', 'ALL');
}

# Returns (\@records, $error). Each record: { name, type, data, ttl }
sub ad_list_records
{
my ($cfg) = @_;
my ($rv, $out) = &ad_list_records_raw($cfg);
return (undef, "AD-Abfrage fehlgeschlagen (rc=$rv): $out") if ($rv);
return (&parse_ad_records($out), undef, $out);
}

# A query for the zone only returns the apex and the names directly below it.
# Names with several labels (_sip._udp, host.sub) have to be asked for one by one.
# So do names that have children themselves (host, if sub.host exists): they are
# listed without their own records.
# Returns (\@records, $error)
sub ad_list_node_records
{
my ($cfg, $name) = @_;
my ($rv, $out) = &run_dns_cmd($cfg, 'query', &ad_dc_server($cfg), $cfg->{'ad_zone'}, $name, 'ALL');
return ([], undef) if ($rv && $out =~ /does[ _]not[ _]exist/i);
return (undef, "AD-Abfrage von $name fehlgeschlagen (rc=$rv): $out") if ($rv);
# The node itself is printed with an empty name, its children follow
my @recs = grep { $_->{'name'} eq '' } @{&parse_ad_records($out)};
foreach my $r (@recs) { $r->{'name'} = $name; }
return (\@recs, undef);
}

sub parse_ad_records
{
my ($out) = @_;
my @recs;
my $curname;
foreach my $line (split(/\n/, $out)) {
	if ($line =~ /^\s*Name=([^,]*),\s*Records=(\d+),\s*Children=(\d+)/) {
		$curname = $1;
		}
	elsif ($line =~ /^\s*Name=/) {
		# Replication conflict: the name contains a line break and goes on
		# with "CNF:<guid>, Records=..." on the next line. Neither that line
		# nor the records after it belong to a usable name.
		$curname = undef;
		}
	elsif (defined($curname) && $line =~ /^\s*([A-Za-z0-9_]+):\s*(.*)$/) {
		my ($type, $rest) = ($1, $2);
		$rest =~ s/\s*\(flags=.*?\)\s*$//;
		push(@recs, { 'name' => $curname, 'type' => $type,
			      'data' => &samba_data($type, $rest) });
		}
	}
return \@recs;
}

sub fixname { my ($name) = @_; return ($name eq '' ? '@' : $name); }

sub ad_add_record
{
my ($cfg, $name, $type, $data) = @_;
return &run_dns_cmd($cfg, 'add', &ad_dc_server($cfg), $cfg->{'ad_zone'}, &fixname($name), $type, $data);
}

sub ad_update_record
{
my ($cfg, $name, $type, $olddata, $newdata) = @_;
return &run_dns_cmd($cfg, 'update', &ad_dc_server($cfg), $cfg->{'ad_zone'}, &fixname($name), $type, $olddata, $newdata);
}

# ---------------------------------------------------------------------
# Comparison
# ---------------------------------------------------------------------

# Maps a UDM "key" (hostname, possibly a bare short name or a full FQDN)
# onto a name relative to the target AD zone: strips the zone suffix if
# present, maps an exact match on the zone itself to the zone apex ('@'),
# and otherwise assumes the key is already a short name within the zone.
sub relative_name
{
my ($key, $zone) = @_;
return $key if (!defined($zone) || $zone eq '');
my $k = $key; $k =~ s/\.$//;
my $z = $zone; $z =~ s/\.$//;
return '' if (lc($k) eq lc($z));
if ($k =~ /\.\Q$z\E$/i) {
	my $rel = $k;
	$rel =~ s/\.\Q$z\E$//i;
	return $rel;
	}
return $key;
}

sub sync_types
{
my ($cfg) = @_;
my $t = $cfg->{'sync_types'} && $cfg->{'sync_types'} ne '' ? $cfg->{'sync_types'} : 'A,AAAA,CNAME';
return map { uc($_) } split(/[,\s]+/, $t);
}

# A UDM record for a name in some other domain. The UDM serves its keys as they
# are, so such a name must not be created below the AD zone. Service names
# (_sip._udp) without a domain do count as names within the zone.
sub is_foreign_name
{
my ($key, $zone) = @_;
my $name = &relative_name($key, $zone);
$name =~ s/\.$//;
(my $k = $key) =~ s/\.$//;
return lc($name) eq lc($k) && $name =~ /\.[^_.][^.]*$/ ? 1 : 0;
}

# Computes the diff between two already-fetched record lists (kept
# separate from the fetch calls so this core logic is trivially unit
# testable without any network/subprocess I/O). Returns an arrayref of
# { udm_key, name, type, value, status, existing, replace } where 'replace' is
# the one outdated AD value to be replaced ('' if there are none or several) and
# status is
# 'missing' (no AD record with that name+type at all) or 'differs' (AD has
# that name+type, but not with this value).
# DNS record values that are themselves domain names (CNAME/MX/NS/SRV/PTR
# targets) are frequently written with a trailing "." in AD/BIND-style tools
# to mark them as fully-qualified (absolute), while the UDM's "Local DNS
# Records" UI never adds one. That trailing dot has no meaning for the
# comparison -- "host.example.com" and "host.example.com." are the
# same name -- so it's stripped before comparing values, on both sides,
# purely for the equality check (the *displayed* values in the compare
# table stay exactly as each system reported them, so the FQDN-vs-not
# convention of each side is still visible if it matters for something
# else).
sub normalize_dns_value
{
my ($type, $val) = @_;
return $val if (!defined($val));
my $t = uc($type || '');
if ($t eq 'CNAME' || $t eq 'MX' || $t eq 'NS' || $t eq 'SRV' || $t eq 'PTR') {
	$val =~ s/\.(?=\s|$)//;	# MX/SRV: the target is the first field
	}
elsif ($t eq 'AAAA') {
	# samba-tool prints all digits (fd00:0192:0000:...)
	my $bin = Socket::inet_pton(Socket::AF_INET6(), $val);
	$val = Socket::inet_ntop(Socket::AF_INET6(), $bin) if (defined($bin));
	}
elsif ($t eq 'TXT') {
	$val = join('', &txt_strings($val));
	utf8::encode($val) if (utf8::is_utf8($val));
	}
return $val;
}

sub dns_values_equal
{
my ($type, $a, $b) = @_;
return &normalize_dns_value($type, $a) eq &normalize_dns_value($type, $b)
	if (uc($type) eq 'TXT');	# case matters
return lc(&normalize_dns_value($type, $a)) eq lc(&normalize_dns_value($type, $b));
}

# Independent TXT records may share a name (SPF, domain verification ...). An AD
# value counts as the outdated version of a UDM value only if both carry the same
# version tag (v=spf1), or if they differ in white space alone.
sub txt_replaces
{
my ($new, $old) = map { &normalize_dns_value('TXT', $_) } @_;
my ($ntag, $otag) = map { /^\s*(v=\w+)/i ? lc($1) : '' } ($new, $old);
return 1 if ($ntag ne '' && $ntag eq $otag);
s/\s+//g foreach ($new, $old);
return $new eq $old ? 1 : 0;
}

sub diff_records
{
my ($udm_records, $ad_records, $zone, $types_str) = @_;
my %types_ok = map { $_ => 1 } split(/[,\s]+/, uc($types_str || 'A,AAAA,CNAME'));

my %ad_index;
foreach my $r (@$ad_records) {
	my $key = lc($r->{'name'} eq '' ? '@' : $r->{'name'}) . '|' . uc($r->{'type'});
	push(@{$ad_index{$key}}, $r->{'data'});
	}

# Everything the UDM wants per name+type. An AD value the UDM has as well must
# never be taken for the outdated one, or several records with the same name
# (e.g. two SRV targets) would overwrite each other.
my %wanted;
foreach my $u (@$udm_records) {
	my $relname = &relative_name($u->{'key'}, $zone);
	push(@{$wanted{lc($relname eq '' ? '@' : $relname) . '|' . $u->{'type'}}}, $u->{'value'});
	}

my @diff;
foreach my $u (@$udm_records) {
	next if (!$types_ok{$u->{'type'}});
	next if (&is_foreign_name($u->{'key'}, $zone));
	my $relname = &relative_name($u->{'key'}, $zone);
	my $idxkey = lc($relname eq '' ? '@' : $relname) . '|' . $u->{'type'};
	my $existing = $ad_index{$idxkey};
	if ($existing && grep { &dns_values_equal($u->{'type'}, $_, $u->{'value'}) } @$existing) {
		next;
		}
	my @stale = grep { my $e = $_;
			   !grep { &dns_values_equal($u->{'type'}, $e, $_) } @{$wanted{$idxkey}} }
			 @{$existing || []};
	@stale = grep { &txt_replaces($u->{'value'}, $_) } @stale if ($u->{'type'} eq 'TXT');
	my $status = @stale ? 'differs' : 'missing';
	# The outdated value can be replaced only once
	$ad_index{$idxkey} = [ grep { my $e = $_; !grep { $_ eq $e } @stale } @$existing ] if (@stale);
	push(@diff, { 'udm_key' => $u->{'key'}, 'name' => $relname, 'type' => $u->{'type'},
		      'value' => $u->{'value'}, 'status' => $status,
		      'existing' => join(', ', @stale),
		      'replace' => @stale == 1 ? $stale[0] : '' });
	}
return \@diff;
}

# Fetches both sides and computes the diff in one call, for the CGI/cron
# callers that just want the result. Returns (\@diff, $error, \@skipped_keys)
sub compute_diff
{
my ($cfg) = @_;
my ($udm_records, $uerr) = &udm_fetch_dns($cfg);
return (undef, "UDM: $uerr") if ($uerr);
my ($ad_records, $aerr, $ad_raw) = &ad_list_records($cfg);
return (undef, "AD: $aerr") if ($aerr);
my %types_ok = map { $_ => 1 } &sync_types($cfg);
my %has_children = map { lc($_) => 1 }
	$ad_raw =~ /^\s*Name=([^,\n]+),\s*Records=\d+,\s*Children=[1-9]/mg;
my %seen;
my @skipped;
foreach my $u (@$udm_records) {
	next if (!$types_ok{$u->{'type'}});
	if (&is_foreign_name($u->{'key'}, $cfg->{'ad_zone'})) {
		push(@skipped, $u->{'key'});
		next;
		}
	my $name = &relative_name($u->{'key'}, $cfg->{'ad_zone'});
	next if ($name !~ /\./ && !$has_children{lc($name)});
	next if ($seen{lc($name)}++);
	my ($node, $nerr) = &ad_list_node_records($cfg, $name);
	return (undef, "AD: $nerr") if ($nerr);
	push(@$ad_records, @$node);
	}
my $diff = &diff_records($udm_records, $ad_records, $cfg->{'ad_zone'}, $cfg->{'sync_types'});
return ($diff, undef, \@skipped);
}

# Applies one diff entry: adds it if missing, or updates the single
# existing value if it differs and there was exactly one prior value
# (ambiguous multi-value cases fall back to adding rather than guessing
# which existing record to replace).
sub apply_diff_entry
{
my ($cfg, $entry) = @_;
if ($entry->{'status'} eq 'differs' && defined($entry->{'replace'}) && $entry->{'replace'} ne '') {
	return &ad_update_record($cfg, $entry->{'name'}, $entry->{'type'}, $entry->{'replace'}, $entry->{'value'});
	}
else {
	return &ad_add_record($cfg, $entry->{'name'}, $entry->{'type'}, $entry->{'value'});
	}
}

# Runs one full compare-and-apply pass and appends a timestamped summary to
# $logfile (truncated to the last $keep_lines lines afterwards, so the log
# can't grow forever on a system where the cron job runs for years). Used
# identically by run_now.cgi (in-process, "Jetzt ausführen") and sync.pl
# (via cron). Returns a one-line summary string.
sub run_sync_and_log
{
my ($cfg, $logfile, $keep_lines) = @_;
$keep_lines ||= 2000;
my $ts = localtime();
my @out;
push(@out, "==== $ts ====\n");

my ($diff, $err, $skipped) = &compute_diff($cfg);
my $summary;
push(@out, "Übersprungen (nicht in der Zone $cfg->{'ad_zone'}): " . join(', ', @$skipped) . "\n")
	if (!$err && @$skipped);
if ($err) {
	push(@out, "FEHLER: $err\n");
	$summary = "FEHLER: $err";
	}
elsif (!@$diff) {
	push(@out, "Keine Abweichungen gefunden.\n");
	$summary = "Keine Abweichungen gefunden.";
	}
else {
	my ($ok, $failed) = (0, 0);
	foreach my $entry (@$diff) {
		my ($rv, $aout) = &apply_diff_entry($cfg, $entry);
		my $label = ($entry->{'name'} eq '' ? '@' : $entry->{'name'}) . " $entry->{'type'} $entry->{'value'}";
		if ($rv) {
			$failed++;
			push(@out, "FEHLGESCHLAGEN ($entry->{'status'}): $label -- $aout\n");
			}
		else {
			$ok++;
			push(@out, "OK ($entry->{'status'}): $label\n");
			}
		}
	$summary = "$ok übernommen, $failed fehlgeschlagen (von " . scalar(@$diff) . " Abweichungen).";
	push(@out, "$summary\n");
	}

if (open(my $fh, '>>', $logfile)) {
	print $fh @out;
	close($fh);
	# Keep the log bounded
	if (open(my $rfh, '<', $logfile)) {
		my @lines = <$rfh>;
		close($rfh);
		if (@lines > $keep_lines) {
			my @tail = @lines[-$keep_lines .. -1];
			if (open(my $wfh, '>', $logfile)) {
				print $wfh @tail;
				close($wfh);
				}
			}
		}
	}
return $summary;
}

1;
