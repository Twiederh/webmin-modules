#!/usr/bin/perl
# enroll-server.pl -- HTTPS service for automatic certificate enrollment
# (CEP and CES with Kerberos), started by the systemd unit the module
# installs. The rules (who gets what, with which names) are in ca-enroll.pl;
# this file does TLS, HTTP and the Kerberos authentication.
#
# Served paths (POST only, SOAP 1.2):
#   /ADPolicyProvider_CEP_Kerberos/service.svc/CEP   which templates may I use
#   /<CA name>_CES_Kerberos/service.svc/CES          issue a certificate
use strict;
use warnings;
use FindBin;
use IO::Select;
use POSIX ();

our %config;
my $config_file = $ENV{'CA_SERVER_CONFIG'} || '/etc/webmin/ca-server/config';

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
require "$FindBin::Bin/ca-core.pl";
require "$FindBin::Bin/ca-enroll.pl";

my $MAX_HEAD = 131072;		# Kerberos tickets with many groups are large
my $MAX_BODY = 262144;
my $MAX_CHILDREN = 40;
my $buf = '';			# read from the connection, not used yet

&ca_exists() || die "No certification authority set up\n";
my @missing = &enroll_missing();
die "Automatic enrollment is not set up completely: @missing\n" if (@missing);

# The Kerberos library reads these when it is loaded
$ENV{'KRB5_CONFIG'} = &enroll_krb5_conf();
$ENV{'KRB5_KTNAME'} = 'FILE:' . &enroll_keytab();
delete($ENV{'KRB5RCACHETYPE'});
delete($ENV{'KRB5RCACHENAME'});
require GSSAPI;
require GSSAPI::Status;
require IO::Socket::IP;
require IO::Socket::SSL;

my $port = &enroll_port();
my $bind = $config{'enroll_bind'} || '';
my $listen;
foreach my $b ($bind ne '' ? ($bind) : ('::', '0.0.0.0')) {
	$listen = IO::Socket::IP->new(LocalHost => $b, LocalPort => $port, Listen => 50,
				      ReuseAddr => 1, Proto => 'tcp', V6Only => 0) and last;
	}
$listen || die "Cannot listen on port $port: $!\n";
print STDERR "Enrollment service listening on port $port\n";
&enroll_log("service started on port $port");
$SIG{'PIPE'} = 'IGNORE';
# normal exit so File::Temp removes the work directories
$SIG{'TERM'} = $SIG{'INT'} = sub { exit(0); };

my $sel = IO::Select->new($listen);
my %kids;
my $last_check = 0;
while (1) {
	while ((my $p = waitpid(-1, POSIX::WNOHANG())) > 0) { delete($kids{$p}); }
	if (time() - $last_check > 3600) {
		$last_check = time();
		&ca_refresh_crl();
		my $e = &enroll_tls_renew();
		&enroll_log("renewal of the TLS certificate failed: $e") if ($e);
		&clean_old();
		}
	next if (!$sel->can_read(5));
	my $c = $listen->accept() || next;
	if (keys(%kids) >= $MAX_CHILDREN) {
		close($c);
		next;
		}
	my $pid = fork();
	if (!defined($pid)) {
		close($c);
		next;
		}
	if ($pid == 0) {
		close($listen);
		$SIG{'TERM'} = $SIG{'INT'} = 'DEFAULT';
		# one connection may not live longer than this
		$SIG{'ALRM'} = sub { POSIX::_exit(1); };
		alarm(90);
		eval { &connection($c); };
		&enroll_log("error: $@") if ($@);
		exit(0);	# normal exit so File::Temp removes the work directory
		}
	$kids{$pid} = 1;
	close($c);
	}

# Work directories of requests that timed out, counters nobody needs
sub clean_old
{
foreach my $x ([ &ca_path('tmp'), 3600 ], [ &enroll_path('count'), 2 * 86400 ]) {
	my ($dir, $age) = @$x;
	opendir(my $dh, $dir) || next;
	foreach my $d (readdir($dh)) {
		next if ($d !~ /^(run-|S-1-)/);
		my @st = stat("$dir/$d");
		File::Path::remove_tree("$dir/$d") if (@st && $st[9] < time() - $age);
		}
	closedir($dh);
	}
}

# ---------------------------------------------------------------------
# HTTP/1.1 over TLS
# ---------------------------------------------------------------------

# Read more into the buffer; false at the end of the connection
sub fill
{
my ($c) = @_;
my $n = sysread($c, $buf, 16384, length($buf));
return $n ? 1 : 0;
}

sub read_line
{
my ($c, $max) = @_;
while ((my $p = index($buf, "\n")) < 0) {
	return undef if (length($buf) > $max || !&fill($c));
	}
my $l = substr($buf, 0, index($buf, "\n") + 1, '');
$l =~ s/\r?\n$//;
return $l;
}

sub read_bytes
{
my ($c, $n) = @_;
while (length($buf) < $n) { return undef if (!&fill($c)); }
return substr($buf, 0, $n, '');
}

sub respond
{
my ($c, $code, $body, %h) = @_;
my %msg = (200 => 'OK', 400 => 'Bad Request', 401 => 'Unauthorized', 404 => 'Not Found',
	   405 => 'Method Not Allowed', 413 => 'Payload Too Large',
	   431 => 'Request Header Fields Too Large', 500 => 'Internal Server Error');
my $type = $body =~ /^<s:Envelope/ ? 'application/soap+xml; charset=utf-8' : 'text/plain';
my $close = delete($h{'close'});
my $out = "HTTP/1.1 $code $msg{$code}\r\nContent-Type: $type\r\nContent-Length: " .
	  length($body) . "\r\n" . join('', map { "$_: $h{$_}\r\n" } sort keys %h) .
	  "Connection: " . ($close ? 'close' : 'keep-alive') . "\r\n\r\n" . $body;
while (length($out)) {
	my $n = syswrite($c, $out);
	return 0 if (!$n);
	substr($out, 0, $n, '');
	}
return $close ? 0 : 1;
}

sub connection
{
my ($c) = @_;
my $client = $c->peerhost() || '?';
$client =~ s/^::ffff://;
%config = &load_config();	# settings as of now
IO::Socket::SSL->start_SSL($c, SSL_server => 1, Timeout => 15,
	SSL_cert_file => &enroll_path('tls.crt'), SSL_key_file => &enroll_path('tls.key'),
	SSL_version => 'SSLv23:!SSLv2:!SSLv3:!TLSv1:!TLSv1_1',
	SSL_honor_cipher_order => 1) || return;
my $state = { 'client' => $client, 'cb' => &channel_binding() };
for (my $i = 0; $i < 50; $i++) {
	last if (!&request($c, $state));
	}
$c->close();
}

# One request; false if the connection is to be closed
sub request
{
my ($c, $state) = @_;
my $line = &read_line($c, 8192);
return 0 if (!defined($line));
my ($method, $uri, $proto) = $line =~ /^([A-Z]+) (\S+) HTTP\/(1\.[01])$/;
return &respond($c, 400, "Bad request\n", 'close' => 1) if (!$method);
my (%h, $size);
while (1) {
	my $l = &read_line($c, $MAX_HEAD);
	return 0 if (!defined($l));
	last if ($l eq '');
	$size += length($l);
	return &respond($c, 431, "Too large\n", 'close' => 1) if ($size > $MAX_HEAD);
	return &respond($c, 400, "Bad request\n", 'close' => 1) if ($l !~ /^([\w-]+):\s*(.*?)\s*$/);
	# a repeated header is ambiguous (length, authentication)
	my ($k, $v) = (lc($1), $2);
	return &respond($c, 400, "Bad request\n", 'close' => 1)
		if (exists($h{$k}) && $k =~ /^(content-length|transfer-encoding|authorization)$/);
	$h{$k} = $v;
	}
my $close = $proto eq '1.0' || ($h{'connection'} || '') =~ /\bclose\b/i;

my $kind = $uri =~ /^\/ADPolicyProvider_CEP_Kerberos\/service\.svc\/CEP\/?$/i ? 'CEP' :
	   $uri =~ /^\/[^\/?]+_CES_Kerberos\/service\.svc\/CES\/?$/i ? 'CES' : undef;
return &respond($c, 404, "Not found\n", 'close' => 1) if (!$kind);
return &respond($c, 405, "Method not allowed\n", 'close' => 1, 'Allow' => 'POST')
	if ($method ne 'POST');

# Body
if (($h{'expect'} || '') =~ /100-continue/i) {
	syswrite($c, "HTTP/1.1 100 Continue\r\n\r\n");
	}
my $body = '';
if (defined($h{'transfer-encoding'})) {
	return &respond($c, 400, "Bad request\n", 'close' => 1)
		if (lc($h{'transfer-encoding'}) ne 'chunked' || defined($h{'content-length'}));
	while (1) {
		my $l = &read_line($c, 1024);
		return 0 if (!defined($l) || $l !~ /^([0-9A-Fa-f]{1,6})\s*(;.*)?$/);
		my $n = hex($1);
		last if (!$n);
		return &respond($c, 413, "Too large\n", 'close' => 1) if (length($body) + $n > $MAX_BODY);
		my $d = &read_bytes($c, $n);
		return 0 if (!defined($d));
		$body .= $d;
		return 0 if (!defined(&read_line($c, 16)));
		}
	while (1) {	# trailers
		my $l = &read_line($c, 8192);
		return 0 if (!defined($l));
		last if ($l eq '');
		}
	}
else {
	my $len = defined($h{'content-length'}) ? $h{'content-length'} : 0;
	return &respond($c, 400, "Bad request\n", 'close' => 1) if ($len !~ /^\d{1,12}$/);
	return &respond($c, 413, "Too large\n", 'close' => 1) if ($len > $MAX_BODY);
	$body = &read_bytes($c, $len);
	return 0 if (!defined($body));
	}

# Every request must prove who sends it; nothing is remembered from
# earlier requests on the connection
my ($token) = ($h{'authorization'} || '') =~ /^Negotiate\s+([A-Za-z0-9+\/=]+)$/i;
if (!defined($token)) {
	$state->{'ctx'} = undef;
	return &respond($c, 401, "Kerberos authentication required\n",
			'WWW-Authenticate' => 'Negotiate', 'close' => $close);
	}
my ($res, $principal, $out) = &authenticate($state, MIME::Base64::decode_base64($token));
my @www = defined($out) && length($out) ?
	('WWW-Authenticate' => 'Negotiate ' . MIME::Base64::encode_base64($out, '')) : ();
if ($res eq 'continue') {
	return &respond($c, 401, '', @www, 'close' => $close);
	}
if ($res ne 'ok') {
	&enroll_log("$state->{'client'} authentication failed: $principal");
	return &respond($c, 401, "Authentication failed\n", 'WWW-Authenticate' => 'Negotiate',
			'close' => 1);
	}

my ($acc, $err) = &enroll_lookup($principal);
my ($code, $xml) = &enroll_handle($kind, $acc, $err, $body, "$state->{'client'} $principal");
return &respond($c, $code, $xml, @www, 'close' => $close);
}

# ---------------------------------------------------------------------
# Kerberos (SPNEGO)
# ---------------------------------------------------------------------

# Channel binding "tls-server-end-point" (RFC 5929): hash of our certificate.
# A client that sends one is only accepted if it talks to this very service,
# so its authentication cannot be relayed from another server.
sub channel_binding
{
my ($rv, $text) = &ca_ossl('x509', '-in', &enroll_path('tls.crt'), '-noout', '-text');
my $md = $text =~ /Signature Algorithm:\s*\S*sha(384|512)/i ? "sha$1" : 'sha256';
my $der = MIME::Base64::decode_base64(&enroll_pem_b64(&enroll_path('tls.crt')));
no strict 'refs';
return 'tls-server-end-point:' . &{"Digest::SHA::$md"}($der);
}

# ('ok', principal, token) | ('continue', undef, token) | ('error', message)
sub authenticate
{
# after an error the module complains about output objects it never filled
local $SIG{'__WARN__'} = sub { };
return &gss_accept(@_);
}

sub gss_accept
{
my ($state, $in) = @_;
my $ctx = $state->{'ctx'} || GSSAPI::Context->new();
$state->{'ctx'} = undef;
my $cb = GSSAPI::Binding->new();
# no addresses, as TLS clients do it (the default is another address type)
$cb->set_initiator(0, '');
$cb->set_acceptor(0, '');
$cb->set_appl_data($state->{'cb'});
my ($src, $mech, $out, $flags, $time);
my $st = eval { $ctx->accept(GSSAPI::GSS_C_NO_CREDENTIAL(), $in, $cb, $src, $mech, $out,
			     $flags, $time, undef) };	# undef: no delegated credentials
# The mechanism is static data of the library, but the Perl module would
# free it: keep it from doing so
my $m = '';
if ($mech) {
	eval { $mech->to_str($m); };	# has no value after an error
	bless($mech, 'CA::StaticOID');
	}
return ('error', "GSSAPI: $@") if (!defined($st));
if (GSSAPI::Status::GSS_ERROR($st->major)) {
	return ('error', join('; ', $st->generic_message(), $st->specific_message()));
	}
if ($st->major & GSSAPI::GSS_S_CONTINUE_NEEDED()) {
	return ('error', 'negotiation does not finish') if (++$state->{'legs'} > 4);
	$state->{'ctx'} = $ctx;
	return ('continue', undef, $out);
	}
return ('error', 'no name') if (!$src);
my $name;
$src->display($name);
return ('error', 'no name') if (!defined($name) || $name eq '');
return ('error', "mechanism $m not accepted") if ($m !~ /1[ .]2[ .]840[ .]113554[ .]1[ .]2[ .]2/);
if ($config{'enroll_cbt'} && !(($flags || 0) & 0x800)) {	# GSS_C_CHANNEL_BOUND_FLAG
	return ('error', "$name: no channel binding");
	}
return ('ok', $name, $out);
}
