--!strict
-- Items: alle Gegenstände. Der Server kennt nur diese IDs – alles andere wird beim Laden verworfen.
local Items = {}

export type ToolStats = { type: string, power: number, tier: number } -- type: "axe" | "pick"
export type WeaponStats = {
	style: string, -- fist | sword | axe | spear | dagger | greatsword | bow | staff
	damage: number,
	range: number,
	cooldown: number,
	stamina: number,
	ranged: boolean?,
	ammo: string?,
	mana: number?,
	element: string?,
}
export type FoodStats = { hunger: number?, thirst: number?, health: number?, mana: number? }
export type ItemDef = {
	id: string,
	name: string,
	icon: string,
	kind: string, -- resource | tool | weapon | food | armor | ammo
	rarity: string,
	stack: number,
	desc: string,
	color: Color3,
	tool: ToolStats?,
	weapon: WeaponStats?,
	food: FoodStats?,
	armor: number?, -- Schadensminderung 0..1
	refill: string?, -- leere Flasche -> volle Flasche
}

local rgb = Color3.fromRGB

local list: { ItemDef } = {
	-- Rohstoffe
	{ id = "wood", name = "Holz", icon = "🪵", kind = "resource", rarity = "Common", stack = 250, desc = "Aus Bäumen. Grundlage für Werkzeuge und Gebäude.", color = rgb(130, 90, 55) },
	{ id = "stone", name = "Stein", icon = "🪨", kind = "resource", rarity = "Common", stack = 250, desc = "Aus Felsen. Für Werkzeuge, Steinbauten und die Schmiede.", color = rgb(130, 130, 128) },
	{ id = "fiber", name = "Faser", icon = "🌾", kind = "resource", rarity = "Common", stack = 250, desc = "Aus Büschen und Gras. Bindet Werkzeuge zusammen.", color = rgb(170, 190, 100) },
	{ id = "iron_ore", name = "Eisenerz", icon = "⛰️", kind = "resource", rarity = "Uncommon", stack = 200, desc = "Rostrote Adern im Fels. Mit der Spitzhacke abbauen, in der Schmiede schmelzen.", color = rgb(150, 95, 70) },
	{ id = "iron_ingot", name = "Eisenbarren", icon = "🔩", kind = "resource", rarity = "Uncommon", stack = 100, desc = "Geschmolzenes Eisen für Waffen, Rüstung und Steinbauten.", color = rgb(170, 175, 185) },
	{ id = "gold_ore", name = "Golderz", icon = "✨", kind = "resource", rarity = "Rare", stack = 100, desc = "Selten, tief in der Höhle. Wertvoll im Handel (kommt in Phase 4).", color = rgb(230, 190, 70) },
	{ id = "crystal", name = "Mondkristall", icon = "💎", kind = "resource", rarity = "Rare", stack = 100, desc = "Leuchtende Kristalle aus der Höhle. Speichern Magie.", color = rgb(120, 220, 255) },
	{ id = "herb", name = "Heilkraut", icon = "🌿", kind = "resource", rarity = "Common", stack = 100, desc = "Wächst im Schatten der Bäume. Für Salben und Tränke.", color = rgb(90, 190, 110) },
	{ id = "hide", name = "Fell", icon = "🟫", kind = "resource", rarity = "Common", stack = 100, desc = "Von Tieren. Für Rüstung, Flaschen und Bögen.", color = rgb(120, 85, 60) },
	{ id = "troll_tusk", name = "Trollhauer", icon = "🦷", kind = "resource", rarity = "Rare", stack = 50, desc = "Trophäe eines Moostrolls. Für schwere Waffen.", color = rgb(235, 225, 200) },
	{ id = "moss_core", name = "Mooskern", icon = "🟢", kind = "resource", rarity = "Rare", stack = 50, desc = "Das pulsierende Herz eines Dornschlingers. Für Magie.", color = rgb(120, 255, 140) },
	-- Nahrung
	{ id = "berry", name = "Waldbeeren", icon = "🫐", kind = "food", rarity = "Common", stack = 60, desc = "Stillt etwas Hunger und Durst.", color = rgb(90, 80, 200), food = { hunger = 10, thirst = 5 } },
	{ id = "raw_meat", name = "Rohes Fleisch", icon = "🥩", kind = "food", rarity = "Common", stack = 40, desc = "Besser am Lagerfeuer braten. Lieblingsfutter der Wölfe.", color = rgb(200, 90, 90), food = { hunger = 8, health = -4 } },
	{ id = "cooked_meat", name = "Gebratenes Fleisch", icon = "🍖", kind = "food", rarity = "Common", stack = 40, desc = "Macht richtig satt und heilt ein wenig.", color = rgb(160, 90, 50), food = { hunger = 38, health = 8 } },
	{ id = "healing_salve", name = "Heilsalbe", icon = "🧴", kind = "food", rarity = "Uncommon", stack = 20, desc = "Heilt 45 Leben.", color = rgb(110, 220, 140), food = { health = 45 } },
	{ id = "mana_tonic", name = "Manatrank", icon = "🧪", kind = "food", rarity = "Uncommon", stack = 20, desc = "Füllt 40 Mana auf.", color = rgb(130, 120, 255), food = { mana = 40 } },
	{ id = "flask_empty", name = "Leere Flasche", icon = "🫙", kind = "resource", rarity = "Common", stack = 10, desc = "Im Fluss stehend „Trinken“ drücken, um sie zu füllen.", color = rgb(190, 170, 140), refill = "flask_water" },
	{ id = "flask_water", name = "Wasserflasche", icon = "💧", kind = "food", rarity = "Common", stack = 10, desc = "Löscht 45 Durst. Danach bleibt die leere Flasche.", color = rgb(90, 160, 255), food = { thirst = 45 } },
	-- Munition
	{ id = "arrow", name = "Steinpfeil", icon = "➶", kind = "ammo", rarity = "Common", stack = 120, desc = "Munition für den Jagdbogen.", color = rgb(160, 140, 110) },
	-- Werkzeuge
	{ id = "stone_hatchet", name = "Steinbeil", icon = "🪓", kind = "tool", rarity = "Common", stack = 1, desc = "Fällt Bäume dreimal so schnell. Taugt auch als Waffe.", color = rgb(140, 140, 135),
		tool = { type = "axe", power = 3, tier = 1 }, weapon = { style = "axe", damage = 11, range = 7, cooldown = 0.75, stamina = 8 } },
	{ id = "stone_pickaxe", name = "Steinspitzhacke", icon = "⛏️", kind = "tool", rarity = "Common", stack = 1, desc = "Baut Stein und Eisenerz ab.", color = rgb(140, 140, 135),
		tool = { type = "pick", power = 3, tier = 1 }, weapon = { style = "axe", damage = 9, range = 7, cooldown = 0.8, stamina = 8 } },
	{ id = "iron_hatchet", name = "Eisenbeil", icon = "🪓", kind = "tool", rarity = "Uncommon", stack = 1, desc = "Schnelles Holzfällen.", color = rgb(180, 185, 195),
		tool = { type = "axe", power = 6, tier = 2 }, weapon = { style = "axe", damage = 17, range = 7, cooldown = 0.75, stamina = 9 } },
	{ id = "iron_pickaxe", name = "Eisenspitzhacke", icon = "⛏️", kind = "tool", rarity = "Uncommon", stack = 1, desc = "Baut auch Mondkristall und Golderz ab.", color = rgb(180, 185, 195),
		tool = { type = "pick", power = 6, tier = 2 }, weapon = { style = "axe", damage = 14, range = 7, cooldown = 0.8, stamina = 9 } },
	-- Waffen
	{ id = "stone_spear", name = "Steinspeer", icon = "🔱", kind = "weapon", rarity = "Common", stack = 1, desc = "Große Reichweite, schnelle Stiche.", color = rgb(150, 120, 80),
		weapon = { style = "spear", damage = 13, range = 10, cooldown = 0.7, stamina = 9 } },
	{ id = "iron_dagger", name = "Eisendolch", icon = "🗡️", kind = "weapon", rarity = "Uncommon", stack = 1, desc = "Sehr schnell, wenig Ausdauer, kurze Reichweite.", color = rgb(190, 195, 205),
		weapon = { style = "dagger", damage = 12, range = 6, cooldown = 0.38, stamina = 5 } },
	{ id = "iron_sword", name = "Eisenschwert", icon = "⚔️", kind = "weapon", rarity = "Uncommon", stack = 1, desc = "Ausgewogen in Tempo und Schaden.", color = rgb(190, 195, 205),
		weapon = { style = "sword", damage = 22, range = 8, cooldown = 0.62, stamina = 10 } },
	{ id = "iron_battleaxe", name = "Eisen-Streitaxt", icon = "🪓", kind = "weapon", rarity = "Uncommon", stack = 1, desc = "Langsam, aber wuchtig. Gut gegen Holzbauten.", color = rgb(170, 175, 185),
		tool = { type = "axe", power = 5, tier = 2 }, weapon = { style = "axe", damage = 30, range = 8, cooldown = 0.95, stamina = 14 } },
	{ id = "troll_greatsword", name = "Trollhauer-Zweihänder", icon = "🗡️", kind = "weapon", rarity = "Rare", stack = 1, desc = "Zweihänder mit Trollhauer-Klinge. Gewaltiger Schaden, viel Ausdauer.", color = rgb(225, 215, 190),
		weapon = { style = "greatsword", damage = 44, range = 10, cooldown = 1.25, stamina = 20 } },
	{ id = "hunting_bow", name = "Jagdbogen", icon = "🏹", kind = "weapon", rarity = "Uncommon", stack = 1, desc = "Fernkampf. Verbraucht Steinpfeile.", color = rgb(140, 100, 60),
		weapon = { style = "bow", damage = 20, range = 140, cooldown = 0.85, stamina = 6, ranged = true, ammo = "arrow" } },
	{ id = "ember_staff", name = "Glutstab", icon = "🔥", kind = "weapon", rarity = "Rare", stack = 1, desc = "Feuermagie: schleudert Glutkugeln, die kurz nachbrennen. Kostet Mana.", color = rgb(255, 120, 50),
		weapon = { style = "staff", damage = 26, range = 110, cooldown = 0.9, stamina = 3, ranged = true, mana = 12, element = "fire" } },
	-- Rüstung
	{ id = "hide_armor", name = "Fellrüstung", icon = "🧥", kind = "armor", rarity = "Common", stack = 1, desc = "Mindert Schaden um 12 %.", color = rgb(120, 85, 60), armor = 0.12 },
	{ id = "iron_armor", name = "Eisenrüstung", icon = "🛡️", kind = "armor", rarity = "Uncommon", stack = 1, desc = "Mindert Schaden um 28 %.", color = rgb(170, 175, 185), armor = 0.28 },
}

Items.List = list
Items.ById = {} :: { [string]: ItemDef }
for _, def in list do
	Items.ById[def.id] = def
end

-- Faustschlag, wenn nichts in der Hand ist
Items.Fist = { style = "fist", damage = 6, range = 6, cooldown = 0.55, stamina = 5 } :: WeaponStats

function Items.Get(id: string): ItemDef?
	return Items.ById[id]
end

return Items
