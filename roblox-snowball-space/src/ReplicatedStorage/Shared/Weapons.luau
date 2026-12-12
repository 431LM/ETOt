-- Weapons: alle Waffen mit ihren Kampfwerten. Der Grundschaden kommt aus dem Upgrade
-- "Waffenschmiede" (Config.SwordDamage), jede Waffe multipliziert ihn und spielt sich anders.
local Weapons = {}

export type Special = {
	name: string,
	desc: string,
	cooldown: number,
	kind: string, -- "spin" | "nova" | "quake" | "storm" | "chain" | "dash" | "aurora"
	mult: number, -- Schaden als Vielfaches des Waffenschadens
	radius: number,
}

export type WeaponDef = {
	id: string,
	name: string,
	icon: string,
	desc: string,
	strength: string, -- kurze Beschreibung der Besonderheit
	mult: number, -- Schadensmultiplikator
	cooldown: number, -- Sekunden zwischen zwei Schlägen
	range: number,
	arc: number, -- Kegel: Skalarprodukt-Grenze (-1 = rundum, 0.5 = schmal)
	hits: number, -- Treffer pro Schlag (Doppelklingen = 2)
	combo: number, -- Länge der Kombo; der letzte Schlag ist der Finisher
	finisherMult: number,
	finisherRadius: number?, -- Finisher trifft rundum (Hammer)
	critChance: number,
	critMult: number,
	knockback: number,
	stun: number?, -- Sekunden
	slow: number?, -- Sekunden Verlangsamung (Eis)
	execute: number?, -- Bonus-Schaden gegen Gegner unter 30 % Leben
	price: number, -- Münzen (0 = nicht kaufbar)
	requiresPlanet: number,
	source: string, -- "start" | "shop" | "starter" | "drop"
	color: Color3, -- Effekt-/Trail-Farbe
	anim: string, -- "Slash" | "Lunge" (Standard-Werkzeug-Animationen von Roblox)
	special: Special,
}

Weapons.List = {
	{
		id = "candy_cane",
		name = "Zuckerstangen-Schwert",
		icon = "🍭",
		desc = "Die Startwaffe. Ausgewogen und zuverlässig.",
		strength = "3er-Kombo, Finisher ×1,6",
		mult = 1,
		cooldown = 0.45,
		range = 9,
		arc = 0.15,
		hits = 1,
		combo = 3,
		finisherMult = 1.6,
		critChance = 0.05,
		critMult = 2,
		knockback = 2.2,
		price = 0,
		requiresPlanet = 0,
		source = "start",
		color = Color3.fromRGB(255, 80, 90),
		anim = "Slash",
		special = { name = "Zuckerwirbel", desc = "Drehschlag rundum", cooldown = 8, kind = "spin", mult = 2.2, radius = 12 },
	},
	{
		id = "star_cane",
		name = "Sternen-Zuckerstange",
		icon = "🌟",
		desc = "Exklusiv im Starterpaket. Etwas stärker und kritischer als die Startwaffe.",
		strength = "10 % Krit, 3er-Kombo",
		mult = 1.2,
		cooldown = 0.4,
		range = 9.5,
		arc = 0.15,
		hits = 1,
		combo = 3,
		finisherMult = 1.6,
		critChance = 0.1,
		critMult = 2,
		knockback = 2.4,
		price = 0,
		requiresPlanet = 0,
		source = "starter",
		color = Color3.fromRGB(255, 225, 90),
		anim = "Slash",
		special = { name = "Sternenregen", desc = "Drehschlag rundum mit größerem Radius", cooldown = 8, kind = "spin", mult = 2.4, radius = 14 },
	},
	{
		id = "ice_blade",
		name = "Eisklinge",
		icon = "🧊",
		desc = "Sehr schnelle Schläge, Treffer verlangsamen Gegner.",
		strength = "Schnell, verlangsamt, 10 % Krit",
		mult = 0.75,
		cooldown = 0.28,
		range = 8.5,
		arc = 0.2,
		hits = 1,
		combo = 4,
		finisherMult = 1.5,
		critChance = 0.1,
		critMult = 2,
		knockback = 1.2,
		slow = 1.5,
		price = 1500,
		requiresPlanet = 1,
		source = "shop",
		color = Color3.fromRGB(120, 220, 255),
		anim = "Slash",
		special = { name = "Frostnova", desc = "Friert alle Gegner in der Nähe 2,5 s ein", cooldown = 10, kind = "nova", mult = 1.2, radius = 16 },
	},
	{
		id = "ginger_hammer",
		name = "Lebkuchenhammer",
		icon = "🔨",
		desc = "Langsam, aber jeder dritte Schlag trifft rundum und betäubt.",
		strength = "Rundum-Finisher, Betäubung, starker Rückstoß",
		mult = 2.1,
		cooldown = 0.95,
		range = 10,
		arc = 0,
		hits = 1,
		combo = 3,
		finisherMult = 1.8,
		finisherRadius = 12,
		critChance = 0.05,
		critMult = 2,
		knockback = 7,
		stun = 0.6,
		price = 12000,
		requiresPlanet = 2,
		source = "shop",
		color = Color3.fromRGB(230, 150, 70),
		anim = "Lunge",
		special = { name = "Erdbeben", desc = "Großer Bodenschlag, betäubt 1,5 s", cooldown = 12, kind = "quake", mult = 3, radius = 18 },
	},
	{
		id = "frost_twins",
		name = "Frost-Doppelklingen",
		icon = "⚔️",
		desc = "Zwei Klingen, zwei Treffer pro Schlag, lange Kombos.",
		strength = "2 Treffer pro Schlag, 5er-Kombo, 15 % Krit",
		mult = 0.55,
		cooldown = 0.32,
		range = 8,
		arc = 0.25,
		hits = 2,
		combo = 5,
		finisherMult = 2,
		critChance = 0.15,
		critMult = 2,
		knockback = 1,
		price = 60000,
		requiresPlanet = 2,
		source = "shop",
		color = Color3.fromRGB(160, 200, 255),
		anim = "Slash",
		special = { name = "Klingensturm", desc = "6 schnelle Treffer nach vorne", cooldown = 9, kind = "storm", mult = 0.9, radius = 11 },
	},
	{
		id = "krampus_axe",
		name = "Krampus-Axt",
		icon = "🪓",
		desc = "Brutaler Einzelschaden, richtet angeschlagene Gegner hin.",
		strength = "25 % Krit ×2,5 · +100 % Schaden unter 30 % Leben",
		mult = 3.2,
		cooldown = 1.1,
		range = 10,
		arc = 0.35,
		hits = 1,
		combo = 2,
		finisherMult = 1.5,
		critChance = 0.25,
		critMult = 2.5,
		knockback = 4,
		execute = 1,
		price = 400000,
		requiresPlanet = 3,
		source = "shop",
		color = Color3.fromRGB(255, 70, 30),
		anim = "Lunge",
		special = { name = "Kettenwurf", desc = "Trifft alles in einer 34-Stud-Linie", cooldown = 12, kind = "chain", mult = 4, radius = 34 },
	},
	{
		id = "shadow_blade",
		name = "Schattenklinge",
		icon = "🗡️",
		desc = "Springt durch die Schatten direkt zum Gegner.",
		strength = "Schattensprung: Teleport-Angriff mit Unverwundbarkeit",
		mult = 1.5,
		cooldown = 0.4,
		range = 9,
		arc = 0.2,
		hits = 1,
		combo = 4,
		finisherMult = 1.7,
		critChance = 0.15,
		critMult = 2.2,
		knockback = 2,
		price = 2500000,
		requiresPlanet = 4,
		source = "shop",
		color = Color3.fromRGB(170, 60, 255),
		anim = "Slash",
		special = { name = "Schattensprung", desc = "Springt zum nächsten Gegner (bis 28 Studs), ×5 Schaden", cooldown = 10, kind = "dash", mult = 5, radius = 28 },
	},
	{
		id = "aurora_blade",
		name = "Nordlicht-Klinge",
		icon = "🌌",
		desc = "LEGENDÄR. Nur als seltene Beute vom Dunklen Weihnachtsmann (4 %).",
		strength = "Höchster Schaden, Nordlicht-Strahl rundum",
		mult = 2,
		cooldown = 0.4,
		range = 10,
		arc = 0.1,
		hits = 1,
		combo = 4,
		finisherMult = 1.8,
		critChance = 0.2,
		critMult = 2.2,
		knockback = 3,
		price = 0,
		requiresPlanet = 4,
		source = "drop",
		color = Color3.fromRGB(90, 255, 200),
		anim = "Slash",
		special = { name = "Nordlicht-Strahl", desc = "Riesiger Strahl rundum, ×5 Schaden", cooldown = 14, kind = "aurora", mult = 5, radius = 24 },
	},
} :: { WeaponDef }

Weapons.ById = {} :: { [string]: WeaponDef }
for _, w in Weapons.List do
	Weapons.ById[w.id] = w
end

Weapons.Default = "candy_cane"
Weapons.LegendaryDrop = { enemy = "dark_santa", weapon = "aurora_blade", chance = 0.04 }

-- Schaden pro Sekunde (ohne Kombo/Spezial) für die Anzeige im Waffen-Shop
function Weapons.Dps(def: WeaponDef, baseDamage: number): number
	local critFactor = 1 + def.critChance * (def.critMult - 1)
	return baseDamage * def.mult * def.hits * critFactor / def.cooldown
end

-- Waffen-Skins: färben die Klinge um (rein optisch)
export type WeaponSkin = { id: string, name: string, color: Color3?, material: Enum.Material? }
Weapons.Skins = {
	{ id = "none", name = "Standard" },
	{ id = "gold", name = "Gold", color = Color3.fromRGB(255, 200, 50), material = Enum.Material.Foil },
	{ id = "frost", name = "Ewiges Eis", color = Color3.fromRGB(150, 225, 255), material = Enum.Material.Glass },
	{ id = "void", name = "Leere", color = Color3.fromRGB(60, 20, 90), material = Enum.Material.Neon },
} :: { WeaponSkin }
Weapons.SkinById = {} :: { [string]: WeaponSkin }
for _, s in Weapons.Skins do
	Weapons.SkinById[s.id] = s
end

return Weapons
