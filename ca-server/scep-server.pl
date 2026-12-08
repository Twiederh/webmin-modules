#!/usr/bin/perl
# scep-server.pl -- small HTTP server for SCEP (RFC 8894), started by the
# systemd unit the module installs. It runs outside Webmin because SCEP
# clients (routers, phones, MDM) talk plain HTTP and cannot log in.
#
# Served paths:
#   any path with ?operation=GetCACaps|GetCACert|PKIOperation   SCEP
#     (e.g. /certsrv/mscep/mscep.dll or /cgi-bin/pkiclient.exe)
#   /ca.crt /ca.cer  CA certificate (DER)     /ca.pem  CA certificate (PEM)
#   /crl.crl         current CRL (DER)
use strict;
use warnings;
use FindBin;
use IO::Socket::INET;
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

my $port = $config{'scep_port'} || 8080;
my $bind = $config{'scep_bind'} || '0.0.0.0';
my $listen;
if ($bind =~ /:/ || !$config{'scep_bind'}) {
	# Prefer a dual-stack socket when no address was configured
	eval {
		require IO::Socket::IP;
		$listen = IO::Socket::IP->new(LocalHost => $config{'scep_bind'} || '::',
					      LocalPort => $port, Listen => 20, ReuseAddr => 1,
					      Proto => 'tcp');
		};
	}
$listen ||= IO::Socket::INET->new(LocalAddr => $bind, LocalPort => $port, Listen => 20,
				  ReuseAddr => 1, Proto => 'tcp')
	or die "Cannot listen on $bind:$port: $!\n";
print STDERR "SCEP service listening on port $port\n";
$SIG{'CHLD'} = 'IGNORE';
$SIG{'PIPE'} = 'IGNORE';

my $sel = IO::Select->new($listen);
&ca_refresh_crl();
my $last_crl_check = time();
while (1) {
	if (time() - $last_crl_check > 300) {
		&ca_refresh_crl();
		&clean_tmp();
		$last_crl_check = time();
		}
	next if (!$sel->can_read(60));
	my $c = $listen->accept() || next;
	my $pid = fork();
	if (!defined($pid)) {
		close($c);
		next;
		}
	if ($pid == 0) {
		close($listen);
		&handle($c);
		close($c);
		exit(0);	# normal exit so File::Temp removes the work directory
		}
	close($c);
	}

# Work directories left behind by requests that timed out
sub clean_tmp
{
my $dir = &ca_path('tmp');
opendir(my $dh, $dir) || return;
foreach my $d (readdir($dh)) {
	next if ($d !~ /^run-/);
	my @st = stat("$dir/$d");
	File::Path::remove_tree("$dir/$d") if (@st && $st[9] < time() - 3600);
	}
closedir($dh);
}

sub urldecode
{
my ($s) = @_;
$s =~ s/\+/ /g;
$s =~ s/%([0-9A-Fa-f]{2})/chr(hex($1))/ge;
return $s;
}

sub respond
{
my ($c, $code, $type, $body) = @_;
my %msg = (200 => 'OK', 400 => 'Bad Request', 404 => 'Not Found',
	   405 => 'Method Not Allowed', 413 => 'Payload Too Large', 500 => 'Internal Server Error');
binmode($c);
print $c "HTTP/1.0 $code " . ($msg{$code} || 'Error') . "\r\n" .
	 "Content-Type: $type\r\n" .
	 "Content-Length: " . length($body) . "\r\n" .
	 "Connection: close\r\n\r\n" . $body;
}

sub handle
{
my ($c) = @_;
my $client = $c->peerhost() || '?';
local $SIG{'ALRM'} = sub { POSIX::_exit(1); };
alarm(30);
binmode($c);
my $line = <$c>;
return if (!defined($line));
$line =~ s/\r?\n$//;
my ($method, $uri) = split(/\s+/, $line);
return &respond($c, 400, 'text/plain', "Bad request\n") if (!$method || !$uri);
my %h;
while (my $l = <$c>) {
	$l =~ s/\r?\n$//;
	last if ($l eq '');
	$h{lc($1)} = $2 if ($l =~ /^([^:]+):\s*(.*)$/);
	}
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
foreach my $p (split(/&/, $query || '')) {
	my ($k, $v) = split(/=/, $p, 2);
	$q{&urldecode($k)} = defined($v) ? &urldecode($v) : '';
	}
my $op = $q{'operation'} || '';

if (!&ca_exists()) {
	return &respond($c, 500, 'text/plain', "CA not configured\n");
	}
if ($op eq 'GetCACaps') {
	&scep_log("$client GetCACaps");
	return &respond($c, 200, 'text/plain', &scep_caps());
	}
if ($op eq 'GetCACert') {
	&scep_log("$client GetCACert");
	return &respond($c, 200, 'application/x-x509-ca-cert', &scep_ca_der());
	}
if ($op eq 'PKIOperation') {
	my $msg;
	if ($method eq 'POST') {
		$msg = $body;
		$msg = MIME::Base64::decode_base64($msg) if ($msg ne '' && substr($msg, 0, 1) ne "\x30");
		}
	else {
		my $m = defined($q{'message'}) ? $q{'message'} : '';
		$m =~ s/ /+/g;
		$msg = MIME::Base64::decode_base64($m);
		}
	return &respond($c, 400, 'text/plain', "No message\n") if (!defined($msg) || $msg eq '');
	my ($code, $type, $out) = &scep_pkioperation($msg, $client);
	return &respond($c, $code, $type, $out);
	}
if ($op ne '') {
	&scep_log("$client unsupported operation $op");
	return &respond($c, 400, 'text/plain', "Unsupported operation\n");
	}
if ($path eq '/ca.crt' || $path eq '/ca.cer') {
	return &respond($c, 200, 'application/pkix-cert', &scep_ca_der());
	}
if ($path eq '/ca.pem') {
	return &respond($c, 200, 'application/x-pem-file', &ca_read_file(&ca_cert_file()));
	}
if ($path eq '/crl.crl') {
	&ca_refresh_crl();
	my ($data, $type) = &ca_export('crl', undef, 'der');
	return &respond($c, 500, 'text/plain', "CRL not available\n") if (!defined($data));
	return &respond($c, 200, 'application/pkix-crl', $data);
	}
return &respond($c, 404, 'text/plain', "Not found\n");
}
