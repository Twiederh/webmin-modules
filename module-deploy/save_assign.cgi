#!/usr/bin/perl
# Zuordnung Server -> Module speichern
require './module-deploy-lib.pl';
&ReadParse();
&error_setup($text{'assign_err'});

my @servers = &list_deploy_servers();
my @catalog = &read_catalog();
my %sid = map { $_->{'id'}, 1 } @servers;
my %mod = map { $_->{'name'}, 1 } @catalog;

# Zuordnungen von Servern/Modulen, die hier nicht angezeigt wurden, behalten
my $old = &read_assign() || { };
my %new;
foreach my $id (keys %$old) {
	next if ($sid{$id});
	$new{$id} = $old->{$id};
	}
foreach my $id (keys %sid) {
	foreach my $m (keys %{$old->{$id} || { }}) {
		$new{$id}{$m} = 1 if (!$mod{$m});
		}
	}
foreach my $k (keys %in) {
	next if ($k !~ /^a_(\d+)_(.+)$/);
	my ($id, $m) = ($1, $2);
	$new{$id}{$m} = 1 if ($sid{$id} && $mod{$m} && $in{$k});
	}
&save_assign(\%new);
&webmin_log("assign");
&redirect($in{'plan'} ? "plan.cgi" : "index.cgi");
