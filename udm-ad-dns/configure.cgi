#!/usr/bin/perl
require './udm-ad-dns-lib.pl';
&ReadParse();
&ui_print_header(undef, $text{'config_title'}, "");

# Saved secrets are never written into the page, only the hint that there is one
sub secret_field
{
my ($name, $size) = @_;
my $rv = "<input type=password name=$name value='' size=$size autocomplete=new-password>";
if ($config{$name} ne '') {
	$rv .= " ".$text{'cfg_secret_keep'}.
	       " <label><input type=checkbox name=clear_$name value=1> ".
	       $text{'cfg_secret_clear'}."</label>";
	}
return $rv;
}

# Zone dropdown, if AD is already reachable
my @zones;
my ($zlist, $zerr) = &ad_list_zones(\%config);
@zones = @$zlist if (!$zerr && $zlist);

print "<form action=save_configure.cgi method=post>\n<table>\n";

print "<tr><td colspan=2><b>", $text{'section_udm'}, "</b></td></tr>\n";
print "<tr><td>", $text{'cfg_udm_host'}, "</td><td>",
      "<input type=text name=udm_host value='", &html_escape($config{'udm_host'}), "' size=40>",
      " <i>", $text{'cfg_udm_host_hint'}, "</i></td></tr>\n";
print "<tr><td>", $text{'cfg_udm_scheme'}, "</td><td><select name=udm_scheme>\n";
foreach my $s ('https', 'http') {
	print "<option value='$s'", (($config{'udm_scheme'} || 'https') eq $s ? " selected" : ""), ">$s</option>\n";
	}
print "</select></td></tr>\n";
print "<tr><td>", $text{'cfg_udm_verify_ssl'}, "</td><td><input type=checkbox name=udm_verify_ssl value=1",
      ($config{'udm_verify_ssl'} ? " checked" : ""), "> <i>", $text{'cfg_udm_verify_ssl_hint'}, "</i></td></tr>\n";
print "<tr><td>", $text{'cfg_udm_auth_mode'}, "</td><td><select name=udm_auth_mode>\n";
foreach my $m ('legacy', 'apikey') {
	print "<option value='$m'", ((&udm_auth_mode(\%config)) eq $m ? " selected" : ""), ">",
	      $text{"cfg_udm_auth_$m"}, "</option>\n";
	}
print "</select> <i>", $text{'cfg_udm_auth_mode_hint'}, "</i></td></tr>\n";
print "<tr><td>", $text{'cfg_udm_user'}, "</td><td><input type=text name=udm_user value='",
      &html_escape($config{'udm_user'}), "' size=30> <i>", $text{'cfg_udm_legacy_only_hint'}, "</i></td></tr>\n";
print "<tr><td>", $text{'cfg_udm_pass'}, "</td><td>", &secret_field('udm_pass', 30), " <i>", $text{'cfg_udm_legacy_only_hint'}, "</i></td></tr>\n";
print "<tr><td>", $text{'cfg_udm_api_key'}, "</td><td>", &secret_field('udm_api_key', 40), " <i>", $text{'cfg_udm_api_key_hint'}, "</i></td></tr>\n";
print "<tr><td>", $text{'cfg_udm_site'}, "</td><td><input type=text name=udm_site value='",
      &html_escape($config{'udm_site'} || 'default'), "' size=20> <i>", $text{'cfg_udm_site_hint'}, "</i></td></tr>\n";
print "<tr><td>", $text{'cfg_udm_api_path'}, "</td><td><input type=text name=udm_api_path value='",
      &html_escape($config{'udm_api_path'} || '/proxy/network/v2/api/site/{site}/static-dns'), "' size=55><br>",
      "<i>", $text{'cfg_udm_api_path_hint'}, "</i></td></tr>\n";

print "<tr><td colspan=2><hr><b>", $text{'section_ad'}, "</b></td></tr>\n";
print "<tr><td>", $text{'cfg_samba_tool'}, "</td><td><input type=text name=samba_tool value='",
      &html_escape($config{'samba_tool'} || '/usr/bin/samba-tool'), "' size=50></td></tr>\n";
print "<tr><td>", $text{'cfg_ad_dc_server'}, "</td><td><input type=text name=ad_dc_server value='",
      &html_escape($config{'ad_dc_server'} || 'localhost'), "' size=30></td></tr>\n";
print "<tr><td>", $text{'cfg_ad_zone'}, "</td><td>";
if (@zones) {
	print "<select name=ad_zone>\n";
	foreach my $z (@zones) {
		print "<option value='", &html_escape($z), "'", ($config{'ad_zone'} eq $z ? " selected" : ""), ">",
		      &html_escape($z), "</option>\n";
		}
	print "</select>";
	}
else {
	print "<input type=text name=ad_zone value='", &html_escape($config{'ad_zone'}), "' size=30>";
	print " <i>", $text{'cfg_ad_zone_hint'}, "</i>";
	}
print "</td></tr>\n";
print "<tr><td>", $text{'cfg_ad_auth_method'}, "</td><td><select name=ad_auth_method>\n";
foreach my $m ('password', 'kerberos') {
	print "<option value='$m'", (($config{'ad_auth_method'} || 'password') eq $m ? " selected" : ""), ">",
	      $text{"cfg_auth_$m"}, "</option>\n";
	}
print "</select></td></tr>\n";
print "<tr><td>", $text{'cfg_ad_admin_user'}, "</td><td><input type=text name=ad_admin_user value='",
      &html_escape($config{'ad_admin_user'} || 'Administrator'), "' size=30></td></tr>\n";
print "<tr><td>", $text{'cfg_ad_admin_pass'}, "</td><td>", &secret_field('ad_admin_pass', 30), "</td></tr>\n";

print "<tr><td colspan=2><hr><b>", $text{'section_sync'}, "</b></td></tr>\n";
print "<tr><td>", $text{'cfg_sync_types'}, "</td><td>";
my %cur = map { $_ => 1 } split(/,/, $config{'sync_types'} || 'A,AAAA,CNAME');
foreach my $t ('A', 'AAAA', 'CNAME', 'MX', 'SRV', 'TXT') {
	print "<input type=checkbox name='type_$t' value=1", ($cur{$t} ? " checked" : ""), "> $t &nbsp; \n";
	}
print "</td></tr>\n";

print "</table>\n";
print "<input type=submit value='", $text{'save'}, "'>\n";
print "</form>\n";

&ui_print_footer("index.cgi", $text{'index_return'});
