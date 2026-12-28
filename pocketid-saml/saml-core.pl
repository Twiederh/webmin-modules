#!/usr/bin/perl
# saml-core.pl
# Shared code of the pocketid-saml module, used by the Webmin pages and by
# the standalone bridge service (saml-bridge.pl). It has no Webmin
# dependencies: everything works on the hash in %config and on files in
# the module's config directory.
#
#   Pocket ID      REST API (X-API-KEY) and OIDC (code flow with PKCE)
#   SAML 2.0       AuthnRequest/LogoutRequest parsing, signed Response
#   Metadata       FederationMetadata.xml in the style of AD FS
#   Signing        xmlsec1 (enveloped, RSA-SHA256, exclusive C14N)
use strict;
use warnings;
use JSON::PP ();
use MIME::Base64 ();
use Digest::SHA ();
use File::Temp ();
use POSIX ();

our %config;

our $NS_MD    = 'urn:oasis:names:tc:SAML:2.0:metadata';
our $NS_SAML  = 'urn:oasis:names:tc:SAML:2.0:assertion';
our $NS_SAMLP = 'urn:oasis:names:tc:SAML:2.0:protocol';
our $NS_DS    = 'http://www.w3.org/2000/09/xmldsig#';
our $B_REDIRECT = 'urn:oasis:names:tc:SAML:2.0:bindings:HTTP-Redirect';
our $B_POST     = 'urn:oasis:names:tc:SAML:2.0:bindings:HTTP-POST';
our %NAMEID = (
	'transient'   => 'urn:oasis:names:tc:SAML:2.0:nameid-format:transient',
	'persistent'  => 'urn:oasis:names:tc:SAML:2.0:nameid-format:persistent',
	'email'       => 'urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress',
	'unspecified' => 'urn:oasis:names:tc:SAML:1.1:nameid-format:unspecified',
	);

# Claims sent in every assertion: short name (what CUCM expects: uid),
# AD FS claim type URI and display name as AD FS lists them.
our @CLAIMS = (
	[ 'uid',         'http://schemas.xmlsoap.org/ws/2005/05/identity/claims/upn',          'UPN',            'User ID (uid)' ],
	[ 'mail',        'http://schemas.xmlsoap.org/ws/2005/05/identity/claims/emailaddress', 'E-Mail Address', 'The e-mail address of the user' ],
	[ 'givenName',   'http://schemas.xmlsoap.org/ws/2005/05/identity/claims/givenname',    'Given Name',     'The given name of the user' ],
	[ 'sn',          'http://schemas.xmlsoap.org/ws/2005/05/identity/claims/surname',      'Surname',        'The surname of the user' ],
	[ 'displayName', 'http://schemas.xmlsoap.org/ws/2005/05/identity/claims/name',         'Name',           'The unique name of the user' ],
	[ 'groups',      'http://schemas.xmlsoap.org/claims/Group',                            'Group',          'A group that the user is a member of' ],
	);

# ---------------------------------------------------------------------
# Paths and small helpers
# ---------------------------------------------------------------------

our $SC_CONFIG_DIR;
sub sc_config_dir { return $SC_CONFIG_DIR || '/etc/webmin/pocketid-saml'; }
sub sc_path { return &sc_config_dir() . '/' . $_[0]; }
sub sc_key_file  { return &sc_path('signing.key'); }
sub sc_cert_file { return &sc_path('signing.crt'); }
sub sc_sp_file   { return &sc_path('sps.json'); }
sub sc_log_file  { return &sc_path('bridge.log'); }
sub sc_state_dir { return &sc_path('state'); }

# Public base URL of the bridge, without trailing slash
sub sc_base_url
{
my $b = $config{'base_url'} || '';
$b =~ s/\/+$//;
return $b;
}

sub sc_entity_id
{
return $config{'entity_id'} if ($config{'entity_id'});
return &sc_base_url() . '/adfs/services/trust';
}

sub sc_sso_url      { return &sc_base_url() . '/adfs/ls/'; }
sub sc_callback_url { return &sc_base_url() . '/adfs/oidc/callback'; }
sub sc_metadata_url { return &sc_base_url() . '/FederationMetadata/2007-06/FederationMetadata.xml'; }
sub sc_idp_init_url
{
my ($sp) = @_;
return &sc_base_url() . '/adfs/ls/IdpInitiatedSignOn.aspx?loginToRp=' . &sc_urlencode($sp->{'entity_id'});
}

sub sc_pocketid_url
{
my $u = $config{'pocketid_url'} || '';
$u =~ s/\/+$//;
return $u;
}

sub sc_xml_escape
{
my ($s) = @_;
$s = '' if (!defined($s));
$s =~ s/&/&amp;/g;
$s =~ s/</&lt;/g;
$s =~ s/>/&gt;/g;
$s =~ s/"/&quot;/g;
$s =~ s/'/&apos;/g;
return $s;
}

sub sc_xml_unescape
{
my ($s) = @_;
return '' if (!defined($s));
$s =~ s/&lt;/</g;
$s =~ s/&gt;/>/g;
$s =~ s/&quot;/"/g;
$s =~ s/&apos;/'/g;
$s =~ s/&#x([0-9a-fA-F]+);/&sc_utf8_chr(hex($1))/ge;
$s =~ s/&#(\d+);/&sc_utf8_chr($1)/ge;
$s =~ s/&amp;/&/g;
return $s;
}

sub sc_utf8_chr
{
my $c = chr($_[0]);
utf8::encode($c);
return $c;
}

sub sc_urlencode
{
my ($s) = @_;
$s = '' if (!defined($s));
$s =~ s/([^A-Za-z0-9\-_.~])/sprintf("%%%02X", ord($1))/ge;
return $s;
}

sub sc_urldecode
{
my ($s) = @_;
return '' if (!defined($s));
$s =~ s/\+/ /g;
$s =~ s/%([0-9A-Fa-f]{2})/chr(hex($1))/ge;
return $s;
}

sub sc_random_hex
{
my ($bytes) = @_;
$bytes ||= 16;
my $r = '';
if (open(my $fh, '<', '/dev/urandom')) {
	binmode($fh);
	read($fh, $r, $bytes);
	close($fh);
	}
$r .= pack('N', rand(2**32)) while (length($r) < $bytes);
return unpack('H*', substr($r, 0, $bytes));
}

# SAML IDs must start with a letter or underscore
sub sc_new_id { return '_' . &sc_random_hex(20); }

sub sc_b64url
{
my ($s) = @_;
my $b = MIME::Base64::encode_base64($s, '');
$b =~ tr/+\//-_/;
$b =~ s/=+$//;
return $b;
}

sub sc_b64url_decode
{
my ($s) = @_;
$s =~ tr/-_/+\//;
$s .= '=' x ((4 - length($s) % 4) % 4);
return MIME::Base64::decode_base64($s);
}

sub sc_saml_time
{
my ($t) = @_;
return POSIX::strftime('%Y-%m-%dT%H:%M:%SZ', gmtime($t));
}

# The module works on UTF-8 bytes everywhere (config, forms, XML, HTTP), so
# strings from JSON are turned into bytes as well and written back as such.
sub sc_json_encode { return JSON::PP->new->canonical->encode($_[0]); }
sub sc_json_decode { return &sc_bytes(JSON::PP->new->utf8->decode($_[0])); }

sub sc_bytes
{
my ($d) = @_;
if (ref($d) eq 'HASH') { return { map { &sc_bytes($_) => &sc_bytes($d->{$_}) } keys %$d }; }
if (ref($d) eq 'ARRAY') { return [ map { &sc_bytes($_) } @$d ]; }
my $s = $d;	# a copy: numbers must stay numbers
return $d if (!defined($d) || ref($d) || $s !~ /[^\x00-\x7f]/);
# written by version 1.0 from a form: already UTF-8, encoded twice
my $c = $s;
return $s if (utf8::downgrade($s, 1) && utf8::downgrade($c, 1) && utf8::decode($c));
utf8::encode($s);
return $s;
}

sub sc_write_file
{
my ($file, $data, $mode) = @_;
my $tmp = "$file.tmp.$$";
open(my $fh, '>', $tmp) || return "$tmp: $!";
chmod($mode, $tmp) if (defined($mode));
binmode($fh);
print $fh $data;
close($fh) || return "$tmp: $!";
rename($tmp, $file) || return "$file: $!";
return undef;
}

sub sc_read_file
{
my ($file) = @_;
open(my $fh, '<', $file) || return undef;
binmode($fh);
local $/;
my $d = <$fh>;
close($fh);
return $d;
}

sub sc_log
{
my ($msg) = @_;
if (open(my $fh, '>>', &sc_log_file())) {
	print $fh POSIX::strftime('%Y-%m-%d %H:%M:%S', localtime()), " $msg\n";
	close($fh);
	}
}

sub sc_tail_log
{
my ($n) = @_;
open(my $fh, '<', &sc_log_file()) || return ();
my @l = <$fh>;
close($fh);
return @l > $n ? @l[-$n .. -1] : @l;
}

# ---------------------------------------------------------------------
# HTTP client: HTTP::Tiny when it can do TLS, curl otherwise
# ---------------------------------------------------------------------

sub sc_http
{
my ($method, $url, $headers, $body) = @_;
$headers ||= {};
my $verify = $config{'pocketid_insecure'} ? 0 : 1;
require HTTP::Tiny;
if ($url !~ /^https:/i || HTTP::Tiny->can_ssl()) {
	my $ua = HTTP::Tiny->new(timeout => 20, verify_SSL => $verify,
				 agent => 'webmin-pocketid-saml/1.0');
	my $r = $ua->request($method, $url, { headers => $headers,
					      defined($body) ? (content => $body) : () });
	return ($r->{'status'}, $r->{'content'}) if ($r->{'status'} != 599);
	return (599, $r->{'content'});
	}
my $curl = 'curl';
my $tmp = File::Temp->new();
my @cmd = ($curl, '-sS', '-m', '20', '-X', $method, '-o', $tmp->filename,
	   '-w', '%{http_code}');
push(@cmd, '-k') if (!$verify);
foreach my $h (sort keys %$headers) {
	push(@cmd, '-H', "$h: $headers->{$h}");
	}
my $bodyfile;
if (defined($body)) {
	$bodyfile = File::Temp->new();
	binmode($bodyfile);
	print $bodyfile $body;
	close($bodyfile);
	push(@cmd, '--data-binary', '@' . $bodyfile->filename);
	}
push(@cmd, $url);
local $SIG{'CHLD'} = 'DEFAULT';
my $pid = open(my $ph, '-|');
return (599, "fork: $!") if (!defined($pid));
if (!$pid) {
	open(STDERR, '>&', \*STDOUT);
	exec(@cmd) || exit(127);
	}
my $out = do { local $/; <$ph> };
close($ph);
my $code = $out =~ /(\d{3})\s*$/ ? $1 : 599;
return ($code, $code == 599 || $code == 0 ? $out : (&sc_read_file($tmp->filename) // ''));
}

# ---------------------------------------------------------------------
# Pocket ID REST API
# ---------------------------------------------------------------------

sub pid_api
{
my ($method, $path, $data) = @_;
my $base = &sc_pocketid_url();
return (undef, "Pocket ID URL is not set") if (!$base);
return (undef, "Pocket ID API key is not set") if (!$config{'pocketid_api_key'});
my %h = ('X-API-KEY' => $config{'pocketid_api_key'}, 'Accept' => 'application/json');
my $body;
if (defined($data)) {
	$h{'Content-Type'} = 'application/json';
	$body = &sc_json_encode($data);
	}
my ($code, $content) = &sc_http($method, $base . $path, \%h, $body);
my $json;
if (defined($content) && $content =~ /^\s*[\{\[]/) {
	$json = eval { &sc_json_decode($content) };
	}
if ($code < 200 || $code > 299) {
	my $msg = ref($json) eq 'HASH' && $json->{'error'} ? $json->{'error'} : ($content // '');
	$msg = substr($msg, 0, 300);
	return (undef, "HTTP $code: $msg");
	}
return ($json // {}, undef);
}

sub pid_get_client
{
my ($id) = @_;
return &pid_api('GET', '/api/oidc/clients/' . &sc_urlencode($id));
}

# Creates the OIDC client the bridge logs in with and returns
# ($client, $secret, $err). Newer Pocket ID versions return the secret in
# the create response, older ones need a separate call.
sub pid_create_client
{
my ($name, $groups) = @_;
my $data = {
	'name' => $name,
	'callbackURLs' => [ &sc_callback_url() ],
	'logoutCallbackURLs' => [],
	'isPublic' => JSON::PP::false,
	'pkceEnabled' => JSON::PP::true,
	'requiresReauthentication' => JSON::PP::false,
	'isGroupRestricted' => ($groups && @$groups ? JSON::PP::true : JSON::PP::false),
	'launchURL' => &sc_sso_url(),
	};
my ($c, $err) = &pid_api('POST', '/api/oidc/clients', $data);
return (undef, undef, $err) if ($err);
return (undef, undef, "unexpected response from Pocket ID") if (!$c->{'id'});
my $secret = ref($c->{'createdSecret'}) eq 'HASH' ? $c->{'createdSecret'}->{'secret'} : undef;
if (!$secret) {
	($secret, $err) = &pid_new_secret($c->{'id'});
	return ($c, undef, $err) if ($err);
	}
if ($groups && @$groups) {
	my (undef, $gerr) = &pid_set_groups($c->{'id'}, $groups);
	return ($c, $secret, $gerr) if ($gerr);
	}
return ($c, $secret, undef);
}

sub pid_new_secret
{
my ($id) = @_;
my ($r, $err) = &pid_api('POST', '/api/oidc/clients/' . &sc_urlencode($id) . '/secrets', {});
if ($err && $err =~ /^HTTP 404/) {
	# Pocket ID before multiple secrets
	($r, $err) = &pid_api('POST', '/api/oidc/clients/' . &sc_urlencode($id) . '/secret');
	}
return (undef, $err) if ($err);
my $s = $r->{'secret'};
return (undef, "no secret in Pocket ID response") if (!$s);
return ($s, undef);
}

sub pid_list_groups
{
my @all;
for (my $page = 1; $page <= 50; $page++) {
	my ($r, $err) = &pid_api('GET', "/api/user-groups?pagination%5Blimit%5D=100&pagination%5Bpage%5D=$page");
	return (undef, $err) if ($err);
	my $d = ref($r) eq 'HASH' ? $r->{'data'} : $r;
	push(@all, @{$d || []});
	last if (ref($r) ne 'HASH' || !$r->{'pagination'} ||
		 $page >= ($r->{'pagination'}->{'totalPages'} || 1));
	}
return ([ sort { lc($a->{'name'}) cmp lc($b->{'name'}) } @all ], undef);
}

sub pid_set_groups
{
my ($id, $groups) = @_;
my $path = '/api/oidc/clients/' . &sc_urlencode($id);
my ($c, $err) = &pid_get_client($id);
return (undef, $err) if ($err);
my $want = @$groups ? 1 : 0;
my $has = $c->{'isGroupRestricted'} ? 1 : 0;
if ($want != $has) {
	(undef, $err) = &pid_update_client($c, { 'isGroupRestricted' => $want ? JSON::PP::true : JSON::PP::false });
	return (undef, $err) if ($err);
	}
return &pid_api('PUT', "$path/allowed-user-groups", { 'userGroupIds' => [ @$groups ] });
}

# PUT needs the complete client, so the current one is sent back with the
# changed fields replaced.
sub pid_update_client
{
my ($c, $changes) = @_;
my %u;
foreach my $k (qw(name notes callbackURLs logoutCallbackURLs backchannelLogoutURL
		  isPublic pkceEnabled requiresReauthentication
		  requiresPushedAuthorizationRequests skipConsent launchURL hasLogo
		  hasDarkLogo isGroupRestricted accessTokenDurationMinutes
		  refreshTokenDurationMinutes claimMappingPolicyId disabled credentials)) {
	$u{$k} = $c->{$k} if (exists($c->{$k}));
	}
delete($u{'backchannelLogoutURL'}) if (!$u{'backchannelLogoutURL'});
delete($u{'claimMappingPolicyId'}) if (!$u{'claimMappingPolicyId'});
foreach my $k (qw(accessTokenDurationMinutes refreshTokenDurationMinutes)) {
	delete($u{$k}) if (!$u{$k});
	}
%u = (%u, %$changes);
return &pid_api('PUT', '/api/oidc/clients/' . &sc_urlencode($c->{'id'}), \%u);
}

# Makes sure the client's callback URL matches the current base URL
sub pid_sync_callback
{
my ($c, $err) = &pid_get_client($config{'client_id'});
return $err if ($err);
my $cb = &sc_callback_url();
(undef, $err) = &pid_update_client($c, { 'callbackURLs' => [ $cb ],
					 'launchURL' => &sc_sso_url() });
return $err;
}

sub pid_delete_client
{
my ($id) = @_;
my (undef, $err) = &pid_api('DELETE', '/api/oidc/clients/' . &sc_urlencode($id));
return $err;
}

# ---------------------------------------------------------------------
# OIDC (bridge side)
# ---------------------------------------------------------------------

our $DISCOVERY;
our $DISCOVERY_TIME = 0;

sub oidc_discovery
{
return ($DISCOVERY, undef) if ($DISCOVERY && time() - $DISCOVERY_TIME < 3600);
my $base = &sc_pocketid_url();
return (undef, "Pocket ID URL is not set") if (!$base);
my ($code, $content) = &sc_http('GET', "$base/.well-known/openid-configuration",
				{ 'Accept' => 'application/json' });
return (undef, "discovery: HTTP $code") if ($code != 200);
my $d = eval { &sc_json_decode($content) };
return (undef, "discovery: invalid JSON") if (!$d || !$d->{'authorization_endpoint'});
$DISCOVERY = $d;
$DISCOVERY_TIME = time();
return ($d, undef);
}

# Returns the authorize URL for a new login and stores the pending state
sub oidc_start
{
my ($pending) = @_;
my ($d, $err) = &oidc_discovery();
return (undef, $err) if ($err);
my $state = &sc_random_hex(24);
my $nonce = &sc_random_hex(16);
my $verifier = &sc_random_hex(32);
my $challenge = &sc_b64url(Digest::SHA::sha256($verifier));
$pending->{'nonce'} = $nonce;
$pending->{'verifier'} = $verifier;
$pending->{'created'} = time();
$err = &state_put($state, $pending);
return (undef, $err) if ($err);
my $scope = $config{'oidc_scope'} || 'openid profile email groups';
my %p = ('client_id' => $config{'client_id'},
	 'redirect_uri' => &sc_callback_url(),
	 'response_type' => 'code',
	 'scope' => $scope,
	 'state' => $state,
	 'nonce' => $nonce,
	 'code_challenge' => $challenge,
	 'code_challenge_method' => 'S256');
$p{'prompt'} = 'login' if ($pending->{'force_authn'});
my $url = $d->{'authorization_endpoint'};
$url .= ($url =~ /\?/ ? '&' : '?') .
	join('&', map { $_ . '=' . &sc_urlencode($p{$_}) } sort keys %p);
return ($url, undef);
}

# Completes the code flow: returns ($pending, $user, $err).
# The ID token comes directly from the token endpoint over TLS, so (OIDC
# Core 3.1.3.7) its claims are checked but its signature need not be.
sub oidc_finish
{
my ($q) = @_;
my $pending = $q->{'state'} ? &state_take($q->{'state'}) : undef;
return (undef, undef, "unknown or expired login state") if (!$pending);
return ($pending, undef, "Pocket ID: " . ($q->{'error_description'} || $q->{'error'}))
	if ($q->{'error'});
return ($pending, undef, "no authorization code") if (!$q->{'code'});
my ($d, $err) = &oidc_discovery();
return ($pending, undef, $err) if ($err);
return ($pending, undef, "issuer mismatch") if ($q->{'iss'} && $q->{'iss'} ne $d->{'issuer'});
my $form = join('&', map { $_->[0] . '=' . &sc_urlencode($_->[1]) } (
	[ 'grant_type', 'authorization_code' ],
	[ 'code', $q->{'code'} ],
	[ 'redirect_uri', &sc_callback_url() ],
	[ 'code_verifier', $pending->{'verifier'} ],
	[ 'client_id', $config{'client_id'} ],
	[ 'client_secret', $config{'client_secret'} ]));
my $basic = MIME::Base64::encode_base64(&sc_urlencode($config{'client_id'}) . ':' .
					&sc_urlencode($config{'client_secret'}), '');
my ($code, $content) = &sc_http('POST', $d->{'token_endpoint'},
	{ 'Content-Type' => 'application/x-www-form-urlencoded',
	  'Accept' => 'application/json',
	  'Authorization' => "Basic $basic" }, $form);
my $tok = eval { &sc_json_decode($content) } || {};
return ($pending, undef, "token endpoint: HTTP $code " . ($tok->{'error_description'} || $tok->{'error'} || ''))
	if ($code != 200 || !$tok->{'id_token'});
my @parts = split(/\./, $tok->{'id_token'});
my $claims = eval { &sc_json_decode(&sc_b64url_decode($parts[1] || '')) };
return ($pending, undef, "invalid ID token") if (!$claims);
my $aud = ref($claims->{'aud'}) eq 'ARRAY' ? $claims->{'aud'} : [ $claims->{'aud'} ];
return ($pending, undef, "ID token: wrong audience")
	if (!grep { defined($_) && $_ eq $config{'client_id'} } @$aud);
return ($pending, undef, "ID token: wrong issuer") if (($claims->{'iss'} || '') ne $d->{'issuer'});
return ($pending, undef, "ID token: nonce mismatch") if (($claims->{'nonce'} || '') ne $pending->{'nonce'});
return ($pending, undef, "ID token expired") if (($claims->{'exp'} || 0) < time() - 120);
my %user = %$claims;
if ($d->{'userinfo_endpoint'} && $tok->{'access_token'}) {
	my ($uc, $ucontent) = &sc_http('GET', $d->{'userinfo_endpoint'},
		{ 'Authorization' => "Bearer $tok->{'access_token'}", 'Accept' => 'application/json' });
	my $ui = $uc == 200 ? eval { &sc_json_decode($ucontent) } : undef;
	if ($ui && ($ui->{'sub'} || '') eq ($claims->{'sub'} || '')) {
		%user = (%user, %$ui);
		}
	}
return ($pending, \%user, undef);
}

# User ID sent to the service provider (NameID and uid attribute)
sub oidc_user_id
{
my ($user, $sp) = @_;
my $src = ($sp && $sp->{'uid_claim'}) || $config{'uid_claim'} || 'preferred_username';
my $v;
if ($src eq 'email_local') {
	$v = $user->{'email'};
	$v =~ s/\@.*$// if (defined($v));
	}
else {
	$v = $user->{$src};
	}
$v = $user->{'preferred_username'} if (!defined($v) || $v eq '');
$v = $user->{'sub'} if (!defined($v) || $v eq '');
return $v;
}

# ---------------------------------------------------------------------
# Pending login state (one file per login, removed when used)
# ---------------------------------------------------------------------

sub state_put
{
my ($id, $data) = @_;
my $dir = &sc_state_dir();
mkdir($dir, 0700) if (!-d $dir);
&state_cleanup();
return &sc_write_file("$dir/$id", &sc_json_encode($data), 0600);
}

sub state_take
{
my ($id) = @_;
return undef if ($id !~ /^[0-9a-f]{16,64}$/);
my $file = &sc_state_dir() . "/$id";
my $d = &sc_read_file($file);
return undef if (!defined($d));
unlink($file);
my $s = eval { &sc_json_decode($d) };
return undef if (!$s || time() - ($s->{'created'} || 0) > 900);
return $s;
}

sub state_cleanup
{
my $dir = &sc_state_dir();
opendir(my $dh, $dir) || return;
foreach my $f (readdir($dh)) {
	next if ($f !~ /^[0-9a-f]+$/);
	my @st = stat("$dir/$f");
	unlink("$dir/$f") if (@st && $st[9] < time() - 900);
	}
closedir($dh);
}

# ---------------------------------------------------------------------
# Signing certificate
# ---------------------------------------------------------------------

sub sc_openssl { return $config{'openssl'} || 'openssl'; }

sub cert_exists { return -r &sc_key_file() && -r &sc_cert_file() ? 1 : 0; }

sub sc_run
{
my (@cmd) = @_;
# the bridge ignores SIGCHLD; without a handler close() cannot get the exit code
local $SIG{'CHLD'} = 'DEFAULT';
my $pid = open(my $ph, '-|');
return (127, "fork: $!") if (!defined($pid));
if (!$pid) {
	open(STDERR, '>&', \*STDOUT);
	exec(@cmd) || exit(127);
	}
my $out = do { local $/; <$ph> };
close($ph);
return ($? >> 8, $out // '');
}

# Creates a new self-signed signing certificate, like the token-signing
# certificate of AD FS. The old one is kept as signing.crt.old.
sub cert_generate
{
my ($cn, $years, $bits) = @_;
$years ||= 10;
$bits ||= 3072;
$cn =~ s/[^\w .\-]//g;
$cn ||= 'Pocket ID SAML Signing';
my $dir = &sc_config_dir();
my $key = "$dir/signing.key.new";
my $crt = "$dir/signing.crt.new";
my ($rc, $out) = &sc_run(&sc_openssl(), 'req', '-x509', '-newkey', "rsa:$bits", '-sha256',
			 '-nodes', '-keyout', $key, '-out', $crt,
			 '-days', int($years * 365.25), '-subj', "/CN=$cn");
if ($rc || !-s $crt) {
	unlink($key, $crt);
	return "openssl: $out";
	}
chmod(0600, $key);
if (-r &sc_cert_file()) {
	rename(&sc_cert_file(), &sc_cert_file() . '.old');
	rename(&sc_key_file(), &sc_key_file() . '.old');
	}
rename($key, &sc_key_file()) || return "$key: $!";
rename($crt, &sc_cert_file()) || return "$crt: $!";
return undef;
}

# Base64 body of the certificate, as it goes into X509Certificate
sub cert_b64
{
my $pem = &sc_read_file(&sc_cert_file()) // '';
return '' if ($pem !~ /-----BEGIN CERTIFICATE-----(.*?)-----END CERTIFICATE-----/s);
my $b = $1;
$b =~ s/\s+//g;
return $b;
}

sub cert_info
{
return undef if (!&cert_exists());
my ($rc, $out) = &sc_run(&sc_openssl(), 'x509', '-in', &sc_cert_file(), '-noout',
			 '-subject', '-enddate', '-startdate', '-serial');
return undef if ($rc);
my %i;
$i{'subject'} = $1 if ($out =~ /subject\s*=\s*(.*)/);
$i{'not_after'} = $1 if ($out =~ /notAfter=(.*)/);
$i{'not_before'} = $1 if ($out =~ /notBefore=(.*)/);
$i{'serial'} = $1 if ($out =~ /serial=(.*)/);
my $der = MIME::Base64::decode_base64(&cert_b64());
$i{'sha1'} = join(':', unpack('(A2)*', uc(Digest::SHA::sha1_hex($der))));
$i{'sha256'} = join(':', unpack('(A2)*', uc(Digest::SHA::sha256_hex($der))));
return \%i;
}

# ---------------------------------------------------------------------
# XML signature with xmlsec1
# ---------------------------------------------------------------------

sub sc_xmlsec { return $config{'xmlsec1'} || 'xmlsec1'; }

sub sig_template
{
my ($id) = @_;
return '<ds:Signature xmlns:ds="http://www.w3.org/2000/09/xmldsig#">' .
       '<ds:SignedInfo>' .
       '<ds:CanonicalizationMethod Algorithm="http://www.w3.org/2001/10/xml-exc-c14n#"/>' .
       '<ds:SignatureMethod Algorithm="http://www.w3.org/2001/04/xmldsig-more#rsa-sha256"/>' .
       '<ds:Reference URI="#' . $id . '">' .
       '<ds:Transforms>' .
       '<ds:Transform Algorithm="http://www.w3.org/2000/09/xmldsig#enveloped-signature"/>' .
       '<ds:Transform Algorithm="http://www.w3.org/2001/10/xml-exc-c14n#"/>' .
       '</ds:Transforms>' .
       '<ds:DigestMethod Algorithm="http://www.w3.org/2001/04/xmlenc#sha256"/>' .
       '<ds:DigestValue></ds:DigestValue>' .
       '</ds:Reference>' .
       '</ds:SignedInfo>' .
       '<ds:SignatureValue></ds:SignatureValue>' .
       '<ds:KeyInfo><ds:X509Data/></ds:KeyInfo>' .
       '</ds:Signature>';
}

# Signs the first ds:Signature template in $xml. $idattr is the
# namespace-qualified element whose ID attribute the reference points to.
sub xml_sign
{
my ($xml, $idattr) = @_;
return (undef, "no signing certificate") if (!&cert_exists());
my $in = File::Temp->new(SUFFIX => '.xml');
binmode($in);
print $in $xml;
close($in);
my $out = File::Temp->new(SUFFIX => '.xml');
close($out);
my ($rc, $msg) = &sc_run(&sc_xmlsec(), '--sign', '--privkey-pem', &sc_key_file() . ',' . &sc_cert_file(),
			 '--id-attr:ID', $idattr, '--output', $out->filename, $in->filename);
return (undef, "xmlsec1: $msg") if ($rc);
my $signed = &sc_read_file($out->filename);
return (undef, "xmlsec1 produced no output") if (!$signed);
return ($signed, undef);
}

# Verification, used by the self test
sub xml_verify
{
my ($xml, $idattr) = @_;
my $in = File::Temp->new(SUFFIX => '.xml');
binmode($in);
print $in $xml;
close($in);
my ($rc, $msg) = &sc_run(&sc_xmlsec(), '--verify', '--pubkey-cert-pem', &sc_cert_file(),
			 '--id-attr:ID', $idattr, $in->filename);
return $rc ? "xmlsec1: $msg" : undef;
}

# ---------------------------------------------------------------------
# Service providers (relying party trusts)
# ---------------------------------------------------------------------

sub sp_list
{
my $d = &sc_read_file(&sc_sp_file());
my $l = defined($d) ? eval { &sc_json_decode($d) } : undef;
return ref($l) eq 'ARRAY' ? $l : [];
}

sub sp_save_all
{
my ($list) = @_;
return &sc_write_file(&sc_sp_file(), JSON::PP->new->canonical->pretty->encode($list), 0600);
}

sub sp_get
{
my ($id) = @_;
foreach my $sp (@{&sp_list()}) {
	return $sp if ($sp->{'id'} eq $id);
	}
return undef;
}

sub sp_by_entity
{
my ($entity) = @_;
foreach my $sp (@{&sp_list()}) {
	return $sp if ($sp->{'entity_id'} eq $entity);
	}
return undef;
}

# Adds or replaces (same id, or same entity ID for new ones) a service provider
sub sp_store
{
my ($sp) = @_;
my $list = &sp_list();
my @rest;
my $replaced = 0;
foreach my $o (@$list) {
	if (($sp->{'id'} && $o->{'id'} eq $sp->{'id'}) ||
	    (!$sp->{'id'} && $o->{'entity_id'} eq $sp->{'entity_id'})) {
		# keep settings that come from the UI, not from metadata
		my $import = !$sp->{'id'};
		$sp->{'id'} ||= $o->{'id'};
		foreach my $k (qw(name nameid_format sign_mode uid_claim required_group enabled)) {
			$sp->{$k} = $o->{$k} if (($import || !exists($sp->{$k})) && exists($o->{$k}));
			}
		push(@rest, $sp);
		$replaced = 1;
		}
	else {
		push(@rest, $o);
		}
	}
if (!$replaced) {
	$sp->{'id'} ||= &sc_random_hex(8);
	push(@rest, $sp);
	}
&sp_defaults($sp);
return &sp_save_all(\@rest);
}

sub sp_defaults
{
my ($sp) = @_;
$sp->{'nameid_format'} ||= 'transient';
$sp->{'sign_mode'} ||= 'assertion';
$sp->{'enabled'} = 1 if (!exists($sp->{'enabled'}));
$sp->{'acs'} ||= [];
$sp->{'name'} ||= $sp->{'entity_id'};
}

sub sp_delete
{
my ($id) = @_;
return &sp_save_all([ grep { $_->{'id'} ne $id } @{&sp_list()} ]);
}

# Assertion consumer service for a request: the requested URL must be one
# of the SP's registered ones; otherwise index or default.
sub sp_acs
{
my ($sp, $url, $index) = @_;
my @acs = @{$sp->{'acs'} || []};
if (defined($url) && $url ne '') {
	foreach my $a (@acs) {
		return $a if ($a->{'url'} eq $url);
		}
	return undef;
	}
if (defined($index) && $index ne '') {
	foreach my $a (@acs) {
		return $a if (defined($a->{'index'}) && $a->{'index'} eq $index);
		}
	}
my @post = grep { ($_->{'binding'} || $B_POST) eq $B_POST } @acs;
foreach my $a (@post) {
	return $a if ($a->{'default'});
	}
return $post[0];
}

# Parses SP metadata (single EntityDescriptor or EntitiesDescriptor) into
# a list of SP hashes. Only the elements the bridge needs are read.
sub sp_parse_metadata
{
my ($xml) = @_;
my @sps;
$xml =~ s/<!--.*?-->//gs;
while ($xml =~ /<((?:\w+:)?)EntityDescriptor\b([^>]*)>(.*?)<\/\1EntityDescriptor>/gs) {
	my ($attrs, $body) = ($2, $3);
	my %a = &xml_attrs($attrs);
	next if (!$a{'entityID'});
	next if ($body !~ /<(?:\w+:)?SPSSODescriptor\b/);
	my $sp = { 'entity_id' => $a{'entityID'}, 'acs' => [] };
	my $host = $a{'entityID'};
	$host =~ s/^\w+:\/\///;
	$host =~ s/[\/:].*$//;
	$sp->{'name'} = $host || $a{'entityID'};
	while ($body =~ /<(?:\w+:)?AssertionConsumerService\b([^>]*?)\/?>/gs) {
		my %c = &xml_attrs($1);
		next if (!$c{'Location'});
		push(@{$sp->{'acs'}}, { 'url' => $c{'Location'},
					'binding' => $c{'Binding'} || $B_POST,
					'index' => $c{'index'},
					'default' => &xml_true($c{'isDefault'}) ? 1 : 0 });
		}
	while ($body =~ /<(?:\w+:)?SingleLogoutService\b([^>]*?)\/?>/gs) {
		my %c = &xml_attrs($1);
		next if (!$c{'Location'});
		if (!$sp->{'slo_url'} || ($c{'Binding'} || '') eq $B_POST) {
			# the bridge only ever sends responses there
			$sp->{'slo_url'} = $c{'ResponseLocation'} || $c{'Location'};
			$sp->{'slo_binding'} = $c{'Binding'} || $B_POST;
			}
		}
	if ($body =~ /<(?:\w+:)?SPSSODescriptor\b([^>]*)>/) {
		my %d = &xml_attrs($1);
		$sp->{'want_assertions_signed'} = &xml_true($d{'WantAssertionsSigned'}) ? 1 : 0;
		$sp->{'authn_requests_signed'} = &xml_true($d{'AuthnRequestsSigned'}) ? 1 : 0;
		}
	# signing certificates, for signed requests
	my ($role) = $body =~ /(<((?:\w+:)?)SPSSODescriptor\b.*?<\/\2SPSSODescriptor>)/s;
	$sp->{'certs'} = [];
	while (($role || '') =~ /<((?:\w+:)?)KeyDescriptor\b([^>]*)>(.*?)<\/\1KeyDescriptor>/gs) {
		my ($kd, %k) = ($3, &xml_attrs($2));
		next if (($k{'use'} || 'signing') ne 'signing');
		while ($kd =~ /<(?:\w+:)?X509Certificate\b[^>]*>([^<]+)</g) {
			(my $b = $1) =~ s/\s+//g;
			push(@{$sp->{'certs'}}, $b) if (!grep { $_ eq $b } @{$sp->{'certs'}});
			}
		}
	if ($body =~ /<(?:\w+:)?NameIDFormat>\s*([^<]+?)\s*<\//) {
		my $f = $1;
		foreach my $k (keys %NAMEID) {
			$sp->{'nameid_format'} = $k if ($NAMEID{$k} eq $f);
			}
		}
	# CUCM: one metadata file per node, entity ID = node FQDN
	$sp->{'name'} = "CUCM $sp->{'name'}" if ($body =~ /\/ssosp\/saml\/SSO/i);
	push(@sps, $sp);
	}
return \@sps;
}

# Reads SP metadata from an uploaded file: XML or a ZIP archive with XML
# files (CUCM exports "SPMetadata*.zip" for per-node SSO).
sub sp_parse_upload
{
my ($data) = @_;
return [] if (!defined($data) || $data eq '');
if (substr($data, 0, 2) eq 'PK') {
	require IO::Uncompress::Unzip;
	my @sps;
	my $z = IO::Uncompress::Unzip->new(\$data) || return [];
	my $status = 1;
	while ($status > 0) {
		my $name = $z->getHeaderInfo()->{'Name'} || '';
		my $content = '';
		my $buf;
		while (($status = $z->read($buf)) > 0) {
			$content .= $buf;
			}
		push(@sps, @{&sp_parse_metadata($content)}) if ($name =~ /\.xml$/i);
		last if ($status < 0);
		$status = $z->nextStream();
		}
	return \@sps;
	}
return &sp_parse_metadata($data);
}

# xs:boolean is "true" or "1"
sub xml_true { return defined($_[0]) && $_[0] =~ /^\s*(true|1)\s*$/ ? 1 : 0; }

sub xml_attrs
{
my ($s) = @_;
my %a;
while ($s =~ /([\w:.\-]+)\s*=\s*("([^"]*)"|'([^']*)')/g) {
	my ($k, $v) = ($1, defined($3) ? $3 : $4);
	$k =~ s/^\w+://;
	$a{$k} = &sc_xml_unescape($v);
	}
return %a;
}

# ---------------------------------------------------------------------
# SAML protocol messages
# ---------------------------------------------------------------------

# SAMLRequest of the HTTP-Redirect binding is deflated, POST is not
sub saml_decode
{
my ($b64, $redirect) = @_;
my $raw = MIME::Base64::decode_base64($b64 // '');
return undef if ($raw eq '');
if ($redirect || $raw !~ /^\s*</) {
	require IO::Uncompress::RawInflate;
	my $xml;
	if (IO::Uncompress::RawInflate::rawinflate(\$raw => \$xml)) {
		return $xml;
		}
	return $raw =~ /^\s*</ ? $raw : undef;
	}
return $raw;
}

sub saml_parse_request
{
my ($xml) = @_;
return undef if (!$xml);
$xml =~ s/<!--.*?-->//gs;
my %r;
if ($xml =~ /<((?:\w+:)?)(AuthnRequest|LogoutRequest)\b([^>]*)>/s) {
	$r{'type'} = $2;
	my %a = &xml_attrs($3);
	$r{'id'} = $a{'ID'};
	$r{'acs_url'} = $a{'AssertionConsumerServiceURL'};
	$r{'acs_index'} = $a{'AssertionConsumerServiceIndex'};
	$r{'binding'} = $a{'ProtocolBinding'};
	$r{'force_authn'} = &xml_true($a{'ForceAuthn'}) ? 1 : 0;
	$r{'is_passive'} = &xml_true($a{'IsPassive'}) ? 1 : 0;
	$r{'destination'} = $a{'Destination'};
	}
else {
	return undef;
	}
$r{'issuer'} = &sc_xml_unescape($1) if ($xml =~ /<(?:\w+:)?Issuer\b[^>]*>\s*([^<]+?)\s*<\//s);
$r{'nameid'} = &sc_xml_unescape($1) if ($xml =~ /<(?:\w+:)?NameID\b[^>]*>\s*([^<]+?)\s*<\//s);
$r{'session_index'} = &sc_xml_unescape($1)
	if ($xml =~ /<(?:\w+:)?SessionIndex\b[^>]*>\s*([^<]+?)\s*<\//s);
return undef if (!$r{'id'} || $r{'id'} !~ /^[\w.\-]+$/);
return \%r;
}

# Checks the signature of a request against the certificates from the SP's
# metadata, as AD FS does: a signature that is there must be valid; it may
# only be missing if the metadata does not announce signed requests.
# Without certificates (trust entered by hand) nothing can be checked.
# $query is the raw query string of the HTTP-Redirect binding, undef for
# HTTP-POST. Returns an error message or undef.
sub saml_check_signature
{
my ($sp, $req, $xml, $query) = @_;
my @certs = @{$sp->{'certs'} || []};
return undef if (!@certs);
my %raw = map { /^([^=]*)=(.*)$/s ? ($1 => $2) : () } split(/&/, $query || '');
my $signed = defined($query) ? defined($raw{'Signature'}) : $xml =~ /<(?:\w+:)?Signature\b/;
if (!$signed) {
	return $sp->{'authn_requests_signed'} && $req->{'type'} eq 'AuthnRequest'
		? "request is not signed" : undef;
	}
my $tmp = File::Temp->newdir();
my @check;
if (defined($query)) {
	my $alg = &sc_urldecode($raw{'SigAlg'});
	my $md = $alg =~ /#rsa-(sha1|sha256|sha384|sha512)$/ ? $1 : undef;
	return "unsupported signature algorithm $alg" if (!$md);
	# signed is the query string exactly as the SP encoded it
	&sc_write_file("$tmp/data", join('&', map { "$_=$raw{$_}" }
		grep { defined($raw{$_}) } ('SAMLRequest', 'RelayState', 'SigAlg')));
	&sc_write_file("$tmp/sig", MIME::Base64::decode_base64(&sc_urldecode($raw{'Signature'})));
	@check = (&sc_openssl(), 'dgst', "-$md", '-verify', "$tmp/key", '-signature', "$tmp/sig", "$tmp/data");
	}
else {
	# the signature must cover the request itself, not something inside it
	my @ref = $xml =~ /<(?:\w+:)?Reference\b[^>]*\bURI\s*=\s*["']([^"']*)["']/g;
	my @req = $xml =~ /<(?:\w+:)?$req->{'type'}\b/g;
	return "signature does not cover the request"
		if (@ref != 1 || $ref[0] ne "#$req->{'id'}" || @req != 1);
	# only the certificate from the metadata counts, not one in the message
	$xml =~ s/<((?:\w+:)?)KeyInfo\b.*?<\/\1KeyInfo>//gs;
	$xml =~ s/(<\/(?:\w+:)?SignatureValue>)/$1<KeyInfo xmlns="$NS_DS"><KeyName>sp<\/KeyName><\/KeyInfo>/;
	&sc_write_file("$tmp/data", $xml);
	@check = (&sc_xmlsec(), '--verify', '--pubkey-pem:sp', "$tmp/key",
		  '--id-attr:ID', "$NS_SAMLP:$req->{'type'}", "$tmp/data");
	}
foreach my $c (@certs) {
	my $pem = join("\n", unpack('(A64)*', $c));
	&sc_write_file("$tmp/crt", "-----BEGIN CERTIFICATE-----\n$pem\n-----END CERTIFICATE-----\n");
	my ($rc, $key) = &sc_run(&sc_openssl(), 'x509', '-in', "$tmp/crt", '-noout', '-pubkey');
	next if ($rc);
	&sc_write_file("$tmp/key", $key);
	($rc) = &sc_run(@check);
	return undef if (!$rc);
	}
return "signature is not valid";
}

sub saml_attribute
{
my ($name, $format, @values) = @_;
my $x = '<saml:Attribute Name="' . &sc_xml_escape($name) . '"' .
	($format ? ' NameFormat="' . $format . '"' : '') . '>';
foreach my $v (@values) {
	$x .= '<saml:AttributeValue>' . &sc_xml_escape($v) . '</saml:AttributeValue>';
	}
return $x . '</saml:Attribute>';
}

# Builds and signs a SAML Response for $sp. $req is the parsed
# AuthnRequest (undef for IdP-initiated logins), $acs the target endpoint,
# $user the OIDC claims. On error $status is a SAML status code suffix
# (e.g. Responder) and no assertion is included.
sub saml_build_response
{
my ($sp, $req, $acs, $user, $status, $status_msg) = @_;
my $now = time();
my $issuer = &sc_xml_escape(&sc_entity_id());
my $rid = &sc_new_id();
my $aid = &sc_new_id();
my $in_resp = $req && $req->{'id'} ? ' InResponseTo="' . &sc_xml_escape($req->{'id'}) . '"' : '';
my $dest = &sc_xml_escape($acs->{'url'});
my $lifetime = ($config{'assertion_minutes'} || 60) * 60;
my $sess = ($config{'session_hours'} || 8) * 3600;

my $assertion = '';
if (!$status) {
	my $uid = &oidc_user_id($user, $sp);
	my $fmt = $NAMEID{$sp->{'nameid_format'} || 'transient'} || $NAMEID{'transient'};
	my $nameid_val = $uid;
	$nameid_val = $user->{'email'} || $uid if (($sp->{'nameid_format'} || '') eq 'email');
	my $qual = ($sp->{'nameid_format'} || 'transient') =~ /^(transient|persistent)$/
		? ' NameQualifier="' . $issuer . '" SPNameQualifier="' . &sc_xml_escape($sp->{'entity_id'}) . '"'
		: '';
	my @groups = ref($user->{'groups'}) eq 'ARRAY' ? @{$user->{'groups'}} : ();
	my %vals = (
		'uid' => [ $uid ],
		'mail' => [ $user->{'email'} ],
		'givenName' => [ $user->{'given_name'} ],
		'sn' => [ $user->{'family_name'} ],
		'displayName' => [ $user->{'name'} || $user->{'display_name'} ],
		'groups' => [ @groups ],
		);
	my $attrs = '';
	foreach my $c (@CLAIMS) {
		my @v = grep { defined($_) && $_ ne '' } @{$vals{$c->[0]}};
		next if (!@v);
		$attrs .= &saml_attribute($c->[0], 'urn:oasis:names:tc:SAML:2.0:attrname-format:unspecified', @v);
		$attrs .= &saml_attribute($c->[1], 'urn:oasis:names:tc:SAML:2.0:attrname-format:uri', @v)
			if (!$config{'short_claims_only'});
		}
	my $auth_time = $user->{'auth_time'} && $user->{'auth_time'} =~ /^\d+$/ ? $user->{'auth_time'} : $now;
	$assertion =
	  '<saml:Assertion xmlns:saml="' . $NS_SAML . '" ID="' . $aid . '" IssueInstant="' . &sc_saml_time($now) . '" Version="2.0">' .
	  '<saml:Issuer>' . $issuer . '</saml:Issuer>' .
	  '<saml:Subject>' .
	  '<saml:NameID Format="' . $fmt . '"' . $qual . '>' . &sc_xml_escape($nameid_val) . '</saml:NameID>' .
	  '<saml:SubjectConfirmation Method="urn:oasis:names:tc:SAML:2.0:cm:bearer">' .
	  '<saml:SubjectConfirmationData' . $in_resp . ' NotOnOrAfter="' . &sc_saml_time($now + 300) . '" Recipient="' . $dest . '"/>' .
	  '</saml:SubjectConfirmation>' .
	  '</saml:Subject>' .
	  '<saml:Conditions NotBefore="' . &sc_saml_time($now - 60) . '" NotOnOrAfter="' . &sc_saml_time($now + $lifetime) . '">' .
	  '<saml:AudienceRestriction><saml:Audience>' . &sc_xml_escape($sp->{'entity_id'}) . '</saml:Audience></saml:AudienceRestriction>' .
	  '</saml:Conditions>' .
	  '<saml:AttributeStatement>' . $attrs . '</saml:AttributeStatement>' .
	  '<saml:AuthnStatement AuthnInstant="' . &sc_saml_time($auth_time) . '" SessionIndex="' . $aid . '" SessionNotOnOrAfter="' . &sc_saml_time($now + $sess) . '">' .
	  '<saml:AuthnContext><saml:AuthnContextClassRef>urn:oasis:names:tc:SAML:2.0:ac:classes:PasswordProtectedTransport</saml:AuthnContextClassRef></saml:AuthnContext>' .
	  '</saml:AuthnStatement>' .
	  '</saml:Assertion>';
	}

my $status_xml = '<samlp:Status><samlp:StatusCode Value="urn:oasis:names:tc:SAML:2.0:status:' .
	($status ? 'Responder' : 'Success') . '"' .
	($status && $status ne 'Responder'
		? '><samlp:StatusCode Value="urn:oasis:names:tc:SAML:2.0:status:' . $status . '"/></samlp:StatusCode>'
		: '/>') .
	($status_msg ? '<samlp:StatusMessage>' . &sc_xml_escape($status_msg) . '</samlp:StatusMessage>' : '') .
	'</samlp:Status>';
my $xml = '<samlp:Response xmlns:samlp="' . $NS_SAMLP . '" xmlns:saml="' . $NS_SAML . '" ID="' . $rid . '" Version="2.0" IssueInstant="' .
	  &sc_saml_time($now) . '" Destination="' . $dest . '"' . $in_resp . '>' .
	  '<saml:Issuer>' . $issuer . '</saml:Issuer>' .
	  $status_xml . $assertion . '</samlp:Response>';

my $mode = $sp->{'sign_mode'} || 'assertion';
my $err;
if ($assertion && ($mode eq 'assertion' || $mode eq 'both')) {
	my $sig = &sig_template($aid);
	$xml =~ s/(<saml:Assertion\b.*?<\/saml:Issuer>)/$1$sig/s;
	($xml, $err) = &xml_sign($xml, "$NS_SAML:Assertion");
	return (undef, $err) if ($err);
	}
if (!$assertion || $mode eq 'response' || $mode eq 'both') {
	my $sig = &sig_template($rid);
	# the response signature comes first in document order, so xmlsec1
	# picks it while the assertion's is already complete
	$xml =~ s/(<samlp:Response\b.*?<\/saml:Issuer>)/$1$sig/s;
	($xml, $err) = &xml_sign($xml, "$NS_SAMLP:Response");
	return (undef, $err) if ($err);
	}
$xml =~ s/^<\?xml[^>]*\?>\s*//;
return ($xml, undef);
}

# LogoutResponse; $detached: without signature in the XML, for HTTP-Redirect
sub saml_build_logout_response
{
my ($sp, $req, $dest, $detached) = @_;
my $id = &sc_new_id();
my $xml = '<samlp:LogoutResponse xmlns:samlp="' . $NS_SAMLP . '" xmlns:saml="' . $NS_SAML . '" ID="' . $id .
	  '" Version="2.0" IssueInstant="' . &sc_saml_time(time()) . '" Destination="' . &sc_xml_escape($dest) .
	  '" InResponseTo="' . &sc_xml_escape($req->{'id'}) . '">' .
	  '<saml:Issuer>' . &sc_xml_escape(&sc_entity_id()) . '</saml:Issuer>' .
	  '<samlp:Status><samlp:StatusCode Value="urn:oasis:names:tc:SAML:2.0:status:Success"/></samlp:Status>' .
	  '</samlp:LogoutResponse>';
return ($xml, undef) if ($detached);
my $sig = &sig_template($id);
$xml =~ s/(<\/saml:Issuer>)/$1$sig/;
my ($signed, $err) = &xml_sign($xml, "$NS_SAMLP:LogoutResponse");
return (undef, $err) if ($err);
$signed =~ s/^<\?xml[^>]*\?>\s*//;
return ($signed, undef);
}

# URL of the HTTP-Redirect binding with the signature in the query string.
# Returns (url, error).
sub saml_redirect_url
{
my ($url, $field, $xml, $relay) = @_;
return (undef, "no signing certificate") if (!&cert_exists());
require IO::Compress::RawDeflate;
my $z;
IO::Compress::RawDeflate::rawdeflate(\$xml => \$z) || return (undef, "deflate failed");
my $q = "$field=" . &sc_urlencode(MIME::Base64::encode_base64($z, ''));
$q .= '&RelayState=' . &sc_urlencode($relay) if (defined($relay) && $relay ne '');
$q .= '&SigAlg=' . &sc_urlencode('http://www.w3.org/2001/04/xmldsig-more#rsa-sha256');
my $tmp = File::Temp->newdir();
&sc_write_file("$tmp/data", $q);
my ($rc, $out) = &sc_run(&sc_openssl(), 'dgst', '-sha256', '-sign', &sc_key_file(),
			 '-out', "$tmp/sig", "$tmp/data");
return (undef, "openssl: $out") if ($rc);
$q .= '&Signature=' . &sc_urlencode(MIME::Base64::encode_base64(&sc_read_file("$tmp/sig"), ''));
return ($url . ($url =~ /\?/ ? '&' : '?') . $q, undef);
}

# Self-submitting form of the HTTP-POST binding
sub saml_post_form
{
my ($url, $field, $xml, $relay) = @_;
my $b64 = MIME::Base64::encode_base64($xml, '');
my $u = &sc_xml_escape($url);
return "<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\"><title>Anmeldung</title></head>" .
       "<body onload=\"document.forms[0].submit()\">" .
       "<noscript><p>JavaScript ist deaktiviert. Bitte auf &quot;Weiter&quot; klicken.</p></noscript>" .
       "<form method=\"post\" action=\"$u\">" .
       "<input type=\"hidden\" name=\"$field\" value=\"$b64\">" .
       (defined($relay) && $relay ne ''
		? "<input type=\"hidden\" name=\"RelayState\" value=\"" . &sc_xml_escape($relay) . "\">" : '') .
       "<noscript><input type=\"submit\" value=\"Weiter\"></noscript>" .
       "</form></body></html>\n";
}

# ---------------------------------------------------------------------
# FederationMetadata.xml in the style of AD FS
# ---------------------------------------------------------------------

sub metadata_xml
{
my $entity = &sc_xml_escape(&sc_entity_id());
my $cert = &cert_b64();
return (undef, "no signing certificate") if (!$cert);
my $base = &sc_xml_escape(&sc_base_url());
my $sso = &sc_xml_escape(&sc_sso_url());
my $name = &sc_xml_escape($config{'display_name'} || 'Pocket ID');
my $id = &sc_new_id();
my $keyinfo = '<KeyInfo xmlns="http://www.w3.org/2000/09/xmldsig#"><X509Data><X509Certificate>' .
	      $cert . '</X509Certificate></X509Data></KeyInfo>';
my $x = '<?xml version="1.0" encoding="utf-8"?>' .
	'<EntityDescriptor ID="' . $id . '" entityID="' . $entity . '" xmlns="' . $NS_MD . '">';
if (!defined($config{'wsfed_roles'}) || $config{'wsfed_roles'}) {
	# AD FS describes itself first as WS-Federation security token service
	# and as WS-Trust application service; SAML clients like CUCM ignore
	# these role descriptors.
	my $wsa = 'xmlns:wsa="http://www.w3.org/2005/08/addressing"';
	my $claims = '';
	foreach my $c (@CLAIMS) {
		$claims .= '<auth:ClaimType Uri="' . $c->[1] . '" Optional="true" ' .
			   'xmlns:auth="http://docs.oasis-open.org/wsfed/authorization/200706">' .
			   '<auth:DisplayName>' . &sc_xml_escape($c->[2]) . '</auth:DisplayName>' .
			   '<auth:Description>' . &sc_xml_escape($c->[3]) . '</auth:Description>' .
			   '</auth:ClaimType>';
		}
	$x .= '<RoleDescriptor xsi:type="fed:SecurityTokenServiceType" ' .
	      'protocolSupportEnumeration="http://docs.oasis-open.org/wsfed/federation/200706" ' .
	      'ServiceDisplayName="' . $name . '" ' .
	      'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" ' .
	      'xmlns:fed="http://docs.oasis-open.org/wsfed/federation/200706">' .
	      '<KeyDescriptor use="signing">' . $keyinfo . '</KeyDescriptor>' .
	      '<fed:ClaimTypesOffered>' . $claims . '</fed:ClaimTypesOffered>' .
	      '<fed:SecurityTokenServiceEndpoint><wsa:EndpointReference ' . $wsa . '>' .
	      '<wsa:Address>' . $base . '/adfs/services/trust/2005/certificatemixed</wsa:Address>' .
	      '</wsa:EndpointReference></fed:SecurityTokenServiceEndpoint>' .
	      '<fed:PassiveRequestorEndpoint><wsa:EndpointReference ' . $wsa . '>' .
	      '<wsa:Address>' . $sso . '</wsa:Address>' .
	      '</wsa:EndpointReference></fed:PassiveRequestorEndpoint>' .
	      '</RoleDescriptor>';
	$x .= '<RoleDescriptor xsi:type="fed:ApplicationServiceType" ' .
	      'protocolSupportEnumeration="http://docs.oasis-open.org/wsfed/federation/200706" ' .
	      'ServiceDisplayName="' . $name . '" ' .
	      'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" ' .
	      'xmlns:fed="http://docs.oasis-open.org/wsfed/federation/200706">' .
	      '<KeyDescriptor use="encryption">' . $keyinfo . '</KeyDescriptor>' .
	      '<fed:TargetScopes><wsa:EndpointReference ' . $wsa . '>' .
	      '<wsa:Address>' . $base . '/adfs/services/trust/2005/issuedtokenmixedasymmetricbasic256</wsa:Address>' .
	      '</wsa:EndpointReference></fed:TargetScopes>' .
	      '<fed:ApplicationServiceEndpoint><wsa:EndpointReference ' . $wsa . '>' .
	      '<wsa:Address>' . $base . '/adfs/services/trust/2005/issuedtokenmixedasymmetricbasic256</wsa:Address>' .
	      '</wsa:EndpointReference></fed:ApplicationServiceEndpoint>' .
	      '<fed:PassiveRequestorEndpoint><wsa:EndpointReference ' . $wsa . '>' .
	      '<wsa:Address>' . $sso . '</wsa:Address>' .
	      '</wsa:EndpointReference></fed:PassiveRequestorEndpoint>' .
	      '</RoleDescriptor>';
	}
$x .= '<IDPSSODescriptor protocolSupportEnumeration="urn:oasis:names:tc:SAML:2.0:protocol">' .
      '<KeyDescriptor use="signing">' . $keyinfo . '</KeyDescriptor>' .
      '<SingleLogoutService Binding="' . $B_REDIRECT . '" Location="' . $sso . '"/>' .
      '<SingleLogoutService Binding="' . $B_POST . '" Location="' . $sso . '"/>' .
      '<NameIDFormat>' . $NAMEID{'email'} . '</NameIDFormat>' .
      '<NameIDFormat>' . $NAMEID{'persistent'} . '</NameIDFormat>' .
      '<NameIDFormat>' . $NAMEID{'transient'} . '</NameIDFormat>' .
      '<SingleSignOnService Binding="' . $B_REDIRECT . '" Location="' . $sso . '"/>' .
      '<SingleSignOnService Binding="' . $B_POST . '" Location="' . $sso . '"/>';
foreach my $c (@CLAIMS) {
	$x .= '<Attribute Name="' . $c->[0] . '" ' .
	      'NameFormat="urn:oasis:names:tc:SAML:2.0:attrname-format:unspecified" ' .
	      'FriendlyName="' . &sc_xml_escape($c->[2]) . '" xmlns="' . $NS_SAML . '"/>';
	}
foreach my $c (@CLAIMS) {
	$x .= '<Attribute Name="' . $c->[1] . '" ' .
	      'NameFormat="urn:oasis:names:tc:SAML:2.0:attrname-format:uri" ' .
	      'FriendlyName="' . &sc_xml_escape($c->[2]) . '" xmlns="' . $NS_SAML . '"/>';
	}
$x .= '</IDPSSODescriptor>';
if ($config{'contact_email'}) {
	$x .= '<ContactPerson contactType="support"><EmailAddress>' .
	      &sc_xml_escape($config{'contact_email'}) . '</EmailAddress></ContactPerson>';
	}
$x .= '</EntityDescriptor>';
if (!defined($config{'sign_metadata'}) || $config{'sign_metadata'}) {
	my $sig = &sig_template($id);
	# AD FS puts the signature first in EntityDescriptor
	$x =~ s/(<EntityDescriptor\b[^>]*>)/$1$sig/;
	my ($signed, $err) = &xml_sign($x, "$NS_MD:EntityDescriptor");
	return (undef, $err) if ($err);
	return ($signed, undef);
	}
return ($x, undef);
}

# ---------------------------------------------------------------------
# Status checks
# ---------------------------------------------------------------------

# List of problems that stop the bridge from working
sub sc_problems
{
my @p;
push(@p, 'base_url') if (!&sc_base_url());
push(@p, 'pocketid') if (!&sc_pocketid_url());
push(@p, 'client') if (!$config{'client_id'} || !$config{'client_secret'});
push(@p, 'cert') if (!&cert_exists());
push(@p, 'sps') if (!@{&sp_list()});
return @p;
}

1;
