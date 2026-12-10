#!/usr/bin/perl
# settings.cgi -- account, Webmin access, renewal, acme.sh
require './acme-cert-lib.pl';
our (%text, %config, %in);
&ReadParse();

&ui_print_header(undef, $text{'settings_title'}, "");
&ac_nav('settings');

print &ui_form_start("save_settings.cgi", "post");
print &ui_table_start($text{'settings_header'}, "width=100%", 2);
print &ui_table_row($text{'settings_email'},
	&ui_textbox("email", $config{'email'}, 40) . "<br><small>$text{'settings_email_desc'}</small>");
print &ui_table_row($text{'settings_bind'},
	&ui_radio("webmin_bind", ($config{'webmin_bind'} || 'all') eq 'local' ? 'local' : 'all',
		  [ [ 'all', $text{'settings_bind_all'} ], [ 'local', $text{'settings_bind_local'} ] ]) .
	"<br><small>$text{'settings_bind_desc'}</small>" .
	($config{'webmin_bind'} eq 'local' && !&ac_nginx_ready()
	 ? "<br>" . &ac_warn_html($text{'settings_bind_notready'}) : ""));
print &ui_table_row($text{'settings_cron'},
	&ui_yesno_radio("cron", $config{'cron'} ? 1 : 0) . " &nbsp; " . $text{'settings_cron_at'} . " " .
	&ui_select("cron_hour", $config{'cron_hour'} || 3, [ map { [ $_, sprintf("%02d", $_) ] } 0 .. 23 ]) .
	" " . $text{'settings_cron_h'} . "<br><small>$text{'settings_cron_desc'}</small>");
print &ui_table_row($text{'settings_version'},
	&ui_textbox("acme_version", $config{'acme_version'} || '3.1.1', 10) .
	"<br><small>$text{'settings_version_desc'}</small>");
print &ui_table_row($text{'settings_paths'},
	join("<br>", map { "$text{'settings_path_'.$_}: <tt>" . &html_escape($config{$_}) . "</tt>" }
		     ('acme_home', 'acme_config', 'acme_certs', 'deploy_dir', 'webroot', 'nginx_conf')) .
	"<br><small>$text{'settings_paths_desc'}</small>");
print &ui_table_end();
print &ui_form_end([ [ "save", $text{'settings_save'} ] ]);

print &ui_hr();
print &ui_buttons_start();
my $ver = &ac_acme_version(\%config);
print &ui_buttons_row("install.cgi",
	$ver ? &text('settings_reinstall', &html_escape($config{'acme_version'})) : $text{'index_install_acme'},
	$ver ? &text('settings_reinstall_desc', &html_escape($ver)) : $text{'settings_install_desc'},
	&ui_hidden("what", "acme"));
if (!&ac_nginx_bin()) {
	print &ui_buttons_row("install.cgi", $text{'settings_install_nginx'},
		$text{'settings_install_nginx_desc'}, &ui_hidden("what", "nginx"));
	}
print &ui_buttons_end();

&ui_print_footer("index.cgi", $text{'index_return'});
