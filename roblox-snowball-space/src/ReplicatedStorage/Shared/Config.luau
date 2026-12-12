-- Config: alle Spielwerte an einer Stelle. Hier kannst du das Balancing ändern.
local Config = {}

Config.GameName = "Snowball to Space: Krampus Planets"
Config.DataStoreName = "SnowballSpace_v1"

-- Game-Pass-IDs aus dem Creator Hub hier eintragen (0 = deaktiviert)
Config.GamePasses = {
	DoubleCoins = 0,
	DoubleSnow = 0,
}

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
	{ id = "sword", name = "Zuckerstangen-Schwert", desc = "Mehr Schaden gegen Monster", icon = "🗡️", baseCost = 80, costMult = 1.45, max = 60 },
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
		return string.format("%d Schaden", Config.SwordDamage(level))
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
}

Config.Enemies = {
	evil_elf = { name = "Böser Elf", style = "elf", hp = 40, damage = 6, speed = 13, coins = 10, income = 2, captureChance = 0.5, scale = 0.9, rarity = "Gewöhnlich" },
	haunted_snowman = { name = "Spuk-Schneemann", style = "snowman", hp = 75, damage = 9, speed = 10, coins = 18, income = 4, captureChance = 0.4, scale = 1.1, rarity = "Gewöhnlich" },
	frost_wraith = { name = "Frostgeist", style = "wraith", hp = 600, damage = 20, speed = 15, coins = 150, income = 20, captureChance = 0.6, scale = 1.6, boss = true, rarity = "Selten" },

	gingerbread_ghoul = { name = "Lebkuchen-Ghoul", style = "gingerbread", hp = 320, damage = 22, speed = 15, coins = 70, income = 15, captureChance = 0.35, scale = 1.0, rarity = "Ungewöhnlich" },
	nutcracker_zombie = { name = "Nussknacker-Zombie", style = "nutcracker", hp = 480, damage = 28, speed = 12, coins = 100, income = 25, captureChance = 0.3, scale = 1.2, rarity = "Ungewöhnlich" },
	candy_witch = { name = "Zuckerhexe", style = "witch", hp = 4000, damage = 55, speed = 14, coins = 1200, income = 140, captureChance = 0.75, scale = 1.8, boss = true, rarity = "Episch" },

	perchta = { name = "Schiach-Percht", style = "perchta", hp = 1600, damage = 65, speed = 16, coins = 320, income = 80, captureChance = 0.3, scale = 1.2, rarity = "Selten" },
	krampus = { name = "Krampus", style = "krampus", hp = 2500, damage = 90, speed = 14, coins = 520, income = 150, captureChance = 0.25, scale = 1.4, rarity = "Selten" },
	krampus_king = { name = "Krampus-König", style = "krampus", hp = 18000, damage = 150, speed = 13, coins = 7000, income = 1200, captureChance = 1, scale = 2.6, boss = true, rarity = "Legendär" },

	shadow_reindeer = { name = "Schatten-Rentier", style = "reindeer", hp = 6500, damage = 170, speed = 20, coins = 1500, income = 400, captureChance = 0.25, scale = 1.3, rarity = "Episch" },
	dark_santa = { name = "Der Dunkle Weihnachtsmann", style = "santa", hp = 70000, damage = 330, speed = 12, coins = 30000, income = 5000, captureChance = 1, scale = 3.0, boss = true, rarity = "Mythisch" },
} :: { [string]: EnemyDef }

Config.RarityColors = {
	["Gewöhnlich"] = Color3.fromRGB(200, 200, 200),
	["Ungewöhnlich"] = Color3.fromRGB(90, 220, 110),
	["Selten"] = Color3.fromRGB(80, 160, 255),
	["Episch"] = Color3.fromRGB(190, 100, 255),
	["Legendär"] = Color3.fromRGB(255, 190, 40),
	["Mythisch"] = Color3.fromRGB(255, 60, 80),
}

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
Config.MaxPedestals = 24

return Config
