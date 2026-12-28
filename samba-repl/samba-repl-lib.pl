#!/usr/bin/perl
# samba-repl-lib.pl
# Library functions for the Samba Replication Monitor Webmin module.
#
# Everything goes through 'samba-tool drs ...', the counterpart of repadmin.
# The other domain controllers are found in Active Directory and asked over
# the network, with the machine account unless an account is configured.

BEGIN { push(@INC, ".."); };
use WebminCore;
&init_config();
require './wm-buttons.pl';

our (%text, %config, %in);

# ---------------------------------------------------------------------
# Config accessors
# ---------------------------------------------------------------------

sub samba_tool_path
{
return $config{'samba_tool'} && $config{'samba_tool'} ne '' ?
	$config{'samba_tool'} : '/usr/bin/samba-tool';
}

# List of DC names/addresses configured for the dashboard (one per line,
# blank lines and '#' comments ignored)
sub dc_list
{
my @dcs;
foreach my $line (split(/\n/, $config{'dc_list'})) {
	$line =~ s/^\s+//; $line =~ s/\s+$//;
	next if ($line eq '' || $line =~ /^#/);
	push(@dcs, $line);
	}
return @dcs;
}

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
	# Release Webmin's tied handles; nothing may wait for a typed password
	untie(*STDIN); untie(*STDOUT); untie(*STDERR);
	open(STDIN, "<", "/dev/null");
	open(STDERR, ">&STDOUT");
	exec(@args) or exit(127);
	}
local $/ = undef;
my $out = <$fh>;
close($fh);
my $rv = $? >> 8;
return ($rv, $out);
}

# Credentials for a named DC: the configured account, else the machine
# account, which is enough for every query between domain controllers
sub auth_args
{
return $config{'admin_user'} && defined($config{'admin_pass'}) && $config{'admin_pass'} ne '' ?
	('-U', $config{'admin_user'}) : ('-P');
}

sub run_drs
{
my ($dc, @subargs) = @_;
my @cmd = ( &samba_tool_path(), 'drs', @subargs );
push(@cmd, $dc, &auth_args()) if ($dc ne '' && $dc ne 'local');
return &run_auth(@cmd);
}

sub run_auth
{
my (@cmd) = @_;
local $ENV{'PASSWD'} = $config{'admin_pass'}
	if (defined($config{'admin_pass'}) && $config{'admin_pass'} ne '');
return &run_cmd(@cmd);
}

sub show_repl { my ($dc) = @_; return &run_drs($dc, 'showrepl'); }
sub trigger_kcc { my ($dc) = @_; return &run_drs($dc, 'kcc'); }

sub force_replicate
{
my ($dest, $source, $nc) = @_;
return &run_auth(&samba_tool_path(), 'drs', 'replicate', $dest, $source, $nc, &auth_args());
}

# ---------------------------------------------------------------------
# Domain controllers
# ---------------------------------------------------------------------

# All DCs: the ones Active Directory knows (server objects with NTDS
# settings, read from the local database) and those from the settings.
# Each is { name, local }; the DC this module runs on comes first.
sub all_dcs
{
my $ldb = '/var/lib/samba/private/sam.ldb';
my (@dcs, %seen);
my $me = lc(&get_system_hostname(1));
if (-e $ldb) {
	(my $search = &samba_tool_path()) =~ s/samba-tool$/ldbsearch/;
	my ($rv, $out) = &run_cmd($search, '-H', $ldb, '--cross-ncs',
		'(|(objectClass=server)(objectClass=nTDSDSA))', 'dNSHostName');
	$out =~ s/\r?\n //g;
	my (%host, %ntds, $dn);
	foreach my $l (split(/\r?\n/, $rv ? '' : $out)) {
		if ($l =~ /^dn: (?:CN=NTDS Settings,(.*)|(.*))$/i) {
			$dn = $2;
			$ntds{lc($1)} = 1 if (defined($1));
			}
		elsif ($l =~ /^dNSHostName: (\S+)/ && defined($dn)) { $host{lc($dn)} = $1; }
		}
	foreach my $d (sort { $host{$a} cmp $host{$b} } keys %host) {
		next if (!$ntds{$d} || $seen{lc($host{$d})}++);
		(my $short = lc($host{$d})) =~ s/\..*$//;
		push(@dcs, { 'name' => $host{$d}, 'local' => $short eq $me ? 1 : 0 });
		}
	@dcs = ({ 'name' => 'local', 'local' => 1 }, @dcs) if (!grep { $_->{'local'} } @dcs);
	}
foreach my $c (&dc_list()) {
	# The same DC may be listed with its short name
	next if (grep { lc($_->{'name'}) eq lc($c) || index(lc($_->{'name'}), lc($c) . '.') == 0 } @dcs);
	push(@dcs, { 'name' => $c, 'local' => 0 });
	}
return sort { $b->{'local'} <=> $a->{'local'} } @dcs;
}

sub dc_label
{
my ($dc) = @_;
return $text{'this_dc'} if ($dc->{'name'} eq 'local');
return &html_escape($dc->{'name'}) . ($dc->{'local'} ? " (" . $text{'this_server'} . ")" : "");
}

# The entry of a DC named in a form or link; only known DCs are accepted
sub find_dc
{
my ($name) = @_;
my @dcs = &all_dcs();
return $dcs[0] if (!defined($name) || $name eq '' || $name eq 'local');
my ($dc) = grep { lc($_->{'name'}) eq lc($name) } @dcs;
return $dc;
}

# Quick check before samba-tool runs into its long timeout
sub dc_reachable
{
my ($host) = @_;
require IO::Socket::IP;
my $s = IO::Socket::IP->new('PeerHost' => $host, 'PeerPort' => 135, 'Timeout' => 3);
return $s ? 1 : 0;
}

# ---------------------------------------------------------------------
# Replication report
# ---------------------------------------------------------------------

# Report of one DC: ({ header, inbound => [...], outbound => [...], raw }) or
# (undef, error). Each neighbour: { nc, partner, success, last_attempt,
# result, failures, last_success }.
sub repl_report
{
my ($dc) = @_;
my $name = $dc->{'local'} ? '' : $dc->{'name'};
return (undef, &text('dc_unreachable', $name)) if ($name ne '' && !&dc_reachable($name));
my ($rv, $out) = &run_drs($name, 'showrepl', '--json');
my ($json) = $out =~ /^(\{.*\})/ms;
return (undef, $out) if ($rv || !defined($json));
require JSON::PP;
my $data = eval { JSON::PP->new->decode($json) };
return (undef, $@) if (!$data);
return { 'inbound' => [ &neighbours($data->{'repsFrom'}) ],
	 'outbound' => [ &neighbours($data->{'repsTo'}) ] };
}

sub neighbours
{
my ($list) = @_;
my @rv;
foreach my $n (@{$list || []}) {
	next if ($n->{'is deleted'});
	my $partner = $n->{'DSA'};
	if (!defined($partner)) {
		$partner = $n->{'NTDS DN'};
		$partner = "$2\\$1" if ($partner =~ /^CN=NTDS Settings,CN=([^,]+),CN=Servers,CN=([^,]+),/i);
		}
	my $msg = $n->{'last attempt message'};
	my $ok = $msg =~ /^was successful/ && !$n->{'consecutive failures'} ? 1 : 0;
	$msg =~ s/^failed, result //;
	push(@rv, { 'nc' => $n->{'NC dn'}, 'partner' => $partner, 'success' => $ok,
		    'result' => $ok ? '' : $msg, 'failures' => $n->{'consecutive failures'} || 0,
		    'last_attempt' => &repl_time($n->{'last attempt time'}),
		    'last_success' => &repl_time($n->{'last success'}) });
	}
return @rv;
}

# "NTTIME(0)" means that it never happened
sub repl_time { my ($t) = @_; return !defined($t) || $t =~ /^NTTIME\(/ ? '-' : $t; }

sub status_html
{
my ($e) = @_;
return "<span style='color:#080'><b>OK</b></span>" if ($e->{'success'});
return "<span style='color:#c00'><b>" . $text{'status_error'} . "</b></span>" .
       ($e->{'result'} ne '' ? " (" . &html_escape($e->{'result'}) . ")" : "");
}

# Naming contexts of the domain, the big ones first
sub naming_contexts
{
my ($info) = @_;
my %nc = map { $_->{'nc'} => 1 } @{$info->{'inbound'}}, @{$info->{'outbound'}};
return sort { length($a) <=> length($b) || $a cmp $b } keys %nc;
}

sub filter_js
{
return <<'WM_FILTER_JS';
<script type="text/javascript">
function wm_filter_rows(input) {
	var filter = input.value.toLowerCase();
	var rows = document.querySelectorAll('tr.ui_columns_row, tr.ui_checked_columns');
	for (var i = 0; i < rows.length; i++) {
		rows[i].style.display = (filter === '' || rows[i].textContent.toLowerCase().indexOf(filter) > -1) ? '' : 'none';
		}
	}
</script>
WM_FILTER_JS
}

sub filter_box
{
return &filter_js() . "<p><input type=\"text\" size=40 onkeyup=\"wm_filter_rows(this)\" placeholder=\"" .
       $text{'search'} . "\"></p>\n";
}

1;
