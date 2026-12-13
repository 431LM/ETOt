# ECLIPSE: REALMS OF CHAOS

Ein Fantasy-Survival-Spiel mit PvP für Roblox. Es ist der Neuaufbau von „Snowball to Space“: Die Experience bleibt dieselbe, das Spiel darin ist komplett neu.

- **Stand:** Version 0.1.0 – spielbarer Kern in der ersten Welt **Verdantia**.
- **Tests:** Bisher nur als Simulation, noch nicht in Roblox Studio oder auf einem Gerät (Details unten).
- **Altes Spiel:** Bestandsaufnahme, Backup und Umbauplan stehen in [`docs/BESTANDSAUFNAHME.md`](docs/BESTANDSAUFNAHME.md).

---

## 1. Was funktioniert (umgesetzt)

### Welt Verdantia (prozedural, ohne Asset-IDs)
- Terrain von etwa 640 × 640 Studs mit:
  - Wald und Lichtungen,
  - einem Fluss,
  - einem großen Hügel mit begehbarer Höhle,
  - zwei Ruinenfeldern und Randgebirge.
- Das „Lager der Wanderer“ in der Mitte ist eine sichere Zone:
  - kein PvP, kein Bauen;
  - Hunger und Durst sinken dort nur halb so schnell, Leben regeneriert dreimal so schnell;
  - es gibt dort ein öffentliches Lagerfeuer und eine Werkbank.
- Tag und Nacht (14 bzw. 6 Minuten). Nachts sind Dornschlinger häufiger, und Kreaturen nehmen dich aus größerer Entfernung wahr.
- Wetter wechselt zwischen klar, Nebel und Regen.

### Spieler
- Werte: Leben, Ausdauer, Hunger, Durst und Mana. Alle werden auf dem Server berechnet.
- Sprinten und Ausweichrolle (mit kurzer Unverwundbarkeit).
- Leben regeneriert nur, wenn Hunger und Durst über 45 % liegen.
- Stufen 1–60 mit Erfahrungspunkten. Jede Stufe gibt einen Talentpunkt.
- Sechs Talente: Vitalität, Ausdauer, Sammler, Krieger, Arkan, Bändiger.
- Spawnschutz von 20 Sekunden. Er endet sofort, sobald du selbst angreifst.
- Nach einer Niederlage landet dein Inventar in einem Beutel am Kampfort. Der Beutel bleibt 5 Minuten liegen.
- Wiedereinstieg an der eigenen Schlafstelle oder im Lager.

### Inventar und Herstellen
- 30 Plätze, davon 6 in der Schnellleiste. Gegenstände lassen sich verschieben.
- Benutzen heißt je nach Gegenstand: essen, trinken, Rüstung anlegen oder in die Hand nehmen.
- 32 Gegenstände:
  - Rohstoffe: Holz, Stein, Faser, Eisen, Gold, Mondkristall, Heilkraut, Fell, Trollhauer, Mooskern;
  - Nahrung und Tränke;
  - Werkzeuge;
  - 7 Waffen, 2 Rüstungen.
- 19 Rezepte. Sie werden aus der Hand hergestellt oder an Werkbank, Schmiede oder Lagerfeuer.
- Lederflasche: am Fluss füllen und unterwegs trinken.

### Rohstoffe
- Bäume und Felsen: mit Fäusten oder Werkzeug abbauen.
- Eisenerz: braucht eine Spitzhacke.
- Gold und Mondkristall in der Höhle: brauchen eine Eisenspitzhacke.
- Büsche und Kräuter: durch Gedrückthalten sammeln.
- Rohstoffe wachsen nach. Wo inzwischen gebaut wurde, wachsen sie nicht.

### Kampf (alles serverseitig)
- Waffen:
  - Faust, Speer, Dolch, Schwert, Streitaxt, Großschwert (Trollhauer);
  - Jagdbogen mit Pfeilen;
  - Glutstab (Feuerzauber, kostet Mana).
- Leichter Angriff durch Tippen, schwerer Angriff durch Gedrückthalten. Ein schwerer Angriff trifft bei Axt und Großschwert bis zu 3 Ziele.
- Blocken (75 % weniger Schaden mit Waffe, kostet Ausdauer). Ist die Ausdauer leer, bricht die Deckung.
- Parade: Wer kurz vor dem Treffer zu blocken beginnt, betäubt den Angreifer.
- Rüstung reduziert den Schaden.
- PvP-Schaden ist auf 70 % reduziert. Kampfmarkierung für 12 Sekunden.
- Kinderfreundlich: kein Blut. Treffer zeigen nur Funken und Schadenszahlen.

### Kreaturen
- **Waldhirsch:** Beutetier, flieht.
- **Graufell-Wolf:**
  - aggressiv, jagt im Rudel;
  - zähmbar mit rohem Fleisch, reitbar.
- **Moostroll:**
  - verteidigt sein Revier;
  - Erdstoß mit Flächenwirkung;
  - zähmbar mit Beeren, reitbar.
- **Dornschlinger:**
  - Fernkampf mit giftigen Sporen, die man durch Ausweichen vermeiden kann;
  - zähmbar mit Heilkraut.
- Jeder Angriff wird vorher sichtbar angekündigt: „!“ für Nahkampf, „◎“ für Fernkampf. So bleibt Zeit zum Blocken oder Ausweichen.
- Fairness: Höchstens 2 wilde Kreaturen jagen denselben Spieler gleichzeitig. Im Lager wird niemand gejagt.

### Zähmen
- Schwäche ein zähmbares Tier, bis es unter 25 % Leben erschöpft zusammenbricht. Danach hast du 45 Sekunden Zeit, es mit seinem Lieblingsfutter zu füttern.
- Gefährten:
  - folgen dir, warten, kommen auf Ruf und verteidigen dich;
  - lassen sich füttern und steigen durch gemeinsame Kämpfe auf (bis Stufe 10);
  - lassen sich freilassen.
- Bis zu 4 Gefährten. Sie werden gespeichert und erscheinen beim nächsten Besuch wieder.
- Reiten auf Wolf und Troll: Bewegung, Sprint und Angriff vom Rücken aus.

### Bausystem
- Raster mit 8-Stud-Feldern. Bauteile:
  - Fundament, Wand, Türrahmen, Fensterwand;
  - Decke/Dach (bis 3 Stockwerke) und Treppe;
  - abschließbare Tür (nur der Besitzer öffnet sie).
- Einrichtung: Lagerfeuer, Werkbank, Schmiede, Lagertruhe (24 Plätze) und Schlafstelle.
- Materialstufen: Holz und Stein. Ausbau von Holz zu Stein ist möglich.
- Statik:
  - Wände brauchen ein Fundament oder eine Wand darunter.
  - Decken brauchen eine tragende Wand oder dürfen 1 Feld überhängen.
  - Fällt ein Träger weg, stürzt alles darüber ein.
- Prüfungen beim Platzieren:
  - Kosten, Reichweite, Steigung, Fluss, Bäume und Felsen im Weg;
  - andere Spieler im Weg, Abstand zu fremden Basen;
  - Limit von 220 Teilen.
- Abreißen gibt 50 % der Materialien zurück, innerhalb von 90 Sekunden 100 %.
- Die Basis wird gespeichert und beim Betreten wiederhergestellt, inklusive Truheninhalt und Türzustand.

### PvP und Raids (Grundstufe)
- Fremde Bauteile können beschädigt und zerstört werden. Axt wirkt besser gegen Holz, Spitzhacke besser gegen Stein.
- Bauschutz: Neue Bauteile sind 15 Minuten unzerstörbar.
- Offline-Raid-Schutz: Eine Basis existiert nur, solange ihr Besitzer online ist.
- Der Besitzer wird gewarnt, sobald seine Basis angegriffen wird.
- Zerstörte Truhen lassen ihren Inhalt als Beutel fallen.

### Leitfaden
- 21 Aufgaben in 6 Kapiteln: vom ersten Holz bis zum Glutstab.
- Jede Aufgabe gibt Erfahrungspunkte.
- Ein goldener Pfeil zeigt zum nächsten passenden Ziel.

### Oberfläche (Tablet zuerst)
- Dunkler Fantasy-Stil.
- Ständige Anzeigen:
  - Lebensbalken und Statusanzeigen;
  - Aufgabe mit Fortschritt und Schnellleiste;
  - Hinweise.
- Große Aktionsknöpfe: Angriff (tippen oder halten), Block (halten), Rolle, Sprint, Trinken (nur am Wasser), Absteigen (nur beim Reiten).
- Fenster:
  - Inventar, Herstellen, Bauen, Gefährten;
  - Charakter mit Talenten und Weltenübersicht;
  - Lagertruhe.
- Baumodus mit farbiger Vorschau (grün = frei, rot = belegt), Drehen, Platzieren und Bearbeiten (Ausbauen, Abreißen).
- Tastatur und Maus:

  | Eingabe | Aktion |
  |---|---|
  | Linke Maustaste | Angriff (halten = schwer) |
  | Rechte Maustaste | Blocken |
  | Q | Rolle |
  | Shift | Sprint |
  | F | Trinken |
  | 1–6 | Schnellleiste |
  | Tab | Inventar |
  | C | Herstellen |
  | B | Bauen |
  | G | Gefährten |
  | K | Charakter |
  | R | Drehen (Baumodus) |
  | X | Beenden (Baumodus) / Absteigen |

### Sicherheit
- Der Client schickt nur Wünsche. Der Server prüft dabei:
  - Typ und Wertebereich jeder Anfrage;
  - Rate-Limits pro Aktion und gesamt (höchstens 45 Anfragen pro Sekunde);
  - Reichweite und Abklingzeiten;
  - Ausdauer, Mana und Munition;
  - Besitz und Kosten.
- Verdächtige Anfragen werden gezählt.
- Ein Transaktionsprotokoll pro Spieler hält die letzten 40 Einträge fest: Herstellen, Bauen, Abriss, Raid, Zähmen, Plündern und Käufe.
- Speichern:
  - Sitzungssperre gegen doppeltes Laden auf zwei Servern;
  - Schema-Version und Bereinigung beim Laden;
  - Autosave alle 90 Sekunden, außerdem beim Verlassen und beim Herunterfahren.
  - Ist der DataStore nicht erreichbar, wird der Spieler gewarnt. Es gehen keine Daten verloren, die vorher schon gespeichert waren.

---

## 2. Bewusst noch nicht umgesetzt

Diese Teile sind entweder vorbereitet oder gar nicht vorhanden. Es gibt dafür keine Platzhalter-Knöpfe im Spiel.

| Bereich | Stand |
|---|---|
| Clans, Gebiete, Allianzen | nicht umgesetzt (Phase 4) |
| Raidfenster, Schutzkerne | nicht umgesetzt. Bisher gibt es nur Bauschutz und Offline-Schutz. |
| Handel, Markt, Auktionshaus | nicht umgesetzt (Phase 4) |
| Züchten von Kreaturen | nicht umgesetzt |
| Drachen, Bosse | nur als Planung in `Creatures.Planned` |
| Weitere Welten (Ashen Crown, Frostfall, Sunken Veil, Celestial Reach) | Daten und Reise-Code sind vorbereitet (`Worlds`, `RealmService`). Die Places existieren noch nicht (placeId 0), Reisen ist deshalb gesperrt. |
| Bau-Stufen Verstärkter Stein, Runenstahl, Drachenmaterial | definiert, aber gesperrt (`available = false`) |
| Kosmetik-Shop | Pässe und Produkte sind mit ID 0 angelegt. Solange keine echten IDs eingetragen sind, wird nichts verkauft und kein Shop angezeigt. |
| Sounds, Musik, Animations-Assets | keine. Es werden bewusst keine Asset-IDs erfunden. Bewegungen der Kreaturen und Schläge sind per Code animiert. |

---

## 3. Bekannte Einschränkungen

- **Nur in der Simulation getestet.** Die Tests liefen in einer Nachbildung (lune) mit vereinfachter Physik. Folgendes ist nicht geprüft:
  - echte Physik und Kollisionen;
  - Kamera und Touch-Gesten;
  - das Sitzen auf dem Reittier;
  - Raycasts.
  - Das alles muss einmal in Roblox Studio oder auf dem iPad angespielt werden.
- **Kreaturen:**
  - Kreaturen werden 15-mal pro Sekunde vom Server bewegt. Bei schlechter Verbindung kann das leicht ruckeln.
  - Sie folgen dem Gelände, umgehen Hindernisse aber nur einfach (kein Pathfinding).
  - In der Höhle laufen sie über die Oberfläche, nicht durch die Gänge.
- **Basis beim Verlassen:** Verlässt ein Spieler das Spiel mitten in einem Raid, verschwindet seine Basis sofort, weil sie nur existiert, solange er online ist. Das ist bewusst gewählt (Offline-Schutz), lässt sich aber ausnutzen. Eine Nachlaufzeit ist für Phase 4 geplant.
- **Stationen:** Herstellungsstationen fremder Spieler sind mitbenutzbar (ihr Inhalt nicht).
- **Lichtqualität:** `Lighting.Technology` wird nur im Build-Skript gesetzt.

---

## 4. Testergebnisse (Simulation)

Datei: `tests/simulation.luau`, Ausgabe in `tests/simulation-output.txt`.

**Geprüft und bestanden:**
- Weltaufbau: 29 Kreaturen (10 Hirsche, 10 Wölfe, 4 Trolle, 5 Dornschlinger) und 367 Rohstoffe.
- Sammeln:
  - 12 Faustschläge ergeben 13 Holz und schließen die erste Aufgabe ab;
  - mit dem Beil gibt es pro Schlag mehr Holz.
- Herstellen: Steinbeil, Steinspitzhacke und Steinspeer.
- Bauen:
  - 4 Fundamente, 8 Wände, Türrahmen und Tür, 4 Decken, Truhe, Bett, Werkbank;
  - doppelte Fundamente und schwebende Decken werden korrekt abgelehnt.
- Truhe: Einlagern und Entnehmen.
- Ausbau: ein Fundament von Holz zu Stein.
- Speichern und Laden der Basis: 20 von 20 Teilen, inklusive Truheninhalt.
- Statik:
  - Abriss einer Wand funktioniert;
  - beim Abriss eines Fundaments stürzen 3 Teile darüber mit ein.
- Bauschutz: Ein neues Teil nimmt keinen Schaden. Nach Ablauf des Schutzes kann es zerstört werden.
- Zähmen: Der Wolf wird erschöpft, nach 3× Fleisch ist er gezähmt.
- Gefährten-Befehle: Warten, Folgen (Abstand 4).
- Reiten: 81 Studs Bewegung, Absteigen.
- Troll:
  - jagt den Spieler;
  - holt sichtbar aus (Warnung), schlägt zu und verursacht Schaden.
- Blocken: 30 Schaden werden mit Speer zu 8, dabei sinkt die Ausdauer.
- Ausweichen: kein Schaden während der Unverwundbarkeit.
- Speer trifft den Troll.
- Niederlage: Das Inventar landet im Beutel, danach Wiederbelebung.
- Hunger und Durst sinken. Speichern klappt (Teile und Gefährten).
- Client:
  - Oberfläche baut sich auf;
  - alle Effektarten laufen ohne Fehler;
  - alle Fenster und das Truhenfenster öffnen sich;
  - die Baumodus-Vorschau funktioniert für alle Bauteile;
  - der Bearbeiten-Modus läuft.
- Typprüfung (luau-lsp, strict): 0 Fehler.

---

## 5. Entwickeln

Werkzeuge: [lune](https://github.com/lune-org/lune) und [luau-lsp](https://github.com/JohnnyMorganz/luau-lsp).

```
lune run build/build-place            # erzeugt EclipseRealms.rbxl und sourcemap.json
luau-lsp analyze --platform=roblox --sourcemap=sourcemap.json --definitions=globalTypes.d.luau src
lune run tests/simulation.luau        # Simulation (im Ordner eclipse-realms ausführen)
```

**Aufbau:** siehe `docs/BESTANDSAUFNAHME.md`, Abschnitt 2.

**Erweitern:**
- Neue Gegenstände, Rezepte, Kreaturen, Bauteile, Aufgaben und Welten sind reine Daten in `src/ReplicatedStorage/Shared`.
- Der Server liest nur diese Tabellen.

---

## 6. Nächste Schritte

1. Im Studio oder auf dem iPad anspielen und Balancing, Steuerung sowie Kamera feinjustieren.
2. Phase 4:
   - Clans mit gemeinsamen Türen und Truhen;
   - Raidfenster und Schutzkerne;
   - Nachlaufzeit der Basis bei Raids;
   - Handel zwischen Spielern.
3. Züchten und weitere Kreaturen.
4. Bauteile und Materialstufen ab Verstärktem Stein.
5. Phase 5: Bosse, zweite Welt (Ashen Crown) als eigener Place, Kosmetik-Shop mit echten Produkt-IDs aus dem Creator Hub.
