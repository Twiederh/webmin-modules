#!/usr/bin/perl
# Show and replace the pictures of a user (photo and thumbnailPhoto)
require './samba-users-lib.pl';
&ReadParse();
my $user = $in{'user'};
&error($text{'noUser'}) if ($user eq '');

my ($rv, $out) = &show_user($user);
&error("<pre>" . &html_escape($out) . "</pre>") if ($rv);
my ($dn, $attrs) = &parse_ldif($out);

&ui_print_header(&html_escape($user), $text{'photo_title'}, "");

print "<h3>", $text{'photo_current'}, "</h3>\n";
print "<table cellpadding=6>\n";
print "<tr><th align=left>", $text{'photo_attr'}, "</th><th align=left>", $text{'photo_picture'},
      "</th><th align=left>", $text{'photo_size'}, "</th><th></th></tr>\n";
foreach my $attr (@USER_PHOTO_ATTRS) {
	my $data = &ldif_val($attrs, $attr);
	my $count = scalar(@{$attrs->{$attr} || []});
	print "<tr><td><tt>", $attr, "</tt></td><td>", &photo_html($data, 160);
	print "<br>", &text('photo_more', $count) if ($count > 1);
	print "</td><td>", ($data ne '' ? &photo_kb(length($data)) : ''), "</td><td>";
	if ($data ne '') {
		print "<form action=delete_photo.cgi method=post>\n";
		print "<input type=hidden name=user value='", &html_escape($user), "'>\n";
		print "<input type=hidden name=attr value='", $attr, "'>\n";
		print "<input type=submit value='", &text('photo_delete', $attr), "'>\n";
		print "</form>";
		}
	print "</td></tr>\n";
	}
print "</table>\n";

print "<h3>", $text{'photo_new'}, "</h3>\n";
print "<p><i>", $text{'photo_hint'}, "</i></p>\n";
print "<noscript><p><b>", $text{'photo_noscript'}, "</b></p></noscript>\n";
print "<form action=save_user_photo.cgi method=post id=wmp_form>\n";
print "<input type=hidden name=user value='", &html_escape($user), "'>\n";
foreach my $attr (@USER_PHOTO_ATTRS) {
	print "<input type=hidden name='data_$attr' id='wmp_$attr' class=wmp_data data-pixels='",
	      $USER_PHOTO_PIXELS{$attr}, "' data-max='", $USER_PHOTO_MAX{$attr}, "' value=''>\n";
	}
print "<table cellpadding=6>\n";
# The file input has no name: only the scaled pictures are submitted
print "<tr><td>", $text{'photo_file'}, "</td><td>",
      "<input type=file id=wmp_file accept='image/jpeg,image/png'>",
      "<div id=wmp_error style='display:none'><b>", $text{'photo_err_load'}, "</b></div></td></tr>\n";
# Gravatar is asked by the browser, and only after a click, because this hands
# a hash of the mail address to an external service
my $mail = &ldif_val($attrs, 'mail');
print "<tr><td>", $text{'photo_gravatar'}, "</td><td>";
if ($mail ne '') {
	# the name gives the button its color, see wm-buttons.pl
	print "<input type=button id=wmp_gravatar name=gravatar_download data-hash='",
	      &gravatar_hash($mail), "' value='", $text{'photo_gravatar_load'}, "'> ",
	      &text('photo_gravatar_hint', "<tt>" . &html_escape($mail) . "</tt>"),
	      "<div id=wmp_gravatar_none style='display:none'><b>", $text{'photo_gravatar_none'},
	      "</b></div><div id=wmp_gravatar_error style='display:none'><b>",
	      $text{'photo_gravatar_error'}, "</b></div>";
	}
else {
	print "<i>", $text{'photo_gravatar_nomail'}, "</i>";
	}
print "</td></tr>\n";
print "<tr><td>", $text{'photo_preview'}, "</td><td id=wmp_preview></td></tr>\n";
print "<tr><td>", $text{'photo_set'}, "</td><td>\n";
foreach my $attr (@USER_PHOTO_ATTRS) {
	print "<label><input type=checkbox name='set_$attr' value=1 checked> <tt>$attr</tt> ",
	      &text('photo_pixels', $USER_PHOTO_PIXELS{$attr}), "</label><br>\n";
	}
print "</td></tr></table>\n";
print "<input type=submit id=wmp_save value='", $text{'photo_save'}, "' disabled>\n";
print "</form>\n";

print <<'EOJS';
<script type="text/javascript">
(function() {
	var file = document.getElementById('wmp_file');
	var save = document.getElementById('wmp_save');
	var preview = document.getElementById('wmp_preview');
	var gravatar = document.getElementById('wmp_gravatar');
	var errors = {};
	[ 'wmp_error', 'wmp_gravatar_none', 'wmp_gravatar_error' ].forEach(function(id) {
		errors[id] = document.getElementById(id);
		});
	var fields = document.querySelectorAll('#wmp_form input.wmp_data');
	var run = 0;

	function canvas(size) {
		var c = document.createElement('canvas');
		c.width = c.height = size;
		var g = c.getContext('2d');
		g.fillStyle = '#ffffff';	/* JPEG has no transparency */
		g.fillRect(0, 0, size, size);
		g.imageSmoothingEnabled = true;
		g.imageSmoothingQuality = 'high';
		return c;
		}
	/* Square from the center, halved step by step so small pictures stay clean */
	function scale(img, target) {
		var w = img.naturalWidth, h = img.naturalHeight, side = Math.min(w, h);
		var size = Math.min(target, side);
		var cur = Math.min(side, size * 2);
		while (cur * 2 <= side && cur * 2 <= 2048) { cur *= 2; }
		var c = canvas(cur);
		c.getContext('2d').drawImage(img, (w - side) / 2, (h - side) / 2, side, side, 0, 0, cur, cur);
		while (cur > size) {
			var next = Math.max(size, Math.floor(cur / 2));
			var n = canvas(next);
			n.getContext('2d').drawImage(c, 0, 0, cur, cur, 0, 0, next, next);
			c = n;
			cur = next;
			}
		return c;
		}
	function jpeg(c, max) {
		for (var q = 0.9; q > 0.3; q -= 0.1) {
			var b64 = c.toDataURL('image/jpeg', q).replace(/^data:image\/jpeg;base64,/, '');
			if (b64.length * 3 / 4 <= max) { return b64; }
			}
		return '';
		}
	function reset() {
		save.disabled = true;
		for (var id in errors) { if (errors[id]) { errors[id].style.display = 'none'; } }
		preview.innerHTML = '';
		for (var i = 0; i < fields.length; i++) { fields[i].value = ''; }
		}
	function fail(id) {
		reset();
		errors[id].style.display = '';
		}
	/* Fill the form from a picture; "mine" tells whether it is still wanted */
	function load(blob, mine) {
		var url = URL.createObjectURL(blob);
		var img = new Image();
		img.onerror = function() {
			URL.revokeObjectURL(url);
			if (mine == run) { fail('wmp_error'); }
			};
		img.onload = function() {
			URL.revokeObjectURL(url);
			if (mine != run) { return; }
			if (!img.naturalWidth || !img.naturalHeight) { fail('wmp_error'); return; }
			for (var i = 0; i < fields.length; i++) {
				var px = parseInt(fields[i].getAttribute('data-pixels'), 10);
				var b64 = jpeg(scale(img, px), parseInt(fields[i].getAttribute('data-max'), 10));
				if (!b64) { fail('wmp_error'); return; }
				fields[i].value = b64;
				var p = new Image();
				p.src = 'data:image/jpeg;base64,' + b64;
				p.style.cssText = 'max-width:160px;max-height:160px;margin-right:12px;vertical-align:bottom';
				preview.appendChild(p);
				}
			save.disabled = false;
			};
		img.src = url;
		}
	file.addEventListener('change', function() {
		var mine = ++run;	/* ignore a slow picture if another was chosen since */
		reset();
		if (file.files.length) { load(file.files[0], mine); }
		});
	if (gravatar) {
		gravatar.addEventListener('click', function() {
			var mine = ++run;
			reset();
			file.value = '';
			/* d=404: no placeholder picture for unknown addresses */
			fetch('https://gravatar.com/avatar/' + gravatar.getAttribute('data-hash') + '?s=648&d=404',
			      { credentials: 'omit', referrerPolicy: 'no-referrer' }).then(function(r) {
				if (r.status == 404) { return null; }
				if (!r.ok) { throw new Error('HTTP ' + r.status); }
				return r.blob();
				}).then(function(blob) {
				if (mine != run) { return; }
				if (blob) { load(blob, mine); }
				else { fail('wmp_gravatar_none'); }
				}).catch(function() {
				if (mine == run) { fail('wmp_gravatar_error'); }
				});
			});
		}
	/* A reload may keep the chosen file without a change event */
	file.value = '';
})();
</script>
EOJS

&ui_print_footer("user_view.cgi?user=" . &urlize($user), $text{'user_return'});
