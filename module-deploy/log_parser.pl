# log_parser.pl
# Beschreibung der Aktionen im Webmin-Aktionsprotokoll
do 'module-deploy-lib.pl';

sub parse_webmin_log
{
my ($user, $script, $action, $type, $object, $p) = @_;
my $t = $text{"log_$action"};
return undef if (!$t);
return &text("log_$action", &html_escape($type), &html_escape($object),
	     &html_escape($p->{'version'}));
}
