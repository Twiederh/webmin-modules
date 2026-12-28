#!/usr/bin/perl
# Save or delete a certificate template
require './ca-server-lib.pl';
&ReadParse();
&ca_require();
&error_setup($text{'tmpl_err'});

if ($in{'delete'}) {
	&error($text{'tmpl_einuse'}) if ($in{'old'} eq ($config{'scep_template'} || 'Computer'));
	&ca_delete_template($in{'old'});
	&webmin_log("delete", "template", $in{'old'});
	&redirect("templates.cgi");
	exit;
	}

my $id = $in{'new'} ? $in{'id'} : $in{'old'};
&error($text{'tmpl_eid'}) if (!&ca_valid_template_id($id));
&error($text{'tmpl_eexists'}) if ($in{'new'} && &ca_get_template($id));
&error($text{'tmpl_ename'}) if ($in{'name'} !~ /\S/ || $in{'name'} =~ /[\r\n]/);
&error($text{'tmpl_edays'}) if ($in{'days'} !~ /^\d+$/ || $in{'days'} < 1 || $in{'days'} > 36500);
my @ku = grep { my $k = $_; grep { $_ eq $k } @KEY_USAGES } split(/\0/, $in{'ku'});
&error($text{'tmpl_enoku'}) if (!@ku);
my @eku = grep { my $k = $_; grep { $_ eq $k } @EXT_KEY_USAGES } split(/\0/, $in{'eku'});
foreach my $o (split(/[\s,]+/, $in{'eku_other'})) {
	&error(&text('tmpl_eekuo', &html_escape($o))) if ($o !~ /^\d+(\.\d+)+$/ && $o !~ /^[A-Za-z]+$/);
	push(@eku, $o);
	}
my $old = $in{'new'} ? {} : (&ca_get_template($id) || &error($text{'tmpl_enotfound'}));
my $t = { %$old, 'id' => $id, 'name' => $in{'name'}, 'days' => $in{'days'},
	  'ku' => join(",", @ku), 'eku' => join(",", @eku),
	  'ca' => $in{'ca'} ? 1 : 0, 'cn_as_san' => $in{'cn_as_san'} ? 1 : 0 };

# Automatic enrollment
$t->{'ae'} = $in{'ae'} ? 1 : 0;
if ($t->{'ae'} || $old->{'oid'}) {
	$t->{'ae_type'} = $in{'ae_type'} eq 'user' ? 'user' : 'computer';
	$t->{'minkey'} = $in{'minkey'} =~ /^(2048|3072|4096)$/ ? $1 : 2048;
	&error($text{'tmpl_erenew'}) if ($in{'renew_days'} !~ /^\d+$/ || $in{'renew_days'} < 1);
	$t->{'renew_days'} = $in{'renew_days'};
	# Groups are stored with their SID; only names that are new are looked up
	my %known = map { lc($_->{'name'}) => $_ } &enroll_groups($old);
	my @g;
	foreach my $n (split(/[\r\n]+/, $in{'ae_groups'})) {
		$n =~ s/^\s+|\s+$//g;
		next if ($n eq '');
		my $g = $known{lc($n)};
		if (!$g) {
			my $err;
			&error($text{'tmpl_eadsetup'}) if (grep { $_ ne 'tls' } &enroll_missing());
			($g, $err) = &enroll_find_group($n);
			&error($text{'tmpl_ead'} . "<pre>" . &html_escape($err) . "</pre>") if ($err);
			&error(&text('tmpl_egroup', &html_escape($n))) if (!$g);
			}
		push(@g, $g);
		}
	$t->{'ae_groups'} = join("\n", map { "$_->{'sid'}=$_->{'name'}" } @g);
	&error($text{'tmpl_enogroups'}) if ($t->{'ae'} && !@g);
	my $problem = &enroll_template_problem($t);
	&error($text{"tmpl_eae_$problem"}) if ($t->{'ae'} && $problem);
	$t->{'oid'} ||= &enroll_new_oid();
	# Clients notice a changed template by its version
	$t->{'rev'} = ($old->{'rev'} || 0) + 1;
	}
my $e = &ca_save_template($t);
&error(&html_escape($e)) if ($e);
&webmin_log("save", "template", $id);
&redirect("templates.cgi");
