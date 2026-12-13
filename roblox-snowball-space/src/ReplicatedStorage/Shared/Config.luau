-- Config: alle Spielwerte an einer Stelle. Hier kannst du das Balancing ändern.
local Config = {}

Config.GameName = "Snowball to Space: Die Nacht der Risse"
Config.DataStoreName = "SnowballSpace_v2" -- v2: neues Balancing und Foto-Mechanik, alle starten neu

Config.StartCoins = 60
Config.OfflineEarningsRate = 0.5 -- 50 % des Einkommens, solange man offline ist
Config.OfflineEarningsCapSeconds = 2 * 60 * 60 -- maximal 2 Stunden

----------------------------------------------------------------------
-- Upgrades
----------------------------------------------------------------------
export type UpgradeDef = {
	id: string,
	name: string,
	desc: string,
	baseCost: number,
	costMult: number,
	max: number,
}

Config.Upgrades = {
	{ id = "growth", name = "Schneeschaufel", desc = "Mehr Schnee pro Schneehaufen", baseCost = 60, costMult = 1.32, max = 50 },
	{ id = "booster", name = "Torstein", desc = "Mehr Torkraft, um weitere Risse zu öffnen", baseCost = 150, costMult = 1.4, max = 40 },
	{ id = "lens", name = "Fokus-Linse", desc = "Schneller scharfstellen", baseCost = 120, costMult = 1.45, max = 25 },
	{ id = "flash", name = "Blitzbirne", desc = "Längeres Blenden und mehr Reichweite", baseCost = 140, costMult = 1.45, max = 25 },
	{ id = "speed", name = "Laufschuhe", desc = "Schneller fliehen", baseCost = 100, costMult = 1.6, max = 15 },
	{ id = "film", name = "Filmrollen", desc = "Mehr Fotos auf einmal tragen", baseCost = 600, costMult = 3.2, max = 4 },
	{ id = "base", name = "Scheunen-Ausbau", desc = "Mehr Podeste und Einkommen", baseCost = 400, costMult = 2.3, max = 10 },
} :: { UpgradeDef }

function Config.GetUpgrade(id: string): UpgradeDef?
	for _, def in Config.Upgrades do
		if def.id == id then
			return def
		end
	end
	return nil
end

function Config.UpgradeCost(def: UpgradeDef, level: number): number
	return math.floor(def.baseCost * def.costMult ^ level)
end

-- Formeln
function Config.SnowPerPile(growthLevel: number): number
	return 2 + growthLevel * 2
end
Config.SnowPerFlake = Config.SnowPerPile -- alter Name

-- Durchmesser des rollenden Schneeballs
function Config.BallDiameter(snow: number): number
	return math.clamp(2 + snow ^ 0.3, 2, 18)
end

-- Wachstumsstufen des Schneeballs
Config.BallTiers = {
	{ diameter = 0, name = "Flocke" },
	{ diameter = 4, name = "Schneekugel" },
	{ diameter = 6.5, name = "Schneewalze" },
	{ diameter = 9.5, name = "Lawine" },
	{ diameter = 13, name = "Gletscher" },
	{ diameter = 17, name = "Kosmische Kugel" },
}
function Config.BallTier(snow: number): number
	local d = Config.BallDiameter(snow)
	local tier = 1
	for i, t in Config.BallTiers do
		if d >= t.diameter then
			tier = i
		end
	end
	return tier
end

-- Torkraft: wie weit der Schneeball das Tor aufstößt
function Config.LaunchPower(snow: number, boosterLevel: number): number
	return math.floor(snow * (1 + 0.15 * boosterLevel))
end

function Config.WalkSpeed(level: number): number
	return 16 + level * 1.2
end

function Config.BaseSlots(level: number): number
	return 4 + math.floor(level * 1.2)
end

function Config.BaseIncomeMult(level: number): number
	return 1 + level * 0.25
end

----------------------------------------------------------------------
-- Fotografieren statt Kämpfen
----------------------------------------------------------------------
Config.Photo = {
	range = 40, -- Studs
	rangePerFlash = 1.2,
	focusBase = 1.4, -- Sekunden für ein Common-Monster ohne Linse
	lensPerLevel = 0.07, -- jede Stufe Fokus-Linse: +7 % Tempo
	rarityFocus = { Common = 1, Uncommon = 1.3, Rare = 1.7, Epic = 2.2, Legendary = 2.8, Mythic = 3.4, Secret = 2.6 },
	bossFocus = 1.4,
	coneDot = 0.55, -- das Monster muss ungefähr vor dir sein
	decay = 0.6, -- Fokus geht verloren, wenn es aus dem Bild läuft
	stunBase = 1.6, -- Sekunden geblendet nach dem Blitz
	stunPerFlash = 0.12,
	-- Jagd-Tempo = dein Lauftempo × Faktor (<1): immer schaffbar, aber knapp
	huntFactor = { Common = 0.76, Uncommon = 0.8, Rare = 0.84, Epic = 0.88, Legendary = 0.91, Mythic = 0.94, Secret = 0.9 },
	bossBonus = 0.03,
	catchDistance = 4.5,
	baseCarry = 2, -- Fotos gleichzeitig (Filmrollen +1 je Stufe)
	safeRadius = 18, -- Lichtkreis
	emergencyCooldown = 25, -- Notblitz
	emergencyStun = 2.2,
	emergencyRange = 32,
	creepRange = 45, -- ab Rare: schleichen sich an, wenn du wegschaust
	creepFactor = 0.45,
	watchRange = 38, -- Monster drehen den Kopf zu dir
}

function Config.FocusTime(enemyId: string, lensLevel: number, cameraFocus: number): number
	local def = Config.Enemies[enemyId]
	local r = Config.Photo.rarityFocus[def.rarity] or 1
	if def.boss then
		r *= Config.Photo.bossFocus
	end
	return Config.Photo.focusBase * r / ((1 + lensLevel * Config.Photo.lensPerLevel) * cameraFocus)
end

function Config.StunTime(flashLevel: number, cameraFlash: number): number
	return (Config.Photo.stunBase + flashLevel * Config.Photo.stunPerFlash) * cameraFlash
end

function Config.PhotoRange(flashLevel: number, cameraRange: number): number
	return (Config.Photo.range + flashLevel * Config.Photo.rangePerFlash) * cameraRange
end

function Config.Carry(filmLevel: number): number
	return Config.Photo.baseCarry + filmLevel
end

function Config.UpgradeEffectText(id: string, level: number): string
	if id == "growth" then
		return string.format("%d Schnee pro Haufen", Config.SnowPerPile(level))
	elseif id == "booster" then
		return string.format("x%.2f Torkraft", 1 + 0.15 * level)
	elseif id == "lens" then
		return string.format("+%d %% Fokus-Tempo", math.floor(level * Config.Photo.lensPerLevel * 100 + 0.5))
	elseif id == "flash" then
		return string.format("%.1f s Blenden · %d m", Config.StunTime(level, 1), math.floor(Config.PhotoRange(level, 1)))
	elseif id == "speed" then
		return string.format("%.1f Tempo", Config.WalkSpeed(level))
	elseif id == "film" then
		return string.format("%d Fotos tragen", Config.Carry(level))
	elseif id == "base" then
		return string.format("%d Podeste, x%.2f Einkommen", Config.BaseSlots(level), Config.BaseIncomeMult(level))
	end
	return ""
end

----------------------------------------------------------------------
-- Monster (Horror-Weihnachten)
----------------------------------------------------------------------
export type EnemyDef = {
	name: string,
	style: string,
	speed: number, -- Schlendern
	coins: number, -- Belohnung für ein gerettetes Foto
	income: number, -- Münzen pro Sekunde in der Scheune
	scale: number,
	boss: boolean?,
	rarity: string,
	tint: Color3?, -- Sonderfarbe (Secret-/Event-Varianten)
	tintMaterial: Enum.Material?,
	eventOnly: boolean?,
	location: string, -- Fundort für das Fotoalbum
	lore: string, -- Eintrag in Opas Tagebuch
}

Config.Enemies = {
	evil_elf = { name = "Böser Elf", style = "elf", speed = 9, coins = 25, income = 2, scale = 1.3, rarity = "Common", location = "Frostmond", lore = "Kichert hinter Bäumen. Wer zurückkichert, hört nie wieder auf." },
	haunted_snowman = { name = "Spuk-Schneemann", style = "snowman", speed = 6, coins = 40, income = 4, scale = 1.5, rarity = "Common", location = "Frostmond", lore = "Steht immer ein Stück näher, wenn du dich umdrehst." },
	bauble_mimic = { name = "Biss-Kugel", style = "bauble", speed = 10, coins = 90, income = 8, scale = 1.3, rarity = "Uncommon", location = "Frostmond", lore = "Hing jahrelang am Baum und hat nur gewartet. Glänzt am schönsten, kurz bevor sie zuschnappt." },
	frost_wraith = { name = "Frostgeist", style = "wraith", speed = 10, coins = 400, income = 25, scale = 2.2, boss = true, rarity = "Rare", location = "Frostmond (Wächter)", lore = "Der Hüter des ersten Risses: ein Knochen-Nikolaus mit Zuckerstangen-Sense. Sein Atem lässt Herzen gefrieren." },

	gingerbread_ghoul = { name = "Lebkuchen-Ghoul", style = "gingerbread", speed = 9, coins = 220, income = 15, scale = 1.5, rarity = "Uncommon", location = "Lebkuchenland", lore = "Riecht nach Zimt. Und nach etwas anderem." },
	nutcracker_zombie = { name = "Nussknacker-Zombie", style = "nutcracker", speed = 7, coins = 330, income = 25, scale = 1.7, rarity = "Rare", location = "Lebkuchenland", lore = "Seine Kiefer knacken keine Nüsse mehr." },
	candy_witch = { name = "Zuckerhexe", style = "witch", speed = 8, coins = 3000, income = 150, scale = 2.4, boss = true, rarity = "Epic", location = "Lebkuchenland (Wächterin)", lore = "Sie baute das Lebkuchenhaus. Opa hat es von innen gesehen." },

	perchta = { name = "Schiach-Percht", style = "perchta", speed = 10, coins = 1100, income = 80, scale = 1.8, rarity = "Rare", location = "Krampusland", lore = "Ihre Glocken läuten nur für dich." },
	krampus = { name = "Krampus", style = "krampus", speed = 9, coins = 1800, income = 150, scale = 2.0, rarity = "Epic", location = "Krampusland & Schwarzer Nordpol", lore = "Er trägt eine Rute und einen leeren Sack. Noch." },
	krampus_king = { name = "Krampus-König", style = "krampus", speed = 9, coins = 25000, income = 1300, scale = 3.2, boss = true, rarity = "Legendary", location = "Krampusland (Wächter)", lore = "Krone aus Kettengliedern. Er hat Opas Laterne." },

	shadow_reindeer = { name = "Schatten-Rentier", style = "reindeer", speed = 12, coins = 6000, income = 420, scale = 1.9, rarity = "Legendary", location = "Schwarzer Nordpol", lore = "Zog einst den Schlitten. Jetzt zieht es Schatten." },
	rotten_nikolaus = { name = "Moder-Nikolaus", style = "rotten", speed = 9, coins = 2600, income = 210, scale = 2.1, rarity = "Epic", location = "Schwarzer Nordpol", lore = "Kam jedes Jahr. Dann kam er nicht mehr zurück. Jetzt streckt er die Hände nach Geschenken aus, die es nicht gibt." },
	dark_santa = { name = "Der Dunkle Weihnachtsmann", style = "santa", speed = 8, coins = 120000, income = 5200, scale = 3.6, boss = true, rarity = "Mythic", location = "Schwarzer Nordpol (Endgegner)", lore = "Unter der Porzellanmaske grinst er immer. Er hat Weihnachten in das Schwarze Loch geworfen." },

	-- Secret: extrem seltene Varianten (Spawn-Chance pro Dimension siehe Config.Planets[...].secrets)
	golden_elf = { name = "Goldener Elf", style = "elf", speed = 12, coins = 2500, income = 80, scale = 1.4, rarity = "Secret", tint = Color3.fromRGB(255, 205, 60), tintMaterial = Enum.Material.Foil, location = "Frostmond (sehr selten)", lore = "Glänzt nur, wenn niemand hinsieht." },
	crystal_krampus = { name = "Kristall-Krampus", style = "krampus", speed = 10, coins = 22000, income = 1700, scale = 2.1, rarity = "Secret", tint = Color3.fromRGB(150, 230, 255), tintMaterial = Enum.Material.Glass, location = "Krampusland (sehr selten)", lore = "Man sieht durch ihn hindurch. Er sieht durch dich hindurch." },
	void_wanderer = { name = "Der Schlundwandler", style = "wraith", speed = 11, coins = 15000, income = 900, scale = 2.4, rarity = "Secret", tint = Color3.fromRGB(20, 6, 40), tintMaterial = Enum.Material.Glass, eventOnly = true, location = "Schwarzes-Loch-Event (Frosthain)", lore = "Fällt aus dem Schlund, wenn er sich öffnet. Hat kein Gesicht. Nur Augen." },

	-- Event-Monster (nur während eines aktiven Events, siehe Events.luau)
	frost_golem = { name = "Eis-Golem", style = "snowman", speed = 7, coins = 3000, income = 95, scale = 3.0, boss = true, rarity = "Legendary", tint = Color3.fromRGB(120, 200, 255), tintMaterial = Enum.Material.Ice, eventOnly = true, location = "Weihnachts-Event (Frostmond)", lore = "Gebaut von Kindern, die nie nach Hause kamen." },
	cursed_wichtel = { name = "Fluch-Wichtel", style = "elf", speed = 10, coins = 400, income = 45, scale = 1.3, rarity = "Epic", tint = Color3.fromRGB(150, 20, 40), eventOnly = true, location = "Weihnachts-Ei", lore = "Klopft dreimal an. Mach nicht auf." },
} :: { [string]: EnemyDef }

-- Seltenheiten: Reihenfolge = Wertigkeit. "fx" steuert Effekte in Basis, Fang und Sammlung.
export type RarityDef = { id: string, label: string, color: Color3, order: number, fx: number }
Config.Rarities = {
	-- Farben folgen der Palette „Cosmic Christmas Nightmare“: kalt und ruhig unten, Gold/Rot/Aurora ganz oben
	{ id = "Common", label = "Common", color = Color3.fromRGB(170, 186, 210), order = 1, fx = 0 },
	{ id = "Uncommon", label = "Uncommon", color = Color3.fromRGB(110, 210, 150), order = 2, fx = 0 },
	{ id = "Rare", label = "Rare", color = Color3.fromRGB(96, 200, 255), order = 3, fx = 1 },
	{ id = "Epic", label = "Epic", color = Color3.fromRGB(168, 128, 255), order = 4, fx = 1 },
	{ id = "Legendary", label = "Legendary", color = Color3.fromRGB(240, 200, 110), order = 5, fx = 2 },
	{ id = "Mythic", label = "Mythic", color = Color3.fromRGB(235, 64, 82), order = 6, fx = 3 },
	{ id = "Secret", label = "Secret", color = Color3.fromRGB(130, 255, 214), order = 7, fx = 3 },
} :: { RarityDef }

Config.RarityColors = {} :: { [string]: Color3 }
Config.RarityOrder = {} :: { [string]: number }
Config.RarityFx = {} :: { [string]: number }
for _, r in Config.Rarities do
	Config.RarityColors[r.id] = r.color
	Config.RarityOrder[r.id] = r.order
	Config.RarityFx[r.id] = r.fx
end

----------------------------------------------------------------------
-- Planeten
----------------------------------------------------------------------
-- Dimensionen („Planeten“ im Code): flache, abgeschlossene Welten hinter den Rissen, weit weg vom Dorf.
-- Man sieht sie nie von außen – man kommt nur durch das Tor hinein.
export type PlanetDef = {
	name: string,
	required: number, -- benötigte Torkraft
	position: Vector3, -- Mitte der Fläche
	radius: number, -- halbe Kantenlänge der Fläche
	groundColor: Color3,
	groundMaterial: Enum.Material,
	planetColor: Color3,
	accentColor: Color3,
	enemies: { string },
	boss: string?,
	maxEnemies: number,
	chestCoins: number,
	maxChests: number,
	jumpPower: number,
	secrets: { { id: string, chance: number } }?,
	chestName: string,
	music: number, -- Audio-Asset-ID (0 = keine Musik, siehe README)
	epithet: string,
	look: any, -- Licht, Nebel und Farbstimmung
}

Config.Planets = {
	{
		name = "Frostmond",
		required = 150,
		position = Vector3.new(6000, 0, 0),
		radius = 140,
		groundColor = Color3.fromRGB(150, 165, 185),
		groundMaterial = Enum.Material.Snow,
		planetColor = Color3.fromRGB(120, 140, 170),
		accentColor = Color3.fromRGB(120, 200, 235),
		enemies = { "evil_elf", "haunted_snowman", "bauble_mimic" },
		boss = "frost_wraith",
		maxEnemies = 8,
		chestCoins = 40,
		maxChests = 4,
		jumpPower = 50,
		secrets = { { id = "golden_elf", chance = 0.008 } },
		chestName = "Eis-Truhe",
		music = 0,
		epithet = "Wo das Flüstern unter dem Eis wohnt",
		look = { clock = 0, brightness = 1.2, ambient = Color3.fromRGB(28, 38, 58), outdoor = Color3.fromRGB(46, 62, 92), atmos = Color3.fromRGB(60, 82, 112), decay = Color3.fromRGB(14, 22, 40), density = 0.42, haze = 2.2, glare = 0, tint = Color3.fromRGB(200, 215, 235) },
	},
	{
		name = "Lebkuchenland",
		required = 2500,
		position = Vector3.new(12000, 0, 0),
		radius = 150,
		groundColor = Color3.fromRGB(96, 56, 34),
		groundMaterial = Enum.Material.Sand,
		planetColor = Color3.fromRGB(120, 70, 40),
		accentColor = Color3.fromRGB(230, 110, 150),
		enemies = { "gingerbread_ghoul", "nutcracker_zombie" },
		boss = "candy_witch",
		maxEnemies = 9,
		chestCoins = 400,
		maxChests = 4,
		jumpPower = 50,
		chestName = "Lebkuchen-Truhe",
		music = 0,
		epithet = "Die süße Falle",
		look = { clock = 23.5, brightness = 1.1, ambient = Color3.fromRGB(56, 30, 34), outdoor = Color3.fromRGB(84, 46, 50), atmos = Color3.fromRGB(120, 62, 70), decay = Color3.fromRGB(40, 10, 20), density = 0.45, haze = 2.4, glare = 0.2, tint = Color3.fromRGB(240, 210, 205) },
	},
	{
		name = "Krampusland",
		required = 30000,
		position = Vector3.new(18000, 0, 0),
		radius = 155,
		groundColor = Color3.fromRGB(40, 22, 20),
		groundMaterial = Enum.Material.Basalt,
		planetColor = Color3.fromRGB(90, 24, 20),
		accentColor = Color3.fromRGB(240, 80, 30),
		enemies = { "perchta", "krampus" },
		boss = "krampus_king",
		maxEnemies = 9,
		chestCoins = 3500,
		maxChests = 4,
		jumpPower = 50,
		secrets = { { id = "crystal_krampus", chance = 0.006 } },
		chestName = "Höllen-Truhe",
		music = 0,
		epithet = "Wo die Glocken brennen",
		look = { clock = 0.5, brightness = 0.9, ambient = Color3.fromRGB(60, 22, 16), outdoor = Color3.fromRGB(90, 32, 22), atmos = Color3.fromRGB(110, 34, 20), decay = Color3.fromRGB(40, 6, 2), density = 0.5, haze = 2.8, glare = 0.4, tint = Color3.fromRGB(245, 205, 190) },
	},
	{
		name = "Schwarzer Nordpol",
		required = 250000,
		position = Vector3.new(24000, 0, 0),
		radius = 160,
		groundColor = Color3.fromRGB(26, 22, 36),
		groundMaterial = Enum.Material.Glacier,
		planetColor = Color3.fromRGB(36, 20, 60),
		accentColor = Color3.fromRGB(160, 70, 255),
		enemies = { "shadow_reindeer", "krampus", "rotten_nikolaus" },
		boss = "dark_santa",
		maxEnemies = 9,
		chestCoins = 25000,
		maxChests = 4,
		jumpPower = 50,
		chestName = "Schatten-Truhe",
		music = 0,
		epithet = "Das Ende aller Weihnacht",
		look = { clock = 0, brightness = 0.8, ambient = Color3.fromRGB(26, 16, 44), outdoor = Color3.fromRGB(40, 26, 66), atmos = Color3.fromRGB(34, 16, 56), decay = Color3.fromRGB(6, 0, 16), density = 0.5, haze = 2.6, glare = 0, tint = Color3.fromRGB(215, 200, 240), blackHole = true },
	},
} :: { PlanetDef }

Config.BossRespawnSeconds = 150
Config.ChestRespawnSeconds = 45
Config.CursedChestChance = 0.08

----------------------------------------------------------------------
-- Frosthain (Dorf) / Scheunen
----------------------------------------------------------------------
Config.SnowfieldMin = Vector3.new(-62, 0, -150)
Config.SnowfieldMax = Vector3.new(62, 0, -68)
Config.MaxPiles = 22
Config.MaxFlakes = Config.MaxPiles
Config.GoldenPileChance = 0.06
Config.GoldenFlakeChance = Config.GoldenPileChance
Config.GoldenPileMult = 5
Config.GoldenFlakeMult = Config.GoldenPileMult
Config.PortalPosition = Vector3.new(0, 0, -178)
Config.RampPosition = Config.PortalPosition -- alter Name
Config.PlazaPosition = Vector3.new(0, 0, 0)
Config.HubSafeRadius = 20 -- Lichtkreis am Weihnachtsbaum (Schwarzes-Loch-Event)

Config.PlotSize = 54
Config.MaxPedestals = 20 -- 12 in der Scheune + 8 im Vorgarten
Config.ExtraStorageSlots = 4
Config.EarthLook = { clock = 0, brightness = 1.4, ambient = Color3.fromRGB(22, 26, 40), outdoor = Color3.fromRGB(44, 52, 78), atmos = Color3.fromRGB(26, 30, 46), decay = Color3.fromRGB(8, 10, 20), density = 0.26, haze = 1.2, glare = 0, tint = Color3.fromRGB(210, 218, 235) }
Config.EarthMusic = 0 -- Audio-Asset-ID für das Dorf (0 = aus)

----------------------------------------------------------------------
-- Schwarzes-Loch-Event „Der Schlund“: öffnet sich regelmäßig über Frosthain
----------------------------------------------------------------------
Config.BlackHole = {
	firstAfter = 5 * 60, -- Sekunden nach Serverstart
	every = 18 * 60,
	duration = 4 * 60,
	warning = 30, -- Sekunden Vorwarnung (Himmel bebt)
	position = Vector3.new(60, 330, -620),
	size = 420, -- Durchmesser der Erscheinung in Studs
	snowMult = 2,
	secretMult = 4,
	creature = "void_wanderer",
}

----------------------------------------------------------------------
-- Spielerlevel (XP aus Fotos, Truhen, Quests)
----------------------------------------------------------------------
function Config.XpForLevel(level: number): number
	return math.floor(50 * level ^ 1.6)
end

Config.Xp = { photo = 10, boss = 60, launch = 5, chest = 3, hatch = 4, page = 40 }

-- Belohnungen skalieren mit dem Fortschritt (höchster Planet), damit Quests nie wertlos werden
Config.TierCoinMult = { [0] = 1, [1] = 1, [2] = 9, [3] = 80, [4] = 600 }
function Config.TierCoins(maxPlanet: number, base: number): number
	return math.floor(base * (Config.TierCoinMult[math.clamp(maxPlanet, 0, 4)] or 1))
end

----------------------------------------------------------------------
-- Eier: was schlüpfen kann (Gewichte). Lucky Hatch / Glücks-Boost erhöhen Rare+ Gewichte.
----------------------------------------------------------------------
export type EggDef = { id: string, name: string, icon: string, color: Color3, pool: { { id: string, weight: number } } }
Config.Eggs = {
	frost = { id = "frost", name = "Frost-Ei", icon = "🥚", color = Color3.fromRGB(150, 210, 255), pool = {
		{ id = "evil_elf", weight = 45 }, { id = "haunted_snowman", weight = 30 }, { id = "bauble_mimic", weight = 18 }, { id = "frost_wraith", weight = 6 }, { id = "golden_elf", weight = 1 },
	} },
	ginger = { id = "ginger", name = "Lebkuchen-Ei", icon = "🥚", color = Color3.fromRGB(200, 130, 70), pool = {
		{ id = "gingerbread_ghoul", weight = 55 }, { id = "nutcracker_zombie", weight = 38 }, { id = "candy_witch", weight = 7 },
	} },
	krampus = { id = "krampus", name = "Krampus-Ei", icon = "🥚", color = Color3.fromRGB(220, 70, 40), pool = {
		{ id = "perchta", weight = 55 }, { id = "krampus", weight = 37 }, { id = "krampus_king", weight = 7 }, { id = "crystal_krampus", weight = 1 },
	} },
	shadow = { id = "shadow", name = "Schatten-Ei", icon = "🥚", color = Color3.fromRGB(160, 70, 255), pool = {
		{ id = "krampus", weight = 40 }, { id = "rotten_nikolaus", weight = 30 }, { id = "shadow_reindeer", weight = 24 }, { id = "dark_santa", weight = 6 },
	} },
	premium = { id = "premium", name = "Premium-Ei", icon = "💎", color = Color3.fromRGB(80, 255, 230), pool = {
		-- wird beim Öffnen auf die freigeschalteten Planeten begrenzt (siehe EggService)
		{ id = "frost_wraith", weight = 30 }, { id = "candy_witch", weight = 25 }, { id = "krampus", weight = 20 }, { id = "shadow_reindeer", weight = 12 },
		{ id = "krampus_king", weight = 7 }, { id = "golden_elf", weight = 4 }, { id = "crystal_krampus", weight = 1.5 }, { id = "dark_santa", weight = 0.5 },
	} },
	christmas = { id = "christmas", name = "Weihnachts-Ei", icon = "🎄", color = Color3.fromRGB(255, 70, 90), pool = {
		{ id = "cursed_wichtel", weight = 70 }, { id = "frost_golem", weight = 25 }, { id = "golden_elf", weight = 5 },
	} },
} :: { [string]: EggDef }
Config.EggOrder = { "frost", "ginger", "krampus", "shadow", "premium", "christmas" }
Config.PlanetEgg = { "frost", "ginger", "krampus", "shadow" } -- Ei aus Truhen je Planet
Config.LuckRareBonus = 2 -- Rare+ Gewichte ×2 mit Lucky Hatch oder Glücks-Boost (beides: ×4)

----------------------------------------------------------------------
-- Basis-Dekoration: wird mit jeder Basis-Stufe sichtbar ausgebaut
----------------------------------------------------------------------
Config.BaseDecorText = {
	[1] = "Kürbislaternen am Zaun",
	[2] = "Laternen am Weg",
	[3] = "Vogelscheuche",
	[4] = "Kerzen in den Fenstern",
	[5] = "Rabenschwarm",
	[6] = "Eiserner Zaun",
	[7] = "Irrlichter",
	[8] = "Geisterlicht-Bogen",
	[9] = "Kristall-Grabsteine",
	[10] = "Glockenturm",
}

return Config
