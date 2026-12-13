--!strict
-- Rezepte: was man wo herstellen kann. station = nil -> überall (aus der Hand).
-- Stationen sind gebaute Objekte (Werkbank, Schmiede, Lagerfeuer) in der Nähe – egal wem sie gehören.
local Recipes = {}

export type Recipe = {
	id: string,
	output: string,
	count: number,
	station: string?, -- workbench | forge | campfire
	level: number,
	cost: { [string]: number },
	xp: number,
}

Recipes.StationRange = 14
Recipes.StationNames = { workbench = "Werkbank", forge = "Schmiede", campfire = "Lagerfeuer" }

Recipes.List = {
	-- aus der Hand
	{ id = "stone_hatchet", output = "stone_hatchet", count = 1, level = 1, cost = { wood = 4, stone = 3, fiber = 3 }, xp = 10 },
	{ id = "stone_pickaxe", output = "stone_pickaxe", count = 1, level = 1, cost = { wood = 4, stone = 4, fiber = 3 }, xp = 10 },
	{ id = "stone_spear", output = "stone_spear", count = 1, level = 1, cost = { wood = 6, stone = 2, fiber = 4 }, xp = 10 },
	{ id = "arrow", output = "arrow", count = 5, level = 2, cost = { wood = 2, stone = 1, fiber = 2 }, xp = 3 },
	{ id = "healing_salve", output = "healing_salve", count = 1, level = 1, cost = { herb = 3, fiber = 1 }, xp = 6 },
	-- Werkbank
	{ id = "flask_empty", output = "flask_empty", count = 1, station = "workbench", level = 1, cost = { hide = 1, fiber = 3 }, xp = 6 },
	{ id = "hunting_bow", output = "hunting_bow", count = 1, station = "workbench", level = 3, cost = { wood = 12, fiber = 10, hide = 2 }, xp = 25 },
	{ id = "hide_armor", output = "hide_armor", count = 1, station = "workbench", level = 2, cost = { hide = 6, fiber = 10 }, xp = 25 },
	{ id = "mana_tonic", output = "mana_tonic", count = 1, station = "workbench", level = 4, cost = { herb = 3, crystal = 1 }, xp = 12 },
	{ id = "ember_staff", output = "ember_staff", count = 1, station = "workbench", level = 5, cost = { wood = 10, crystal = 4, moss_core = 1, herb = 4 }, xp = 60 },
	-- Schmiede
	{ id = "iron_ingot", output = "iron_ingot", count = 1, station = "forge", level = 2, cost = { iron_ore = 2, wood = 1 }, xp = 5 },
	{ id = "iron_hatchet", output = "iron_hatchet", count = 1, station = "forge", level = 3, cost = { iron_ingot = 3, wood = 3 }, xp = 30 },
	{ id = "iron_pickaxe", output = "iron_pickaxe", count = 1, station = "forge", level = 3, cost = { iron_ingot = 3, wood = 3 }, xp = 30 },
	{ id = "iron_dagger", output = "iron_dagger", count = 1, station = "forge", level = 3, cost = { iron_ingot = 2, hide = 1 }, xp = 25 },
	{ id = "iron_sword", output = "iron_sword", count = 1, station = "forge", level = 4, cost = { iron_ingot = 5, wood = 2, hide = 1 }, xp = 40 },
	{ id = "iron_battleaxe", output = "iron_battleaxe", count = 1, station = "forge", level = 5, cost = { iron_ingot = 6, wood = 4 }, xp = 45 },
	{ id = "iron_armor", output = "iron_armor", count = 1, station = "forge", level = 6, cost = { iron_ingot = 10, hide = 4 }, xp = 60 },
	{ id = "troll_greatsword", output = "troll_greatsword", count = 1, station = "forge", level = 7, cost = { iron_ingot = 8, troll_tusk = 2, hide = 2 }, xp = 80 },
	-- Lagerfeuer
	{ id = "cooked_meat", output = "cooked_meat", count = 1, station = "campfire", level = 1, cost = { raw_meat = 1 }, xp = 2 },
} :: { Recipe }

Recipes.ById = {} :: { [string]: Recipe }
for _, r in Recipes.List do
	Recipes.ById[r.id] = r
end

return Recipes
