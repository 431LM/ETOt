-- BaseService: jedes Grundstück ist eine verfallene Scheune mit Vorgarten.
--   Vorgarten: schiefer Zaun, Kürbisse, Kasse (Opferstock) am Gartentor, 8 Podeste zwischen den Beeten.
--   Scheune: 12 Podeste im Inneren, schwaches Kerzenlicht, die fotografierten Monster stehen still im Dunkeln.
--   Ausbau-Stufen schalten Deko frei (Config.BaseDecorText) – alles gruselig, nichts glänzt.
local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local Theme = require(ReplicatedStorage.Shared.Theme)
local Util = require(ReplicatedStorage.Shared.Util)
local Models = require(ReplicatedStorage.Shared.Models)
local WorldBuilder = require(script.Parent.WorldBuilder)

local BaseService = {}

type Pedestal = {
	part: Part,
	ring: Part,
	top: Part,
	label: TextLabel,
	income: TextLabel,
	display: Model?,
	fx: Folder?,
	monsterId: string?,
	cf: CFrame,
	inside: boolean,
}

type Plot = {
	index: number,
	origin: CFrame,
	owner: Player?,
	folder: Folder,
	decor: Folder,
	decorLevel: number,
	pedestals: { Pedestal },
	signLabel: TextLabel,
	vaultLabel: TextLabel,
	vault: Part,
	vaultBase: CFrame,
	baseIncome: number, -- ohne Multiplikatoren
	income: number, -- aktuell pro Sekunde (mit Pässen, Boosts, Event)
	signature: string,
}

local ctx: any
local plots: { Plot } = {}
local playerPlot: { [Player]: Plot } = {}
local vaultDebounce: { [Player]: number } = {}
local tickCount = 0

local PAL = Theme.Palette
local rgb = Color3.fromRGB
local rad = math.rad
local LOCKED_COLOR = rgb(20, 18, 18) -- gesperrt: verrostet, mit Ketten
local OPEN_COLOR = rgb(84, 74, 64) -- frei: altes Holz
local RIM_IDLE = rgb(30, 24, 20)
local CANDLE = rgb(255, 160, 80)
local WOOD_DARK = rgb(34, 24, 20)
local BARN_RED = rgb(70, 22, 20)

-- Barn-Maße (lokal: -Z zeigt zum Weg)
local BARN_W, BARN_D, BARN_H = 38, 26, 15
local BARN_Z0 = -1 -- Vorderwand

local function make(className: string, parent: Instance, props: { [string]: any }): any
	local inst = Instance.new(className)
	for k, v in props do
		(inst :: any)[k] = v
	end
	inst.Parent = parent
	return inst
end

local function showLabel(label: TextLabel, visible: boolean)
	local gui = label.Parent
	while gui and not gui:IsA("LayerCollector") do
		gui = gui.Parent
	end
	if gui then
		(gui :: any).Enabled = visible
	end
end

local function p(folder: Instance, props: { [string]: any }): Part
	props.Anchored = true
	props.TopSurface = Enum.SurfaceType.Smooth
	props.BottomSurface = Enum.SurfaceType.Smooth
	local part = make("Part", folder, props)
	if part.Material == Enum.Material.Neon then
		part.CastShadow = false
	end
	return part
end

local function w(folder: Instance, props: { [string]: any }): WedgePart
	props.Anchored = true
	return make("WedgePart", folder, props)
end

local function candle(folder: Instance, cf: CFrame, range: number?)
	p(folder, { CanCollide = false, CanQuery = false, Size = Vector3.new(0.4, 0.9, 0.4), CFrame = cf * CFrame.new(0, 0.45, 0), Color = rgb(200, 190, 170), Material = Enum.Material.SmoothPlastic })
	local flame = p(folder, { Name = "Candle", CanCollide = false, CanQuery = false, Size = Vector3.new(0.25, 0.4, 0.25), CFrame = cf * CFrame.new(0, 1.1, 0), Color = CANDLE, Material = Enum.Material.Neon })
	flame:SetAttribute("Flicker", true)
	make("PointLight", flame, { Color = CANDLE, Range = range or 9, Brightness = 0.9, Shadows = false })
end

local function pumpkin(folder: Instance, cf: CFrame, size: number, lit: boolean)
	local body = p(folder, { Shape = Enum.PartType.Ball, CanQuery = false, Size = Vector3.new(size * 1.2, size, size * 1.2), CFrame = cf * CFrame.new(0, size / 2, 0), Color = rgb(150, 70, 20), Material = Enum.Material.SmoothPlastic })
	p(folder, { CanCollide = false, CanQuery = false, Size = Vector3.new(size * 0.15, size * 0.3, size * 0.15), CFrame = cf * CFrame.new(0, size * 1.05, 0) * CFrame.Angles(0, 0, rad(15)), Color = rgb(40, 50, 20), Material = Enum.Material.Wood })
	if lit then
		for _, x in { -0.22, 0.22 } do
			p(folder, { CanCollide = false, CanQuery = false, Size = Vector3.new(size * 0.18, size * 0.18, 0.1), CFrame = cf * CFrame.new(x * size, size * 0.62, -size * 0.58) * CFrame.Angles(0, 0, rad(45)), Color = rgb(255, 170, 60), Material = Enum.Material.Neon })
		end
		p(folder, { CanCollide = false, CanQuery = false, Size = Vector3.new(size * 0.5, size * 0.1, 0.1), CFrame = cf * CFrame.new(0, size * 0.36, -size * 0.58), Color = rgb(255, 170, 60), Material = Enum.Material.Neon })
		make("PointLight", body, { Color = rgb(255, 140, 50), Range = size * 4, Brightness = 0.8, Shadows = false })
	end
end

-- Holzschild am Podest: Name + Einkommen, leicht schräg
local function plaque(folder: Instance, cf: CFrame): (TextLabel, TextLabel)
	local plate = p(folder, { Name = "Plaque", CanCollide = false, CanQuery = false, Size = Vector3.new(4.6, 1.3, 0.25), CFrame = cf, Color = WOOD_DARK, Material = Enum.Material.Wood })
	local gui = make("SurfaceGui", plate, { Face = Enum.NormalId.Front, SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud, PixelsPerStud = 44, LightInfluence = 0.3, Brightness = 1.2, Enabled = false })
	pcall(function()
		(gui :: any).MaxDistance = 70
	end)
	local name = make("TextLabel", gui, { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 0.55), Font = Theme.Fonts.Display, TextScaled = true, TextColor3 = PAL.Ice, Text = "" })
	local income = make("TextLabel", gui, { BackgroundTransparency = 1, Position = UDim2.fromScale(0, 0.55), Size = UDim2.fromScale(1, 0.42), Font = Theme.Fonts.Label, TextScaled = true, TextColor3 = PAL.Gold, Text = "" })
	return name, income
end

local function makePedestal(folder: Instance, cf: CFrame, faceTo: Vector3, inside: boolean): Pedestal
	-- Steinsockel mit Holzplatte; „ring“ ist eine glimmende Kerbe um die Platte
	local ped = p(folder, { Name = "Pedestal", Size = Vector3.new(5.2, 1.4, 5.2), CFrame = cf, Color = rgb(44, 42, 44), Material = Enum.Material.Slate })
	local top = p(folder, { Name = "PedestalTop", CanCollide = false, CanQuery = false, Size = Vector3.new(4.4, 0.2, 4.4), CFrame = cf * CFrame.new(0, 0.8, 0), Color = LOCKED_COLOR, Material = Enum.Material.WoodPlanks })
	local ring = p(folder, { CanCollide = false, CanQuery = false, Size = Vector3.new(5.4, 0.15, 5.4), CFrame = cf * CFrame.new(0, 0.62, 0), Color = RIM_IDLE, Material = Enum.Material.Neon })
	local flat = Vector3.new(faceTo.X, cf.Position.Y, faceTo.Z)
	local facing = CFrame.lookAt(cf.Position, flat)
	local label, income = plaque(folder, facing * CFrame.new(0, -0.1, -2.75) * CFrame.Angles(rad(15), 0, 0))
	showLabel(label, false)
	return { part = ped, ring = ring, top = top, label = label, income = income, cf = cf, inside = inside }
end

local function buildBarn(folder: Folder, o: CFrame)
	local z0, z1 = BARN_Z0, BARN_Z0 + BARN_D
	local hw = BARN_W / 2
	local zc = (z0 + z1) / 2
	-- Boden aus Brettern
	p(folder, { Name = "BarnFloor", Size = Vector3.new(BARN_W, 0.4, BARN_D), CFrame = o * CFrame.new(0, 0.2, zc), Color = rgb(40, 30, 24), Material = Enum.Material.WoodPlanks })
	-- Seiten- und Rückwand (Fenster in den Seiten)
	for _, s in { -1, 1 } do
		p(folder, { Name = "BarnWall", Size = Vector3.new(1, BARN_H, BARN_D), CFrame = o * CFrame.new(s * hw, BARN_H / 2, zc), Color = BARN_RED, Material = Enum.Material.WoodPlanks })
		for _, z in { z0 + 7, z0 + 18 } do
			local win = p(folder, { Name = "Window", CanCollide = false, CanQuery = false, Size = Vector3.new(1.1, 3, 3.4), CFrame = o * CFrame.new(s * hw, 9, z), Color = rgb(10, 10, 12), Material = Enum.Material.Glass })
			win:SetAttribute("BarnWindow", true)
			for k = -1, 1, 2 do
				p(folder, { CanCollide = false, CanQuery = false, Size = Vector3.new(1.2, 0.3, 4.2), CFrame = o * CFrame.new(s * hw, 9 + k * 1.7, z), Color = WOOD_DARK, Material = Enum.Material.Wood })
			end
		end
	end
	p(folder, { Name = "BarnWall", Size = Vector3.new(BARN_W, BARN_H, 1), CFrame = o * CFrame.new(0, BARN_H / 2, z1), Color = BARN_RED, Material = Enum.Material.WoodPlanks })
	-- Vorderwand mit großem Tor (12 breit, 10 hoch)
	local side = (BARN_W - 12) / 2
	for _, s in { -1, 1 } do
		p(folder, { Name = "BarnWall", Size = Vector3.new(side, BARN_H, 1), CFrame = o * CFrame.new(s * (6 + side / 2), BARN_H / 2, z0), Color = BARN_RED, Material = Enum.Material.WoodPlanks })
		-- weiße Andreaskreuze auf den Wandflächen, wie bei alten Scheunen (verblasst)
		for k = -1, 1, 2 do
			p(folder, { CanCollide = false, CanQuery = false, Size = Vector3.new(0.6, 12, 0.2), CFrame = o * CFrame.new(s * (6 + side / 2), 6.5, z0 - 0.55) * CFrame.Angles(0, 0, rad(k * 38)), Color = rgb(120, 112, 100), Material = Enum.Material.Wood })
		end
		-- offener Torflügel, schief in den Angeln
		p(folder, { CanQuery = false, Size = Vector3.new(6, 10, 0.5), CFrame = o * CFrame.new(s * 6, 5, z0) * CFrame.Angles(0, rad(-s * 115), 0) * CFrame.new(-s * 3, 0, 0), Color = rgb(60, 20, 18), Material = Enum.Material.WoodPlanks })
	end
	p(folder, { Name = "BarnWall", Size = Vector3.new(12, BARN_H - 10, 1), CFrame = o * CFrame.new(0, 10 + (BARN_H - 10) / 2, z0), Color = BARN_RED, Material = Enum.Material.WoodPlanks })
	p(folder, { CanCollide = false, Size = Vector3.new(13, 0.8, 1.4), CFrame = o * CFrame.new(0, 10.2, z0), Color = WOOD_DARK, Material = Enum.Material.Wood })
	-- Giebel vorn und hinten
	local roofH = 10
	for _, z in { z0, z1 } do
		w(folder, { Size = Vector3.new(1, roofH, hw), CFrame = o * CFrame.new(-hw / 2, BARN_H + roofH / 2, z) * CFrame.Angles(0, rad(90), 0), Color = BARN_RED, Material = Enum.Material.WoodPlanks })
		w(folder, { Size = Vector3.new(1, roofH, hw), CFrame = o * CFrame.new(hw / 2, BARN_H + roofH / 2, z) * CFrame.Angles(0, rad(-90), 0), Color = BARN_RED, Material = Enum.Material.WoodPlanks })
	end
	-- Heuboden-Luke mit schwachem Licht – etwas beobachtet dich von oben
	local hatch = p(folder, { Name = "Hatch", CanCollide = false, CanQuery = false, Size = Vector3.new(4, 3.4, 0.3), CFrame = o * CFrame.new(0, BARN_H + 3, z0 - 0.4), Color = rgb(8, 6, 6), Material = Enum.Material.SmoothPlastic })
	for _, x in { -0.8, 0.8 } do
		local eye = p(folder, { Name = "LoftEye", CanCollide = false, CanQuery = false, Size = Vector3.new(0.35, 0.2, 0.1), CFrame = o * CFrame.new(x, BARN_H + 3.2, z0 - 0.6), Color = rgb(255, 60, 40), Material = Enum.Material.Neon })
		eye:SetAttribute("Blink", true)
	end
	make("PointLight", hatch, { Color = rgb(255, 80, 50), Range = 6, Brightness = 0.4, Shadows = false })
	-- Dach (zwei Flächen, First entlang der Tiefe), etwas überstehend und eingesackt
	local slope = math.sqrt(hw * hw + roofH * roofH)
	local ang = math.atan2(roofH, hw)
	for _, s in { -1, 1 } do
		p(folder, { Name = "Roof", Size = Vector3.new(slope + 2, 0.8, BARN_D + 3), CFrame = o * CFrame.new(s * hw / 2, BARN_H + roofH / 2 + 0.4, zc) * CFrame.Angles(0, 0, -s * ang), Color = rgb(34, 30, 32), Material = Enum.Material.CorrodedMetal })
	end
	-- Wetterhahn
	p(folder, { CanCollide = false, CanQuery = false, Size = Vector3.new(0.3, 4, 0.3), CFrame = o * CFrame.new(0, BARN_H + roofH + 2, z0 + 3), Color = rgb(20, 20, 22), Material = Enum.Material.Metal })
	w(folder, { CanCollide = false, CanQuery = false, Size = Vector3.new(0.2, 1.6, 2.2), CFrame = o * CFrame.new(0, BARN_H + roofH + 3.6, z0 + 3) * CFrame.Angles(0, rad(35), 0), Color = rgb(20, 20, 22), Material = Enum.Material.Metal })
	-- Innen: Heuballen, Laternen an den Balken
	for _, s in { -1, 1 } do
		p(folder, { CanQuery = false, Size = Vector3.new(5, 3, 3), CFrame = o * CFrame.new(s * (hw - 3.5), 1.9, z1 - 2.5) * CFrame.Angles(0, rad(s * 8), 0), Color = rgb(110, 90, 50), Material = Enum.Material.Fabric })
		p(folder, { CanCollide = false, CanQuery = false, Size = Vector3.new(0.8, 0.8, BARN_D), CFrame = o * CFrame.new(s * 8, BARN_H - 1, zc), Color = WOOD_DARK, Material = Enum.Material.Wood })
	end
	for _, z in { z0 + 6, z0 + 18 } do
		local lamp = p(folder, { Name = "BarnLamp", CanCollide = false, CanQuery = false, Size = Vector3.new(0.9, 1.2, 0.9), CFrame = o * CFrame.new(0, BARN_H - 3, z), Color = CANDLE, Material = Enum.Material.Neon, Transparency = 0.2 })
		lamp:SetAttribute("Flicker", true)
		p(folder, { CanCollide = false, CanQuery = false, Size = Vector3.new(0.1, 2, 0.1), CFrame = o * CFrame.new(0, BARN_H - 1.6, z), Color = rgb(20, 20, 22) })
		make("PointLight", lamp, { Color = CANDLE, Range = 24, Brightness = 1.3, Shadows = true })
	end
	-- Hoflampe über dem Scheunentor: warmer Lichtkegel über den Vorgarten
	local flood = p(folder, { Name = "BarnFlood", CanCollide = false, CanQuery = false, Size = Vector3.new(1.6, 1, 1), CFrame = o * CFrame.new(0, BARN_H + 1.2, z0 - 0.9) * CFrame.Angles(rad(-28), 0, 0), Color = CANDLE, Material = Enum.Material.Neon, Transparency = 0.1 })
	p(folder, { CanCollide = false, CanQuery = false, Size = Vector3.new(2.2, 0.3, 1.6), CFrame = o * CFrame.new(0, BARN_H + 1.85, z0 - 0.9), Color = rgb(30, 30, 34), Material = Enum.Material.Metal })
	make("SpotLight", flood, { Color = rgb(255, 196, 130), Range = 48, Angle = 75, Brightness = 2.4, Face = Enum.NormalId.Front, Shadows = true })
	make("PointLight", flood, { Color = CANDLE, Range = 14, Brightness = 0.8, Shadows = false })
end

local function buildPlot(index: number, origin: CFrame): Plot
	local folder = Instance.new("Folder")
	folder.Name = "Plot" .. index
	folder.Parent = ctx.World.map
	local o = origin
	local half = Config.PlotSize / 2
	local rng = Random.new(index * 77)

	-- Grundstück: zertretener, grauer Schnee; Weg aus Steinplatten zum Scheunentor
	p(folder, { Name = "Yard", Size = Vector3.new(Config.PlotSize, 0.3, Config.PlotSize), CFrame = o * CFrame.new(0, 0.12, 0), Color = rgb(96, 98, 108), Material = Enum.Material.Snow })
	for z = -half + 2, BARN_Z0 - 1, 3.2 do
		p(folder, { CanCollide = false, CanQuery = false, Size = Vector3.new(rng:NextNumber(3.6, 4.4), 0.2, 2.2), CFrame = o * CFrame.new(rng:NextNumber(-0.4, 0.4), 0.32, z) * CFrame.Angles(0, rad(rng:NextNumber(-8, 8)), 0), Color = rgb(70, 70, 76), Material = Enum.Material.Slate })
	end
	-- Beete: dunkle, umgegrabene Erde links und rechts vom Weg
	for _, s in { -1, 1 } do
		p(folder, { CanCollide = false, CanQuery = false, Size = Vector3.new(18, 0.3, 20), CFrame = o * CFrame.new(s * 13, 0.3, -half + 13), Color = rgb(36, 28, 24), Material = Enum.Material.Ground })
	end

	-- schiefer Lattenzaun, Gartentor vorn
	local function fence(a: Vector3, b: Vector3)
		local n = math.max(1, math.floor((b - a).Magnitude / 1.4))
		for i = 0, n do
			local pt = a:Lerp(b, i / n)
			local h = 3.2 + (i % 3) * 0.35
			p(folder, { Name = "Fence", CanQuery = false, Size = Vector3.new(0.9, h, 0.25), CFrame = o * CFrame.lookAt(pt, b) * CFrame.new(0, h / 2, 0) * CFrame.Angles(rad(rng:NextNumber(-4, 4)), rad(90), rad(rng:NextNumber(-5, 5))), Color = rgb(70, 64, 58), Material = Enum.Material.Wood })
		end
		for _, y in { 1, 2.4 } do
			p(folder, { CanCollide = false, CanQuery = false, Size = Vector3.new(0.3, 0.3, (b - a).Magnitude), CFrame = o * CFrame.lookAt((a + b) / 2 + Vector3.new(0, y, 0), b + Vector3.new(0, y, 0)), Color = WOOD_DARK, Material = Enum.Material.Wood })
		end
	end
	fence(Vector3.new(-half, 0, -half), Vector3.new(-4, 0, -half))
	fence(Vector3.new(4, 0, -half), Vector3.new(half, 0, -half))
	fence(Vector3.new(-half, 0, -half), Vector3.new(-half, 0, half))
	fence(Vector3.new(half, 0, -half), Vector3.new(half, 0, half))
	-- Torbogen aus krummen Ästen mit Schild
	for _, s in { -1, 1 } do
		p(folder, { Size = Vector3.new(0.8, 9, 0.8), CFrame = o * CFrame.new(s * 4, 4.5, -half), Color = WOOD_DARK, Material = Enum.Material.Wood })
	end
	local beam = p(folder, { Size = Vector3.new(10, 1.6, 0.4), CFrame = o * CFrame.new(0, 8.4, -half - 0.1) * CFrame.Angles(0, 0, rad(-3)), Color = rgb(52, 38, 30), Material = Enum.Material.WoodPlanks })
	local signLabel = WorldBuilder.Billboard(beam, "Verlassene Scheune", PAL.Frost, UDim2.fromScale(16, 2.4), 2.2, 220, true)
	local gateLamp = p(folder, { Name = "GateLamp", CanCollide = false, CanQuery = false, Size = Vector3.new(0.8, 1.1, 0.8), CFrame = o * CFrame.new(4, 9.7, -half), Color = CANDLE, Material = Enum.Material.Neon, Transparency = 0.25 })
	gateLamp:SetAttribute("Flicker", true)
	make("PointLight", gateLamp, { Color = CANDLE, Range = 26, Brightness = 1.3, Shadows = false })

	buildBarn(folder, o)

	-- Podeste: zuerst 12 in der Scheune (die wertvollsten Monster stehen im Dunkeln), dann 8 im Vorgarten
	local pedestals = {}
	for _, z in { BARN_Z0 + 6, BARN_Z0 + 13, BARN_Z0 + 20 } do
		for _, x in { -14, -8, 8, 14 } do
			-- in der Scheune: Blick zur Mittelgasse
			table.insert(pedestals, makePedestal(folder, o * CFrame.new(x, 0.9, z), (o * CFrame.new(0, 0, z)).Position, true))
		end
	end
	for _, z in { -half + 9, -half + 18 } do
		for _, x in { -18, -9, 9, 18 } do
			-- im Vorgarten: Blick zum Weg (Richtung Gartentor-Achse)
			table.insert(pedestals, makePedestal(folder, o * CFrame.new(x, 0.9, z), (o * CFrame.new(x, 0, -100)).Position, false))
		end
	end

	-- Kasse: alter Opferstock mit Münzschlitz direkt hinter dem Gartentor
	local vaultBase = o * CFrame.new(-7.5, 2.1, -half + 3)
	local vault = make("Part", folder, { Name = "Vault", Anchored = true, Size = Vector3.new(3.6, 3.6, 3.6), CFrame = vaultBase, Color = rgb(46, 34, 28), Material = Enum.Material.WoodPlanks })
	for _, y in { -1.2, 1.2 } do
		local band = make("Part", vault, { Name = "Band", Anchored = false, CanCollide = false, CanQuery = false, Massless = true, Size = Vector3.new(3.7, 0.35, 3.7), Color = rgb(30, 30, 34), Material = Enum.Material.CorrodedMetal })
		band.CFrame = vaultBase * CFrame.new(0, y, 0)
		make("WeldConstraint", band, { Part0 = vault, Part1 = band })
	end
	local seam = make("Part", vault, { Name = "Seam", Anchored = false, CanCollide = false, CanQuery = false, Massless = true, CastShadow = false, Size = Vector3.new(1.6, 0.2, 0.2), Color = PAL.GoldBright, Material = Enum.Material.Neon })
	seam.CFrame = vaultBase * CFrame.new(0, 1.82, 0)
	make("WeldConstraint", seam, { Part0 = vault, Part1 = seam })
	p(folder, { CanQuery = false, Size = Vector3.new(0.8, 1.6, 0.8), CFrame = vaultBase * CFrame.new(0, -2.6, 0), Color = WOOD_DARK, Material = Enum.Material.Wood })
	make("PointLight", vault, { Color = PAL.GoldBright, Range = 10, Brightness = 0.8, Shadows = false })
	local vaultLabel = WorldBuilder.Billboard(vault, "Kasse", PAL.GoldBright, UDim2.fromScale(8, 2.6), 3.6, 90)
	showLabel(vaultLabel, false)

	-- feste Grundausstattung: Kürbisse, Kerzen an der Tür, Brunnen
	pumpkin(folder, o * CFrame.new(-6, 0.3, -half + 1.6), 1.4, true)
	pumpkin(folder, o * CFrame.new(7, 0.3, -half + 1.8), 1.1, false)
	candle(folder, o * CFrame.new(-6.6, 0.3, BARN_Z0 - 1.2))
	candle(folder, o * CFrame.new(6.6, 0.3, BARN_Z0 - 1.4))
	local well = o * CFrame.new(-half + 5, 0, -4)
	p(folder, { Shape = Enum.PartType.Cylinder, Size = Vector3.new(3, 5, 5), CFrame = well * CFrame.new(0, 1.5, 0) * CFrame.Angles(0, 0, rad(90)), Color = rgb(60, 60, 66), Material = Enum.Material.Cobblestone })
	p(folder, { CanCollide = false, CanQuery = false, Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.2, 4, 4), CFrame = well * CFrame.new(0, 2.95, 0) * CFrame.Angles(0, 0, rad(90)), Color = rgb(2, 2, 4), Material = Enum.Material.SmoothPlastic })

	local decor = Instance.new("Folder")
	decor.Name = "Decor"
	decor.Parent = folder

	local plot: Plot = {
		index = index,
		origin = origin,
		owner = nil,
		folder = folder,
		decor = decor,
		decorLevel = -1,
		pedestals = pedestals,
		signLabel = signLabel,
		vaultLabel = vaultLabel,
		vault = vault,
		vaultBase = vaultBase,
		baseIncome = 0,
		income = 0,
		signature = "",
	}

	vault.Touched:Connect(function(hit)
		local owner = plot.owner
		if not owner then
			return
		end
		local character = hit:FindFirstAncestorOfClass("Model")
		if not character or Players:GetPlayerFromCharacter(character) ~= owner then
			return
		end
		BaseService.CollectVault(owner)
	end)

	return plot
end

----------------------------------------------------------------------
-- Deko je Ausbau-Stufe (Config.BaseDecorText)
----------------------------------------------------------------------
local function buildDecor(plot: Plot, level: number)
	if plot.decorLevel == level then
		return
	end
	plot.decorLevel = level
	plot.decor:ClearAllChildren()
	local o = plot.origin
	local half = Config.PlotSize / 2
	local f = plot.decor
	local rng = Random.new(plot.index)
	local function d(props: { [string]: any }): Part
		props.CanQuery = false
		props.CanTouch = false
		props.CanCollide = false
		return p(f, props)
	end
	if level >= 1 then -- Kürbislaternen am Zaun
		for z = -half + 6, half - 4, 10 do
			for _, s in { -1, 1 } do
				pumpkin(f, o * CFrame.new(s * (half - 1.5), 0.2, z) * CFrame.Angles(0, rad(-s * 90), 0), 1.2, true)
			end
		end
	end
	if level >= 2 then -- Laternen am Weg
		for _, s in { -1, 1 } do
			for _, z in { -half + 6, -half + 16 } do
				d({ Size = Vector3.new(0.3, 4.5, 0.3), CFrame = o * CFrame.new(s * 3.2, 2.4, z), Color = rgb(20, 20, 22), Material = Enum.Material.Metal })
				local lamp = d({ Name = "Lamp", Size = Vector3.new(0.8, 1, 0.8), CFrame = o * CFrame.new(s * 3.2, 5, z), Color = CANDLE, Material = Enum.Material.Neon, Transparency = 0.25 })
				lamp:SetAttribute("Flicker", true)
				make("PointLight", lamp, { Range = 11, Brightness = 0.8, Color = CANDLE, Shadows = false })
			end
		end
	end
	if level >= 3 then -- Vogelscheuche im Beet
		local cf = o * CFrame.new(-13, 0.3, -half + 12) * CFrame.Angles(0, rad(160), 0)
		d({ Size = Vector3.new(0.5, 9, 0.5), CFrame = cf * CFrame.new(0, 4.5, 0), Color = WOOD_DARK, Material = Enum.Material.Wood })
		d({ Size = Vector3.new(6, 0.4, 0.4), CFrame = cf * CFrame.new(0, 6.8, 0) * CFrame.Angles(0, 0, rad(-7)), Color = WOOD_DARK, Material = Enum.Material.Wood })
		d({ Size = Vector3.new(2.4, 3.2, 1.2), CFrame = cf * CFrame.new(0, 6, 0), Color = rgb(64, 40, 30), Material = Enum.Material.Fabric })
		d({ Shape = Enum.PartType.Ball, Size = Vector3.new(2, 2, 2), CFrame = cf * CFrame.new(0, 8.6, 0), Color = rgb(150, 120, 70), Material = Enum.Material.Fabric })
		for _, x in { -0.4, 0.4 } do
			d({ Size = Vector3.new(0.35, 0.35, 0.1), CFrame = cf * CFrame.new(x, 8.8, -1), Color = rgb(255, 110, 30), Material = Enum.Material.Neon })
		end
		w(f, { CanCollide = false, CanQuery = false, Size = Vector3.new(1.8, 2, 1.8), CFrame = cf * CFrame.new(0, 10.2, 0), Color = rgb(30, 24, 20), Material = Enum.Material.Fabric })
	end
	if level >= 4 then -- Kerzen in den Fenstern
		for _, part in plot.folder:GetChildren() do
			if part:IsA("BasePart") and part:GetAttribute("BarnWindow") then
				local glow = d({ Name = "WindowGlow", Size = part.Size - Vector3.new(0, 0.2, 0.2), CFrame = part.CFrame, Color = rgb(255, 150, 70), Material = Enum.Material.Neon, Transparency = 0.35 })
				glow:SetAttribute("Flicker", true)
				make("PointLight", glow, { Range = 10, Brightness = 0.6, Color = CANDLE, Shadows = false })
			end
		end
	end
	if level >= 5 then -- Rabenschwarm auf Dach und Zaun
		for i = 1, 9 do
			local pos = if i <= 5 then o * CFrame.new(rng:NextNumber(-3, 3), BARN_H + 10.2 - 0.1, BARN_Z0 + 2 + i * 4) else o * CFrame.new((if i % 2 == 0 then -1 else 1) * (half - 0.4), 3.6, rng:NextNumber(-half + 2, half - 2))
			local cf = pos * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0)
			d({ Shape = Enum.PartType.Ball, Size = Vector3.new(0.9, 0.9, 1.2), CFrame = cf * CFrame.new(0, 0.45, 0), Color = rgb(8, 8, 10), Material = Enum.Material.Fabric })
			d({ Shape = Enum.PartType.Ball, Size = Vector3.new(0.55, 0.55, 0.55), CFrame = cf * CFrame.new(0, 1, -0.45), Color = rgb(8, 8, 10), Material = Enum.Material.Fabric })
			d({ Size = Vector3.new(0.12, 0.12, 0.12), CFrame = cf * CFrame.new(0.18, 1.08, -0.65), Color = rgb(200, 30, 30), Material = Enum.Material.Neon })
		end
	end
	if level >= 6 then -- eiserner Zaun mit Spitzen vor dem Lattenzaun
		for x = -half + 1, half - 1, 2 do
			if math.abs(x) > 4.5 then
				d({ Size = Vector3.new(0.2, 4.6, 0.2), CFrame = o * CFrame.new(x, 2.5, -half - 0.8), Color = rgb(16, 16, 18), Material = Enum.Material.Metal })
				w(f, { CanCollide = false, CanQuery = false, Size = Vector3.new(0.2, 0.6, 0.3), CFrame = o * CFrame.new(x, 5.1, -half - 0.8), Color = rgb(16, 16, 18), Material = Enum.Material.Metal })
			end
		end
	end
	if level >= 7 then -- Irrlichter, die über den Beeten schweben (Client lässt sie treiben)
		for i = 1, 6 do
			local wisp = d({ Name = "Wisp", Shape = Enum.PartType.Ball, Size = Vector3.new(0.7, 0.7, 0.7), CFrame = o * CFrame.new(rng:NextNumber(-20, 20), rng:NextNumber(3, 6), -half + rng:NextNumber(4, 24)), Color = if i % 2 == 0 then PAL.Cyan else PAL.Aurora, Material = Enum.Material.Neon, Transparency = 0.2 })
			wisp:SetAttribute("Float", true)
			make("PointLight", wisp, { Range = 8, Brightness = 0.9, Color = wisp.Color, Shadows = false })
		end
	end
	if level >= 8 then -- Geisterlicht-Bogen über dem Gartentor
		for i = 0, 10 do
			local a = math.pi * i / 10
			d({ Size = Vector3.new(1, 1, 0.3), CFrame = o * CFrame.new(math.cos(a) * 6, 9.5 + math.sin(a) * 4, -half - 0.3) * CFrame.Angles(0, 0, a), Color = PAL.Nebula, Material = Enum.Material.Neon, Transparency = 0.4 })
		end
	end
	if level >= 9 then -- Kristall-Grabsteine hinter der Scheune
		for i = -2, 2 do
			local g = d({ Size = Vector3.new(2, 3.4, 0.5), CFrame = o * CFrame.new(i * 6, 1.8, half - 2) * CFrame.Angles(rad(rng:NextNumber(-8, 8)), 0, rad(rng:NextNumber(-8, 8))), Color = rgb(110, 90, 200), Material = Enum.Material.Glass, Transparency = 0.2 })
			if i == 0 then
				make("PointLight", g, { Range = 14, Brightness = 1.2, Color = PAL.Nebula, Shadows = false })
			end
		end
	end
	if level >= 10 then -- Glockenturm auf dem Dachfirst
		local top = o * CFrame.new(0, BARN_H + 10, BARN_Z0 + BARN_D - 5)
		for _, x in { -1.5, 1.5 } do
			for _, z in { -1.5, 1.5 } do
				d({ Size = Vector3.new(0.5, 6, 0.5), CFrame = top * CFrame.new(x, 3, z), Color = WOOD_DARK, Material = Enum.Material.Wood })
			end
		end
		d({ Size = Vector3.new(4.4, 0.6, 4.4), CFrame = top * CFrame.new(0, 6.2, 0), Color = rgb(30, 26, 28), Material = Enum.Material.Slate })
		local bell = d({ Name = "Bell", Shape = Enum.PartType.Cylinder, Size = Vector3.new(2, 2, 2), CFrame = top * CFrame.new(0, 4.6, 0) * CFrame.Angles(0, 0, rad(90)), Color = rgb(150, 110, 40), Material = Enum.Material.Foil })
		make("PointLight", bell, { Range = 12, Brightness = 0.8, Color = rgb(255, 180, 90), Shadows = false })
	end
end

----------------------------------------------------------------------
-- Licht am Podest je Seltenheit: dunkel und still, nur Kerzen und Glimmen
--   ab Rare: ein Lichtkegel von oben · ab Legendary: Funken · Mythic/Secret: Nebelhauch
----------------------------------------------------------------------
local function pedestalFx(ped: Pedestal, rarity: string?)
	if ped.fx then
		ped.fx:Destroy()
		ped.fx = nil
	end
	if not rarity then
		return
	end
	local order = Config.RarityOrder[rarity] or 1
	local color = Config.RarityColors[rarity] or OPEN_COLOR
	local stage = Theme.RarityLight[rarity] or Theme.RarityLight.Common
	local folder = Instance.new("Folder")
	folder.Name = "Fx"
	local anchor = make("Part", folder, { Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, Transparency = 1, Size = Vector3.new(4, 0.2, 4), CFrame = ped.cf * CFrame.new(0, 1, 0) })
	candle(folder, ped.cf * CFrame.new(2, 0.75, -2) , 7)
	if order >= 3 then
		local spotHolder = make("Part", folder, { Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, Transparency = 1, Size = Vector3.new(1, 1, 1), CFrame = ped.cf * CFrame.new(0, 11, 0) * CFrame.Angles(rad(-90), 0, 0) })
		make("SpotLight", spotHolder, { Color = color, Range = 16, Angle = 30, Brightness = stage.brightness * 1.2, Face = Enum.NormalId.Front, Shadows = true })
	end
	if order >= 5 then
		make("ParticleEmitter", anchor, {
			Texture = "rbxasset://textures/particles/sparkles_main.dds",
			Color = ColorSequence.new(color),
			LightEmission = 1,
			Size = NumberSequence.new(0.25, 0),
			Transparency = NumberSequence.new(0.2, 1),
			Rate = 3 + stage.particles * 0.3,
			Lifetime = NumberRange.new(2, 3),
			Speed = NumberRange.new(0.5, 1.5),
			SpreadAngle = Vector2.new(40, 40),
			EmissionDirection = Enum.NormalId.Top,
		})
	end
	if Config.RarityFx[rarity] >= 3 then
		make("ParticleEmitter", anchor, {
			Texture = "rbxasset://textures/particles/smoke_main.dds",
			Color = ColorSequence.new(color:Lerp(rgb(0, 0, 0), 0.4)),
			LightEmission = 0.3,
			Size = NumberSequence.new(2, 5),
			Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.3, 0.75), NumberSequenceKeypoint.new(1, 1) }),
			Rate = 3,
			Lifetime = NumberRange.new(3, 5),
			Speed = NumberRange.new(0.3, 0.8),
			SpreadAngle = Vector2.new(180, 20),
		})
	end
	folder.Parent = ped.part
	ped.fx = folder
end

function BaseService.Init(c: any)
	ctx = c
	for i, origin in ctx.World.plotOrigins do
		plots[i] = buildPlot(i, origin)
	end
end

local function updateVaultLabel(plot: Plot, data: any)
	plot.vaultLabel.Text = string.format("%s\n+%s / s", Util.Format(data.vault), Util.Format(plot.income))
end

function BaseService.CollectVault(player: Player, silent: boolean?)
	local data = ctx.Data.Get(player)
	local plot = playerPlot[player]
	if not data or not plot then
		return
	end
	local now = os.clock()
	if not silent and (vaultDebounce[player] or 0) > now then
		return
	end
	vaultDebounce[player] = now + 1
	local amount = math.floor(data.vault)
	if amount < 1 then
		return
	end
	data.vault -= amount
	ctx.AddCoins(player, amount, false)
	if not silent then
		ctx.Sound(player, "collect")
		ctx.FX(plot.vault.Position, { kind = "vault", at = plot.vault.Position + Vector3.new(0, 3, 0), amount = amount }, player)
		-- Kasse klappert
		plot.vault.CFrame = plot.vaultBase * CFrame.new(0, 0.8, 0)
		TweenService:Create(plot.vault, TweenInfo.new(0.5, Enum.EasingStyle.Bounce), { CFrame = plot.vaultBase }):Play()
	end
	ctx.Progress.Track(player, "vault", "any", amount)
	updateVaultLabel(plot, data)
end

-- Welche Monster werden ausgestellt? Die mit dem höchsten Einkommen zuerst (Mutationen zählen mit).
-- Ergebnis: Einträge "id" oder "id@mutation"
local function entryOf(key: string): (string, string?)
	local at = string.find(key, "@", 1, true)
	if at then
		return string.sub(key, 1, at - 1), string.sub(key, at + 1)
	end
	return key, nil
end
BaseService.EntryOf = entryOf

local function entryIncome(key: string): number
	local id, mut = entryOf(key)
	return Config.Enemies[id].income * Config.MutationMult(mut)
end

local function displayedMonsters(data: any, slots: number): { string }
	local keys: { string } = {}
	for id, count in data.monsters do
		if count > 0 and Config.Enemies[id] then
			local mutated = 0
			for mut, n in (data.mutants and data.mutants[id]) or {} do
				if Config.MutationById[mut] and n > 0 then
					n = math.min(n, count - mutated)
					mutated += n
					for _ = 1, math.min(n, slots) do
						table.insert(keys, id .. "@" .. mut)
					end
				end
			end
			for _ = 1, math.min(count - mutated, slots) do
				table.insert(keys, id)
			end
		end
	end
	table.sort(keys, function(a, b)
		local ia, ib = entryIncome(a), entryIncome(b)
		if ia ~= ib then
			return ia > ib
		end
		return a < b
	end)
	local result = {}
	for i = 1, math.min(slots, #keys) do
		result[i] = keys[i]
	end
	return result
end
BaseService.DisplayedMonsters = displayedMonsters

local function recalcIncome(player: Player, plot: Plot, data: any)
	plot.income = plot.baseIncome * ctx.CoinMult(player, true)
	data.lastIncome = plot.baseIncome * ctx.CoinMult(player, false) -- Offline: nur dauerhafte Boni
end

function BaseService.Refresh(player: Player)
	local data = ctx.Data.Get(player)
	local plot = playerPlot[player]
	if not data or not plot then
		return
	end
	local baseLevel = data.upgrades.base or 0
	local slots = ctx.Monetization.Slots(player)
	local shown = displayedMonsters(data, slots)

	local income = 0
	for _, key in shown do
		income += entryIncome(key)
	end
	plot.baseIncome = income * Config.BaseIncomeMult(baseLevel)
	recalcIncome(player, plot, data)
	buildDecor(plot, baseLevel)

	local signature = slots .. "|" .. baseLevel .. "|" .. table.concat(shown, ",")
	if signature ~= plot.signature then
		plot.signature = signature
		for i, ped in plot.pedestals do
			local key = shown[i]
			local id, mut = nil, nil
			if key then
				id, mut = entryOf(key)
			end
			if ped.monsterId ~= key or not key then
				if ped.display then
					ped.display:Destroy()
					ped.display = nil
				end
				ped.monsterId = key
				if id then
					local def = Config.Enemies[id]
					local model = Models.Build(id, if ped.inside then math.clamp(def.scale * 0.55, 0.55, 1.25) else math.clamp(def.scale * 0.6, 0.6, 1.4))
					Models.ApplyMutation(model, mut)
					local top = ped.part.Position + Vector3.new(0, 0.95, 0)
					local lp = plot.origin:PointToObjectSpace(top)
					local look = if ped.inside then (plot.origin * CFrame.new(0, 0, lp.Z)).Position else (plot.origin * CFrame.new(lp.X, 0, -100)).Position
					local baseCf = CFrame.lookAt(top, Vector3.new(look.X, top.Y, look.Z))
					model:PivotTo(baseCf)
					-- der Client lässt ausgestellte Monster sanft „atmen“ (Idle-Animation, nur lokal)
					model:SetAttribute("BaseCF", baseCf)
					model:SetAttribute("Style", def.style)
					model.Parent = plot.folder
					CollectionService:AddTag(model, "GalleryDisplay")
					ped.display = model
				end
				pedestalFx(ped, if id then Config.Enemies[id].rarity else nil)
			end
			if i > slots then
				ped.top.Color = LOCKED_COLOR
				ped.top.Transparency = 0
				ped.ring.Color = RIM_IDLE
				showLabel(ped.label, false)
			elseif id then
				local def = Config.Enemies[id]
				local mdef = mut and Config.MutationById[mut]
				local color = if mdef then mdef.color else Config.RarityColors[def.rarity] or OPEN_COLOR
				ped.top.Color = OPEN_COLOR:Lerp(color, 0.25)
				ped.top.Transparency = 0
				ped.ring.Color = color
				ped.label.Text = Config.MutatedName(id, mut)
				ped.label.TextColor3 = if mdef or (Config.RarityOrder[def.rarity] or 1) >= 5 then color else PAL.Ice
				ped.income.Text = "+" .. Util.Format(def.income * Config.MutationMult(mut) * Config.BaseIncomeMult(baseLevel)) .. " / s" .. (if mdef then "  (×" .. tostring(mdef.mult) .. ")" else "")
				showLabel(ped.label, true)
			else
				ped.top.Color = OPEN_COLOR
				ped.top.Transparency = 0.1
				ped.ring.Color = rgb(70, 40, 24)
				showLabel(ped.label, false)
			end
		end
	end
	updateVaultLabel(plot, data)
	ctx.MarkDirty(player)
end

function BaseService.Assign(player: Player): boolean
	for _, plot in plots do
		if not plot.owner then
			plot.owner = player
			playerPlot[player] = plot
			plot.signLabel.Text = "Scheune von " .. player.DisplayName
			plot.signLabel.TextColor3 = PAL.GoldBright
			showLabel(plot.vaultLabel, true)
			plot.signature = ""
			BaseService.Refresh(player)
			return true
		end
	end
	return false
end

function BaseService.Release(player: Player)
	local plot = playerPlot[player]
	playerPlot[player] = nil
	vaultDebounce[player] = nil
	if not plot then
		return
	end
	plot.owner = nil
	plot.income = 0
	plot.baseIncome = 0
	plot.signature = ""
	plot.signLabel.Text = "Verlassene Scheune"
	plot.signLabel.TextColor3 = PAL.Frost
	plot.vaultLabel.Text = "Kasse"
	showLabel(plot.vaultLabel, false)
	buildDecor(plot, 0)
	for _, ped in plot.pedestals do
		if ped.display then
			ped.display:Destroy()
			ped.display = nil
		end
		pedestalFx(ped, nil)
		ped.monsterId = nil
		ped.top.Color = LOCKED_COLOR
		ped.ring.Color = RIM_IDLE
		showLabel(ped.label, false)
	end
end

function BaseService.GetSpawn(player: Player): CFrame
	local plot = playerPlot[player]
	if plot then
		local pos = (plot.origin * CFrame.new(0, 4, -Config.PlotSize / 2 + 4)).Position
		local look = (plot.origin * CFrame.new(0, 4, 10)).Position
		return CFrame.lookAt(pos, look)
	end
	return ctx.World.hubSpawn
end

function BaseService.GetFirstPedestal(player: Player): Vector3?
	local plot = playerPlot[player]
	return plot and plot.pedestals[1].part.Position + Vector3.new(0, 2, 0)
end

function BaseService.GetVaultPosition(player: Player): Vector3?
	local plot = playerPlot[player]
	return plot and plot.vault.Position
end

function BaseService.IsInPlot(player: Player, position: Vector3): boolean
	local plot = playerPlot[player]
	if not plot then
		return false
	end
	local localPos = plot.origin:PointToObjectSpace(position)
	return math.abs(localPos.X) <= Config.PlotSize / 2 + 6 and math.abs(localPos.Z) <= Config.PlotSize / 2 + 6 and localPos.Y < 40
end

function BaseService.GetIncome(player: Player): number
	local plot = playerPlot[player]
	return if plot then plot.income else 0
end

-- Wird jede Sekunde aufgerufen
function BaseService.Tick()
	tickCount += 1
	for player, plot in playerPlot do
		local data = ctx.Data.Get(player)
		if data then
			recalcIncome(player, plot, data) -- Boosts/Events können ablaufen
			data.vault += plot.income
			if ctx.Monetization.HasPass(player, "AutoCollect") and tickCount % 5 == 0 then
				BaseService.CollectVault(player, true)
			end
			updateVaultLabel(plot, data)
			ctx.MarkDirty(player)
		end
	end
end

return BaseService
