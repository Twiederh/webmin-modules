# Webmin-Modul „Zertifizierungsstelle (SCEP)“

Eigenständige Stammzertifizierungsstelle mit selbstsigniertem CA-Zertifikat, aufgebaut wie die
Zertifikatdienste von Microsoft (Konsole `certsrv.msc` und Webregistrierung `/certsrv`), mit
SCEP-Registrierung für Router, Telefone und MDM-Geräte (wie NDES).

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

## Einrichtung

1. Modul installieren (siehe [README im Hauptverzeichnis](../README.md)). Es erscheint unter **Server → Zertifizierungsstelle (SCEP)**.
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

## Sicherheit

- Der private CA-Schlüssel liegt unverschlüsselt (Rechte 0600, root) in `/var/lib/webmin-ca/ca/`,
  damit SCEP ohne Eingriff arbeiten kann. Regelmäßig über **CA-Zertifikat → Sichern** eine
  PKCS #12-Sicherung erstellen.
- Der SCEP-Dienst läuft als root und ist per HTTP erreichbar (bei SCEP üblich, die Nachrichten
  sind signiert und verschlüsselt). Den Port per Firewall auf die Geräte-Netze beschränken.
- Nach einem Update des Moduls den SCEP-Dienst neu starten.

## Voraussetzungen

`openssl` (1.1.1 oder neuer, getestet mit 3.x/4.x), Perl-Standardmodule, systemd für den SCEP-Dienst.
