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
my $e = &ca_save_template({ 'id' => $id, 'name' => $in{'name'}, 'days' => $in{'days'},
			    'ku' => join(",", @ku), 'eku' => join(",", @eku),
			    'ca' => $in{'ca'} ? 1 : 0, 'cn_as_san' => $in{'cn_as_san'} ? 1 : 0 });
&error(&html_escape($e)) if ($e);
&webmin_log("save", "template", $id);
&redirect("templates.cgi");
