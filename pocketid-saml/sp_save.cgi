#!/usr/bin/perl
require './pocketid-saml-lib.pl';
&ReadParse();
&error_setup($text{'sp_err'});
if ($in{'delete'}) {
	my $sp = &sp_get($in{'id'}) || &error($text{'sp_notfound'});
	&ps_confirm("sp_save.cgi", $text{'sp_delete_title'},
		    &text('sp_delete_confirm', "<tt>" . &html_escape($sp->{'entity_id'}) . "</tt>"),
		    $text{'delete'}, { 'id' => $in{'id'}, 'delete' => 1 });
	my $err = &sp_delete($in{'id'});
	&error(&html_escape($err)) if ($err);
	&webmin_log("delete", "sp", $sp->{'entity_id'});
	&redirect("sps.cgi");
	exit;
	}
my $old = $in{'id'} ? &sp_get($in{'id'}) : undef;
$in{'id'} && !$old && &error($text{'sp_notfound'});
$in{'entity_id'} =~ s/^\s+|\s+$//g;
$in{'entity_id'} =~ /^\S+$/ || &error($text{'sp_err_entity'});
my $dup = &sp_by_entity($in{'entity_id'});
$dup && (!$old || $dup->{'id'} ne $old->{'id'}) && &error($text{'sp_err_dup'});
my @acs;
my $i = 0;
# the index from the metadata stays: requests may name the address by it
my %index = map { $_->{'url'} => $_->{'index'} } @{($old || {})->{'acs'} || []};
foreach my $l (split(/\r?\n/, $in{'acs'})) {
	$l =~ s/^\s+|\s+$//g;
	next if ($l eq '');
	my ($url, $binding) = split(/\s+/, $l, 2);
	$url =~ /^https?:\/\/\S+$/ || &error(&text('sp_err_acs', &html_escape($url)));
	push(@acs, { 'url' => $url, 'binding' => $binding || $B_POST, 'index' => defined($index{$url}) ? $index{$url} : $i,
		     'default' => $i == 0 ? 1 : 0 });
	$i++;
	}
@acs || &error($text{'sp_err_noacs'});
$in{'slo_url'} eq '' || $in{'slo_url'} =~ /^https?:\/\/\S+$/ || &error($text{'sp_err_slo'});
$in{'nameid_format'} =~ /^(transient|persistent|email|unspecified)$/ || &error("nameid");
$in{'sign_mode'} =~ /^(assertion|response|both)$/ || &error("sign");
$in{'uid_claim'} =~ /^(|preferred_username|email|email_local|sub)$/ || &error("uid");
my $sp = { %{$old || {}},
	   'name' => $in{'name'} || $in{'entity_id'},
	   'enabled' => $in{'enabled'} ? 1 : 0,
	   'entity_id' => $in{'entity_id'},
	   'acs' => \@acs,
	   'slo_url' => $in{'slo_url'},
	   'slo_binding' => $old && ($old->{'slo_url'} || '') eq $in{'slo_url'} && $old->{'slo_binding'}
		? $old->{'slo_binding'} : $B_POST,
	   'nameid_format' => $in{'nameid_format'},
	   'uid_claim' => $in{'uid_claim'},
	   'sign_mode' => $in{'sign_mode'},
	   'required_group' => $in{'required_group'} };
$sp->{'id'} ||= &sc_random_hex(8);
# sp_store matches new entries by entity ID; pass the id explicitly
my $err = &sp_store($sp);
&error(&html_escape($err)) if ($err);
&webmin_log($old ? "modify" : "create", "sp", $sp->{'entity_id'});
&redirect("sps.cgi");
