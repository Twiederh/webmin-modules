#!/usr/bin/perl
# Installierte Versionen auf allen Servern abfragen
require './module-deploy-lib.pl';
my @servers = &list_deploy_servers();
my @catalog = &read_catalog();
my $res = &query_all_servers(\@servers, \@catalog);
my $bad = grep { $res->{$_}->{'error'} } keys %$res;
&redirect("index.cgi?msg=".&urlize(&text('status_done',
	scalar(@servers) - $bad, $bad)));
