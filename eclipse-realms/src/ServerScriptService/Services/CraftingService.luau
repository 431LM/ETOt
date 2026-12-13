--!strict
-- CraftingService: Herstellen nach Rezept. Prüft Stufe, Station in der Nähe, Platz im Inventar und Kosten –
-- dann wird atomar bezahlt und das Ergebnis gutgeschrieben (Protokolleintrag im Spielstand).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Items = require(ReplicatedStorage.Shared.Items)
local Recipes = require(ReplicatedStorage.Shared.Recipes)

local CraftingService = {}

local ctx: any

-- Station in Reichweite? (öffentliche Lager-Stationen und gebaute Stationen beliebiger Spieler)
function CraftingService.NearStation(player: Player, station: string): boolean
	local _, root = ctx.Player.Humanoid(player)
	if not root then
		return false
	end
	for _, container in { workspace:FindFirstChild("World"), workspace:FindFirstChild("PlayerBases") } do
		if container then
			for _, d in container:GetDescendants() do
				if d:IsA("Model") and d:GetAttribute("Station") == station and d.PrimaryPart then
					if (d.PrimaryPart.Position - root.Position).Magnitude <= Recipes.StationRange then
						return true
					end
				end
			end
		end
	end
	return false
end

function CraftingService.Craft(player: Player, recipeId: any): (boolean, string?)
	local data = ctx.Data.Get(player)
	local recipe = if type(recipeId) == "string" then Recipes.ById[recipeId] else nil
	if not data or not recipe then
		return false, nil
	end
	if not ctx.Guard.Rate(player, "craft", 0.35) then
		return false, nil
	end
	local out = Items.ById[recipe.output]
	if data.level < recipe.level then
		return false, out.name .. " kannst du ab Stufe " .. recipe.level .. " herstellen."
	end
	if recipe.station and not CraftingService.NearStation(player, recipe.station) then
		return false, "Dafür musst du an einer " .. Recipes.StationNames[recipe.station] .. " stehen."
	end
	if not ctx.Inventory.Has(player, recipe.cost) then
		return false, "Dir fehlen Materialien."
	end
	-- Platz prüfen (Kosten werden vorher frei, daher großzügig: wenn ein Kostenstapel ganz verschwindet, passt es)
	if ctx.Inventory.Space(player, out.id) < recipe.count then
		local freesSlot = false
		for id, n in recipe.cost do
			if ctx.Inventory.Count(player, id) == n then
				freesSlot = true
			end
		end
		if not freesSlot then
			return false, "Inventar voll."
		end
	end
	if not ctx.Inventory.Pay(player, recipe.cost) then
		return false, "Dir fehlen Materialien."
	end
	local got = ctx.Inventory.Give(player, out.id, recipe.count)
	data.stats.crafted = (data.stats.crafted or 0) + 1
	ctx.Guard.Log(player, "craft", recipe.id .. " x" .. got)
	ctx.Player.AddXp(player, recipe.xp)
	ctx.Quest.Track(player, "craft", recipe.output, got)
	ctx.FX(player, { kind = "crafted", id = out.id, n = got })
	return true, out.name .. " hergestellt."
end

function CraftingService.Init(c: any)
	ctx = c
end

return CraftingService
