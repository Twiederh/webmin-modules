# module-deploy – eigene Module verteilen

Legt zentral fest, welches der eigenen Webmin-Module auf welchem Server installiert sein soll,
und installiert, aktualisiert oder entfernt sie dort. Das Modul wird nur auf einem Server
gebraucht (z. B. dem, auf dem man ohnehin arbeitet).

## Funktionsweise

- **Katalog:** „Katalog aktualisieren“ lädt alle `.wbm.gz` aus dem neuesten GitHub-Release
  (Standard: `Twiederh/webmin-modules`) oder aus einem lokalen Verzeichnis und liest die Version
  aus der `module.info` jedes Archivs. Die Archive liegen danach im Konfigurationsverzeichnis des
  Moduls (`/etc/webmin/module-deploy/cache`); unveränderte Release-Dateien werden nicht erneut
  geladen.
- **Server:** dieser Server und alle Einträge im **Webmin-Server-Index** (Modul „Webmin
  Servers Index“), für die ein Login hinterlegt ist. Der Zugriff läuft über Webmin-RPC – derselbe
  Weg, den Webmins eigenes Cluster-Modul nutzt. Es wird kein SSH gebraucht.
- **Zuordnung:** eine Tabelle Module × Server mit Häkchen. Solange noch keine Zuordnung
  gespeichert ist, ist der aktuelle Stand der Server vorbelegt. Farben: grün aktuell, orange Update
  verfügbar, blau fehlt noch, rot installiert, aber nicht zugeordnet.
- **Änderungen:** „Speichern und Änderungen anzeigen“ fragt alle Server ab und listet die nötigen
  Installationen, Updates und Entfernungen zur Auswahl. Entfernen ist nie vorausgewählt und lässt
  sich in der Modulkonfiguration ganz abschalten; das Modul selbst wird auf dem lokalen Server nie
  entfernt.
- **Automatik:** täglich zur eingestellten Uhrzeit (Cron über das Webmin-Cron-Modul) Katalog laden,
  Server abfragen und zugeordnete Module aktualisieren, auf Wunsch fehlende auch installieren.
  Automatisch wird nie etwas entfernt. Protokoll unten auf der Startseite.

Installierte Module werden dem RPC-Login des Zielservers und den in der Modulkonfiguration
genannten Webmin-Benutzern (Standard: `root`) freigegeben. Die Modulkonfiguration auf den
Zielservern bleibt bei einem Update erhalten.

## Voraussetzungen auf den Zielservern

- Webmin ist erreichbar und im Webmin-Server-Index dieses Servers mit Benutzer und Passwort
  eingetragen (Typ egal, „Login über RPC“ bzw. Benutzer/Passwort gesetzt).
- Der Benutzer hat auf dem Zielserver Zugriff auf alle Module und darf RPC nutzen
  (**Webmin-Benutzer → Benutzer → Berechtigungen für alle Module → „Kann Webmin-RPC-Aufrufe
  durchführen“**, bei `root` Standard).

## Dateien

| Datei | Inhalt |
|---|---|
| `/etc/webmin/module-deploy/assign` | Zuordnung, eine Zeile `server-id modul` (Server-ID 0 = dieser Server) |
| `/etc/webmin/module-deploy/catalog`, `cache/` | Katalog und heruntergeladene Archive |
| `/etc/webmin/module-deploy/status/<id>` | zuletzt abgefragte Versionen je Server |
| `/etc/webmin/module-deploy/auto.log` | Protokoll der automatischen Läufe |
