-- Config: alle Spielwerte an einer Stelle. Hier kannst du das Balancing ändern.
local Config = {}

Config.GameName = "Snowball to Space: Die Nacht der Risse"
Config.DataStoreName = "SnowballSpace_v3" -- v3: Neustart für alle (neue Mine, neue Story, neues Balancing)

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
	{ id = "pick", name = "Schleifstein", desc = "Spitzhacke schärfen: schneller graben", baseCost = 60, costMult = 1.45, max = 20 },
	{ id = "bag", name = "Erzbeutel", desc = "Mehr Erz tragen, bevor du hoch musst", baseCost = 120, costMult = 1.75, max = 12 },
	{ id = "orelamp", name = "Grubenlampe", desc = "Chance auf doppeltes Erz", baseCost = 150, costMult = 1.55, max = 15 },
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
-- Schleifstein: Faktor auf die Grabkraft der Spitzhacke
function Config.DigPower(pickLevel: number): number
	return 1 + pickLevel * 0.06
end

-- Erzbeutel: so viel Erz trägst du, bevor du zum Förderkorb musst
function Config.BagCapacity(bagLevel: number): number
	return 30 + bagLevel * 15
end

function Config.DoubleOreChance(lampLevel: number): number
	return math.min(0.6, lampLevel * 0.04)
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
	focusBase = 2.7, -- Sekunden für ein Common-Monster ohne Linse
	lensPerLevel = 0.07, -- jede Stufe Fokus-Linse: +7 % Tempo
	rarityFocus = { Common = 1, Uncommon = 1.3, Rare = 1.7, Epic = 2.2, Legendary = 2.8, Mythic = 3.4, Secret = 2.6 },
	bossFocus = 1.4,
	coneDot = 0.68, -- das Monster muss ungefähr vor dir sein
	decay = 1.4, -- Fokus geht verloren, wenn es aus dem Bild läuft
	stunBase = 1.2, -- Sekunden geblendet nach dem Blitz
	stunPerFlash = 0.1,
	-- Jagd-Tempo = dein Lauftempo × Faktor (<1): immer schaffbar, aber knapp
	huntFactor = { Common = 0.8, Uncommon = 0.84, Rare = 0.87, Epic = 0.9, Legendary = 0.92, Mythic = 0.94, Secret = 0.91 },
	noticeDelay = 0.8, -- ab Rare: so schnell bemerkt ein Monster deinen Sucher und greift an
	bossBonus = 0.03,
	catchDistance = 4.5,
	baseCarry = 1, -- Fotos gleichzeitig (Filmrollen +1 je Stufe)
	safeRadius = 18, -- Lichtkreis
	emergencyCooldown = 25, -- Notblitz
	emergencyStun = 2.2,
	emergencyRange = 32,
	creepRange = 45, -- ab Rare: schleichen sich an, wenn du wegschaust
	creepFactor = 0.45,
	watchRange = 38, -- Monster drehen den Kopf zu dir
	-- Einfangen braucht Erfahrung: ab welchem Spielerlevel ein Foto ein Monster wirklich festhält
	captureLevel = { Common = 1, Uncommon = 4, Rare = 8, Epic = 13, Legendary = 17, Mythic = 22, Secret = 10 },
	bossLevelBonus = 3,
}

function Config.CaptureLevel(enemyId: string): number
	local def = Config.Enemies[enemyId]
	local l = Config.Photo.captureLevel[def.rarity] or 1
	if def.boss then
		l += Config.Photo.bossLevelBonus
	end
	return l
end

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
	if id == "pick" then
		return string.format("+%d %% Grabtempo", math.floor((Config.DigPower(level) - 1) * 100 + 0.5))
	elseif id == "bag" then
		return string.format("%d Erz im Beutel", Config.BagCapacity(level))
	elseif id == "orelamp" then
		return string.format("%d %% doppeltes Erz", math.floor(Config.DoubleOreChance(level) * 100 + 0.5))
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
	trophy: string?, -- Trophäe, wenn man es besiegt
}

Config.Enemies = {
	evil_elf = { name = "Böser Elf", style = "elf", speed = 9, coins = 25, income = 2, scale = 1.3, rarity = "Common", trophy = "elf_bell", location = "Frostmond", lore = "Kichert hinter Bäumen. Wer zurückkichert, hört nie wieder auf." },
	haunted_snowman = { name = "Spuk-Schneemann", style = "snowman", speed = 6, coins = 40, income = 4, scale = 1.5, rarity = "Common", trophy = "coal_eye", location = "Frostmond", lore = "Steht immer ein Stück näher, wenn du dich umdrehst." },
	bauble_mimic = { name = "Biss-Kugel", style = "bauble", speed = 10, coins = 90, income = 8, scale = 1.3, rarity = "Uncommon", trophy = "glass_tooth", location = "Frostmond", lore = "Hing jahrelang am Baum und hat nur gewartet. Glänzt am schönsten, kurz bevor sie zuschnappt." },
	frost_wraith = { name = "Frostgeist", style = "wraith", speed = 10, coins = 400, income = 25, scale = 2.2, boss = true, rarity = "Rare", trophy = "frost_veil", location = "Frostmond (Wächter)", lore = "Der Hüter des ersten Risses: ein Knochen-Nikolaus mit Zuckerstangen-Sense. Sein Atem lässt Herzen gefrieren." },

	gingerbread_ghoul = { name = "Lebkuchen-Ghoul", style = "gingerbread", speed = 9, coins = 220, income = 15, scale = 1.5, rarity = "Uncommon", trophy = "icing_chunk", location = "Lebkuchenland", lore = "Riecht nach Zimt. Und nach etwas anderem." },
	nutcracker_zombie = { name = "Nussknacker-Zombie", style = "nutcracker", speed = 7, coins = 330, income = 25, scale = 1.7, rarity = "Rare", trophy = "wood_jaw", location = "Lebkuchenland", lore = "Seine Kiefer knacken keine Nüsse mehr." },
	candy_witch = { name = "Zuckerhexe", style = "witch", speed = 8, coins = 3000, income = 150, scale = 2.4, boss = true, rarity = "Epic", trophy = "sugar_hat", location = "Lebkuchenland (Wächterin)", lore = "Sie baute das Lebkuchenhaus. Opa hat es von innen gesehen." },

	perchta = { name = "Schiach-Percht", style = "perchta", speed = 10, coins = 1100, income = 80, scale = 1.8, rarity = "Rare", trophy = "perchta_bell", location = "Krampusland", lore = "Ihre Glocken läuten nur für dich." },
	krampus = { name = "Krampus", style = "krampus", speed = 9, coins = 1800, income = 150, scale = 2.0, rarity = "Epic", trophy = "krampus_horn", location = "Krampusland & Schwarzer Nordpol", lore = "Er trägt eine Rute und einen leeren Sack. Noch." },
	krampus_king = { name = "Krampus-König", style = "krampus", speed = 9, coins = 25000, income = 1300, scale = 3.2, boss = true, rarity = "Legendary", trophy = "chain_crown", location = "Krampusland (Wächter)", lore = "Krone aus Kettengliedern. Er hat Opas Laterne." },

	shadow_reindeer = { name = "Schatten-Rentier", style = "reindeer", speed = 12, coins = 6000, income = 420, scale = 1.9, rarity = "Legendary", trophy = "shadow_antler", location = "Schwarzer Nordpol", lore = "Zog einst den Schlitten. Jetzt zieht es Schatten." },
	rotten_nikolaus = { name = "Moder-Nikolaus", style = "rotten", speed = 9, coins = 2600, income = 210, scale = 2.1, rarity = "Epic", trophy = "rotten_beard", location = "Schwarzer Nordpol", lore = "Kam jedes Jahr. Dann kam er nicht mehr zurück. Jetzt streckt er die Hände nach Geschenken aus, die es nicht gibt." },
	dark_santa = { name = "Der Dunkle Weihnachtsmann", style = "santa", speed = 8, coins = 120000, income = 5200, scale = 3.6, boss = true, rarity = "Mythic", trophy = "porcelain_mask", location = "Schwarzer Nordpol (Endgegner)", lore = "Unter der Porzellanmaske grinst er immer. Er hat Weihnachten in das Schwarze Loch geworfen." },

	-- Secret: extrem seltene Varianten (Spawn-Chance pro Dimension siehe Config.Planets[...].secrets)
	golden_elf = { name = "Goldener Elf", style = "elf", speed = 12, coins = 2500, income = 80, scale = 1.4, rarity = "Secret", tint = Color3.fromRGB(255, 205, 60), tintMaterial = Enum.Material.Foil, trophy = "golden_bell", location = "Frostmond (sehr selten)", lore = "Glänzt nur, wenn niemand hinsieht." },
	crystal_krampus = { name = "Kristall-Krampus", style = "krampus", speed = 10, coins = 22000, income = 1700, scale = 2.1, rarity = "Secret", tint = Color3.fromRGB(150, 230, 255), tintMaterial = Enum.Material.Glass, trophy = "crystal_horn", location = "Krampusland (sehr selten)", lore = "Man sieht durch ihn hindurch. Er sieht durch dich hindurch." },
	void_wanderer = { name = "Der Schlundwandler", style = "wraith", speed = 11, coins = 15000, income = 900, scale = 2.4, rarity = "Secret", tint = Color3.fromRGB(20, 6, 40), tintMaterial = Enum.Material.Glass, eventOnly = true, trophy = "void_eye", location = "Schwarzes-Loch-Event (Frosthain)", lore = "Fällt aus dem Schlund, wenn er sich öffnet. Hat kein Gesicht. Nur Augen." },

	-- Mine: der Endgegner ganz unten
	deep_worm = { name = "Der Tiefenwurm", style = "worm", speed = 9, coins = 50000, income = 2400, scale = 2.4, boss = true, rarity = "Mythic", trophy = "deep_heart", location = "Mine · Herz der Tiefe (Endgegner)", lore = "Er hat sich durch Opas Mine gefressen und schläft im Frostkern. Wer zu tief gräbt, weckt ihn." },

	-- Event-Monster (nur während eines aktiven Events, siehe Events.luau)
	frost_golem = { name = "Eis-Golem", style = "snowman", speed = 7, coins = 3000, income = 95, scale = 3.0, boss = true, rarity = "Legendary", tint = Color3.fromRGB(120, 200, 255), tintMaterial = Enum.Material.Ice, eventOnly = true, trophy = "golem_core", location = "Weihnachts-Event (Frostmond)", lore = "Gebaut von Kindern, die nie nach Hause kamen." },
	cursed_wichtel = { name = "Fluch-Wichtel", style = "elf", speed = 10, coins = 400, income = 45, scale = 1.3, rarity = "Epic", tint = Color3.fromRGB(150, 20, 40), eventOnly = true, trophy = "curse_cap", location = "Weihnachts-Ei", lore = "Klopft dreimal an. Mach nicht auf." },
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
	required: number, -- benötigte Rissscherben (werden beim Öffnen verbraucht)
	minLevel: number, -- Mindest-Spielerlevel
	needBoss: string?, -- dieser Boss muss einmal besiegt worden sein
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
		required = 3, minLevel = 3,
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
		look = { clock = 0, brightness = 1.56, ambient = Color3.fromRGB(36, 49, 75), outdoor = Color3.fromRGB(59, 80, 119), atmos = Color3.fromRGB(60, 82, 112), decay = Color3.fromRGB(14, 22, 40), density = 0.42, haze = 2.2, glare = 0, tint = Color3.fromRGB(200, 215, 235) },
	},
	{
		name = "Lebkuchenland",
		required = 12, minLevel = 8,
		position = Vector3.new(12000, 0, 0),
		radius = 150,
		groundColor = Color3.fromRGB(96, 56, 34),
		groundMaterial = Enum.Material.Sand,
		planetColor = Color3.fromRGB(120, 70, 40),
		accentColor = Color3.fromRGB(230, 110, 150),
		enemies = { "gingerbread_ghoul", "nutcracker_zombie" },
		boss = "candy_witch",
		maxEnemies = 9,
		secrets = { { id = "golden_elf", chance = 0.006 } },
		chestCoins = 400,
		maxChests = 4,
		jumpPower = 50,
		chestName = "Lebkuchen-Truhe",
		music = 0,
		epithet = "Die süße Falle",
		look = { clock = 23.5, brightness = 1.43, ambient = Color3.fromRGB(72, 39, 44), outdoor = Color3.fromRGB(109, 59, 65), atmos = Color3.fromRGB(120, 62, 70), decay = Color3.fromRGB(40, 10, 20), density = 0.45, haze = 2.4, glare = 0.2, tint = Color3.fromRGB(240, 210, 205) },
	},
	{
		name = "Krampusland",
		required = 30, minLevel = 13,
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
		look = { clock = 0.5, brightness = 1.17, ambient = Color3.fromRGB(78, 28, 20), outdoor = Color3.fromRGB(117, 41, 28), atmos = Color3.fromRGB(110, 34, 20), decay = Color3.fromRGB(40, 6, 2), density = 0.5, haze = 2.8, glare = 0.4, tint = Color3.fromRGB(245, 205, 190) },
	},
	{
		name = "Schwarzer Nordpol",
		required = 70, minLevel = 19, needBoss = "deep_worm",
		position = Vector3.new(24000, 0, 0),
		radius = 160,
		groundColor = Color3.fromRGB(26, 22, 36),
		groundMaterial = Enum.Material.Glacier,
		planetColor = Color3.fromRGB(36, 20, 60),
		accentColor = Color3.fromRGB(160, 70, 255),
		enemies = { "shadow_reindeer", "krampus", "rotten_nikolaus" },
		boss = "dark_santa",
		maxEnemies = 9,
		secrets = { { id = "crystal_krampus", chance = 0.008 } },
		chestCoins = 25000,
		maxChests = 4,
		jumpPower = 50,
		chestName = "Schatten-Truhe",
		music = 0,
		epithet = "Das Ende aller Weihnacht",
		look = { clock = 0, brightness = 1.04, ambient = Color3.fromRGB(33, 20, 57), outdoor = Color3.fromRGB(52, 33, 85), atmos = Color3.fromRGB(34, 16, 56), decay = Color3.fromRGB(6, 0, 16), density = 0.5, haze = 2.6, glare = 0, tint = Color3.fromRGB(215, 200, 240), blackHole = true },
	},
} :: { PlanetDef }

Config.BossRespawnSeconds = 150
Config.ChestRespawnSeconds = 45
Config.CursedChestChance = 0.08

----------------------------------------------------------------------
-- Frosthain (Dorf) / Scheunen
----------------------------------------------------------------------
-- Schneefeld = Deckel der Mine (Zaun liegt knapp außerhalb)
Config.SnowfieldMin = Vector3.new(-66, 0, -154)
Config.SnowfieldMax = Vector3.new(66, 0, -70)
Config.ForgePosition = Vector3.new(26, 0, -50)
Config.PortalPosition = Vector3.new(0, 0, -178)
Config.RampPosition = Config.PortalPosition -- alter Name
Config.PlazaPosition = Vector3.new(0, 0, 0)
Config.HubSafeRadius = 20 -- Lichtkreis am Weihnachtsbaum (Schwarzes-Loch-Event)

Config.PlotSize = 54
Config.MaxPedestals = 20 -- 12 in der Scheune + 8 im Vorgarten
Config.ExtraStorageSlots = 4
-- klare Winternacht: Sterne sichtbar (wenig Dunst), Mondlicht und warme Laternen machen alles erkennbar
Config.EarthLook = { clock = 0.2, brightness = 2.3, ambient = Color3.fromRGB(46, 52, 74), outdoor = Color3.fromRGB(86, 96, 132), atmos = Color3.fromRGB(30, 36, 58), decay = Color3.fromRGB(10, 14, 28), density = 0.16, haze = 0.15, glare = 0, tint = Color3.fromRGB(222, 228, 242) }
-- in der Mine: kein Himmel, die Grubenlampen und deine Stirnlampe sind das Licht
Config.MineLook = { clock = 0, brightness = 0.6, ambient = Color3.fromRGB(44, 42, 50), outdoor = Color3.fromRGB(40, 40, 48), atmos = Color3.fromRGB(16, 14, 20), decay = Color3.fromRGB(6, 5, 8), density = 0.42, haze = 1.2, glare = 0, tint = Color3.fromRGB(235, 225, 215) }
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
	oreMult = 2,
	secretMult = 4,
	creature = "void_wanderer",
}

----------------------------------------------------------------------
-- Spielerlevel (XP aus Fotos, Truhen, Quests)
----------------------------------------------------------------------
function Config.XpForLevel(level: number): number
	return math.floor(50 * level ^ 1.6)
end

Config.Xp = { photo = 14, boss = 60, launch = 5, chest = 3, hatch = 4, page = 40, ore = 1, craft = 20 }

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
-- Mutationen: jedes Monster (Spawn oder Ei) kann mutiert sein. Seltenere Mutation = mehr Einkommen in der Scheune.
-- Gewürfelt wird von der seltensten zur häufigsten; Glück (Boost/Lucky Hatch) verdoppelt jede Chance.
----------------------------------------------------------------------
export type MutationDef = { id: string, name: string, chance: number, mult: number, color: Color3, material: Enum.Material, glow: boolean }
Config.Mutations = {
	{ id = "frosted", name = "Frosted", chance = 1 / 10, mult = 1.5, color = Color3.fromRGB(150, 225, 255), material = Enum.Material.Ice, glow = false },
	{ id = "heated", name = "Heated", chance = 1 / 14, mult = 2, color = Color3.fromRGB(255, 120, 40), material = Enum.Material.CrackedLava, glow = true },
	{ id = "slimy", name = "Slimy", chance = 1 / 20, mult = 2.5, color = Color3.fromRGB(120, 230, 90), material = Enum.Material.Glass, glow = false },
	{ id = "golden", name = "Golden", chance = 1 / 30, mult = 3, color = Color3.fromRGB(255, 205, 60), material = Enum.Material.Foil, glow = true },
	{ id = "nuked", name = "Nuked", chance = 1 / 50, mult = 5, color = Color3.fromRGB(150, 255, 40), material = Enum.Material.Neon, glow = true },
	{ id = "shadow", name = "Shadow", chance = 1 / 90, mult = 8, color = Color3.fromRGB(70, 20, 110), material = Enum.Material.Slate, glow = true },
	{ id = "diamond", name = "Diamond", chance = 1 / 140, mult = 10, color = Color3.fromRGB(170, 250, 255), material = Enum.Material.Glass, glow = true },
	{ id = "rainbow", name = "Rainbow", chance = 1 / 200, mult = 12, color = Color3.fromRGB(255, 90, 200), material = Enum.Material.Neon, glow = true },
	{ id = "galaxy", name = "Galaxy", chance = 1 / 500, mult = 20, color = Color3.fromRGB(90, 70, 255), material = Enum.Material.Neon, glow = true },
	{ id = "celestial", name = "Celestial", chance = 1 / 1500, mult = 40, color = Color3.fromRGB(255, 250, 220), material = Enum.Material.Neon, glow = true },
} :: { MutationDef }
Config.MutationById = {} :: { [string]: MutationDef }
for _, m in Config.Mutations do
	Config.MutationById[m.id] = m
end
Config.RainbowColors = { Color3.fromRGB(255, 70, 70), Color3.fromRGB(255, 170, 40), Color3.fromRGB(255, 240, 60), Color3.fromRGB(80, 230, 90), Color3.fromRGB(60, 170, 255), Color3.fromRGB(170, 90, 255) }

-- roll: Zufallszahl-Funktion (0..1), luck: Faktor (1 = normal). Ergebnis: Mutations-ID oder nil
function Config.RollMutation(roll: () -> number, luck: number): string?
	for i = #Config.Mutations, 1, -1 do
		local m = Config.Mutations[i]
		if roll() < m.chance * luck then
			return m.id
		end
	end
	return nil
end

function Config.MutationMult(mut: string?): number
	local m = mut and Config.MutationById[mut]
	return if m then m.mult else 1
end

function Config.MutatedName(id: string, mut: string?): string
	local def = Config.Enemies[id]
	local m = mut and Config.MutationById[mut]
	local name = if def then def.name else id
	return if m then m.name .. " " .. name else name
end

----------------------------------------------------------------------
-- Lucky Boxen: Glücksboxen mit Münzen, Erz, Eiern, Boosts – und einem Jackpot.
-- Gratis: alle paar Minuten Spielzeit-Geschenk, Erzbrocken, besiegte Monster, Wächter. Kaufbar im Shop (Robux).
----------------------------------------------------------------------
export type BoxLoot = { weight: number, coins: number?, ores: { [string]: number }?, egg: string?, planetEgg: number?, boost: { kind: string, minutes: number }?, box: string?, jackpot: boolean? }
export type BoxDef = { id: string, name: string, color: Color3, icon: string, loot: { BoxLoot } }
Config.Boxes = {
	wood = { id = "wood", name = "Holz-Glücksbox", color = Color3.fromRGB(170, 120, 70), icon = "📦", loot = {
		{ weight = 40, coins = 120 },
		{ weight = 22, ores = { copper = 6, iron = 2 } },
		{ weight = 16, planetEgg = 1 },
		{ weight = 10, boost = { kind = "coins", minutes = 5 } },
		{ weight = 8, boost = { kind = "luck", minutes = 5 } },
		{ weight = 4, box = "silver" },
	} },
	silver = { id = "silver", name = "Silber-Glücksbox", color = Color3.fromRGB(200, 215, 235), icon = "🎁", loot = {
		{ weight = 34, coins = 400 },
		{ weight = 20, ores = { iron = 5, gold = 2, shard = 1 } },
		{ weight = 22, planetEgg = 1 },
		{ weight = 12, boost = { kind = "luck", minutes = 10 } },
		{ weight = 8, egg = "premium" },
		{ weight = 4, box = "gold" },
	} },
	gold = { id = "gold", name = "Gold-Glücksbox", color = Color3.fromRGB(255, 200, 60), icon = "🎁", loot = {
		{ weight = 30, coins = 1500 },
		{ weight = 18, ores = { gold = 5, frost = 3, shard = 3 } },
		{ weight = 22, planetEgg = 2 },
		{ weight = 14, egg = "premium" },
		{ weight = 10, boost = { kind = "luck", minutes = 15 } },
		{ weight = 6, box = "mythic" },
	} },
	mythic = { id = "mythic", name = "Mythische Glücksbox", color = Color3.fromRGB(190, 90, 255), icon = "🔮", loot = {
		{ weight = 30, coins = 6000 },
		{ weight = 25, egg = "premium", planetEgg = 2 },
		{ weight = 20, ores = { frost = 8, shard = 8 } },
		{ weight = 15, boost = { kind = "luck", minutes = 30 } },
		{ weight = 10, jackpot = true, coins = 25000, egg = "premium" },
	} },
} :: { [string]: BoxDef }
Config.BoxOrder = { "wood", "silver", "gold", "mythic" }
Config.BoxDrops = {
	giftMinutes = 8, -- Spielzeit-Geschenk: abwechselnd Glücksbox und Planeten-Ei
	oreNode = { box = "wood", chance = 0.04 },
	kill = { box = "silver", chance = 0.05 },
	elite = { box = "gold", chance = 0.35 },
	boss = { box = "gold", chance = 1 },
	bossMine = { box = "mythic", chance = 0.15 }, -- Wächter tief in der Mine: Chance auf Mythisch
}

----------------------------------------------------------------------
-- Die Mine unter dem Schneefeld: Stufe für Stufe nach unten graben
----------------------------------------------------------------------
export type OreDef = { id: string, name: string, short: string, color: Color3, material: Enum.Material, glow: boolean? }
Config.Ores = {
	copper = { id = "copper", name = "Kupfer", short = "Cu", color = Color3.fromRGB(214, 120, 64), material = Enum.Material.Foil },
	iron = { id = "iron", name = "Eisen", short = "Fe", color = Color3.fromRGB(176, 176, 188), material = Enum.Material.Metal },
	gold = { id = "gold", name = "Gold", short = "Au", color = Color3.fromRGB(255, 204, 64), material = Enum.Material.Foil },
	frost = { id = "frost", name = "Frostkristall", short = "Fk", color = Color3.fromRGB(120, 225, 255), material = Enum.Material.Neon, glow = true },
	shard = { id = "shard", name = "Rissscherbe", short = "Rs", color = Color3.fromRGB(180, 100, 255), material = Enum.Material.Neon, glow = true },
} :: { [string]: OreDef }
Config.OreOrder = { "copper", "iron", "gold", "frost", "shard" }

export type MineLayer = {
	name: string, -- Name der Gesteinsschicht
	cavern: string, -- Name der Höhle darunter
	color: Color3, -- Farbe des Gesteins (Terrain-Materialfarbe)
	material: Enum.Material, -- Terrain-Material der Schicht
	topMaterial: Enum.Material?, -- oberste Voxelreihe (Schnee an der Oberfläche)
	hardness: number, -- Widerstand gegen die Spitzhacke
	tier: number, -- benötigte Spitzhacken-Stufe
	thickness: number, -- Dicke der Gesteinsschicht (Vielfaches von 4)
	cavernHeight: number,
	veins: { [string]: number }, -- Anzahl Erzadern je Erz
	enemies: { string },
	maxEnemies: number,
	boss: string?,
	secrets: { { id: string, chance: number } }?,
	light: Color3,
	-- berechnet:
	top: number?,
	bottom: number?,
	floor: number?,
}

-- Erz steckt als eigenes Terrain-Material im Gestein (sichtbare Adern, die man freigräbt)
Config.OreTerrain = {
	copper = Enum.Material.Sandstone,
	iron = Enum.Material.Limestone,
	gold = Enum.Material.Salt,
	frost = Enum.Material.Ice,
	shard = Enum.Material.CrackedLava,
} :: { [string]: Enum.Material }
Config.OreOfMaterial = {} :: { [Enum.Material]: string }
for id, mat in Config.OreTerrain do
	Config.OreOfMaterial[mat] = id
end

Config.Mine = {
	min = Vector3.new(-64, 0, -152), -- X/Z-Grenzen (Vielfaches von 4 = Terrain-Raster)
	max = Vector3.new(64, 0, -72),
	voxel = 4,
	reach = 17,
	digCooldown = 0.26,
	oreHardness = 1.6, -- Erzadern sind zäher als Gestein
	spill = 0.35, -- (alt)
	digRadius = 3.4, -- Krater-Radius je Schlag (+0,4 je Spitzhacken-Stufe)
	digStrength = 1.8, -- so viel Gestein trägt ein voller Treffer in der Kratermitte ab
	node = {
		hp = { copper = 3, iron = 3.6, gold = 4.2, frost = 4.8, shard = 4.2 },
		yield = { copper = { 3, 5 }, iron = { 2, 4 }, gold = { 2, 3 }, frost = { 2, 3 }, shard = { 1, 2 } },
		hitPower = 2.8, -- Schaden je Schlag = Grabkraft × dieser Wert
		respawn = 110, -- Sekunden, bis ein abgebauter Brocken nachwächst
		surface = { copper = 10, iron = 3, shard = 2 }, -- offen liegende Brocken auf dem Schneefeld
	},
	bedrock = 0, -- berechnet
	regenSeconds = 150, -- Abgebautes wächst nach, wenn niemand in der Nähe ist
	bossHeight = 0.5, -- Bosse sind höchstens halb so hoch wie ihre Höhle
	enemyHeight = 0.38,
	knockoutLoss = 0.5, -- Anteil des Beutels, der beim Umhauen verloren geht (Rettung verhindert das)
	layers = {
		{ name = "Frostkruste", cavern = "Eiskeller", color = Color3.fromRGB(92, 74, 62), material = Enum.Material.Ground, topMaterial = Enum.Material.Snow,
			hardness = 1, tier = 0, thickness = 24, cavernHeight = 20,
			veins = { copper = 30, iron = 6, shard = 5 },
			enemies = { "evil_elf", "haunted_snowman", "bauble_mimic" }, maxEnemies = 5, boss = "frost_wraith",
			secrets = { { id = "golden_elf", chance = 0.02 } }, light = Color3.fromRGB(150, 210, 255) },
		{ name = "Schieferschicht", cavern = "Spinnweben-Stollen", color = Color3.fromRGB(70, 74, 86), material = Enum.Material.Slate,
			hardness = 1.5, tier = 1, thickness = 24, cavernHeight = 20,
			veins = { copper = 12, iron = 26, gold = 5, shard = 6 },
			enemies = { "bauble_mimic", "gingerbread_ghoul", "nutcracker_zombie" }, maxEnemies = 6, boss = "candy_witch",
			secrets = { { id = "golden_elf", chance = 0.02 } }, light = Color3.fromRGB(255, 180, 110) },
		{ name = "Glutbasalt", cavern = "Glockengruft", color = Color3.fromRGB(56, 40, 38), material = Enum.Material.Basalt,
			hardness = 2.1, tier = 2, thickness = 24, cavernHeight = 20,
			veins = { iron = 12, gold = 24, frost = 6, shard = 7 },
			enemies = { "perchta", "krampus", "rotten_nikolaus" }, maxEnemies = 6, boss = "krampus_king",
			secrets = { { id = "crystal_krampus", chance = 0.015 } }, light = Color3.fromRGB(255, 120, 70) },
		{ name = "Frostkern", cavern = "Herz der Tiefe", color = Color3.fromRGB(70, 96, 140), material = Enum.Material.Glacier,
			hardness = 2.8, tier = 3, thickness = 24, cavernHeight = 32,
			veins = { gold = 12, frost = 24, shard = 9 },
			enemies = { "shadow_reindeer", "krampus", "rotten_nikolaus" }, maxEnemies = 4, boss = "deep_worm",
			secrets = { { id = "crystal_krampus", chance = 0.02 } }, light = Color3.fromRGB(160, 120, 255) },
	} :: { MineLayer },
}
do
	local y = 0
	for _, layer in Config.Mine.layers do
		layer.top = y
		layer.bottom = y - layer.thickness
		layer.floor = (layer.bottom :: number) - layer.cavernHeight
		y = layer.floor :: number
	end
	Config.Mine.bedrock = y
end

-- In welcher Gesteinsschicht liegt diese Höhe? (nil = Höhle, Luft oder außerhalb)
function Config.CrustAt(y: number): number?
	for i, layer in Config.Mine.layers do
		if y <= (layer.top :: number) and y > (layer.bottom :: number) then
			return i
		end
	end
	return nil
end

----------------------------------------------------------------------
-- Spitzhacken: die Stufe entscheidet, wie tief du graben kannst
----------------------------------------------------------------------
export type Recipe = { ores: { [string]: number }?, trophies: { [string]: number }?, coins: number? }
export type PickDef = { id: string, name: string, desc: string, tier: number, power: number, level: number, recipe: Recipe, color: Color3, head: Color3 }
Config.Picks = {
	{ id = "old_pick", name = "Opas Spitzhacke", desc = "Rostig, aber sie gräbt sich durch die Frostkruste.", tier = 0, power = 0.3, level = 1, recipe = {}, color = Color3.fromRGB(110, 78, 52), head = Color3.fromRGB(96, 92, 96) },
	{ id = "copper_pick", name = "Kupfer-Spitzhacke", desc = "Schafft den Schiefer unter dem Eiskeller.", tier = 1, power = 0.42, level = 3, recipe = { ores = { copper = 15 }, trophies = { coal_eye = 2 } }, color = Color3.fromRGB(96, 64, 42), head = Color3.fromRGB(214, 120, 64) },
	{ id = "iron_pick", name = "Eisen-Spitzhacke", desc = "Bricht den Glutbasalt der Glockengruft.", tier = 2, power = 0.56, level = 7, recipe = { ores = { iron = 16, copper = 8 }, trophies = { glass_tooth = 2 } }, color = Color3.fromRGB(70, 50, 36), head = Color3.fromRGB(176, 178, 190) },
	{ id = "gold_pick", name = "Gold-Spitzhacke", desc = "Die einzige, die den Frostkern knackt.", tier = 3, power = 0.72, level = 12, recipe = { ores = { gold = 16, iron = 10 }, trophies = { perchta_bell = 2 } }, color = Color3.fromRGB(60, 40, 30), head = Color3.fromRGB(255, 204, 64) },
	{ id = "frost_pick", name = "Frost-Spitzhacke", desc = "Gräbt durch alles wie durch Pulverschnee.", tier = 4, power = 0.95, level = 17, recipe = { ores = { frost = 18, gold = 10 }, trophies = { shadow_antler = 2 } }, color = Color3.fromRGB(40, 50, 70), head = Color3.fromRGB(130, 230, 255) },
} :: { PickDef }
Config.PickById = {} :: { [string]: PickDef }
for _, p in Config.Picks do
	Config.PickById[p.id] = p
end

-- Wie stark trägt ein Schlag einen Voxel ab? (1 = ganz weg)
function Config.DigAmount(pickId: string, sharpenLevel: number, layerIndex: number, isOre: boolean, fast: boolean): number
	local pick = Config.PickById[pickId] or Config.Picks[1]
	local layer = Config.Mine.layers[layerIndex]
	local h = (if layer then layer.hardness else 1) * (if isOre then Config.Mine.oreHardness else 1)
	return pick.power * Config.DigPower(sharpenLevel) * (if fast then 1.5 else 1) / h
end

-- Tiefe (1..n), in der ein Punkt liegt: 0 = Oberfläche/außerhalb
function Config.MineLevelAt(pos: Vector3): number
	local m = Config.Mine
	if pos.X < m.min.X - 2 or pos.X > m.max.X + 2 or pos.Z < m.min.Z - 2 or pos.Z > m.max.Z + 2 then
		return 0
	end
	for i, layer in m.layers do
		if pos.Y < (layer.bottom :: number) + 1 and pos.Y >= (layer.floor :: number) - 2 then
			return i
		end
	end
	return 0
end

function Config.InMineArea(pos: Vector3): boolean
	local m = Config.Mine
	return pos.X > m.min.X - 2 and pos.X < m.max.X + 2 and pos.Z > m.min.Z - 2 and pos.Z < m.max.Z + 2 and pos.Y > (m.bedrock :: number) - 20
end

----------------------------------------------------------------------
-- Trophäen: jedes Monster lässt seine eigene fallen, wenn man es besiegt
----------------------------------------------------------------------
Config.Trophies = {
	elf_bell = { name = "Elfenglöckchen", color = Color3.fromRGB(120, 200, 120) },
	coal_eye = { name = "Kohlenauge", color = Color3.fromRGB(60, 60, 66) },
	glass_tooth = { name = "Glaszahn", color = Color3.fromRGB(220, 80, 90) },
	frost_veil = { name = "Frostschleier", color = Color3.fromRGB(170, 230, 255) },
	icing_chunk = { name = "Zuckerguss-Brocken", color = Color3.fromRGB(240, 220, 200) },
	wood_jaw = { name = "Holzkiefer", color = Color3.fromRGB(150, 90, 50) },
	sugar_hat = { name = "Zuckerhut", color = Color3.fromRGB(255, 140, 190) },
	perchta_bell = { name = "Percht-Glocke", color = Color3.fromRGB(200, 160, 80) },
	krampus_horn = { name = "Krampus-Horn", color = Color3.fromRGB(120, 60, 40) },
	chain_crown = { name = "Kettenkrone", color = Color3.fromRGB(230, 190, 90) },
	shadow_antler = { name = "Schattengeweih", color = Color3.fromRGB(90, 60, 140) },
	rotten_beard = { name = "Moderbart", color = Color3.fromRGB(150, 160, 140) },
	porcelain_mask = { name = "Porzellanmaske", color = Color3.fromRGB(250, 240, 235) },
	golden_bell = { name = "Goldglöckchen", color = Color3.fromRGB(255, 210, 70) },
	crystal_horn = { name = "Kristallhorn", color = Color3.fromRGB(150, 230, 255) },
	void_eye = { name = "Schlundauge", color = Color3.fromRGB(150, 60, 255) },
	golem_core = { name = "Eisherz", color = Color3.fromRGB(120, 200, 255) },
	curse_cap = { name = "Fluchmütze", color = Color3.fromRGB(170, 30, 50) },
	deep_heart = { name = "Tiefenherz", color = Color3.fromRGB(190, 120, 255) },
} :: { [string]: { name: string, color: Color3 } }

----------------------------------------------------------------------
-- Waffen (keine Schwerter) und Rüstungen aus der Schmiede
----------------------------------------------------------------------
export type WeaponDef = {
	id: string,
	name: string,
	desc: string,
	kind: string, -- "melee" | "ranged"
	damage: number,
	range: number,
	arc: number, -- Nahkampf: Mindest-Skalarprodukt zum Ziel (kleiner = breiter)
	splash: number?, -- Fernkampf: Flächenschaden-Radius
	cooldown: number,
	level: number,
	recipe: Recipe,
	color: Color3,
}
Config.Weapons = {
	{ id = "stick", name = "Laternenstab", desc = "Opas alter Stab. Besser als nichts.", kind = "melee", damage = 8, range = 9, arc = 0.35, cooldown = 0.55, level = 1, recipe = {}, color = Color3.fromRGB(150, 110, 70) },
	{ id = "copper_spear", name = "Kupfer-Speer", desc = "Lange Reichweite, schnelle Stiche.", kind = "melee", damage = 15, range = 13, arc = 0.6, cooldown = 0.6, level = 1, recipe = { ores = { copper = 12 } }, color = Color3.fromRGB(214, 120, 64) },
	{ id = "iron_club", name = "Eisen-Keule", desc = "Schwer, breit, trifft mehrere.", kind = "melee", damage = 26, range = 10, arc = 0.2, cooldown = 0.75, level = 4, recipe = { ores = { iron = 14, copper = 6 } }, color = Color3.fromRGB(176, 176, 188) },
	{ id = "ice_crossbow", name = "Eis-Armbrust", desc = "Schießt Eisbolzen auf Abstand.", kind = "ranged", damage = 24, range = 60, arc = 0.9, cooldown = 0.8, level = 7, recipe = { ores = { iron = 10, frost = 3 }, trophies = { coal_eye = 3 } }, color = Color3.fromRGB(150, 220, 255) },
	{ id = "gold_hammer", name = "Gold-Streithammer", desc = "Ein Schlag, der den Boden beben lässt.", kind = "melee", damage = 48, range = 11, arc = 0.1, cooldown = 0.95, level = 10, recipe = { ores = { gold = 16, iron = 10 }, trophies = { wood_jaw = 3 } }, color = Color3.fromRGB(255, 204, 64) },
	{ id = "frost_staff", name = "Frost-Zauberstab", desc = "Frostkugel mit Flächenschaden.", kind = "ranged", damage = 40, range = 70, arc = 0.88, splash = 10, cooldown = 0.9, level = 13, recipe = { ores = { frost = 14, gold = 8 }, trophies = { frost_veil = 1, glass_tooth = 4 } }, color = Color3.fromRGB(120, 225, 255) },
	{ id = "krampus_chain", name = "Krampus-Kette", desc = "Rundumschlag aus Kettengliedern.", kind = "melee", damage = 70, range = 15, arc = -0.2, cooldown = 0.85, level = 17, recipe = { ores = { iron = 24, gold = 10 }, trophies = { krampus_horn = 4, perchta_bell = 4 } }, color = Color3.fromRGB(200, 70, 50) },
	{ id = "star_trident", name = "Sternenmetall-Dreizack", desc = "Geschmiedet aus dem Tiefenherz. Die stärkste Waffe.", kind = "melee", damage = 125, range = 15, arc = 0.35, cooldown = 0.8, level = 22, recipe = { ores = { gold = 30, frost = 20, shard = 10 }, trophies = { deep_heart = 1 } }, color = Color3.fromRGB(190, 140, 255) },
} :: { WeaponDef }
Config.WeaponById = {} :: { [string]: WeaponDef }
for _, w in Config.Weapons do
	Config.WeaponById[w.id] = w
end

export type ArmorDef = { id: string, name: string, desc: string, defense: number, hp: number, level: number, recipe: Recipe, color: Color3, trim: Color3, material: Enum.Material }
Config.Armors = {
	{ id = "fur_coat", name = "Pelzmantel", desc = "Warm und zäh.", defense = 0.1, hp = 20, level = 2, recipe = { ores = { copper = 10 }, trophies = { coal_eye = 3, elf_bell = 3 } }, color = Color3.fromRGB(110, 80, 60), trim = Color3.fromRGB(230, 230, 225), material = Enum.Material.Fabric },
	{ id = "ginger_plate", name = "Lebkuchen-Panzer", desc = "Hart gebacken. Riecht gut.", defense = 0.18, hp = 40, level = 6, recipe = { ores = { iron = 12 }, trophies = { icing_chunk = 5, wood_jaw = 3 } }, color = Color3.fromRGB(150, 90, 50), trim = Color3.fromRGB(250, 240, 230), material = Enum.Material.Sand },
	{ id = "ice_armor", name = "Eisrüstung", desc = "Kalt wie der Frostmond. Monster prallen ab.", defense = 0.28, hp = 70, level = 10, recipe = { ores = { frost = 12, iron = 10 }, trophies = { frost_veil = 1, glass_tooth = 5 } }, color = Color3.fromRGB(150, 220, 255), trim = Color3.fromRGB(230, 250, 255), material = Enum.Material.Ice },
	{ id = "krampus_fur", name = "Krampus-Fell", desc = "Zottelig, schwarz, mit goldenen Hörnern.", defense = 0.38, hp = 110, level = 15, recipe = { ores = { gold = 14 }, trophies = { krampus_horn = 5, perchta_bell = 5 } }, color = Color3.fromRGB(40, 30, 30), trim = Color3.fromRGB(230, 180, 80), material = Enum.Material.Fabric },
	{ id = "aurora_armor", name = "Nordlicht-Rüstung", desc = "Leuchtet wie das Polarlicht. Die beste Rüstung.", defense = 0.5, hp = 170, level = 21, recipe = { ores = { frost = 20, shard = 8 }, trophies = { shadow_antler = 4, rotten_beard = 4, deep_heart = 1 } }, color = Color3.fromRGB(60, 200, 170), trim = Color3.fromRGB(170, 120, 255), material = Enum.Material.Glass },
} :: { ArmorDef }
Config.ArmorById = {} :: { [string]: ArmorDef }
for _, a in Config.Armors do
	Config.ArmorById[a.id] = a
end

----------------------------------------------------------------------
-- Kampf: Monster haben Lebenspunkte, Elite-Monster tragen eine Aura
----------------------------------------------------------------------
Config.Combat = {
	playerHp = 100,
	hp = { Common = 45, Uncommon = 90, Rare = 170, Epic = 320, Legendary = 560, Mythic = 950, Secret = 650 },
	damage = { Common = 7, Uncommon = 10, Rare = 14, Epic = 19, Legendary = 25, Mythic = 32, Secret = 22 },
	killXp = { Common = 10, Uncommon = 16, Rare = 26, Epic = 40, Legendary = 60, Mythic = 90, Secret = 80 },
	shardChance = { Common = 0.06, Uncommon = 0.08, Rare = 0.12, Epic = 0.16, Legendary = 0.25, Mythic = 0.4, Secret = 0.5 },
	trophyChance = 0.55,
	coinShare = 0.25, -- Anteil der Foto-Münzen beim Besiegen (Einfangen bleibt wertvoller)
	bossHp = 5,
	bossDamage = 1.4,
	bossReward = 4,
	eliteChance = 0.08,
	eliteHp = 3,
	eliteDamage = 1.4,
	eliteReward = 3,
	hitCooldown = 1.3,
	windup = 0.65, -- Ausholen vor dem Angriff (sichtbar, man kann noch ausweichen)
	strike = 0.28, -- Sprung nach vorn
	strikeRange = 10, -- ab dieser Nähe holt ein Monster aus
	strikeReach = 5.5, -- so weit trifft der Sprung
	aggroRange = 12, -- in der Mine greifen Monster von selbst an (nur aus der Nähe)
	bossAggro = 18,
	maxHunters = 1, -- so viele Monster jagen dich gleichzeitig (ein Wächter darf einen dazu holen)
	calmAfterHit = 4, -- Sekunden Ruhe nach einem Treffer oder Sieg: niemand greift neu an
	calmAfterKill = 5,
	damageMult = 0.8,
	spawnAway = 34, -- Nachschub erscheint nur so weit weg von Spielern
	refillDelay = 10, -- Sekunden zwischen zwei Nachschub-Monstern pro Gebiet
	giveUpInLight = 2.5,
}

function Config.EnemyHp(enemyId: string, elite: boolean): number
	local def = Config.Enemies[enemyId]
	local c = Config.Combat
	local hp = (c.hp[def.rarity] or 50) * (if def.boss then c.bossHp else 1)
	return math.floor(hp * (if elite then c.eliteHp else 1))
end

function Config.EnemyDamage(enemyId: string, elite: boolean): number
	local def = Config.Enemies[enemyId]
	local c = Config.Combat
	return (c.damage[def.rarity] or 8) * (if def.boss then c.bossDamage else 1) * (if elite then c.eliteDamage else 1)
end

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
