#!/usr/bin/perl
require './pocketid-saml-lib.pl';
&ReadParse();
&error_setup($text{'client_err'});
my $a = $in{'action'};
my @groups = split(/\0/, $in{'groups'} || '');
my @msg;

if ($a eq 'create') {
	$in{'name'} =~ /\S/ || &error($text{'client_err_name'});
	length($in{'name'}) <= 50 || &error($text{'client_err_name'});
	my ($c, $secret, $err) = &pid_create_client($in{'name'}, \@groups);
	&error(&html_escape($err)) if (!$c);
	$config{'client_id'} = $c->{'id'};
	$config{'client_secret'} = $secret if ($secret);
	$config{'client_name'} = $in{'name'};
	&ps_save_config();
	&webmin_log("create", "client", $c->{'id'});
	&error(&text('client_partial', &html_escape($err))) if ($err);
	}
elsif ($a eq 'link') {
	$in{'client_id'} =~ /^[\w\-]+$/ || &error($text{'client_err_id'});
	my ($c, $err) = &pid_get_client($in{'client_id'});
	&error(&html_escape($err)) if ($err);
	$config{'client_id'} = $in{'client_id'};
	$config{'client_secret'} = $in{'client_secret'};  # may be empty: create one afterwards
	&ps_save_config();
	$err = &pid_sync_callback();
	&error(&text('client_partial', &html_escape($err))) if ($err);
	&webmin_log("link", "client", $c->{'id'});
	}
elsif ($a eq 'secret') {
	my ($s, $err) = &pid_new_secret($config{'client_id'});
	&error(&html_escape($err)) if ($err);
	$config{'client_secret'} = $s;
	&ps_save_config();
	&webmin_log("secret", "client", $config{'client_id'});
	}
elsif ($a eq 'groups') {
	my (undef, $err) = &pid_set_groups($config{'client_id'}, \@groups);
	&error(&html_escape($err)) if ($err);
	&webmin_log("groups", "client", $config{'client_id'});
	}
elsif ($a eq 'sync') {
	my $err = &pid_sync_callback();
	&error(&html_escape($err)) if ($err);
	}
elsif ($a eq 'unlink') {
	&ps_confirm("save_client.cgi", $text{'client_unlink_btn'}, $text{'client_unlink_confirm'},
		    $text{'client_unlink_btn'}, { 'action' => 'unlink' });
	$config{'client_id'} = '';
	$config{'client_secret'} = '';
	&ps_save_config();
	}
elsif ($a eq 'delete') {
	&ps_confirm("save_client.cgi", $text{'client_delete_btn'},
		    &text('client_delete_confirm', "<tt>" . &html_escape($config{'client_id'}) . "</tt>"),
		    $text{'client_delete_btn'}, { 'action' => 'delete' });
	my $err = &pid_delete_client($config{'client_id'});
	&error(&html_escape($err)) if ($err && $err !~ /^HTTP 404/);
	&webmin_log("delete", "client", $config{'client_id'});
	$config{'client_id'} = '';
	$config{'client_secret'} = '';
	&ps_save_config();
	}
else {
	&error("unknown action");
	}
&redirect("client.cgi");
