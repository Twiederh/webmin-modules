#!/usr/bin/perl
# Save (add or edit) a DNS record
require './samba-dns-lib.pl';
&ReadParse();
my $zone = $in{'zone'};
&error($text{'noZone'}) if ($zone eq '');
my $name = defined($in{'name'}) ? $in{'name'} : '';
my $type = $in{'type'};
my $ttl  = $in{'ttl'};
my $data;

# Stray blanks would shift the fields samba-tool splits at
foreach my $f (qw(mx_prio mx_target srv_prio srv_weight srv_port srv_target)) {
	$in{$f} =~ s/^\s+|\s+$//g if (defined($in{$f}));
	}

if ($type eq 'MX') {
	&error($text{'need_mx'}) if ($in{'mx_prio'} eq '' || $in{'mx_target'} eq '');
	$data = "$in{'mx_target'} $in{'mx_prio'}";
	}
elsif ($type eq 'SRV') {
	&error($text{'need_srv'}) if ($in{'srv_prio'} eq '' || $in{'srv_weight'} eq '' ||
				       $in{'srv_port'} eq '' || $in{'srv_target'} eq '');
	$data = "$in{'srv_target'} $in{'srv_port'} $in{'srv_prio'} $in{'srv_weight'}";
	}
else {
	$data = $in{'data_simple'};
	}
&error($text{'need_data'}) if ($data eq '');

my ($rv, $out);
if ($in{'orig_name'} ne '' || $in{'orig_type'} ne '') {
	# Editing an existing record
	if ($in{'orig_name'} eq $name && $in{'orig_type'} eq $type) {
		($rv, $out) = &update_record($zone, $name, $type, $in{'orig_data'}, $data, $ttl);
		}
	else {
		# Name or type changed : delete the old record and add the new one
		my ($rv1, $out1) = &delete_record($zone, $in{'orig_name'}, $in{'orig_type'}, $in{'orig_data'});
		my ($rv2, $out2) = &add_record($zone, $name, $type, $data, $ttl);
		$rv = $rv1 || $rv2;
		$out = "$out1\n$out2";
		}
	}
else {
	($rv, $out) = &add_record($zone, $name, $type, $data, $ttl);
	}

if ($rv) {
	&error("<pre>" . &html_escape($out) . "</pre>");
	}
else {
	&redirect("zone.cgi?zone=" . &urlize($zone));
	}
