# Webmin-Module für Samba AD, FreeRADIUS und UniFi

Sammlung von Webmin-Modulen zur Verwaltung einer Samba-Active-Directory-Umgebung
mit FreeRADIUS und UniFi Dream Machine. Oberfläche auf Deutsch und Englisch.

| Modul | Version | Funktion |
|---|---|---|
| [`freeradius`](freeradius/) | 1.3 | FreeRADIUS 3.x für WLAN-802.1X: RADIUS-Clients, VLAN-Zuweisung nach AD-Gruppe/Benutzer/SSID, AD-Anbindung, EAP-Zertifikate (inkl. Let's Encrypt), Testanmeldung, Synchronisierung mehrerer Server. Details in der [README](freeradius/README.md). |
| [`samba-dns`](samba-dns/) | 1.2 | DNS-Zonen und -Einträge eines Samba-DCs per `samba-tool dns` verwalten. |
| [`samba-repl`](samba-repl/) | 1.1 | Replikationsstatus der Domänencontroller überwachen, Replikation und KCC anstoßen. |
| [`samba-sites`](samba-sites/) | 1.1 | Standorte, Subnetze und Standortverknüpfungen („Sites & Services“), Server zwischen Standorten verschieben. |
| [`samba-users`](samba-users/) | 1.1 | Benutzer, Gruppen und Computer: anlegen, bearbeiten, sperren, Passwort und Ablaufdatum setzen. |
| [`udm-ad-dns`](udm-ad-dns/) | 1.1 | Statische DNS-Einträge der UniFi Dream Machine mit der AD-DNS-Zone abgleichen, manuell oder automatisch. |

## Installation

Fertige Archive gibt es unter [Releases](../../releases). In Webmin:
**Webmin → Webmin-Konfiguration → Webmin-Module → Aus hochgeladener Datei** → `<modul>.wbm.gz`.

Selbst bauen:

```sh
./build.sh            # alle Module nach dist/
./build.sh samba-dns  # nur ein Modul
```

## Voraussetzungen

- Webmin auf einem Linux-Server (Debian/Ubuntu oder RHEL-basiert)
- Für die Samba-Module: Samba als AD-DC bzw. Zugriff auf `samba-tool` / `ldb-tools`
- Für `freeradius`: siehe [freeradius/README.md](freeradius/README.md)
- Für `udm-ad-dns`: Zugang zur UniFi-Network-API (Benutzer/Passwort oder API-Key)

Zugangsdaten werden ausschließlich in der Webmin-Modulkonfiguration auf dem Server gespeichert.

## Lizenz

BSD-3-Clause, siehe [LICENSE](LICENSE).
