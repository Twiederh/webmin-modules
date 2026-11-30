# log_parser.pl
# Funktionen zur Anzeige der Webmin-Aktionsprotokolle dieses Moduls

use strict;
use warnings;
no warnings 'redefine';
no warnings 'uninitialized';
do 'freeradius-lib.pl';
our (%text);

# parse_webmin_log(user, script, action, type, object, &params)
sub parse_webmin_log
{
my ($user, $script, $action, $type, $object, $p) = @_;
if ($type eq 'client') {
	return &text('log_'.$action.'_client',
		     "<tt>".&html_escape($object)."</tt>");
	}
if ($action eq 'sync' && $type eq 'push') {
	return &text('log_sync_push', $p->{'servers'});
	}
return $text{'log_'.$action.($type ? '_'.$type : '')} || undef;
}

1;
