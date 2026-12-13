--!strict
-- Config: zentrale Spielwerte von ECLIPSE: REALMS OF CHAOS (Client und Server lesen dieselben Zahlen).
local Config = {}

Config.GameName = "ECLIPSE: REALMS OF CHAOS"
Config.Version = "0.1.0"
Config.DataStoreName = "EclipseRealms_v1"
Config.SchemaVersion = 1
Config.AutosaveSeconds = 90

----------------------------------------------------------------------
-- Welt Verdantia
----------------------------------------------------------------------
Config.World = {
	halfSize = 320, -- Spielfeld 640 × 640 Studs
	waterLevel = 2,
	campCenter = Vector3.new(0, 0, 0), -- Y wird beim Bau aus dem Gelände bestimmt
	safeRadius = 55, -- Lager der Wanderer: kein PvP, keine Kreaturen, kein Bauen
	dayMinutes = 14,
	nightMinutes = 6,
	seed = 7319,
}

----------------------------------------------------------------------
-- Spielerwerte
----------------------------------------------------------------------
Config.Stats = {
	health = 100,
	healthPerVitality = 12,
	stamina = 100,
	staminaPerEndurance = 12,
	mana = 50,
	manaPerArcane = 15,
	hunger = 100,
	thirst = 100,
	hungerDecay = 100 / (24 * 60), -- pro Sekunde: in 24 Minuten leer
	thirstDecay = 100 / (17 * 60),
	starveDamage = 1.5, -- pro Sekunde, wenn Hunger oder Durst 0
	regenThreshold = 45, -- über diesem Hunger/Durst heilt man langsam
	healthRegen = 0.6,
	staminaRegen = 22,
	staminaRegenDelay = 0.9,
	manaRegen = 1.2,
	walkSpeed = 16,
	sprintSpeed = 25,
	sprintCost = 11, -- pro Sekunde
	dodgeCost = 22,
	dodgeIFrames = 0.4,
	spawnProtection = 20,
}

function Config.XpForLevel(level: number): number
	return math.floor(80 * level ^ 1.45)
end

Config.MaxLevel = 60
Config.TalentPointsPerLevel = 1

-- Talente (Fähigkeiten): Punkte aus Stufenaufstiegen, jedes Talent hat Ränge
export type TalentDef = { id: string, name: string, desc: string, maxRank: number, minLevel: number }
Config.Talents = {
	{ id = "vitality", name = "Vitalität", desc = "+12 maximale Gesundheit je Rang.", maxRank = 5, minLevel = 1 },
	{ id = "endurance", name = "Ausdauer", desc = "+12 maximale Ausdauer je Rang.", maxRank = 5, minLevel = 1 },
	{ id = "gatherer", name = "Sammler", desc = "+15 % Ertrag beim Abbauen je Rang.", maxRank = 4, minLevel = 2 },
	{ id = "warrior", name = "Kriegerin/Krieger", desc = "+6 % Nahkampfschaden je Rang.", maxRank = 5, minLevel = 3 },
	{ id = "arcane", name = "Arkane Macht", desc = "+15 Mana und +8 % Zauberschaden je Rang.", maxRank = 5, minLevel = 4 },
	{ id = "tamer", name = "Bändiger", desc = "Zähmen geht schneller, eigene Kreaturen +10 % Leben je Rang.", maxRank = 3, minLevel = 5 },
} :: { TalentDef }
Config.TalentById = {} :: { [string]: TalentDef }
for _, t in Config.Talents do
	Config.TalentById[t.id] = t
end

----------------------------------------------------------------------
-- Inventar
----------------------------------------------------------------------
Config.Inventory = {
	slots = 30,
	hotbar = 6, -- die ersten 6 Plätze sind die Schnellleiste
	chestSlots = 24,
}

----------------------------------------------------------------------
-- Kampf
----------------------------------------------------------------------
Config.Combat = {
	coneDot = 0.45, -- Nahkampf: Ziele im Kegel vor dir
	heavyMult = 1.9,
	heavyCooldownMult = 1.5,
	blockReduction = 0.75, -- 75 % weniger Schaden beim Blocken
	blockAngleDot = 0.1, -- Angreifer muss vor dir stehen
	parryWindow = 0.28,
	parryStagger = 1.2,
	blockStaminaPerDamage = 0.8,
	blockDrain = 6, -- Ausdauer pro Sekunde beim Halten
	pvpDamageMult = 0.7, -- Spieler gegen Spieler etwas abgeschwächt
	structureMult = 0.25, -- Waffen gegen Gebäude (Werkzeuge mit passendem Typ: voll)
	deathBagSeconds = 300,
	combatTagSeconds = 12,
}

----------------------------------------------------------------------
-- Zähmung
----------------------------------------------------------------------
Config.Taming = {
	exhaustAt = 0.25, -- unter 25 % Leben bricht eine zähmbare Kreatur erschöpft zusammen
	exhaustSeconds = 45, -- so lange hast du Zeit zum Füttern
	maxTamed = 4,
	followDistance = 7,
	recoverHealth = 0.4,
}

----------------------------------------------------------------------
-- Bauen
----------------------------------------------------------------------
Config.Build = {
	grid = 8, -- Fundament 8 × 8
	wallHeight = 8,
	maxPieces = 220,
	reach = 26,
	protectSeconds = 15 * 60, -- Bauschutz für neu gesetzte Teile
	maxLevels = 3,
}

----------------------------------------------------------------------
-- Ressourcen
----------------------------------------------------------------------
Config.Resources = {
	respawnSeconds = 150,
	reach = 9,
}

Config.RarityColors = {
	Common = Color3.fromRGB(196, 196, 186),
	Uncommon = Color3.fromRGB(110, 205, 120),
	Rare = Color3.fromRGB(90, 160, 255),
	Epic = Color3.fromRGB(190, 110, 255),
	Legendary = Color3.fromRGB(255, 180, 60),
}

return Config
