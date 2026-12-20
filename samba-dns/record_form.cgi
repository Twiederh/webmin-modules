#!/usr/bin/perl
# Add or edit a single DNS record
require './samba-dns-lib.pl';
&ReadParse();
my $zone = $in{'zone'};
&error($text{'noZone'}) if ($zone eq '');
my $editing = ($in{'name'} ne '' || $in{'type'} ne '');

&ui_print_header(undef, $editing ? $text{'edit_title'} : $text{'add_title'}, "");

my $name = defined($in{'name'}) ? $in{'name'} : '';
my $type = $in{'type'} ne '' ? $in{'type'} : 'A';
my $data = defined($in{'data'}) ? $in{'data'} : '';

my ($mx_target, $mx_prio) = $type eq 'MX' ? &parse_mx($data) : ();
my ($srv_target, $srv_port, $srv_prio, $srv_weight) =
	$type eq 'SRV' ? &parse_srv($data) : ();

print "<form action=save_record.cgi method=post>\n";
print "<input type=hidden name=zone value='", &html_escape($zone), "'>\n";
if ($editing) {
	print "<input type=hidden name=orig_name value='", &html_escape($name), "'>\n";
	print "<input type=hidden name=orig_type value='", &html_escape($type), "'>\n";
	print "<input type=hidden name=orig_data value='", &html_escape($data), "'>\n";
	}

print "<table>\n";
print "<tr><td>", $text{'rec_name'}, "</td><td>",
      "<input type=text name=name value='", &html_escape($name), "' size=40>",
      " <i>", $text{'name_hint'}, "</i></td></tr>\n";

print "<tr><td>", $text{'rec_type'}, "</td><td><select name=type onchange=\"updateFields()\" id=typesel>\n";
foreach my $t (qw(A AAAA CNAME MX NS PTR SRV TXT SOA)) {
	print "<option value='$t'", ($t eq $type ? " selected" : ""), ">$t</option>\n";
	}
print "</select></td></tr>\n";

print "<tr id=row_simple><td>", $text{'rec_data'}, "</td><td>",
      "<input type=text name=data_simple id=data_simple value='",
      &html_escape($type =~ /^(MX|SRV)$/ ? '' : $data), "' size=55></td></tr>\n";

print "<tr id=row_mx style='display:none'><td>", $text{'mx_fields'}, "</td><td>",
      $text{'priority'}, " <input type=text name=mx_prio size=5 value='", &html_escape($mx_prio), "'> ",
      $text{'target'}, " <input type=text name=mx_target size=40 value='", &html_escape($mx_target), "'>",
      "</td></tr>\n";

print "<tr id=row_srv style='display:none'><td>", $text{'srv_fields'}, "</td><td>",
      $text{'priority'}, " <input type=text name=srv_prio size=5 value='", &html_escape($srv_prio), "'> ",
      $text{'weight'}, " <input type=text name=srv_weight size=5 value='", &html_escape($srv_weight), "'> ",
      $text{'port'}, " <input type=text name=srv_port size=5 value='", &html_escape($srv_port), "'> ",
      $text{'target'}, " <input type=text name=srv_target size=30 value='", &html_escape($srv_target), "'>",
      "</td></tr>\n";

print "<tr><td>", $text{'rec_ttl'}, "</td><td>",
      "<input type=text name=ttl value='", &html_escape($in{'ttl'}), "' size=10> ",
      "<i>", $text{'ttl_hint'}, "</i></td></tr>\n";

print "</table>\n";
print "<input type=submit value='", $text{'save'}, "'>\n";
print "</form>\n";

print <<EOF;
<script>
function updateFields() {
  var t = document.getElementById('typesel').value;
  document.getElementById('row_simple').style.display = (t=='MX'||t=='SRV') ? 'none' : '';
  document.getElementById('row_mx').style.display = (t=='MX') ? '' : 'none';
  document.getElementById('row_srv').style.display = (t=='SRV') ? '' : 'none';
}
updateFields();
</script>
EOF

&ui_print_footer("zone.cgi?zone=" . &urlize($zone), $text{'zone_return'});
