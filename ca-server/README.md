# Webmin-Modul „Zertifizierungsstelle (SCEP, Autoenrollment)“

Eigenständige Stammzertifizierungsstelle mit selbstsigniertem CA-Zertifikat, aufgebaut wie die
Zertifikatdienste von Microsoft (Konsole `certsrv.msc` und Webregistrierung `/certsrv`), mit
SCEP-Registrierung für Router, Telefone und MDM-Geräte (wie NDES) und automatischer Registrierung
für Computer und Benutzer einer Active-Directory-Domäne (wie Autoenrollment über CEP/CES).

## Funktionen

| Bereich | Funktion |
|---|---|
| Ausgestellte / Gesperrte Zertifikate | Listen mit Anforderungs-ID, Vorlage, Seriennummer, Gültigkeit; Suche |
| Ausstehende / Fehlgeschlagene Anforderungen | Ausstellen oder Ablehnen; Vorlage und alternative Namen (SAN) vor dem Ausstellen anpassen |
| Zertifikat anfordern | CSR (PKCS #10) einfügen oder hochladen (Base64/PEM oder DER), sofort ausstellen oder als ausstehend speichern |
| Herunterladen | Zertifikat als **Base64** oder **DER**, Zertifikatkette als PKCS #7 (`.p7b`, Base64 oder DER) oder als PEM-Datei mit CA-Zertifikat |
| Sperren | Mit Sperrgrund wie bei Microsoft; „Zertifikat halten“ lässt sich wieder aufheben. Die Sperrliste (CRL) wird sofort neu veröffentlicht und automatisch erneuert. |
| Zertifikatvorlagen | Webserver, Computer, Benutzer, IPSec (Router/VPN), Untergeordnete CA; eigene Vorlagen mit Gültigkeit, Schlüsselverwendung und erweiterter Schlüsselverwendung |
| CA-Zertifikat | Download (Base64/DER/PKCS #7), Fingerabdrücke, Sicherung von Schlüssel und Zertifikat als kennwortgeschützte PKCS #12-Datei |
| SCEP | Eigener HTTP-Dienst (systemd), Einmalkennwörter wie bei NDES, optional festes Challenge-Kennwort, Anforderungen ohne Kennwort ablehnen oder als ausstehend speichern (das Gerät fragt nach), Verlängerung mit noch gültigem Zertifikat ohne Kennwort, Zugriffsprotokoll |
| Automatische Registrierung | HTTPS-Dienst nach MS-XCEP und MS-WSTEP (CEP/CES) mit Kerberos-Anmeldung; Vorlagen je AD-Gruppe freigeben; Namen kommen aus dem AD-Konto; Verlängerung durch den Client. Ab Werk ausgeschaltet. |

## Einrichtung

1. Modul installieren (siehe [README im Hauptverzeichnis](../README.md)). Es erscheint unter **Server → Zertifizierungsstelle (SCEP, Autoenrollment)**.
2. Beim ersten Aufruf die Zertifizierungsstelle anlegen. Für SCEP einen **RSA-Schlüssel** wählen.
3. Optional in der **Modulkonfiguration** die öffentliche URL des SCEP-Dienstes eintragen, z. B.
   `http://ca.example.com:8080`. Dann erhalten ausgestellte Zertifikate einen
   Sperrlisten-Verteilungspunkt (`/crl.crl`) und einen AIA-Eintrag (`/ca.crt`).
4. Unter **SCEP** den Dienst einrichten. Er läuft als `webmin-ca-scep.service` auf Port 8080
   (einstellbar).

## SCEP

- URL: `http://<server>:8080/certsrv/mscep/mscep.dll` oder `http://<server>:8080/cgi-bin/pkiclient.exe`
- Unterstützt: GetCACaps, GetCACert, PKCSReq, RenewalReq, CertPoll (GetCertInitial), GetCert, GetCRL;
  GET und POST; AES und 3DES; SHA-1, SHA-256, SHA-512.
- Die CA arbeitet ohne separate RA-Zertifikate: Geräte verschlüsseln an das CA-Zertifikat, Antworten
  sind mit dem CA-Schlüssel signiert.
- Freigabe: Einmalkennwort (Seite **SCEP → Neues Einmalkennwort erzeugen**) oder festes Kennwort
  als Challenge-Kennwort im Gerät eintragen. Den Fingerabdruck des CA-Zertifikats zeigt die Seite
  SCEP an (MD5/SHA-1, wie ihn z. B. Cisco IOS beim Import abfragt).

Beispiel Cisco IOS:

```
crypto pki trustpoint WEBMIN-CA
 enrollment url http://ca.example.com:8080
 subject-name CN=router1.example.com
 revocation-check none
 rsakeypair router1 2048
crypto pki authenticate WEBMIN-CA
crypto pki enroll WEBMIN-CA
```

## Automatische Registrierung (Active Directory)

Seite **Automatische Registrierung**, in dieser Reihenfolge:

1. **Pakete** auf dem CA-Server:
   `apt-get install libgssapi-perl libio-socket-ssl-perl krb5-user ldap-utils libsasl2-modules-gssapi-mit`
2. **Einstellungen**: Hostname des Dienstes (eigener A-Eintrag im DNS, z. B. `ca.ad.example.com`), Realm,
   Domänencontroller. Port 443 muss frei sein; mit einem anderen Port funktionieren
   Linux-Clients mit `samba-gpupdate` nicht. Der CA-Server muss kein Domänenmitglied sein.
3. **Skript herunterladen** und auf einem Samba-Domänencontroller als root ausführen:
   `python3 webmin-ca-ad-setup.py`. Es
   - legt das Dienstkonto `webmin-ca` mit `HTTP/<hostname>` an und schreibt `webmin-ca.keytab`,
   - veröffentlicht das CA-Zertifikat unter *Public Key Services* (Certification Authorities, AIA,
     Enrollment Services),
   - erstellt die Gruppenrichtlinie `<CA-Name> - Autoenrollment` (Registrierung einschalten, Adresse des
     Dienstes, CA als vertrauenswürdige Stammzertifizierungsstelle).

   Verknüpft wird die Richtlinie erst mit `--link` (ganze Domäne) oder `--link 'OU=Test,DC=…'`.
   `--remove` nimmt alles zurück.
4. **Keytab hochladen**, danach die Datei auf dem Domänencontroller löschen. **Verbindung prüfen.**
5. **HTTPS-Zertifikat ausstellen** (der Dienst erneuert es selbst).
6. **Vorlagen freigeben**: in der Vorlage „Automatische Registrierung“ einschalten, Computer oder
   Benutzer wählen und die berechtigten Gruppen eintragen, z. B. `Domain Computers`.
7. **Dienst einrichten und starten** (`webmin-ca-enroll.service`).

Windows-Clients übernehmen die Richtlinie mit `gpupdate /force`, die Registrierung lässt sich mit
`certutil -pulse` anstoßen. Linux-Clients brauchen `samba-gpupdate`, `certmonger` und `cepces`
(in Fedora enthalten, in Debian nicht) und registrieren nur Computerzertifikate. Weicht der
Rückwärtseintrag im DNS vom Hostnamen ab, dort `rdns = false` in die `krb5.conf` eintragen.

Was der Dienst prüft:

- Jede Anfrage braucht ein gültiges Kerberos-Ticket aus dem eigenen Realm (kein NTLM, kein Kennwort).
  Schickt der Client eine Kanalbindung mit, muss sie stimmen; sie lässt sich zur Pflicht machen.
- Konto (aktiv, nicht abgelaufen) und Gruppen werden bei jeder Anfrage im AD nachgesehen. Ist das AD
  nicht erreichbar, wird nichts ausgestellt.
- Aus dem Antrag zählen nur der öffentliche Schlüssel und der Name der Vorlage. Computer erhalten
  ihren `dNSHostName`, Benutzer ihren Benutzerprinzipalnamen (UPN). Namen, die nicht zum Konto passen
  oder noch zu einem anderen Konto gehören, werden abgelehnt.
- Die SID des Kontos steht im Zertifikat (KB5014754).
- Vorlagen für Zertifizierungsstellen, ohne Zweckbindung oder für Registrierungs-Agenten sind gesperrt.

Nicht enthalten: Registrierung über DCOM/RPC (`certreq` direkt an die CA), Registrierung für andere,
Schlüsselarchivierung, Genehmigung durch einen Verwalter, E-Mail-Adressen im Zertifikat.

**Domänenanmeldung mit Zertifikat** (Smartcard, Windows-NPS): Dafür muss die CA zusätzlich in
`NTAuthCertificates` stehen (`--ntauth`). Damit kann jeder, der die CA kontrolliert oder von ihr über
Webmin oder SCEP ein Zertifikat mit frei gewähltem Namen bekommt, versuchen, sich als ein anderer
anzumelden. Nur einschalten, wenn es wirklich gebraucht wird.

## Sicherheit

- Der private CA-Schlüssel liegt unverschlüsselt (Rechte 0600, root) in `/var/lib/webmin-ca/ca/`,
  damit SCEP ohne Eingriff arbeiten kann. Regelmäßig über **CA-Zertifikat → Sichern** eine
  PKCS #12-Sicherung erstellen.
- Der SCEP-Dienst läuft als root und ist per HTTP erreichbar (bei SCEP üblich, die Nachrichten
  sind signiert und verschlüsselt). Den Port per Firewall auf die Geräte-Netze beschränken.
- Der Dienst für die automatische Registrierung läuft ebenfalls als root. Die Keytab des Dienstkontos
  liegt mit Rechten 0600 in `/var/lib/webmin-ca/enroll/`; das Konto braucht keine besonderen Rechte im AD.
- Nach einem Update des Moduls werden laufende Dienste neu gestartet.

## Voraussetzungen

`openssl` (1.1.1 oder neuer, getestet mit 3.x/4.x), Perl-Standardmodule, systemd für die Dienste. Für die
automatische Registrierung zusätzlich die oben genannten Pakete und eine Samba-AD-Domäne.
