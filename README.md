# Webmin-Module für Samba AD, FreeRADIUS, UniFi und eine eigene CA

Sammlung von Webmin-Modulen zur Verwaltung einer Samba-Active-Directory-Umgebung
mit FreeRADIUS und UniFi Dream Machine. Oberfläche auf Deutsch und Englisch.

| Modul | Version | Funktion |
|---|---|---|
| [`acme-cert`](acme-cert/) | 1.7 | Let's-Encrypt-Zertifikate mit systemweitem acme.sh (HTTP- oder DNS-Prüfung, z. B. All-Inkl, Cloudflare, INWX): ausstellen, automatisch erneuern, als Webmin-Zertifikat setzen und nginx als Proxy für Webmin auf Port 443 einrichten. Auch für Samba (LDAPS). DNS-Zugangsdaten als Profile, zentral an andere Webmin-Server verteilbar. Löst certbot ab und stellt dessen Verweise (nginx, Webmin, Samba) um. Details in der [README](acme-cert/README.md). |
| [`ca-server`](ca-server/) | 1.4 | Zertifizierungsstelle im Stil von Microsoft: selbstsigniertes CA-Zertifikat, Zertifikate aus CSRs, Vorlagen, Sperren und CRL, Download als Base64/DER mit oder ohne Kette, SCEP mit Einmalkennwörtern, automatische Registrierung für Domänenmitglieder (CEP/CES mit Kerberos). Details in der [README](ca-server/README.md). |
| [`freeradius`](freeradius/) | 1.8 | FreeRADIUS 3.x für WLAN-802.1X: RADIUS-Clients, VLAN-Zuweisung nach AD-Gruppe/Benutzer/SSID, auch zeitabhängig und je RADIUS-Client, AD-Anbindung, EAP-Zertifikate (inkl. Let's Encrypt), Testanmeldung, Synchronisierung mehrerer Server. Details in der [README](freeradius/README.md). |
| [`samba-dns`](samba-dns/) | 1.13 | DNS-Zonen und -Einträge eines Samba-DCs verwalten wie im DNS-Manager: Forward- und Reverse-Lookup-Zonen (auch IPv6), Einträge mit TTL anlegen, ändern und umbenennen, PTR-Einträge mitpflegen, Konflikteinträge erkennen, Alterung je Zone einstellen und veraltete Einträge aufräumen. Läuft auch auf einem Mitgliedsserver wie RSAT, mit Anmeldung an der Domäne im Modul. |
| [`samba-repl`](samba-repl/) | 1.4 | Replikationsstatus aller Domänencontroller überwachen (findet sie selbst in Active Directory, wie `repadmin /replsummary`), Replikation und KCC anstoßen. |
| [`samba-sites`](samba-sites/) | 1.6 | Standorte, Subnetze (IPv4 und IPv6) und Standortverknüpfungen („Sites & Services“) anlegen, ändern, umbenennen und löschen, Server zwischen Standorten verschieben. Zeitplan je Verknüpfung (gesperrt, solange die Samba-Version damit den KCC zum Absturz bringt). |
| [`samba-users`](samba-users/) | 1.12 | Benutzer, Gruppen, Computer und Organisationseinheiten wie in „Active Directory-Benutzer und -Computer“: anlegen, bearbeiten, umbenennen, verschieben, deaktivieren, entsperren, Passwort, Kontooptionen und Ablaufdatum setzen, Gruppenbereich und Mitglieder ändern, Computerkonten zurücksetzen, Benutzerfoto (`photo`, `thumbnailPhoto`) hochladen oder von Gravatar übernehmen. Passwortrichtlinien der Domäne und abgestufte Richtlinien (PSO) für Gruppen und Benutzer. Domänencontroller anzeigen, verwaiste DCs erkennen und entfernen (inkl. Übernahme der FSMO-Rollen). Läuft auch auf einem Mitgliedsserver wie RSAT, mit Anmeldung an der Domäne im Modul. |
| [`module-deploy`](module-deploy/) | 1.2 | Eigene Module zentral verteilen: festlegen, welches Modul auf welchem Server (aus dem Webmin-Server-Index) installiert ist, per Webmin-RPC installieren, aktualisieren und entfernen, optional täglich automatisch aktualisieren. Details in der [README](module-deploy/README.md). |
| [`pocketid-saml`](pocketid-saml/) | 1.1 | SAML-2.0-Identitätsanbieter vor Pocket ID (OIDC): legt den OIDC-Client in Pocket ID an und stellt eine `FederationMetadata.xml` nach AD-FS-Vorbild bereit, z. B. für Cisco CUCM. Details in der [README](pocketid-saml/README.md). |
| [`udm-ad-dns`](udm-ad-dns/) | 1.7 | Statische DNS-Einträge der UniFi Dream Machine mit der AD-DNS-Zone abgleichen, manuell oder automatisch. |

### Auf einem Mitgliedsserver (wie RSAT)

`samba-users` und `samba-dns` laufen auch auf einem Samba-Mitgliedsserver. Ohne lokale
`sam.ldb` arbeiten sie automatisch über das Netzwerk mit einem Domänencontroller, den
`net ads info` findet (oder der in den Einstellungen steht). Beim ersten Aufruf meldet man sich im
Modul mit einem Domänenkonto an; Webmin holt damit per `kinit` ein Kerberos-Ticket für diesen
Webmin-Benutzer (gilt für beide Module, das Passwort wird nicht gespeichert) und meldet sich mit
„Abmelden“ wieder ab. Alternativ: festes Konto mit gespeichertem Passwort oder das Ticket von root.

Voraussetzungen auf dem Mitgliedsserver: `samba-tool`, die ldb-Werkzeuge (`ldbsearch`,
`ldbmodify`), `kinit`/`klist` und `net`. Fehlende Programme installieren die Module beim
Installieren oder Aktualisieren selbst über Webmins Modul „Software-Pakete“ nach (APT oder
YUM/DNF). Fehlt danach noch etwas, zeigen Übersicht und Anmeldeseite einen Button
„Jetzt installieren“. Pakete: Debian/Ubuntu `python3-samba`, `ldb-tools`, `samba-dsdb-modules`, `krb5-user`,
`samba-common-bin`; RHEL/Fedora `samba-tools`, `ldb-tools`, `samba-dc-libs`, `krb5-workstation`,
`samba-common-tools`. `samba-dsdb-modules` enthält Sambas LDAP-Backend für ldb (`ildap.so`);
ohne es melden sich `samba-tool user …` und `ldbsearch` am DC nur anonym an
(„Operation unavailable without authentication“).

## Installation

Fertige Archive gibt es unter [Releases](../../releases). In Webmin:
**Webmin → Webmin-Konfiguration → Webmin-Module → Aus hochgeladener Datei** → `<modul>.wbm.gz`.

### Installieren und aktualisieren per URL

Die jeweils neueste Version jedes Moduls liegt immer unter derselben Adresse:

```
https://github.com/Twiederh/webmin-modules/releases/latest/download/<modul>.wbm.gz
```

In Webmin unter **Webmin-Module → Modul installieren → Aus HTTP- oder FTP-URL** diese Adresse
eintragen. Für ein Update genauso vorgehen: Webmin überschreibt das Modul, die Modulkonfiguration
(Zugangsdaten usw.) bleibt erhalten.

Oder auf der Konsole des Webmin-Servers (Pfad bei RHEL: `/usr/libexec/webmin`):

```sh
for m in samba-dns samba-users; do
  curl -fsSLo /tmp/$m.wbm.gz https://github.com/Twiederh/webmin-modules/releases/latest/download/$m.wbm.gz
  /usr/share/webmin/install-module.pl /tmp/$m.wbm.gz
done
```

### Neue Version veröffentlichen

Version in `<modul>/module.info` erhöhen, committen und ein Tag pushen,
z. B. `git tag v2026.12.1 && git push --tags`. GitHub Actions baut dann alle Module und
legt ein Release mit den `.wbm.gz`-Dateien an.

### Selbst bauen

```sh
./build.sh            # alle Module nach dist/
./build.sh samba-dns  # nur ein Modul
```

## Voraussetzungen

- Webmin auf einem Linux-Server (Debian/Ubuntu oder RHEL-basiert)
- Für die Samba-Module: Samba als AD-DC bzw. Zugriff auf `samba-tool` / `ldb-tools`
- Für `freeradius`: siehe [freeradius/README.md](freeradius/README.md)
- Für `udm-ad-dns`: Zugang zur UniFi-Network-API (Benutzer/Passwort oder API-Key)
- Für `module-deploy`: Zielserver im Webmin-Server-Index mit Login (Webmin-RPC)
- Für `pocketid-saml`: Pocket ID mit API-Schlüssel, Pakete `xmlsec1` und `openssl`, systemd

Zugangsdaten werden ausschließlich in der Webmin-Modulkonfiguration auf dem Server gespeichert.

## Gemeinsame Bestandteile

`wm-buttons.pl` liegt in jedem Modul (identische Kopien) und färbt Buttons nach ihrer Funktion:
Löschen/Entfernen/Sperren rot, Bearbeiten/Einstellungen/Neustart gelb, Speichern/Anlegen/Ausstellen
grün, Anzeigen/Herunterladen/Testen blau. Einzeln stehende Aktions-Links werden als Buttons
dargestellt. Eingebunden wird es in der `*-lib.pl` direkt nach `&init_config();` mit
`require './wm-buttons.pl';`.

## Lizenz

BSD-3-Clause, siehe [LICENSE](LICENSE).
