-- Quests: Tutorial, Missionen, tägliche/wöchentliche Aufgaben, Kopfgeld und Login-Belohnungen.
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
	kind: string, -- kill | boss | capture | golden | flakes | chest | launch | vault | hatch | upgrade | reach | baselevel | collection | weapon
	target: string, -- Monster-ID, Seltenheit, Waffen-ID oder "any"
	amount: number,
	progress: number,
	done: boolean,
	text: string,
	reward: Reward,
}

local function q(kind: string, target: string, amount: number, text: string, reward: Reward): Quest
	return { kind = kind, target = target, amount = amount, progress = 0, done = false, text = text, reward = reward }
end

----------------------------------------------------------------------
-- Tutorial (die ersten 5 Minuten)
----------------------------------------------------------------------
Quests.Tutorial = {
	{ id = "flakes", text = "Sammle 10 Schneeflocken", hint = "Lauf ins Schneefeld und durch die blauen Flocken. Goldene zählen 10-fach!" },
	{ id = "grow", text = "Lass deinen Schneeball wachsen: 30 Startkraft", hint = "Dein Schneeball wird mit jeder Flocke größer. 30 Kraft reichen bis zum Frostmond." },
	{ id = "ramp", text = "Geh zur Startrampe", hint = "Folge dem Pfeil zur rot-weißen Rampe." },
	{ id = "launch", text = "Fliege zum Frostmond", hint = "Tippe auf STARTEN. Dein Schneeball schießt dich ins All!" },
	{ id = "kill", text = "Besiege dein erstes Monster", hint = "Tippe auf ⚔️ oder klicke, um zuzuschlagen. Weich roten Kreisen aus!" },
	{ id = "capture", text = "Fange das Monster ein", hint = "Geh zur leuchtenden Seelenkugel und halte die Taste gedrückt." },
	{ id = "home", text = "Kehre zu deiner Basis zurück", hint = "Tippe unten auf 🏠 Basis." },
	{ id = "pedestal", text = "Sieh dir dein Monster auf dem Sockel an", hint = "Gefangene Monster stellen sich automatisch auf. Jedes verdient Münzen pro Sekunde!" },
	{ id = "vault", text = "Sammle deine ersten passiven Münzen", hint = "Lauf auf den goldenen Tresor oder tippe auf 💰 Einsammeln." },
	{ id = "upgrade", text = "Kaufe dein erstes Upgrade", hint = "Öffne ⬆️ Upgrades und kaufe z. B. Schneewachstum." },
}
Quests.TutorialReward = { coins = 500, eggs = { frost = 1 }, boost = { kind = "coins", minutes = 10 }, xp = 60 } :: Reward

----------------------------------------------------------------------
-- Missionen: feste Reihenfolge, führen durch alle Planeten
----------------------------------------------------------------------
Quests.Missions = {
	q("reach", "1", 1, "Fliege zum Frostmond", { coins = 150, xp = 20 }),
	q("kill", "evil_elf", 10, "Besiege 10 Böse Elfen", { coins = 300, xp = 30 }),
	q("boss", "frost_wraith", 1, "Besiege den Frostgeist", { coins = 600, eggs = { frost = 1 }, xp = 50 }),
	q("capture", "any", 5, "Fange 5 Monster", { coins = 700, xp = 40 }),
	q("weapon", "ice_blade", 1, "Kaufe die Eisklinge", { coins = 500, xp = 40 }),
	q("reach", "2", 1, "Erreiche den Lebkuchen-Planeten", { coins = 1500, xp = 60 }),
	q("kill", "gingerbread_ghoul", 15, "Besiege 15 Lebkuchen-Ghoule", { coins = 3000, xp = 60 }),
	q("chest", "any", 10, "Öffne 10 Truhen", { coins = 3500, eggs = { ginger = 1 }, xp = 60 }),
	q("boss", "candy_witch", 1, "Besiege die Zuckerhexe", { coins = 8000, eggs = { ginger = 1 }, xp = 100 }),
	q("baselevel", "any", 4, "Baue deine Basis auf Stufe 4 aus", { coins = 10000, xp = 80 }),
	q("reach", "3", 1, "Erreiche den Krampus-Planeten", { coins = 20000, xp = 120 }),
	q("kill", "krampus", 20, "Besiege 20 Krampusse", { coins = 60000, xp = 120 }),
	q("capture", "Epic", 1, "Fange ein Epic-Monster (oder besser)", { coins = 80000, eggs = { krampus = 1 }, xp = 150 }),
	q("boss", "krampus_king", 1, "Besiege den Krampus-König", { coins = 150000, eggs = { krampus = 2 }, xp = 200 }),
	q("reach", "4", 1, "Erreiche den Schwarzen Nordpol", { coins = 250000, xp = 250 }),
	q("kill", "shadow_reindeer", 15, "Besiege 15 Schatten-Rentiere", { coins = 600000, xp = 250 }),
	q("boss", "dark_santa", 1, "Besiege den Dunklen Weihnachtsmann", { coins = 2000000, eggs = { premium = 1 }, xp = 500 }),
	q("collection", "any", 11, "Fange alle 11 Planeten-Monster", { coins = 5000000, eggs = { premium = 2 }, xp = 800 }),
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
		local n = rng:NextInteger(10, 20)
		return q("kill", id, n, string.format("Besiege %d× %s", n, Config.Enemies[id].name), { coins = Config.TierCoins(maxPlanet, 250), xp = 25 })
	end,
	function(maxPlanet, rng)
		local n = rng:NextInteger(8, 14)
		return q("golden", "any", n, string.format("Sammle %d goldene Schneeflocken", n), { coins = Config.TierCoins(maxPlanet, 200), xp = 20 })
	end,
	function(maxPlanet, rng)
		local n = rng:NextInteger(3, 5)
		return q("capture", "any", n, string.format("Fange %d Monster", n), { coins = Config.TierCoins(maxPlanet, 300), planetEgg = 1, xp = 30 })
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
		return q("boss", id, 1, "Besiege " .. Config.Enemies[id].name, { coins = Config.TierCoins(maxPlanet, 450), planetEgg = 1, xp = 40 })
	end,
	function(maxPlanet, _rng)
		return q("launch", "any", 3, "Starte 3× mit deinem Schneeball", { coins = Config.TierCoins(maxPlanet, 200), xp = 20 })
	end,
	function(maxPlanet, _rng)
		local amount = Config.TierCoins(maxPlanet, 600)
		return q("vault", "any", amount, "Sammle " .. amount .. " Münzen aus deinem Tresor", { coins = Config.TierCoins(maxPlanet, 250), xp = 20 })
	end,
	function(maxPlanet, rng)
		local n = rng:NextInteger(60, 100)
		return q("flakes", "any", n, string.format("Sammle %d Schneeflocken", n), { coins = Config.TierCoins(maxPlanet, 200), boost = { kind = "snow", minutes = 5 }, xp = 20 })
	end,
}

local WeeklyTemplates: { Template } = {
	function(maxPlanet, _rng)
		return q("kill", "any", 150, "Besiege 150 Monster", { coins = Config.TierCoins(maxPlanet, 3000), planetEgg = 2, xp = 150 })
	end,
	function(maxPlanet, _rng)
		return q("golden", "any", 100, "Sammle 100 goldene Schneeflocken", { coins = Config.TierCoins(maxPlanet, 2500), boost = { kind = "luck", minutes = 15 }, xp = 120 })
	end,
	function(maxPlanet, _rng)
		return q("capture", "Rare", 3, "Fange 3 seltene Monster (Rare oder besser)", { coins = Config.TierCoins(maxPlanet, 3500), planetEgg = 2, xp = 150 })
	end,
	function(maxPlanet, _rng)
		if maxPlanet < 1 then
			return nil
		end
		return q("boss", "any", 10, "Besiege 10 Bosse", { coins = Config.TierCoins(maxPlanet, 4000), eggs = { premium = 1 }, xp = 200 })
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

-- Kopfgeld: wiederholbar ohne Ende
Quests.BountyAmount = 25
function Quests.BountyReward(maxPlanet: number): Reward
	return { coins = Config.TierCoins(maxPlanet, 350), xp = 30 }
end

----------------------------------------------------------------------
-- Tägliche Login-Belohnung (7-Tage-Zyklus, Serie zählt weiter)
----------------------------------------------------------------------
Quests.LoginRewards = {
	{ text = "Münzen", reward = { coins = 300 } },
	{ text = "2× Schnee · 10 Min", reward = { boost = { kind = "snow", minutes = 10 } } },
	{ text = "Planeten-Ei", reward = { planetEgg = 1 } },
	{ text = "Viele Münzen", reward = { coins = 800 } },
	{ text = "Glück · 10 Min", reward = { boost = { kind = "luck", minutes = 10 } } },
	{ text = "Münzberg", reward = { coins = 1500 } },
	{ text = "Premium-Ei", reward = { eggs = { premium = 1 } } },
} :: { { text: string, reward: Reward } }

return Quests
