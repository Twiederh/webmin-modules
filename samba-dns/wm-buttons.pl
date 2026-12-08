# wm-buttons.pl -- colored buttons for this module (same file in every module
# of the webmin-modules repository; keep the copies identical).
#
# Hooks into ui_print_header so every page gets a small style sheet and
# script. The script gives each button a color by what it does, judged by
# its label and name (German and English):
#   red    delete, remove, revoke, deny, stop          (danger)
#   yellow edit, settings, restart, password, disable  (warning)
#   green  save, create, add, new, issue, start, apply (success)
#   blue   download, test, show, sync, publish, ...    (primary)
# Stand-alone action links (a link that is the only content of a <p>) are
# drawn as buttons as well. Colors use translucent backgrounds, so they work
# with the light and the dark mode of the Authentic theme.

sub wm_button_style
{
return <<'WM_BUTTONS';
<style>
.wmc-btn { border: 1px solid !important; border-radius: 3px !important; }
a.wmc-btn { display: inline-block; padding: 5px 12px; margin: 2px 0;
	    text-decoration: none !important; line-height: 1.4; }
input.wmc-btn { padding: 5px 12px; margin: 2px 0; cursor: pointer; }
.wmc-btn:hover { filter: brightness(0.95); }
.wmc-btn i.fa { margin-right: 6px; }
.wmc-danger  { background: rgba(201,48,44,.08) !important;  border-color: #c9302c !important; color: #b02a26 !important; }
.wmc-warning { background: rgba(214,170,40,.12) !important; border-color: #c9a227 !important; color: #8f6f05 !important; }
.wmc-success { background: rgba(60,154,60,.09) !important;  border-color: #3c9a3c !important; color: #2b7d2b !important; }
.wmc-primary { background: rgba(58,103,181,.08) !important; border-color: #3a67b5 !important; color: #2c58a6 !important; }
</style>
<script type="text/javascript">
(function() {
	var rules = [
		[ 'warning', 'pencil',      /neu starten|restart|aufheben|unrevoke|deaktiv|disable|bearbeit|edit|einstellung|setting|konfig|config|passwort|password|kennwort setzen|ablauf|expiry|verschieb|move/i ],
		[ 'primary', 'globe',       /sperrliste|\bcrl\b|ver(\u00f6|oe)ffentlich|publish/i ],
		[ 'danger',  'trash',       /l(\u00f6|oe)sch|delete|entfern|remove|sperr|revoke|ablehn|deny|stopp|stop\b|seize|fsmo|herabstuf|demote/i ],
		[ 'success', 'check',       /speicher|save|erstell|create|anleg|hinzuf|\badd\b|neue?[rs]?\b|new|ausstell|issue|einsend|submit|anwend|apply|start|install|einricht|aktiv|enable|(\u00fc|ue)bernehm|import/i ],
		[ 'primary', 'arrow-right', /herunterlad|download|sicher|backup|test|pr(\u00fc|ue)f|check|anzeig|show|view|sync|abgleich|repli|ver(\u00f6|oe)ffentlich|publish|aktualis|refresh|erzeug|generat|vergleich|compare|jetzt|now|ausf(\u00fc|ue)hr|run|zur(\u00fc|ue)ck|back|kette|chain|datei|file|weiter|next/i ]
	];
	var icons = { 'trash': /stopp|stop\b/i, 'download': /herunterlad|download|sicher|backup|kette|chain|datei/i,
		      'refresh': /neu starten|restart|sync|abgleich|repli|aktualis|refresh/i,
		      'plus-circle': /neue?[rs]?\b|new|hinzuf|\badd\b|anleg|erstell|create/i,
		      'floppy-o': /speicher|save/i, 'play': /start|install|einricht/i,
		      'search': /anzeig|show|view|vergleich|compare/i, 'flask': /test|pr(\u00fc|ue)f/i };
	function kind(text) {
		for (var i = 0; i < rules.length; i++) {
			if (rules[i][2].test(text)) { return rules[i]; }
			}
		return null;
		}
	function icon(text, r) {
		if (r[0] == 'danger' && /stopp|stop\b/i.test(text)) { return 'stop'; }
		for (var k in icons) { if (icons[k].test(text)) { return k; } }
		return r[1];
		}
	function decorate(el, isLink) {
		if (el.getAttribute('data-wmc')) { return; }
		el.setAttribute('data-wmc', '1');
		var text = (el.value || el.textContent || '') + ' ' + (el.name || '');
		var r = kind(text) || (isLink ? [ 'primary', 'arrow-right' ] : null);
		if (!r) { return; }
		el.className += ' wmc-btn wmc-' + r[0];
		if (el.tagName != 'INPUT' && !el.querySelector('i.fa')) {
			var i = document.createElement('i');
			i.className = 'fa fa-fw fa-' + icon(text, r);
			el.insertBefore(i, el.firstChild);
			}
		}
	function run() {
		var b = document.querySelectorAll('input[type=submit], input[type=button], button');
		for (var i = 0; i < b.length; i++) { decorate(b[i], false); }
		var p = document.querySelectorAll('p > a[href]');
		for (var j = 0; j < p.length; j++) {
			var a = p[j], par = a.parentNode;
			if (par.textContent.replace(/\s+/g, '') === a.textContent.replace(/\s+/g, '') &&
			    a.textContent.replace(/\s+/g, '') !== '') {
				decorate(a, true);
				}
			}
		}
	if (document.readyState === 'loading') {
		document.addEventListener('DOMContentLoaded', run);
		}
	else {
		run();
		}
	/* themes may still rewrite buttons after the page is shown */
	setTimeout(run, 300);
	setTimeout(run, 1200);
})();
</script>
WM_BUTTONS
}

# Print the style sheet after every page header. Newer Webmin versions run
# a module's CGIs in a package named after the module (e.g. samba_dns), so
# the header functions are wrapped there as well as in main.
{
no warnings 'redefine';
my %pkgs = ('main' => 1);
my $mod = $main::module_name || (defined(&main::get_module_name) ? &main::get_module_name() : '');
if ($mod) {
	(my $p = $mod) =~ s/[^A-Za-z0-9_]/_/g;
	$pkgs{$p} = 1;
	}
for (my $i = 0; my $c = caller($i); $i++) {
	$pkgs{$c} = 1;
	}
foreach my $pkg (sort keys %pkgs) {
	foreach my $f ('ui_print_header', 'ui_print_unbuffered_header') {
		my $orig = defined(&{"${pkg}::$f"}) ? \&{"${pkg}::$f"} : undef;
		next if (!$orig || $main::wm_buttons_wrapped{$orig});
		my $w = sub {
			my @r = $orig->(@_);
			# once per page, even if several modules' libraries are loaded
			print &wm_button_style() if (!$main::wm_buttons_done++);
			return @r;
			};
		$main::wm_buttons_wrapped{$w} = 1;
		*{"${pkg}::$f"} = $w;
		}
	}
}

1;
