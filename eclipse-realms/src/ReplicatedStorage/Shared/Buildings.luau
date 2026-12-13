--!strict
-- Buildings: Bauteile, Materialstufen und die Raster-Regeln (gemeinsam für Vorschau und Server-Prüfung).
--
-- Raster: Fundamente liegen auf Zellen (gx, gz) im 8-Stud-Raster. Wände, Türrahmen und Fenster sitzen auf
-- Kanten zwischen zwei Zellen (Kantenschlüssel aus doppelten Koordinaten, damit Nachbarn dieselbe Kante teilen).
-- Ebene L: 0 = auf dem Fundament, 1 = über der ersten Decke, usw.
local Config = require(script.Parent.Config)

local Buildings = {}

export type TierDef = { id: string, name: string, available: boolean, hp: number, color: Color3, material: Enum.Material, trim: Color3 }
export type PieceDef = {
	id: string,
	name: string,
	icon: string,
	placement: string, -- cell | edge | door | ramp | free
	tiered: boolean,
	cost: { [string]: { [string]: number } }, -- je Stufe (bei nicht gestuften Teilen: "base")
	hpMult: number,
	station: string?, -- Herstellungsstation (Werkbank, Schmiede, Lagerfeuer)
	storage: boolean?,
	bed: boolean?,
	level: number,
	desc: string,
}

local rgb = Color3.fromRGB

Buildings.Tiers = {
	{ id = "wood", name = "Holz", available = true, hp = 500, color = rgb(124, 88, 58), material = Enum.Material.WoodPlanks, trim = rgb(78, 54, 36) },
	{ id = "stone", name = "Stein", available = true, hp = 1600, color = rgb(128, 126, 120), material = Enum.Material.Cobblestone, trim = rgb(88, 86, 82) },
	{ id = "reinforced", name = "Verstärkter Stein", available = false, hp = 3200, color = rgb(110, 112, 118), material = Enum.Material.Slate, trim = rgb(150, 150, 160) },
	{ id = "runesteel", name = "Runenstahl", available = false, hp = 6000, color = rgb(70, 80, 100), material = Enum.Material.DiamondPlate, trim = rgb(110, 200, 255) },
	{ id = "dragon", name = "Drachenmaterial", available = false, hp = 10000, color = rgb(90, 30, 30), material = Enum.Material.Basalt, trim = rgb(255, 120, 50) },
} :: { TierDef }
Buildings.TierById = {} :: { [string]: TierDef }
Buildings.TierIndex = {} :: { [string]: number }
for i, t in Buildings.Tiers do
	Buildings.TierById[t.id] = t
	Buildings.TierIndex[t.id] = i
end

local function tiers(wood: { [string]: number }, stone: { [string]: number }): { [string]: { [string]: number } }
	return { wood = wood, stone = stone }
end

Buildings.List = {
	{ id = "foundation", name = "Fundament", icon = "⬛", placement = "cell", tiered = true, hpMult = 1.5, level = 1,
		cost = tiers({ wood = 20 }, { stone = 30, wood = 5 }), desc = "Grundlage jedes Gebäudes. Muss auf festem Boden stehen." },
	{ id = "wall", name = "Wand", icon = "▮", placement = "edge", tiered = true, hpMult = 1, level = 1,
		cost = tiers({ wood = 15 }, { stone = 22, wood = 3 }), desc = "Sitzt auf einer Fundamentkante oder auf einer Wand darunter." },
	{ id = "doorway", name = "Türrahmen", icon = "🚪", placement = "edge", tiered = true, hpMult = 1, level = 1,
		cost = tiers({ wood = 15 }, { stone = 20, wood = 3 }), desc = "Wand mit Öffnung. Eine Tür passt hinein." },
	{ id = "window", name = "Fensterwand", icon = "🪟", placement = "edge", tiered = true, hpMult = 0.9, level = 2,
		cost = tiers({ wood = 15 }, { stone = 20, wood = 3 }), desc = "Wand mit Fenster zum Hinausschauen (und Hinausschießen)." },
	{ id = "ceiling", name = "Decke/Dach", icon = "▬", placement = "cell", tiered = true, hpMult = 1, level = 2,
		cost = tiers({ wood = 15 }, { stone = 22, wood = 3 }), desc = "Braucht eine tragende Wand darunter. Darauf kann ein weiteres Stockwerk stehen." },
	{ id = "ramp", name = "Treppe", icon = "◢", placement = "ramp", tiered = true, hpMult = 1, level = 2,
		cost = tiers({ wood = 18 }, { stone = 26, wood = 4 }), desc = "Führt ein Stockwerk nach oben. Steht auf Fundament oder Decke." },
	{ id = "door", name = "Tür", icon = "🚪", placement = "door", tiered = true, hpMult = 0.8, level = 1,
		cost = tiers({ wood = 12, fiber = 4 }, { stone = 10, wood = 6, iron_ingot = 2 }), desc = "Nur du kannst sie öffnen." },
	{ id = "campfire", name = "Lagerfeuer", icon = "🔥", placement = "free", tiered = false, hpMult = 0.4, level = 1, station = "campfire",
		cost = { base = { wood = 8, stone = 5 } }, desc = "Brät Fleisch, spendet Licht und Wärme." },
	{ id = "workbench", name = "Werkbank", icon = "🛠️", placement = "free", tiered = false, hpMult = 0.6, level = 1, station = "workbench",
		cost = { base = { wood = 25, stone = 10 } }, desc = "Für Bögen, Rüstung, Flaschen und Magie." },
	{ id = "forge", name = "Schmiede", icon = "⚒️", placement = "free", tiered = false, hpMult = 1, level = 2, station = "forge",
		cost = { base = { stone = 40, wood = 15, iron_ore = 5 } }, desc = "Schmilzt Erz und schmiedet Eisenwaffen und -rüstung." },
	{ id = "chest", name = "Lagertruhe", icon = "🧰", placement = "free", tiered = false, hpMult = 0.6, level = 1, storage = true,
		cost = { base = { wood = 20, fiber = 4 } }, desc = "24 Plätze. Nur du kannst sie öffnen." },
	{ id = "bed", name = "Schlafstelle", icon = "🛏️", placement = "free", tiered = false, hpMult = 0.5, level = 2, bed = true,
		cost = { base = { wood = 15, fiber = 15, hide = 3 } }, desc = "Hier wachst du nach einer Niederlage wieder auf." },
} :: { PieceDef }
Buildings.ById = {} :: { [string]: PieceDef }
for _, p in Buildings.List do
	Buildings.ById[p.id] = p
end

-- Spätere Ausbaustufen (Phase 4): Türme, Tore, Kreaturenställe, Alchemielabor, Schutzkern
Buildings.Planned = { "tower", "gate", "creature_pen", "alchemy_lab", "ward_core" }

function Buildings.Cost(pieceId: string, tierId: string?): { [string]: number }?
	local def = Buildings.ById[pieceId]
	if not def then
		return nil
	end
	if def.tiered then
		local t = tierId and Buildings.TierById[tierId]
		if not t or not t.available then
			return nil
		end
		return def.cost[t.id]
	end
	return def.cost.base
end

function Buildings.MaxHp(pieceId: string, tierId: string?): number
	local def = Buildings.ById[pieceId]
	local t = Buildings.TierById[tierId or "wood"] or Buildings.Tiers[1]
	return math.floor(t.hp * (if def then def.hpMult else 1))
end

----------------------------------------------------------------------
-- Raster-Geometrie
----------------------------------------------------------------------
local G = Config.Build.grid
local H = Config.Build.wallHeight
Buildings.G = G
Buildings.H = H
Buildings.FoundationThickness = 2
Buildings.WallThickness = 0.8
Buildings.CeilingThickness = 0.7

-- Seiten einer Zelle: 0 = +X, 1 = -X, 2 = +Z, 3 = -Z
local SIDE = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
Buildings.Side = SIDE

function Buildings.CellKey(gx: number, gz: number): string
	return gx .. ":" .. gz
end

function Buildings.EdgeOf(gx: number, gz: number, side: number): (number, number)
	local d = SIDE[side + 1]
	return gx * 2 + d[1], gz * 2 + d[2]
end

function Buildings.EdgeKey(ex: number, ez: number, level: number): string
	return ex .. ":" .. ez .. ":" .. level
end

-- die beiden Zellen links/rechts einer Kante
function Buildings.EdgeCells(ex: number, ez: number): { { number } }
	if ex % 2 ~= 0 then
		return { { (ex - 1) // 2, ez // 2 }, { (ex + 1) // 2, ez // 2 } }
	end
	return { { ex // 2, (ez - 1) // 2 }, { ex // 2, (ez + 1) // 2 } }
end

function Buildings.CellCenter(gx: number, gz: number): (number, number)
	return gx * G, gz * G
end

function Buildings.WorldToCell(x: number, z: number): (number, number)
	return math.floor(x / G + 0.5), math.floor(z / G + 0.5)
end

-- CFrame und Größe eines Bauteils. topY = Oberkante des Fundaments der Bezugszelle.
function Buildings.Geometry(kind: string, a: number, b: number, level: number, rot: number, topY: number): (CFrame, Vector3)
	if kind == "foundation" then
		local x, z = Buildings.CellCenter(a, b)
		local t = Buildings.FoundationThickness
		return CFrame.new(x, topY - t / 2, z), Vector3.new(G, t, G)
	elseif kind == "ceiling" then
		local x, z = Buildings.CellCenter(a, b)
		local t = Buildings.CeilingThickness
		return CFrame.new(x, topY + level * H - t / 2, z), Vector3.new(G, t, G)
	elseif kind == "ramp" then
		local x, z = Buildings.CellCenter(a, b)
		local base = topY + level * H
		return CFrame.new(x, base + H / 2, z) * CFrame.Angles(0, math.rad(rot * 90), 0), Vector3.new(G - 0.4, H, G - 0.4)
	else -- Kanten-Teile (Wand, Türrahmen, Fenster, Tür): a, b = Kantenkoordinaten
		local x, z = a * G / 2, b * G / 2
		local base = topY + level * H
		local along = if a % 2 ~= 0 then CFrame.Angles(0, math.rad(90), 0) else CFrame.identity
		return CFrame.new(x, base + H / 2, z) * along, Vector3.new(G, H, Buildings.WallThickness)
	end
end

return Buildings
