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
	# Without a terminal password prompts read from stdin
	require POSIX;
	POSIX::setsid();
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

# samba-tool asks for a password twice when none is given as an argument,
# where every local user could read it in the process list
sub run_samba_password
{
my ($pw, @subargs) = @_;
my ($rv, $out) = &run_cmd_input("$pw\n$pw\n", &samba_tool_path(), @subargs, &target_args());
# Notices of Python's prompt without a terminal
$out =~ s/^.*GetPassWarning:.*\n(?:[ \t].*\n)*//mg;
$out =~ s/^Warning: Password input may be echoed\.\n//mg;
$out =~ s/^(?:New|Retype) Password: ?\n?//mg;
return ($rv, $out);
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

# A value inside a search filter
sub filter_escape
{
my ($v) = @_;
$v =~ s/([\\*()\0])/sprintf("\\%02x", ord($1))/ge;
return $v;
}

# Splits a DN into its first name (without escapes) and the DN above it
sub dn_split
{
my ($dn) = @_;
return ($dn, '') if ($dn !~ /^[A-Za-z]+=((?:\\.|[^,\\])*),?(.*)$/s);
my ($cn, $parent) = ($1, $2);
$cn =~ s/\\([0-9A-Fa-f]{2})|\\(.)/defined($1) ? chr(hex($1)) : $2/ge;
return ($cn, $parent);
}

# Container of an object the way ADUC shows it: example.com/Sales/Berlin
sub container_path
{
my ($dn) = @_;
my (@names, @dc);
while ($dn ne '') {
	my $dc = $dn =~ /^DC=/i;
	(my $n, $dn) = &dn_split($dn);
	if ($dc) { push(@dc, $n); } else { unshift(@names, $n); }
	}
return join('/', join('.', @dc), @names);
}

# The same with the DN, as LDAP clients and samba-tool want it: plain text for
# select boxes, HTML for tables and text
sub container_label
{
my ($dn) = @_;
return &container_path($dn) . " ($dn)";
}

sub container_html
{
my ($dn) = @_;
return &html_escape(&container_path($dn)) . "<br><small><tt>" . &html_escape($dn) . "</tt></small>";
}

# For long lists: the path, with the DN as tooltip
sub container_short_html
{
my ($dn) = @_;
return "<span title=\"" . &html_escape($dn) . "\">" . &html_escape(&container_path($dn)) . "</span>";
}

# AD's time formats as local time; '' for never/not set
sub filetime
{
my ($v) = @_;
return '' if (!$v || $v !~ /^\d+$/ || $v >= 9223372036854775807);
return &make_date(int($v / 10000000) - 11644473600);
}

sub gentime
{
my ($v) = @_;
return $v if ($v !~ /^(\d{4})(\d\d)(\d\d)(\d\d)(\d\d)(\d\d)/);
require Time::Local;
return &make_date(Time::Local::timegm($6, $5, $4, $3, $2-1, $1));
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

sub show_user { my ($u) = @_; return &run_samba('user', 'show', $u); }
sub delete_user { my ($u) = @_; return &run_samba('user', 'delete', $u); }
sub enable_user { my ($u) = @_; return &run_samba('user', 'enable', $u); }
sub unlock_user { my ($u) = @_; return &run_samba('user', 'unlock', $u); }
sub disable_user { my ($u) = @_; return &run_samba('user', 'disable', $u); }

sub create_user
{
my ($username, $password, %opts) = @_;
my @args = ('user', 'create', $username);
push(@args, '--given-name=' . $opts{'given'}) if ($opts{'given'} ne '');
push(@args, '--surname=' . $opts{'surname'}) if ($opts{'surname'} ne '');
push(@args, '--telephone-number=' . $opts{'phone'}) if ($opts{'phone'} ne '');
push(@args, '--mail-address=' . $opts{'mail'}) if ($opts{'mail'} ne '');
push(@args, '--description=' . $opts{'description'}) if ($opts{'description'} ne '');
push(@args, '--userou=' . $opts{'ou'}) if ($opts{'ou'} ne '');
return &run_samba_password($password, @args);
}

sub setpassword_user
{
my ($u, $pw, $mustchange) = @_;
my ($rv, $out) = &run_samba_password($pw, 'user', 'setpassword', $u);
return ($rv, $out) if ($rv || !$mustchange);
# --must-change-at-next-login fails in an OU with a comma in its name
my ($err, $dn) = &find_object('user', $u);
return $err ? (1, $err) : &apply_ldb_changes($dn, 'pwdLastSet' => 0);
}

# Editable free-form attributes for an existing user, via ldbmodify, grouped
# like the tabs of ADUC. 'manager' holds a DN and is entered as a user name
our @USER_EDIT_TABS = (
	[ 'general', 'givenName', 'initials', 'sn', 'displayName', 'description',
	  'physicalDeliveryOfficeName', 'telephoneNumber', 'mail', 'wWWHomePage' ],
	[ 'address', 'streetAddress', 'postOfficeBox', 'l', 'st', 'postalCode' ],
	[ 'phones', 'homePhone', 'mobile', 'facsimileTelephoneNumber', 'ipPhone', 'info' ],
	[ 'organization', 'title', 'department', 'company', 'manager' ],
	[ 'profile', 'profilePath', 'scriptPath', 'homeDirectory', 'homeDrive' ],
	);
our @USER_EDIT_ATTRS = map { my @t = @$_; @t[1..$#t] } @USER_EDIT_TABS;
# Attributes whose label has another key than f_attr_<name>
our %USER_ATTR_LABELS = ('displayName' => 'f_display', 'givenName' => 'f_given', 'sn' => 'f_surname',
	'mail' => 'f_mail', 'description' => 'f_description', 'telephoneNumber' => 'f_phone',
	'physicalDeliveryOfficeName' => 'f_office', 'department' => 'f_department',
	'company' => 'f_company', 'title' => 'f_title');
sub attr_label { return $text{$USER_ATTR_LABELS{$_[0]} || 'f_attr_' . $_[0]}; }

# Account options of ADUC: name => bit in userAccountControl
our @UAC_OPTIONS = ([ 'noexpire', 0x10000 ], [ 'smartcard', 0x40000 ], [ 'sensitive', 0x100000 ],
		    [ 'nopreauth', 0x400000 ], [ 'reversible', 0x80 ]);

# Account expiry <-> date (yyyy-mm-dd). As in Windows the date is the last
# day the account works, AD stores the moment after it
sub expiry_date
{
my ($v) = @_;
return '' if (!$v || $v >= 9223372036854775807);
my @t = localtime(int($v / 10000000) - 11644473600 - 1);
return sprintf("%04d-%02d-%02d", $t[5] + 1900, $t[4] + 1, $t[3]);
}

sub expiry_value
{
my ($date) = @_;
return '0' if ($date eq '');
return undef if ($date !~ /^(\d{4})-(\d\d)-(\d\d)$/);
require POSIX;
my ($y, $m, $d) = ($1, $2, $3);
my @t = localtime(POSIX::mktime(0, 0, 12, $d, $m - 1, $y - 1900) || 0);
return undef if ($t[3] != $d || $t[4] != $m - 1);
return sprintf("%d0000000", POSIX::mktime(0, 0, 0, $d + 1, $m - 1, $y - 1900, 0, 0, -1) + 11644473600);
}

sub edit_user_attrs
{
my ($dn, %changes) = @_;
return &apply_ldb_changes($dn, %changes);
}

# Values may be a string ('' removes the attribute) or an array reference
sub apply_ldb_changes
{
my ($dn, %changes) = @_;
my $ldif = &ldif_line('dn', $dn) . "changetype: modify\n";
foreach my $attr (sort keys %changes) {
	$ldif .= "replace: $attr\n";
	foreach my $v (ref($changes{$attr}) ? @{$changes{$attr}} : ($changes{$attr})) {
		$v =~ s/\r\n/\n/g;
		$ldif .= &ldif_line($attr, $v) if ($v ne '');
		}
	$ldif .= "-\n";
	}
return &run_ldb_input($ldif);
}

# Add or remove values of one attribute (group members)
sub change_values
{
my ($op, $dn, $attr, @vals) = @_;
return &run_ldb_input(&ldif_line('dn', $dn) . "changetype: modify\n$op: $attr\n" .
		      join('', map { &ldif_line($attr, $_) } @vals) . "-\n");
}

# Rename an object and/or move it to another container
sub move_object
{
my ($dn, $cn, $parent) = @_;
my ($type) = $dn =~ /^([A-Za-z]+)=/;
return &run_ldb_input(&ldif_line('dn', $dn) . "changetype: modrdn\n" .
		      &ldif_line('newrdn', "$type=" . &dn_escape($cn)) . "deleteoldrdn: 1\n" .
		      &ldif_line('newsuperior', $parent));
}

# ---------------------------------------------------------------------
# Finding objects
# ---------------------------------------------------------------------

our %KIND_FILTER = (
	'user' => '(&(objectCategory=person)(objectClass=user))',
	'group' => '(objectClass=group)',
	'computer' => '(objectClass=computer)',
	'ou' => '(objectClass=organizationalUnit)',
	);
my $domain_nc_cache;

sub domain_nc
{
if (!defined($domain_nc_cache)) {
	my ($rv, $out, $nc) = &naming_contexts();
	$domain_nc_cache = $rv || !$nc ? '' : $nc;
	}
return $domain_nc_cache;
}

# All objects of a kind below $base (default: the whole domain), sorted by
# name. Returns (error output or undef, [ dn, attrs ] ...)
sub list_objects
{
my ($kind, $base, @attrs) = @_;
my ($rv, $out, @e) = &ldb_search($base || &domain_nc(), 'sub', $KIND_FILTER{$kind},
				 'sAMAccountName', 'description', @attrs);
return ($out) if ($rv);
@e = map { $_->[1] } sort { $a->[0] cmp $b->[0] }
     map { [ lc(&object_name($_)), $_ ] } @e;
return (undef, @e);
}

sub object_name
{
my ($e) = @_;
return &ldif_val($e->[1], 'sAMAccountName') || (&dn_split($e->[0]))[0];
}

# The object with this logon name: (error text, dn, attrs)
sub find_object
{
my ($kind, $sam) = @_;
my @names = ($sam);
push(@names, "$sam\$") if ($kind eq 'computer' && $sam !~ /\$$/);
foreach my $n (@names) {
	my ($rv, $out, @e) = &ldb_search(&domain_nc(), 'sub',
		"(&$KIND_FILTER{$kind}(sAMAccountName=" . &filter_escape($n) . "))", '*');
	return ($out) if ($rv);
	return (undef, @{$e[0]}) if (@e);
	}
return (&text('err_notfound', $sam));
}

# Computed state of an account: attrs hash with lockout and password expiry
sub account_state
{
my ($dn) = @_;
my ($rv, $out, @e) = &ldb_search($dn, 'base', '(objectClass=*)',
	'msDS-User-Account-Control-Computed', 'msDS-UserPasswordExpiryTimeComputed');
return $rv || !@e ? {} : $e[0]->[1];
}

sub account_locked
{
my ($state) = @_;
return (&ldif_val($state, 'msDS-User-Account-Control-Computed') || 0) & 0x10 ? 1 : 0;
}

# Resolve what someone typed for a member or manager: logon name, name in
# the directory, display name or UPN. Returns (error, dn)
sub resolve_name
{
my ($name) = @_;
my $f = &filter_escape($name);
my $plain = $name =~ /\$$/ ? '' : "(sAMAccountName=$f\$)";
foreach my $filter ("(sAMAccountName=$f)", "(userPrincipalName=$f)$plain", "(cn=$f)(displayName=$f)") {
	my ($rv, $out, @e) = &ldb_search(&domain_nc(), 'sub',
		"(&(objectSid=*)(|$filter))", 'sAMAccountName');
	return ($out) if ($rv);
	return (&text('err_ambiguous', $name)) if (@e > 1);
	return (undef, $e[0]->[0]) if (@e);
	}
return (&text('err_notfound', $name));
}

# Containers objects can live in, as [ dn, label ]
sub list_containers
{
my $nc = &domain_nc();
my ($rv, $out, @e) = &ldb_search($nc, 'sub',
	'(|(objectClass=organizationalUnit)(&(objectClass=container)(|(cn=Users)(cn=Computers))))', 'ou');
return map { [ $_->[0], &container_label($_->[0]) ] }
       sort { lc(&container_path($a->[0])) cmp lc(&container_path($b->[0])) } @e;
}

# Select box for a container
sub container_select
{
my ($name, $value) = @_;
return &ui_select($name, $value, [ &list_containers() ], 1, 0, 1);
}

# A container DN as samba-tool's --userou etc. want it
sub relative_dn
{
my ($dn) = @_;
$dn =~ s/,\Q@{[&domain_nc()]}\E$//i;
return $dn;
}

# Logon name rules of ADUC; a leading - would be taken for an option
sub check_sam
{
my ($name, $max) = @_;
return &text('err_samname', $max) if ($name eq '' || length($name) > $max ||
	$name =~ /["\/\\\[\]:;|=,+*?<>\@\0-\x1f]|^[-\s]|[\s.]$/);
return undef;
}

sub show_cmd_error { &error("<pre>" . &html_escape($_[0]) . "</pre>"); }

# Links with | between them, as a paragraph
sub link_row { return "<p>" . join(" | ", map { "<a href='$_->[0]'>$_->[1]</a>" } @_) . "</p>\n"; }

# "Member of" part of the user and computer page
sub groups_html
{
my ($kind, $name, $dn, $attrs) = @_;
my $h = "<h3>$text{'f_groups'}</h3>\n" . &ui_columns_start([ $text{'group_name'}, $text{'actions'} ]);
foreach my $g (&groups_of($dn, $attrs)) {
	$h .= &ui_columns_row([ &object_link($g), $g->[1]->{'primary'} ? "<i>$text{'primary_group'}</i>" :
		"<a href='save_group_members.cgi?op=remove&group=" . &urlize(&object_name($g)) .
		"&members=" . &urlize($name) . "&back=$kind'>$text{'op_remove'}</a>" ]);
	}
$h .= &ui_columns_end() . &ui_form_start("save_group_members.cgi", "post") .
      &ui_hidden("op", "add") . &ui_hidden("back", $kind) . &ui_hidden("members", $name) .
      $text{'add_to_group'} . " " . &ui_textbox("group", "", 30, 0, undef, "list=wm_groups") . " " .
      &ui_submit($text{'op_add'}) . &ui_form_end() . "<datalist id=wm_groups>";
my ($err, @all) = &list_objects('group');
$h .= join('', map { "<option value='" . &html_escape(&object_name($_)) . "'>" } @all);
return $h . "</datalist>\n";
}

# Link to the page of any object, by its classes
sub object_link
{
my ($e) = @_;
my ($dn, $at) = @$e;
my $name = &object_name($e);
my %c = map { lc($_) => 1 } @{$at->{'objectClass'} || []};
my $kind = $c{'computer'} ? 'computer' : $c{'group'} ? 'group' : $c{'user'} ? 'user' : '';
return &html_escape($name) if (!$kind);
return "<a href='${kind}_view.cgi?$kind=" . &urlize($name) . "'>" . &html_escape($name) . "</a>";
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
my $ldif = &ldif_line('dn', $dn) . "changetype: modify\n";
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

sub show_group { my ($g) = @_; return &run_samba('group', 'show', $g); }
sub delete_group { my ($g) = @_; return &run_samba('group', 'delete', $g); }

sub create_group
{
my ($name, %opts) = @_;
my @args = ('group', 'add', $name);
push(@args, '--description=' . $opts{'description'}) if ($opts{'description'} ne '');
push(@args, '--group-scope=' . $opts{'scope'}) if ($opts{'scope'} ne '');
push(@args, '--group-type=' . $opts{'type'}) if ($opts{'type'} ne '');
push(@args, '--groupou=' . $opts{'ou'}) if ($opts{'ou'} ne '');
return &run_samba(@args);
}

# groupType: scope and, in the sign bit, security/distribution
our %GROUP_SCOPES = ('Global' => 2, 'Domain' => 4, 'Universal' => 8);

sub group_kind
{
my ($attrs) = @_;
my $t = (&ldif_val($attrs, 'groupType') || 0) & 0xffffffff;
my ($scope) = grep { $t & $GROUP_SCOPES{$_} } keys %GROUP_SCOPES;
return ($scope || '', $t & 0x80000000 ? 'Security' : 'Distribution', $t & 1);
}

sub group_kind_text
{
my ($scope, $type, $builtin) = &group_kind(@_);
return join(' - ', grep { $_ } $text{"gtype_$type"}, $text{$builtin ? 'scope_builtin' : "scope_$scope"});
}

# Members of a group as [ dn, attrs ], those with it as their primary group
# (kept in the member, not in the group) marked with 'primary'
sub group_members
{
my ($dn, $attrs) = @_;
my ($rid) = &ldif_val($attrs, 'objectSid') =~ /-(\d+)$/;
my ($rv, $out, @e) = &ldb_search(&domain_nc(), 'sub',
	"(memberOf=" . &filter_escape($dn) . ")", 'sAMAccountName', 'objectClass', 'displayName');
return ($out) if ($rv);
if ($rid) {
	my ($prv, $pout, @p) = &ldb_search(&domain_nc(), 'sub', "(primaryGroupID=$rid)",
		'sAMAccountName', 'objectClass', 'displayName');
	push(@e, map { [ $_->[0], { %{$_->[1]}, 'primary' => 1 } ] } @p) if (!$prv);
	}
return (undef, sort { lc(&object_name($a)) cmp lc(&object_name($b)) } @e);
}

# Groups a user or computer is a direct member of, the primary one marked
sub groups_of
{
my ($dn, $attrs) = @_;
my @f = ("(member=" . &filter_escape($dn) . ")");
my $sid = &ldif_val($attrs, 'objectSid');
my $rid = &ldif_val($attrs, 'primaryGroupID');
my $psid = '';
if ($rid && $sid =~ /^(S-[\d-]+)-\d+$/) {
	$psid = "$1-$rid";
	push(@f, "(objectSid=$psid)");
	}
my ($rv, $out, @e) = &ldb_search(&domain_nc(), 'sub',
	"(&(objectClass=group)(|" . join('', @f) . "))", 'sAMAccountName', 'objectClass', 'objectSid');
foreach my $e (@e) { $e->[1]->{'primary'} = 1 if (&ldif_val($e->[1], 'objectSid') eq $psid); }
return sort { lc(&object_name($a)) cmp lc(&object_name($b)) } @e;
}

# ---------------------------------------------------------------------
# Computers
# ---------------------------------------------------------------------

sub show_computer { my ($c) = @_; return &run_samba('computer', 'show', $c); }
sub delete_computer { my ($c) = @_; return &run_samba('computer', 'delete', $c); }

sub create_computer
{
my ($name, %opts) = @_;
my @args = ('computer', 'create', $name);
push(@args, '--description=' . $opts{'description'}) if ($opts{'description'} ne '');
push(@args, '--computerou=' . $opts{'ou'}) if ($opts{'ou'} ne '');
my ($rv, $out) = &run_samba(@args);
return ($rv, $out) if ($rv);
# samba-tool leaves the account disabled, ADUC does not. A random password
# keeps it unusable until a computer really joins.
my ($err, $dn, $attrs) = &find_object('computer', $name . '$');
return (1, $err) if ($err);
my @c = ('a'..'z', 'A'..'Z', 0..9);
open(my $r, '<:raw', '/dev/urandom') || return (1, "/dev/urandom: $!");
read($r, my $bytes, 40);
close($r);
my $pw = 'A1-' . join('', map { $c[$_ % @c] } unpack('C*', $bytes));
($rv, $out) = &run_samba_password($pw, 'user', 'setpassword', $name . '$');
return ($rv, $out) if ($rv);
return &apply_ldb_changes($dn, 'userAccountControl' => (&ldif_val($attrs, 'userAccountControl') + 0) & ~2);
}

# "Reset account" of ADUC: the password a computer expects before it joins
sub reset_computer
{
my ($sam) = @_;
(my $pw = lc($sam)) =~ s/\$$//;
return &run_samba_password(substr($pw, 0, 14) . '$', 'user', 'setpassword', $sam);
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

# ---------------------------------------------------------------------
# Password policies
# ---------------------------------------------------------------------

# [ key, option of samba-tool, highest value, attribute of the domain,
#   attribute of a PSO, seconds per unit (0: plain number) ]
our @POLICY = (
	[ 'minlen', 'min-pwd-length', 255, 'minPwdLength', 'msDS-MinimumPasswordLength', 0 ],
	[ 'history', 'history-length', 24, 'pwdHistoryLength', 'msDS-PasswordHistoryLength', 0 ],
	[ 'minage', 'min-pwd-age', 998, 'minPwdAge', 'msDS-MinimumPasswordAge', 86400 ],
	[ 'maxage', 'max-pwd-age', 999, 'maxPwdAge', 'msDS-MaximumPasswordAge', 86400 ],
	[ 'threshold', 'account-lockout-threshold', 999, 'lockoutThreshold', 'msDS-LockoutThreshold', 0 ],
	[ 'duration', 'account-lockout-duration', 99999, 'lockoutDuration', 'msDS-LockoutDuration', 60 ],
	[ 'window', 'reset-account-lockout-after', 99999, 'lockOutObservationWindow', 'msDS-LockoutObservationWindow', 60 ],
	);

# Intervals are negative and count 100 ns; the lowest number means "never"
sub policy_values
{
my ($at, $col) = @_;
my %p;
foreach my $o (@POLICY) {
	my $v = &ldif_val($at, $o->[$col]);
	$v = 0 if ($v eq '');
	$v = $v =~ /^-9223372036854775808$/ ? 0 : -$v / 10000000 / $o->[5] if ($o->[5]);
	$p{$o->[0]} = $v == int($v) ? int($v) : sprintf("%.2f", $v);
	}
return \%p;
}

# (error text, settings)
sub domain_policy
{
my ($rv, $out, @e) = &ldb_search(&domain_nc(), 'base', '(objectClass=*)', 'pwdProperties', map { $_->[3] } @POLICY);
return ($out || $text{'list_err'}) if ($rv || !@e);
my $p = &policy_values($e[0]->[1], 3);
my $f = &ldif_val($e[0]->[1], 'pwdProperties') || 0;
$p->{'complexity'} = $f & 1 ? 1 : 0;
$p->{'plaintext'} = $f & 16 ? 1 : 0;
return (undef, $p);
}

# (error text, @psos), the strongest first
sub list_psos
{
my ($rv, $out, @e) = &ldb_search("CN=Password Settings Container,CN=System," . &domain_nc(), 'one',
	'(objectClass=msDS-PasswordSettings)', 'cn', 'msDS-PasswordSettingsPrecedence', 'msDS-PasswordComplexityEnabled',
	'msDS-PasswordReversibleEncryptionEnabled', 'msDS-PSOAppliesTo', map { $_->[4] } @POLICY);
return ($out) if ($rv);
my @l;
foreach my $e (@e) {
	my ($dn, $at) = @$e;
	my $p = &policy_values($at, 4);
	$p->{'dn'} = $dn;
	$p->{'name'} = &ldif_val($at, 'cn') || (&dn_split($dn))[0];
	$p->{'precedence'} = &ldif_val($at, 'msDS-PasswordSettingsPrecedence');
	$p->{'complexity'} = &ldif_val($at, 'msDS-PasswordComplexityEnabled') eq 'TRUE' ? 1 : 0;
	$p->{'plaintext'} = &ldif_val($at, 'msDS-PasswordReversibleEncryptionEnabled') eq 'TRUE' ? 1 : 0;
	$p->{'applies'} = $at->{'msDS-PSOAppliesTo'} || [];
	push(@l, $p);
	}
return (undef, sort { $a->{'precedence'} <=> $b->{'precedence'} } @l);
}

# Checks the form and returns (error text, options for samba-tool)
sub policy_args
{
my ($pso, $in) = @_;
my @args = ("--complexity=" . ($in->{'complexity'} ? 'on' : 'off'), "--store-plaintext=" . ($in->{'plaintext'} ? 'on' : 'off'));
my %v;
foreach my $o (@POLICY) {
	my $n = $v{$o->[0]} = $in->{$o->[0]};
	return (&text('pol_badnum', $text{"pol_$o->[0]"}, $o->[2])) if ($n !~ /^\d{1,5}$/ || $n > $o->[2]);
	push(@args, "--$o->[1]=$n");
	}
return ($text{'pol_badage'}) if ($v{'maxage'} && $v{'minage'} >= $v{'maxage'});
return ($text{'pol_badwindow'}) if ($v{'threshold'} && (!$v{'window'} || ($v{'duration'} && $v{'window'} > $v{'duration'})));
return (undef, @args);
}

sub policy_rows
{
my ($p) = @_;
my $h = &ui_table_row($text{'pol_complexity'}, &ui_yesno_radio("complexity", $p->{'complexity'}) . " <i>$text{'pol_complexity_hint'}</i>");
foreach my $o (@POLICY) {
	$h .= &ui_table_row($text{"pol_$o->[0]"}, &ui_textbox($o->[0], $p->{$o->[0]}, 6) . " " .
		($o->[5] == 86400 ? $text{'pol_days'} : $o->[5] == 60 ? $text{'pol_minutes'} : '') .
		($text{"pol_$o->[0]_hint"} ? " <i>" . $text{"pol_$o->[0]_hint"} . "</i>" : ""));
	}
return $h . &ui_table_row($text{'pol_plaintext'}, &ui_yesno_radio("plaintext", $p->{'plaintext'}) . " <i>$text{'pol_plaintext_hint'}</i>");
}

# A Samba DC can take these settings from group policies, which then win
sub gpo_sets_policy
{
return 0 if (&is_remote() || !&has_command('testparm'));
return &backquote_command("testparm -s --parameter-name='apply group policies' 2>/dev/null </dev/null") =~ /^\s*yes/mi ? 1 : 0;
}

1;
