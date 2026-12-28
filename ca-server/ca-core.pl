#!/usr/bin/perl
# ca-core.pl
# Core of the CA module, shared by the Webmin pages and the standalone SCEP
# service (scep-server.pl). Deliberately free of WebminCore: everything it
# needs comes from %config. All cryptography is done by the openssl command
# line tool; the only thing assembled here by hand is the outer SCEP
# CertRep message (a CMS SignedData with SCEP-specific signed attributes,
# which the openssl CLI cannot produce).
#
# Data directory layout (config data_dir, default /var/lib/webmin-ca):
#   ca/ca.key ca/ca.crt     CA key (0600) and self-signed CA certificate
#   ca/index.txt, crlnumber openssl-ca style database, used for the CRL
#   ca/crl.pem              current CRL
#   certs/<SERIAL>.pem      issued certificates
#   requests/<id>.csr/.info requests (pending, issued, denied, failed)
#   templates/<id>.tmpl     certificate templates
#   scep/otp                one-time SCEP challenge passwords
#   scep.log                SCEP access log
#   enroll/, enroll.log     automatic enrollment, see ca-enroll.pl

use File::Temp ();
use File::Path ();
use Fcntl qw(:flock);
use POSIX qw(strftime);
use Time::Local qw(timegm);
use MIME::Base64 ();
use Digest::SHA ();
use Digest::MD5 ();

our %config;

# ---------------------------------------------------------------------
# Paths and small file helpers
# ---------------------------------------------------------------------

sub ca_dir { return $config{'data_dir'} || '/var/lib/webmin-ca'; }
sub ca_path { my ($f) = @_; return &ca_dir() . "/" . $f; }
sub ca_openssl { return $config{'openssl'} || 'openssl'; }
sub ca_cert_file { return &ca_path('ca/ca.crt'); }
sub ca_key_file { return &ca_path('ca/ca.key'); }
sub ca_crl_file { return &ca_path('ca/crl.pem'); }

sub ca_exists
{
return (-s &ca_cert_file() && -s &ca_key_file()) ? 1 : 0;
}

sub ca_mkdirs
{
umask(077);
foreach my $d ('', 'ca', 'certs', 'requests', 'templates', 'scep', 'tmp') {
	my $p = &ca_path($d);
	File::Path::make_path($p, { mode => 0700 }) if (!-d $p);
	}
}

sub ca_read_file
{
my ($file) = @_;
open(my $fh, '<', $file) || return undef;
binmode($fh);
local $/ = undef;
my $d = <$fh>;
close($fh);
return $d;
}

sub ca_write_file
{
my ($file, $data, $mode) = @_;
my $tmp = "$file.new$$";
open(my $fh, '>', $tmp) || return "$file: $!";
binmode($fh);
print $fh $data;
close($fh) || return "$file: $!";
chmod($mode || 0600, $tmp);
rename($tmp, $file) || return "$file: $!";
return undef;
}

# Simple key=value files; newlines in values are escaped
sub ca_read_kv
{
my ($file) = @_;
my %h;
my $d = &ca_read_file($file);
return undef if (!defined($d));
foreach my $line (split(/\n/, $d)) {
	if ($line =~ /^([^=]+)=(.*)$/) {
		my ($k, $v) = ($1, $2);
		$v =~ s/\\(n|\\)/$1 eq 'n' ? "\n" : "\\"/ge;
		$h{$k} = $v;
		}
	}
return \%h;
}

sub ca_write_kv
{
my ($file, $h) = @_;
my $d = '';
foreach my $k (sort keys %$h) {
	next if (!defined($h->{$k}) || $k =~ /[=\n]/);
	my $v = $h->{$k};
	$v =~ s/\\/\\\\/g;
	$v =~ s/\r?\n/\\n/g;
	$d .= "$k=$v\n";
	}
return &ca_write_file($file, $d, 0600);
}

# Exclusive lock around anything that changes shared state (IDs, index,
# one-time passwords). The SCEP service forks per request, so this matters.
sub ca_lock
{
&ca_mkdirs() if (!-d &ca_dir());
open(my $fh, '>>', &ca_path('.lock')) || die "lock: $!";
flock($fh, LOCK_EX);
return $fh;
}

sub ca_tmpdir
{
&ca_mkdirs() if (!-d &ca_path('tmp'));
return File::Temp::tempdir('run-XXXXXXXX', DIR => &ca_path('tmp'), CLEANUP => 1);
}

sub ca_random_bytes
{
my ($n) = @_;
my $b = '';
if (open(my $fh, '<', '/dev/urandom')) {
	binmode($fh);
	read($fh, $b, $n);
	close($fh);
	}
while (length($b) < $n) { $b .= chr(int(rand(256))); }
return $b;
}

# ---------------------------------------------------------------------
# Running openssl -- no shell; stdout+stderr are captured together,
# binary results always go to files via -out.
# ---------------------------------------------------------------------

sub ca_run
{
my ($opts, @cmd) = @_;
$opts ||= {};
# the SCEP service ignores SIGCHLD; without a handler close() cannot get the exit code
local $SIG{'CHLD'} = 'DEFAULT';
my $pid = open(my $fh, "-|");
return (-1, "fork: $!") if (!defined($pid));
if ($pid == 0) {
	foreach my $k (keys %{$opts->{'env'} || {}}) {
		$ENV{$k} = $opts->{'env'}->{$k};
		}
	if ($opts->{'stdin'}) {
		open(STDIN, '<', $opts->{'stdin'}) || exit(126);
		}
	else {
		open(STDIN, '<', '/dev/null');
		}
	open(STDERR, ">&STDOUT");
	exec(@cmd) or exit(127);
	}
local $/ = undef;
my $out = <$fh>;
close($fh);
return ($? >> 8, defined($out) ? $out : '');
}

sub ca_ossl
{
my (@args) = @_;
my $opts = ref($args[0]) eq 'HASH' ? shift(@args) : {};
return &ca_run($opts, &ca_openssl(), @args);
}

# ---------------------------------------------------------------------
# Dates
# ---------------------------------------------------------------------

our %MONTHS = ( 'Jan' => 0, 'Feb' => 1, 'Mar' => 2, 'Apr' => 3, 'May' => 4, 'Jun' => 5,
		'Jul' => 6, 'Aug' => 7, 'Sep' => 8, 'Oct' => 9, 'Nov' => 10, 'Dec' => 11 );

# "Dec  8 15:04:05 2026 GMT" -> epoch
sub ca_parse_date
{
my ($s) = @_;
if ($s =~ /^(\w{3})\s+(\d+)\s+(\d+):(\d+):(\d+)\s+(\d{4})/) {
	return timegm($5, $4, $3, $2, $MONTHS{$1}, $6) if (defined($MONTHS{$1}));
	}
return undef;
}

# Time format used in index.txt (UTCTime up to 2049, GeneralizedTime after)
sub ca_index_time
{
my ($t) = @_;
my @g = gmtime($t);
return $g[5] + 1900 >= 2050 ? strftime("%Y%m%d%H%M%SZ", @g)
			     : strftime("%y%m%d%H%M%SZ", @g);
}

sub ca_parse_index_time
{
my ($s) = @_;
if ($s =~ /^(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})Z$/) {
	my $y = $1 < 50 ? 2000 + $1 : 1900 + $1;
	return timegm($6, $5, $4, $3, $2 - 1, $y);
	}
if ($s =~ /^(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})Z$/) {
	return timegm($6, $5, $4, $3, $2 - 1, $1);
	}
return undef;
}

# ---------------------------------------------------------------------
# Certificate and CSR inspection
# ---------------------------------------------------------------------

our @NAMEOPT = ('-nameopt', 'RFC2253,-esc_msb');

sub ca_cn_from_dn
{
my ($dn) = @_;
return $1 if ($dn =~ /(?:^|[^\\],)\s*CN=((?:\\.|[^,])*)/ || $dn =~ /^CN=((?:\\.|[^,])*)/);
return '';
}

# Parse the SAN line of 'openssl x509/req -text' into "TYPE:value" entries
sub ca_sans_from_text
{
my ($text) = @_;
my @sans;
if ($text =~ /X509v3 Subject Alternative Name:\s*(?:critical)?\s*\n\s*(.*)\n/) {
	foreach my $p (split(/,\s*/, $1)) {
		$p =~ s/^IP Address:/IP:/;
		$p =~ s/^othername:\s*UPN::?/UPN:/;
		push(@sans, $p) if ($p =~ /^(DNS|IP|email|URI|UPN):/);
		}
	}
return @sans;
}

sub ca_cert_info
{
my ($file, $inform) = @_;
my @inf = $inform ? ('-inform', $inform) : ();
my ($rv, $out) = &ca_ossl('x509', '-in', $file, @inf, '-noout', '-subject', '-issuer',
			  '-serial', '-startdate', '-enddate', @NAMEOPT);
return undef if ($rv);
my %i;
foreach my $l (split(/\n/, $out)) {
	$i{'subject'} = $1 if ($l =~ /^subject=\s*(.*)$/);
	$i{'issuer'} = $1 if ($l =~ /^issuer=\s*(.*)$/);
	$i{'serial'} = uc($1) if ($l =~ /^serial=\s*(\S+)/);
	$i{'notbefore'} = &ca_parse_date($1) if ($l =~ /^notBefore=\s*(.*)$/);
	$i{'notafter'} = &ca_parse_date($1) if ($l =~ /^notAfter=\s*(.*)$/);
	}
$i{'cn'} = &ca_cn_from_dn($i{'subject'});
my ($rv2, $text) = &ca_ossl('x509', '-in', $file, @inf, '-noout', '-text', @NAMEOPT);
$i{'text'} = $text;
$i{'sans'} = [ &ca_sans_from_text($text) ];
foreach my $md ('sha1', 'sha256', 'md5') {
	my ($rv3, $fp) = &ca_ossl('x509', '-in', $file, @inf, '-noout', '-fingerprint', "-$md");
	$i{"fp_$md"} = $1 if ($fp =~ /Fingerprint=([0-9A-Fa-f:]+)/);
	}
return \%i;
}

# Accepts a CSR as PEM (any BEGIN ... REQUEST header), bare Base64 or DER.
# Returns (pem, undef) or (undef, error)
sub ca_normalize_csr
{
my ($data) = @_;
return (undef, 'empty') if (!defined($data) || $data !~ /\S/);
my $tmp = &ca_tmpdir();
my ($der, $pem);
if ($data =~ /-----BEGIN [A-Z ]*REQUEST-----\s*(.*?)\s*-----END [A-Z ]*REQUEST-----/s) {
	$der = MIME::Base64::decode_base64($1);
	}
elsif ($data =~ /^[A-Za-z0-9+\/=\s]+$/) {
	$der = MIME::Base64::decode_base64($data);
	}
else {
	$der = $data;
	}
&ca_write_file("$tmp/in.der", $der);
my ($rv, $out) = &ca_ossl('req', '-inform', 'DER', '-in', "$tmp/in.der",
			  '-outform', 'PEM', '-out', "$tmp/out.pem");
return (undef, $out) if ($rv);
return (&ca_read_file("$tmp/out.pem"), undef);
}

sub ca_csr_info
{
my ($pem) = @_;
my $tmp = &ca_tmpdir();
&ca_write_file("$tmp/req.pem", $pem);
my %i;
my ($rv, $out) = &ca_ossl('req', '-in', "$tmp/req.pem", '-noout', '-subject', @NAMEOPT);
$i{'subject'} = $1 if ($out =~ /subject=\s*(.*)/);
$i{'cn'} = &ca_cn_from_dn($i{'subject'});
my ($rv2, $text) = &ca_ossl('req', '-in', "$tmp/req.pem", '-noout', '-text', @NAMEOPT);
$i{'text'} = $text;
$i{'sans'} = [ &ca_sans_from_text($text) ];
$i{'challenge'} = $1 if ($text =~ /challengePassword\s*:\s*(.*?)\s*$/m);
$i{'keyalg'} = $1 if ($text =~ /Public Key Algorithm:\s*(\S+)/);
$i{'keybits'} = $1 if ($text =~ /Public-Key:\s*\((\d+) bit\)/);
my ($rv3, $vout) = &ca_ossl('req', '-in', "$tmp/req.pem", '-noout', '-verify');
$i{'valid'} = $rv3 ? 0 : 1;
return \%i;
}

sub ca_info
{
return undef if (!&ca_exists());
return &ca_cert_info(&ca_cert_file());
}

sub ca_is_rsa
{
my ($rv, $out) = &ca_ossl('x509', '-in', &ca_cert_file(), '-noout', '-text');
return $out =~ /Public Key Algorithm:\s*rsaEncryption/ ? 1 : 0;
}

# ---------------------------------------------------------------------
# Creating the CA
# ---------------------------------------------------------------------

our @DN_FIELDS = ('C', 'ST', 'L', 'O', 'OU', 'CN', 'emailAddress');

sub ca_subj_string
{
my ($dn) = @_;
my $s = '';
foreach my $f (@DN_FIELDS) {
	my $v = $dn->{$f};
	next if (!defined($v) || $v eq '');
	$v =~ s/([\\\/+=])/\\$1/g;
	$s .= "/$f=$v";
	}
return $s;
}

sub ca_openssl_cnf
{
my $dir = &ca_path('ca');
my $days = $config{'crl_days'} && $config{'crl_days'} =~ /^\d+$/ ? $config{'crl_days'} : 7;
my $cnf = <<EOF;
# Generated by the Webmin CA module -- do not edit
[ ca ]
default_ca = CA_default

[ CA_default ]
dir = $dir
database = \$dir/index.txt
new_certs_dir = $dir
certificate = \$dir/ca.crt
private_key = \$dir/ca.key
serial = \$dir/serial
crlnumber = \$dir/crlnumber
default_md = sha256
default_crl_days = $days
unique_subject = no
policy = policy_any
crl_extensions = crl_ext

[ policy_any ]
commonName = optional

[ crl_ext ]
authorityKeyIdentifier = keyid:always
EOF
my $file = &ca_path('ca/openssl.cnf');
&ca_write_file($file, $cnf, 0600);
return $file;
}

# %o: dn => {C,ST,L,O,OU,CN,emailAddress}, keytype, days, md, scep (0/1)
sub ca_create
{
my (%o) = @_;
return "CA already exists" if (&ca_exists());
return "CN missing" if (!$o{'dn'}->{'CN'});
&ca_mkdirs();
my $tmp = &ca_tmpdir();
my @gen;
if ($o{'keytype'} =~ /^rsa(\d+)$/) {
	@gen = ('-algorithm', 'RSA', '-pkeyopt', "rsa_keygen_bits:$1");
	}
elsif ($o{'keytype'} =~ /^ec(256|384)$/) {
	@gen = ('-algorithm', 'EC', '-pkeyopt', "ec_paramgen_curve:P-$1");
	}
else {
	return "Unknown key type";
	}
my ($rv, $out) = &ca_ossl('genpkey', @gen, '-out', &ca_key_file());
return $out if ($rv);
chmod(0600, &ca_key_file());
my $ku = 'critical,keyCertSign,cRLSign,digitalSignature';
# SCEP clients encrypt their request to the CA certificate itself, which
# some of them only do when keyEncipherment is set.
$ku .= ',keyEncipherment' if ($o{'scep'} && $o{'keytype'} =~ /^rsa/);
&ca_write_file("$tmp/req.cnf", <<EOF);
[ req ]
distinguished_name = dn
prompt = no
utf8 = yes
[ dn ]
[ v3_ca ]
basicConstraints = critical,CA:TRUE
keyUsage = $ku
subjectKeyIdentifier = hash
authorityKeyIdentifier = keyid:always
EOF
my $md = $o{'md'} =~ /^sha(256|384|512)$/ ? $o{'md'} : 'sha256';
my $days = $o{'days'} =~ /^\d+$/ ? $o{'days'} : 3650;
($rv, $out) = &ca_ossl('req', '-x509', '-new', '-utf8', '-key', &ca_key_file(),
		       '-subj', &ca_subj_string($o{'dn'}), '-days', $days, "-$md",
		       '-config', "$tmp/req.cnf", '-extensions', 'v3_ca',
		       '-out', &ca_cert_file());
if ($rv) {
	unlink(&ca_key_file(), &ca_cert_file());
	return $out;
	}
chmod(0644, &ca_cert_file());
&ca_write_file(&ca_path('ca/index.txt'), '');
&ca_write_file(&ca_path('ca/index.txt.attr'), "unique_subject = no\n");
&ca_write_file(&ca_path('ca/crlnumber'), "1000\n");
&ca_write_file(&ca_path('ca/serial'), "01\n");
foreach my $t (&ca_default_templates()) {
	&ca_save_template($t) if (!&ca_get_template($t->{'id'}));
	}
return &ca_gencrl();
}

# ---------------------------------------------------------------------
# Templates
# ---------------------------------------------------------------------

our @KEY_USAGES = ('digitalSignature', 'nonRepudiation', 'keyEncipherment',
		   'dataEncipherment', 'keyAgreement', 'keyCertSign', 'cRLSign');
our @EXT_KEY_USAGES = ('serverAuth', 'clientAuth', 'codeSigning', 'emailProtection',
		       'timeStamping', 'OCSPSigning', 'ipsecIKE', 'msSmartcardLogin');

sub ca_default_templates
{
return (
	{ 'id' => 'WebServer', 'name' => 'Webserver', 'days' => 730,
	  'ku' => 'digitalSignature,keyEncipherment', 'eku' => 'serverAuth',
	  'ca' => 0, 'cn_as_san' => 1 },
	{ 'id' => 'Computer', 'name' => 'Computer', 'days' => 365,
	  'ku' => 'digitalSignature,keyEncipherment', 'eku' => 'serverAuth,clientAuth',
	  'ca' => 0, 'cn_as_san' => 1 },
	{ 'id' => 'User', 'name' => 'Benutzer', 'days' => 365,
	  'ku' => 'digitalSignature,keyEncipherment', 'eku' => 'clientAuth,emailProtection',
	  'ca' => 0, 'cn_as_san' => 0 },
	{ 'id' => 'IPSec', 'name' => 'IPSec (Router/VPN)', 'days' => 730,
	  'ku' => 'digitalSignature,keyEncipherment', 'eku' => 'serverAuth,clientAuth,ipsecIKE',
	  'ca' => 0, 'cn_as_san' => 1 },
	{ 'id' => 'SubCA', 'name' => 'Untergeordnete Zertifizierungsstelle', 'days' => 1825,
	  'ku' => 'digitalSignature,keyCertSign,cRLSign', 'eku' => '',
	  'ca' => 1, 'cn_as_san' => 0 },
	);
}

sub ca_valid_template_id { my ($id) = @_; return $id =~ /^[A-Za-z0-9_-]{1,40}$/; }

sub ca_get_template
{
my ($id) = @_;
return undef if (!&ca_valid_template_id($id));
my $t = &ca_read_kv(&ca_path("templates/$id.tmpl"));
$t->{'id'} = $id if ($t);
return $t;
}

sub ca_list_templates
{
my @t;
opendir(my $dh, &ca_path('templates')) || return ();
foreach my $f (readdir($dh)) {
	next if ($f !~ /^(.*)\.tmpl$/);
	my $t = &ca_get_template($1);
	push(@t, $t) if ($t);
	}
closedir($dh);
return sort { lc($a->{'name'}) cmp lc($b->{'name'}) } @t;
}

sub ca_save_template
{
my ($t) = @_;
return "Invalid template ID" if (!&ca_valid_template_id($t->{'id'}));
&ca_mkdirs() if (!-d &ca_path('templates'));
my %h = map { $_ => $t->{$_} } ('name', 'days', 'ku', 'eku', 'ca', 'cn_as_san',
	# automatic enrollment (ca-enroll.pl)
	'ae', 'ae_type', 'ae_groups', 'oid', 'rev', 'minkey', 'renew_days');
return &ca_write_kv(&ca_path("templates/$t->{'id'}.tmpl"), \%h);
}

sub ca_delete_template
{
my ($id) = @_;
return if (!&ca_valid_template_id($id));
unlink(&ca_path("templates/$id.tmpl"));
}

# ---------------------------------------------------------------------
# Requests
# ---------------------------------------------------------------------

sub ca_next_id
{
my $lock = &ca_lock();
my $id = (&ca_read_file(&ca_path('requests/.lastid')) || 0) + 1;
&ca_write_file(&ca_path('requests/.lastid'), "$id\n");
close($lock);
return $id;
}

sub ca_get_request
{
my ($id) = @_;
return undef if ($id !~ /^\d+$/);
my $r = &ca_read_kv(&ca_path("requests/$id.info"));
return undef if (!$r);
$r->{'id'} = $id;
return $r;
}

sub ca_request_csr { my ($id) = @_; return &ca_read_file(&ca_path("requests/$id.csr")); }

sub ca_save_request
{
my ($r) = @_;
my %h = %$r;
delete($h{'id'});
return &ca_write_kv(&ca_path("requests/$r->{'id'}.info"), \%h);
}

# Creates a request from a normalized PEM CSR. Returns the request hash.
sub ca_new_request
{
my ($pem, %attrs) = @_;
my $info = &ca_csr_info($pem);
my $id = &ca_next_id();
&ca_write_file(&ca_path("requests/$id.csr"), $pem);
my $r = { 'id' => $id, 'status' => 'pending', 'submitted' => time(),
	  'subject' => $info->{'subject'}, 'cn' => $info->{'cn'},
	  'csr_sans' => join("\n", @{$info->{'sans'}}), %attrs };
&ca_save_request($r);
return $r;
}

sub ca_list_requests
{
my @r;
opendir(my $dh, &ca_path('requests')) || return ();
foreach my $f (readdir($dh)) {
	next if ($f !~ /^(\d+)\.info$/);
	my $r = &ca_get_request($1);
	push(@r, $r) if ($r);
	}
closedir($dh);
return sort { $b->{'id'} <=> $a->{'id'} } @r;
}

sub ca_find_request
{
my ($key, $val) = @_;
foreach my $r (&ca_list_requests()) {
	return $r if (defined($r->{$key}) && $r->{$key} eq $val);
	}
return undef;
}

# SAN entries a template would put into a certificate for this CSR
sub ca_default_sans
{
my ($r, $t) = @_;
my @sans = grep { $_ ne '' } split(/\n/, $r->{'csr_sans'} || '');
if (!@sans && $t && $t->{'cn_as_san'} && $r->{'cn'} =~ /^[A-Za-z0-9*][A-Za-z0-9.*-]*$/) {
	push(@sans, ($r->{'cn'} =~ /^\d+\.\d+\.\d+\.\d+$/ ? 'IP:' : 'DNS:') . $r->{'cn'});
	}
return @sans;
}

sub ca_valid_san
{
my ($s) = @_;
return 1 if ($s =~ /^DNS:[A-Za-z0-9*_.-]+$/);
return 1 if ($s =~ /^IP:[0-9A-Fa-f.:]+$/);
return 1 if ($s =~ /^email:[^\s,\@]+\@[^\s,\@]+$/);
return 1 if ($s =~ /^URI:[^\s,]+$/);
return 1 if ($s =~ /^UPN:[^\s,\@]+\@[^\s,\@]+$/);
return 0;
}

# Signs a pending request. Returns undef on success or an error message.
# $x (optional, used by ca-enroll.pl) replaces what otherwise comes from the
# request: subject => '/CN=...', san_der => SAN extension in DER (@$sans is
# then only recorded), ext => { OID => DER } for additional extensions.
sub ca_issue
{
my ($id, $tid, $sans, $who, $x) = @_;
$x ||= {};
my $r = &ca_get_request($id) || return "Request $id not found";
return "Request $id is not pending" if ($r->{'status'} ne 'pending');
my $t = &ca_get_template($tid) || return "Template $tid not found";
foreach my $s ($x->{'san_der'} ? () : @$sans) {
	return "Invalid subject alternative name: $s" if (!&ca_valid_san($s));
	}
my $ca = &ca_info() || return "CA certificate missing";
my $days = $t->{'days'} =~ /^\d+$/ ? $t->{'days'} : 365;
my $left = int(($ca->{'notafter'} - time()) / 86400);
$days = $left if ($left < $days);
return "The CA certificate expires too soon" if ($days < 1);

my $tmp = &ca_tmpdir();
my @ext = ('[ ext ]');
push(@ext, $t->{'ca'} ? 'basicConstraints = critical,CA:TRUE,pathlen:0'
		      : 'basicConstraints = critical,CA:FALSE');
push(@ext, "keyUsage = critical,$t->{'ku'}") if ($t->{'ku'});
push(@ext, "extendedKeyUsage = $t->{'eku'}") if ($t->{'eku'});
push(@ext, 'subjectKeyIdentifier = hash', 'authorityKeyIdentifier = keyid,issuer');
my $base = $config{'base_url'};
$base =~ s/\/+$// if ($base);
if ($base && $base =~ /^https?:\/\/\S+$/) {
	push(@ext, "crlDistributionPoints = URI:$base/crl.crl");
	push(@ext, "authorityInfoAccess = caIssuers;URI:$base/ca.crt");
	}
foreach my $oid (sort keys %{$x->{'ext'} || {}}) {
	push(@ext, "$oid = DER:" . unpack('H*', $x->{'ext'}->{$oid}));
	}
if ($x->{'san_der'}) {
	push(@ext, 'subjectAltName = DER:' . unpack('H*', $x->{'san_der'}));
	}
elsif (@$sans) {
	push(@ext, 'subjectAltName = @alt', '[ alt ]');
	my %n;
	foreach my $s (@$sans) {
		my ($type, $val) = split(/:/, $s, 2);
		# Windows logon name, as an otherName of type User Principal Name
		($type, $val) = ('otherName', "msUPN;UTF8:$val") if ($type eq 'UPN');
		$n{$type}++;
		push(@ext, "$type.$n{$type} = $val");
		}
	}
&ca_write_file("$tmp/ext.cnf", join("\n", @ext) . "\n");
&ca_write_file("$tmp/req.pem", &ca_request_csr($id));
my @force;
if ($x->{'subject'}) {
	# Take only the public key from the request: sign a request of our own
	# with the wanted subject (its key is thrown away) and put that key in
	my ($rv, $out) = &ca_ossl('req', '-in', "$tmp/req.pem", '-noout', '-pubkey',
				  '-out', "$tmp/pub.pem");
	return $out if ($rv);
	&ca_write_file("$tmp/own.cnf", "[req]\ndistinguished_name=dn\nprompt=no\n[dn]\n");
	($rv, $out) = &ca_ossl('genpkey', '-algorithm', 'EC', '-pkeyopt',
			       'ec_paramgen_curve:P-256', '-out', "$tmp/own.key");
	return $out if ($rv);
	($rv, $out) = &ca_ossl('req', '-new', '-key', "$tmp/own.key", '-utf8',
			       '-config', "$tmp/own.cnf", '-subj', $x->{'subject'},
			       '-out', "$tmp/req.pem");
	return $out if ($rv);
	@force = ('-force_pubkey', "$tmp/pub.pem");
	}

my $serial = &ca_random_bytes(16);
substr($serial, 0, 1) = chr((ord(substr($serial, 0, 1)) & 0x7f) | 0x10);
$serial = uc(unpack('H*', $serial));
my $certfile = &ca_path("certs/$serial.pem");
my $md = ($config{'md'} || '') =~ /^sha(256|384|512)$/ ? $config{'md'} : 'sha256';
my ($rv, $out) = &ca_ossl('x509', '-req', '-in', "$tmp/req.pem",
			  '-CA', &ca_cert_file(), '-CAkey', &ca_key_file(),
			  '-set_serial', "0x$serial", '-days', $days, "-$md",
			  '-extfile', "$tmp/ext.cnf", '-extensions', 'ext',
			  @force,
			  '-out', $certfile);
return $out if ($rv);
chmod(0644, $certfile);
my $ci = &ca_cert_info($certfile);
my ($rv2, $oneline) = &ca_ossl('x509', '-in', $certfile, '-noout', '-subject',
			       '-nameopt', 'compat');
$oneline =~ s/^subject=\s*//;
$oneline =~ s/[\r\n\t]+/ /g;
$oneline = "/CN=$serial" if ($oneline !~ /\S/);

my $lock = &ca_lock();
open(my $fh, '>>', &ca_path('ca/index.txt')) || return "index.txt: $!";
print $fh join("\t", 'V', &ca_index_time($ci->{'notafter'}), '', $serial,
		     'unknown', $oneline), "\n";
close($fh);
close($lock);

$r->{'status'} = 'issued';
$r->{'serial'} = $serial;
$r->{'template'} = $tid;
$r->{'issued'} = time();
$r->{'issued_by'} = $who || '';
$r->{'subject'} = $ci->{'subject'};
$r->{'cn'} = $ci->{'cn'};
$r->{'notbefore'} = $ci->{'notbefore'};
$r->{'notafter'} = $ci->{'notafter'};
$r->{'sans'} = join("\n", @$sans);
&ca_save_request($r);
return undef;
}

sub ca_deny
{
my ($id, $reason, $who) = @_;
my $r = &ca_get_request($id) || return "Request $id not found";
return "Request $id is not pending" if ($r->{'status'} ne 'pending');
$r->{'status'} = 'denied';
$r->{'error'} = $reason;
$r->{'denied'} = time();
$r->{'denied_by'} = $who || '';
&ca_save_request($r);
return undef;
}

sub ca_cert_path
{
my ($serial) = @_;
return undef if ($serial !~ /^[0-9A-F]+$/);
my $f = &ca_path("certs/$serial.pem");
return -r $f ? $f : undef;
}

# ---------------------------------------------------------------------
# Revocation and CRL
# ---------------------------------------------------------------------

our @REVOKE_REASONS = ('unspecified', 'keyCompromise', 'CACompromise', 'affiliationChanged',
		       'superseded', 'cessationOfOperation', 'certificateHold');

# serial -> { status => V|R|E, expires, revoked, reason }
sub ca_read_index
{
my %idx;
my $d = &ca_read_file(&ca_path('ca/index.txt')) || '';
foreach my $line (split(/\n/, $d)) {
	my @f = split(/\t/, $line);
	next if (@f < 4);
	my ($rdate, $reason) = split(/,/, $f[2]);
	$idx{uc($f[3])} = { 'status' => $f[0], 'expires' => &ca_parse_index_time($f[1]),
			    'revoked' => $rdate ? &ca_parse_index_time($rdate) : undef,
			    'reason' => $reason || ($rdate ? 'unspecified' : '') };
	}
return \%idx;
}

sub ca_set_revocation
{
my ($serial, $reason) = @_;
my $lock = &ca_lock();
my $file = &ca_path('ca/index.txt');
my $d = &ca_read_file($file) || '';
my $found = 0;
my @out;
foreach my $line (split(/\n/, $d)) {
	my @f = split(/\t/, $line, -1);
	if (@f >= 4 && uc($f[3]) eq $serial) {
		$found = 1;
		if (defined($reason)) {
			$f[0] = 'R';
			$f[2] = &ca_index_time(time()) .
				($reason ne 'unspecified' ? ",$reason" : '');
			}
		else {
			$f[0] = 'V';
			$f[2] = '';
			}
		$line = join("\t", @f);
		}
	push(@out, $line);
	}
&ca_write_file($file, join("\n", @out) . "\n") if ($found);
close($lock);
return $found ? &ca_gencrl() : "Serial $serial not found";
}

sub ca_revoke
{
my ($serial, $reason) = @_;
$reason = 'unspecified' if (!grep { $_ eq $reason } @REVOKE_REASONS);
my $idx = &ca_read_index();
return "Serial $serial not found" if (!$idx->{$serial});
return "Already revoked" if ($idx->{$serial}->{'status'} eq 'R');
return &ca_set_revocation($serial, $reason);
}

# Only certificates on hold can be reinstated, as with Microsoft's CA
sub ca_unrevoke
{
my ($serial) = @_;
my $idx = &ca_read_index();
return "Serial $serial not found" if (!$idx->{$serial});
return "Only certificates on hold can be reinstated"
	if ($idx->{$serial}->{'reason'} ne 'certificateHold');
return &ca_set_revocation($serial, undef);
}

sub ca_gencrl
{
my $cnf = &ca_openssl_cnf();
my $lock = &ca_lock();
my ($rv, $out) = &ca_ossl('ca', '-config', $cnf, '-gencrl', '-batch',
			  '-out', &ca_crl_file() . ".new");
if (!$rv) {
	chmod(0644, &ca_crl_file() . ".new");
	rename(&ca_crl_file() . ".new", &ca_crl_file());
	}
close($lock);
return $rv ? $out : undef;
}

sub ca_crl_info
{
return undef if (!-r &ca_crl_file());
my ($rv, $out) = &ca_ossl('crl', '-in', &ca_crl_file(), '-noout', '-lastupdate',
			  '-nextupdate', '-crlnumber');
my %i;
$i{'last'} = &ca_parse_date($1) if ($out =~ /lastUpdate=\s*(.*)/);
$i{'next'} = &ca_parse_date($1) if ($out =~ /nextUpdate=\s*(.*)/);
$i{'number'} = $1 if ($out =~ /crlNumber=\s*(?:0x)?(\S+)/);
return \%i;
}

# Republish once half of the CRL's lifetime has passed
sub ca_refresh_crl
{
return undef if (!&ca_exists());
my $i = &ca_crl_info();
if (!$i || !$i->{'next'} || !$i->{'last'} ||
    time() > $i->{'last'} + ($i->{'next'} - $i->{'last'}) / 2) {
	return &ca_gencrl();
	}
return undef;
}

# ---------------------------------------------------------------------
# Export (downloads)
# ---------------------------------------------------------------------

sub ca_safe_filename
{
my ($n) = @_;
$n =~ s/[^A-Za-z0-9._-]+/_/g;
$n =~ s/^_+|_+$//g;
return $n ne '' ? $n : 'certnew';
}

# what: cert | ca | crl. format: pem, der, p7b, p7b_der, chain_pem
# Returns (data, content-type, filename) or (undef, error)
sub ca_export
{
my ($what, $serial, $format) = @_;
my $tmp = &ca_tmpdir();
my ($file, $name);
if ($what eq 'cert') {
	$file = &ca_cert_path($serial) || return (undef, 'Certificate not found');
	my $ci = &ca_cert_info($file);
	$name = &ca_safe_filename($ci->{'cn'} || $serial);
	}
elsif ($what eq 'ca') {
	$file = &ca_cert_file();
	$name = &ca_safe_filename(&ca_info()->{'cn'});
	}
elsif ($what eq 'crl') {
	&ca_refresh_crl();
	$name = &ca_safe_filename(&ca_info()->{'cn'});
	my ($rv, $out) = &ca_ossl('crl', '-in', &ca_crl_file(),
				  '-outform', $format eq 'der' ? 'DER' : 'PEM', '-out', "$tmp/o");
	return (undef, $out) if ($rv);
	return (&ca_read_file("$tmp/o"), 'application/pkix-crl', "$name.crl");
	}
else {
	return (undef, 'Unknown object');
	}
my @chain = ('-certfile', $file);
push(@chain, '-certfile', &ca_cert_file()) if ($what eq 'cert');
my ($rv, $out);
if ($format eq 'der') {
	($rv, $out) = &ca_ossl('x509', '-in', $file, '-outform', 'DER', '-out', "$tmp/o");
	return $rv ? (undef, $out) : (&ca_read_file("$tmp/o"), 'application/pkix-cert', "$name.cer");
	}
elsif ($format eq 'p7b' || $format eq 'p7b_der') {
	($rv, $out) = &ca_ossl('crl2pkcs7', '-nocrl', @chain,
			       '-outform', $format eq 'p7b' ? 'PEM' : 'DER', '-out', "$tmp/o");
	return $rv ? (undef, $out) : (&ca_read_file("$tmp/o"), 'application/x-pkcs7-certificates', "$name.p7b");
	}
elsif ($format eq 'chain_pem') {
	my $d = '';
	foreach my $f ($what eq 'cert' ? ($file, &ca_cert_file()) : ($file)) {
		($rv, $out) = &ca_ossl('x509', '-in', $f, '-outform', 'PEM', '-out', "$tmp/o");
		return (undef, $out) if ($rv);
		$d .= &ca_read_file("$tmp/o");
		}
	return ($d, 'application/x-pem-file', "$name-chain.pem");
	}
else {
	($rv, $out) = &ca_ossl('x509', '-in', $file, '-outform', 'PEM', '-out', "$tmp/o");
	return $rv ? (undef, $out) : (&ca_read_file("$tmp/o"), 'application/pkix-cert', "$name.cer");
	}
}

# Password protected PKCS#12 with CA key and certificate
sub ca_backup_p12
{
my ($pass) = @_;
my $tmp = &ca_tmpdir();
my ($rv, $out) = &ca_ossl({ 'env' => { 'CA_P12_PASS' => $pass } },
	'pkcs12', '-export', '-in', &ca_cert_file(), '-inkey', &ca_key_file(),
	'-name', &ca_info()->{'cn'}, '-passout', 'env:CA_P12_PASS', '-out', "$tmp/ca.p12");
return $rv ? (undef, $out) : (&ca_read_file("$tmp/ca.p12"), undef);
}

# ---------------------------------------------------------------------
# SCEP one-time challenge passwords (like NDES's mscep_admin page)
# ---------------------------------------------------------------------

sub ca_otp_file { return &ca_path('scep/otp'); }

sub ca_otp_list
{
my @l;
foreach my $line (split(/\n/, &ca_read_file(&ca_otp_file()) || '')) {
	my ($p, $exp) = split(/\s+/, $line);
	push(@l, [ $p, $exp ]) if ($p && $exp && $exp > time());
	}
return @l;
}

sub ca_otp_create
{
my ($minutes) = @_;
$minutes = 60 if (!$minutes || $minutes !~ /^\d+$/);
my $pw = uc(unpack('H*', &ca_random_bytes(8)));
my $exp = time() + $minutes * 60;
my $lock = &ca_lock();
my @l = &ca_otp_list();
push(@l, [ $pw, $exp ]);
&ca_write_file(&ca_otp_file(), join('', map { "$_->[0] $_->[1]\n" } @l));
close($lock);
return ($pw, $exp);
}

sub ca_otp_consume
{
my ($pw) = @_;
return 0 if (!defined($pw) || $pw eq '');
my $lock = &ca_lock();
my @l = &ca_otp_list();
my @keep = grep { $_->[0] ne $pw } @l;
my $ok = @keep < @l ? 1 : 0;
&ca_write_file(&ca_otp_file(), join('', map { "$_->[0] $_->[1]\n" } @keep)) if ($ok);
close($lock);
return $ok;
}

sub ca_const_eq
{
my ($a, $b) = @_;
return 0 if (!defined($a) || !defined($b) || length($a) != length($b));
my $d = 0;
$d |= ord(substr($a, $_, 1)) ^ ord(substr($b, $_, 1)) for (0 .. length($a) - 1);
return $d == 0;
}

# ---------------------------------------------------------------------
# Minimal DER encoder / parser for the SCEP envelope
# ---------------------------------------------------------------------

sub der_len
{
my ($l) = @_;
return chr($l) if ($l < 128);
my $b = '';
while ($l) { $b = chr($l & 255) . $b; $l >>= 8; }
return chr(0x80 | length($b)) . $b;
}
sub der_tlv { my ($t, $c) = @_; return chr($t) . &der_len(length($c)) . $c; }
sub der_seq { return &der_tlv(0x30, join('', @_)); }
sub der_set { return &der_tlv(0x31, join('', sort @_)); }
sub der_null { return "\x05\x00"; }
sub der_octet { return &der_tlv(0x04, $_[0]); }
sub der_printable { return &der_tlv(0x13, $_[0]); }
sub der_ctx { my ($n, $c) = @_; return &der_tlv(0xA0 + $n, $c); }
sub der_int
{
my ($n) = @_;
my $b = '';
do { $b = chr($n & 255) . $b; $n >>= 8; } while ($n);
$b = "\0" . $b if (ord($b) & 0x80);
return &der_tlv(0x02, $b);
}
sub der_oid
{
my @p = split(/\./, $_[0]);
my $b = chr(40 * $p[0] + $p[1]);
foreach my $n (@p[2 .. $#p]) {
	my @x = ($n & 0x7f);
	$n >>= 7;
	while ($n) { unshift(@x, 0x80 | ($n & 0x7f)); $n >>= 7; }
	$b .= pack('C*', @x);
	}
return &der_tlv(0x06, $b);
}

# (tag, header length, content length) of the element at $off
sub der_read
{
my ($buf, $off) = @_;
return () if ($off + 2 > length($buf));
my $tag = ord(substr($buf, $off, 1));
my $l = ord(substr($buf, $off + 1, 1));
my $hdr = 2;
if ($l & 0x80) {
	my $n = $l & 0x7f;
	return () if ($n == 0 || $n > 4);
	$l = 0;
	$l = ($l << 8) | ord(substr($buf, $off + 1 + $_, 1)) for (1 .. $n);
	$hdr += $n;
	}
return () if ($off + $hdr + $l > length($buf));
return ($tag, $hdr, $l);
}

sub der_children
{
my ($buf, $off) = @_;
my ($t, $h, $l) = &der_read($buf, $off);
return () if (!defined($t));
my ($p, $end) = ($off + $h, $off + $h + $l);
my @c;
while ($p < $end) {
	my ($ct, $ch, $cl) = &der_read($buf, $p);
	last if (!defined($ct));
	push(@c, { 'tag' => $ct, 'off' => $p, 'hdr' => $ch, 'len' => $cl });
	$p += $ch + $cl;
	}
return @c;
}

sub der_content { my ($buf, $e) = @_; return substr($buf, $e->{'off'} + $e->{'hdr'}, $e->{'len'}); }
sub der_raw { my ($buf, $e) = @_; return substr($buf, $e->{'off'}, $e->{'hdr'} + $e->{'len'}); }

sub der_oid_str
{
my ($c) = @_;
my @b = unpack('C*', $c);
return '' if (!@b);
my $first = shift(@b);
my @p = (int($first / 40), $first % 40);
my $n = 0;
foreach my $x (@b) {
	$n = ($n << 7) | ($x & 0x7f);
	if (!($x & 0x80)) { push(@p, $n); $n = 0; }
	}
return join('.', @p);
}

# ---------------------------------------------------------------------
# SCEP (RFC 8894)
# ---------------------------------------------------------------------

our $SCEP_OID = '2.16.840.1.113733.1.9.';
our %DIGESTS = (
	'1.3.14.3.2.26'           => 'sha1',
	'2.16.840.1.101.3.4.2.1'  => 'sha256',
	'2.16.840.1.101.3.4.2.2'  => 'sha384',
	'2.16.840.1.101.3.4.2.3'  => 'sha512',
	'1.2.840.113549.2.5'      => 'md5',
	);
our %CIPHERS = (
	'1.2.840.113549.3.7'      => 'des3',
	'1.3.14.3.2.7'            => 'des',
	'2.16.840.1.101.3.4.1.2'  => 'aes128',
	'2.16.840.1.101.3.4.1.22' => 'aes192',
	'2.16.840.1.101.3.4.1.42' => 'aes256',
	);

sub scep_caps
{
return join("\n", 'POSTPKIOperation', 'Renewal', 'SHA-1', 'SHA-256', 'SHA-512',
		  'AES', 'DES3', 'SCEPStandard') . "\n";
}

sub scep_digest
{
my ($md, $data) = @_;
return Digest::MD5::md5($data) if ($md eq 'md5');
return Digest::SHA::sha1($data) if ($md eq 'sha1');
return Digest::SHA::sha384($data) if ($md eq 'sha384');
return Digest::SHA::sha512($data) if ($md eq 'sha512');
return Digest::SHA::sha256($data);
}

# Signed attributes and digest algorithm of a (DER) SignedData message
sub scep_parse_signed
{
my ($buf) = @_;
my @ci = &der_children($buf, 0);
return undef if (@ci < 2 || &der_oid_str(&der_content($buf, $ci[0])) ne '1.2.840.113549.1.7.2');
my ($sdseq) = &der_children($buf, $ci[1]->{'off'});
my @sd = &der_children($buf, $sdseq->{'off'});
my ($siset) = grep { $_->{'tag'} == 0x31 } reverse(@sd);
return undef if (!$siset);
my ($si) = &der_children($buf, $siset->{'off'});
my @sif = &der_children($buf, $si->{'off'});
my %m;
my ($dalg) = &der_children($buf, $sif[2]->{'off'});
$m{'digest_oid'} = &der_oid_str(&der_content($buf, $dalg));
my ($attrs) = grep { $_->{'tag'} == 0xA0 } @sif;
return undef if (!$attrs);
foreach my $a (&der_children($buf, $attrs->{'off'})) {
	my ($oid, $set) = &der_children($buf, $a->{'off'});
	my ($val) = &der_children($buf, $set->{'off'});
	my $o = &der_oid_str(&der_content($buf, $oid));
	my $v = &der_content($buf, $val);
	$m{'messageType'} = $v if ($o eq $SCEP_OID . '2');
	$m{'senderNonce'} = $v if ($o eq $SCEP_OID . '5');
	$m{'transactionID'} = $v if ($o eq $SCEP_OID . '7');
	}
return \%m;
}

sub scep_envelope_cipher
{
my ($buf) = @_;
my @ci = &der_children($buf, 0);
return undef if (@ci < 2);
my ($ed) = &der_children($buf, $ci[1]->{'off'});
my @f = &der_children($buf, $ed->{'off'});
my ($eci) = grep { $_->{'tag'} == 0x30 } @f[1 .. $#f];
return undef if (!$eci);
my (undef, $alg) = &der_children($buf, $eci->{'off'});
my ($oid) = &der_children($buf, $alg->{'off'});
return $CIPHERS{&der_oid_str(&der_content($buf, $oid))};
}

# IssuerAndSerialNumber -> serial in index.txt notation
sub scep_serial_from_ias
{
my ($buf) = @_;
my (undef, $int) = &der_children($buf, 0);
return undef if (!$int || $int->{'tag'} != 0x02);
my $s = uc(unpack('H*', &der_content($buf, $int)));
$s =~ s/^(00)+(?=.)//;
return $s;
}

# Issuer name and serial (raw DER) of the CA certificate
sub scep_ca_ids
{
my ($cader) = @_;
my ($tbs) = &der_children($cader, 0);
my @f = &der_children($cader, $tbs->{'off'});
shift(@f) if ($f[0]->{'tag'} == 0xA0);
return (&der_raw($cader, $f[2]), &der_raw($cader, $f[0]));
}

sub scep_ca_der
{
my $tmp = &ca_tmpdir();
&ca_ossl('x509', '-in', &ca_cert_file(), '-outform', 'DER', '-out', "$tmp/ca.der");
return &ca_read_file("$tmp/ca.der");
}

# Builds a CertRep. %o: status (0/2/3), failinfo, transid, nonce, md, md_oid, content
sub scep_certrep
{
my (%o) = @_;
my $tmp = &ca_tmpdir();
my $cader = &scep_ca_der();
my ($issuer, $serial) = &scep_ca_ids($cader);
my $data = defined($o{'content'}) ? $o{'content'} : '';
my $md = $o{'md'} || 'sha256';
my @attrs = (
	&der_seq(&der_oid('1.2.840.113549.1.9.3'), &der_set(&der_oid('1.2.840.113549.1.7.1'))),
	&der_seq(&der_oid('1.2.840.113549.1.9.4'), &der_set(&der_octet(&scep_digest($md, $data)))),
	&der_seq(&der_oid($SCEP_OID . '2'), &der_set(&der_printable('3'))),
	&der_seq(&der_oid($SCEP_OID . '3'), &der_set(&der_printable($o{'status'}))),
	&der_seq(&der_oid($SCEP_OID . '5'), &der_set(&der_octet(&ca_random_bytes(16)))),
	&der_seq(&der_oid($SCEP_OID . '6'), &der_set(&der_octet($o{'nonce'}))),
	&der_seq(&der_oid($SCEP_OID . '7'), &der_set(&der_printable($o{'transid'}))),
	);
push(@attrs, &der_seq(&der_oid($SCEP_OID . '4'), &der_set(&der_printable($o{'failinfo'}))))
	if ($o{'status'} eq '2');
my $attrset = &der_set(@attrs);
&ca_write_file("$tmp/attrs", $attrset);
my ($rv, $out) = &ca_ossl('dgst', "-$md", '-sign', &ca_key_file(), '-out', "$tmp/sig", "$tmp/attrs");
return undef if ($rv);
my $sig = &ca_read_file("$tmp/sig");
my $algid = &der_seq(&der_oid($o{'md_oid'}), &der_null());
my $si = &der_seq(&der_int(1), &der_seq($issuer, $serial), $algid,
		  "\xA0" . substr($attrset, 1),
		  &der_seq(&der_oid('1.2.840.113549.1.1.1'), &der_null()),
		  &der_octet($sig));
my $encap = &der_seq(&der_oid('1.2.840.113549.1.7.1'),
		     defined($o{'content'}) ? &der_ctx(0, &der_octet($data)) : ());
my $sd = &der_seq(&der_int(1), &der_set($algid), $encap, &der_ctx(0, $cader), &der_set($si));
return &der_seq(&der_oid('1.2.840.113549.1.7.2'), &der_ctx(0, $sd));
}

# Degenerate PKCS#7 (certs or CRL only), encrypted for the requester
sub scep_wrap_for
{
my ($signer_pem_file, $cipher, @p7args) = @_;
my $tmp = &ca_tmpdir();
my ($rv, $out) = &ca_ossl('crl2pkcs7', @p7args, '-outform', 'DER', '-out', "$tmp/degen.der");
return (undef, $out) if ($rv);
my @c = $cipher eq 'des' ? ('-des', '-provider', 'legacy', '-provider', 'default') : ("-$cipher");
($rv, $out) = &ca_ossl('cms', '-encrypt', '-binary', '-in', "$tmp/degen.der", '-outform', 'DER',
		       '-out', "$tmp/env.der", @c, $signer_pem_file);
if ($rv && $cipher eq 'des') {
	($rv, $out) = &ca_ossl('cms', '-encrypt', '-binary', '-in', "$tmp/degen.der",
			       '-outform', 'DER', '-out', "$tmp/env.der", '-des3', $signer_pem_file);
	}
return $rv ? (undef, $out) : (&ca_read_file("$tmp/env.der"), undef);
}

sub scep_log
{
my ($msg) = @_;
if (open(my $fh, '>>', &ca_path('scep.log'))) {
	print $fh strftime("%Y-%m-%d %H:%M:%S", localtime()), " $msg\n";
	close($fh);
	}
}

# Is this the same request again (its answer got lost), for which the
# certificate already exists? Devices like Cisco IOS derive the transaction
# ID from their key, so a renewal or a new enrollment after a revocation
# comes with an ID that is already known, but needs a new certificate.
sub scep_is_repeat
{
my ($prev, $ci, $sinfo) = @_;
return 0 if (!$prev->{'issued'} || $prev->{'issued'} < time() - 86400);
return 0 if ($sinfo && $sinfo->{'serial'} eq $prev->{'serial'});
my $e = &ca_read_index()->{$prev->{'serial'}};
return 0 if (!$e || $e->{'status'} ne 'V');
my $old = &ca_csr_info(&ca_request_csr($prev->{'id'}));
foreach my $k ('subject', 'challenge') {
	return 0 if ((defined($old->{$k}) ? $old->{$k} : '') ne (defined($ci->{$k}) ? $ci->{$k} : ''));
	}
return join("\n", @{$old->{'sans'}}) eq join("\n", @{$ci->{'sans'}}) ? 1 : 0;
}

# A renewal without password may only ask for the names of the certificate
# it is signed with
sub scep_same_names
{
my ($ci, $sinfo) = @_;
return 0 if ($ci->{'subject'} ne $sinfo->{'subject'});
my %have = map { lc($_) => 1 } @{$sinfo->{'sans'}};
return (grep { !$have{lc($_)} } @{$ci->{'sans'}}) ? 0 : 1;
}

# Handles a PKIOperation message. Returns (http-status, content-type, body)
sub scep_pkioperation
{
my ($msg, $client) = @_;
return (500, 'text/plain', "CA not configured\n") if (!&ca_exists());
my $tmp = &ca_tmpdir();
&ca_write_file("$tmp/req.der", $msg);

# Signature check (proof of possession of the signer key) and unwrap
my ($rv, $out) = &ca_ossl('cms', '-verify', '-noverify', '-binary', '-inform', 'DER',
			  '-in', "$tmp/req.der", '-out', "$tmp/env.der",
			  '-signer', "$tmp/signer.pem");
if ($rv) {
	&scep_log("$client PKIOperation bad signature: " . (split(/\n/, $out))[0]);
	return (400, 'text/plain', "Bad request\n");
	}
# Re-encode as DER (requests may use BER) before reading the attributes
&ca_ossl('cms', '-cmsout', '-inform', 'DER', '-in', "$tmp/req.der",
	 '-outform', 'DER', '-out', "$tmp/norm.der");
my $m = &scep_parse_signed(&ca_read_file("$tmp/norm.der") || '');
if (!$m || !defined($m->{'messageType'}) || !defined($m->{'transactionID'})) {
	&scep_log("$client PKIOperation unparsable message");
	return (400, 'text/plain', "Bad request\n");
	}
my $md = $DIGESTS{$m->{'digest_oid'}} || 'sha256';
my $md_oid = $DIGESTS{$m->{'digest_oid'}} ? $m->{'digest_oid'} : '2.16.840.1.101.3.4.2.1';
my %rep = ( 'transid' => $m->{'transactionID'}, 'nonce' => $m->{'senderNonce'} || '',
	    'md' => $md, 'md_oid' => $md_oid );
my $reply = sub {
	my ($status, $failinfo, $content, $note) = @_;
	&scep_log("$client type=$m->{'messageType'} tid=$m->{'transactionID'} " .
		  ('SUCCESS', '', 'FAILURE', 'PENDING')[$status] . ($note ? " $note" : ''));
	my $body = &scep_certrep(%rep, 'status' => $status, 'failinfo' => $failinfo,
				 'content' => $content);
	return defined($body) ? (200, 'application/x-pki-message', $body)
			      : (500, 'text/plain', "Signing failed\n");
	};

&ca_ossl('cms', '-cmsout', '-inform', 'DER', '-in', "$tmp/env.der",
	 '-outform', 'DER', '-out', "$tmp/envn.der");
my $cipher = &scep_envelope_cipher(&ca_read_file("$tmp/envn.der") || '') || 'des3';
($rv, $out) = &ca_ossl('cms', '-decrypt', '-binary', '-inform', 'DER', '-in', "$tmp/env.der",
		       '-recip', &ca_cert_file(), '-inkey', &ca_key_file(),
		       '-out', "$tmp/inner.der");
return $reply->(2, '1', undef, 'decryption failed') if ($rv);
my $signer = "$tmp/signer.pem";
my $send_cert = sub {
	my ($r, $note) = @_;
	my $f = &ca_cert_path($r->{'serial'}) || return $reply->(2, '2', undef, 'certificate file missing');
	my ($env, $err) = &scep_wrap_for($signer, $cipher, '-nocrl', '-certfile', $f);
	return $reply->(2, '2', undef, $err) if (!defined($env));
	return $reply->(0, undef, $env, $note);
	};
my $type = $m->{'messageType'} + 0;

if ($type == 19 || $type == 17) {
	# PKCSReq / RenewalReq
	my $prev = &ca_find_request('transid', $m->{'transactionID'});
	return $reply->(3, undef, undef, "request $prev->{'id'} (repeat)")
		if ($prev && $prev->{'status'} eq 'pending');
	my ($pem, $err) = &ca_normalize_csr(&ca_read_file("$tmp/inner.der"));
	return $reply->(2, '2', undef, 'invalid CSR') if (!$pem);
	my $ci = &ca_csr_info($pem);
	return $reply->(2, '1', undef, 'CSR signature invalid') if (!$ci->{'valid'});
	my $sinfo = &ca_cert_info($signer);
	return $send_cert->($prev, "request $prev->{'id'} (repeat)")
		if ($prev && $prev->{'status'} eq 'issued' && &scep_is_repeat($prev, $ci, $sinfo));

	my $approve = 0;
	my $why = '';
	my $static = $config{'scep_password'};
	if (defined($static) && $static ne '' && &ca_const_eq($ci->{'challenge'}, $static)) {
		($approve, $why) = (1, 'static password');
		}
	elsif (&ca_otp_consume($ci->{'challenge'})) {
		($approve, $why) = (1, 'one-time password');
		}
	elsif ($type == 17) {
		# Renewal: signed with a still valid certificate from this CA
		my ($vrv) = &ca_ossl('verify', '-CAfile', &ca_cert_file(), $signer);
		my $idx = &ca_read_index();
		if (!$vrv && $sinfo && $idx->{$sinfo->{'serial'}} &&
		    $idx->{$sinfo->{'serial'}}->{'status'} eq 'V' && $sinfo->{'notafter'} > time() &&
		    &scep_same_names($ci, $sinfo)) {
			($approve, $why) = (1, "renewal of $sinfo->{'serial'}");
			}
		}
	my $tid = $config{'scep_template'} || 'Computer';
	my $r = &ca_new_request($pem, 'source' => 'scep', 'requester' => "SCEP $client",
				'transid' => $m->{'transactionID'}, 'template' => $tid);
	if ($approve) {
		my $t = &ca_get_template($tid);
		my $e = &ca_issue($r->{'id'}, $tid, [ &ca_default_sans($r, $t) ], "SCEP ($why)");
		if ($e) {
			$r = &ca_get_request($r->{'id'});
			$r->{'status'} = 'failed';
			$r->{'error'} = $e;
			&ca_save_request($r);
			return $reply->(2, '2', undef, "request $r->{'id'}: $e");
			}
		return $send_cert->(&ca_get_request($r->{'id'}), "request $r->{'id'} issued ($why)");
		}
	if (($config{'scep_policy'} || 'reject') eq 'pending') {
		return $reply->(3, undef, undef, "request $r->{'id'} pending");
		}
	$r->{'status'} = 'failed';
	$r->{'error'} = 'SCEP: invalid or missing challenge password';
	&ca_save_request($r);
	return $reply->(2, '2', undef, "request $r->{'id'} rejected (password)");
	}
elsif ($type == 20) {
	# CertPoll / GetCertInitial
	my $r = &ca_find_request('transid', $m->{'transactionID'});
	return $reply->(2, '4', undef, 'unknown transaction') if (!$r);
	return $send_cert->($r, "request $r->{'id'}") if ($r->{'status'} eq 'issued');
	return $reply->(3, undef, undef, "request $r->{'id'} pending") if ($r->{'status'} eq 'pending');
	return $reply->(2, '2', undef, "request $r->{'id'} $r->{'status'}");
	}
elsif ($type == 21) {
	# GetCert
	my $serial = &scep_serial_from_ias(&ca_read_file("$tmp/inner.der") || '');
	my $r = $serial ? &ca_find_request('serial', $serial) : undef;
	return $reply->(2, '4', undef, 'unknown certificate') if (!$r);
	return $send_cert->($r, "serial $serial");
	}
elsif ($type == 22) {
	# GetCRL
	&ca_refresh_crl();
	my ($env, $err) = &scep_wrap_for($signer, $cipher, '-in', &ca_crl_file());
	return $reply->(2, '2', undef, $err) if (!defined($env));
	return $reply->(0, undef, $env, 'CRL');
	}
return $reply->(2, '2', undef, 'unsupported message type');
}

1;
