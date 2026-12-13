--!strict
-- Models: alle 3D-Modelle werden aus wenigen, gut gewählten Teilen mit Roblox-Materialien gebaut
-- (keine externen Assets nötig). Kreaturen bekommen eine unsichtbare Trefferbox "Root" als PrimaryPart;
-- Beine/Arme/Schwanz sind über Welds angebunden und werden vom Client prozedural animiert.
local Buildings = require(script.Parent.Buildings)
local Items = require(script.Parent.Items)

local Models = {}

local rgb = Color3.fromRGB
local rad = math.rad
local M = Enum.Material

local function part(parent: Instance, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or M.SmoothPlastic
	if shape then
		p.Shape = shape
	end
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if p.Material == M.Neon then
		p.CastShadow = false
	end
	p.Parent = parent
	return p
end

local function wedge(parent: Instance, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?): WedgePart
	local w = Instance.new("WedgePart")
	w.Size = size
	w.CFrame = cf
	w.Color = color
	w.Material = material or M.SmoothPlastic
	w.Anchored = true
	w.Parent = parent
	return w
end

local function light(parent: Instance, color: Color3, range: number, brightness: number)
	local l = Instance.new("PointLight")
	l.Color = color
	l.Range = range
	l.Brightness = brightness
	l.Shadows = false
	l.Parent = parent
end

Models.Part = part

----------------------------------------------------------------------
-- Natur
----------------------------------------------------------------------
-- Baum: Stamm + Krone aus wenigen Kugeln (LeafyGrass). kind: oak | pine
function Models.Tree(rng: Random, kind: string): Model
	local m = Instance.new("Model")
	m.Name = "Tree"
	local h = rng:NextNumber(16, 26)
	local w = rng:NextNumber(2, 3.2)
	local bark = rgb(88 + rng:NextInteger(-10, 10), 64, 44)
	local trunk = part(m, Vector3.new(h, w, w), CFrame.new(0, h / 2, 0) * CFrame.Angles(0, 0, rad(90)), bark, M.Wood, Enum.PartType.Cylinder)
	trunk.Name = "Trunk"
	if kind == "pine" then
		local green = rgb(38, 82 + rng:NextInteger(-8, 8), 52)
		for i = 0, 2 do
			local s = (3 - i) * 4.2
			local y = h * 0.42 + i * h * 0.2
			part(m, Vector3.new(s, s * 0.9, s), CFrame.new(0, y, 0), green, M.LeafyGrass, Enum.PartType.Ball)
		end
	else
		local green = rgb(58 + rng:NextInteger(-10, 10), 112 + rng:NextInteger(-12, 12), 52)
		local main = rng:NextNumber(13, 18)
		part(m, Vector3.new(main, main * 0.8, main), CFrame.new(0, h, 0), green, M.LeafyGrass, Enum.PartType.Ball)
		for _ = 1, 2 do
			local a = rng:NextNumber(0, math.pi * 2)
			local s = main * rng:NextNumber(0.55, 0.75)
			part(m, Vector3.new(s, s * 0.8, s), CFrame.new(math.cos(a) * main * 0.4, h - 2 + rng:NextNumber(-1, 2), math.sin(a) * main * 0.4), green:Lerp(rgb(40, 80, 40), 0.25), M.LeafyGrass, Enum.PartType.Ball)
		end
		-- Wurzelansatz
		part(m, Vector3.new(w * 1.8, 1.4, w * 1.8), CFrame.new(0, 0.5, 0), bark, M.Wood, Enum.PartType.Ball)
	end
	m.PrimaryPart = trunk
	return m
end

function Models.Rock(rng: Random, size: number, color: Color3?, material: Enum.Material?): Model
	local m = Instance.new("Model")
	m.Name = "Rock"
	local c = color or rgb(118, 116, 110)
	local main = part(m, Vector3.new(size, size * 0.7, size * 0.9), CFrame.new(0, size * 0.3, 0) * CFrame.Angles(rad(rng:NextNumber(-12, 12)), rad(rng:NextNumber(0, 360)), rad(rng:NextNumber(-10, 10))), c, material or M.Rock)
	part(m, Vector3.new(size * 0.6, size * 0.5, size * 0.6), CFrame.new(size * 0.35, size * 0.2, size * 0.2) * CFrame.Angles(rad(20), rad(40), 0), c:Lerp(rgb(90, 90, 86), 0.3), material or M.Rock)
	m.PrimaryPart = main
	return m
end

-- Erzfelsen: Felsen mit sichtbaren Adern/Kristallen
function Models.OreRock(rng: Random, ore: string): Model
	local m = Models.Rock(rng, 6.5, if ore == "crystal" then rgb(60, 66, 84) else rgb(104, 96, 90), M.Slate)
	m.Name = "OreRock"
	local vein = if ore == "iron" then rgb(170, 90, 55) elseif ore == "gold" then rgb(240, 195, 70) else rgb(120, 225, 255)
	for i = 1, 5 do
		local a = i / 5 * math.pi * 2 + rng:NextNumber(-0.3, 0.3)
		local pos = Vector3.new(math.cos(a) * 2.6, rng:NextNumber(1.2, 3.4), math.sin(a) * 2.4)
		if ore == "crystal" then
			local cr = part(m, Vector3.new(0.9, rng:NextNumber(2.4, 3.6), 0.9), CFrame.new(pos) * CFrame.Angles(rad(rng:NextNumber(-30, 30)), rad(rng:NextNumber(0, 180)), rad(rng:NextNumber(-30, 30))), vein, M.Neon)
			cr.Transparency = 0.15
		else
			part(m, Vector3.new(1.2, 0.5, 1.4), CFrame.new(pos) * CFrame.Angles(rad(rng:NextNumber(0, 180)), rad(rng:NextNumber(0, 180)), 0), vein, if ore == "gold" then M.Foil else M.CorrodedMetal)
		end
	end
	if ore == "crystal" or ore == "gold" then
		light(m.PrimaryPart :: BasePart, vein, 12, 0.8)
	end
	return m
end

function Models.Bush(rng: Random, berries: boolean): Model
	local m = Instance.new("Model")
	m.Name = "Bush"
	local green = rgb(52, 98 + rng:NextInteger(-10, 10), 46)
	local main = part(m, Vector3.new(5, 3.6, 5), CFrame.new(0, 1.5, 0), green, M.LeafyGrass, Enum.PartType.Ball)
	part(m, Vector3.new(3.4, 2.8, 3.4), CFrame.new(1.6, 1.3, 0.8), green:Lerp(rgb(70, 120, 60), 0.3), M.LeafyGrass, Enum.PartType.Ball)
	if berries then
		for i = 1, 7 do
			local a = i * 0.9
			local b = part(m, Vector3.new(0.45, 0.45, 0.45), CFrame.new(math.cos(a) * 2.1, 1.4 + (i % 3) * 0.6, math.sin(a) * 2.1), rgb(70, 60, 190), M.SmoothPlastic, Enum.PartType.Ball)
			b.Name = "Berry"
		end
	end
	m.PrimaryPart = main
	return m
end

function Models.Herb(rng: Random): Model
	local m = Instance.new("Model")
	m.Name = "Herb"
	local base = part(m, Vector3.new(1.6, 0.6, 1.6), CFrame.new(0, 0.3, 0), rgb(60, 120, 60), M.Grass, Enum.PartType.Ball)
	for i = 1, 5 do
		local a = i / 5 * math.pi * 2
		part(m, Vector3.new(0.2, 1.6, 0.5), CFrame.new(math.cos(a) * 0.4, 0.9, math.sin(a) * 0.4) * CFrame.Angles(math.cos(a) * 0.4, 0, math.sin(a) * 0.4), rgb(70, 160, 80), M.Grass)
	end
	local bloom = part(m, Vector3.new(0.5, 0.5, 0.5), CFrame.new(0, 1.8, 0), rgb(200, 255, 190), M.Neon, Enum.PartType.Ball)
	light(bloom, rgb(170, 255, 170), 6, 0.6)
	m.PrimaryPart = base
	return m
end

----------------------------------------------------------------------
-- Kreaturen
----------------------------------------------------------------------
-- Alle Teile werden an einen unsichtbaren Root geschweißt (Weld, damit der Client C0 animieren kann)
local function finishCreature(m: Model, height: number, width: number, length: number): Model
	local root = Instance.new("Part")
	root.Name = "Root"
	root.Size = Vector3.new(width, height, length)
	root.CFrame = CFrame.new(0, height / 2, 0)
	root.Transparency = 1
	root.Anchored = true
	root.CanCollide = false
	root.CanTouch = false
	root.CanQuery = true -- Trefferbox für Pfeile/Zauber
	root.Parent = m
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") and d ~= root then
			local weld = Instance.new("Weld")
			weld.Name = "Joint"
			weld.Part0 = root
			weld.Part1 = d
			weld.C0 = root.CFrame:Inverse() * d.CFrame
			weld.Parent = d
			d.Anchored = false
			d.Massless = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
		end
	end
	m.PrimaryPart = root
	m:SetAttribute("Height", height)
	return m
end

local function leg(m: Model, size: Vector3, pos: Vector3, color: Color3, mat: Enum.Material, phase: number, kind: string?): Part
	local p = part(m, size, CFrame.new(pos), color, mat)
	p.Name = kind or "Leg"
	p:SetAttribute("Swing", phase)
	return p
end

local function eyes(m: Model, center: Vector3, spread: number, size: number, color: Color3)
	for _, s in { -1, 1 } do
		part(m, Vector3.new(size, size, size), CFrame.new(center + Vector3.new(spread * s, 0, 0)), color, M.Neon, Enum.PartType.Ball)
	end
end

local Creature: { [string]: (Model) -> Model } = {}

Creature.wolf = function(m)
	local fur, dark = rgb(112, 112, 116), rgb(70, 70, 76)
	part(m, Vector3.new(1.9, 1.8, 3.6), CFrame.new(0, 2.6, 0.2), fur, M.Fabric)
	part(m, Vector3.new(2.2, 2.1, 1.6), CFrame.new(0, 2.8, -1.4), fur:Lerp(rgb(150, 150, 150), 0.3), M.Fabric)
	local head = part(m, Vector3.new(1.5, 1.4, 1.6), CFrame.new(0, 3.5, -2.6), fur, M.Fabric)
	head.Name = "Head"
	part(m, Vector3.new(0.8, 0.7, 1.3), CFrame.new(0, 3.2, -3.7), dark, M.Fabric)
	part(m, Vector3.new(0.3, 0.25, 0.25), CFrame.new(0, 3.45, -4.35), rgb(20, 20, 22), M.SmoothPlastic)
	for _, s in { -1, 1 } do
		wedge(m, Vector3.new(0.25, 0.7, 0.5), CFrame.new(0.45 * s, 4.45, -2.4), dark, M.Fabric)
	end
	eyes(m, Vector3.new(0, 3.75, -3.38), 0.38, 0.22, rgb(255, 190, 60))
	for _, l in { { -0.62, -1.3, 0 }, { 0.62, -1.3, 0.5 }, { -0.62, 1.5, 0.5 }, { 0.62, 1.5, 0 } } do
		leg(m, Vector3.new(0.55, 2.0, 0.55), Vector3.new(l[1], 1.0, l[2]), dark, M.Fabric, l[3])
	end
	local tail = part(m, Vector3.new(0.45, 0.45, 2.0), CFrame.new(0, 2.9, 2.6) * CFrame.Angles(rad(25), 0, 0), fur, M.Fabric)
	tail.Name = "Tail"
	-- Sattelpunkt
	local seat = Instance.new("Seat")
	seat.Name = "Saddle"
	seat.Size = Vector3.new(1.6, 0.3, 1.6)
	seat.CFrame = CFrame.new(0, 3.6, 0.3)
	seat.Transparency = 1
	seat.Anchored = true
	seat.Disabled = true
	seat.Parent = m
	return finishCreature(m, 4.6, 2.4, 6)
end

Creature.deer = function(m)
	local coat, belly = rgb(146, 96, 58), rgb(214, 190, 160)
	part(m, Vector3.new(1.6, 1.7, 3.6), CFrame.new(0, 3.6, 0), coat, M.Fabric)
	part(m, Vector3.new(1.2, 0.6, 2.8), CFrame.new(0, 2.85, 0), belly, M.Fabric)
	part(m, Vector3.new(0.7, 1.8, 0.8), CFrame.new(0, 4.8, -1.7) * CFrame.Angles(rad(-25), 0, 0), coat, M.Fabric)
	local head = part(m, Vector3.new(0.9, 0.9, 1.4), CFrame.new(0, 5.6, -2.3), coat, M.Fabric)
	head.Name = "Head"
	eyes(m, Vector3.new(0, 5.8, -2.6), 0.45, 0.18, rgb(30, 20, 15))
	for _, s in { -1, 1 } do
		part(m, Vector3.new(0.18, 1.6, 0.18), CFrame.new(0.35 * s, 6.6, -2.1) * CFrame.Angles(0, 0, rad(-20 * s)), rgb(200, 180, 150), M.Wood)
		part(m, Vector3.new(0.15, 0.9, 0.15), CFrame.new(0.7 * s, 7.1, -2.3) * CFrame.Angles(rad(30), 0, rad(-50 * s)), rgb(200, 180, 150), M.Wood)
	end
	for _, l in { { -0.5, -1.3, 0 }, { 0.5, -1.3, 0.5 }, { -0.5, 1.3, 0.5 }, { 0.5, 1.3, 0 } } do
		leg(m, Vector3.new(0.35, 2.9, 0.35), Vector3.new(l[1], 1.45, l[2]), coat:Lerp(rgb(60, 40, 30), 0.4), M.Fabric, l[3])
	end
	local tail = part(m, Vector3.new(0.4, 0.6, 0.4), CFrame.new(0, 4.1, 1.9), belly, M.Fabric)
	tail.Name = "Tail"
	return finishCreature(m, 6.2, 2, 5)
end

Creature.troll = function(m)
	local skin, moss, stone = rgb(96, 110, 84), rgb(70, 120, 50), rgb(110, 108, 100)
	part(m, Vector3.new(6.4, 5.6, 4.6), CFrame.new(0, 6.4, 0.3) * CFrame.Angles(rad(15), 0, 0), skin, M.Slate, Enum.PartType.Ball)
	part(m, Vector3.new(4.6, 3.2, 3.6), CFrame.new(0, 4.6, 0.5), skin:Lerp(rgb(70, 80, 60), 0.3), M.Slate, Enum.PartType.Ball)
	for i = 1, 4 do
		part(m, Vector3.new(2.2, 1.2, 2.2), CFrame.new(-1.6 + i * 0.7, 8.6 - (i % 2) * 0.3, 1.2 + (i % 2) * 0.6), moss, M.Grass, Enum.PartType.Ball)
	end
	local head = part(m, Vector3.new(2.6, 2.2, 2.4), CFrame.new(0, 8.2, -2.0), skin, M.Slate)
	head.Name = "Head"
	part(m, Vector3.new(2.8, 0.7, 1.0), CFrame.new(0, 8.9, -2.6), skin:Lerp(rgb(50, 60, 40), 0.4), M.Slate)
	eyes(m, Vector3.new(0, 8.4, -3.22), 0.6, 0.35, rgb(255, 130, 40))
	for _, s in { -1, 1 } do
		wedge(m, Vector3.new(0.4, 1.2, 0.4), CFrame.new(0.7 * s, 7.6, -3.2) * CFrame.Angles(rad(-15), 0, 0), rgb(235, 225, 200), M.Marble)
		local arm = leg(m, Vector3.new(1.5, 5.4, 1.5), Vector3.new(3.6 * s, 5.0, -0.6), skin, M.Slate, if s < 0 then 0.5 else 0, "Arm")
		arm.CFrame = arm.CFrame * CFrame.Angles(0, 0, rad(8 * s))
		part(m, Vector3.new(2.0, 1.6, 2.0), CFrame.new(3.8 * s, 2.2, -0.6), stone, M.Rock, Enum.PartType.Ball)
		leg(m, Vector3.new(2.0, 3.6, 2.0), Vector3.new(1.6 * s, 1.8, 0.4), skin:Lerp(rgb(60, 66, 50), 0.3), M.Slate, if s < 0 then 0 else 0.5)
	end
	local seat = Instance.new("Seat")
	seat.Name = "Saddle"
	seat.Size = Vector3.new(2, 0.3, 2)
	seat.CFrame = CFrame.new(0, 9.4, 0.8)
	seat.Transparency = 1
	seat.Anchored = true
	seat.Disabled = true
	seat.Parent = m
	return finishCreature(m, 10.5, 7, 6)
end

Creature.thorn_fiend = function(m)
	local bark, vine, glow = rgb(62, 48, 36), rgb(48, 92, 46), rgb(120, 255, 130)
	part(m, Vector3.new(6.2, 1.6, 1.6), CFrame.new(0, 4.6, 0) * CFrame.Angles(0, 0, rad(90)), bark, M.Wood, Enum.PartType.Cylinder)
	local core = part(m, Vector3.new(1.3, 1.3, 1.3), CFrame.new(0, 5.2, -0.75), glow, M.Neon, Enum.PartType.Ball)
	light(core, glow, 14, 1.2)
	local head = part(m, Vector3.new(1.8, 1.6, 1.6), CFrame.new(0, 8.2, -0.1), bark, M.Wood)
	head.Name = "Head"
	eyes(m, Vector3.new(0, 8.3, -0.92), 0.4, 0.28, glow)
	for i = 1, 6 do
		local a = i / 6 * math.pi * 2
		wedge(m, Vector3.new(0.3, 1.1, 0.5), CFrame.new(math.cos(a) * 0.9, 6 + (i % 3) * 0.8, math.sin(a) * 0.9) * CFrame.Angles(0, -a, rad(-30)), vine:Lerp(rgb(110, 90, 50), 0.4), M.Wood)
	end
	for _, s in { -1, 1 } do
		leg(m, Vector3.new(0.6, 4.2, 0.6), Vector3.new(1.4 * s, 5.4, -0.4), vine, M.Grass, if s < 0 then 0 else 0.5, "Arm")
	end
	for i = 1, 4 do
		local a = (i + 0.5) / 4 * math.pi * 2
		leg(m, Vector3.new(0.7, 2.8, 0.7), Vector3.new(math.cos(a) * 1.1, 1.4, math.sin(a) * 1.1), bark, M.Wood, (i % 2) * 0.5)
	end
	return finishCreature(m, 9.2, 3.4, 3.4)
end

function Models.Creature(id: string): Model
	local m = Instance.new("Model")
	m.Name = id
	local builder = Creature[id]
	if builder then
		return builder(m)
	end
	part(m, Vector3.new(3, 3, 3), CFrame.new(0, 1.5, 0), rgb(200, 0, 200))
	return finishCreature(m, 3, 3, 3)
end

----------------------------------------------------------------------
-- Bauteile
----------------------------------------------------------------------
-- cf/size aus Buildings.Geometry; liefert ein Model mit PrimaryPart (Kollision) in Weltlage
function Models.Piece(pieceId: string, tierId: string?, cf: CFrame, size: Vector3): Model
	local m = Instance.new("Model")
	m.Name = pieceId
	local tier = Buildings.TierById[tierId or "wood"] or Buildings.Tiers[1]
	local col, mat, trim = tier.color, tier.material, tier.trim
	local main: BasePart
	if pieceId == "foundation" then
		main = part(m, size, cf, col, mat)
		part(m, Vector3.new(size.X + 0.3, 0.5, size.Z + 0.3), cf * CFrame.new(0, -size.Y / 2 + 0.25, 0), trim, if tierId == "stone" then M.Slate else M.Wood)
	elseif pieceId == "ceiling" then
		main = part(m, size, cf, col, mat)
	elseif pieceId == "ramp" then
		local w = Instance.new("WedgePart")
		w.Size = size
		w.CFrame = cf
		w.Color = col
		w.Material = mat
		w.Anchored = true
		w.Parent = m
		main = w
	elseif pieceId == "wall" then
		main = part(m, size, cf, col, mat)
		for _, y in { -1, 1 } do
			part(m, Vector3.new(size.X, 0.5, size.Z + 0.2), cf * CFrame.new(0, y * (size.Y / 2 - 0.25), 0), trim, if tierId == "stone" then M.Slate else M.Wood)
		end
	elseif pieceId == "doorway" or pieceId == "window" then
		-- unsichtbare Hauptbox (Schaden/Trefferziel), sichtbare Rahmenteile mit Öffnung
		local hit = part(m, size, cf, col, mat)
		hit.Transparency = 1
		hit.CanCollide = false
		main = hit
		local ow, oh, oy = 3.6, 6.2, -size.Y / 2 + 3.1
		if pieceId == "window" then
			ow, oh, oy = 3.2, 2.6, 0.6
		end
		local side = (size.X - ow) / 2
		for _, s in { -1, 1 } do
			part(m, Vector3.new(side, size.Y, size.Z), cf * CFrame.new(s * (ow / 2 + side / 2), 0, 0), col, mat)
		end
		local topH = size.Y / 2 - (oy + oh / 2)
		part(m, Vector3.new(ow, topH, size.Z), cf * CFrame.new(0, size.Y / 2 - topH / 2, 0), col, mat)
		local botH = (oy - oh / 2) + size.Y / 2
		if botH > 0.05 then
			part(m, Vector3.new(ow, botH, size.Z), cf * CFrame.new(0, -size.Y / 2 + botH / 2, 0), col, mat)
		end
		part(m, Vector3.new(ow + 0.4, 0.4, size.Z + 0.2), cf * CFrame.new(0, oy + oh / 2 + 0.2, 0), trim, M.Wood)
	elseif pieceId == "door" then
		local dcf = cf * CFrame.new(0, -size.Y / 2 + 3.05, 0)
		main = part(m, Vector3.new(3.5, 6.1, 0.35), dcf, trim, if tierId == "stone" then M.Metal else M.WoodPlanks)
		part(m, Vector3.new(0.25, 0.25, 0.6), dcf * CFrame.new(1.2, 0, 0), rgb(60, 60, 64), M.Metal)
		for _, y in { -2, 2 } do
			part(m, Vector3.new(3.5, 0.3, 0.45), dcf * CFrame.new(0, y, 0), rgb(50, 46, 44), M.Metal)
		end
	else
		main = part(m, Vector3.new(4, 2, 4), cf, col, mat)
	end
	main.Name = "Main"
	m.PrimaryPart = main
	return m
end

-- Freistehende Objekte: Lagerfeuer, Werkbank, Schmiede, Truhe, Schlafstelle. cf = Bodenpunkt mit Drehung
function Models.Deployable(pieceId: string, cf: CFrame): Model
	local m = Instance.new("Model")
	m.Name = pieceId
	local main: BasePart
	if pieceId == "campfire" then
		main = part(m, Vector3.new(4, 0.6, 4), cf * CFrame.new(0, 0.3, 0), rgb(70, 60, 50), M.Ground, Enum.PartType.Cylinder)
		main.CFrame = cf * CFrame.new(0, 0.2, 0) * CFrame.Angles(0, 0, rad(90))
		main.Size = Vector3.new(0.4, 4, 4)
		for i = 1, 7 do
			local a = i / 7 * math.pi * 2
			part(m, Vector3.new(0.9, 0.7, 0.9), cf * CFrame.new(math.cos(a) * 1.8, 0.35, math.sin(a) * 1.8), rgb(110, 108, 104), M.Rock, Enum.PartType.Ball)
		end
		for _, a in { 30, -40 } do
			part(m, Vector3.new(2.8, 0.45, 0.45), cf * CFrame.new(0, 0.55, 0) * CFrame.Angles(0, rad(a), rad(12)), rgb(80, 56, 36), M.Wood)
		end
		local ember = part(m, Vector3.new(1.2, 0.4, 1.2), cf * CFrame.new(0, 0.6, 0), rgb(255, 120, 40), M.Neon, Enum.PartType.Ball)
		local fire = Instance.new("Fire")
		fire.Size = 4
		fire.Heat = 7
		fire.Color = rgb(255, 140, 50)
		fire.SecondaryColor = rgb(255, 60, 20)
		fire.Parent = ember
		local l = Instance.new("PointLight")
		l.Color = rgb(255, 160, 80)
		l.Range = 22
		l.Brightness = 1.6
		l.Shadows = true
		l.Parent = ember
		ember:SetAttribute("Flicker", true)
	elseif pieceId == "workbench" then
		main = part(m, Vector3.new(6, 0.5, 3), cf * CFrame.new(0, 3, 0), rgb(120, 84, 52), M.WoodPlanks)
		for _, x in { -2.6, 2.6 } do
			for _, z in { -1.1, 1.1 } do
				part(m, Vector3.new(0.45, 2.8, 0.45), cf * CFrame.new(x, 1.4, z), rgb(90, 62, 40), M.Wood)
			end
		end
		part(m, Vector3.new(1.4, 0.3, 0.3), cf * CFrame.new(-1.2, 3.4, 0.4) * CFrame.Angles(0, rad(20), 0), rgb(150, 150, 150), M.Metal)
		part(m, Vector3.new(0.25, 0.25, 1.6), cf * CFrame.new(1.4, 3.35, -0.3), rgb(110, 80, 50), M.Wood)
		part(m, Vector3.new(1.0, 0.6, 1.0), cf * CFrame.new(2, 3.55, 0.6), rgb(120, 118, 112), M.Rock)
	elseif pieceId == "forge" then
		main = part(m, Vector3.new(5, 3.4, 4), cf * CFrame.new(0, 1.7, 0), rgb(96, 92, 88), M.Cobblestone)
		part(m, Vector3.new(1.8, 5.6, 1.8), cf * CFrame.new(1.4, 6.1, 1.0), rgb(80, 76, 72), M.Brick)
		local coal = part(m, Vector3.new(3, 0.5, 2.4), cf * CFrame.new(-0.4, 3.45, -0.3), rgb(255, 100, 30), M.Neon)
		local l = Instance.new("PointLight")
		l.Color = rgb(255, 120, 50)
		l.Range = 16
		l.Brightness = 1.4
		l.Parent = coal
		coal:SetAttribute("Flicker", true)
		part(m, Vector3.new(1.6, 0.9, 1.0), cf * CFrame.new(-1.0, 4.1, -2.6), rgb(60, 60, 64), M.Metal)
	elseif pieceId == "chest" then
		main = part(m, Vector3.new(4, 2.2, 2.4), cf * CFrame.new(0, 1.1, 0), rgb(110, 76, 46), M.WoodPlanks)
		part(m, Vector3.new(4.1, 0.7, 2.5), cf * CFrame.new(0, 2.45, 0), rgb(96, 66, 40), M.WoodPlanks)
		for _, x in { -1.4, 1.4 } do
			part(m, Vector3.new(0.25, 2.9, 2.55), cf * CFrame.new(x, 1.45, 0), rgb(60, 56, 54), M.Metal)
		end
		part(m, Vector3.new(0.5, 0.6, 0.2), cf * CFrame.new(0, 2.1, -1.25), rgb(200, 170, 80), M.Foil)
	elseif pieceId == "bed" then
		main = part(m, Vector3.new(3.6, 1, 7), cf * CFrame.new(0, 0.5, 0), rgb(96, 66, 42), M.Wood)
		part(m, Vector3.new(3.2, 0.6, 6.4), cf * CFrame.new(0, 1.3, 0.2), rgb(150, 120, 90), M.Fabric)
		part(m, Vector3.new(2.4, 0.5, 1.2), cf * CFrame.new(0, 1.8, -2.6), rgb(210, 200, 180), M.Fabric)
		part(m, Vector3.new(3.3, 0.3, 3), cf * CFrame.new(0, 1.7, 1.6), rgb(120, 85, 60), M.Fabric)
	else
		main = part(m, Vector3.new(3, 3, 3), cf * CFrame.new(0, 1.5, 0), rgb(150, 150, 150))
	end
	main.Name = "Main"
	m.PrimaryPart = main
	return m
end

----------------------------------------------------------------------
-- Gegenstände in der Hand (zeigen nach vorne, Griff am Ursprung)
----------------------------------------------------------------------
function Models.Held(itemId: string): Model?
	local def = Items.ById[itemId]
	if not def or not (def.weapon or def.tool) then
		return nil
	end
	local m = Instance.new("Model")
	m.Name = "Held"
	local wood, metal, col = rgb(110, 78, 50), rgb(185, 190, 198), def.color
	local style = if def.weapon then def.weapon.style else "axe"
	local handle = part(m, Vector3.new(0.3, 0.3, 0.3), CFrame.new(), wood, M.Wood)
	handle.Name = "Handle"
	handle.Transparency = 1
	local headMat = if string.find(itemId, "stone") then M.Slate else M.Metal
	local function along(len: number, from: number, size: Vector3, color: Color3, mat: Enum.Material, shape: Enum.PartType?)
		part(m, size, CFrame.new(0, 0, -(from + len / 2)), color, mat, shape)
	end
	if style == "sword" or style == "dagger" or style == "greatsword" then
		local blade = if style == "dagger" then 1.6 elseif style == "greatsword" then 5 else 3.4
		along(1.0, -0.4, Vector3.new(0.25, 0.25, 1.0), wood, M.Fabric)
		along(0.2, 0.6, Vector3.new(if style == "greatsword" then 1.6 else 1.1, 0.25, 0.2), rgb(150, 120, 60), M.Metal)
		along(blade, 0.8, Vector3.new(if style == "greatsword" then 0.55 else 0.35, 0.08, blade), if style == "greatsword" then col else metal, M.Metal)
	elseif style == "spear" then
		along(5.6, -1.2, Vector3.new(0.22, 0.22, 5.6), wood, M.Wood)
		along(1.0, 4.4, Vector3.new(0.4, 0.12, 1.0), rgb(130, 130, 128), M.Slate)
	elseif style == "bow" then
		for _, s in { -1, 1 } do
			part(m, Vector3.new(0.18, 2.4, 0.22), CFrame.new(0, s * 1.15, -0.25) * CFrame.Angles(rad(-18 * s), 0, 0), wood, M.Wood)
		end
		part(m, Vector3.new(0.04, 4.4, 0.04), CFrame.new(0, 0, 0.2), rgb(230, 230, 220), M.Fabric)
	elseif style == "staff" then
		along(5.2, -1.6, Vector3.new(0.26, 0.26, 5.2), rgb(70, 50, 36), M.Wood)
		local orb = part(m, Vector3.new(0.7, 0.7, 0.7), CFrame.new(0, 0, -3.9), col, M.Neon, Enum.PartType.Ball)
		light(orb, col, 10, 1)
	else -- Beil / Spitzhacke / Axt
		along(3.0, -0.6, Vector3.new(0.24, 0.24, 3.0), wood, M.Wood)
		if def.tool and def.tool.type == "pick" then
			part(m, Vector3.new(2.6, 0.3, 0.35), CFrame.new(0, 0, -2.2), if headMat == M.Slate then rgb(130, 130, 128) else metal, headMat)
		else
			part(m, Vector3.new(if style == "axe" and itemId == "iron_battleaxe" then 1.8 else 1.2, 0.18, 0.9), CFrame.new(0.55, 0, -2.1), if headMat == M.Slate then rgb(130, 130, 128) else metal, headMat)
		end
	end
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.Massless = true
		end
	end
	m.PrimaryPart = handle
	return m
end

-- Beutel (Inhalt eines besiegten Spielers)
function Models.Bag(cf: CFrame): Model
	local m = Instance.new("Model")
	m.Name = "LootBag"
	local main = part(m, Vector3.new(2.2, 2.0, 2.2), cf * CFrame.new(0, 1, 0), rgb(110, 80, 50), M.Fabric, Enum.PartType.Ball)
	part(m, Vector3.new(0.9, 0.6, 0.9), cf * CFrame.new(0, 2.1, 0), rgb(90, 64, 40), M.Fabric)
	local glow = part(m, Vector3.new(0.3, 0.3, 0.3), cf * CFrame.new(0, 2.6, 0), rgb(255, 210, 120), M.Neon, Enum.PartType.Ball)
	light(glow, rgb(255, 200, 120), 8, 0.8)
	main.Name = "Main"
	m.PrimaryPart = main
	return m
end

return Models
