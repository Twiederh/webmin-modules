#!/usr/bin/perl
# Add or edit a single DNS record
require './samba-dns-lib.pl';
&ReadParse();
my $zone = $in{'zone'};
&error($text{'noZone'}) if ($zone eq '');
my $editing = defined($in{'key'}) && $in{'type'} ne '';

&ui_print_header(&html_escape($zone), $editing ? $text{'edit_title'} : $text{'add_title'}, "");

my $name = defined($in{'name'}) ? $in{'name'} : '';
my $reverse = $zone =~ /\.(in-addr|ip6)\.arpa$/i;
my $type = $in{'type'} ne '' ? $in{'type'} : $reverse ? 'PTR' : 'A';
my @f = $editing ? &key_fields($in{'key'}) : ();

print &ui_form_start("save_record.cgi", "post");
print &ui_hidden("zone", $zone);
if ($editing) {
	print &ui_hidden("orig_name", $name);
	print &ui_hidden("orig_type", $type);
	print &ui_hidden("orig_key", $in{'key'});
	}
print &ui_table_start($editing ? $text{'edit_title'} : $text{'add_title'}, undef, 2);

if ($type eq 'SOA') {
	# Exactly one per zone, at its top : neither name nor type can change
	print &ui_hidden("name", ""), &ui_hidden("type", "SOA");
	print &ui_table_row($text{'rec_type'}, "SOA");
	my @n = qw(primary mailbox serial refresh retry expire minimum);
	for (my $i = 0; $i < @n; $i++) {
		print &ui_table_row($text{"soa_$n[$i]"},
			&ui_textbox("soa_$n[$i]", $f[$i], $i < 2 ? 50 : 12) .
			($i == 1 ? " <i>$text{'soa_mailbox_hint'}</i>" : $i > 2 ? " $text{'seconds'}" : ""));
		}
	}
else {
	print &ui_table_row($text{'rec_name'}, &ui_textbox("name", $name, 40) .
		" <tt>." . &html_escape($zone) . "</tt><br><i>" . $text{'name_hint'} . "</i>");
	print &ui_table_row($text{'rec_type'},
		&ui_select("type", $type, [ map { [ $_, $text{"type_$_"} ] } @RECORD_TYPES ],
			   1, 0, 1, 0, "id=typesel onchange='updateFields()'"));
	my $row = sub {
		my ($id, $label, $html) = @_;
		print &ui_table_row("<span class='rf_$id'>$label</span>", "<span class='rf_$id'>$html</span>");
		};
	&$row('simple', $text{'rec_data'},
	      &ui_textbox("data_simple", $type =~ /^(MX|SRV|TXT)$/ ? '' : $f[0], 55) .
	      "<br><i id=data_hint></i>");
	&$row('mx', $text{'mx_fields'},
	      $text{'priority'} . " " . &ui_textbox("mx_prio", $type eq 'MX' ? $f[0] : 10, 5) . " " .
	      $text{'target'} . " " . &ui_textbox("mx_target", $type eq 'MX' ? $f[1] : '', 40));
	my @s = $type eq 'SRV' ? @f : (0, 100, '', '');
	&$row('srv', $text{'srv_fields'},
	      $text{'priority'} . " " . &ui_textbox("srv_prio", $s[0], 5) . " " .
	      $text{'weight'} . " " . &ui_textbox("srv_weight", $s[1], 5) . " " .
	      $text{'port'} . " " . &ui_textbox("srv_port", $s[2], 5) . " " .
	      $text{'target'} . " " . &ui_textbox("srv_target", $s[3], 30));
	&$row('txt', $text{'rec_data'},
	      &ui_textarea("data_txt", $type eq 'TXT' ? join("\n", @f) : '', 4, 70) .
	      "<br><i>" . $text{'txt_hint'} . "</i>");
	&$row('ptr', $text{'ptr_label'},
	      &ui_checkbox("ptr", 1, $editing ? $text{'ptr_update'} : $text{'ptr_create'}, 0));
	}

print &ui_table_row($text{'rec_ttl'}, &ui_textbox("ttl", $in{'ttl'}, 10) . " " .
	$text{'seconds'} . " <i>" . $text{$editing ? 'ttl_hint_edit' : 'ttl_hint'} . "</i>");
print &ui_table_end();
print &ui_form_end([ [ undef, $text{'save'} ] ]);

if ($type ne 'SOA') {
	my %h = map { $_ => $text{"hint_$_"} } qw(A AAAA CNAME NS PTR);
	my $js = join(",", map { my $v = $h{$_}; $v =~ s/(['\\])/\\$1/g; "$_:'$v'" } sort keys %h);
	print <<EOF2;
<script type="text/javascript">
var rec_hints = {$js};
function updateFields() {
  var t = document.getElementById('typesel').value;
  var show = { simple: t!='MX' && t!='SRV' && t!='TXT', mx: t=='MX', srv: t=='SRV',
	       txt: t=='TXT', ptr: t=='A' || t=='AAAA' };
  for (var k in show) {
    var e = document.querySelectorAll('.rf_' + k);
    for (var i = 0; i < e.length; i++) {
      var tr = e[i].closest('tr');
      if (tr) { tr.style.display = show[k] ? '' : 'none'; }
    }
  }
  document.getElementById('data_hint').textContent = rec_hints[t] || '';
}
updateFields();
</script>
EOF2
	}

&ui_print_footer("zone.cgi?zone=" . &urlize($zone), $text{'zone_return'});
