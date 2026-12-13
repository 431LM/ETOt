-- MineService: Opas Mine unter dem Schneefeld, die Schmiede und das Tor.
--   Graben:   Das Gestein ist Terrain. Jeder Schlag schlägt einen runden Krater, der tiefer wird; harte Schichten
--             brauchen eine bessere Spitzhacke. Erz steckt in sichtbaren Kristallbrocken und landet im Erzbeutel.
--   Beutel:   Erz kommt erst oben (Förderkorb/Oberfläche) ins Lager. Wer umgehauen wird, verliert einen Teil –
--             außer er lässt sich retten (Entwicklerprodukt) oder ist VIP (1× pro Tag gratis).
--   Tiefe:    Unter jeder Gesteinsschicht liegt eine Höhle mit Monstern. Der Förderkorb bringt dich hoch und runter.
--   Schmiede: Aus Erz und Trophäen werden Spitzhacken, Waffen und Rüstungen (nur am Amboss im Dorf).
--   Tor:      Rissscherben + Mindestlevel (+ Boss) öffnen die nächste Dimension.
-- Alles wird auf dem Server geprüft (Reichweite, Abklingzeit, Stufe, Rezept, Level).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Models = require(ReplicatedStorage.Shared.Models)
local Shop = require(ReplicatedStorage.Shared.Shop)

local MineService = {}

local ctx: any
local rng = Random.new()
local M = Config.Mine
local VOX = M.voxel
local AIR = Enum.Material.Air
local TRAVEL_SECONDS = 3.6
local FORGE_RANGE = 32
local REVIVE_WINDOW = 15

local terrain = workspace.Terrain
-- abgetragene Voxel: Schlüssel "x,y,z" -> ursprüngliches Material und Zeit des letzten Schlags
local dug: { [string]: { idx: Vector3, mat: Enum.Material, t: number } } = {}
local lastDig: { [Player]: number } = {}
local lastAttack: { [Player]: number } = {}
local lastHint: { [Player]: { [string]: number } } = {}
-- Verlust beim Umhauen, bis zur Rettung oder bis das Fenster abläuft
local pendingLoss: { [Player]: { ores: { [string]: number }, pos: CFrame, until_: number } } = {}

local function rootOf(player: Player): (BasePart?, Humanoid?)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if root and humanoid and humanoid.Health > 0 then
		return root, humanoid
	end
	return nil, nil
end

-- Hinweise nicht im Sekundentakt wiederholen
local function hint(player: Player, key: string, seconds: number, text: string, color: Color3?): boolean
	lastHint[player] = lastHint[player] or {}
	local now = os.clock()
	if (lastHint[player][key] or 0) > now then
		return false
	end
	lastHint[player][key] = now + seconds
	ctx.Notify(player, text, color or Color3.fromRGB(230, 200, 150))
	return true
end

function MineService.OreMult(player: Player): number
	local m = ctx.Monetization.SnowMult(player) -- Boost-Schlüssel "snow" = Erz
	if workspace:GetAttribute("BlackHoleActive") then
		m *= Config.BlackHole.oreMult
	end
	return m
end

----------------------------------------------------------------------
-- Erzbeutel
----------------------------------------------------------------------
function MineService.BagCount(data: any): number
	local n = 0
	for _, v in data.bag do
		n += v
	end
	return n
end

function MineService.BagCapacity(player: Player): number
	local data = ctx.Data.Get(player)
	local cap = Config.BagCapacity(if data then data.upgrades.bag or 0 else 0)
	if ctx.Monetization.HasPass(player, "BigBag") then
		cap *= 2
	end
	return cap
end

-- Beutel ins Lager leeren (oben angekommen)
function MineService.Bank(player: Player)
	local data = ctx.Data.Get(player)
	if not data or MineService.BagCount(data) == 0 then
		return
	end
	local parts = {}
	for _, id in Config.OreOrder do
		local n = data.bag[id] or 0
		if n > 0 then
			data.ores[id] = (data.ores[id] or 0) + n
			table.insert(parts, "+" .. n .. " " .. Config.Ores[id].name)
		end
	end
	data.bag = {}
	ctx.Remotes.Reward:FireClient(player, { kind = "bank", text = table.concat(parts, " · ") })
	ctx.Sound(player, "bank")
	ctx.Progress.Track(player, "bank", "any", 1)
	ctx.Progress.CheckState(player)
	ctx.MarkDirty(player)
end

-- Umgehauen in der Mine: ein Teil des Beutels fällt heraus – Rettung möglich
function MineService.OnKnockout(player: Player, at: CFrame)
	local data = ctx.Data.Get(player)
	if not data or MineService.BagCount(data) == 0 then
		return
	end
	local today = math.floor(os.time() / 86400)
	if ctx.Monetization.HasPass(player, "VIP") and data.freeReviveDay ~= today then
		data.freeReviveDay = today
		ctx.Notify(player, "VIP-Rettung: Dein Erzbeutel bleibt heute einmal voll.", Color3.fromRGB(255, 215, 80))
		return
	end
	local lost: { [string]: number } = {}
	local any = false
	for id, n in data.bag do
		local l = math.floor(n * M.knockoutLoss + 0.5)
		if l > 0 then
			lost[id] = l
			data.bag[id] = n - l
			any = true
		end
	end
	if not any then
		return
	end
	pendingLoss[player] = { ores = lost, pos = at, until_ = os.clock() + REVIVE_WINDOW }
	local product = Shop.ProductByKey.Revive
	if product and product.id ~= 0 then
		ctx.Remotes.Offer:FireClient(player, "Revive", lost)
	end
	ctx.MarkDirty(player)
end

-- Rettung (Entwicklerprodukt): Beutel zurück und an Ort und Stelle aufstehen
function MineService.Revive(player: Player)
	local data = ctx.Data.Get(player)
	local loss = pendingLoss[player]
	pendingLoss[player] = nil
	if not data then
		return
	end
	if loss then
		for id, n in loss.ores do
			data.bag[id] = (data.bag[id] or 0) + n
		end
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if character and humanoid then
			humanoid.Health = humanoid.MaxHealth
			if os.clock() < loss.until_ + 30 then
				character:PivotTo(loss.pos + Vector3.new(0, 3, 0))
			end
		end
		ctx.Notify(player, "Gerettet! Dein Erzbeutel ist wieder voll.", Color3.fromRGB(255, 170, 200))
	else
		-- nichts zu retten (z. B. Fenster längst vorbei): fairer Ersatz
		MineService.GrantOreCrate(player)
	end
	ctx.MarkDirty(player)
end

-- Erzkiste: Erz aus der tiefsten erreichten Schicht direkt ins Lager
function MineService.GrantOreCrate(player: Player)
	local data = ctx.Data.Get(player)
	if not data then
		return
	end
	local layer = M.layers[math.clamp(data.mineDepth + 1, 1, #M.layers)]
	local parts = {}
	for _, id in Config.OreOrder do
		local v = layer.veins[id]
		if v and id ~= "shard" then
			local n = math.max(4, math.floor(v * 0.8))
			data.ores[id] = (data.ores[id] or 0) + n
			table.insert(parts, "+" .. n .. " " .. Config.Ores[id].name)
		end
	end
	ctx.Remotes.Reward:FireClient(player, { kind = "bank", text = table.concat(parts, " · ") })
	ctx.Progress.CheckState(player)
	ctx.MarkDirty(player)
end

----------------------------------------------------------------------
-- Graben im Terrain
----------------------------------------------------------------------
local function keyOf(idx: Vector3): string
	return idx.X .. "," .. idx.Y .. "," .. idx.Z
end

local function inBounds(p: Vector3, margin: number): boolean
	return p.X > M.min.X + margin and p.X < M.max.X - margin and p.Z > M.min.Z + margin and p.Z < M.max.Z - margin
end

function MineService.CurrentPick(data: any): Config.PickDef
	local def = Config.PickById[data.equippedPick]
	if not def or not data.picks[def.id] then
		return Config.Picks[1]
	end
	return def
end

-- Erz in den Beutel legen (Doppel-Chance, Boosts, Beutelgröße)
local function addOre(player: Player, data: any, ore: string, count: number, at: Vector3, layerIndex: number): boolean
	local amount = count
	for _ = 1, count do
		if rng:NextNumber() < Config.DoubleOreChance(data.upgrades.orelamp or 0) then
			amount += 1
		end
	end
	amount = math.max(1, math.floor(amount * MineService.OreMult(player)))
	local room = MineService.BagCapacity(player) - MineService.BagCount(data)
	if room <= 0 then
		if hint(player, "bagfull", 8, "Dein Erzbeutel ist voll! Fahr mit dem Förderkorb hoch, dann kommt alles ins Lager.", Color3.fromRGB(255, 200, 90)) then
			ctx.Remotes.Offer:FireClient(player, "BigBag")
		end
		return false
	end
	amount = math.min(amount, room)
	data.bag[ore] = (data.bag[ore] or 0) + amount
	local def = Config.Ores[ore]
	ctx.Popup(player, at, "+" .. amount .. " " .. def.name, def.color, ore == "shard" or amount > 2)
	ctx.Sound(player, if ore == "shard" then "golden" else "ore")
	ctx.Progress.Track(player, "ore", ore, amount)
	ctx.Progress.AddXp(player, Config.Xp.ore * layerIndex)
	if room - amount <= 0 then
		if hint(player, "bagfull", 8, "Erzbeutel voll! Ab nach oben – der Förderkorb steht im Lichtkreis.", Color3.fromRGB(255, 200, 90)) then
			ctx.Remotes.Offer:FireClient(player, "BigBag")
		end
	end
	return true
end

----------------------------------------------------------------------
-- Erzbrocken: sichtbare Kristalle im Gestein, auf Höhlenböden und auf dem Schneefeld
----------------------------------------------------------------------
type Node = { model: Model, ore: string, layer: number, hp: number, maxHp: number, pivot: CFrame, respawnAt: number? }
local nodes: { [Model]: Node } = {}
local nodeFolder: Folder
local nodeStorage: Folder

local function placeNode(ore: string, layerIndex: number, pos: Vector3, seed: number)
	local layer = M.layers[layerIndex]
	local model = Models.OreNode(ore, layer.color, seed)
	local pivot = CFrame.new(pos) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0)
	model:PivotTo(pivot)
	model:SetAttribute("Layer", layerIndex)
	model.Parent = nodeFolder
	local hp = M.node.hp[ore] or 3
	nodes[model] = { model = model, ore = ore, layer = layerIndex, hp = hp, maxHp = hp, pivot = pivot }
end

local function nearLift(p: Vector3): boolean
	local lift = Vector3.new(M.min.X + 9, p.Y, M.max.Z - 9)
	return (p - lift).Magnitude < 14
end

local function buildNodes()
	nodeFolder = Instance.new("Folder")
	nodeFolder.Name = "OreNodes"
	nodeFolder.Parent = ctx.World.map:FindFirstChild("Mine") or workspace
	nodeStorage = Instance.new("Folder")
	nodeStorage.Name = "OreNodeStorage"
	nodeStorage.Parent = game:GetService("ServerStorage")
	local seed = 7
	local function randomXZ(margin: number): (number, number)
		return rng:NextNumber(M.min.X + margin, M.max.X - margin), rng:NextNumber(M.min.Z + margin, M.max.Z - margin)
	end
	-- offen auf dem Schneefeld (halb im Schnee): der erste Fund in Sekunden
	for ore, count in M.node.surface do
		for _ = 1, count do
			local x, z = randomXZ(6)
			local p = Vector3.new(x, 0.3, z)
			if not nearLift(p) then
				seed += 1
				placeNode(ore, 1, p, seed)
			end
		end
	end
	for k, layer in M.layers do
		local pool = {}
		for ore, n in layer.veins do
			for _ = 1, math.max(1, math.floor(n / 2 + 0.5)) do
				table.insert(pool, ore)
			end
		end
		for i, ore in pool do
			seed += 1
			local x, z = randomXZ(5)
			local p: Vector3
			if i % 3 == 0 then
				-- auf dem Boden der Höhle unter dieser Schicht: sofort sichtbar
				p = Vector3.new(x, (layer.floor :: number) + 0.8, z)
				if nearLift(p) then
					continue
				end
			else
				-- im Gestein vergraben: beim Graben freilegen
				p = Vector3.new(x, rng:NextNumber((layer.bottom :: number) + 3, (layer.top :: number) - 4), z)
			end
			placeNode(ore, k, p, seed)
		end
	end
end

local function hitNode(player: Player, data: any, node: Node, hitPos: Vector3)
	local layer = M.layers[node.layer]
	local pick = MineService.CurrentPick(data)
	local def = Config.Ores[node.ore]
	if pick.tier < layer.tier then
		local need = Config.Picks[layer.tier + 1]
		hint(player, "hardnode", 4, string.format("%s ist zu hart für deine %s. Schmiede die %s.", def.name, pick.name, need.name), Color3.fromRGB(240, 170, 120))
		ctx.FX(hitPos, { kind = "dig", at = hitPos, color = def.color, blocked = true, owner = player.UserId }, nil, 80)
		return
	end
	local fast = ctx.Monetization.HasPass(player, "FastDig")
	local dmg = Config.DigAmount(pick.id, data.upgrades.pick or 0, node.layer, true, fast) * M.node.hitPower
	node.hp -= dmg
	local broke = node.hp <= 0
	ctx.FX(hitPos, { kind = "dig", at = hitPos, color = def.color, broke = broke, ore = true, owner = player.UserId }, nil, 120)
	if not broke then
		-- der Brocken bröckelt sichtbar
		local scale = 0.62 + 0.38 * math.clamp(node.hp / node.maxHp, 0, 1)
		pcall(function()
			node.model:ScaleTo(scale)
		end)
		return
	end
	local y = M.node.yield[node.ore] or { 1, 2 }
	addOre(player, data, node.ore, rng:NextInteger(y[1], y[2]), node.pivot.Position + Vector3.new(0, 3, 0), node.layer)
	data.stats.dug = (data.stats.dug or 0) + 1
	ctx.Progress.Track(player, "dig", "any", 1)
	node.respawnAt = os.clock() + M.node.respawn
	node.model.Parent = nodeStorage
	ctx.Boxes.Drop(player, "oreNode", "Im Erz gefunden")
	ctx.MarkDirty(player)
end

local function nodeLoop()
	while true do
		task.wait(4)
		local now = os.clock()
		for _, node in nodes do
			if node.respawnAt and now >= node.respawnAt then
				local blocked = false
				for _, p in Players:GetPlayers() do
					local r = rootOf(p)
					if r and (r.Position - node.pivot.Position).Magnitude < 10 then
						blocked = true
						break
					end
				end
				if not blocked then
					node.respawnAt = nil
					node.hp = node.maxHp
					pcall(function()
						node.model:ScaleTo(1)
					end)
					node.model:PivotTo(node.pivot)
					node.model.Parent = nodeFolder
				end
			end
		end
	end
end

-- „Erzsinn“: die Spitzhacke klingt hell, wenn ein vergrabener Brocken ganz nah ist
local function senseNodes(player: Player, at: Vector3)
	for _, node in nodes do
		if not node.respawnAt and (node.pivot.Position - at).Magnitude < 9 then
			local def = Config.Ores[node.ore]
			if hint(player, "sense", 7, "Deine Spitzhacke klingt hell – hier steckt " .. def.name .. " ganz in der Nähe!", def.color) then
				ctx.FX(at, { kind = "sense", at = node.pivot.Position, color = def.color }, player)
			end
			return
		end
	end
end

----------------------------------------------------------------------
-- Graben im Terrain: jeder Schlag schlägt einen runden Krater, der mit jedem Schlag tiefer wird
----------------------------------------------------------------------
function MineService.Dig(player: Player, hitPos: any, normal: any, target: any)
	local data = ctx.Data.Get(player)
	local root = rootOf(player)
	local now = os.clock()
	if not data or not root or ctx.Flying[player] or typeof(hitPos) ~= "Vector3" then
		return
	end
	if (lastDig[player] or 0) > now then
		return
	end
	lastDig[player] = now + M.digCooldown
	local reach = M.reach + 2 + (if ctx.Monetization.HasPass(player, "AutoCollect") then 6 else 0)
	-- Erzbrocken getroffen?
	if typeof(target) == "Instance" and nodeFolder and target:IsDescendantOf(nodeFolder) then
		local model = target
		while model and model.Parent ~= nodeFolder do
			model = model.Parent
		end
		local node = model and nodes[model :: Model]
		if node and not node.respawnAt and (node.pivot.Position - root.Position).Magnitude <= reach + 2 then
			hitNode(player, data, node, hitPos)
		end
		return
	end
	local n = if typeof(normal) == "Vector3" and normal.Magnitude > 0.1 then normal.Unit else Vector3.yAxis
	-- das erste feste Stück entlang der Schlagrichtung suchen (nach dem ersten Schlag liegt die Delle tiefer)
	local q: Vector3? = nil
	local idx = Vector3.zero
	for _, depth in { 0.8, 2.2, 3.6, 5.2, 7 } do
		local p = hitPos - n * depth
		local i = Vector3.new(math.floor(p.X / VOX), math.floor(p.Y / VOX), math.floor(p.Z / VOX))
		local ok, m, o = pcall(function()
			local mm, oo = terrain:ReadVoxels(Region3.new(i * VOX, (i + Vector3.one) * VOX), VOX)
			return mm[1][1][1], oo[1][1][1]
		end)
		if ok and m ~= AIR and (o :: number) > 0.04 then
			q, idx = p, i
			break
		end
	end
	if not q or not inBounds(q, 0.2) then
		return
	end
	if (q - root.Position).Magnitude > reach + 3 then
		return
	end
	local k = Config.CrustAt(q.Y)
	if not k then
		return
	end
	local pick = MineService.CurrentPick(data)
	local layer = M.layers[k]
	if pick.tier < layer.tier then
		local need = Config.Picks[layer.tier + 1]
		hint(player, "hard", 4, string.format("Zu hart! %s braucht die %s – schmiede sie am Amboss im Dorf.", layer.name, need.name), Color3.fromRGB(240, 170, 120))
		ctx.FX(q, { kind = "dig", at = hitPos, color = layer.color, blocked = true, owner = player.UserId }, nil, 80)
		return
	end
	-- Krater: das getroffene Stück voll, Nachbarn anteilig (Flächen > Kanten > Ecken), größere Spitzhacken greifen weiter
	local region = Region3.new((idx - Vector3.one) * VOX, (idx + Vector3.new(2, 2, 2)) * VOX)
	local mats, occs = terrain:ReadVoxels(region, VOX)
	local size = mats.Size
	local fast = ctx.Monetization.HasPass(player, "FastDig")
	local sharpen = data.upgrades.pick or 0
	local spread = 1 + pick.tier * 0.12
	local WEIGHT = { [0] = 1, [1] = 0.55 * spread, [2] = 0.28 * spread, [3] = 0.12 * spread }
	local cleared = 0
	local changed = false
	for x = 1, size.X do
		for y = 1, size.Y do
			for z = 1, size.Z do
				local occ = occs[x][y][z]
				local mat = mats[x][y][z]
				if occ <= 0 or mat == AIR then
					continue
				end
				local off = Vector3.new(x - 2, y - 2, z - 2)
				local vIdx = idx + off
				local center = vIdx * VOX + Vector3.new(VOX / 2, VOX / 2, VOX / 2)
				local w = WEIGHT[math.abs(off.X) + math.abs(off.Y) + math.abs(off.Z)] or 0
				-- nach oben (zur Luft hin) etwas mehr, damit sich die Grube öffnet statt nur ein Loch zu stanzen
				if off.Y > 0 then
					w *= 1.3
				end
				if w <= 0 then
					continue
				end
				local vk = Config.CrustAt(center.Y)
				if not vk or not inBounds(center, 0) or pick.tier < M.layers[vk].tier then
					continue
				end
				local key = keyOf(vIdx)
				local entry = dug[key]
				if entry then
					entry.t = now
				else
					dug[key] = { idx = vIdx, mat = mat, t = now }
				end
				local soft = if mat == Enum.Material.Snow then 1.7 else 1
				local left = occ - Config.DigAmount(pick.id, sharpen, vk, false, fast) * M.digStrength * soft * math.min(w, 1)
				if left <= 0.12 then
					left = 0
					mats[x][y][z] = AIR
					cleared += 1
				end
				occs[x][y][z] = left
				changed = true
			end
		end
	end
	if not changed then
		return
	end
	terrain:WriteVoxels(region, VOX, mats, occs)
	ctx.FX(q :: Vector3, { kind = "dig", at = hitPos, color = if layer.topMaterial and (q :: Vector3).Y > (layer.top :: number) - 4 then Color3.fromRGB(220, 228, 240) else layer.color, broke = cleared > 0, owner = player.UserId }, nil, 120)
	if cleared > 0 then
		data.stats.dug = (data.stats.dug or 0) + cleared
		ctx.Progress.Track(player, "dig", "any", cleared)
		senseNodes(player, q :: Vector3)
		ctx.MarkDirty(player)
	end
end

-- Abgetragenes Gestein wächst nach, wenn niemand in der Nähe ist (Erzadern auch)
local function regenLoop()
	while true do
		task.wait(5)
		local now = os.clock()
		local roots = {}
		for _, p in Players:GetPlayers() do
			local character = p.Character
			local r = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if r then
				table.insert(roots, r.Position)
			end
		end
		local budget = 300
		for key, entry in dug do
			if now - entry.t < M.regenSeconds then
				continue
			end
			local center = entry.idx * VOX + Vector3.new(VOX / 2, VOX / 2, VOX / 2)
			local near = false
			for _, pos in roots do
				if (pos - center).Magnitude < 20 then
					near = true
					break
				end
			end
			if near then
				continue
			end
			dug[key] = nil
			local region = Region3.new(entry.idx * VOX, entry.idx * VOX + Vector3.new(VOX, VOX, VOX))
			pcall(function()
				terrain:WriteVoxels(region, VOX, { { { entry.mat } } }, { { { 1 } } })
			end)
			budget -= 1
			if budget <= 0 then
				break
			end
		end
	end
end

----------------------------------------------------------------------
-- Förderkorb und Tiefe
----------------------------------------------------------------------
local function goUp(player: Player)
	local character = player.Character
	if character and not ctx.Flying[player] then
		ctx.Enemies.LeftDimension(player)
		character:PivotTo(ctx.World.mine.surfaceLift)
		MineService.Bank(player)
		ctx.MarkDirty(player)
	end
end
MineService.GoUp = goUp

function MineService.GoDown(player: Player)
	local data = ctx.Data.Get(player)
	local character = player.Character
	if not data or not character or ctx.Flying[player] then
		return
	end
	local level = ctx.World.mine.levels[math.clamp(data.mineDepth, 1, #ctx.World.mine.levels)]
	if data.mineDepth < 1 then
		ctx.Notify(player, "Der Förderkorb fährt nur in Höhlen, die du schon erreicht hast. Grab dich durch die Frostkruste!", Color3.fromRGB(220, 190, 150))
		return
	end
	character:PivotTo(level.liftLanding)
	ctx.MarkDirty(player)
end

local function depthLoop()
	while true do
		task.wait(0.5)
		for _, player in Players:GetPlayers() do
			local data = ctx.Data.Get(player)
			local root = rootOf(player)
			if not data or not root then
				continue
			end
			if root.Position.Y > -1 and MineService.BagCount(data) > 0 then
				MineService.Bank(player)
			end
			local level = Config.MineLevelAt(root.Position)
			if player:GetAttribute("MineLevel") ~= level then
				player:SetAttribute("MineLevel", level)
				ctx.MarkDirty(player)
			end
			if level > data.mineDepth then
				data.mineDepth = level
				local layer = M.layers[level]
				ctx.Remotes.Banner:FireClient(player, string.upper(layer.cavern), layer.light)
				ctx.Notify(player, "Neue Tiefe erreicht: " .. layer.cavern .. ". Der Förderkorb bringt dich ab jetzt direkt hierher.", layer.light)
				ctx.Progress.Track(player, "depth", tostring(level), 1)
				ctx.MarkDirty(player)
			end
		end
	end
end

----------------------------------------------------------------------
-- Reisen und das Tor
----------------------------------------------------------------------
function MineService.IsNearRamp(player: Player): boolean
	local root = rootOf(player)
	return root ~= nil and (root.Position - Config.PortalPosition).Magnitude <= 40
end

function MineService.Travel(player: Player, target: any, viaGate: boolean)
	local root = rootOf(player)
	if not root or ctx.Flying[player] then
		return
	end
	ctx.Flying[player] = true
	ctx.Remotes.LaunchFX:FireClient(player, target.def.name, TRAVEL_SECONDS, target.index, viaGate)
	ctx.Sound(player, "launch")
	root.Anchored = true
	task.spawn(function()
		pcall(function()
			player:RequestStreamAroundAsync(target.landing.Position, 3)
		end)
	end)
	task.wait(TRAVEL_SECONDS * 0.55)
	if root.Parent then
		root.CFrame = target.landing
	end
	task.wait(0.3)
	if root.Parent then
		root.Anchored = false
		root.AssemblyLinearVelocity = Vector3.zero
	end
	ctx.Flying[player] = false
	ctx.LastPlanet[player] = target
	ctx.MarkDirty(player)
end

-- Was fehlt noch für den nächsten Riss? (nil = alles da)
function MineService.GateMissing(data: any): string?
	local def = Config.Planets[data.maxPlanet + 1]
	if not def then
		return nil
	end
	local parts = {}
	local have = data.ores.shard or 0
	if have < def.required then
		table.insert(parts, string.format("%d Rissscherben (du hast %d)", def.required, have))
	end
	if data.level < def.minLevel then
		table.insert(parts, string.format("Level %d (du bist %d)", def.minLevel, data.level))
	end
	if def.needBoss and (data.defeated[def.needBoss] or 0) < 1 then
		table.insert(parts, "den Sieg über " .. Config.Enemies[def.needBoss].name .. " (Mine, Herz der Tiefe)")
	end
	return if #parts > 0 then table.concat(parts, " und ") else nil
end

function MineService.Launch(player: Player)
	local data = ctx.Data.Get(player)
	local root, humanoid = rootOf(player)
	if not data or not root or not humanoid or ctx.Flying[player] then
		return
	end
	local planets = ctx.World.planets
	local target = planets[data.maxPlanet + 1]
	if not target then
		ctx.Notify(player, "Alle Risse sind offen. Wähle dein Ziel unter „Die Risse“.", Color3.fromRGB(200, 180, 255))
		MineService.Travel(player, planets[#planets], true)
		return
	end
	local missing = MineService.GateMissing(data)
	if missing then
		if data.maxPlanet >= 1 then
			ctx.Notify(player, "Für " .. target.def.name .. " brauchst du noch " .. missing .. ". Das Tor bringt dich solange nach " .. planets[data.maxPlanet].def.name .. ".", Color3.fromRGB(200, 180, 255))
			MineService.Travel(player, planets[data.maxPlanet], true)
		else
			ctx.Notify(player, "Das Tor bleibt stumm. Es braucht " .. missing .. ". Rissscherben findest du lila leuchtend in der Mine.", Color3.fromRGB(220, 140, 140))
		end
		return
	end
	data.ores.shard -= target.def.required
	data.maxPlanet = target.index
	ctx.UpdateLeaderstats(player)
	data.stats.launches = (data.stats.launches or 0) + 1
	ctx.MarkDirty(player)
	ctx.Progress.Track(player, "launch", tostring(target.index), 1)
	ctx.Progress.AddXp(player, Config.Xp.launch)
	ctx.FX(Config.PortalPosition, { kind = "launch", at = ctx.World.rampTop }, nil, 300)
	MineService.Travel(player, target, true)
	ctx.Remotes.Discover:FireClient(player, target.index)
	ctx.Notify(player, "Ein neuer Riss. Ab jetzt kannst du über „Die Risse“ jederzeit hierher.", Color3.fromRGB(180, 160, 255))
	ctx.Progress.CheckState(player)
end

----------------------------------------------------------------------
-- Werkzeuge, Rüstung, Schmiede
----------------------------------------------------------------------
function MineService.GiveTools(player: Player)
	local data = ctx.Data.Get(player)
	local character = player.Character
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not data or not character or not backpack then
		return
	end
	if not data.weapons[data.equippedWeapon] or not Config.WeaponById[data.equippedWeapon] then
		data.equippedWeapon = "stick"
		data.weapons.stick = true
	end
	local held: string? = nil
	for _, container in { character, backpack } do
		for _, tool in container:GetChildren() do
			if tool:IsA("Tool") and (tool:GetAttribute("WeaponId") or tool:GetAttribute("Pickaxe")) then
				if container == character then
					held = if tool:GetAttribute("Pickaxe") then "pick" else "weapon"
				end
				tool:Destroy()
			end
		end
	end
	local weapon = Models.Weapon(data.equippedWeapon)
	weapon.Parent = backpack
	local pick = Models.Pickaxe(MineService.CurrentPick(data).id)
	pick.Parent = backpack
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid and held then
		humanoid:EquipTool(if held == "pick" then pick else weapon)
	end
end

function MineService.ApplyArmor(player: Player)
	local data = ctx.Data.Get(player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not data or not character or not humanoid then
		return
	end
	local old = character:FindFirstChild("ArmorSet")
	if old then
		old:Destroy()
	end
	local def = Config.ArmorById[data.equippedArmor]
	if def and not data.armors[def.id] then
		def = nil
		data.equippedArmor = ""
	end
	local ratio = if humanoid.MaxHealth > 0 then humanoid.Health / humanoid.MaxHealth else 1
	humanoid.MaxHealth = Config.Combat.playerHp + (if def then def.hp else 0)
	humanoid.Health = math.max(1, humanoid.MaxHealth * ratio)
	if not def then
		return
	end
	local torso = (character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")) :: BasePart?
	local model = Models.Armor(def.id)
	if not torso or not model then
		return
	end
	model.Name = "ArmorSet"
	for _, p in model:GetChildren() do
		if p:IsA("BasePart") then
			local offset = p.CFrame
			p.CFrame = torso.CFrame * offset
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = torso
			weld.Part1 = p
			weld.Parent = p
		end
	end
	model.Parent = character
end

local function nearForge(player: Player): boolean
	local root = rootOf(player)
	return root ~= nil and (root.Position - ctx.World.mine.forgePos).Magnitude <= FORGE_RANGE
end

local function hasRecipe(data: any, recipe: Config.Recipe): boolean
	for id, n in (recipe.ores or {}) :: { [string]: number } do
		if (data.ores[id] or 0) < n then
			return false
		end
	end
	for id, n in (recipe.trophies or {}) :: { [string]: number } do
		if (data.trophies[id] or 0) < n then
			return false
		end
	end
	return data.coins >= (recipe.coins or 0)
end

local function pay(data: any, recipe: Config.Recipe)
	for id, n in (recipe.ores or {}) :: { [string]: number } do
		data.ores[id] -= n
	end
	for id, n in (recipe.trophies or {}) :: { [string]: number } do
		data.trophies[id] -= n
	end
	data.coins -= recipe.coins or 0
end

function MineService.Equip(player: Player, kind: any, id: any): (boolean, string)
	local data = ctx.Data.Get(player)
	if not data or type(id) ~= "string" then
		return false, "Ungültig"
	end
	if kind == "weapon" then
		local def = Config.WeaponById[id]
		if not def or not data.weapons[id] then
			return false, "Diese Waffe besitzt du nicht."
		end
		data.equippedWeapon = id
		MineService.GiveTools(player)
		ctx.MarkDirty(player)
		return true, def.name .. " ausgerüstet."
	elseif kind == "pick" then
		local def = Config.PickById[id]
		if not def or not data.picks[id] then
			return false, "Diese Spitzhacke besitzt du nicht."
		end
		data.equippedPick = id
		MineService.GiveTools(player)
		ctx.MarkDirty(player)
		return true, def.name .. " in der Hand."
	elseif kind == "armor" then
		if id == "" then
			data.equippedArmor = ""
			MineService.ApplyArmor(player)
			ctx.MarkDirty(player)
			return true, "Rüstung abgelegt."
		end
		local def = Config.ArmorById[id]
		if not def or not data.armors[id] then
			return false, "Diese Rüstung besitzt du nicht."
		end
		data.equippedArmor = id
		MineService.ApplyArmor(player)
		ctx.MarkDirty(player)
		return true, def.name .. " angelegt."
	end
	return false, "Ungültig"
end

function MineService.Craft(player: Player, kind: any, id: any): (boolean, string)
	local data = ctx.Data.Get(player)
	if not data or type(id) ~= "string" then
		return false, "Ungültig"
	end
	local def: any = if kind == "weapon" then Config.WeaponById[id] elseif kind == "armor" then Config.ArmorById[id] elseif kind == "pick" then Config.PickById[id] else nil
	if not def then
		return false, "Ungültig"
	end
	local owned = if kind == "weapon" then data.weapons[id] elseif kind == "pick" then data.picks[id] else data.armors[id]
	if owned then
		return MineService.Equip(player, kind, id)
	end
	if not nearForge(player) then
		return false, "Geschmiedet wird nur am Amboss der Schmiede im Dorf."
	end
	if data.level < def.level then
		return false, "Dafür brauchst du Level " .. def.level .. "."
	end
	if not hasRecipe(data, def.recipe) then
		return false, "Dir fehlen noch Erze oder Trophäen."
	end
	pay(data, def.recipe)
	if kind == "weapon" then
		data.weapons[id] = true
		data.equippedWeapon = id
		MineService.GiveTools(player)
	elseif kind == "pick" then
		data.picks[id] = true
		data.equippedPick = id
		MineService.GiveTools(player)
	else
		data.armors[id] = true
		data.equippedArmor = id
		MineService.ApplyArmor(player)
	end
	data.stats.crafted = (data.stats.crafted or 0) + 1
	ctx.Progress.AddXp(player, Config.Xp.craft)
	ctx.Progress.Track(player, "craft", id, 1)
	ctx.Progress.CheckState(player)
	ctx.Remotes.Banner:FireClient(player, string.upper(def.name), if kind == "pick" then def.head else def.color)
	ctx.Sound(player, "forge")
	ctx.FX(ctx.World.mine.forgePos, { kind = "forge", at = ctx.World.mine.forgePos + Vector3.new(3, 5, 0), color = if kind == "pick" then def.head else def.color }, nil, 120)
	ctx.UpdateLeaderstats(player)
	ctx.MarkDirty(player)
	return true, def.name .. " geschmiedet!"
end

function MineService.Attack(player: Player, dir: Vector3)
	local data = ctx.Data.Get(player)
	if not data then
		return
	end
	local weapon = Config.WeaponById[data.equippedWeapon] or Config.WeaponById.stick
	local now = os.clock()
	if (lastAttack[player] or 0) > now then
		return
	end
	lastAttack[player] = now + weapon.cooldown * 0.85
	ctx.Enemies.Attack(player, weapon, dir)
end

function MineService.CleanupPlayer(player: Player)
	lastDig[player] = nil
	lastAttack[player] = nil
	lastHint[player] = nil
	pendingLoss[player] = nil
end

function MineService.Init(c: any)
	ctx = c
	local mine = ctx.World.mine
	ctx.World.rampPrompt.Triggered:Connect(function(player)
		MineService.Launch(player)
	end)
	mine.surfacePrompt.Triggered:Connect(MineService.GoDown)
	for _, level in mine.levels do
		level.prompt.Triggered:Connect(goUp)
	end
	mine.forgePrompt.Triggered:Connect(function(player)
		ctx.Remotes.OpenForge:FireClient(player)
	end)
	buildNodes()
	task.spawn(regenLoop)
	task.spawn(depthLoop)
	task.spawn(nodeLoop)
end

return MineService
