# Webmin-Modul „FreeRADIUS-Server“

Verwaltung von FreeRADIUS 3.x (getestet mit 3.2.5) für WLAN-802.1X mit Anmeldung am
Samba-/Active-Directory und dynamischer VLAN-Zuweisung.

## Installation

Webmin → Webmin-Konfiguration → Webmin-Module → „Aus hochgeladener Datei“ → `freeradius.wbm.gz`.
Das Modul erscheint unter **Server → FreeRADIUS-Server**.

Voraussetzungen auf dem RADIUS-Server:

- `freeradius`, `freeradius-utils` (radclient)
- Domänenmitgliedschaft per winbind (`ntlm_auth`, `wbinfo`), z. B. `net ads join`
- auf allen Samba-Domänencontrollern `ntlm auth = mschapv2-and-ntlmv2-only` in `smb.conf`,
  sonst lehnt Samba jede PEAP-Anmeldung ab
- optional `eapoltest` für echte PEAP-Tests inkl. VLAN, `freeradius-ldap` für die LDAP-Gruppenabfrage

## Bereiche

| Bereich | Funktion |
|---|---|
| RADIUS-Clients | `clients.conf` bearbeiten (APs/Switches, Secret-Generator, Message-Authenticator gegen BlastRADIUS). Unbekannte Optionen und Unterblöcke bleiben erhalten. |
| VLAN-Regeln | Reihenfolge, AD-Gruppe oder Benutzer, optional nur für eine SSID, einen RADIUS-Client oder bestimmte Zeiten, Aktion „VLAN zuweisen“ oder „ablehnen“, Standardaktion. Erzeugt `policy.d/webmin_vlan` und trägt `webmin_vlan` in `inner-tunnel` → `post-auth` ein. |
| AD-Anbindung | Status von `wbinfo -t`, setzt die `ntlm_auth`-Zeile im mschap-Modul, nimmt `freerad` in `winbindd_priv` auf, Gruppenabfrage per winbind (Standard) oder LDAP (`ldap_ad`-Instanz); Verbindung und Bind-Konto werden beim Speichern geprüft. |
| EAP und Zertifikate | Standard-EAP-Typ (PEAP), minimale TLS-Version, Zertifikatsquelle: Let's Encrypt oder eigene Dateien; Anzeige von Inhaber, Namen, Ablaufdatum und Schlüssel-Prüfung. |
| Testanmeldung | MS-CHAPv2/PAP/CHAP per radclient, PEAP per eapol_test (zeigt das zugewiesene VLAN), direkter ntlm_auth-Test, VLAN-Vorschau für einen Benutzer. |
| Synchronisierung | Überträgt RADIUS-Clients und VLAN-Regeln per Webmin-RPC an weitere RADIUS-Server (z. B. die anderen DCs), automatisch nach jeder Änderung oder per Knopf; Statusvergleich aller Server. |
| Logdatei | Letzte Zeilen von `radius.log` mit Filter, Protokollierung von Anmeldungen ein/aus. |

Jede Änderung wird mit `freeradius -XC` geprüft. Ist die Konfiguration danach fehlerhaft,
werden alle geänderten Dateien automatisch zurückgesetzt und die Fehlermeldung angezeigt.
Anschließend wird FreeRADIUS (falls aktiv) neu gestartet – abschaltbar in der Modulkonfiguration.

## Vom Modul erzeugte Dateien (raddb)

- `policy.d/webmin_vlan` – Policies `webmin_vlan` (inner-tunnel/PEAP) und `webmin_vlan_reply`
  (optional für Anfragen ohne EAP im default-Server, z. B. MAC-Auth)
- `mods-available/webmin_exec` + `webmin-ad-groups.pl` – Gruppenabfrage per winbind
- `mods-available/ldap_ad` – nur bei LDAP-Gruppenabfrage

## Let's Encrypt

FreeRADIUS läuft als `freerad` und kann die nur für root lesbaren Schlüssel unter
`/etc/letsencrypt` bzw. `/etc/ssl/acme-cert` nicht lesen. Zur Auswahl stehen die
Zertifikate von certbot und – ab 1.6 – die des Webmin-Moduls
[acme-cert](../acme-cert/) (acme.sh; Schlüssel dort `key.pem`). Wählt man auf der Seite
„EAP und Zertifikate“ eines davon, dann

1. kopiert das Modul `fullchain.pem`, `privkey.pem` und `chain.pem` nach
   `certs/letsencrypt` (root:freerad, 0640),
2. legt `webmin-le-sync.sh` an, das nach jeder Erneuerung über einen Hook – bei certbot
   `/etc/letsencrypt/renewal-hooks/deploy/webmin-freeradius`, bei acme-cert
   `/etc/webmin/acme-cert/hooks.d/webmin-freeradius` – und täglich per
   `/etc/cron.daily/webmin-freeradius-cert` aufgerufen wird,
3. startet FreeRADIUS nach einer Erneuerung nur neu, wenn sich das Zertifikat geändert hat
   und `freeradius -XC` fehlerfrei ist – sonst bleibt das alte Zertifikat aktiv.

Das Zertifikat muss auf dem RADIUS-Server selbst liegen. Die Verzeichnisse (certbot, acme-cert)
lassen sich in der Modulkonfiguration ändern – erwartet wird je Zertifikat ein Unterordner mit
`fullchain.pem` und `privkey.pem` (certbot) bzw. `key.pem` (acme-cert).

Clients: im WLAN-Profil die System-CAs verwenden und als Domäne den Namen aus dem Zertifikat
eintragen.

## Mehrere RADIUS-Server (z. B. dc1, dc2, dc3)

1. Modul auf allen Servern installieren.
2. Auf jedem Server die anderen im Modul **Webmin-Server-Index** mit Benutzername und Passwort eintragen.
3. Auf jedem Server unter **Synchronisierung** die beiden anderen Server auswählen und
   „automatisch übertragen“ aktivieren.

Alle Server sollten dieselbe Modulversion haben: Regeln mit Zeit-, Client- oder Mehrfachgruppen-Bedingung
nehmen Versionen vor 1.8 nicht an.

Der Server, auf dem gespeichert wird, gibt den Stand vor (fehlende Einträge werden angelegt,
geänderte angepasst, überzählige gelöscht). Auf der Gegenstelle wird die Konfiguration mit
`freeradius -XC` geprüft; schlägt das fehl, bleibt dort der alte Stand erhalten und der Fehler wird
angezeigt. Nicht synchronisiert werden Loopback-Clients (`localhost`), AD-, EAP- und
Zertifikatseinstellungen – die bleiben je Server lokal.

## Hinweise

- Nach einem Update des Moduls die VLAN-Regeln einmal speichern, damit Policy und Hilfsskript neu
  erzeugt werden (die Startseite weist darauf hin).
- Computerkonten (`host/pc1.example.com`) werden als `PC1$` geprüft, z. B. über eine Gruppe mit Computern.
- Gruppennamen werden ohne Domäne angegeben (`WLAN-Mitarbeiter`), Groß-/Kleinschreibung egal,
  Umlaute werden unterstützt; verschachtelte Gruppen werden bei winbind immer berücksichtigt.
- Mehrere Gruppen in einer Regel mit Semikolon trennen (`WLAN-Mitarbeiter; Buchhaltung`), der Benutzer
  muss dann in allen sein.
- Zeitbedingungen gelten nach der Uhr des RADIUS-Servers und nur bei der Anmeldung; ein Zeitraum über
  Mitternacht gehört zu dem Tag, an dem er beginnt. Bestehende Verbindungen werden nicht getrennt.
- Antwortet winbind bzw. LDAP nicht und hängt die Entscheidung von einer Gruppenregel ab, wird abgelehnt
  („Abfrage der AD-Gruppen gescheitert“ im Log). Umstellbar unter VLAN-Regeln. Lokale Konten
  (users-Datei, MAC-Anmeldung) sind nicht betroffen.
- SSID-Regeln prüfen das Ende von `Called-Station-Id` (`AA-BB-CC-DD-EE-FF:SSID`), wie UniFi es sendet.
- Im UniFi-Netzwerk muss im RADIUS-Profil „VLAN Support“ (Wireless Networks) aktiviert sein.
- Die Regeln liegen in `/etc/webmin/freeradius/vlan_rules` und werden so beim Webmin-Backup gesichert.
