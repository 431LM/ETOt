# ❄️🚀 Snowball to Space: Krampus Planets

Ein komplettes Roblox-Spiel: Schneeball rollen, ins All starten, auf Horror-Weihnachtsplaneten landen,
Beute looten, Krampus & Co. besiegen, ihre Seelen einfangen und in der eigenen Basis Münzen pro Sekunde verdienen.

**Fertige Datei:** `SnowballToSpace.rbxl`. Die ganze Map, alle Monster und die Oberfläche werden beim Start per Skript gebaut.
Du brauchst keine Assets, Plugins oder Toolbox-Modelle.

## Spielablauf

1. **Schneefeld (Erde):** Laufe über Schneeflocken ❄️, dein Schneeball wächst (+1 pro Flocke). Goldene Flocken zählen ×10.
2. **Startrampe:** Halte **E** (oder tippe auf dem Tablet). Deine **Startkraft** = Schnee × Booster.
   Je mehr Kraft, desto weiter fliegst du, und du landest auf dem besten erreichbaren Planeten.
3. **Planeten** (jeder einmal erreicht = jederzeit per Menü „Planeten“ besuchbar):

| Planet | Startkraft | Monster | Boss |
|---|---|---|---|
| Frostmond (niedrige Schwerkraft) | 30 | Böser Elf, Spuk-Schneemann | Frostgeist |
| Lebkuchen-Planet | 300 | Lebkuchen-Ghoul, Nussknacker-Zombie | Zuckerhexe |
| Krampus-Planet | 2.000 | Schiach-Percht, Krampus | Krampus-König |
| Schwarzer Nordpol | 10.000 | Schatten-Rentier, Krampus | Der Dunkle Weihnachtsmann |

4. **Kämpfen:** Mit der **Zuckerstange** zuschlagen (Klick/Tippen). Besiegte Monster geben Münzen,
   manchmal erscheint ihre **Seele** 👻. Mit E/Tippen einfangen, dann steht das Monster in deiner Basis.
5. **Looten:** Geschenk-Truhen 🎁 geben Münzen, manchmal ein **Monster-Ei**. Verfluchte Truhen 💀 geben ×4 Münzen, aber es gibt einen Hinterhalt.
6. **Basis:** Jeder Spieler bekommt ein Grundstück. Gefangene Monster stehen auf Sockeln und erzeugen **Münzen pro Sekunde** im
   **Tresor** (drauflaufen = einsammeln). Die wertvollsten Monster werden automatisch ausgestellt.
   Offline-Einnahmen: 50 %, maximal 2 Stunden.
7. **Shop-Upgrades:** Schneewachstum, Raketen-Booster, Schwert, Rüstung, Tempo, Basis-Ausbau (mehr Sockel + Einkommens-Multiplikator).

Gespeichert wird automatisch (DataStore): beim Verlassen, alle 90 Sekunden und beim Herunterfahren des Servers.

**Steuerung PC:** WASD, Leertaste, E = interagieren, Klick = Schlag, B = Shop, P = Planeten, C = Sammlung, H = Basis.
**Tablet/Handy:** Joystick, Knöpfe links, Tippen auf die Prompts.

## Veröffentlichen (einmalig ca. 5 Minuten, nur am PC oder Mac)

Roblox Studio gibt es nur für Windows und Mac, nicht für iPad. Das Veröffentlichen geht nur über dein eigenes Roblox-Konto.

1. **Roblox Studio** installieren: <https://create.roblox.com>, dort anmelden.
2. `SnowballToSpace.rbxl` doppelklicken (oder in Studio: *File → Open from File*).
3. Zum Testen **Play** (F5) drücken.
4. *File → Publish to Roblox* → **Create new experience** → Name: *Snowball to Space: Krampus Planets*, Genre: Adventure → **Create**.
5. *Home → Game Settings*:
   - **Security** → *Enable Studio Access to API Services* **an** (damit das Speichern auch in Studio funktioniert) → Save.
   - **Permissions** → *Playability*: **Public** → Save.
   - Optional bei **Places** → *Server Fill*: **Max Players = 12** (es gibt 12 Basen pro Server).
6. Im Creator Hub (create.roblox.com → dein Spiel) den Fragebogen **Maturity & Compliance Questionnaire** ausfüllen
   (Horror-Weihnachtsmonster, cartoonhafte Gewalt ohne Blut). Erst danach kann das Spiel öffentlich sein.
7. Fertig! Das Spiel ist jetzt auf Roblox spielbar, auch auf deinem iPad.

## Game Passes (optional, Geld verdienen)

1. Creator Hub → dein Spiel → *Monetization → Passes* → zwei Passes erstellen („2× Münzen“, „2× Schnee“).
2. Die **Pass-IDs** in `src/ReplicatedStorage/Shared/Config.luau` bei `Config.GamePasses` eintragen
   (in Studio: *ReplicatedStorage → Shared → Config*). Die Kauf-Knöpfe erscheinen dann automatisch im Shop.
3. Erneut *Publish to Roblox*.

## Anpassen

Alle Zahlen (Preise, Monster-Leben, Einkommen, Planeten-Anforderungen) stehen in **`Config`**.

## Projektstruktur

```
src/ReplicatedStorage/Shared/   Config (Balancing), Util
src/ServerScriptService/        Main (Hauptskript)
  Modules/                      DataService, WorldBuilder, Models, BaseService,
                                EnemyService, SnowService, LootService
src/StarterPlayerScripts/       Client (HUD, Shop, Menüs, Effekte)
build/build-place.luau          baut SnowballToSpace.rbxl  (lune run build/build-place)
preview/                        3D-Vorschaubilder der generierten Welt
```
