#!/usr/bin/perl
# Set registry values of a GPO: the preset (Edge and Chrome sign-in servers)
# or one single value. Values are merged into the GPO, others stay as they are.
require './samba-gpo-lib.pl';
&ReadParse();

my $guid = $in{'guid'};
&valid_guid($guid) || &error($text{'err_badguid'});
my $mode = $in{'mode'} || '';
my @entries;

if ($mode eq 'preset') {
	my @servers = grep { $_ ne '' } map { my $x = defined($_) ? $_ : ''; $x =~ s/^\s+|\s+$//g; $x }
		(defined($in{'servers1'}) ? $in{'servers1'} : '', defined($in{'servers2'}) ? $in{'servers2'} : '');
	push(@servers, grep { $_ ne '' } split(/[\s,]+/, defined($in{'servers_more'}) ? $in{'servers_more'} : ''));
	my %seen; @servers = grep { !$seen{lc($_)}++ } @servers;
	&error($text{'pol_bad_servers'}) if (!@servers);
	foreach my $s (@servers) {
		&error($text{'pol_bad_servers'}) if ($s !~ /^[A-Za-z0-9._*:\-]{1,253}$/);
		}
	my $data = join(',', @servers);
	foreach my $key ('Software\\Policies\\Microsoft\\Edge', 'Software\\Policies\\Google\\Chrome') {
		push(@entries, { 'keyname' => $key, 'valuename' => 'AuthServerAllowlist',
				 'class' => 'MACHINE', 'type' => 'REG_SZ', 'data' => $data });
		}
	}
elsif ($mode eq 'single') {
	my $class = $in{'class'};
	my $keyname = defined($in{'keyname'}) ? $in{'keyname'} : '';
	my $valuename = defined($in{'valuename'}) ? $in{'valuename'} : '';
	my $type = $in{'type'};
	my $data = defined($in{'data'}) ? $in{'data'} : '';
	$keyname =~ s/^\s+|\s+$//g;
	$valuename =~ s/^\s+|\s+$//g;
	&error($text{'pol_bad_class'}) if ($class !~ /^(MACHINE|USER|BOTH)$/);
	&error($text{'pol_bad_key'}) if ($keyname eq '' || length($keyname) > 255 || $keyname =~ /[\x00-\x1f]/);
	&error($text{'pol_bad_key'}) if ($valuename eq '' || length($valuename) > 255 || $valuename =~ /[\x00-\x1f]/);
	if ($type eq 'REG_DWORD') {
		&error($text{'pol_bad_data'}) if ($data !~ /^\d{1,10}$/ || $data > 4294967295);
		$data = $data + 0;
		}
	elsif ($type eq 'REG_SZ' || $type eq 'REG_EXPAND_SZ') {
		&error($text{'pol_bad_data'}) if (length($data) > 2048 || $data =~ /[\x00-\x1f]/);
		}
	else {
		&error($text{'pol_bad_type'});
		}
	push(@entries, { 'keyname' => $keyname, 'valuename' => $valuename,
			 'class' => $class, 'type' => $type, 'data' => $data });
	}
else {
	&error($text{'pol_bad_mode'});
	}

my ($rv, $out) = &change_registry_policies($guid, \@entries, 0);
&error($text{'err_failed'} . "<pre>" . &html_escape($out) . "</pre>") if ($rv);

&webmin_log('policy', 'gpo', $guid, { 'mode' => $mode });
&redirect("index.cgi?gpo=" . &urlize($guid));
