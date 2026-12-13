-- Quests: Story, Tutorial, Missionen, tägliche/wöchentliche Aufgaben, Kopfgeld und Login-Belohnungen.
-- Fortschritt wird ausschließlich auf dem Server gezählt (QuestService.Track).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config)

local Quests = {}

export type Reward = {
	coins: number?,
	eggs: { [string]: number }?,
	planetEgg: number?, -- Ei des höchsten freigeschalteten Planeten
	boost: { kind: string, minutes: number }?,
	xp: number?,
	ores: { [string]: number }?,
	boxes: { [string]: number }?,
}

export type Quest = {
	kind: string, -- photo | boss | kill | elite | dig | ore | craft | depth | chest | launch | vault | hatch | upgrade | reach | baselevel | collection | camera | page
	target: string, -- Monster-ID, Seltenheit, Kamera-ID oder "any"
	amount: number,
	progress: number,
	done: boolean,
	text: string,
	reward: Reward,
	chapter: number?,
}

local function q(kind: string, target: string, amount: number, text: string, reward: Reward, chapter: number?): Quest
	return { kind = kind, target = target, amount = amount, progress = 0, done = false, text = text, reward = reward, chapter = chapter }
end

----------------------------------------------------------------------
-- Die Geschichte: „Die Nacht der Risse“
-- Spannungskurve: ruhiger Prolog -> erste Begegnung -> Täuschung -> Jagd -> Finale im Schlund -> Erlösung
----------------------------------------------------------------------
Quests.Story = {
	[0] = {
		title = "Prolog · Heiligabend in Frosthain",
		text = "Seit Opa verschwunden ist, fällt kein Schnee mehr – und nachts kichert etwas unter dem Schneefeld. In der Scheune liegen nur seine Blitzkamera, eine rostige Spitzhacke und ein Zettel: „Ich habe zu tief gegraben. Unter dem Feld liegt meine Mine, und ganz unten schläft etwas, das die Welt von unten aufbeißt. Grab dich hinunter, schmiede dir Werkzeug, halte mit dem Blitz fest, was du siehst. Ich warte am Ende aller Risse.“",
	},
	{
		title = "Kapitel I · Der Frostmond",
		text = "Drei lila Scherben aus dem Eiskeller – und das steinerne Tor hat sich geöffnet. Hinter dem Riss: Opas Fußspuren im Eis und der Frostgeist, der sie bewacht. Unten in der Mine wartet der Schiefer. Mit Kupfer schaffst du ihn.",
	},
	{
		title = "Kapitel II · Die süße Falle",
		text = "Lebkuchenland riecht nach Weihnachten. Genau das ist die Falle. Die Zuckerhexe flüstert vom Glockenläuten tief unter dem Schiefer. Schmiede Eisen – die Glockengruft wartet.",
	},
	{
		title = "Kapitel III · Wo die Glocken brennen",
		text = "Der Krampus-König trägt Opas Laterne und lacht: „Der Wurm frisst eure Welt von unten. Jeder Riss ist ein Biss.“ Unter dem Glutbasalt liegt das Herz der Tiefe. Nur Gold bricht den Frostkern.",
	},
	{
		title = "Kapitel IV · Das Ende aller Weihnacht",
		text = "Der Tiefenwurm ist besiegt, sein Herz glüht in deiner Hand – und es zieht dich zum letzten Riss. Am Schwarzen Nordpol frisst der Schlund das Licht. Dort wartet der Dunkle Weihnachtsmann. Und Opa.",
	},
	{
		title = "Epilog · Der Schnee fällt wieder",
		text = "Der letzte Blitz zerreißt die Dunkelheit. Opa ist frei, und über Frosthain fällt endlich wieder Schnee. Doch manchmal, in klaren Nächten, rumort es tief unten in der Mine …",
	},
}

-- Opas Tagebuchseiten: eine im Dorf, eine versteckt in jeder Dimension
Quests.Pages = {
	{ id = "hub", where = 0, title = "Seite 1 · Die Kamera", text = "Monster hassen Licht. Ein Blitz, und sie stehen still. Aber nur kurz. Lauf immer zum Lichtkreis zurück – dort können sie dir nichts." },
	{ id = "p1", where = 1, title = "Seite 2 · Der Frostmond", text = "Der Schneemann hat sich bewegt. Ich schwöre es. Schau sie an, dann bleiben sie stehen. Die großen schleichen, sobald du wegsiehst." },
	{ id = "p2", where = 2, title = "Seite 3 · Lebkuchenland", text = "Die Hexe hat mir Kekse angeboten. Ich habe abgelehnt. Seitdem folgt mir ein Nussknacker. Er knackt immer noch." },
	{ id = "p3", where = 3, title = "Seite 4 · Die Glocken", text = "Ich habe die Laterne verloren. Ohne Licht bin ich langsam. Sag meinem Enkelkind: Fokus ist alles. Und Laufschuhe." },
	{ id = "p4", where = 4, title = "Seite 5 · Der Schlund", text = "Er hat Weihnachten in das Loch geworfen. Wenn du das liest: Mach ein Foto von ihm. Das ist das Einzige, was er fürchtet." },
}

----------------------------------------------------------------------
-- Opas Funkgerät: der rote Faden. Zu jedem Schritt meldet sich Opa knisternd aus der Tiefe.
----------------------------------------------------------------------
Quests.ChapterNames = {
	[0] = "PROLOG · OPAS MINE",
	[1] = "KAPITEL I · DER FROSTMOND",
	[2] = "KAPITEL II · DIE SÜSSE FALLE",
	[3] = "KAPITEL III · WO DIE GLOCKEN BRENNEN",
	[4] = "KAPITEL IV · DAS ENDE ALLER WEIHNACHT",
	[5] = "EPILOG · DER SCHNEE FÄLLT WIEDER",
}

Quests.TutorialRadio = {
	dig = "Kchh … hörst du mich? Hier ist Opa! Ich stecke tief unten in meiner Mine. Nimm die Spitzhacke und grab dich ins Schneefeld – Schlag für Schlag.",
	ore = "Siehst du das Glitzern? Das sind Erzbrocken. Hau drauf, bis sie zerbrechen. Kupfer leuchtet orange.",
	bank = "Dein Beutel ist kein Tresor! Bring das Erz nach oben, bevor dich da unten etwas erwischt.",
	forge = "Am Amboss im Dorf hab ich früher alles geschmiedet. Mach dir einen Kupfer-Speer. Ohne Waffe gehst du da nicht runter.",
	kill = "Unter der Kruste liegt der Eiskeller. Da hausen Elfen, die nicht mehr lachen. Wenn ein Rufzeichen über ihnen erscheint: ausweichen!",
	pick = "Der Schiefer darunter ist zu hart für meine alte Hacke. Schmied die Kupfer-Spitzhacke. Du brauchst Kohlenaugen vom Spuk-Schneemann.",
	shard = "Die lila Scherben … das sind Splitter der Risse. Drei davon, und das steinerne Tor wacht auf.",
	home = "Geh kurz in die Scheune. Da stehen meine alten Sachen – und dort sind deine Fotos sicher.",
	vault = "Die Monster auf deinen Fotos verdienen dir Münzen. Leer die Kasse am Gartentor!",
	upgrade = "Mit Münzen baust du alles aus. Ein größerer Erzbeutel wäre jetzt nicht schlecht …",
}

-- eine Zeile pro Story-Mission (gleiche Reihenfolge wie Quests.Missions)
Quests.Radio = {
	"Ich hab meine Tagebuchseiten überall verloren. Die erste liegt in der Kirchenruine. Lies sie – da steht, wie man überlebt.",
	"Grab tiefer! Die Frostkruste ist nur die erste Schicht. Darunter fängt meine Mine erst richtig an.",
	"Ohne Speer bist du da unten nur Futter. Kupfer reicht für den Anfang – ab zum Amboss!",
	"Der Eiskeller muss sauber sein, bevor du weiter runter kannst. Fünf Monster. Halt ANGRIFF – und weich aus, wenn sie ausholen!",
	"Hörst du das Kratzen unter dem Schiefer? Das ist ER. Schmied die Kupfer-Spitzhacke, dann komm tiefer.",
	"Es ist kalt hier unten. Und die Biester beißen. Ein Pelzmantel fängt einiges ab.",
	"Das steinerne Tor am Ende des Schneefelds … mit drei Rissscherben öffnet es sich. Dahinter liegt der Frostmond. Da bin ich durchgekommen.",
	"Der Wurm schickt seine Diener durch die Risse. Halt sie mit dem Blitz fest – aber sei schnell, die Großen merken, wenn du sie anvisierst.",
	"Auf dem Frostmond liegt eine meiner Seiten. Ich weiß noch, wie der Schneemann mich angestarrt hat …",
	"Unter dem Eiskeller liegt der Spinnweben-Stollen. Dort hab ich die ersten Bissspuren gesehen. Riesige.",
	"Der Frostgeist bewacht meinen Weg. Er hat meine Spuren im Eis gefressen. Hol sie dir zurück!",
	"Eisen! Nur Eisen bricht den Glutbasalt. Ich spür die Wärme schon durch den Boden …",
	"Der nächste Riss riecht nach Zimt. Lass dich nicht täuschen – Lebkuchenland ist eine Falle.",
	"Im Lebkuchenland hab ich eine Seite verloren, als der Nussknacker mich gejagt hat. Pass auf ihn auf!",
	"Lebkuchen, hart wie Stein. Daraus hab ich mir mal einen Panzer gebaut. Probier's!",
	"Der Nussknacker knackt immer noch. Mach ein Foto von ihm – dann hat er endlich Ruhe.",
	"Meine alte Kamera ist zu langsam für das, was jetzt kommt. Hol dir die Sofortbild-Kamera.",
	"Hörst du die Glocken? Sie läuten unter dem Basalt, in der Glockengruft. Grab dich hin!",
	"Die Zuckerhexe weiß, wo der Wurm schläft. Bezwing sie – dann muss sie reden.",
	"Die Scheune ist dein Zuhause. Bau sie aus, sonst passen die ganzen Monster nicht hinein.",
	"Gold! Nur Gold kratzt den Frostkern an. Und darunter … liegt sein Herz.",
	"Der Krampus hat meine Laterne. Öffne den Riss ins Krampusland – ich hör ihn lachen.",
	"Im Krampusland hab ich meine Laterne verloren. Und eine Seite. Finde sie, bevor er sie frisst.",
	"Die Eisrüstung hält Klauen aus. Du wirst sie brauchen, Kind.",
	"Die mit der Aura sind stärker. Der Wurm füttert sie. Erledige fünf davon – dann wird er nervös.",
	"Der Krampus-König! Er trägt meine Laterne. Hol sie zurück!",
	"Jetzt der Frostkern. Ganz unten. Das Herz der Tiefe. Ich bin … ganz nah.",
	"DA IST ER. Der Tiefenwurm. Er hat Weihnachten von unten aufgefressen. Mach ihn fertig!",
	"Sein Herz glüht in deiner Hand. Es öffnet den letzten Riss. Der Schwarze Nordpol … dort hält man mich fest.",
	"Meine letzte Seite. Ich hab sie für dich geschrieben. Lies sie.",
	"Die Schatten-Rentiere ziehen seinen Schlitten. Fang eins ein – dann kann er nicht fliehen.",
	"Aus dem Tiefenherz kannst du den Sternenmetall-Dreizack schmieden. Die stärkste Waffe, die es gibt.",
	"Der Dunkle Weihnachtsmann. Er hält mich hier fest. Ein Blitz – und es ist vorbei. Ich glaub an dich.",
	"Du hast mich befreit! Der Schnee fällt wieder. Aber da unten rumort es noch … Füll das Fotoalbum, dann wissen wir, was alles in den Rissen lebt.",
}

----------------------------------------------------------------------
-- Tutorial (die ersten Minuten)
----------------------------------------------------------------------
Quests.Tutorial = {
	{ id = "dig", text = "Grabe dich in die Frostkruste", hint = "Geh aufs Schneefeld und halte GRABEN gedrückt (oder tippe mit der Spitzhacke auf den Boden). Jeder Schlag schlägt einen Krater, der immer tiefer wird." },
	{ id = "ore", text = "Sammle 6 Erz in deinem Beutel", hint = "Glitzernde Kristallbrocken sind Erz: orange Kupfer, silbern Eisen, lila Rissscherben. Auf dem Schneefeld liegen schon welche – hau drauf, bis sie zerbrechen." },
	{ id = "bank", text = "Bring dein Erz nach oben", hint = "Erz landet erst im Lager, wenn du oben bist. Klettere hinaus oder nimm den Förderkorb (NACH OBEN)." },
	{ id = "forge", text = "Schmiede den Kupfer-Speer", hint = "Geh zur Schmiede neben dem Schneefeld. 12 Kupfer reichen für den Kupfer-Speer." },
	{ id = "kill", text = "Besiege ein Monster im Eiskeller", hint = "Grab dich durch die Frostkruste, bis du in den Eiskeller fällst. Halte ANGRIFF, wenn ein Monster nah ist." },
	{ id = "pick", text = "Schmiede die Kupfer-Spitzhacke", hint = "15 Kupfer und 2 Kohlenaugen (vom Spuk-Schneemann). Nur damit kommst du durch den Schiefer tiefer." },
	{ id = "shard", text = "Sammle 3 Rissscherben", hint = "Rissscherben sind lila leuchtende Kristallbrocken (auf dem Schneefeld, im Gestein, auf Höhlenböden) und fallen von Monstern. Drei öffnen das Tor." },
	{ id = "home", text = "Kehre zu deiner Scheune zurück", hint = "Tippe unten auf SCHEUNE." },
	{ id = "vault", text = "Leere deine Kasse", hint = "Geh zur Kasse am Gartentor oder tippe auf KASSE LEEREN." },
	{ id = "upgrade", text = "Kaufe dein erstes Upgrade", hint = "Öffne die Spukscheune und kaufe z. B. den Erzbeutel oder den Schleifstein." },
}
Quests.TutorialReward = { coins = 400, eggs = { frost = 1 }, boost = { kind = "coins", minutes = 10 }, xp = 60 } :: Reward

----------------------------------------------------------------------
-- Story-Missionen: feste Reihenfolge, jede gehört zu einem Kapitel
----------------------------------------------------------------------
local regularCount = 0
for _, def in Config.Enemies do
	if not def.eventOnly and def.rarity ~= "Secret" then
		regularCount += 1
	end
end
Quests.RegularCount = regularCount

Quests.Missions = {
	-- Prolog: Opas Mine
	q("page", "hub", 1, "Finde Opas erste Tagebuchseite in der Kirchenruine", { coins = 100, xp = 20 }, 0),
	q("dig", "any", 40, "Grabe 40 Brocken aus der Frostkruste", { coins = 150, xp = 30 }, 0),
	q("craft", "copper_spear", 1, "Schmiede den Kupfer-Speer", { coins = 200, xp = 30 }, 0),
	q("kill", "any", 5, "Besiege 5 Monster im Eiskeller", { coins = 300, xp = 40 }, 0),
	q("craft", "copper_pick", 1, "Schmiede die Kupfer-Spitzhacke", { coins = 350, xp = 40 }, 0),
	q("craft", "fur_coat", 1, "Schmiede den Pelzmantel", { coins = 400, xp = 40 }, 0),
	q("reach", "1", 1, "Öffne mit Rissscherben den Riss zum Frostmond", { coins = 500, xp = 50 }, 0),
	-- Kapitel I: Frostmond & Spinnweben-Stollen
	q("photo", "evil_elf", 2, "Fange 2 Böse Elfen mit der Kamera ein", { coins = 600, xp = 40 }, 1),
	q("page", "p1", 1, "Finde die Tagebuchseite auf dem Frostmond", { coins = 700, xp = 40 }, 1),
	q("depth", "2", 1, "Grab dich bis in den Spinnweben-Stollen", { coins = 900, xp = 60 }, 1),
	q("boss", "frost_wraith", 1, "Bezwinge oder fotografiere den Frostgeist", { coins = 1500, eggs = { frost = 1 }, xp = 100 }, 1),
	q("craft", "iron_pick", 1, "Schmiede die Eisen-Spitzhacke", { coins = 2000, xp = 80 }, 1),
	q("reach", "2", 1, "Öffne den Riss ins Lebkuchenland", { coins = 2500, xp = 80 }, 1),
	-- Kapitel II: Lebkuchenland & Glockengruft
	q("page", "p2", 1, "Finde die Tagebuchseite im Lebkuchenland", { coins = 3000, xp = 80 }, 2),
	q("craft", "ginger_plate", 1, "Schmiede den Lebkuchen-Panzer", { coins = 4000, xp = 100 }, 2),
	q("photo", "nutcracker_zombie", 1, "Fange einen Nussknacker-Zombie mit der Kamera ein", { coins = 6000, xp = 100 }, 2),
	q("camera", "polaroid", 1, "Kaufe die Sofortbild-Kamera", { coins = 3000, xp = 60 }, 2),
	q("depth", "3", 1, "Grab dich bis in die Glockengruft", { coins = 8000, xp = 120 }, 2),
	q("boss", "candy_witch", 1, "Bezwinge oder fotografiere die Zuckerhexe", { coins = 15000, eggs = { ginger = 1 }, xp = 180 }, 2),
	q("baselevel", "any", 3, "Baue deine Scheune auf Stufe 3 aus", { coins = 12000, xp = 80 }, 2),
	q("craft", "gold_pick", 1, "Schmiede die Gold-Spitzhacke", { coins = 20000, xp = 150 }, 2),
	q("reach", "3", 1, "Öffne den Riss ins Krampusland", { coins = 30000, xp = 150 }, 2),
	-- Kapitel III: Krampusland & Herz der Tiefe
	q("page", "p3", 1, "Finde die Tagebuchseite im Krampusland", { coins = 40000, xp = 150 }, 3),
	q("craft", "ice_armor", 1, "Schmiede die Eisrüstung", { coins = 50000, xp = 160 }, 3),
	q("elite", "any", 5, "Besiege 5 Elite-Monster mit Aura", { coins = 60000, eggs = { krampus = 1 }, xp = 200 }, 3),
	q("boss", "krampus_king", 1, "Bezwinge oder fotografiere den Krampus-König", { coins = 120000, eggs = { krampus = 2 }, xp = 300 }, 3),
	q("depth", "4", 1, "Grab dich durch den Frostkern ins Herz der Tiefe", { coins = 150000, xp = 300 }, 3),
	q("boss", "deep_worm", 1, "Besiege den Tiefenwurm", { coins = 250000, eggs = { premium = 1 }, xp = 400 }, 3),
	q("reach", "4", 1, "Öffne mit dem Tiefenherz den Riss zum Schwarzen Nordpol", { coins = 300000, xp = 300 }, 3),
	-- Kapitel IV: Das Ende aller Weihnacht
	q("page", "p4", 1, "Finde Opas letzte Tagebuchseite", { coins = 400000, xp = 300 }, 4),
	q("photo", "shadow_reindeer", 1, "Fange ein Schatten-Rentier mit der Kamera ein", { coins = 700000, xp = 300 }, 4),
	q("craft", "star_trident", 1, "Schmiede den Sternenmetall-Dreizack", { coins = 1000000, xp = 400 }, 4),
	q("boss", "dark_santa", 1, "Bezwinge oder fotografiere den Dunklen Weihnachtsmann", { coins = 3000000, eggs = { premium = 1 }, xp = 700 }, 4),
	q("collection", "any", regularCount, "Vervollständige das Fotoalbum: alle " .. regularCount .. " Monster eingefangen", { coins = 6000000, eggs = { premium = 2 }, xp = 1000 }, 5),
} :: { Quest }

----------------------------------------------------------------------
-- Tägliche & wöchentliche Aufgaben (zufällig, aber für jeden Spieler pro Tag fest)
----------------------------------------------------------------------
local function planetMonsters(index: number): { string }
	local def = Config.Planets[index]
	return if def then def.enemies else Config.Planets[1].enemies
end

local function bossOf(index: number): string
	local def = Config.Planets[index]
	return (def and def.boss) or "frost_wraith"
end

type Template = (maxPlanet: number, rng: Random) -> Quest?

local DailyTemplates: { Template } = {
	function(maxPlanet, rng)
		local planet = rng:NextInteger(1, math.max(1, maxPlanet))
		local list = planetMonsters(planet)
		local id = list[rng:NextInteger(1, #list)]
		local n = rng:NextInteger(3, 6)
		return q("kill", id, n, string.format("Besiege %d× %s", n, Config.Enemies[id].name), { coins = Config.TierCoins(maxPlanet, 250), xp = 25 })
	end,
	function(maxPlanet, rng)
		local n = rng:NextInteger(8, 14)
		return q("kill", "any", n, string.format("Besiege %d Monster", n), { coins = Config.TierCoins(maxPlanet, 200), xp = 25 })
	end,
	function(maxPlanet, rng)
		local n = rng:NextInteger(6, 10)
		n = math.max(2, n // 2)
		return q("photo", "any", n, string.format("Fange %d Monster mit der Kamera ein", n), { coins = Config.TierCoins(maxPlanet, 300), planetEgg = 1, xp = 30 })
	end,
	function(maxPlanet, rng)
		local n = rng:NextInteger(5, 8)
		return q("chest", "any", n, string.format("Öffne %d Truhen", n), { coins = Config.TierCoins(maxPlanet, 250), xp = 25 })
	end,
	function(maxPlanet, rng)
		if maxPlanet < 1 then
			return nil
		end
		local id = bossOf(rng:NextInteger(1, maxPlanet))
		return q("boss", id, 1, "Bezwinge oder fotografiere den Wächter " .. Config.Enemies[id].name, { coins = Config.TierCoins(maxPlanet, 450), planetEgg = 1, xp = 40 })
	end,
	function(maxPlanet, rng)
		local ores = { "copper", "iron", "gold" }
		local id = ores[rng:NextInteger(1, math.clamp(maxPlanet + 1, 1, 3))]
		local n = rng:NextInteger(10, 18)
		return q("ore", id, n, string.format("Baue %d× %s ab", n, Config.Ores[id].name), { coins = Config.TierCoins(maxPlanet, 220), xp = 25 })
	end,
	function(maxPlanet, _rng)
		local amount = Config.TierCoins(maxPlanet, 600)
		return q("vault", "any", amount, "Sammle " .. amount .. " Münzen aus deiner Kasse", { coins = Config.TierCoins(maxPlanet, 250), xp = 20 })
	end,
	function(maxPlanet, rng)
		local n = rng:NextInteger(40, 70)
		return q("dig", "any", n, string.format("Grabe %d Brocken in der Mine", n), { coins = Config.TierCoins(maxPlanet, 200), boost = { kind = "snow", minutes = 5 }, xp = 20 })
	end,
}

local WeeklyTemplates: { Template } = {
	function(maxPlanet, _rng)
		return q("kill", "any", 80, "Besiege 80 Monster", { coins = Config.TierCoins(maxPlanet, 3000), planetEgg = 2, xp = 150 })
	end,
	function(maxPlanet, _rng)
		return q("elite", "any", 8, "Besiege 8 Elite-Monster mit Aura", { coins = Config.TierCoins(maxPlanet, 2500), boost = { kind = "luck", minutes = 15 }, xp = 120 })
	end,
	function(maxPlanet, _rng)
		return q("photo", "Rare", 3, "Fange 3 Rare-Monster (oder besser) mit der Kamera ein", { coins = Config.TierCoins(maxPlanet, 3500), planetEgg = 2, xp = 150 })
	end,
	function(maxPlanet, _rng)
		if maxPlanet < 1 then
			return nil
		end
		return q("boss", "any", 6, "Bezwinge oder fotografiere 6 Wächter", { coins = Config.TierCoins(maxPlanet, 4000), eggs = { premium = 1 }, xp = 200 })
	end,
	function(maxPlanet, _rng)
		return q("chest", "any", 40, "Öffne 40 Truhen", { coins = Config.TierCoins(maxPlanet, 3000), xp = 120 })
	end,
	function(maxPlanet, _rng)
		return q("hatch", "any", 5, "Öffne 5 Eier", { coins = Config.TierCoins(maxPlanet, 2000), xp = 100 })
	end,
}

local function pick(templates: { Template }, count: number, maxPlanet: number, seed: number): { Quest }
	local rng = Random.new(seed)
	local order = {}
	for i = 1, #templates do
		order[i] = i
	end
	for i = #order, 2, -1 do
		local j = rng:NextInteger(1, i)
		order[i], order[j] = order[j], order[i]
	end
	local result = {}
	for _, i in order do
		local quest = templates[i](maxPlanet, rng)
		if quest then
			table.insert(result, quest)
			if #result >= count then
				break
			end
		end
	end
	return result
end

function Quests.DayNumber(t: number): number
	return math.floor(t / 86400)
end

function Quests.WeekNumber(t: number): number
	-- Wochen beginnen am Montag (1.1.1970 war ein Donnerstag)
	return math.floor((t / 86400 + 3) / 7)
end

function Quests.GenerateDaily(userId: number, day: number, maxPlanet: number): { Quest }
	return pick(DailyTemplates, 3, maxPlanet, day * 7919 + userId % 100003)
end

function Quests.GenerateWeekly(userId: number, week: number, maxPlanet: number): { Quest }
	return pick(WeeklyTemplates, 3, maxPlanet, week * 104729 + userId % 100003)
end

-- Fotojagd: wiederholbar ohne Ende (zählt eingefangene Monster)
Quests.BountyAmount = 5
function Quests.BountyReward(maxPlanet: number): Reward
	return { coins = Config.TierCoins(maxPlanet, 350), xp = 30 }
end

----------------------------------------------------------------------
-- Tägliche Login-Belohnung (7-Tage-Zyklus, Serie zählt weiter)
----------------------------------------------------------------------
Quests.LoginRewards = {
	{ text = "Münzen", reward = { coins = 300 } },
	{ text = "2× Erz · 10 Min", reward = { boost = { kind = "snow", minutes = 10 } } },
	{ text = "Dimensions-Ei", reward = { planetEgg = 1 } },
	{ text = "Viele Münzen", reward = { coins = 800 } },
	{ text = "Glück · 10 Min", reward = { boost = { kind = "luck", minutes = 10 } } },
	{ text = "Münzberg", reward = { coins = 1500 } },
	{ text = "Premium-Ei", reward = { eggs = { premium = 1 } } },
} :: { { text: string, reward: Reward } }

return Quests
