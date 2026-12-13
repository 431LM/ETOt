-- BoxService: Glücksboxen (Lucky Boxes) und das Spielzeit-Geschenk.
--   Gratis: alle Config.BoxDrops.giftMinutes Minuten Spielzeit ein Geschenk (abwechselnd Glücksbox / Planeten-Ei),
--           Erzbrocken, besiegte Monster, Elite-Monster und Wächter lassen Boxen fallen.
--   Kaufen: Produkte im Shop (Shop.luau, IDs müssen im Creator Hub angelegt werden).
--   Öffnen: der Server würfelt die Beute (Gewichte in Config.Boxes) und schreibt sie über Progress.Grant gut.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local BoxService = {}

local ctx: any
local rng = Random.new()
local busy: { [Player]: number } = {}
local joinedAt: { [Player]: number } = {}

local function roll(box: Config.BoxDef): Config.BoxLoot
	local total = 0
	for _, l in box.loot do
		total += l.weight
	end
	local x = rng:NextNumber() * total
	for _, l in box.loot do
		x -= l.weight
		if x <= 0 then
			return l
		end
	end
	return box.loot[#box.loot]
end

-- Box gutschreiben (ohne Karte, nur kurzer Hinweis)
function BoxService.Give(player: Player, boxId: string, n: number, reason: string?)
	local data = ctx.Data.Get(player)
	local box = Config.Boxes[boxId]
	if not data or not box or n <= 0 then
		return
	end
	data.boxes[boxId] = (data.boxes[boxId] or 0) + n
	ctx.Remotes.Reward:FireClient(player, { kind = "box", id = boxId, n = n, reason = reason })
	ctx.MarkDirty(player)
end

-- Zufalls-Drop (Erz, Kampf, Wächter)
function BoxService.Drop(player: Player, kind: string, reason: string?)
	local d = (Config.BoxDrops :: any)[kind]
	if not d then
		return
	end
	local chance = d.chance
	if ctx.HasBoost(player, "luck") then
		chance *= 2
	end
	if rng:NextNumber() < chance then
		BoxService.Give(player, d.box, 1, reason)
	end
end

function BoxService.Open(player: Player, boxId: any): (boolean, string?)
	local data = ctx.Data.Get(player)
	if not data or type(boxId) ~= "string" or not Config.Boxes[boxId] then
		return false, "Ungültig"
	end
	local now = os.clock()
	if (busy[player] or 0) > now then
		return false, nil
	end
	if (data.boxes[boxId] or 0) <= 0 then
		return false, "Du hast keine " .. Config.Boxes[boxId].name .. "."
	end
	busy[player] = now + 0.8
	data.boxes[boxId] -= 1
	if data.boxes[boxId] <= 0 then
		data.boxes[boxId] = nil
	end
	local box = Config.Boxes[boxId]
	local loot = roll(box)
	local reward: any = {}
	if loot.coins then
		reward.coins = Config.TierCoins(data.maxPlanet, loot.coins)
	end
	if loot.ores then
		reward.ores = loot.ores
	end
	if loot.egg then
		reward.eggs = { [loot.egg] = 1 }
	end
	if loot.planetEgg then
		reward.planetEgg = loot.planetEgg
	end
	if loot.boost then
		reward.boost = loot.boost
	end
	if loot.box then
		reward.boxes = { [loot.box] = 1 }
	end
	data.stats.boxes = (data.stats.boxes or 0) + 1
	ctx.Progress.Track(player, "box", boxId, 1)
	ctx.Progress.Grant(player, reward, (if loot.jackpot then "JACKPOT! " else "") .. box.name)
	if loot.jackpot then
		ctx.Remotes.Banner:FireClient(player, "JACKPOT!", box.color)
	end
	ctx.Remotes.Reward:FireClient(player, { kind = "boxOpen", id = boxId, jackpot = loot.jackpot == true })
	ctx.Sound(player, "bank")
	ctx.MarkDirty(player)
	return true, nil
end

-- Sekunden bis zum nächsten Spielzeit-Geschenk
function BoxService.GiftIn(player: Player): number
	local data = ctx.Data.Get(player)
	if not data then
		return 0
	end
	return math.max(0, math.ceil(data.giftAt - os.time()))
end

function BoxService.Join(player: Player)
	local data = ctx.Data.Get(player)
	joinedAt[player] = os.time()
	if data then
		-- nach dem Einloggen läuft der Zähler neu (nur Spielzeit zählt)
		data.giftAt = os.time() + Config.BoxDrops.giftMinutes * 60
		task.delay(12, function()
			if player.Parent then
				ctx.Notify(player, string.format("Alle %d Minuten Spielzeit gibt es ein Gratis-Geschenk (Glücksbox oder Ei). Öffnen unter Sammlung → Glück.", Config.BoxDrops.giftMinutes), Config.Boxes.gold.color)
			end
		end)
	end
end

function BoxService.Cleanup(player: Player)
	busy[player] = nil
	joinedAt[player] = nil
end

function BoxService.Init(c: any)
	ctx = c
	task.spawn(function()
		while true do
			task.wait(5)
			local t = os.time()
			for player in joinedAt do
				local data = ctx.Data.Get(player)
				if data and data.giftAt > 0 and t >= data.giftAt then
					data.giftAt = t + Config.BoxDrops.giftMinutes * 60
					data.giftCount = (data.giftCount or 0) + 1
					if data.giftCount % 2 == 1 then
						local id = if data.giftCount % 6 == 5 then "silver" else "wood"
						BoxService.Give(player, id, 1, "Spielzeit-Geschenk")
					else
						ctx.Progress.Grant(player, { planetEgg = 1 }, "Spielzeit-Geschenk")
					end
					ctx.MarkDirty(player)
				end
			end
		end
	end)
end

return BoxService
