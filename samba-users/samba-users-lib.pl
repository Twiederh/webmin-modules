#!/usr/bin/perl
# samba-users-lib.pl
# Library functions for the Samba Users/Groups/Computers Webmin module.
#
# User/group/computer management goes through 'samba-tool user|group|computer ...'.
# When run locally as root on the domain controller, samba-tool talks to the
# local database directly and needs no credentials at all -- that's the
# default ("local") mode here. The "remote" mode adds -H ldap://<server> and
# the credentials from samba-ad-auth.pl, for managing the domain from a member
# server like RSAT does: either a domain sign-in inside the module (Kerberos
# ticket per Webmin user), a stored account, or root's own Kerberos ticket.
# Without a configured mode, a machine without a local sam.ldb is remote.
#
# Editing arbitrary attributes of an existing user (mail, description, ...) is
# not exposed as dedicated samba-tool subcommands, so that feature uses
# 'ldbmodify': locally against sam.ldb (no credentials needed as root on the
# DC), remotely over LDAP with the same credentials as samba-tool.

BEGIN { push(@INC, ".."); };
use WebminCore;
&init_config();
require './wm-buttons.pl';
require './samba-ad-auth.pl';

our (%text, %config, %in);

# ---------------------------------------------------------------------
# Config accessors
# ---------------------------------------------------------------------

sub samba_tool_path
{
return $config{'samba_tool'} && $config{'samba_tool'} ne '' ?
	$config{'samba_tool'} : '/usr/bin/samba-tool';
}

sub ldbmodify_path
{
return $config{'ldbmodify'} && $config{'ldbmodify'} ne '' ?
	$config{'ldbmodify'} : '/usr/bin/ldbmodify';
}

sub ldb_path
{
return $config{'ldb_path'} && $config{'ldb_path'} ne '' ?
	$config{'ldb_path'} : '/var/lib/samba/private/sam.ldb';
}

sub is_remote
{
my $m = $config{'mode'} || '';
return $m eq 'remote' ? 1 : $m eq 'local' ? 0 : !&sad_is_dc();
}

# -H ldap://server plus credentials, only in "remote" mode. In local mode
# (Webmin running on the DC itself) samba-tool operates directly on the
# local database and no arguments are needed here.
sub target_args
{
return () if (!&is_remote());
return ('-H', 'ldap://' . &sad_dc_server(), &sad_auth_args());
}

# ---------------------------------------------------------------------
# Command execution -- no shell involved, arguments go straight to exec()
# ---------------------------------------------------------------------

sub run_cmd
{
my (@args) = @_;
my %env = &is_remote() ? &sad_env() : ();
local @ENV{keys %env} = values %env;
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
# ldbmodify, which reads an LDIF changerecord from stdin).
sub run_cmd_input
{
my ($input, @args) = @_;
my %env = &is_remote() ? &sad_env() : ();
local @ENV{keys %env} = values %env;
local $SIG{'PIPE'} = 'IGNORE';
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

sub run_samba
{
my (@subargs) = @_;
my @cmd = ( &samba_tool_path(), @subargs, &target_args() );
return &run_cmd(@cmd);
}

sub run_ldb_input
{
my ($ldif) = @_;
my @cmd = ( &ldbmodify_path(), &is_remote() ? &target_args() : ('-H', &ldb_path()) );
return &run_cmd_input($ldif, @cmd);
}

# ---------------------------------------------------------------------
# Parsing helpers
# ---------------------------------------------------------------------

# Plain "one name per line" output (user/group/computer list)
sub parse_list
{
my ($out) = @_;
my @names;
foreach my $line (split(/\n/, $out)) {
	$line =~ s/^\s+//; $line =~ s/\s+$//;
	push(@names, $line) if ($line ne '');
	}
return sort { lc($a) cmp lc($b) } @names;
}

# LDIF output of 'samba-tool user|group|computer show'. Returns
# ($dn, \%attrs) where %attrs maps attribute name -> arrayref of values.
# Long lines are folded (continuation lines start with one space) and
# "attr:: " marks base64, which samba-tool uses for pictures and for DNs
# with umlauts.
sub parse_ldif
{
my ($out) = @_;
$out =~ s/\r?\n //g;
my $dn;
my %attrs;
foreach my $line (split(/\n/, $out)) {
	next if ($line =~ /^\s*#/ || $line =~ /^\s*$/);
	if ($line =~ /^([A-Za-z][A-Za-z0-9;.-]*)(::?)\s?(.*)$/) {
		my ($k, $sep, $v) = ($1, $2, $3);
		if ($sep eq '::') {
			require MIME::Base64;
			$v = MIME::Base64::decode_base64($v);
			}
		if (lc($k) eq 'dn') {
			$dn = $v;
			next;
			}
		push(@{$attrs{$k}}, $v);
		}
	}
return ($dn, \%attrs);
}

sub ldif_val
{
my ($attrs, $key) = @_;
return $attrs->{$key} && @{$attrs->{$key}} ? $attrs->{$key}[0] : '';
}

sub user_account_disabled
{
my ($attrs) = @_;
my $uac = &ldif_val($attrs, 'userAccountControl');
return ($uac ne '' && ($uac + 0) & 2) ? 1 : 0;
}

# ---------------------------------------------------------------------
# Users
# ---------------------------------------------------------------------

sub list_users { return &run_samba('user', 'list'); }
sub show_user { my ($u) = @_; return &run_samba('user', 'show', $u); }
sub delete_user { my ($u) = @_; return &run_samba('user', 'delete', $u); }
sub enable_user { my ($u) = @_; return &run_samba('user', 'enable', $u); }
sub disable_user { my ($u) = @_; return &run_samba('user', 'disable', $u); }

sub create_user
{
my ($username, $password, %opts) = @_;
my @args = ('user', 'create', $username, $password);
push(@args, '--given-name=' . $opts{'given'}) if ($opts{'given'} ne '');
push(@args, '--surname=' . $opts{'surname'}) if ($opts{'surname'} ne '');
push(@args, '--display-name=' . $opts{'display'}) if ($opts{'display'} ne '');
push(@args, '--mail-address=' . $opts{'mail'}) if ($opts{'mail'} ne '');
push(@args, '--description=' . $opts{'description'}) if ($opts{'description'} ne '');
push(@args, '--must-change-at-next-login') if ($opts{'mustchange'});
return &run_samba(@args);
}

sub setpassword_user
{
my ($u, $pw, $mustchange) = @_;
my @args = ('user', 'setpassword', $u, '--newpassword=' . $pw);
push(@args, '--must-change-at-next-login') if ($mustchange);
return &run_samba(@args);
}

sub setexpiry_user
{
my ($u, $days, $noexpiry) = @_;
my @args = ('user', 'setexpiry', $u);
push(@args, $noexpiry ? '--noexpiry' : ('--days=' . $days));
return &run_samba(@args);
}

# Editable free-form attributes for an existing user, via ldbmodify
our @USER_EDIT_ATTRS = ('displayName', 'givenName', 'sn', 'mail', 'description',
			 'telephoneNumber', 'physicalDeliveryOfficeName',
			 'department', 'company', 'title');

sub edit_user_attrs
{
my ($dn, %changes) = @_;
return &apply_ldb_changes($dn, %changes);
}

sub apply_ldb_changes
{
my ($dn, %changes) = @_;
my $ldif = "dn: $dn\nchangetype: modify\n";
foreach my $attr (sort keys %changes) {
	my $val = $changes{$attr};
	$ldif .= "replace: $attr\n";
	$ldif .= "$attr: $val\n" if ($val ne '');
	$ldif .= "-\n";
	}
return &run_ldb_input($ldif);
}

# ---------------------------------------------------------------------
# User photos
#
# 'photo' holds the large picture, 'thumbnailPhoto' the small one shown by
# Outlook and others. The browser scales the chosen file and sends finished
# JPEGs, so the server needs no imaging library; it only checks them.
# ---------------------------------------------------------------------

our @USER_PHOTO_ATTRS = ('photo', 'thumbnailPhoto');
# Edge length in pixels of the square picture made for each attribute
our %USER_PHOTO_PIXELS = ('photo' => 648, 'thumbnailPhoto' => 96);
# Size limits in bytes: the AD schema allows 102400 for thumbnailPhoto and
# has no limit for photo, 1 MB keeps the directory small
our %USER_PHOTO_MAX = ('photo' => 1024*1024, 'thumbnailPhoto' => 102400);

# MIME type of picture data that browsers can show, or undef
sub image_type
{
my ($data) = @_;
return 'image/jpeg' if ($data =~ /^\xFF\xD8\xFF/);
return 'image/png' if ($data =~ /^\x89PNG\r\n\x1A\n/);
return 'image/gif' if ($data =~ /^GIF8[79]a/);
return 'image/bmp' if ($data =~ /^BM.{4}\0\0\0\0/s);
return undef;
}

# Width and height from the frame header of a JPEG; empty list if the data
# is not a complete JPEG
sub jpeg_size
{
my ($data) = @_;
return () if ($data !~ /^\xFF\xD8\xFF/ || $data !~ /\xFF\xD9\z/);
my $pos = 2;
while ($pos + 9 <= length($data)) {
	my ($ff, $marker, $len) = unpack("CCn", substr($data, $pos, 4));
	return () if ($ff != 0xFF || $len < 2);
	if ($marker >= 0xC0 && $marker <= 0xCF &&
	    $marker != 0xC4 && $marker != 0xC8 && $marker != 0xCC) {
		my ($h, $w) = unpack("nn", substr($data, $pos + 5, 4));
		return $w && $h ? ($w, $h) : ();
		}
	return () if ($marker == 0xDA);
	$pos += 2 + $len;
	}
return ();
}

# Decode and check one submitted picture. Returns ($error, $data).
sub check_photo
{
my ($attr, $b64) = @_;
$b64 =~ s/\s+//g;
return ($text{'photo_err_none'}) if ($b64 eq '');
return ($text{'photo_err_jpeg'}) if ($b64 !~ /^[A-Za-z0-9+\/]+={0,2}\z/);
require MIME::Base64;
my $data = MIME::Base64::decode_base64($b64);
return (&text('photo_err_size', $attr, int($USER_PHOTO_MAX{$attr} / 1024)))
	if (length($data) > $USER_PHOTO_MAX{$attr});
my ($w, $h) = &jpeg_size($data);
return ($text{'photo_err_jpeg'}) if (!$w);
return (&text('photo_err_pixels', $attr, $USER_PHOTO_PIXELS{$attr}))
	if ($w > $USER_PHOTO_PIXELS{$attr} || $h > $USER_PHOTO_PIXELS{$attr});
return (undef, $data);
}

# <img> tag with the picture embedded, or a note if it is missing or in a
# format browsers cannot show (the schema describes 'photo' as G3 fax)
sub photo_html
{
my ($data, $size) = @_;
return "<i>" . $text{'photo_none'} . "</i>" if ($data eq '');
my $type = &image_type($data);
return "<i>" . $text{'photo_unknown'} . "</i>" if (!$type);
require MIME::Base64;
return "<img alt='' style='max-width:${size}px;max-height:${size}px' src='data:$type;base64," .
       MIME::Base64::encode_base64($data, '') . "'>";
}

# Gravatar identifies a picture by the SHA-256 of the trimmed, lowercase
# mail address
sub gravatar_hash
{
my ($mail) = @_;
$mail =~ s/^\s+//; $mail =~ s/\s+$//;
require Digest::SHA;
return Digest::SHA::sha256_hex(lc($mail));
}

# Set (binary data) or remove (empty string) picture attributes
sub set_user_photos
{
my ($dn, %photos) = @_;
require MIME::Base64;
my $ldif = "dn:: " . MIME::Base64::encode_base64($dn, '') . "\nchangetype: modify\n";
foreach my $attr (sort keys %photos) {
	$ldif .= "replace: $attr\n";
	if ($photos{$attr} ne '') {
		my $b64 = MIME::Base64::encode_base64($photos{$attr}, "\n ");
		$b64 =~ s/\n \z//;
		$ldif .= "${attr}:: $b64\n";
		}
	$ldif .= "-\n";
	}
return &run_ldb_input($ldif);
}

# Raw samba-tool output with picture data replaced by its size
sub shorten_photos
{
my ($out) = @_;
$out =~ s/^((?:photo|thumbnailPhoto|jpegPhoto)::)([^\n]*(?:\n [^\n]*)*)/
	 my ($a, $b) = ($1, $2); $b =~ s!\s+!!g;
	 "$a <" . &photo_kb(int(length($b) * 3 \/ 4)) . ">"/gmei;
return $out;
}

sub photo_kb
{
my ($bytes) = @_;
return sprintf("%.1f KB", $bytes / 1024);
}

# ---------------------------------------------------------------------
# Groups
# ---------------------------------------------------------------------

sub list_groups { return &run_samba('group', 'list'); }
sub show_group { my ($g) = @_; return &run_samba('group', 'show', $g); }
sub group_members_raw { my ($g) = @_; return &run_samba('group', 'listmembers', $g); }
sub delete_group { my ($g) = @_; return &run_samba('group', 'delete', $g); }

sub create_group
{
my ($name, %opts) = @_;
my @args = ('group', 'add', $name);
push(@args, '--description=' . $opts{'description'}) if ($opts{'description'} ne '');
push(@args, '--group-scope=' . $opts{'scope'}) if ($opts{'scope'} ne '');
push(@args, '--group-type=' . $opts{'type'}) if ($opts{'type'} ne '');
return &run_samba(@args);
}

sub add_group_members
{
my ($g, $members) = @_;
return &run_samba('group', 'addmembers', $g, $members);
}

sub remove_group_members
{
my ($g, $members) = @_;
return &run_samba('group', 'removemembers', $g, $members);
}

# ---------------------------------------------------------------------
# Computers
# ---------------------------------------------------------------------

sub list_computers { return &run_samba('computer', 'list'); }
sub show_computer { my ($c) = @_; return &run_samba('computer', 'show', $c); }
sub delete_computer { my ($c) = @_; return &run_samba('computer', 'delete', $c); }

sub create_computer
{
my ($name, %opts) = @_;
my @args = ('computer', 'create', $name);
push(@args, '--description=' . $opts{'description'}) if ($opts{'description'} ne '');
return &run_samba(@args);
}

# ---------------------------------------------------------------------
# Domain controllers
#
# A DC leaves traces in several places: a server object (with an
# "NTDS Settings" child) under CN=Sites in the configuration partition,
# a computer account with SERVER_TRUST_ACCOUNT (or, for an RODC,
# PARTIAL_SECRETS_ACCOUNT) in the domain partition, DNS records, and
# possibly FSMO role ownership. A DC that was switched off without being
# demoted leaves all of that behind. The list below merges those sources
# by name so such orphans become visible, and removal goes through
# 'samba-tool domain demote --remove-other-dead-server', which cleans up
# all of the above in one go.
# ---------------------------------------------------------------------

sub ldbsearch_path
{
return $config{'ldbsearch'} if ($config{'ldbsearch'} && $config{'ldbsearch'} ne '');
my $p = &ldbmodify_path();
$p =~ s/ldbmodify$/ldbsearch/;
return $p;
}

# Local mode reads sam.ldb directly; remote mode asks the configured DC
# over LDAP with the same credentials samba-tool uses (PASSWD env).
sub ldb_search
{
my ($base, $scope, $filter, @attrs) = @_;
my @cmd = ( &ldbsearch_path() );
if (&is_remote()) {
	push(@cmd, &target_args());
	}
else {
	push(@cmd, '-H', &ldb_path());
	}
push(@cmd, '-b', $base, '-s', $scope, $filter, @attrs);
my ($rv, $out) = &run_cmd(@cmd);
return ($rv, $out, $rv ? () : &parse_ldif_multi($out));
}

# ldbsearch output: blank-line separated entries, long lines folded
# (continuation lines start with one space), "attr:: " marks base64.
sub parse_ldif_multi
{
my ($out) = @_;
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

sub naming_contexts
{
my ($rv, $out, @e) = &ldb_search('', 'base', '(objectClass=*)',
	'defaultNamingContext', 'configurationNamingContext');
return ($rv, $out) if ($rv || !@e);
my $at = $e[0]->[1];
return (0, undef, &ldif_val($at, 'defaultNamingContext'),
	&ldif_val($at, 'configurationNamingContext'));
}

# Name of the DC this module works against: the configured server in
# remote mode, otherwise the machine Webmin runs on.
sub own_dc_name
{
my $n = &is_remote() ? &sad_dc_server() : &get_system_hostname();
$n = &get_system_hostname() if ($n eq 'localhost' || $n =~ /^127\./);
$n =~ s/\..*$//;
return uc($n);
}

# FSMO role -> owning server name (from 'samba-tool fsmo show')
sub fsmo_owners
{
my ($rv, $out) = &run_samba('fsmo', 'show');
my %own;
return \%own if ($rv);
foreach my $line (split(/\n/, $out)) {
	if ($line =~ /^\s*(\S+)\s+owner:\s*CN=NTDS Settings,CN=([^,]+),CN=Servers,/i) {
		$own{$1} = uc($2);
		}
	}
return \%own;
}

sub host_reachable
{
my ($host, $port, $timeout) = @_;
return 0 if (!$host);
eval {
	require IO::Socket::INET;
	};
return undef if ($@);
my $s = IO::Socket::INET->new(PeerAddr => $host, PeerPort => $port || 389,
			      Proto => 'tcp', Timeout => $timeout || 2);
return 0 if (!$s);
close($s);
return 1;
}

# Returns (error-text, @dcs). Each DC is a hashref with
#   name, dnshost, site, server_dn, has_server, has_ntds, has_account,
#   account, os, rodc, gc, roles (arrayref), reachable (1/0/undef), own
sub list_dcs
{
my ($rv, $out, $domain_nc, $config_nc) = &naming_contexts();
return ($text{'dc_err_nc'} . "\n" . $out) if ($rv || !$config_nc || !$domain_nc);
my %dcs;
my $get = sub {
	my $n = uc($_[0]);
	$dcs{$n} ||= { 'name' => $n, 'roles' => [] };
	return $dcs{$n};
	};

# Server objects below CN=Sites
my ($rv1, $out1, @servers) = &ldb_search("CN=Sites,$config_nc", 'sub',
	'(objectClass=server)', 'cn', 'dNSHostName', 'serverReference');
return ($text{'dc_err_search'} . "\n" . $out1) if ($rv1);
foreach my $e (@servers) {
	my ($dn, $at) = @$e;
	my ($cn, $site) = $dn =~ /^CN=([^,]+),CN=Servers,CN=([^,]+),CN=Sites,/i;
	next if (!$cn);
	my $d = $get->($cn);
	$d->{'has_server'} = 1;
	$d->{'server_dn'} = $dn;
	$d->{'site'} = $site;
	$d->{'dnshost'} ||= &ldif_val($at, 'dNSHostName');
	}

# NTDS Settings below the server objects
my ($rv2, $out2, @ntds) = &ldb_search("CN=Sites,$config_nc", 'sub',
	'(objectClass=nTDSDSA)', 'options', 'msDS-isRODC');
foreach my $e (@ntds) {
	my ($dn, $at) = @$e;
	my ($cn) = $dn =~ /^CN=NTDS Settings,CN=([^,]+),CN=Servers,/i;
	next if (!$cn);
	my $d = $get->($cn);
	$d->{'has_ntds'} = 1;
	$d->{'gc'} = (&ldif_val($at, 'options') + 0) & 1 ? 1 : 0;
	$d->{'rodc'} = 1 if (uc(&ldif_val($at, 'msDS-isRODC')) eq 'TRUE');
	}

# Computer accounts flagged as (RO)DC
my ($rv3, $out3, @accts) = &ldb_search($domain_nc, 'sub',
	'(&(objectClass=computer)(|(userAccountControl:1.2.840.113556.1.4.803:=8192)'.
	'(userAccountControl:1.2.840.113556.1.4.803:=67108864)))',
	'sAMAccountName', 'dNSHostName', 'operatingSystem', 'operatingSystemVersion',
	'userAccountControl');
return ($text{'dc_err_search'} . "\n" . $out3) if ($rv3);
foreach my $e (@accts) {
	my ($dn, $at) = @$e;
	my $sam = &ldif_val($at, 'sAMAccountName');
	$sam =~ s/\$$//;
	next if ($sam eq '');
	my $d = $get->($sam);
	$d->{'has_account'} = 1;
	$d->{'account'} = $sam;
	$d->{'account_dn'} = $dn;
	$d->{'dnshost'} ||= &ldif_val($at, 'dNSHostName');
	$d->{'os'} = join(' ', grep { $_ ne '' } &ldif_val($at, 'operatingSystem'),
				   &ldif_val($at, 'operatingSystemVersion'));
	$d->{'rodc'} = 1 if ((&ldif_val($at, 'userAccountControl') + 0) & 67108864);
	}

my $own = &own_dc_name();
my $roles = &fsmo_owners();
foreach my $r (sort keys %$roles) {
	push(@{$dcs{$roles->{$r}}->{'roles'}}, $r) if ($dcs{$roles->{$r}});
	}
foreach my $d (values %dcs) {
	$d->{'own'} = ($d->{'name'} eq $own) ? 1 : 0;
	$d->{'reachable'} = $d->{'own'} ? 1 :
		&host_reachable($d->{'dnshost'} || $d->{'name'}, 389, 2);
	}
return (undef, sort { $a->{'name'} cmp $b->{'name'} } values %dcs);
}

sub get_dc
{
my ($name) = @_;
my ($err, @dcs) = &list_dcs();
return ($err) if ($err);
my ($d) = grep { $_->{'name'} eq uc($name) } @dcs;
return (undef, $d);
}

# Problems that make a DC look orphaned (empty list = healthy)
sub dc_problems
{
my ($d) = @_;
my @p;
push(@p, $text{'dc_p_unreachable'}) if (defined($d->{'reachable'}) && !$d->{'reachable'});
push(@p, $text{'dc_p_noserver'}) if (!$d->{'has_server'});
push(@p, $text{'dc_p_nontds'}) if ($d->{'has_server'} && !$d->{'has_ntds'});
push(@p, $text{'dc_p_noaccount'}) if (!$d->{'has_account'});
return @p;
}

sub remove_dead_dc
{
my ($name) = @_;
return &run_samba('domain', 'demote', '--remove-other-dead-server=' . $name);
}

# Transfer all FSMO roles to the DC this module works against, by force
# (the old owner is gone, so a normal transfer cannot work).
sub seize_all_roles
{
return &run_samba('fsmo', 'seize', '--role=all', '--force');
}

# Programs this module needs off the DC, and the notice when some are missing
sub needed_tools { return (&is_remote(), 'samba-tool', 'ldbsearch', 'ldbmodify', 'ildap'); }
sub missing_tools_html { my ($return) = @_; my ($r, @b) = &needed_tools(); return &sad_missing_html($r, $return, @b); }

# Member server with domain sign-in: no valid ticket -> login page
&sad_require_login(&is_remote());

1;
