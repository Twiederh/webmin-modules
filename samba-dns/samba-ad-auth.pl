# samba-ad-auth.pl
# Domain sign-in shared by the Samba modules (identical copy in each module).
#
# On a domain controller the modules talk to the local database and need no
# credentials. On a member server (or any other domain-joined machine) they
# work like RSAT: every command goes to a DC over the network and runs with
# the rights of a domain account. Three ways to supply that account:
#
#   login     the Webmin user signs in to the domain inside the module; kinit
#             fetches a Kerberos ticket into a ticket cache of that Webmin
#             user, shared by all Samba modules, until it expires or the user
#             signs out. No password is stored. (default off the DC)
#   password  fixed account, password stored in the module configuration
#   kerberos  whatever ticket root already has (keytab, cron kinit ...)
#
# Expects the module library to have run init_config() (uses %config, %text).

our (%config, %text, %in, $remote_user, $base_remote_user, $module_name);

# True when this machine is itself a Samba AD DC (has the local sam.ldb)
sub sad_is_dc
{
my $ldb = $config{'ldb_path'} || '/var/lib/samba/private/sam.ldb';
return -e $ldb ? 1 : 0;
}

sub sad_auth_method
{
my $m = $config{'auth_method'};
return $m if ($m && $m =~ /^(login|password|kerberos)$/);
# Older configs: a stored password meant password authentication
return 'password' if (defined($config{'admin_pass'}) && $config{'admin_pass'} ne '');
return &sad_is_dc() ? 'password' : 'login';
}

# ---------------------------------------------------------------------
# Finding a domain controller
# ---------------------------------------------------------------------

my $sad_dc_cache;

# The DC to talk to: the configured one, or -- when nothing (or "localhost"
# on a machine that is no DC) is configured -- the one 'net ads info' names.
sub sad_dc_server
{
my $s = $config{'dc_server'};
$s = '' if (!defined($s));
$s =~ s/^\s+|\s+$//g;
if ($s ne '' && !($s =~ /^(localhost|127\.0\.0\.1|::1)$/i && !&sad_is_dc())) {
	return $s;
	}
return 'localhost' if (&sad_is_dc());
$sad_dc_cache = &sad_discover_dc() if (!defined($sad_dc_cache));
return $sad_dc_cache || 'localhost';
}

sub sad_discover_dc
{
my $net = $config{'net'} || &sad_find_prog('net');
return '' if (!$net);
my ($rv, $out) = &sad_exec({}, undef, $net, 'ads', 'info');
return '' if ($rv);
return $1 if ($out =~ /^LDAP server name:\s*(\S+)/mi);
return '';
}

sub sad_find_prog
{
my ($name) = @_;
foreach my $d ('/usr/bin', '/usr/sbin', '/bin', '/sbin', '/usr/local/bin', '/usr/local/sbin') {
	return "$d/$name" if (-x "$d/$name");
	}
return undef;
}

# ---------------------------------------------------------------------
# Arguments and environment for samba-tool / ldb tools
# ---------------------------------------------------------------------

# Credential arguments for a networked samba-tool / ldb* call
sub sad_auth_args
{
my $m = &sad_auth_method();
return ('--use-kerberos=required') if ($m eq 'login' || $m eq 'kerberos');
my $user = $config{'admin_user'} && $config{'admin_user'} ne '' ?
	$config{'admin_user'} : 'Administrator';
return ('-U', $user);
}

# Environment for those calls: the ticket cache or the stored password
sub sad_env
{
my $m = &sad_auth_method();
return ('KRB5CCNAME' => 'FILE:' . &sad_ccache_file()) if ($m eq 'login');
if ($m eq 'password' && defined($config{'admin_pass'}) && $config{'admin_pass'} ne '') {
	return ('PASSWD' => $config{'admin_pass'});
	}
return ();
}

# ---------------------------------------------------------------------
# Ticket cache of the current Webmin user
# ---------------------------------------------------------------------

sub sad_cache_dir
{
my $var = $ENV{'WEBMIN_VAR'} || '/var/webmin';
return "$var/samba-ad-login";
}

sub sad_webmin_user
{
my $u = $base_remote_user || $remote_user || $ENV{'BASE_REMOTE_USER'} ||
	$ENV{'REMOTE_USER'} || 'root';
$u =~ s/[^A-Za-z0-9_.@-]/_/g;
return $u;
}

sub sad_ccache_file
{
return &sad_cache_dir() . '/krb5cc_' . &sad_webmin_user();
}

# Returns the principal when a valid (not expired) ticket exists, else undef.
# In list context also the expiry time as printed by klist (MIT format).
sub sad_logged_in
{
my $f = &sad_ccache_file();
return undef if (!-s $f);
my $klist = $config{'klist'} || &sad_find_prog('klist');
return undef if (!$klist);
my %env = ('KRB5CCNAME' => "FILE:$f");
my ($rv) = &sad_exec(\%env, undef, $klist, '-s');
return undef if ($rv);
my ($rv2, $out) = &sad_exec(\%env, undef, $klist);
my ($princ) = $out =~ /Principal:\s*(\S+)/i;
my ($exp) = $out =~ /^\S+\s+\S+\s+(\S+\s+\S+)\s+krbtgt\//m;
return wantarray ? ($princ || '?', $exp) : ($princ || '?');
}

# Fetch a ticket for $user with $pass. Returns undef on success, else the
# error text from kinit.
sub sad_login
{
my ($user, $pass) = @_;
$user =~ s/^\s+|\s+$//g;
$user =~ s/^[^\\]+\\//;		# DOMAIN\user -> user
return $text{'auth_err_user'} if ($user eq '' || $user =~ /[\s\/]/);
if ($user !~ /\@/ && $config{'realm'} && $config{'realm'} ne '') {
	$user .= '@' . uc($config{'realm'});
	}
# AD realms are always upper case. With name@example.com the KDC answers for
# EXAMPLE.COM and kinit gives up ("KDC reply did not match expectations").
$user =~ s/\@([^\@]*)$/'@' . uc($1)/e;
my $kinit = $config{'kinit'} || &sad_find_prog('kinit');
return $text{'auth_err_kinit'} if (!$kinit);

my $dir = &sad_cache_dir();
if (!-d $dir) {
	mkdir($dir, 0700) || return "mkdir $dir: $!";
	}
chmod(0700, $dir);
my $f = &sad_ccache_file();
my $tmp = "$f.new";
unlink($tmp);

# Heimdal's kinit reads the password from stdin only when told so
my ($vrv, $ver) = &sad_exec({}, undef, $kinit, '--version');
my @cmd = ($kinit, '-c', "FILE:$tmp");
push(@cmd, '--password-file=STDIN') if ($ver =~ /heimdal/i);
push(@cmd, $user);
my ($rv, $out) = &sad_exec({ 'LANG' => 'C', 'LC_ALL' => 'C' }, "$pass\n", @cmd);
if ($rv || !-s $tmp) {
	unlink($tmp);
	$out =~ s/Password for \S+:\s*//g;
	return $out ne '' ? $out : "$text{'auth_err_failed'} (kinit: $rv)";
	}
chmod(0600, $tmp);
rename($tmp, $f) || return "rename: $!";
return undef;
}

sub sad_logout
{
my $f = &sad_ccache_file();
my $kdestroy = $config{'kdestroy'} || &sad_find_prog('kdestroy');
&sad_exec({ 'KRB5CCNAME' => "FILE:$f" }, undef, $kdestroy) if ($kdestroy && -e $f);
unlink($f);
}

# Called from the module library: with sign-in mode and no valid ticket,
# send the browser to the login page (except for the pages that must work
# without one).
sub sad_require_login
{
my ($is_needed) = @_;
return if (!$is_needed || &sad_auth_method() ne 'login');
my $script = $0;
$script =~ s/^.*\///;
return if ($script =~ /^(login|logout|configure|save_configure)\.cgi$/);
return if (&sad_logged_in());
my $ret = $script;
my $q = $ENV{'REQUEST_METHOD'} && $ENV{'REQUEST_METHOD'} eq 'GET' ? $ENV{'QUERY_STRING'} : '';
$ret .= '?' . $q if (defined($q) && $q ne '');
$ret = 'index.cgi' if ($ENV{'REQUEST_METHOD'} && $ENV{'REQUEST_METHOD'} ne 'GET');
&redirect('login.cgi?return=' . &urlize($ret));
exit(0);
}

# Status line for the top of the index page
sub sad_status_html
{
my ($is_needed) = @_;
return '' if (!$is_needed);
my $m = &sad_auth_method();
my $dc = &html_escape(&sad_dc_server());
if ($m eq 'login') {
	my ($princ, $exp) = &sad_logged_in();
	return '' if (!$princ);
	return "<p>" . &text('auth_status_login', &html_escape($princ), $dc) .
	       ($exp ? ' ' . &text('auth_status_until', &html_escape($exp)) : '') .
	       " &nbsp; <a href='logout.cgi'>" . $text{'auth_logout'} . "</a></p>\n";
	}
my $who = $m eq 'kerberos' ? $text{'auth_status_root'} :
	&html_escape($config{'admin_user'} || 'Administrator');
return "<p>" . &text('auth_status_fixed', $who, $dc) . "</p>\n";
}

# Only allow returning to a page of this module
sub sad_safe_return
{
my ($r) = @_;
return ($r && $r =~ /^[A-Za-z0-9_.-]+\.cgi(\?[^<>"'\s]*)?$/) ? $r : 'index.cgi';
}

# ---------------------------------------------------------------------
# Required programs and their packages
#
# On a DC everything comes with Samba. On a member server the tools are in
# separate packages that are often missing; they can be installed through
# Webmin's "Software Packages" module -- automatically when the module is
# installed (postinstall.pl), or with a button on the index/login page.
# ---------------------------------------------------------------------

our %SAD_PACKAGES = (
	'apt' => { 'samba-tool' => 'python3-samba', 'ldbsearch' => 'ldb-tools',
		   'ldbmodify' => 'ldb-tools', 'kinit' => 'krb5-user',
		   'klist' => 'krb5-user', 'net' => 'samba-common-bin',
		   'ildap' => 'samba-dsdb-modules' },
	'rpm' => { 'samba-tool' => 'samba-tools', 'ldbsearch' => 'ldb-tools',
		   'ldbmodify' => 'ldb-tools', 'kinit' => 'krb5-workstation',
		   'klist' => 'krb5-workstation', 'net' => 'samba-common-tools',
		   'ildap' => 'samba-dc-libs' },
	);
our %SAD_CMD_CONFIG = ( 'samba-tool' => 'samba_tool', 'ldbsearch' => 'ldbsearch',
			'ldbmodify' => 'ldbmodify', 'kinit' => 'kinit',
			'klist' => 'klist', 'net' => 'net' );

# Programs needed for remote work: the module's own (@base) plus kinit/klist
# for the domain sign-in and net for finding a DC
sub sad_needed_cmds
{
my ($remote, @base) = @_;
return () if (!$remote);
my @c = @base;
push(@c, 'kinit', 'klist') if (&sad_auth_method() eq 'login');
push(@c, 'net') if (!$config{'dc_server'} || $config{'dc_server'} =~ /^(localhost|127\.0\.0\.1|::1)$/i);
return @c;
}

# 'ildap' is no program but Samba's LDAP backend for ldb (ildap.so). Without
# it samba-tool and ldbsearch fall back to the plain OpenLDAP backend of
# libldb, which ignores all credentials and binds anonymously ("Operation
# unavailable without authentication"). Member servers often lack it.
sub sad_have_ildap
{
foreach my $d (glob('/usr/lib*/samba/ldb /usr/lib*/*/samba/ldb /usr/local/samba/lib/ldb')) {
	return 1 if (-r "$d/ildap.so");
	}
return 0;
}

sub sad_missing_cmds
{
my @miss;
foreach my $c (@_) {
	if ($c eq 'ildap') {
		push(@miss, 'ildap.so') if (!&sad_have_ildap());
		next;
		}
	my $k = $SAD_CMD_CONFIG{$c};
	my $p = $k && $config{$k} ? $config{$k} : &sad_find_prog($c);
	push(@miss, $c) if (!$p || !-x $p);
	}
return @miss;
}

# Package system as Webmin's software module sees it: 'apt', 'rpm' or undef
sub sad_package_system
{
return undef if (!&foreign_check('software'));
&foreign_require('software', 'software-lib.pl');
my $u = $software::update_system || '';
return $u eq 'apt' ? 'apt' : $u =~ /^(yum|dnf)$/ ? 'rpm' : undef;
}

sub sad_packages_for
{
my ($sys, @cmds) = @_;
my %seen;
return grep { $_ && !$seen{$_}++ } map { my $c = $_; $c =~ s/\.so$//; $SAD_PACKAGES{$sys}->{$c} } @cmds;
}

# Notice with an install button for whatever is missing ('' if nothing)
sub sad_missing_html
{
my ($remote, $return, @base) = @_;
my @miss = &sad_missing_cmds(&sad_needed_cmds($remote, @base));
return '' if (!@miss);
my $h = "<p><b>" . &text('pkg_missing', "<tt>" . join(", ", @miss) . "</tt>") . "</b></p>\n";
my $sys = &sad_package_system();
my @pkgs = $sys ? &sad_packages_for($sys, @miss) : ();
my $link;
if (@pkgs && defined(&software::missing_install_link)) {
	$link = &software::missing_install_link(join(" ", @pkgs), join(" ", @pkgs),
		"/$module_name/$return", $text{'index_title'});
	}
if ($link) {
	$h .= $link;
	}
else {
	$h .= "<p>" . $text{'pkg_manual'} . "</p>\n";
	}
return $h;
}

# Install the missing packages without asking (from postinstall.pl).
# Returns the list of packages it tried to install.
sub sad_install_missing
{
my ($remote, @base) = @_;
my @miss = &sad_missing_cmds(&sad_needed_cmds($remote, @base));
return () if (!@miss);
my $sys = &sad_package_system();
return () if (!$sys || !defined(&software::update_system_install));
my @pkgs = &sad_packages_for($sys, @miss);
return () if (!@pkgs);
&software::update_system_install(join(" ", @pkgs));
return @pkgs;
}

# ---------------------------------------------------------------------
# Command execution without a shell, with extra environment and stdin
# ---------------------------------------------------------------------

sub sad_exec
{
my ($env, $input, @args) = @_;
local $SIG{'PIPE'} = 'IGNORE';
pipe(my $out_rd, my $out_wr) or return (-1, "pipe() failed: $!");
pipe(my $in_rd, my $in_wr) or return (-1, "pipe() failed: $!");
my $pid = fork();
return (-1, "fork() failed: $!") if (!defined($pid));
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
	foreach my $k (keys %$env) { $ENV{$k} = $env->{$k}; }
	exec(@args) or exit(127);
	}
close($out_wr);
close($in_rd);
print $in_wr $input if (defined($input));
close($in_wr);
local $/ = undef;
my $out = <$out_rd>;
close($out_rd);
waitpid($pid, 0);
return ($? >> 8, defined($out) ? $out : '');
}

1;
