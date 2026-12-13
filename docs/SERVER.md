# TOI-Server einrichten (Bots rund um die Uhr)

Der Server führt die Bots aus (`server/worker.js`), auch wenn die Website geschlossen ist. Die Website (GitHub Pages) bleibt die Oberfläche und liest die Daten über HTTPS. **Nur Paper-Trading.** Der Server braucht keine Broker-Zugangsdaten und speichert keine.

**Kosten:** etwa 4–6 € im Monat. **Zeit:** etwa 15 Minuten.

## 1 Server mieten (Beispiel Hetzner Cloud, EU)

1. Auf **hetzner.com/cloud** ein Konto anlegen. Hetzner verlangt dabei eine Identitätsprüfung.
2. In der Cloud-Konsole: **Projekt anlegen → „Server hinzufügen“**.
   * **Standort:** Falkenstein oder Nürnberg (EU)
   * **Image:** Ubuntu 24.04
   * **Typ:** kleinster Typ mit 2 vCPU und 4 GB RAM (z. B. CX22 oder CAX11)
   * **Netzwerk:** öffentliche IPv4 **aktivieren** (wird für das HTTPS-Zertifikat gebraucht)
   * **SSH-Key:** optional. Ohne Key schickt Hetzner das Root-Passwort per E-Mail.
3. **Erstellen.**

Andere Anbieter funktionieren genauso, z. B. Netcup, IONOS, Strato oder DigitalOcean: Ubuntu 22.04/24.04 mit öffentlicher IPv4.

## 2 Installieren (ein Befehl)

In der Hetzner-Konsole beim Server auf **„Konsole“ (>_)** klicken (Browser-Terminal), als `root` anmelden und Folgendes einfügen:

```bash
curl -fsSL https://raw.githubusercontent.com/431LM/ETOt/claude/toi-pine-script-indicator-my1f1t/deploy/install.sh | bash
```

Das Skript (`deploy/install.sh`, im Repository lesbar):
* installiert Node.js 22, Caddy und Git,
* legt einen eigenen Benutzer `toi` ohne Login an,
* holt den Code nach `/opt/toi`,
* erzeugt ein **Steuer-Token** in `/etc/toi/env` – das Token liegt nur auf dem Server,
* startet den Dienst `toi-worker`,
* richtet HTTPS über `<deine-IP>.sslip.io` ein (Let's Encrypt, automatisch),
* öffnet in der Firewall nur SSH, 80 und 443,
* aktiviert ein **Auto-Update**: Der Server holt alle 10 Minuten neue Commits aus dem Branch und startet bei Änderungen neu.

Am Ende stehen da:

```
Server-Adresse: https://1-2-3-4.sslip.io
Steuer-Token:   <48 Zeichen>
```

Test im Browser: `https://1-2-3-4.sslip.io/api/health` → `{"ok":true,…}`

## 3 Mit der Website verbinden

App öffnen → Seitenleiste **Bots** → **Server-Verbindung** → Adresse und Token eintragen → **Verbinden**.
* Beides wird **nur in diesem Browser** gespeichert, nicht im Repository.
* **Das Token nicht in Chats, E-Mails oder GitHub posten.** Wer es hat, kann die Bots starten und stoppen. Echtes Geld bewegen kann damit niemand.
* Die Server-Adresse ist nicht geheim. Teile sie mir mit, dann kann ich die Bots von hier aus überwachen und auswerten. Lesen ist ohne Token möglich.

## 4 Betrieb

| Aufgabe | Befehl (auf dem Server) |
|---|---|
| Live-Log ansehen | `journalctl -u toi-worker -f` |
| Neu starten | `systemctl restart toi-worker` |
| Status | `systemctl status toi-worker` |
| Bots konfigurieren | `/opt/toi/server/bots.json` (wird beim Auto-Update überschrieben – Änderungen besser über das Repository) |
| Token anzeigen | `grep TOI_TOKEN /etc/toi/env` |
| Neues Token | `/etc/toi/env` löschen, Installationsbefehl erneut ausführen |
| Daten / Sicherung | `/var/lib/toi/*.json` (ein Bot je Datei) |
| Auto-Update aus | `systemctl disable --now toi-update.timer` |

## 5 Sicherheit

* Der Worker läuft als eigener Benutzer ohne Login mit eingeschränkten Rechten (systemd: `ProtectSystem=strict`, Schreibzugriff nur auf `/var/lib/toi`).
* **Lesen** (Konten, Journale, Log) ist öffentlich über die API, aber nur für deine Seite per CORS freigegeben. **Steuern** (Start/Pause/Stop/Risiko/Kill-Switch) geht nur mit dem Token.
* Das Auto-Update übernimmt alles, was in den Branch `claude/toi-pine-script-indicator-my1f1t` gepusht wird. Wer Schreibrechte am Repository hat, steuert also, was der Server ausführt.
* Keine Broker-API, keine echten Orders. Eine spätere Echtgeld-Anbindung wäre ein eigener, ausdrücklich freizugebender Schritt.


## eToro-Kursdaten für Gold (Non Expiry), auch am Wochenende

**Übergang (seit 05.12.2026, Entscheidung des Nutzers):** Solange keine eToro-Schlüssel auf dem Server stehen, läuft Gold über Binance PAXG/USDT, ebenfalls rund um die Uhr (24/7) und überall als „PAXG – Übergang“ gekennzeichnet. Sobald die Schlüssel eingetragen sind, wechselt der Worker automatisch auf eToro und lädt die Historie neu; die Quellen werden nie gemischt. Hinweis: PAXG lag am 05.12. rund 0,7 % unter eToros Gold-Kurs.

**Ziel: Gold läuft ausschließlich über eToros „GOLD (Non Expiry)“** (`"goldSource": "etoro"` in `bots.json`, Vorgabe des Nutzers). Es gibt keinen Rückfall auf Binance. Fehlen die Schlüssel oder antwortet eToro nicht, haben die Gold-Bots keine Daten und eröffnen keine Trades. Die Bot-Karte zeigt dann den Grund an.

Mit `"goldSource": "binance"` lässt sich bewusst auf Binance PAXG zurückschalten. BTC bleibt bei Binance.

**Einrichten:**

1. In eToro unter Einstellungen → API einen Schlüssel anlegen. **Nur Leserechte** wählen, damit keine Orders möglich sind. Die API-Seite gibt es nur für verifizierte Konten.
2. Auf dem Server beide Werte in die Datei `/etc/toi/env` eintragen. Sie gehören nie ins Repository und nie in den Chat:
   ```
   ETORO_API_KEY=...
   ETORO_USER_KEY=...
   # optional, falls die Suche das Instrument nicht findet:
   # ETORO_GOLD_ID=<instrumentId>
   ```
3. Den Dienst neu starten: `sudo systemctl restart toi-worker`.
4. Unter `https://<server>/api/etoro` prüfen, ob es läuft. Die Seite zeigt Instrument-ID, letzte Kerze und letzten Fehler, aber keine Schlüssel.

**Verhalten:**

- Nach einem Fehler versucht der Worker es spätestens nach 60 Sekunden erneut. Im Normalbetrieb fragt er eToro höchstens alle 10 Sekunden je Zeiteinheit ab.
- Handelszeiten (24/7): Es gibt keine festen Gold-Pausen mehr. Gehandelt wird, solange eToro frische Kerzen liefert, auch nachts und am Wochenende. Bleiben die Kerzen länger als drei Kerzenlängen aus, werden offene Positionen geschlossen und keine neuen eröffnet.
- Liefert eToro keine laufende Kerze mit, gilt der Schluss der gerade geschlossenen Kerze als aktueller Kurs, sofern er höchstens 60 Sekunden alt ist.
- **Website:** Alle Gold-Charts holen ihre Kerzen nur über `/api/bars` vom Server. Das gilt für den Haupt-Chart (1m bis 1W), den Radar und den Trade-Chart der Bots. Zeiteinheiten ohne eigenen Bot lädt der Server auf Abruf von eToro und hält sie 15 Sekunden vor. Ohne verbundenen Server zeigt die Website für Gold „Server verbinden“ statt Binance-Kursen.
- Die Strategie-Suche (`server/research.js`) testet weiterhin mit der Binance-Historie. Dafür gibt es noch keine eToro-Historie.


### Schlüssel ohne SSH: versiegelte Datei
Statt `/etc/toi/env` kann `server/etoro-keys.sealed.json` die Schlüssel liefern. Nur der Server kann die Datei öffnen (`server/keybox.js`):
1. Den öffentlichen Schlüssel des Servers von `/api/etoro` → `keybox.pub` als `pub.pem` speichern.
2. `ETORO_API_KEY=… ETORO_USER_KEY=… node server/keybox.js seal pub.pem > server/etoro-keys.sealed.json`, dann committen.
3. Nach dem Auto-Update zeigt `/api/etoro` → `keybox.loaded` die geladenen Namen, ohne Werte.
Wird `TOI_DATA/keybox.pem` gelöscht, passt die Datei nicht mehr (`keybox.error`) und muss neu versiegelt werden. Einträge in `/etc/toi/env` haben immer Vorrang.

## eToro-Demokonto (seit 13.12.2026 angebunden)
`"etoroDemo": true` in `bots.json` spiegelt jede neue Gold-Position der Bots auf das eToro-Demokonto (`server/etoro-demo.js`).
- **Endpunkte (nur Demo):**
  - `POST /api/v1/trading/execution/demo/market-open-orders/by-amount` mit `{InstrumentID, IsBuy, Leverage, Amount, StopLossRate, TakeProfitRate}`.
  - `POST …/demo/market-close-orders/positions/{positionId}` mit `{InstrumentId, UnitsToDeduct: null}`.
  - `DELETE …/demo/market-open-orders/{orderId}`.
  - Kontowert aus `GET /api/v1/trading/info/demo/pnl`.
- **Sperren:**
  - Echtgeld-Pfade sind in `server/etoro.js` gesperrt.
  - Antwortet `GET /api/v1/trading/info/portfolio` (Echtgeld) mit Daten, gehen keine Orders raus.
  - Keine Order bei Spread über `etoroDemoMaxSpread`, bei Kill-Switch oder bei Signalen älter als 120 s.
- **Kill-Grenze `etoroDemoKillBelow` (50.000 $):**
  - Darunter gehen Kill-Switch und Schließen aller Positionen automatisch los.
  - Die Auswertung landet in `TOI_DATA/etoro-demo-report-<Zeit>.json`, unter `/api/etoro` → `demo.report` und auf der Bots-Seite.
  - Löst man den Kill-Switch, während das Konto noch unter der Grenze liegt, greift er sofort wieder. Weiter geht es erst nach einem Zurücksetzen des Demokontos in eToro.
- **Status:** `/api/etoro` → `demo` zeigt Kontowert, offene gespiegelte Positionen und die letzten Meldungen.

## eToro-Demokonto: frühere Notiz (vor dem 13.12.2026)
- **Ziel:** Alle Bots handeln auf demselben eToro-**Demo**konto, ohne gegeneinander zu arbeiten.
- **Schon umgesetzt:** Die Sperre gegen Gegenpositionen gilt bereits jetzt im Paper-Handel (`oneAccount` in bots.json).
- **Voraussetzung für Orders:**
  - Die Demo-Endpunkte der eToro-API müssen bestätigt sein. Die Dokumentation ist für automatische Abrufe gesperrt.
  - Der Code muss Echtgeld-Endpunkte fest ausschließen.
- **Schlüssel** gehören nur in `/etc/toi/env` auf dem Server (`ETORO_API_KEY`, `ETORO_USER_KEY`): nie in den Chat, nie ins Repository. Ein Schlüssel, der im Chat stand, gilt als offengelegt und muss neu erzeugt werden.
