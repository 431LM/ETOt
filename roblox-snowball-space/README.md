# Snowball to Space: Krampus Planets

Roblox-Spiel: Schneeball rollen, ins All starten, auf Horror-Weihnachtsplaneten kämpfen, Monster fangen,
Eier ausbrüten und in der eigenen Basis Münzen pro Sekunde verdienen.

**Fertige Datei:** `SnowballToSpace.rbxl`. Map, Monster, Waffen und Oberfläche werden beim Start per Skript gebaut.
Es werden keine Assets, Plugins oder Toolbox-Modelle gebraucht.

## Spielablauf (Kern-Loop)

Schnee sammeln → Startkraft → Planet → Monster besiegen und fangen → Basis-Einkommen → Upgrades und Waffen → weiter entfernte Planeten.

| Planet | Startkraft | Monster | Boss | Secret |
|---|---|---|---|---|
| Frostmond | 30 | Böser Elf, Spuk-Schneemann | Frostgeist | Goldener Elf |
| Lebkuchen-Planet | 300 | Lebkuchen-Ghoul, Nussknacker-Zombie | Zuckerhexe | – |
| Krampus-Planet | 2.000 | Schiach-Percht, Krampus | Krampus-König | Kristall-Krampus |
| Schwarzer Nordpol | 10.000 | Schatten-Rentier, Krampus | Dunkler Weihnachtsmann | – |

Jeder Planet hat eine Boss-Arena, eigene Truhen, eine eigene Lichtstimmung und einen versteckten Tagesschatz.

## Was eingebaut ist

- **Oberfläche:** kompakt und responsiv (Handy, Tablet, PC), Neuaufbau bei Größenänderung.
  - Oben links: Expeditions-Anzeige mit Stufe, Münzen, Schnee, Schneeball-Größe und -Stufe, Startkraft und dem Weg zum nächsten Planeten.
  - Links: Shop, Sammlung, Planeten, Quests, Waffen, Basis.
  - Rechts: Event, Tutorial oder Auftrag, aktive Verstärker.
  - Unten: eine Hauptaktion passend zum Ort und ein Hinweis wie „Noch 12 Schnee bis zum Frostmond!“.
- **Tutorial:** 10 Schritte mit Leuchtpfeil zum Ziel, Belohnung am Ende und Überspringen-Knopf.
- **Kampf:**
  - 8 Waffen mit eigenem Modell, Tempo, Kombo, Finisher, Krit, Rückstoß und Spezialfähigkeit.
  - Ausweichen mit Unverwundbarkeit; Gegner zeigen Angriffe vorher als roten Kreis an.
  - Bosse: Stampfen, Ansturm, ab 50 %/25 % Leben rufen sie Helfer.
  - Schadenszahlen und Trefferreaktionen.
- **Sammlung:**
  - 7 Seltenheiten (Common bis Secret) und Bestiarium mit Fundort, Fangchance und Einkommen.
  - Fang-Animation, die mit der Seltenheit stärker wird.
  - 6 Eier-Sorten; die Chancen stehen offen im Spiel.
- **Basis (Galerie):** bis zu 28 Sockel mit Lichtinszenierung je Seltenheit, Plaketten mit Einnahmen, und Deko je Ausbaustufe. Der Tresor wird animiert; Offline-Einnahmen berechnet der Server.
- **Quests:** Missionen, 3 Tages- und 3 Wochenaufgaben, endloses Kopfgeld und eine 7-Tage-Login-Serie. Belohnungen gibt der Server automatisch.
- **Events:** Weihnachts-Event vom 1.12.2026 bis 7.1.2027 (UTC) mit +25 % Münzen, Event-Boss „Eis-Golem“ und Event-Ei.
- **Shop:**
  - Starterpaket, Game Passes, Developer Products, Schneeball- und Waffen-Skins.
  - Preise kommen live von Roblox; es gibt keine Fake-Rabatte und keine Fake-Timer.
  - Käufe werden sicher verarbeitet: keine Doppelgutschrift, Speichern vor der Bestätigung.
- **Sicherheit:**
  - Der Server prüft Cooldowns, Reichweite, Fänge, Teleports und Käufe.
  - Rate-Limits auf allen Remotes.
  - Nach einem fehlgeschlagenen Laden wird nie gespeichert, damit kein Spielstand überschrieben wird.

**Steuerung PC:** Klick = Schlag, F = Spezial, Q = Ausweichen, B = Basis, N = Shop, V = Waffen, G = Eier, C = Sammlung, P = Planeten, J = Quests, H = zur Galerie, Esc = Fenster schließen.
**Tablet/Handy:** Joystick, Knöpfe Schlag (gedrückt halten), Spezial und Ausweichen neben dem Sprung-Knopf.

## Was du noch im Creator Hub einstellen musst

Diese Dinge kann man nicht im Code erledigen. Ohne sie läuft das Spiel trotzdem. Shop-Artikel ohne ID zeigen „Bald verfügbar“.

1. **Game Passes anlegen** (Creator Hub → dein Spiel → *Monetization → Passes*):
   2× Münzen, 2× Schnee, VIP, Extra Monster Storage, Auto Collect, Lucky Hatch.
2. **Developer Products anlegen** (*Monetization → Developer Products*):
   Starterpaket, Premium-Ei, 3 Premium-Eier, 2× Münzen 15 Min, 2× Schnee 15 Min, Glück 15 Min,
   Galaxie-Schneeball, Lava-Schneeball, Gold-Waffenskin, Leere-Waffenskin.
3. Die **IDs** in `src/ReplicatedStorage/Shared/Shop.luau` beim jeweiligen Eintrag (`id = 0`) eintragen, oder sie einfach Claude schicken.
   Den Preis legst du nur im Creator Hub fest; das Spiel liest ihn automatisch aus.
4. **Musik (optional):** Audio-IDs aus dem Creator Store in `Config.luau` eintragen (`music = 0` je Planet, `Config.EarthMusic`).
5. **Spiel-Einstellungen:**
   - Name „Snowball to Space: Krampus Planets“.
   - *Permissions → Public*.
   - *Maturity & Compliance Questionnaire*: cartoonhafte Gewalt, kein Blut, Horror-Weihnachtsthema.
   - Max. 12 Spieler pro Server (es gibt 12 Basen).
6. **Icon und Thumbnails** hochladen. Vorschlag: ein riesiger Schneeball mit Raketenflamme vor einem roten Krampus-Planeten,
   Text „ROLL TO SPACE!“.
7. **Beschreibung (Vorschlag):**
   „Roll den größten Schneeball, schieß dich ins All und fang gruselige Weihnachtsmonster! 4 Planeten, Bosse, 8 Waffen,
   Secret-Monster, Eier und deine eigene Basis, die für dich Münzen verdient.“

## Designsystem „Cosmic Christmas Nightmare“

Alle Farben, Schriften, Abstände und Bewegungen stehen zentral in `src/ReplicatedStorage/Shared/Theme.luau`.

- **Palette:** Mitternachtsblau als Grund, Eisweiß für Text, magisches Cyan für Aktionen und Fortschritt, dezentes Gold für Belohnungen, dunkles Tannengrün in der Welt, Rot nur für Gefahr und Treffer.
- **Schriften:** Fondamento für Namen und Titel, Michroma für Werte und Kategorien, Gotham für Fließtext.
- **Formen:** schmale Konturen, Rauten als Ornament, Eckmarken statt runder Karten. Die Symbole sind aus Rahmen gebaut, es gibt keine Emoji.
- **Bereiche:** jedes Fenster hat eine eigene Signaturfarbe und Ausstattung.

  | Bereich | Name | Farbe |
  |---|---|---|
  | Shop | Schatzkammer | Gold |
  | Sammlung | Bestiarium | Cyan |
  | Planeten | Sternenkarte | Blauviolett |
  | Quests | Expeditionsbuch | Grün |
  | Waffen | Arsenal | Rot |
  | Basis | Galerie | Hellgold |

  Die Fenster blenden mit Unschärfe und Gleitbewegung ein.
- **3D-Vorschauen:** Monster, Waffen, Schneebälle, Eier und Planeten erscheinen in den Fenstern als ViewportFrames. Unentdeckte Monster sind Silhouetten mit glühenden Augen.
- **Welt:** Polarlicht-Nacht auf der Erde, Sternenport mit Beschleuniger-Ringen, Galerie aus Obsidian, Marmor und Gold. Jeder Planet hat eine eigene Lichtstimmung (`look` in `Config.Planets`), und die Übergänge werden weich überblendet.

## Projektstruktur

```
src/ReplicatedStorage/Shared/   Config (Balancing, Monster, Planeten, Eier), Theme (Designsystem), Models (alle 3D-Modelle),
                                Weapons, Shop, Quests, Events, Util
src/ServerScriptService/        Main (Remotes, Status, Validierung)
  Modules/                      DataService, WorldBuilder, BaseService, EnemyService, CombatService,
                                SnowService, LootService, ProgressService, EggService, MonetizationService
src/StarterPlayerScripts/       Client (HUD, Fenster, Tutorial-Pfeil, Kampfsteuerung)
  UI/                           Kit (UI-Bausteine, Symbole), Preview (3D-Vorschauen), Effects (gepoolte Effekte)
build/build-place.luau          baut SnowballToSpace.rbxl  (lune run build/build-place)
```

## Erweitern

- **Neuer Planet:** einen Eintrag in `Config.Planets` hinzufügen (Monster, Boss, Farben, Truhe). Welt, Arena und Schatz werden automatisch gebaut.
- **Neue Waffe:** einen Eintrag in `Weapons.List` und ein Modell-Builder in `Models.luau`.
- **Neues Event:** ein Eintrag in `Events.luau` mit Start, Ende, Bonus, Boss und Ei.
