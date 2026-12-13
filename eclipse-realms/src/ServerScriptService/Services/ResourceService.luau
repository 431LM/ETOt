--!strict
-- ResourceService: abbaubare Rohstoffe in Verdantia.
--   Schlagen (ANGRIFF): Bäume -> Holz (+Faser), Felsen -> Stein, Erzfelsen -> Eisenerz/Golderz, Kristalle -> Mondkristall.
--   Sammeln (Taste E / Antippen): Beerenbüsche, Faserbüsche, Heilkraut.
--   Der Server prüft Reichweite, Blickrichtung, Werkzeug-Stufe und Abklingzeit; Erträge skalieren mit dem Werkzeug.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Items = require(ReplicatedStorage.Shared.Items)
local Models = require(ReplicatedStorage.Shared.Models)

local ResourceService = {}

type Node = {
	uid: number,
	kind: string, -- tree | rock | iron | gold | crystal | bush | herb
	model: Model,
	pos: Vector3,
	radius: number,
	hp: number,
	maxHp: number,
	respawnAt: number?,
	berries: boolean,
	prompt: ProximityPrompt?,
}

-- kind -> { tool, minTier, hp, item, extra }
local NODE = {
	tree = { tool = "axe", minTier = 0, hp = 30, item = "wood", xp = 1 },
	rock = { tool = "pick", minTier = 0, hp = 30, item = "stone", xp = 1 },
	iron = { tool = "pick", minTier = 1, hp = 36, item = "iron_ore", xp = 3 },
	gold = { tool = "pick", minTier = 2, hp = 30, item = "gold_ore", xp = 6 },
	crystal = { tool = "pick", minTier = 2, hp = 24, item = "crystal", xp = 8 },
}
local TOOL_NAMES = { axe = "ein Beil", pick = "eine Spitzhacke" }

local ctx: any
local nodes: { Node } = {}
local folder: Folder
local storage: Folder
local rng = Random.new(Config.World.seed + 11)
local nextUid = 0

local function add(kind: string, model: Model, pos: Vector3, radius: number): Node
	nextUid += 1
	local spec = NODE[kind]
	local node: Node = {
		uid = nextUid,
		kind = kind,
		model = model,
		pos = pos,
		radius = radius,
		hp = if spec then spec.hp else 1,
		maxHp = if spec then spec.hp else 1,
		respawnAt = nil,
		berries = model:FindFirstChild("Berry") ~= nil,
		prompt = nil,
	}
	model:SetAttribute("Node", kind)
	model:SetAttribute("NodeUid", node.uid)
	model.Parent = folder
	table.insert(nodes, node)
	return node
end

local function place(model: Model, pos: Vector3, yaw: number)
	model:PivotTo(CFrame.new(pos) * CFrame.Angles(0, yaw, 0))
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			-- Blätterkronen und Kräuter blockieren nicht
			if d.Material == Enum.Material.LeafyGrass or d.Material == Enum.Material.Grass or d.Material == Enum.Material.Neon or d.Name == "Berry" then
				d.CanCollide = false
			end
		end
	end
end

local function free(pos: Vector3, minDist: number): boolean
	for _, n in nodes do
		if (n.pos - pos).Magnitude < minDist then
			return false
		end
	end
	return true
end

-- zufälliger Punkt im passenden Gebiet
local function sample(biomes: { [string]: boolean }, minDist: number): Vector3?
	local W = ctx.World
	local half = Config.World.halfSize - 55
	for _ = 1, 60 do
		local x, z = rng:NextNumber(-half, half), rng:NextNumber(-half, half)
		local biome = W.Biome(x, z)
		if biomes[biome] and W.RiverDistance(x, z) > 16 then
			local y = W.HeightAt(x, z)
			local p = Vector3.new(x, y, z)
			if y > Config.World.waterLevel + 1 and free(p, minDist) and (p - W.CaveEntrance).Magnitude > 16 then
				return p
			end
		end
	end
	return nil
end

local function promptFor(node: Node, text: string)
	local part = node.model.PrimaryPart :: BasePart
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = text
	prompt.ObjectText = if node.kind == "herb" then "Heilkraut" elseif node.berries then "Beerenbusch" else "Faserbusch"
	prompt.HoldDuration = 0.35
	prompt.MaxActivationDistance = 9
	prompt.RequiresLineOfSight = false
	prompt.Parent = part
	node.prompt = prompt
	prompt.Triggered:Connect(function(player)
		ResourceService.Pick(player, node)
	end)
end

local function spawnAll()
	local forest = { forest = true }
	local open = { meadow = true, forest = true, hills = true }
	-- Bäume: dichter Wald, lockere Lichtungen
	for i = 1, 170 do
		local p = sample(if i <= 140 then forest else { meadow = true, ruins = true }, 10)
		if p then
			local m = Models.Tree(rng, if rng:NextNumber() < 0.35 then "pine" else "oak")
			place(m, p - Vector3.new(0, 0.6, 0), rng:NextNumber(0, math.pi * 2))
			add("tree", m, p, 2.5)
		end
	end
	for _ = 1, 70 do
		local p = sample(open, 9)
		if p then
			local m = Models.Rock(rng, rng:NextNumber(4.5, 7))
			place(m, p - Vector3.new(0, 0.8, 0), rng:NextNumber(0, math.pi * 2))
			add("rock", m, p, 3.5)
		end
	end
	for i = 1, 22 do
		local p = sample(if i <= 16 then { hills = true } else forest, 9)
		if p then
			local m = Models.OreRock(rng, "iron")
			place(m, p - Vector3.new(0, 0.8, 0), rng:NextNumber(0, math.pi * 2))
			add("iron", m, p, 3.5)
		end
	end
	for i = 1, 60 do
		local p = sample(open, 7)
		if p then
			local m = Models.Bush(rng, i % 2 == 0)
			place(m, p - Vector3.new(0, 0.4, 0), rng:NextNumber(0, math.pi * 2))
			local node = add("bush", m, p, 2.5)
			promptFor(node, "Sammeln")
		end
	end
	for _ = 1, 36 do
		local p = sample({ forest = true, ruins = true }, 6)
		if p then
			local m = Models.Herb(rng)
			place(m, p, 0)
			local node = add("herb", m, p, 1)
			promptFor(node, "Pflücken")
		end
	end
	-- Höhle: Kristalle und Gold in der Kammer
	local c = ctx.World.CaveChamber
	for i = 1, 9 do
		local a = i / 9 * math.pi * 2
		local r = 6 + (i % 3) * 2.5
		local p = Vector3.new(c.X + math.cos(a) * r, c.Y, c.Z + math.sin(a) * r)
		local kind = if i % 3 == 0 then "gold" else "crystal"
		local m = Models.OreRock(rng, kind)
		m:ScaleTo(0.75)
		place(m, p - Vector3.new(0, 0.5, 0), a)
		add(kind, m, p, 3)
	end
end

----------------------------------------------------------------------
-- Abbauen
----------------------------------------------------------------------
local function gatherBonus(player: Player): number
	local data = ctx.Data.Get(player)
	return 1 + 0.15 * (if data then data.talents.gatherer or 0 else 0)
end

local function deplete(node: Node)
	node.respawnAt = os.clock() + Config.Resources.respawnSeconds * (if node.kind == "crystal" or node.kind == "gold" then 2 else 1)
	ctx.FXAll(node.pos, { kind = "deplete", node = node.kind, at = node.pos + Vector3.new(0, 2, 0) })
	node.model.Parent = storage
end

-- Ein Schlag (vom Kampfsystem weitergereicht, wenn kein Gegner getroffen wurde)
function ResourceService.TryHit(player: Player, root: BasePart, look: Vector3, held: Items.ItemDef?): boolean
	local best, bestD = nil, math.huge
	local origin = root.Position
	for _, n in nodes do
		if n.respawnAt or not NODE[n.kind] then
			continue
		end
		local to = (n.pos + Vector3.new(0, 2, 0)) - origin
		local flat = Vector3.new(to.X, 0, to.Z)
		local d = flat.Magnitude - n.radius
		if d <= Config.Resources.reach and math.abs(to.Y) < 12 then
			local dot = if flat.Magnitude > 0.1 then flat.Unit:Dot(Vector3.new(look.X, 0, look.Z).Unit) else 1
			-- bevorzugt, was genau vor dir liegt (nicht nur das Nächste)
			local score = d + (1 - dot) * 8
			if dot > 0.25 and score < bestD then
				best, bestD = n, score
			end
		end
	end
	if not best then
		return false
	end
	local spec = NODE[best.kind]
	local tool = held and held.tool
	local tier = if tool and tool.type == spec.tool then tool.tier else 0
	if tier < spec.minTier then
		ctx.Notify(player, "Dafür brauchst du " .. TOOL_NAMES[spec.tool] .. (if spec.minTier >= 2 then " aus Eisen." else "."), Color3.fromRGB(255, 190, 120))
		ctx.FX(player, { kind = "gather", node = best.kind, at = best.pos + Vector3.new(0, 2.5, 0), blocked = true })
		return true
	end
	local power = if tool and tool.type == spec.tool then tool.power else 1
	local dmg = math.min(power, best.hp)
	best.hp -= dmg
	local amount = math.max(1, math.floor(dmg * gatherBonus(player) + rng:NextNumber()))
	if best.kind == "iron" or best.kind == "gold" or best.kind == "crystal" then
		amount = math.max(1, math.floor(amount * 0.5 + rng:NextNumber()))
	end
	local got = ctx.Inventory.Give(player, spec.item, amount)
	local extra = nil
	if best.kind == "tree" and rng:NextNumber() < 0.35 then
		extra = "fiber"
		ctx.Inventory.Give(player, "fiber", 1)
	elseif best.kind == "iron" and rng:NextNumber() < 0.5 then
		extra = "stone"
		ctx.Inventory.Give(player, "stone", 1)
	end
	if got > 0 then
		ctx.Quest.Track(player, "gather", spec.item, got)
		ctx.Player.AddXp(player, spec.xp)
		local data = ctx.Data.Get(player)
		if data then
			data.stats.gathered = (data.stats.gathered or 0) + got
		end
	end
	ctx.FX(player, { kind = "gather", node = best.kind, at = best.pos + Vector3.new(0, 2.5, 0), item = spec.item, n = got, extra = extra })
	ctx.FXAll(best.pos, { kind = "hitNode", node = best.kind, at = best.pos + Vector3.new(0, 2.5, 0) }, player)
	if best.hp <= 0 then
		deplete(best)
	end
	return true
end

-- Sammeln per Prompt (Büsche, Kräuter)
function ResourceService.Pick(player: Player, node: Node)
	local _, root = ctx.Player.Humanoid(player)
	if not root or node.respawnAt or (root.Position - node.pos).Magnitude > 12 then
		return
	end
	if not ctx.Guard.Rate(player, "pick", 0.3) then
		return
	end
	local bonus = gatherBonus(player)
	if node.kind == "herb" then
		local n = ctx.Inventory.Give(player, "herb", math.floor(rng:NextInteger(1, 2) * bonus + 0.3))
		ctx.Quest.Track(player, "gather", "herb", n)
	else
		local f = ctx.Inventory.Give(player, "fiber", math.floor(rng:NextInteger(2, 4) * bonus + 0.3))
		ctx.Quest.Track(player, "gather", "fiber", f)
		if node.berries then
			local b = ctx.Inventory.Give(player, "berry", rng:NextInteger(2, 3))
			ctx.Quest.Track(player, "gather", "berry", b)
		end
	end
	ctx.Player.AddXp(player, 1)
	ctx.FX(player, { kind = "gather", node = node.kind, at = node.pos + Vector3.new(0, 1.5, 0) })
	node.respawnAt = os.clock() + Config.Resources.respawnSeconds * 0.6
	if node.prompt then
		node.prompt.Enabled = false
	end
	for _, d in node.model:GetDescendants() do
		if d:IsA("BasePart") and (d.Name == "Berry" or node.kind == "herb") then
			d.Transparency = 1
		end
	end
end

-- Nächster verfügbarer Rohstoff einer Art (für den Leitpfeil)
function ResourceService.Nearest(kind: string, from: Vector3): Vector3?
	local best, bestD = nil, math.huge
	for _, n in nodes do
		if n.kind == kind and not n.respawnAt then
			local d = (n.pos - from).Magnitude
			if d < bestD then
				best, bestD = n.pos, d
			end
		end
	end
	return best
end

local function respawnLoop()
	while true do
		task.wait(2)
		local now = os.clock()
		for _, n in nodes do
			if n.respawnAt and now >= n.respawnAt then
				if ctx.Build.Occupied(n.pos, n.radius + 1) then
					n.respawnAt = now + 60 -- jemand hat hier gebaut: später erneut versuchen
					continue
				end
				n.respawnAt = nil
				n.hp = n.maxHp
				if n.model.Parent == storage then
					n.model.Parent = folder
				end
				if n.prompt then
					n.prompt.Enabled = true
				end
				for _, d in n.model:GetDescendants() do
					if d:IsA("BasePart") and (d.Name == "Berry" or n.kind == "herb") and d.Transparency == 1 then
						d.Transparency = 0
					end
				end
			end
		end
	end
end

function ResourceService.Count(): number
	return #nodes
end

function ResourceService.Init(c: any)
	ctx = c
	folder = workspace:WaitForChild("Resources") :: Folder
	storage = Instance.new("Folder")
	storage.Name = "DepletedResources"
	storage.Parent = ServerStorage
	spawnAll()
	task.spawn(respawnLoop)
end

ResourceService.NodeSpec = NODE
ResourceService.Items = Items

return ResourceService
