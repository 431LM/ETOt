--!strict
-- RealmService: Reisen zwischen den Welten (jede Welt = eigener Place im selben Universum).
-- Solange eine Welt placeId = 0 hat, existiert sie noch nicht: Reisen ist dann gesperrt, nichts wird vorgetäuscht.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TeleportService = game:GetService("TeleportService")

local Worlds = require(ReplicatedStorage.Shared.Worlds)

local RealmService = {}

local ctx: any

function RealmService.Travel(player: Player, worldId: any): (boolean, string?)
	local w = if type(worldId) == "string" then Worlds.ById[worldId] else nil
	if not w or not ctx.Guard.Rate(player, "travel", 5) then
		return false, nil
	end
	if w.id == Worlds.Current then
		return false, "Du bist bereits in " .. w.name .. "."
	end
	if w.placeId == 0 or not w.playable then
		return false, w.name .. " ist noch nicht erschlossen."
	end
	local data = ctx.Data.Get(player)
	if not data or data.level < w.minLevel then
		return false, w.name .. " erfordert Stufe " .. w.minLevel .. "."
	end
	ctx.Data.Save(player, true)
	local ok, err = pcall(TeleportService.TeleportAsync, TeleportService, w.placeId, { player })
	if not ok then
		return false, "Reise fehlgeschlagen: " .. tostring(err)
	end
	return true, nil
end

function RealmService.Init(c: any)
	ctx = c
end

return RealmService
