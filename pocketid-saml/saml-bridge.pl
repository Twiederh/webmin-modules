#!/usr/bin/perl
# saml-bridge.pl -- SAML 2.0 identity provider that logs users in through
# Pocket ID (OIDC). Started by the systemd unit the module installs; runs
# outside Webmin because browsers coming from CUCM cannot log in to Webmin.
#
# Endpoints (paths as in AD FS, so they look familiar in CUCM):
#   /adfs/ls/                                     SSO and SLO (Redirect + POST)
#   /adfs/ls/IdpInitiatedSignOn.aspx?loginToRp=   IdP-initiated login (test)
#   /adfs/oidc/callback                           return from Pocket ID
#   /FederationMetadata/2007-06/FederationMetadata.xml
#   /healthz
#
# Plain HTTP by default (put it behind a reverse proxy with TLS); with
# tls_cert/tls_key set it speaks HTTPS itself.
use strict;
use warnings;
use FindBin;
use IO::Socket::INET;
use IO::Select;
use POSIX ();

our %config;
my $config_file = $ENV{'POCKETID_SAML_CONFIG'} || '/etc/webmin/pocketid-saml/config';

sub load_config
{
my %c;
open(my $fh, '<', $config_file) || die "Cannot read $config_file: $!\n";
while (my $l = <$fh>) {
	chomp($l);
	$c{$1} = $2 if ($l =~ /^([^=#]+)=(.*)$/);
	}
close($fh);
return %c;
}

%config = &load_config();
require "$FindBin::Bin/saml-core.pl";
our ($SC_CONFIG_DIR, $B_REDIRECT);
($SC_CONFIG_DIR = $config_file) =~ s/\/[^\/]+$//;

my $port = $config{'listen_port'} || 8443;
my $bind = $config{'listen_bind'} || '';
my $listen;
if ($bind eq '' || $bind =~ /:/) {
	eval {
		require IO::Socket::IP;
		$listen = IO::Socket::IP->new(LocalHost => $bind || '::', LocalPort => $port,
					      Listen => 50, ReuseAddr => 1, Proto => 'tcp');
		};
	}
$listen ||= IO::Socket::INET->new(LocalAddr => $bind || '0.0.0.0', LocalPort => $port,
				  Listen => 50, ReuseAddr => 1, Proto => 'tcp')
	or die "Cannot listen on port $port: $!\n";

my $tls = $config{'tls_cert'} && $config{'tls_key'} ? 1 : 0;
if ($tls) {
	require IO::Socket::SSL;
	die "Cannot read $config{'tls_cert'}\n" if (!-r $config{'tls_cert'});
	die "Cannot read $config{'tls_key'}\n" if (!-r $config{'tls_key'});
	}
print STDERR "SAML bridge listening on port $port", ($tls ? " (HTTPS)" : " (HTTP)"), "\n";
$SIG{'CHLD'} = 'IGNORE';
$SIG{'PIPE'} = 'IGNORE';
$SIG{'HUP'} = sub { %config = &load_config(); };

my $sel = IO::Select->new($listen);
while (1) {
	next if (!$sel->can_read(60));
	my $c = $listen->accept() || next;
	my $pid = fork();
	if (!defined($pid)) {
		close($c);
		next;
		}
	if ($pid == 0) {
		close($listen);
		# re-read so changes from the Webmin pages apply without restart
		%config = &load_config();
		if ($tls) {
			alarm(15);
			IO::Socket::SSL->start_SSL($c, SSL_server => 1,
				SSL_cert_file => $config{'tls_cert'},
				SSL_key_file => $config{'tls_key'}) || POSIX::_exit(0);
			alarm(0);
			}
		&handle($c);
		close($c);
		exit(0);
		}
	close($c);
	}

sub respond
{
my ($c, $code, $type, $body, $extra) = @_;
my %msg = (200 => 'OK', 302 => 'Found', 400 => 'Bad Request', 403 => 'Forbidden',
	   404 => 'Not Found', 405 => 'Method Not Allowed', 413 => 'Payload Too Large',
	   500 => 'Internal Server Error', 503 => 'Service Unavailable');
$body = '' if (!defined($body));
utf8::encode($body) if (utf8::is_utf8($body));
binmode($c);
print $c "HTTP/1.0 $code " . ($msg{$code} || 'Error') . "\r\n" .
	 "Content-Type: $type\r\n" .
	 "Content-Length: " . length($body) . "\r\n" .
	 "Cache-Control: no-cache, no-store\r\n" .
	 "Pragma: no-cache\r\n" .
	 "X-Content-Type-Options: nosniff\r\n" .
	 "Referrer-Policy: no-referrer\r\n" .
	 ($extra || '') .
	 "Connection: close\r\n\r\n" . $body;
}

sub redirect
{
my ($c, $url) = @_;
&respond($c, 302, 'text/html; charset=utf-8',
	 "<a href=\"" . &sc_xml_escape($url) . "\">Weiter</a>\n",
	 "Location: $url\r\n");
}

sub page
{
my ($c, $code, $title, $text) = @_;
my $t = &sc_xml_escape($title);
&respond($c, $code, 'text/html; charset=utf-8',
	 "<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\"><title>$t</title>" .
	 "<style>body{font-family:system-ui,sans-serif;max-width:40em;margin:4em auto;padding:0 1em;color:#222}" .
	 "h1{font-size:1.4em}</style></head><body><h1>$t</h1><p>" .
	 &sc_xml_escape($text) . "</p></body></html>\n");
}

sub html_post
{
my ($c, $html) = @_;
&respond($c, 200, 'text/html; charset=utf-8', $html,
	 "Content-Security-Policy: default-src 'none'; script-src 'unsafe-inline'; " .
	 "form-action *; frame-ancestors 'none'\r\n");
}

sub handle
{
my ($c) = @_;
my $client = $c->peerhost() || '?';
local $SIG{'ALRM'} = sub { POSIX::_exit(1); };
alarm(60);
binmode($c);
my $line = <$c>;
return if (!defined($line));
$line =~ s/\r?\n$//;
my ($method, $uri) = split(/\s+/, $line);
return &respond($c, 400, 'text/plain', "Bad request\n") if (!$method || !$uri);
my %h;
my $n = 0;
while (my $l = <$c>) {
	$l =~ s/\r?\n$//;
	last if ($l eq '');
	return &respond($c, 400, 'text/plain', "Too many headers\n") if (++$n > 100);
	$h{lc($1)} = $2 if ($l =~ /^([^:]+):\s*(.*)$/);
	}
$client = $1 if (($h{'x-forwarded-for'} || '') =~ /^\s*([^,\s]+)/ && $config{'trust_proxy'});
my $body = '';
if ($method eq 'POST') {
	my $len = $h{'content-length'} || 0;
	return &respond($c, 413, 'text/plain', "Too large\n") if ($len !~ /^\d+$/ || $len > 1048576);
	read($c, $body, $len) if ($len);
	}
elsif ($method ne 'GET' && $method ne 'HEAD') {
	return &respond($c, 405, 'text/plain', "Method not allowed\n");
	}
my ($path, $query) = split(/\?/, $uri, 2);
my %q;
foreach my $p (split(/&/, $query || ''), ($h{'content-type'} || '') =~ /urlencoded/ ? split(/&/, $body) : ()) {
	my ($k, $v) = split(/=/, $p, 2);
	$q{&sc_urldecode($k)} = defined($v) ? &sc_urldecode($v) : '';
	}

if ($path eq '/healthz') {
	return &respond($c, 200, 'text/plain', "ok\n");
	}
if ($path =~ /^\/FederationMetadata\/2007-06\/FederationMetadata\.xml$/i ||
    $path eq '/metadata') {
	my ($xml, $err) = &metadata_xml();
	return &respond($c, 503, 'text/plain', "Metadata not available: $err\n") if ($err);
	return &respond($c, 200, 'application/samlmetadata+xml', $xml,
			"Content-Disposition: inline; filename=\"FederationMetadata.xml\"\r\n");
	}
if ($path =~ /^\/adfs\/oidc\/callback\/?$/) {
	return &callback($c, \%q, $client);
	}
if ($path =~ /^\/adfs\/ls\/IdpInitiatedSignOn(\.aspx)?$/i) {
	return &idp_initiated($c, \%q, $client);
	}
if ($path =~ /^\/adfs\/ls\/?$/) {
	if (defined($q{'SAMLRequest'})) {
		return &saml_request($c, \%q, $method eq 'POST' ? undef : $query, $client);
		}
	if (defined($q{'SAMLResponse'})) {
		# LogoutResponse from an SP after IdP-initiated logout
		return &page($c, 200, 'Abgemeldet', 'Sie wurden abgemeldet.');
		}
	if (defined($q{'wa'}) && $q{'wa'} eq 'wsignout1.0') {
		return &page($c, 200, 'Abgemeldet', 'Sie wurden abgemeldet.');
		}
	return &page($c, 200, $config{'display_name'} || 'Pocket ID SAML',
		     'Dieser Dienst meldet Benutzer per SAML 2.0 über Pocket ID an.');
	}
return &respond($c, 404, 'text/plain', "Not found\n");
}

sub saml_request
{
my ($c, $q, $query, $client) = @_;
my $xml = &saml_decode($q->{'SAMLRequest'}, defined($query));
my $req = &saml_parse_request($xml);
if (!$req) {
	&sc_log("$client invalid SAMLRequest");
	return &page($c, 400, 'Ungültige Anfrage', 'Die SAML-Anfrage konnte nicht gelesen werden.');
	}
my $sp = $req->{'issuer'} ? &sp_by_entity($req->{'issuer'}) : undef;
if (!$sp || !$sp->{'enabled'}) {
	&sc_log("$client $req->{'type'} from unknown or disabled SP " . ($req->{'issuer'} // '-'));
	return &page($c, 403, 'Unbekannter Dienst',
		     'Für "' . ($req->{'issuer'} // '') . '" ist keine Vertrauensstellung eingerichtet.');
	}
if (my $err = &saml_check_signature($sp, $req, $xml, $query)) {
	&sc_log("$client $sp->{'entity_id'}: $req->{'type'} refused: $err");
	return &page($c, 403, 'Ungültige Signatur',
		     'Die SAML-Anfrage ist nicht gültig signiert. Hat der Dienst ein neues Zertifikat, ' .
		     'bitte seine SP-Metadaten neu importieren.');
	}
if ($req->{'type'} eq 'LogoutRequest') {
	return &logout($c, $sp, $req, $q->{'RelayState'}, $client);
	}
my $acs = &sp_acs($sp, $req->{'acs_url'}, $req->{'acs_index'});
if (!$acs) {
	&sc_log("$client $sp->{'entity_id'}: ACS URL not registered: " . ($req->{'acs_url'} // '-'));
	return &page($c, 403, 'Ungültige Rücksprungadresse',
		     'Die angeforderte Assertion-Consumer-Adresse ist für diesen Dienst nicht hinterlegt. ' .
		     'SP-Metadaten bitte neu importieren.');
	}
if ($req->{'is_passive'}) {
	# The bridge has no session of its own, so it cannot answer passively
	my ($resp, $err) = &saml_build_response($sp, $req, $acs, undef, 'NoPassive', 'Passive login not supported');
	return &page($c, 500, 'Fehler', $err) if ($err);
	return &html_post($c, &saml_post_form($acs->{'url'}, 'SAMLResponse', $resp, $q->{'RelayState'}));
	}
return &start_login($c, $sp, $req, $acs, $q->{'RelayState'}, $client);
}

sub idp_initiated
{
my ($c, $q, $client) = @_;
my $sp = $q->{'loginToRp'} ? &sp_by_entity($q->{'loginToRp'}) : undef;
if (!$sp || !$sp->{'enabled'}) {
	return &page($c, 404, 'Unbekannter Dienst', 'Parameter loginToRp nennt keine bekannte Vertrauensstellung.');
	}
my $acs = &sp_acs($sp);
return &page($c, 500, 'Fehler', 'Für diesen Dienst ist keine HTTP-POST-Adresse hinterlegt.') if (!$acs);
return &start_login($c, $sp, undef, $acs, $q->{'RelayState'}, $client);
}

sub start_login
{
my ($c, $sp, $req, $acs, $relay, $client) = @_;
if (!$config{'client_id'} || !$config{'client_secret'}) {
	return &page($c, 503, 'Nicht eingerichtet', 'Der OIDC-Client in Pocket ID ist noch nicht eingerichtet.');
	}
my ($url, $err) = &oidc_start({ 'sp' => $sp->{'id'},
				'req_id' => $req ? $req->{'id'} : undef,
				'acs' => $acs->{'url'},
				'relay' => $relay,
				'force_authn' => $req ? $req->{'force_authn'} : 0 });
if ($err) {
	&sc_log("$client $sp->{'entity_id'}: $err");
	return &page($c, 503, 'Pocket ID nicht erreichbar', $err);
	}
return &redirect($c, $url);
}

sub callback
{
my ($c, $q, $client) = @_;
my ($pending, $user, $err) = &oidc_finish($q);
if (!$pending) {
	&sc_log("$client callback: $err");
	return &page($c, 400, 'Anmeldung abgelaufen',
		     'Die Anmeldung ist abgelaufen oder wurde bereits verwendet. Bitte erneut anmelden.');
	}
my $sp = &sp_get($pending->{'sp'});
return &page($c, 403, 'Unbekannter Dienst', 'Die Vertrauensstellung wurde inzwischen entfernt.') if (!$sp);
my $acs = &sp_acs($sp, $pending->{'acs'});
return &page($c, 403, 'Ungültige Rücksprungadresse', 'Die Adresse ist nicht mehr hinterlegt.') if (!$acs);
my $req = $pending->{'req_id'} ? { 'id' => $pending->{'req_id'} } : undef;
my $resp;
if ($err) {
	&sc_log("$client $sp->{'entity_id'}: login failed: $err");
	# technical problems are shown here; a refusal by Pocket ID (e.g.
	# user not in an allowed group) goes back to the SP as SAML error
	return &page($c, 403, 'Anmeldung fehlgeschlagen', $err) if (!$q->{'error'});
	($resp, $err) = &saml_build_response($sp, $req, $acs, undef, 'AuthnFailed', $err);
	return &page($c, 500, 'Fehler', $err) if ($err);
	return &html_post($c, &saml_post_form($acs->{'url'}, 'SAMLResponse', $resp, $pending->{'relay'}));
	}
if ($sp->{'required_group'}) {
	my @g = ref($user->{'groups'}) eq 'ARRAY' ? @{$user->{'groups'}} : ();
	if (!grep { $_ eq $sp->{'required_group'} } @g) {
		my $who = &oidc_user_id($user, $sp);
		&sc_log("$client $sp->{'entity_id'}: $who denied (not in group $sp->{'required_group'})");
		return &page($c, 403, 'Kein Zugriff',
			     "Das Konto $who ist nicht für diesen Dienst freigeschaltet.");
		}
	}
($resp, $err) = &saml_build_response($sp, $req, $acs, $user);
if ($err) {
	&sc_log("$client $sp->{'entity_id'}: cannot build response: $err");
	return &page($c, 500, 'Fehler', $err);
	}
&sc_log("$client $sp->{'entity_id'}: login " . &oidc_user_id($user, $sp));
return &html_post($c, &saml_post_form($acs->{'url'}, 'SAMLResponse', $resp, $pending->{'relay'}));
}

# Single logout: the bridge keeps no session, so it confirms the logout to
# the SP right away. The Pocket ID session itself stays (Pocket ID only
# ends it with an id_token_hint, which the bridge does not keep).
sub logout
{
my ($c, $sp, $req, $relay, $client) = @_;
&sc_log("$client $sp->{'entity_id'}: logout " . ($req->{'nameid'} // ''));
my $dest = $sp->{'slo_url'};
if (!$dest) {
	return &page($c, 200, 'Abgemeldet', 'Sie wurden abgemeldet.');
	}
if (($sp->{'slo_binding'} || '') eq $B_REDIRECT) {
	my ($xml, $err) = &saml_build_logout_response($sp, $req, $dest, 1);
	(my $url, $err) = &saml_redirect_url($dest, 'SAMLResponse', $xml, $relay);
	return &page($c, 500, 'Fehler', $err) if ($err);
	return &redirect($c, $url);
	}
my ($resp, $err) = &saml_build_logout_response($sp, $req, $dest);
return &page($c, 500, 'Fehler', $err) if ($err);
return &html_post($c, &saml_post_form($dest, 'SAMLResponse', $resp, $relay));
}
