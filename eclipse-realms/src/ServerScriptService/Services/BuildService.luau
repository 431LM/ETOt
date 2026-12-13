--!strict
-- BuildService: Rasterbau mit Statik, Besitz, Kosten, Ausbau, Abriss, Truhen, Türen, Schlafstelle und Raid-Schaden.
--
-- Schlüssel (global eindeutig, verhindert Überlappung zwischen Spielern):
--   F:gx:gz          Fundament              C:gx:gz:L   Decke auf Ebene L (1..maxLevels)
--   E:ex:ez:L        Wand/Türrahmen/Fenster  D:ex:ez:L   Tür im Türrahmen
--   R:gx:gz:L        Treppe auf Ebene L      X:n         freistehendes Objekt (Feuer, Werkbank …)
-- Statik: Wände brauchen ein Fundament (Ebene 0) oder eine Wand/Decke darunter, Decken eine tragende Wand
-- (oder eine direkt getragene Nachbardecke = 1 Feld Überhang). Fällt ein Träger weg, stürzt alles Abhängige ein.
-- Schutz: neue Teile sind 15 Minuten unzerstörbar. Basen existieren nur, solange ihr Besitzer online ist
-- (vollständiger Offline-Raid-Schutz). Eigene Teile kann man nicht beschädigen.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Buildings = require(ReplicatedStorage.Shared.Buildings)
local Config = require(ReplicatedStorage.Shared.Config)
local Items = require(ReplicatedStorage.Shared.Items)
local Models = require(ReplicatedStorage.Shared.Models)

local BuildService = {}

export type Piece = {
	key: string,
	id: string,
	tier: string?,
	owner: Player,
	kind: string, -- F | C | E | D | R | X
	a: number,
	b: number,
	level: number,
	rot: number,
	topY: number,
	x: number,
	y: number,
	z: number,
	hp: number,
	maxHp: number,
	placedAt: number, -- os.time()
	model: Model,
	storage: { [string]: { i: string, n: number } }?,
	open: boolean,
}

local ctx: any
local occ: { [string]: Piece } = {}
local owned: { [Player]: { [string]: Piece } } = {}
local NONE: { [string]: Piece } = {}

local function ownedBy(player: Player): { [string]: Piece }
	return owned[player] or NONE
end
local openChest: { [Player]: Piece } = {}
local lastWarn: { [Player]: number } = {}
local freeCounter = 0
local folder: Folder
local B = Config.Build
local G, H = Buildings.G, Buildings.H
local LIMITS = { bed = 1, chest = 8, campfire = 4, workbench = 2, forge = 2 }

local function pieceCount(player: Player): number
	local n = 0
	for _ in ownedBy(player) do
		n += 1
	end
	return n
end

local function countOf(player: Player, id: string): number
	local n = 0
	for _, p in ownedBy(player) do
		if p.id == id then
			n += 1
		end
	end
	return n
end

local function mine(player: Player, key: string): Piece?
	local p = occ[key]
	if p and p.owner == player then
		return p
	end
	return nil
end

local function cellKey(gx: number, gz: number): string
	return "F:" .. gx .. ":" .. gz
end

local function ceilKey(gx: number, gz: number, l: number): string
	return "C:" .. gx .. ":" .. gz .. ":" .. l
end

local function edgeKey(ex: number, ez: number, l: number): string
	return "E:" .. ex .. ":" .. ez .. ":" .. l
end

local function wallLike(p: Piece?): boolean
	return p ~= nil and p.kind == "E"
end

----------------------------------------------------------------------
-- Statik
----------------------------------------------------------------------
local function ceilingDirect(owner: Player, gx: number, gz: number, l: number): boolean
	for side = 0, 3 do
		local ex, ez = Buildings.EdgeOf(gx, gz, side)
		local w = occ[edgeKey(ex, ez, l - 1)]
		if wallLike(w) and (w :: Piece).owner == owner then
			return true
		end
	end
	return false
end

-- Trägt etwas dieses Teil (bzw. ein geplantes Teil an dieser Stelle)? Liefert die Bezugshöhe (topY) des Trägers.
local function support(owner: Player, kind: string, a: number, b: number, l: number): (boolean, number?)
	if kind == "E" then
		if l == 0 then
			for _, c in Buildings.EdgeCells(a, b) do
				local f = occ[cellKey(c[1], c[2])]
				if f and f.owner == owner then
					return true, f.topY
				end
			end
			return false, nil
		end
		local below = occ[edgeKey(a, b, l - 1)]
		if wallLike(below) and (below :: Piece).owner == owner then
			return true, (below :: Piece).topY
		end
		for _, c in Buildings.EdgeCells(a, b) do
			local ce = occ[ceilKey(c[1], c[2], l)]
			if ce and ce.owner == owner then
				return true, ce.topY
			end
		end
		return false, nil
	elseif kind == "C" then
		for side = 0, 3 do
			local ex, ez = Buildings.EdgeOf(a, b, side)
			local w = occ[edgeKey(ex, ez, l - 1)]
			if wallLike(w) and (w :: Piece).owner == owner then
				return true, (w :: Piece).topY
			end
		end
		for _, d in Buildings.Side do
			local n = occ[ceilKey(a + d[1], b + d[2], l)]
			if n and n.owner == owner and ceilingDirect(owner, a + d[1], b + d[2], l) then
				return true, n.topY
			end
		end
		return false, nil
	elseif kind == "R" then
		local base = if l == 0 then occ[cellKey(a, b)] else occ[ceilKey(a, b, l)]
		if base and base.owner == owner then
			return true, base.topY
		end
		return false, nil
	elseif kind == "D" then
		local frame = occ[edgeKey(a, b, l)]
		if frame and frame.owner == owner and frame.id == "doorway" then
			return true, frame.topY
		end
		return false, nil
	end
	return true, nil
end

local function stillSupported(p: Piece): boolean
	if p.kind == "F" then
		return true
	end
	if p.kind == "X" then
		if p.level < 0 then
			return true -- auf dem Gelände
		end
		local gx, gz = Buildings.WorldToCell(p.x, p.z)
		local base = if p.level == 0 then occ[cellKey(gx, gz)] else occ[ceilKey(gx, gz, p.level)]
		return base ~= nil and base.owner == p.owner
	end
	local ok = support(p.owner, p.kind, p.a, p.b, p.level)
	return ok
end

----------------------------------------------------------------------
-- Modelle
----------------------------------------------------------------------
local function geometry(p: Piece): (CFrame, Vector3)
	if p.kind == "F" then
		return Buildings.Geometry("foundation", p.a, p.b, 0, 0, p.topY)
	elseif p.kind == "C" then
		return Buildings.Geometry("ceiling", p.a, p.b, p.level, 0, p.topY)
	elseif p.kind == "R" then
		return Buildings.Geometry("ramp", p.a, p.b, p.level, p.rot, p.topY)
	end
	return Buildings.Geometry("wall", p.a, p.b, p.level, 0, p.topY)
end

local function doorPivot(p: Piece): CFrame
	local cf = geometry(p)
	if p.open then
		-- um die Angel (linke Kante) nach innen drehen
		local hinge = cf * CFrame.new(-1.75, 0, 0)
		return hinge * CFrame.Angles(0, math.rad(95), 0) * CFrame.new(1.75, 0, 0)
	end
	return cf
end

local function setOpen(p: Piece, open: boolean)
	p.open = open
	local closed = geometry(p)
	local target = doorPivot(p)
	local offset = closed:ToObjectSpace(target)
	local base = p.model:GetAttribute("ClosedPivot")
	if typeof(base) == "CFrame" then
		p.model:PivotTo(base * offset)
	end
	for _, d in p.model:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide = not open
		end
	end
	p.model:SetAttribute("Open", open)
end

local function onDoor(player: Player, p: Piece)
	local _, root = ctx.Player.Humanoid(player)
	if not root or (root.Position - p.model:GetPivot().Position).Magnitude > 12 then
		return
	end
	if p.owner ~= player then
		ctx.Notify(player, "Verschlossen – das ist die Tür von " .. p.owner.DisplayName .. ".", Color3.fromRGB(255, 170, 120))
		return
	end
	if not ctx.Guard.Rate(player, "door", 0.4) then
		return
	end
	setOpen(p, not p.open)
	local prompt = p.model:FindFirstChildWhichIsA("ProximityPrompt", true)
	if prompt then
		prompt.ActionText = if p.open then "Schließen" else "Öffnen"
	end
	ctx.FXAll(p.model:GetPivot().Position, { kind = "door", open = p.open })
end

local function addPrompt(p: Piece, action: string, object: string, onTrigger: (Player) -> ())
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = action
	prompt.ObjectText = object
	prompt.HoldDuration = 0.2
	prompt.MaxActivationDistance = 9
	prompt.RequiresLineOfSight = false
	prompt.Parent = p.model.PrimaryPart
	prompt.Triggered:Connect(onTrigger)
end

local function buildModel(p: Piece)
	local def = Buildings.ById[p.id]
	local model: Model
	if p.kind == "X" then
		model = Models.Deployable(p.id, CFrame.new(p.x, p.y, p.z) * CFrame.Angles(0, math.rad(p.rot * 90), 0))
		if def.station then
			model:SetAttribute("Station", def.station)
		end
	else
		local cf, size = geometry(p)
		model = Models.Piece(p.id, p.tier, cf, size)
		if p.kind == "F" then
			-- Sockel bis zum Boden, damit am Hang nichts schwebt
			local x, z = Buildings.CellCenter(p.a, p.b)
			local low = math.huge
			for _, o in { { 0, 0 }, { -3.5, -3.5 }, { 3.5, -3.5 }, { -3.5, 3.5 }, { 3.5, 3.5 } } do
				low = math.min(low, ctx.World.HeightAt(x + o[1], z + o[2]))
			end
			local bottom = p.topY - Buildings.FoundationThickness
			if bottom - low > 0.2 then
				local tier = Buildings.TierById[p.tier or "wood"]
				local hgt = bottom - low + 1
				Models.Part(model, Vector3.new(G - 0.6, hgt, G - 0.6), CFrame.new(x, bottom - hgt / 2 + 0.05, z), tier.trim, Enum.Material.Cobblestone)
			end
		end
		if p.kind == "D" then
			model:SetAttribute("ClosedPivot", model:GetPivot())
		end
	end
	model:SetAttribute("PieceKey", p.key)
	model:SetAttribute("PieceId", p.id)
	model:SetAttribute("Tier", p.tier or "")
	model:SetAttribute("Owner", p.owner.UserId)
	model:SetAttribute("OwnerName", p.owner.DisplayName)
	model:SetAttribute("TopY", p.topY)
	model:SetAttribute("Level", p.level)
	model:SetAttribute("Hp", math.floor(p.hp))
	model:SetAttribute("MaxHp", p.maxHp)
	model:SetAttribute("ProtectedUntil", p.placedAt + B.protectSeconds)
	local holder = folder:FindFirstChild(tostring(p.owner.UserId))
	if not holder then
		local f = Instance.new("Folder")
		f.Name = tostring(p.owner.UserId)
		f.Parent = folder
		holder = f
	end
	model.Parent = holder
	p.model = model
	if p.kind == "D" then
		addPrompt(p, if p.open then "Schließen" else "Öffnen", "Tür", function(pl)
			onDoor(pl, p)
		end)
		if p.open then
			setOpen(p, true)
		end
	elseif def.storage then
		addPrompt(p, "Öffnen", "Truhe von " .. p.owner.DisplayName, function(pl)
			BuildService.OpenChest(pl, p)
		end)
	end
end

----------------------------------------------------------------------
-- Speichern
----------------------------------------------------------------------
local function record(p: Piece): { [string]: any }
	local r: { [string]: any } = { p = p.id, k = p.kind, ts = p.placedAt, hp = math.floor(p.hp / p.maxHp * 1000) / 1000 }
	if p.tier then
		r.t = p.tier
	end
	if p.kind == "X" then
		r.x, r.y, r.z, r.r, r.l = math.floor(p.x * 10) / 10, math.floor(p.y * 100) / 100, math.floor(p.z * 10) / 10, p.rot, p.level
	else
		r.a, r.b, r.l, r.r = p.a, p.b, p.level, p.rot
	end
	if p.storage then
		r.s = p.storage
	end
	if p.open then
		r.o = true
	end
	return r
end

local function sync(player: Player)
	local data = ctx.Data.Get(player)
	if not data then
		return
	end
	local list = {}
	for _, p in ownedBy(player) do
		table.insert(list, record(p))
	end
	data.pieces = list
	ctx.MarkDirty(player)
end

----------------------------------------------------------------------
-- Registrieren / Entfernen
----------------------------------------------------------------------
local function register(p: Piece)
	occ[p.key] = p
	owned[p.owner] = owned[p.owner] or {}
	owned[p.owner][p.key] = p
	buildModel(p)
end

local function unregister(p: Piece, dropStorage: boolean)
	occ[p.key] = nil
	if owned[p.owner] then
		owned[p.owner][p.key] = nil
	end
	for pl, chest in openChest do
		if chest == p then
			openChest[pl] = nil
			ctx.Remotes.Chest:FireClient(pl, { open = false })
		end
	end
	if p.storage and dropStorage then
		local items: { [string]: number } = {}
		for _, s in p.storage do
			items[s.i] = (items[s.i] or 0) + s.n
		end
		ctx.Combat.DropBag(p.model:GetPivot().Position, items, "Inhalt einer Truhe", p.owner.UserId)
	end
	local data = ctx.Data.Get(p.owner)
	if data and data.bed == p.key then
		data.bed = nil
	end
	p.model:Destroy()
end

-- Entfernt alles, was nicht mehr getragen wird. Liefert die Zahl eingestürzter Teile.
local function collapse(owner: Player, at: Vector3?): number
	local fallen = 0
	for _ = 1, 12 do
		local changed = false
		for _, p in table.clone(ownedBy(owner)) do
			if not stillSupported(p) then
				if at then
					ctx.FXAll(p.model:GetPivot().Position, { kind = "collapse", at = p.model:GetPivot().Position })
				end
				unregister(p, true)
				fallen += 1
				changed = true
			end
		end
		if not changed then
			break
		end
	end
	return fallen
end

----------------------------------------------------------------------
-- Prüfung einer Platzierung
----------------------------------------------------------------------
local function blockedByNature(center: Vector3, radius: number): boolean
	local res = workspace:FindFirstChild("Resources")
	if not res then
		return false
	end
	for _, m in res:GetChildren() do
		if m:IsA("Model") then
			local pos = m:GetPivot().Position
			if math.abs(pos.X - center.X) < radius and math.abs(pos.Z - center.Z) < radius and math.abs(pos.Y - center.Y) < 16 then
				return true
			end
		end
	end
	return false
end

local function blockedByPlayers(builder: Player, cf: CFrame, size: Vector3): boolean
	for _, other in Players:GetPlayers() do
		if other ~= builder then
			local _, root = ctx.Player.Humanoid(other)
			if root then
				local l = cf:PointToObjectSpace(root.Position)
				if math.abs(l.X) < size.X / 2 + 1.5 and math.abs(l.Y) < size.Y / 2 + 3 and math.abs(l.Z) < size.Z / 2 + 1.5 then
					return true
				end
			end
		end
	end
	return false
end

local function foundationTop(player: Player, gx: number, gz: number): (number?, string?)
	local W = ctx.World
	local x, z = Buildings.CellCenter(gx, gz)
	local hi, lo = -math.huge, math.huge
	for _, o in { { 0, 0 }, { -3.5, -3.5 }, { 3.5, -3.5 }, { -3.5, 3.5 }, { 3.5, 3.5 } } do
		local h = W.HeightAt(x + o[1], z + o[2])
		hi, lo = math.max(hi, h), math.min(lo, h)
	end
	if hi - lo > 3.2 then
		return nil, "Der Boden ist hier zu steil."
	end
	if W.RiverDistance(x, z) < 8 then
		return nil, "Nicht im Fluss bauen."
	end
	local want = hi + 0.5
	for _, d in Buildings.Side do
		local n = mine(player, cellKey(gx + d[1], gz + d[2]))
		if n and math.abs(n.topY - want) <= 2.2 and n.topY >= hi + 0.1 and n.topY - lo <= 5 then
			return n.topY, nil
		end
	end
	return math.floor(want * 10 + 0.5) / 10, nil
end

type Spec = { kind: string, a: number, b: number, level: number, rot: number, x: number, y: number, z: number, topY: number, key: string }

local function check(player: Player, pieceId: string, tier: string?, raw: any, ignoreReach: boolean): (Spec?, string?)
	local def = Buildings.ById[pieceId]
	if not def or type(raw) ~= "table" then
		return nil, nil
	end
	local data = ctx.Data.Get(player)
	if not data then
		return nil, nil
	end
	local W = ctx.World
	local G2 = ctx.Guard
	local spec: Spec = { kind = "", a = 0, b = 0, level = 0, rot = 0, x = 0, y = 0, z = 0, topY = 0, key = "" }
	local maxL = B.maxLevels
	if def.placement == "cell" then
		local gx, gz = G2.Int(raw.a, -200, 200), G2.Int(raw.b, -200, 200)
		if not gx or not gz then
			return nil, nil
		end
		spec.a, spec.b = gx, gz
		if pieceId == "foundation" then
			spec.kind = "F"
			spec.key = cellKey(gx, gz)
			-- Abstand zu fremden Basen (1 Feld), damit niemand fremde Türen zumauert
			for dx = -1, 1 do
				for dz = -1, 1 do
					local o = occ[cellKey(gx + dx, gz + dz)]
					if o and o.owner ~= player then
						return nil, "Zu nah an der Basis von " .. o.owner.DisplayName .. "."
					end
				end
			end
			local top, err = foundationTop(player, gx, gz)
			if not top then
				return nil, err
			end
			spec.topY = top
		else
			local l = G2.Int(raw.level, 1, maxL)
			if not l then
				return nil, "Decken gehören auf Ebene 1–" .. maxL .. "."
			end
			spec.kind = "C"
			spec.level = l
			spec.key = ceilKey(gx, gz, l)
			local r = occ["R:" .. gx .. ":" .. gz .. ":" .. (l - 1)]
			if r then
				return nil, "Hier führt eine Treppe nach oben."
			end
		end
	elseif def.placement == "edge" or def.placement == "door" then
		local ex, ez = G2.Int(raw.a, -400, 400), G2.Int(raw.b, -400, 400)
		local l = G2.Int(raw.level, 0, maxL - 1)
		if not ex or not ez or not l or (ex % 2 == 0) == (ez % 2 == 0) then
			return nil, "Wände gehören auf eine Kante."
		end
		spec.a, spec.b, spec.level = ex, ez, l
		spec.kind = if def.placement == "door" then "D" else "E"
		spec.key = (if spec.kind == "D" then "D:" else "E:") .. ex .. ":" .. ez .. ":" .. l
	elseif def.placement == "ramp" then
		local gx, gz = G2.Int(raw.a, -200, 200), G2.Int(raw.b, -200, 200)
		local l, r = G2.Int(raw.level, 0, maxL - 1), G2.Int(raw.rot, 0, 3)
		if not gx or not gz or not l or not r then
			return nil, nil
		end
		spec.kind, spec.a, spec.b, spec.level, spec.rot = "R", gx, gz, l, r
		spec.key = "R:" .. gx .. ":" .. gz .. ":" .. l
		if occ[ceilKey(gx, gz, l + 1)] then
			return nil, "Über der Treppe ist eine Decke."
		end
	else -- free
		if not G2.Vector(Vector3.new(tonumber(raw.x) or 1e9, tonumber(raw.y) or 1e9, tonumber(raw.z) or 1e9), 2000) then
			return nil, nil
		end
		local x, y, z = tonumber(raw.x) :: number, tonumber(raw.y) :: number, tonumber(raw.z) :: number
		spec.kind = "X"
		spec.rot = G2.Int(raw.rot, 0, 3) or 0
		local gx, gz = Buildings.WorldToCell(x, z)
		local f = occ[cellKey(gx, gz)]
		if f and f.owner ~= player then
			return nil, "Das ist die Basis von " .. f.owner.DisplayName .. "."
		end
		-- mögliche Standflächen: Gelände (wenn kein Fundament), eigenes Fundament, eigene Decken
		local bestY, bestL, bestD = nil :: number?, -1, 5.0
		if not f then
			local gy = W.HeightAt(x, z)
			if math.abs(gy - y) < bestD then
				bestY, bestL, bestD = gy, -1, math.abs(gy - y)
			end
		else
			if math.abs(f.topY - y) < bestD then
				bestY, bestL, bestD = f.topY, 0, math.abs(f.topY - y)
			end
			for l = 1, maxL do
				local ce = mine(player, ceilKey(gx, gz, l))
				if ce then
					local cy = ce.topY + l * H
					if math.abs(cy - y) < bestD then
						bestY, bestL, bestD = cy, l, math.abs(cy - y)
					end
				end
			end
		end
		if not bestY then
			return nil, "Kein fester Boden an dieser Stelle."
		end
		spec.x, spec.y, spec.z, spec.level = x, bestY :: number, z, bestL
		if bestL < 0 then
			local hi, lo = -math.huge, math.huge
			for _, o in { { -2, -2 }, { 2, -2 }, { -2, 2 }, { 2, 2 } } do
				local h = W.HeightAt(x + o[1], z + o[2])
				hi, lo = math.max(hi, h), math.min(lo, h)
			end
			if hi - lo > 2.4 then
				return nil, "Der Boden ist hier zu steil."
			end
			if W.RiverDistance(x, z) < 7 then
				return nil, "Nicht im Fluss bauen."
			end
			if blockedByNature(Vector3.new(x, spec.y, z), 3) then
				return nil, "Hier steht ein Baum oder Felsen im Weg."
			end
		elseif occ["R:" .. gx .. ":" .. gz .. ":" .. bestL] then
			return nil, "Hier steht eine Treppe."
		end
		for _, o in occ do
			if o.kind == "X" and math.abs(o.y - spec.y) < 3 and (Vector3.new(o.x, 0, o.z) - Vector3.new(x, 0, z)).Magnitude < 3.6 then
				return nil, "Zu nah an einem anderen Objekt."
			end
		end
		freeCounter += 1
		spec.key = "X:" .. player.UserId .. ":" .. freeCounter
	end

	if occ[spec.key] then
		return nil, "Dieser Platz ist schon belegt."
	end

	-- Träger
	if spec.kind ~= "F" and spec.kind ~= "X" then
		local ok, top = support(player, spec.kind, spec.a, spec.b, spec.level)
		if not ok then
			local why = {
				E = if spec.level == 0 then "Wände brauchen ein eigenes Fundament daneben." else "Darunter muss eine Wand oder Decke sein.",
				C = "Decken brauchen eine tragende Wand darunter (oder eine getragene Nachbardecke).",
				R = if spec.level == 0 then "Treppen stehen auf einem eigenen Fundament." else "Treppen in höheren Ebenen brauchen eine Decke.",
				D = "Türen passen nur in einen eigenen Türrahmen.",
			}
			return nil, why[spec.kind]
		end
		spec.topY = top :: number
	end

	-- Mittelpunkt, Reichweite, Schutzzone, Spieler im Weg
	local cf, size
	if spec.kind == "X" then
		cf, size = CFrame.new(spec.x, spec.y + 1.5, spec.z), Vector3.new(4, 3, 4)
	else
		local tmp = { kind = spec.kind, a = spec.a, b = spec.b, level = spec.level, rot = spec.rot, topY = spec.topY } :: any
		cf, size = geometry(tmp)
	end
	local center = cf.Position
	if W.InSafe(center) then
		return nil, "Im Lager der Wanderer darf niemand bauen. Geh hinaus in die Wildnis."
	end
	if not ignoreReach then
		local _, root = ctx.Player.Humanoid(player)
		if not root or (root.Position - center).Magnitude > B.reach + size.Magnitude / 2 then
			return nil, "Zu weit entfernt."
		end
		if spec.kind == "F" and blockedByNature(center, G / 2 + 1.5) then
			return nil, "Hier steht ein Baum oder Felsen im Weg."
		end
		if spec.kind ~= "D" and blockedByPlayers(player, cf, size) then
			return nil, "Ein anderer Spieler steht im Weg."
		end
	end
	return spec, nil
end

----------------------------------------------------------------------
-- Öffentliche Aktionen
----------------------------------------------------------------------
local function newPiece(player: Player, pieceId: string, tier: string?, spec: Spec, placedAt: number): Piece
	local def = Buildings.ById[pieceId]
	local maxHp = Buildings.MaxHp(pieceId, tier)
	local p: Piece = {
		key = spec.key,
		id = pieceId,
		tier = if def.tiered then tier else nil,
		owner = player,
		kind = spec.kind,
		a = spec.a,
		b = spec.b,
		level = spec.level,
		rot = spec.rot,
		topY = spec.topY,
		x = spec.x,
		y = spec.y,
		z = spec.z,
		hp = maxHp,
		maxHp = maxHp,
		placedAt = placedAt,
		model = nil :: any,
		storage = if def.storage then {} else nil,
		open = false,
	}
	return p
end

function BuildService.Place(player: Player, pieceId: any, tier: any, raw: any): (boolean, string?)
	if type(pieceId) ~= "string" or not ctx.Guard.Rate(player, "place", 0.18) then
		return false, nil
	end
	local def = Buildings.ById[pieceId]
	if not def then
		return false, nil
	end
	local data = ctx.Data.Get(player)
	if not data then
		return false, nil
	end
	local tierId: string? = if def.tiered then (if type(tier) == "string" then tier else "wood") else nil
	if def.tiered and not (Buildings.TierById[tierId :: string] and Buildings.TierById[tierId :: string].available) then
		return false, "Diese Materialstufe gibt es noch nicht."
	end
	if data.level < def.level then
		return false, def.name .. " gibt es ab Stufe " .. def.level .. "."
	end
	if pieceCount(player) >= B.maxPieces then
		return false, "Bau-Limit erreicht (" .. B.maxPieces .. " Teile)."
	end
	local lim = LIMITS[pieceId]
	if lim and countOf(player, pieceId) >= lim then
		return false, "Höchstens " .. lim .. "× " .. def.name .. "."
	end
	local cost = Buildings.Cost(pieceId, tierId)
	if not cost then
		return false, nil
	end
	if not ctx.Inventory.Has(player, cost) then
		return false, "Dir fehlen Materialien."
	end
	local spec, err = check(player, pieceId, tierId, raw, false)
	if not spec then
		return false, err
	end
	if not ctx.Inventory.Pay(player, cost) then
		return false, "Dir fehlen Materialien."
	end
	local p = newPiece(player, pieceId, tierId, spec, os.time())
	register(p)
	if def.bed then
		data.bed = p.key
		ctx.Notify(player, "Hier wachst du nach einer Niederlage auf.", Color3.fromRGB(170, 220, 255))
	end
	sync(player)
	ctx.Quest.Track(player, "build", pieceId, 1)
	ctx.Player.AddXp(player, 3)
	ctx.FXAll(p.model:GetPivot().Position, { kind = "placed", at = p.model:GetPivot().Position })
	ctx.Guard.Log(player, "build", pieceId .. "@" .. p.key)
	return true, nil
end

function BuildService.Upgrade(player: Player, key: any): (boolean, string?)
	if type(key) ~= "string" or not ctx.Guard.Rate(player, "upgrade", 0.25) then
		return false, nil
	end
	local p = mine(player, key)
	if not p then
		return false, nil
	end
	local def = Buildings.ById[p.id]
	if not def.tiered or not p.tier then
		return false, "Dieses Teil hat keine Ausbaustufen."
	end
	local idx = Buildings.TierIndex[p.tier]
	local nextTier = Buildings.Tiers[idx + 1]
	if not nextTier or not nextTier.available then
		return false, "Höhere Stufen (" .. (if nextTier then nextTier.name else "–") .. ") folgen in einem späteren Update."
	end
	local _, root = ctx.Player.Humanoid(player)
	if not root or (root.Position - p.model:GetPivot().Position).Magnitude > B.reach + 6 then
		return false, "Zu weit entfernt."
	end
	local cost = Buildings.Cost(p.id, nextTier.id) :: { [string]: number }
	if not ctx.Inventory.Pay(player, cost) then
		return false, "Für " .. nextTier.name .. " fehlen Materialien."
	end
	local ratio = p.hp / p.maxHp
	p.tier = nextTier.id
	p.maxHp = Buildings.MaxHp(p.id, p.tier)
	p.hp = p.maxHp * math.max(ratio, 0.5)
	p.model:Destroy()
	buildModel(p)
	sync(player)
	ctx.FXAll(p.model:GetPivot().Position, { kind = "upgraded", at = p.model:GetPivot().Position })
	ctx.Guard.Log(player, "upgrade", p.id .. "->" .. nextTier.id)
	return true, def.name .. " ist jetzt aus " .. nextTier.name .. "."
end

local function refund(player: Player, p: Piece, share: number)
	local cost = Buildings.Cost(p.id, p.tier)
	if not cost then
		return
	end
	for id, n in cost do
		local back = math.floor(n * share)
		if back > 0 then
			ctx.Inventory.Give(player, id, back)
		end
	end
end

function BuildService.Demolish(player: Player, key: any): (boolean, string?)
	if type(key) ~= "string" or not ctx.Guard.Rate(player, "demolish", 0.25) then
		return false, nil
	end
	local p = mine(player, key)
	if not p then
		return false, nil
	end
	local st = ctx.Player.State(player)
	if st and st.combatUntil > os.clock() then
		return false, "Nicht während eines Kampfes."
	end
	local _, root = ctx.Player.Humanoid(player)
	if not root or (root.Position - p.model:GetPivot().Position).Magnitude > B.reach + 6 then
		return false, "Zu weit entfernt."
	end
	-- Truheninhalt zurück ins Inventar (Rest als Beutel)
	if p.storage then
		for k, s in p.storage do
			local got = ctx.Inventory.Add(player, s.i, s.n)
			s.n -= got
			if s.n <= 0 then
				p.storage[k] = nil
			end
		end
	end
	local share = if os.time() - p.placedAt < 90 then 1 else 0.5
	refund(player, p, share)
	local at = p.model:GetPivot().Position
	unregister(p, true)
	local fallen = collapse(player, at)
	sync(player)
	ctx.Guard.Log(player, "demolish", p.id .. "@" .. p.key)
	return true, if fallen > 0 then fallen .. " Teile darüber sind mit eingestürzt." else nil
end

----------------------------------------------------------------------
-- Schaden (Raids)
----------------------------------------------------------------------
function BuildService.DamagePiece(model: Instance, dmg: number, attacker: Player?): boolean
	local key = model:GetAttribute("PieceKey")
	local p = if type(key) == "string" then occ[key] else nil
	if not p or dmg <= 0 then
		return false
	end
	if attacker == p.owner then
		return false
	end
	local now = os.time()
	if now < p.placedAt + B.protectSeconds then
		if attacker and (lastWarn[attacker] or 0) < os.clock() - 3 then
			lastWarn[attacker] = os.clock()
			local left = math.ceil((p.placedAt + B.protectSeconds - now) / 60)
			ctx.Notify(attacker, "Bauschutz: dieses Teil ist noch " .. left .. " Min. unzerstörbar.", Color3.fromRGB(200, 200, 255))
		end
		ctx.FXAll(p.model:GetPivot().Position, { kind = "ward", at = p.model:GetPivot().Position })
		return true
	end
	p.hp -= dmg
	p.model:SetAttribute("Hp", math.max(0, math.floor(p.hp)))
	local at = p.model:GetPivot().Position
	ctx.FXAll(at, { kind = "structHit", at = at, tier = p.tier })
	if attacker then
		ctx.Player.Tag(attacker)
		if (lastWarn[p.owner] or 0) < os.clock() - 20 then
			lastWarn[p.owner] = os.clock()
			ctx.Notify(p.owner, "⚠ Deine Basis wird von " .. attacker.DisplayName .. " angegriffen!", Color3.fromRGB(255, 120, 100))
		end
	end
	if p.hp <= 0 then
		local def = Buildings.ById[p.id]
		unregister(p, true)
		local fallen = collapse(p.owner, at)
		sync(p.owner)
		ctx.FXAll(at, { kind = "collapse", at = at })
		if attacker then
			ctx.Guard.Log(attacker, "raid", def.id .. " von " .. p.owner.UserId)
			ctx.Notify(attacker, def.name .. " von " .. p.owner.DisplayName .. " zerstört" .. (if fallen > 0 then " (+" .. fallen .. " eingestürzt)" else "") .. ".", Color3.fromRGB(255, 200, 140))
		end
	else
		sync(p.owner)
	end
	return true
end

-- Nahkampfschlag ohne Gegner: fremdes Bauteil vor dem Spieler?
function BuildService.TryHit(player: Player, root: BasePart, look: Vector3, held: Items.ItemDef?, dmg: number): boolean
	local range = (if held and held.weapon then held.weapon.range else 6) + 1
	local origin = root.Position
	local best: Piece?, bestD = nil, math.huge
	for _, p in occ do
		local main = p.model.PrimaryPart
		if main and p.owner ~= player then
			local l = main.CFrame:PointToObjectSpace(origin)
			local hs = main.Size / 2
			local closest = main.CFrame:PointToWorldSpace(Vector3.new(math.clamp(l.X, -hs.X, hs.X), math.clamp(l.Y, -hs.Y, hs.Y), math.clamp(l.Z, -hs.Z, hs.Z)))
			local to = closest - origin
			local d = to.Magnitude
			if d <= range and d < bestD then
				local f = Vector3.new(to.X, 0, to.Z)
				if f.Magnitude < 1 or f.Unit:Dot(look) > 0.3 then
					best, bestD = p, d
				end
			end
		end
	end
	if not best then
		return false
	end
	-- Werkzeuge wirken besser gegen Bauwerke: Axt gegen Holz, Spitzhacke gegen Stein
	local mult = 1
	if held and held.tool then
		if held.tool.type == "axe" and best.tier == "wood" then
			mult = 1.6
		elseif held.tool.type == "pick" and best.tier == "stone" then
			mult = 1.6
		end
	end
	return BuildService.DamagePiece(best.model, dmg * Config.Combat.structureMult * mult, player)
end

----------------------------------------------------------------------
-- Truhen
----------------------------------------------------------------------
local function chestSnapshot(p: Piece): { any }
	local out = {}
	for i = 1, Config.Inventory.chestSlots do
		local s = (p.storage :: any)[tostring(i)]
		out[i] = if s then { id = s.i, n = s.n } else false
	end
	return out
end

function BuildService.OpenChest(player: Player, p: Piece)
	local _, root = ctx.Player.Humanoid(player)
	if not root or (root.Position - p.model:GetPivot().Position).Magnitude > 12 then
		return
	end
	if p.owner ~= player then
		ctx.Notify(player, "Diese Truhe gehört " .. p.owner.DisplayName .. ".", Color3.fromRGB(255, 170, 120))
		return
	end
	openChest[player] = p
	ctx.Remotes.Chest:FireClient(player, { open = true, key = p.key, slots = chestSnapshot(p) })
end

function BuildService.ChestCmd(player: Player, msg: any)
	if type(msg) ~= "table" or not ctx.Guard.Rate(player, "chest", 0.12) then
		return
	end
	local p = openChest[player]
	if msg.cmd == "close" or not p then
		openChest[player] = nil
		return
	end
	local _, root = ctx.Player.Humanoid(player)
	if not root or (root.Position - p.model:GetPivot().Position).Magnitude > 14 or occ[p.key] ~= p then
		openChest[player] = nil
		ctx.Remotes.Chest:FireClient(player, { open = false })
		return
	end
	local storage = p.storage :: { [string]: { i: string, n: number } }
	if msg.cmd == "put" then
		local slot = ctx.Guard.Int(msg.slot, 1, Config.Inventory.slots)
		if not slot then
			return
		end
		local id, n = ctx.Inventory.SlotItem(player, slot)
		if not id or n <= 0 then
			return
		end
		local stack = Items.ById[id].stack
		local left = n
		-- erst auffüllen, dann freie Plätze
		for i = 1, Config.Inventory.chestSlots do
			local s = storage[tostring(i)]
			if s and s.i == id and s.n < stack then
				local add = math.min(stack - s.n, left)
				s.n += add
				left -= add
			end
		end
		for i = 1, Config.Inventory.chestSlots do
			if left <= 0 then
				break
			end
			if not storage[tostring(i)] then
				local add = math.min(stack, left)
				storage[tostring(i)] = { i = id, n = add }
				left -= add
			end
		end
		local moved = n - left
		if moved > 0 then
			ctx.Inventory.RemoveFromSlot(player, slot, moved)
		end
		if left > 0 then
			ctx.Notify(player, "Die Truhe ist voll.", Color3.fromRGB(255, 170, 120))
		end
	elseif msg.cmd == "take" then
		local slot = ctx.Guard.Int(msg.slot, 1, Config.Inventory.chestSlots)
		local s = slot and storage[tostring(slot)]
		if not s then
			return
		end
		local got = ctx.Inventory.Add(player, s.i, s.n)
		s.n -= got
		if s.n <= 0 then
			storage[tostring(slot :: number)] = nil
		end
		if got == 0 then
			ctx.Notify(player, "Kein Platz im Inventar.", Color3.fromRGB(255, 170, 120))
		end
	else
		return
	end
	sync(player)
	ctx.Remotes.Chest:FireClient(player, { open = true, key = p.key, slots = chestSnapshot(p) })
end

----------------------------------------------------------------------
-- Abfragen für andere Dienste
----------------------------------------------------------------------
function BuildService.BedSpawn(player: Player): CFrame?
	local data = ctx.Data.Get(player)
	local p = data and data.bed and mine(player, data.bed)
	if not p then
		return nil
	end
	return CFrame.new(p.x, p.y + 3.5, p.z) * CFrame.Angles(0, math.rad(p.rot * 90), 0) * CFrame.new(3.5, 0, 0)
end

function BuildService.CellBlocked(pos: Vector3): boolean
	local gx, gz = Buildings.WorldToCell(pos.X, pos.Z)
	local f = occ[cellKey(gx, gz)]
	return f ~= nil and math.abs(pos.Y - f.topY) < 14
end

-- Steht hier ein Bauwerk? (für nachwachsende Bäume/Felsen)
function BuildService.Occupied(pos: Vector3, radius: number): boolean
	for _, p in occ do
		if p.kind == "F" then
			local x, z = Buildings.CellCenter(p.a, p.b)
			if math.abs(pos.X - x) < G / 2 + radius and math.abs(pos.Z - z) < G / 2 + radius then
				return true
			end
		elseif p.kind == "X" and (Vector3.new(p.x, 0, p.z) - Vector3.new(pos.X, 0, pos.Z)).Magnitude < radius + 2.5 then
			return true
		end
	end
	return false
end

function BuildService.PieceCount(player: Player): number
	return pieceCount(player)
end

function BuildService.All(): { [string]: Piece }
	return occ
end

----------------------------------------------------------------------
-- Laden / Entladen
----------------------------------------------------------------------
local ORDER = { F = 1, E = 2, C = 3, R = 4, D = 5, X = 6 }

function BuildService.LoadBase(player: Player)
	local data = ctx.Data.Get(player)
	if not data then
		return
	end
	owned[player] = owned[player] or {}
	local recs = {}
	for _, r in data.pieces do
		if type(r) == "table" and type(r.p) == "string" and Buildings.ById[r.p] and ORDER[r.k] then
			table.insert(recs, r)
		end
	end
	table.sort(recs, function(x, y)
		local lx, ly = tonumber(x.l) or 0, tonumber(y.l) or 0
		if lx ~= ly and x.k ~= "F" and y.k ~= "F" then
			return lx < ly
		end
		return ORDER[x.k] < ORDER[y.k]
	end)
	local bedKey = data.bed
	data.bed = nil
	local restored, lost = 0, 0
	local pending = recs
	for _ = 1, 6 do
		local again = {}
		for _, r in pending do
			if restored >= B.maxPieces then
				break
			end
			local def = Buildings.ById[r.p]
			local tier = if def.tiered then (if type(r.t) == "string" and Buildings.TierById[r.t] and Buildings.TierById[r.t].available then r.t else "wood") else nil
			local raw = if r.k == "X" then { x = r.x, y = r.y, z = r.z, rot = r.r } else { a = r.a, b = r.b, level = r.l, rot = r.r }
			local spec, _err = check(player, r.p, tier, raw, true)
			if spec then
				local placedAt = math.clamp(tonumber(r.ts) or 0, 0, os.time())
				local p = newPiece(player, r.p, tier, spec, placedAt)
				p.hp = p.maxHp * math.clamp(tonumber(r.hp) or 1, 0.05, 1)
				p.open = r.o == true
				if p.storage and type(r.s) == "table" then
					for k, s in r.s do
						local i = tonumber(k)
						if i and i >= 1 and i <= Config.Inventory.chestSlots and type(s) == "table" and Items.ById[s.i] then
							p.storage[tostring(math.floor(i))] = { i = s.i, n = math.clamp(math.floor(tonumber(s.n) or 0), 1, Items.ById[s.i].stack) }
						end
					end
				end
				register(p)
				if def.bed and bedKey ~= nil then
					data.bed = p.key
				end
				restored += 1
			else
				table.insert(again, r)
			end
		end
		if #again == #pending then
			pending = again
			break
		end
		pending = again
	end
	-- Was nicht mehr passt (Platz inzwischen belegt): Material zurück, Truheninhalt in einen Beutel
	for _, r in pending do
		lost += 1
		local def = Buildings.ById[r.p]
		local cost = Buildings.Cost(r.p, if def.tiered then (if type(r.t) == "string" then r.t else "wood") else nil)
		if cost then
			for id, n in cost do
				ctx.Inventory.Give(player, id, n)
			end
		end
		if type(r.s) == "table" then
			for _, s in r.s do
				if type(s) == "table" and Items.ById[s.i] then
					ctx.Inventory.Give(player, s.i, math.clamp(math.floor(tonumber(s.n) or 0), 0, 999))
				end
			end
		end
	end
	sync(player)
	if restored > 0 then
		ctx.Notify(player, "Deine Basis ist wieder da (" .. restored .. " Teile).", Color3.fromRGB(170, 220, 255))
	end
	if lost > 0 then
		ctx.Notify(player, lost .. " Bauteile passten nicht mehr (Platz belegt) – Material wurde erstattet.", Color3.fromRGB(255, 200, 140))
	end
end

function BuildService.UnloadBase(player: Player)
	sync(player)
	for _, p in table.clone(ownedBy(player)) do
		unregister(p, false)
	end
	owned[player] = nil
	openChest[player] = nil
	lastWarn[player] = nil
	local holder = folder:FindFirstChild(tostring(player.UserId))
	if holder then
		holder:Destroy()
	end
end

function BuildService.Init(c: any)
	ctx = c
	folder = workspace:WaitForChild("PlayerBases") :: Folder
end

return BuildService
