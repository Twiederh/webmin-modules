#!/usr/bin/perl
# Save (add or edit) a DNS record
require './samba-dns-lib.pl';
&ReadParse();
&error_setup($text{'save_err'});
my $zone = $in{'zone'};
&error($text{'noZone'}) if ($zone eq '');
my $type = $in{'type'};
my $editing = $in{'orig_type'} ne '';
&error($text{'bad_type'}) if ($type ne 'SOA' && !(grep { $_ eq $type } @RECORD_TYPES) ||
			      $type eq 'SOA' && $in{'orig_type'} ne 'SOA');
my $name = &check_name(defined($in{'name'}) ? $in{'name'} : '', $zone);
&error($text{'bad_name'}) if (!defined($name));

my @new;
if ($type eq 'TXT') {
	# One string per line; a string holds 255 bytes at most, longer ones
	# (DKIM keys) are split as every resolver joins them again
	foreach my $l (split(/\r?\n/, $in{'data_txt'})) {
		push(@new, $l =~ /(.{1,255})/gs) if ($l ne '');
		}
	}
else {
	my @names = $type eq 'MX' ? qw(mx_prio mx_target) :
		    $type eq 'SRV' ? qw(srv_prio srv_weight srv_port srv_target) :
		    $type eq 'SOA' ? map { "soa_$_" } qw(primary mailbox serial refresh retry expire minimum) :
		    ('data_simple');
	@new = map { my $v = $in{$_}; $v =~ s/^\s+|\s+$//g; $v } @names;
	}
my $err = &check_fields($type, @new);
&error($err) if ($err);
my $ttl = $in{'ttl'};
$ttl =~ s/\s//g;
&error($text{'bad_ttl'}) if ($ttl ne '' && ($ttl !~ /^\d{1,10}$/ || $ttl > 2147483647));

my ($rv, $out, @old);
if ($editing) {
	@old = &key_fields($in{'orig_key'});
	($rv, $out) = &change_record($zone, $in{'orig_name'}, $in{'orig_type'}, \@old,
				     $name, $type, \@new, $ttl);
	}
else {
	($rv, $out) = &add_record($zone, $name, $type, \@new, $ttl);
	}
&error(&helper_error($out)) if ($rv);
&webmin_log($editing ? 'modify' : 'create', 'record', &fixname($name) . " $type",
	    { 'zone' => $zone, 'data' => &format_data($type, @new) });

if ($in{'ptr'} && $name !~ /\*/) {
	my $perr = &sync_ptr($zone,
		$editing && $in{'orig_type'} =~ /^A(AAA)?$/ ? [ $in{'orig_type'}, $old[0], $in{'orig_name'} ] : undef,
		$type =~ /^A(AAA)?$/ ? [ $type, $new[0], $name ] : undef, $ttl);
	if ($perr) {
		&ui_print_header(&html_escape($zone), $text{'edit_title'}, "");
		print "<p><b>", $text{'ptr_err'}, "</b></p>\n<p>", $perr, "</p>\n";
		&ui_print_footer("zone.cgi?zone=" . &urlize($zone), $text{'zone_return'});
		exit;
		}
	}
&redirect("zone.cgi?zone=" . &urlize($zone));
