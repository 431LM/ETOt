-- EggService: Eier öffnen. Das Ergebnis wird auf dem Server ausgewürfelt.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local EggService = {}

local ctx: any
local rng = Random.new()
local busy: { [Player]: number } = {}

-- Gewichte, mit Glück für Rare und besser
function EggService.Weights(eggId: string, maxPlanet: number, luckFactor: number): { { id: string, weight: number } }
	local egg = Config.Eggs[eggId]
	local result = {}
	for _, entry in egg.pool do
		local def = Config.Enemies[entry.id]
		local allowed = true
		if eggId == "premium" then
			-- Premium-Eier enthalten nur Monster aus Planeten, die man schon erreicht hat
			local planet = ctx.Progress.MonsterPlanet[entry.id] or 1
			allowed = planet <= math.max(1, maxPlanet)
		end
		if def and allowed then
			local w = entry.weight
			if (Config.RarityOrder[def.rarity] or 0) >= Config.RarityOrder.Rare then
				w *= luckFactor
			end
			table.insert(result, { id = entry.id, weight = w })
		end
	end
	return result
end

function EggService.Roll(weights: { { id: string, weight: number } }, roll: number): string
	local total = 0
	for _, e in weights do
		total += e.weight
	end
	local x = roll * total
	for _, e in weights do
		x -= e.weight
		if x <= 0 then
			return e.id
		end
	end
	return weights[#weights].id
end

function EggService.Hatch(player: Player, eggId: any): (boolean, string?)
	local data = ctx.Data.Get(player)
	if not data or type(eggId) ~= "string" or not Config.Eggs[eggId] then
		return false, "Ungültig"
	end
	local now = os.clock()
	if (busy[player] or 0) > now then
		return false, nil
	end
	if (data.eggs[eggId] or 0) <= 0 then
		return false, "Du hast kein " .. Config.Eggs[eggId].name .. "."
	end
	busy[player] = now + 1.2
	data.eggs[eggId] -= 1
	if data.eggs[eggId] <= 0 then
		data.eggs[eggId] = nil
	end

	local luck = 1
	if ctx.Monetization.HasPass(player, "LuckyHatch") then
		luck *= Config.LuckRareBonus
	end
	if ctx.HasBoost(player, "luck") then
		luck *= Config.LuckRareBonus
	end
	local id = EggService.Roll(EggService.Weights(eggId, data.maxPlanet, luck), rng:NextNumber())
	local isNew = (data.monsters[id] or 0) == 0
	data.monsters[id] = (data.monsters[id] or 0) + 1
	local mut = Config.RollMutation(function()
		return rng:NextNumber()
	end, luck)
	if mut then
		local bucket = data.mutants[id] or {}
		data.mutants[id] = bucket
		bucket[mut] = (bucket[mut] or 0) + 1
	end
	data.discovered[id] = true
	data.totalCaptured += 1
	data.stats.hatched = (data.stats.hatched or 0) + 1
	ctx.Bases.Refresh(player)
	ctx.Progress.AddXp(player, Config.Xp.hatch)
	ctx.Progress.Track(player, "hatch", eggId, 1)
	ctx.Progress.Track(player, "photo", id, 1)
	ctx.Remotes.Hatch:FireClient(player, eggId, id, isNew, mut)
	ctx.MarkDirty(player)
	return true, nil
end

function EggService.Cleanup(player: Player)
	busy[player] = nil
end

function EggService.Init(c: any)
	ctx = c
end

return EggService
