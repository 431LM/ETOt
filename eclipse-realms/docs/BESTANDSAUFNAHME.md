# Bestandsaufnahme und Umbauplan

## 1. Ausgangsprojekt: „Snowball to Space: Die Nacht der Risse“

- **Quellcode:** `roblox-snowball-space/`. Er bleibt unverändert als Archiv bestehen.
- **Git-Stand:** Commit `95e9612` (v12).
- **Roblox:** Universe 5135314187, Place 14905408712.
  - Live ist Version 12. Sie ist der Wiederherstellungspunkt und lässt sich im Creator Hub über „Versionsverlauf → Wiederherstellen“ zurückholen.
- **Sicherung der Place-Datei:** `eclipse-realms/backup/SnowballToSpace_v12_backup.rbxl`
  - SHA-256 beginnt mit `e151662d5fc00f4d` und ist identisch mit dem Original.

### Alte Systeme

Insgesamt rund 14.800 Zeilen Luau. Keins der alten Systeme wird in den neuen Place übernommen.

| Datei | Zweck | Status im neuen Spiel |
|---|---|---|
| Main.server.luau | Remotes, Spieler-Lebenszyklus, State-Push | entfernt, ersetzt durch neues `Main` |
| DataService | DataStore „SnowballSpace_v3“ | entfernt; der neue DataStore heißt „EclipseRealms_v1“, die alten Daten bleiben unberührt |
| WorldBuilder | Weihnachtsdorf, Planeten, Terrain-Mine | entfernt |
| EnemyService | Horror-Monster, Foto-Mechanik | entfernt, ersetzt durch `CreatureService` |
| MineService | Voxel-Graben, Erzbrocken, Schmiede | entfernt; das Konzept des Ressourcenabbaus lebt in `ResourceService` neu weiter |
| BaseService | Scheune mit Podesten, Idle-Einkommen | entfernt, ersetzt durch `BuildService` (echtes Bausystem) |
| EggService, BoxService | Eier, Mutationen, Glücksboxen | entfernt (Glücksspiel passt nicht zum neuen Konzept) |
| LootService, BlackHoleService | Truhen, Event-Schwarzes-Loch | entfernt |
| ProgressService, Quests | Missionen, Tutorial, Funkgerät | entfernt, ersetzt durch `QuestService` (Survival-Leitfaden) |
| MonetizationService, Shop | Gamepässe und Produkte (alle ID 0) | entfernt; neue Architektur nur mit Kosmetik |
| Client.client.luau, UI/* | Horror-UI | entfernt, ersetzt durch neues Fantasy-UI |

**Erhalten bleiben:**
- die Experience selbst (Universe und Place, Berechtigungen, API-Zugang),
- die Build-Toolchain (lune-Build-Skript, Typprüfung mit luau-lsp, Simulationstest).

## 2. Neue Architektur (ECLIPSE: REALMS OF CHAOS)

```
src/
  ReplicatedStorage/Shared/   gemeinsame Daten und Regeln (Client und Server)
    Config, Items, Recipes, Creatures, Buildings, Worlds, Quests, Monetization, Util, Models
  ServerScriptService/
    Main.server.luau          Start, Remotes, Kontext
    Data/DataService          Speichern und Laden (Sitzungssperre, Schema-Version, Validierung, Autosave)
    Security/Guard            Rate-Limits, Plausibilitätsprüfungen, Transaktionsprotokoll
    Services/                 World, Player, Inventory, Resource, Crafting, Combat, Creature, Build, Quest, Monetization, Realm
  StarterPlayerScripts/
    Client.client.luau        Start des Clients
    Controllers/              Theme, Windows (Menüs), BuildMode, Effects (inkl. Kreaturen-Animation)
```

Workspace zur Laufzeit: `World` (Terrain-Deko, Ruinen, Camp), `Resources`, `Creatures`, `PlayerBases`, `Drops`.

**Abweichung vom Vorschlag:** Die Oberfläche wird vom Client per Code erzeugt statt als vorgefertigte StarterGui-Objekte. So bleibt alles versionierbar, und es gibt keine Asset-Abhängigkeiten.

## 3. Phasenplan

| Phase | Inhalt |
|---|---|
| 1 | Bestandsaufnahme, Backup, neue Architektur, Welt Verdantia, Bewegung (Sprint/Ausweichen), HUD |
| 2 | Inventar, Ressourcen, Crafting, Speichern, Grundkampf |
| 3 | Bausystem, drei Kreaturen plus ein Beutetier, Zähmung, Reiten, PvP mit Safezone |
| 4 | Clans, Raids mit Schutzkernen und Raidfenstern, Handel und Auktionshaus, Gebiete |
| 5 | Bosse, weitere Welten, Kosmetik-Shop, Performance |

Der aktuelle Stand steht in `README.md`.
