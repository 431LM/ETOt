-- Config: alle Spielwerte an einer Stelle. Hier kannst du das Balancing ändern.
local Config = {}

Config.GameName = "Snowball to Space: Krampus Planets"
Config.DataStoreName = "SnowballSpace_v1"

Config.StartCoins = 100
Config.OfflineEarningsRate = 0.5 -- 50 % des Einkommens, solange man offline ist
Config.OfflineEarningsCapSeconds = 2 * 60 * 60 -- maximal 2 Stunden

----------------------------------------------------------------------
-- Upgrades
----------------------------------------------------------------------
export type UpgradeDef = {
	id: string,
	name: string,
	desc: string,
	icon: string,
	baseCost: number,
	costMult: number,
	max: number,
}

Config.Upgrades = {
	{ id = "growth", name = "Schneewachstum", desc = "Mehr Schnee pro Flocke", icon = "❄️", baseCost = 40, costMult = 1.5, max = 50 },
	{ id = "booster", name = "Raketen-Booster", desc = "Mehr Startkraft an der Rampe", icon = "🚀", baseCost = 120, costMult = 1.55, max = 40 },
	{ id = "sword", name = "Waffenschmiede", desc = "Mehr Schaden mit jeder Waffe", icon = "⚒️", baseCost = 80, costMult = 1.45, max = 60 },
	{ id = "health", name = "Lebkuchen-Rüstung", desc = "Mehr Leben", icon = "🛡️", baseCost = 100, costMult = 1.45, max = 40 },
	{ id = "speed", name = "Schlittschuhe", desc = "Schneller laufen", icon = "⛸️", baseCost = 75, costMult = 1.7, max = 15 },
	{ id = "base", name = "Basis-Ausbau", desc = "Mehr Sockel und Einkommen", icon = "🏰", baseCost = 400, costMult = 2.3, max = 10 },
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
function Config.SnowPerFlake(growthLevel: number): number
	return 1 + growthLevel
end

-- Durchmesser des rollenden Schneeballs (Client nutzt das für den Kamera-Abstand)
function Config.BallDiameter(snow: number): number
	return math.clamp(2 + snow ^ 0.35, 2, 22)
end

-- Wachstumsstufen des Schneeballs: jede Stufe wird sichtbar und hörbar gefeiert
Config.BallTiers = {
	{ diameter = 0, name = "Flocke" },
	{ diameter = 4, name = "Schneekugel" },
	{ diameter = 7, name = "Schneewalze" },
	{ diameter = 11, name = "Lawine" },
	{ diameter = 16, name = "Gletscher" },
	{ diameter = 21, name = "Kosmische Kugel" },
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

function Config.LaunchPower(snow: number, boosterLevel: number): number
	return math.floor(snow * (1 + 0.2 * boosterLevel))
end

function Config.SwordDamage(level: number): number
	return math.floor(12 * 1.15 ^ level)
end

function Config.MaxHealth(level: number): number
	return math.floor(100 * 1.12 ^ level)
end

function Config.WalkSpeed(level: number): number
	return 16 + level * 1.5
end

function Config.BaseSlots(level: number): number
	return 4 + level * 2
end

function Config.BaseIncomeMult(level: number): number
	return 1 + level * 0.25
end

function Config.UpgradeEffectText(id: string, level: number): string
	if id == "growth" then
		return string.format("%d Schnee pro Flocke", Config.SnowPerFlake(level))
	elseif id == "booster" then
		return string.format("x%.1f Startkraft", 1 + 0.2 * level)
	elseif id == "sword" then
		return string.format("%d Grundschaden", Config.SwordDamage(level))
	elseif id == "health" then
		return string.format("%d Leben", Config.MaxHealth(level))
	elseif id == "speed" then
		return string.format("%.1f Tempo", Config.WalkSpeed(level))
	elseif id == "base" then
		return string.format("%d Sockel, x%.2f Einkommen", Config.BaseSlots(level), Config.BaseIncomeMult(level))
	end
	return ""
end

----------------------------------------------------------------------
-- Monster (Horror-Weihnachten)
----------------------------------------------------------------------
export type EnemyDef = {
	name: string,
	style: string,
	hp: number,
	damage: number,
	speed: number,
	coins: number,
	income: number, -- Münzen pro Sekunde in der Basis
	captureChance: number,
	scale: number,
	boss: boolean?,
	rarity: string,
	tint: Color3?, -- Sonderfarbe (Secret-/Event-Varianten)
	tintMaterial: Enum.Material?,
	eventOnly: boolean?,
	location: string, -- Fundort für das Bestiarium
}

Config.Enemies = {
	evil_elf = { name = "Böser Elf", style = "elf", hp = 40, damage = 6, speed = 13, coins = 10, income = 2, captureChance = 0.5, scale = 0.9, rarity = "Common", location = "Frostmond" },
	haunted_snowman = { name = "Spuk-Schneemann", style = "snowman", hp = 75, damage = 9, speed = 10, coins = 18, income = 4, captureChance = 0.4, scale = 1.1, rarity = "Common", location = "Frostmond" },
	frost_wraith = { name = "Frostgeist", style = "wraith", hp = 600, damage = 20, speed = 15, coins = 150, income = 20, captureChance = 0.6, scale = 1.6, boss = true, rarity = "Rare", location = "Frostmond (Boss)" },

	gingerbread_ghoul = { name = "Lebkuchen-Ghoul", style = "gingerbread", hp = 320, damage = 22, speed = 15, coins = 70, income = 15, captureChance = 0.35, scale = 1.0, rarity = "Uncommon", location = "Lebkuchen-Planet" },
	nutcracker_zombie = { name = "Nussknacker-Zombie", style = "nutcracker", hp = 480, damage = 28, speed = 12, coins = 100, income = 25, captureChance = 0.3, scale = 1.2, rarity = "Rare", location = "Lebkuchen-Planet" },
	candy_witch = { name = "Zuckerhexe", style = "witch", hp = 4000, damage = 55, speed = 14, coins = 1200, income = 140, captureChance = 0.75, scale = 1.8, boss = true, rarity = "Epic", location = "Lebkuchen-Planet (Boss)" },

	perchta = { name = "Schiach-Percht", style = "perchta", hp = 1600, damage = 65, speed = 16, coins = 320, income = 80, captureChance = 0.3, scale = 1.2, rarity = "Rare", location = "Krampus-Planet" },
	krampus = { name = "Krampus", style = "krampus", hp = 2500, damage = 90, speed = 14, coins = 520, income = 150, captureChance = 0.25, scale = 1.4, rarity = "Epic", location = "Krampus-Planet & Schwarzer Nordpol" },
	krampus_king = { name = "Krampus-König", style = "krampus", hp = 18000, damage = 150, speed = 13, coins = 7000, income = 1200, captureChance = 1, scale = 2.6, boss = true, rarity = "Legendary", location = "Krampus-Planet (Boss)" },

	shadow_reindeer = { name = "Schatten-Rentier", style = "reindeer", hp = 6500, damage = 170, speed = 20, coins = 1500, income = 400, captureChance = 0.25, scale = 1.3, rarity = "Legendary", location = "Schwarzer Nordpol" },
	dark_santa = { name = "Der Dunkle Weihnachtsmann", style = "santa", hp = 70000, damage = 330, speed = 12, coins = 30000, income = 5000, captureChance = 1, scale = 3.0, boss = true, rarity = "Mythic", location = "Schwarzer Nordpol (Endboss)" },

	-- Secret: extrem seltene Varianten (Spawn-Chance pro Planet siehe Config.Planets[...].secrets)
	golden_elf = { name = "Goldener Elf", style = "elf", hp = 220, damage = 10, speed = 17, coins = 600, income = 75, captureChance = 0.8, scale = 1.0, rarity = "Secret", tint = Color3.fromRGB(255, 205, 60), tintMaterial = Enum.Material.Foil, location = "Frostmond (sehr selten)" },
	crystal_krampus = { name = "Kristall-Krampus", style = "krampus", hp = 9000, damage = 110, speed = 15, coins = 6000, income = 1600, captureChance = 0.6, scale = 1.5, rarity = "Secret", tint = Color3.fromRGB(150, 230, 255), tintMaterial = Enum.Material.Glass, location = "Krampus-Planet (sehr selten)" },

	-- Event-Monster (nur während eines aktiven Events, siehe Events.luau)
	frost_golem = { name = "Eis-Golem", style = "snowman", hp = 3000, damage = 30, speed = 11, coins = 900, income = 90, captureChance = 0.5, scale = 2.4, boss = true, rarity = "Legendary", tint = Color3.fromRGB(120, 200, 255), tintMaterial = Enum.Material.Ice, eventOnly = true, location = "Weihnachts-Event (Frostmond)" },
	cursed_wichtel = { name = "Fluch-Wichtel", style = "elf", hp = 300, damage = 12, speed = 15, coins = 120, income = 45, captureChance = 1, scale = 1.0, rarity = "Epic", tint = Color3.fromRGB(150, 20, 40), eventOnly = true, location = "Weihnachts-Ei" },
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
export type PlanetDef = {
	name: string,
	required: number, -- benötigte Startkraft
	position: Vector3, -- Mitte der Oberfläche
	radius: number,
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
	terrain: Enum.Material,
	terrainColor: Color3,
	secrets: { { id: string, chance: number } }?,
	chestName: string,
	-- Licht, wenn man auf dem Planeten steht (Client)
	ambient: Color3,
	fog: Color3,
	music: number, -- Audio-Asset-ID (0 = keine Musik, siehe README)
	epithet: string, -- Untertitel für die Ankunfts-Inszenierung
	look: any, -- Licht, Nebel und Farbstimmung des Planeten
}

Config.Planets = {
	{
		name = "Frostmond",
		required = 30,
		position = Vector3.new(-700, 1400, -1900),
		radius = 150,
		groundColor = Color3.fromRGB(205, 215, 230),
		groundMaterial = Enum.Material.Slate,
		planetColor = Color3.fromRGB(170, 180, 200),
		accentColor = Color3.fromRGB(120, 200, 255),
		enemies = { "evil_elf", "haunted_snowman" },
		boss = "frost_wraith",
		maxEnemies = 9,
		chestCoins = 45,
		maxChests = 5,
		jumpPower = 85,
		terrain = Enum.Material.Glacier,
		terrainColor = Color3.fromRGB(150, 200, 235),
		secrets = { { id = "golden_elf", chance = 0.008 } },
		chestName = "Eis-Truhe",
		ambient = Color3.fromRGB(150, 175, 215),
		fog = Color3.fromRGB(120, 170, 230),
		music = 0,
		epithet = "Mond der ewigen Stille",
		look = { clock = 0.5, brightness = 2.4, ambient = Color3.fromRGB(80, 110, 165), outdoor = Color3.fromRGB(120, 155, 210), atmos = Color3.fromRGB(150, 200, 245), decay = Color3.fromRGB(40, 70, 140), density = 0.32, haze = 1.6, glare = 0.4, tint = Color3.fromRGB(225, 240, 255), aurora = true },
	},
	{
		name = "Lebkuchen-Planet",
		required = 300,
		position = Vector3.new(450, 1750, -2500),
		radius = 160,
		groundColor = Color3.fromRGB(160, 100, 55),
		groundMaterial = Enum.Material.Sand,
		planetColor = Color3.fromRGB(130, 75, 40),
		accentColor = Color3.fromRGB(255, 120, 200),
		enemies = { "gingerbread_ghoul", "nutcracker_zombie" },
		boss = "candy_witch",
		maxEnemies = 10,
		chestCoins = 300,
		maxChests = 5,
		jumpPower = 60,
		terrain = Enum.Material.Sandstone,
		terrainColor = Color3.fromRGB(170, 105, 55),
		chestName = "Lebkuchen-Truhe",
		ambient = Color3.fromRGB(200, 160, 150),
		fog = Color3.fromRGB(255, 140, 200),
		music = 0,
		epithet = "Die süße Falle",
		look = { clock = 18.1, brightness = 2.2, ambient = Color3.fromRGB(150, 100, 105), outdoor = Color3.fromRGB(190, 130, 140), atmos = Color3.fromRGB(255, 175, 200), decay = Color3.fromRGB(120, 40, 80), density = 0.36, haze = 2, glare = 0.6, tint = Color3.fromRGB(255, 236, 240) },
	},
	{
		name = "Krampus-Planet",
		required = 2000,
		position = Vector3.new(-250, 2150, -3200),
		radius = 170,
		groundColor = Color3.fromRGB(70, 35, 35),
		groundMaterial = Enum.Material.Basalt,
		planetColor = Color3.fromRGB(110, 30, 30),
		accentColor = Color3.fromRGB(255, 80, 20),
		enemies = { "perchta", "krampus" },
		boss = "krampus_king",
		maxEnemies = 10,
		chestCoins = 1800,
		maxChests = 5,
		jumpPower = 55,
		terrain = Enum.Material.CrackedLava,
		terrainColor = Color3.fromRGB(90, 35, 30),
		secrets = { { id = "crystal_krampus", chance = 0.006 } },
		chestName = "Höllen-Truhe",
		ambient = Color3.fromRGB(200, 120, 100),
		fog = Color3.fromRGB(255, 80, 30),
		music = 0,
		epithet = "Wo die Glocken brennen",
		look = { clock = 18.6, brightness = 1.8, ambient = Color3.fromRGB(130, 55, 45), outdoor = Color3.fromRGB(170, 80, 60), atmos = Color3.fromRGB(255, 110, 60), decay = Color3.fromRGB(90, 20, 10), density = 0.45, haze = 2.6, glare = 1, tint = Color3.fromRGB(255, 222, 208) },
	},
	{
		name = "Schwarzer Nordpol",
		required = 10000,
		position = Vector3.new(700, 2650, -3900),
		radius = 180,
		groundColor = Color3.fromRGB(35, 30, 50),
		groundMaterial = Enum.Material.Glacier,
		planetColor = Color3.fromRGB(45, 25, 70),
		accentColor = Color3.fromRGB(170, 60, 255),
		enemies = { "shadow_reindeer", "krampus" },
		boss = "dark_santa",
		maxEnemies = 10,
		chestCoins = 9000,
		maxChests = 5,
		jumpPower = 50,
		terrain = Enum.Material.Basalt,
		terrainColor = Color3.fromRGB(45, 30, 70),
		chestName = "Schatten-Truhe",
		ambient = Color3.fromRGB(150, 120, 200),
		fog = Color3.fromRGB(170, 60, 255),
		music = 0,
		epithet = "Das Ende aller Weihnacht",
		look = { clock = 0, brightness = 1.6, ambient = Color3.fromRGB(60, 45, 100), outdoor = Color3.fromRGB(90, 70, 140), atmos = Color3.fromRGB(70, 40, 120), decay = Color3.fromRGB(10, 0, 30), density = 0.5, haze = 3, glare = 0.2, tint = Color3.fromRGB(222, 208, 255), aurora = true },
	},
} :: { PlanetDef }

Config.BossRespawnSeconds = 120
Config.ChestRespawnSeconds = 40
Config.CursedChestChance = 0.08

----------------------------------------------------------------------
-- Erde / Basis
----------------------------------------------------------------------
Config.SnowfieldMin = Vector3.new(-220, 0, -430)
Config.SnowfieldMax = Vector3.new(220, 0, -110)
Config.MaxFlakes = 80
Config.GoldenFlakeChance = 0.06
Config.GoldenFlakeMult = 10
Config.RampPosition = Vector3.new(0, 0, -480)

Config.PlotSize = 100
Config.MaxPedestals = 28 -- 24 über Basis-Stufen + 4 durch "Extra Monster Storage"
Config.ExtraStorageSlots = 4
Config.EarthLook = { clock = 20.4, brightness = 2.6, ambient = Color3.fromRGB(70, 88, 128), outdoor = Color3.fromRGB(118, 138, 188), atmos = Color3.fromRGB(150, 180, 230), decay = Color3.fromRGB(50, 64, 120), density = 0.26, haze = 1.4, glare = 0.3, tint = Color3.fromRGB(232, 242, 255), aurora = true }
Config.EarthMusic = 0 -- Audio-Asset-ID für die Erde (0 = aus)

----------------------------------------------------------------------
-- Spielerlevel (XP aus Kämpfen, Fängen, Quests)
----------------------------------------------------------------------
function Config.XpForLevel(level: number): number
	return math.floor(40 * level ^ 1.55)
end

Config.Xp = { kill = 2, bossKill = 25, capture = 8, launch = 5, chest = 3, hatch = 4 }

-- Belohnungen skalieren mit dem Fortschritt (höchster Planet), damit Quests nie wertlos werden
Config.TierCoinMult = { [0] = 1, [1] = 1, [2] = 7, [3] = 45, [4] = 260 }
function Config.TierCoins(maxPlanet: number, base: number): number
	return math.floor(base * (Config.TierCoinMult[math.clamp(maxPlanet, 0, 4)] or 1))
end

----------------------------------------------------------------------
-- Eier: was schlüpfen kann (Gewichte). Lucky Hatch / Glücks-Boost erhöhen Rare+ Gewichte.
----------------------------------------------------------------------
export type EggDef = { id: string, name: string, icon: string, color: Color3, pool: { { id: string, weight: number } } }
Config.Eggs = {
	frost = { id = "frost", name = "Frost-Ei", icon = "🥚", color = Color3.fromRGB(150, 210, 255), pool = {
		{ id = "evil_elf", weight = 55 }, { id = "haunted_snowman", weight = 38 }, { id = "frost_wraith", weight = 6 }, { id = "golden_elf", weight = 1 },
	} },
	ginger = { id = "ginger", name = "Lebkuchen-Ei", icon = "🥚", color = Color3.fromRGB(200, 130, 70), pool = {
		{ id = "gingerbread_ghoul", weight = 55 }, { id = "nutcracker_zombie", weight = 38 }, { id = "candy_witch", weight = 7 },
	} },
	krampus = { id = "krampus", name = "Krampus-Ei", icon = "🥚", color = Color3.fromRGB(220, 70, 40), pool = {
		{ id = "perchta", weight = 55 }, { id = "krampus", weight = 37 }, { id = "krampus_king", weight = 7 }, { id = "crystal_krampus", weight = 1 },
	} },
	shadow = { id = "shadow", name = "Schatten-Ei", icon = "🥚", color = Color3.fromRGB(160, 70, 255), pool = {
		{ id = "krampus", weight = 50 }, { id = "shadow_reindeer", weight = 44 }, { id = "dark_santa", weight = 6 },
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
	[1] = "Lichterketten am Zaun",
	[2] = "Laternen am Weg",
	[3] = "Weihnachtsbaum",
	[4] = "Roter Teppich",
	[5] = "Eisskulpturen",
	[6] = "Goldener Zaun",
	[7] = "Funkenfontänen",
	[8] = "Nordlicht-Bogen",
	[9] = "Kristall-Pyramide",
	[10] = "Legendärer Thron-Sockel",
}

return Config
