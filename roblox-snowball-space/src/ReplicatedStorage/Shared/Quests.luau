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
}

export type Quest = {
	kind: string, -- photo | boss | kill | elite | dig | ore | craft | chest | launch | vault | hatch | upgrade | reach | baselevel | collection | camera | page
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
		text = "Der Schnee fällt nicht mehr. Opa ist verschwunden – nur seine Blitzkamera und eine Spitzhacke lagen in der Scheune. Auf dem Zettel: „Unter dem Schneefeld liegt meine Mine. Grab tief, schmiede gut. Und was der Blitz festhält, kann nicht mehr fliehen.“",
	},
	{
		title = "Kapitel I · Der erste Riss",
		text = "Hinter dem Tor flüstert der Frostmond. Etwas Kleines kichert zwischen den Bäumen. Fotografiere es – und dann lauf.",
	},
	{
		title = "Kapitel II · Die süße Falle",
		text = "Opas Spuren führen in ein Land aus Lebkuchen. Alles riecht nach Weihnachten. Genau das ist die Falle.",
	},
	{
		title = "Kapitel III · Wo die Glocken brennen",
		text = "Glocken läuten aus dem Feuer. Der Krampus-König trägt Opas Laterne. Er weiß, dass du kommst.",
	},
	{
		title = "Kapitel IV · Das Ende aller Weihnacht",
		text = "Am Schwarzen Nordpol frisst der Schlund das Licht. Dort wartet der Dunkle Weihnachtsmann – und Opa.",
	},
	{
		title = "Epilog · Der Schnee fällt wieder",
		text = "Der letzte Blitz zerreißt die Dunkelheit. Opa ist frei. Doch manchmal, in klaren Nächten, öffnet sich der Schlund erneut …",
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
-- Tutorial (die ersten Minuten)
----------------------------------------------------------------------
Quests.Tutorial = {
	{ id = "dig", text = "Grabe 6 Blöcke im Schneefeld", hint = "Geh ins Schneefeld und tippe GRABEN (oder direkt auf einen Block). Unter dem Schnee liegt Opas Mine." },
	{ id = "ore", text = "Finde 5 Erze", hint = "Blöcke mit farbigen Brocken sind Erz: Kupfer, Eisen, Gold, Frostkristall – und lila Rissscherben." },
	{ id = "forge", text = "Schmiede den Kupfer-Speer", hint = "Geh zur Schmiede am Weg zum Schneefeld. 12 Kupfer reichen für den Kupfer-Speer." },
	{ id = "kill", text = "Besiege ein Monster im Eiskeller", hint = "Grab dich durch die Frostkruste nach unten. Tippe ANGRIFF, wenn ein Monster nah ist. Der Förderkorb bringt dich wieder hoch." },
	{ id = "shard", text = "Sammle 3 Rissscherben", hint = "Rissscherben leuchten lila im Gestein und fallen manchmal von besiegten Monstern. Mit ihnen öffnest du das Tor." },
	{ id = "home", text = "Kehre zu deiner Scheune zurück", hint = "Tippe unten auf SCHEUNE." },
	{ id = "vault", text = "Leere deine Kasse", hint = "Geh zur Kasse am Gartentor oder tippe auf KASSE LEEREN." },
	{ id = "upgrade", text = "Kaufe dein erstes Upgrade", hint = "Öffne die Spukscheune und kaufe z. B. die Spitzhacke oder Laufschuhe." },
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
	q("page", "hub", 1, "Finde Opas erste Tagebuchseite in Frosthain", { coins = 100, xp = 20 }, 0),
	q("dig", "any", 30, "Grabe 30 Blöcke in Opas Mine", { coins = 150, xp = 30 }, 0),
	q("craft", "copper_spear", 1, "Schmiede den Kupfer-Speer", { coins = 200, xp = 30 }, 0),
	q("kill", "any", 5, "Besiege 5 Monster in der Mine", { coins = 300, xp = 40 }, 0),
	q("craft", "fur_coat", 1, "Schmiede den Pelzmantel", { coins = 400, xp = 40 }, 0),
	q("reach", "1", 1, "Öffne mit Rissscherben den Riss zum Frostmond", { coins = 500, xp = 40 }, 1),
	q("photo", "evil_elf", 3, "Fange 3 Böse Elfen mit der Kamera ein", { coins = 600, xp = 40 }, 1),
	q("page", "p1", 1, "Finde die Tagebuchseite auf dem Frostmond", { coins = 700, xp = 40 }, 1),
	q("boss", "frost_wraith", 1, "Bezwinge oder fotografiere den Frostgeist", { coins = 1500, eggs = { frost = 1 }, xp = 100 }, 1),
	q("reach", "2", 1, "Öffne den Riss ins Lebkuchenland", { coins = 2500, xp = 80 }, 2),
	q("page", "p2", 1, "Finde die Tagebuchseite im Lebkuchenland", { coins = 3000, xp = 80 }, 2),
	q("craft", "ice_armor", 1, "Schmiede die Eisrüstung", { coins = 5000, xp = 100 }, 2),
	q("photo", "nutcracker_zombie", 2, "Fange 2 Nussknacker-Zombies mit der Kamera ein", { coins = 6000, xp = 100 }, 2),
	q("camera", "polaroid", 1, "Kaufe die Sofortbild-Kamera", { coins = 3000, xp = 60 }, 2),
	q("boss", "candy_witch", 1, "Bezwinge oder fotografiere die Zuckerhexe", { coins = 15000, eggs = { ginger = 1 }, xp = 180 }, 2),
	q("baselevel", "any", 3, "Baue deine Scheune auf Stufe 3 aus", { coins = 12000, xp = 80 }, 2),
	q("reach", "3", 1, "Öffne den Riss ins Krampusland", { coins = 30000, xp = 150 }, 3),
	q("page", "p3", 1, "Finde die Tagebuchseite im Krampusland", { coins = 40000, xp = 150 }, 3),
	q("elite", "any", 5, "Besiege 5 Elite-Monster mit Aura", { coins = 60000, eggs = { krampus = 1 }, xp = 200 }, 3),
	q("boss", "deep_worm", 1, "Besiege den Tiefenwurm im Herz der Tiefe", { coins = 120000, eggs = { premium = 1 }, xp = 300 }, 3),
	q("boss", "krampus_king", 1, "Bezwinge oder fotografiere den Krampus-König", { coins = 200000, eggs = { krampus = 2 }, xp = 300 }, 3),
	q("reach", "4", 1, "Öffne den Riss zum Schwarzen Nordpol", { coins = 300000, xp = 300 }, 4),
	q("page", "p4", 1, "Finde Opas letzte Tagebuchseite", { coins = 400000, xp = 300 }, 4),
	q("photo", "shadow_reindeer", 2, "Fange 2 Schatten-Rentiere mit der Kamera ein", { coins = 700000, xp = 300 }, 4),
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
		return q("dig", "any", n, string.format("Grabe %d Blöcke", n), { coins = Config.TierCoins(maxPlanet, 200), boost = { kind = "snow", minutes = 5 }, xp = 20 })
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
