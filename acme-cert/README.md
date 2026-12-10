# acme-cert – Let's-Encrypt-Zertifikate mit acme.sh

Stellt Zertifikate von Let's Encrypt mit einem **systemweit installierten acme.sh** aus,
erneuert sie automatisch, setzt sie als Zertifikat von Webmin ein und richtet auf Wunsch
**nginx** so ein, dass Webmin über **Port 443** erreichbar ist. Ersetzt certbot samt
pipx-Plugins (z. B. `certbot-dns-kasserver`).

## Was man angeben muss

Je Zertifikat:

- **Namen (FQDN)**, einer je Zeile; Platzhalter `*.example.com` nur mit DNS-Prüfung.
- **Prüfung**: HTTP oder DNS.
  - HTTP über **nginx** (Standard; das Modul legt dafür einen Port-80-Block an), über
    **acme.sh selbst** (`--standalone`, braucht `socat` und einen freien Port 80) oder über einen
    vorhandenen Webserver (**Webroot**).
  - DNS über die API des Anbieters: All-Inkl (`dns_kas`), Cloudflare, INWX, netcup, IONOS,
    Hetzner, deSEC, DuckDNS, OVH, Route 53, PowerDNS, RFC 2136 – oder jeder andere
    [acme.sh-DNS-Hook](https://github.com/acmesh-official/acme.sh/wiki/dnsapi) mit eigenen
    `VARIABLE=Wert`-Zeilen.
- **Zugangsdaten** des DNS-Anbieters (bei All-Inkl: KAS-Login und KAS-Passwort).
- Optional: **Für Webmin verwenden**, **Webmin über nginx auf Port 443**, Schlüsseltyp
  (Standard ECDSA P-256), Test-CA, zusätzlicher Befehl nach jeder Erneuerung.

Der Rest läuft automatisch: Beim Ausstellen installiert das Modul fehlende Pakete (`nginx`,
`curl`, `socat`) und acme.sh, stellt aus, kopiert die Dateien, richtet nginx und Webmin ein und
startet Webmin neu.

## Aufbau

| Was | Wo |
|---|---|
| acme.sh (Programm) | `/usr/local/share/acme.sh` |
| acme.sh-Konto und -Konfiguration | `/etc/acme.sh` |
| Zertifikate von acme.sh | `/etc/acme.sh/certs` |
| Installierte Dateien je Zertifikat | `/etc/ssl/acme-cert/<id>/key.pem`, `cert.pem`, `chain.pem`, `fullchain.pem` |
| Zertifikate und Zugangsdaten des Moduls | `/etc/webmin/acme-cert/certs/<id>.conf` / `<id>.cred` (0600) |
| nginx-Datei des Moduls | Debian/Ubuntu `/etc/nginx/sites-available/webmin-acme-cert.conf` (+ Link in `sites-enabled`), RHEL `/etc/nginx/conf.d/webmin-acme-cert.conf` |
| Webroot für HTTP-Prüfungen | `/var/lib/acme-cert/webroot` |
| Erneuerung | `/etc/cron.d/acme-cert` → `renew.pl`, Protokoll `/etc/webmin/acme-cert/renew.log` |

- acme.sh wird von GitHub (Release, Standard 3.1.1) geladen und mit `--nocron --no-profile`
  installiert; das passiert auch automatisch beim Installieren/Aktualisieren des Moduls
  (`postinstall.pl`, also auch über `module-deploy`).
- Erneuert wird nicht mit `acme.sh --cron`, sondern je Zertifikat mit dessen eigenen
  Zugangsdaten (`renew.pl`). So können zwei Zertifikate denselben DNS-Anbieter mit
  verschiedenen Konten nutzen.
- Nach jedem neuen Zertifikat ruft acme.sh `deploy.pl` auf: nginx neu laden, eigener Befehl,
  Webmin neu starten (wenn es das Zertifikat nutzt).

## Samba

Ist Samba installiert, gibt es je Zertifikat die Option **„Für Samba verwenden“**. Das Modul trägt
dann `tls certfile` (fullchain) und `tls keyfile` im Abschnitt `[global]` der `smb.conf` ein, prüft
das Ergebnis mit `testparm` (sonst bleibt die alte Datei) und startet Samba neu – auf einem
Domänencontroller `samba-ad-dc`, sonst `smbd`. Nach jeder Erneuerung startet Samba ebenfalls neu,
denn es liest das Zertifikat nur beim Start (LDAPS). Die vorherigen Pfade werden gemerkt und beim
Abwählen wiederhergestellt; vor jeder Änderung liegt eine Sicherung als `smb.conf.acme-cert.bak`
bereit. Nur ein Zertifikat kann Sambas sein.

## FreeRADIUS und andere Module

Nach jeder Erneuerung ruft das Modul alle ausführbaren Dateien in
`/etc/webmin/acme-cert/hooks.d/` auf (Umgebung `ACME_CERT_ID`, `ACME_CERT_DIR`). Das Modul
[freeradius](../freeradius/) ab 1.6 legt dort seinen Hook ab, wenn man unter „EAP und
Zertifikate“ ein Zertifikat von acme-cert wählt: FreeRADIUS bekommt dann eine lesbare Kopie und
wird nur bei Änderung neu gestartet.

## Zugangsprofile und zentrale Verteilung

DNS-Anbieter und Zugangsdaten stehen in **Zugangsprofilen** (z. B. „All-Inkl“). Ein Profil wird
einmal angelegt und im Zertifikat nur noch ausgewählt; ändert man es, gilt das bei der nächsten
Erneuerung für alle Zertifikate, die es nutzen. Eigene Zugangsdaten je Zertifikat gehen weiterhin,
und „Zugangsdaten als Profil übernehmen“ macht daraus ein Profil.

Auf dem zentralen Webmin-Server (z. B. dem mit `module-deploy`) wählt man unter
**Zugangsprofile → Verteilen** Server aus dem Webmin-Server-Index aus. Alle dort angelegten Profile
gehen dann per Webmin-RPC an diese Server (dort muss acme-cert ab 1.1 installiert sein), auch
automatisch nach jeder Änderung. Auf den Zielservern erscheinen sie als „verteilt von …“; ein dort
gelöschtes oder nicht mehr gesendetes Profil wird entfernt, solange kein Zertifikat es nutzt.
Ändert man ein verteiltes Profil auf dem Zielserver, wird es zu dessen eigenem Profil und nicht
mehr überschrieben. Gespeichert werden Profile unter `/etc/webmin/acme-cert/profiles/` (0600).

## Webmin und nginx

- **Für Webmin verwenden** setzt in `miniserv.conf` `keyfile`, `certfile` und `extracas` auf die
  Dateien des Zertifikats; die vorherigen Werte merkt sich das Modul und stellt sie beim Löschen
  wieder her.
- **Webmin über nginx auf Port 443** schreibt eine eigene nginx-Datei: Port 80 leitet auf HTTPS
  um (und beantwortet HTTP-Prüfungen), Port 443 leitet an `https://127.0.0.1:10000` weiter
  (mit WebSocket für das Terminal, `Host $host:$server_port`, damit Webmins Umleitungen auf
  443 zeigen). Die Namen kommen zusätzlich in Webmins vertrauenswürdige Referer. Bestehende
  nginx-Dateien ändert das Modul nicht von selbst. Steht ein Name auch in einer anderen
  aktiven nginx-Seite, hat diese Vorrang; die Übersicht warnt dann und bietet **Alte
  nginx-Seite deaktivieren** an (Sicherung unter `/etc/webmin/acme-cert/backup/`, bei einem Link
  bleibt die Datei in `sites-available`). Besteht die nginx-Konfiguration `nginx -t` nicht mehr
  (nginx würde nach einem Neustart nicht starten), zeigt die Übersicht das rot an. Jede Änderung wird mit `nginx -t` geprüft und sonst zurückgenommen.
- Unter **Einstellungen** lässt sich Webmin auf `127.0.0.1` beschränken (nur noch über nginx
  erreichbar). Das greift erst, wenn nginx läuft und ein Zertifikat mit nginx ausgestellt ist;
  fällt das weg, gibt das Modul den Port wieder frei.

## certbot ablösen

Die Seite **certbot ablösen** zeigt die Zertifikate unter `/etc/letsencrypt`, ob ein
ausgestelltes Zertifikat des Moduls ihre Namen abdeckt und welche Konfigurationsdateien
(nginx, Apache, Webmin, Postfix, Dovecot, FreeRADIUS, Samba, …) sie noch verwenden. Fehlt ein
Zertifikat, legt **Zertifikat dafür anlegen** es mit denselben Namen an. **Verweise umstellen**
schreibt danach nginx-Seiten auf die Dateien unter `/etc/ssl/acme-cert/<id>/` um (Sicherung in
`/etc/webmin/acme-cert/backup/`, Prüfung mit `nginx -t`, sonst bleibt alles beim Alten) und gibt
Webmin und Samba das Zertifikat über ihre Optionen; andere Dateien listet es zum Umstellen von Hand.
Nach jeder Erneuerung lädt das Modul nginx neu, sobald eine nginx-Datei das Zertifikat verwendet –
auch für eigene Seiten wie einen Jellyfin-Proxy. Einzelne
Zertifikate lassen sich mit `certbot delete` löschen – aber erst, wenn keine aktive Datei sie mehr
verwendet (Sicherungskopien wie `*.save` und nicht aktivierte nginx-Seiten zählen nicht). **certbot entfernen** schaltet die
Timer ab, nimmt certbot-Zeilen aus der crontab von root (mit Sicherung) und deinstalliert
certbot samt Plugins – aus pipx und als Paket der Distribution (apt bzw. dnf/yum). `/etc/letsencrypt`
bleibt erhalten. Ist von certbot nichts mehr übrig, verschwindet der Reiter.

## Voraussetzungen

Linux mit Webmin, `openssl`, `tar`, `curl` oder `wget`, für nginx/socat eine von Webmins
Paketverwaltung unterstützte Distribution (APT, YUM/DNF). Root-Rechte hat Webmin ohnehin.
