--!strict
-- Kreaturen: modulare Definitionen. Die KI (CreatureService) liest nur diese Werte.
-- behavior: "passive" (flieht), "aggressive" (greift in aggroRange an), "territorial" (nur nahe an seinem Revier)
local Creatures = {}

export type Drop = { id: string, min: number, max: number, chance: number }
export type CreatureDef = {
	id: string,
	name: string,
	rarity: string,
	element: string,
	traits: { string },
	health: number,
	damage: number,
	speed: number,
	runSpeed: number,
	stamina: number,
	hungerRate: number, -- gezähmt: Hunger pro Minute
	behavior: string,
	aggroRange: number,
	attackRange: number,
	windup: number,
	attackCooldown: number,
	ranged: boolean?,
	fleeAt: number?, -- Anteil Leben, ab dem es flieht
	nightOnly: boolean?,
	xp: number,
	drops: { Drop },
	tameFood: string?, -- nil = nicht zähmbar
	tameFeeds: number?,
	rideable: boolean?,
	rideSpeed: number?,
	size: number, -- grobe Höhe in Studs (für Trefferzone und Kamera)
	spawn: { biome: string, max: number },
	ability: string?,
}

Creatures.List = {
	{
		id = "deer", name = "Waldhirsch", rarity = "Common", element = "Natur", traits = { "Scheu", "Schnell" },
		health = 45, damage = 0, speed = 9, runSpeed = 26, stamina = 80, hungerRate = 0, behavior = "passive",
		aggroRange = 26, attackRange = 0, windup = 0, attackCooldown = 99, xp = 12,
		drops = { { id = "raw_meat", min = 2, max = 3, chance = 1 }, { id = "hide", min = 1, max = 2, chance = 1 } },
		size = 5.5, spawn = { biome = "meadow", max = 10 },
	},
	{
		id = "wolf", name = "Graufell-Wolf", rarity = "Common", element = "Natur", traits = { "Rudeltier", "Flink" },
		health = 70, damage = 9, speed = 10, runSpeed = 21, stamina = 120, hungerRate = 6, behavior = "aggressive",
		aggroRange = 30, attackRange = 6, windup = 0.45, attackCooldown = 1.4, fleeAt = 0.15, xp = 25,
		drops = { { id = "raw_meat", min = 1, max = 2, chance = 1 }, { id = "hide", min = 1, max = 2, chance = 1 } },
		tameFood = "raw_meat", tameFeeds = 3, rideable = true, rideSpeed = 30,
		size = 4.2, spawn = { biome = "forest", max = 10 }, ability = "Rudelheulen: zieht in der Nähe Aufmerksamkeit",
	},
	{
		id = "troll", name = "Moostroll", rarity = "Rare", element = "Erde", traits = { "Zäh", "Langsam", "Revier" },
		health = 300, damage = 26, speed = 8, runSpeed = 13, stamina = 200, hungerRate = 10, behavior = "territorial",
		aggroRange = 22, attackRange = 9, windup = 1.0, attackCooldown = 2.4, xp = 90,
		drops = { { id = "hide", min = 3, max = 4, chance = 1 }, { id = "troll_tusk", min = 1, max = 1, chance = 0.6 }, { id = "raw_meat", min = 3, max = 4, chance = 1 } },
		tameFood = "berry", tameFeeds = 6, rideable = true, rideSpeed = 20,
		size = 11, spawn = { biome = "hills", max = 4 }, ability = "Erdstoß: schwerer Schlag mit Flächenwirkung",
	},
	{
		id = "thorn_fiend", name = "Dornschlinger", rarity = "Uncommon", element = "Gift", traits = { "Fernkampf", "Nachtaktiv" },
		health = 130, damage = 14, speed = 9, runSpeed = 15, stamina = 100, hungerRate = 5, behavior = "aggressive",
		aggroRange = 34, attackRange = 34, windup = 0.8, attackCooldown = 2.6, ranged = true, xp = 55,
		drops = { { id = "herb", min = 2, max = 4, chance = 1 }, { id = "moss_core", min = 1, max = 1, chance = 0.5 }, { id = "fiber", min = 3, max = 5, chance = 1 } },
		tameFood = "herb", tameFeeds = 5,
		size = 8, spawn = { biome = "ruins", max = 5 }, ability = "Sporenwurf: vergiftete Dornen aus der Ferne",
	},
} :: { CreatureDef }

Creatures.ById = {} :: { [string]: CreatureDef }
for _, c in Creatures.List do
	Creatures.ById[c.id] = c
end

-- Vorbereitet für spätere Welten (noch NICHT im Spiel): Waldwyvern, Glutdrache, Frostwyvern, Eisriese, Uralter Drache
Creatures.Planned = { "forest_wyvern", "ember_dragon", "frost_wyvern", "ice_giant", "elder_dragon" }

return Creatures
