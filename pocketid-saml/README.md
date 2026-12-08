# pocketid-saml – Pocket-ID-SAML-Brücke (nach AD-FS-Vorbild)

[Pocket ID](https://pocket-id.org) spricht nur OpenID Connect. Viele Geräte und Anwendungen –
allen voran **Cisco Unified Communications Manager (CUCM)** – können für Single Sign-On aber nur
SAML 2.0 und erwarten einen Identitätsanbieter wie Microsoft AD FS. Dieses Modul schließt die
Lücke:

```
Browser ──SAML──▶ Brücke (dieses Modul) ──OIDC──▶ Pocket ID
   ▲                     │
   └── signierte SAML-Antwort (POST) an CUCM ◀──┘
```

- legt in Pocket ID per API den **OIDC-Client** an (Rückruf-URL, PKCE, Secret, erlaubte Gruppen)
  und hält ihn aktuell,
- erzeugt ein **Token-Signing-Zertifikat**,
- veröffentlicht eine **`FederationMetadata.xml` im Aufbau von AD FS** (signiert,
  WS-Federation-Rollen, `IDPSSODescriptor` mit Redirect/POST, Claim-Liste),
- betreibt als systemd-Dienst einen kleinen **SAML-IdP** unter den von AD FS bekannten Pfaden,
- importiert **SP-Metadaten**, auch die ZIP-Datei „Export All Metadata“ von CUCM
  (eine Vertrauensstellung je Knoten).

## Endpunkte

| Pfad | Zweck |
|---|---|
| `/FederationMetadata/2007-06/FederationMetadata.xml` | Metadaten des IdP |
| `/adfs/ls/` | SSO und SLO (HTTP-Redirect und HTTP-POST) |
| `/adfs/ls/IdpInitiatedSignOn.aspx?loginToRp=<Entitäts-ID>` | vom IdP ausgelöste Anmeldung (Test) |
| `/adfs/oidc/callback` | Rückruf von Pocket ID |
| `/healthz` | Zustandsprüfung |

Entitäts-ID standardmäßig `<öffentliche Adresse>/adfs/services/trust`.

## Was in der Assertion steht

- **NameID** im Format `transient` mit `NameQualifier` (IdP) und `SPNameQualifier` (SP) –
  so, wie Cisco es für AD FS beschreibt. Je Vertrauensstellung umstellbar.
- Attribut **`uid`** = Benutzerkennung (Standard: `preferred_username` aus Pocket ID; wahlweise
  E-Mail, E-Mail ohne Domäne oder `sub`). CUCM gleicht `uid` mit der Benutzer-ID ab.
- außerdem `mail`, `givenName`, `sn`, `displayName`, `groups` – jeweils zusätzlich unter dem
  AD-FS-Claim-URI (`http://schemas.xmlsoap.org/ws/2005/05/identity/claims/...`), abschaltbar.
- Signatur RSA-SHA256 mit exklusiver Kanonisierung über die Assertion (Standard), die Antwort
  oder beides.

## Einrichtung

1. Pakete installieren: `apt install xmlsec1 openssl` (RHEL: `dnf install xmlsec1 xmlsec1-openssl openssl`).
2. In Pocket ID unter *Einstellungen → API-Schlüssel* einen Schlüssel erzeugen.
3. **Einstellungen**: Adresse von Pocket ID, API-Schlüssel und die öffentliche HTTPS-Adresse der
   Brücke (z. B. `https://sso.example.com`) eintragen, „Verbindung testen“.
4. **OIDC-Client**: „In Pocket ID anlegen“, optional erlaubte Gruppen wählen.
5. **Zertifikat**: Signaturzertifikat erzeugen.
6. **Dienst**: einrichten und starten. Die Brücke spricht standardmäßig HTTP auf Port 8443 und
   gehört hinter einen Reverse Proxy mit TLS (Beispiel für Traefik steht auf der Seite); alternativ
   eigenes Zertifikat und Schlüssel in den Einstellungen hinterlegen.
7. **CUCM**: *System → SAML Single Sign-On* → „Export All Metadata“, die ZIP-Datei unter
   **Vertrauensstellungen** importieren. Dann in CUCM die `FederationMetadata.xml` (Übersicht →
   herunterladen, oder direkt über die URL) als IdP-Metadaten importieren, „Run SSO Test“.
8. Die Benutzer-IDs in CUCM müssen dem gewählten `uid`-Wert entsprechen.

## Hinweise

- Die Brücke hat keine eigene Sitzung: jede SAML-Anmeldung geht zu Pocket ID, das sich die
  Anmeldung merkt. `IsPassive` wird daher mit `NoPassive` beantwortet.
- Abmeldung (SLO) wird dem Dienst bestätigt; die Pocket-ID-Sitzung bleibt bestehen.
- Nur in den Metadaten des Dienstes hinterlegte ACS-Adressen werden angenommen.
- Nach Erneuern des Zertifikats oder Ändern der Entitäts-ID die Metadaten überall neu importieren.
- Dateien in `/etc/webmin/pocketid-saml/`: `config` (inkl. Secrets, 0600), `signing.key/.crt`,
  `sps.json`, `bridge.log`, `state/`.
