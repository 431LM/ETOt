-- BaseService: Grundstücke als Monster-Galerien, Präsentationssockel, Tresor (Münzen pro Sekunde), Deko je Ausbaustufe.
-- Art Direction: dunkler polierter Stein, Goldintarsien, Eiskristall-Säulen, Seltenheit wird mit Licht inszeniert.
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
local LOCKED_COLOR = Color3.fromRGB(30, 34, 52) -- gesperrt: dunkel, gefroren
local OPEN_COLOR = Color3.fromRGB(200, 220, 240) -- frei: Eis
local RIM_IDLE = Color3.fromRGB(40, 48, 72)
local COLS, ROWS = 7, 4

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

-- Eingravierte Plakette vorn am Sockel: Name + Einkommen, in die Umgebung integriert statt schwebend
local function plaque(parent: Part, folder: Instance, cf: CFrame): (TextLabel, TextLabel)
	local plate = p(folder, { Name = "Plaque", CanCollide = false, CanQuery = false, Size = Vector3.new(6.2, 1.5, 0.3), CFrame = cf, Color = Theme.World.Obsidian, Material = Enum.Material.Marble })
	local trim = p(folder, { CanCollide = false, CanQuery = false, Size = Vector3.new(6.4, 0.12, 0.34), CFrame = cf * CFrame.new(0, 0.78, 0), Color = PAL.Gold, Material = Enum.Material.Foil })
	trim.Name = "PlaqueTrim"
	local gui = make("SurfaceGui", plate, { Face = Enum.NormalId.Front, SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud, PixelsPerStud = 40, LightInfluence = 0, Brightness = 1.6, Enabled = false })
	pcall(function()
		(gui :: any).MaxDistance = 80
	end)
	local name = make("TextLabel", gui, { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 0.55), Font = Theme.Fonts.Display, TextScaled = true, TextColor3 = PAL.Ice, Text = "" })
	local income = make("TextLabel", gui, { BackgroundTransparency = 1, Position = UDim2.fromScale(0, 0.55), Size = UDim2.fromScale(1, 0.42), Font = Theme.Fonts.Label, TextScaled = true, TextColor3 = PAL.Gold, Text = "" })
	return name, income
end

local function buildPlot(index: number, origin: CFrame): Plot
	local folder = Instance.new("Folder")
	folder.Name = "Plot" .. index
	folder.Parent = ctx.World.map

	local half = Config.PlotSize / 2
	local stone = Theme.World.Obsidian
	-- Galerieboden: polierter dunkler Stein mit Goldintarsien zwischen den Reihen
	p(folder, { Name = "Floor", Size = Vector3.new(Config.PlotSize - 2, 0.4, Config.PlotSize - 2), CFrame = origin * CFrame.new(0, 1.2, 0), Color = Color3.fromRGB(24, 28, 46), Material = Enum.Material.Marble, Reflectance = 0.08 })
	for row = 0, ROWS do
		p(folder, { CanCollide = false, CanQuery = false, Size = Vector3.new(Config.PlotSize - 10, 0.06, 0.35), CFrame = origin * CFrame.new(0, 1.42, -21.5 + row * 15), Color = PAL.Gold, Material = Enum.Material.Foil })
	end
	-- Mittelgang in Cyan, führt vom Tor zur Galerie
	p(folder, { CanCollide = false, CanQuery = false, Size = Vector3.new(0.4, 0.06, 26), CFrame = origin * CFrame.new(0, 1.42, -35), Color = PAL.Cyan, Material = Enum.Material.Neon, Transparency = 0.2 })

	-- Niedrige Steinmauern mit Goldkante; Eiskristall-Säulen in regelmäßigem Abstand
	local function wall(cf: CFrame, length: number)
		p(folder, { Name = "Fence", Size = Vector3.new(length, 3, 1.2), CFrame = cf * CFrame.new(0, 2.5, 0), Color = stone, Material = Enum.Material.Slate })
		p(folder, { Name = "FenceTrim", CanCollide = false, Size = Vector3.new(length, 0.25, 1.35), CFrame = cf * CFrame.new(0, 4.1, 0), Color = PAL.Gold, Material = Enum.Material.Foil })
	end
	wall(origin * CFrame.new(0, 0, half - 0.6), Config.PlotSize)
	for _, sgn in { -1, 1 } do
		wall(origin * CFrame.new(sgn * (half - 0.6), 0, 0) * CFrame.Angles(0, math.rad(90), 0), Config.PlotSize)
		wall(origin * CFrame.new(sgn * (10 + (half - 10) / 2), 0, -half + 0.6), half - 10)
		for z = -half + 12, half - 6, 22 do
			local pillar = origin * CFrame.new(sgn * (half - 0.6), 0, z)
			p(folder, { CanCollide = false, CanQuery = false, Size = Vector3.new(1.8, 7, 1.8), CFrame = pillar * CFrame.new(0, 5, 0) * CFrame.Angles(0, math.rad(45), 0), Color = Theme.World.IceCrystal, Material = Enum.Material.Glass, Transparency = 0.25 })
			p(folder, { CanCollide = false, CanQuery = false, Size = Vector3.new(0.6, 5, 0.6), CFrame = pillar * CFrame.new(0, 5, 0), Color = PAL.Cyan, Material = Enum.Material.Neon, Transparency = 0.25 })
		end
	end
	-- Tor: zwei Obelisken mit Cyan-Spitzen, Querbalken mit Goldkante
	for _, sgn in { -1, 1 } do
		p(folder, { Size = Vector3.new(2.4, 15, 2.4), CFrame = origin * CFrame.new(sgn * 10, 8, -half + 0.6), Color = stone, Material = Enum.Material.Slate })
		local tip = p(folder, { CanCollide = false, Size = Vector3.new(1.7, 1.7, 1.7), CFrame = origin * CFrame.new(sgn * 10, 16.4, -half + 0.6) * CFrame.Angles(0, math.rad(45), math.rad(45)), Color = PAL.Cyan, Material = Enum.Material.Neon })
		make("PointLight", tip, { Color = PAL.Cyan, Range = 16, Brightness = 1.2, Shadows = false })
	end
	local beam = p(folder, { Size = Vector3.new(22, 1.6, 2), CFrame = origin * CFrame.new(0, 14.6, -half + 0.6), Color = stone, Material = Enum.Material.Slate })
	p(folder, { CanCollide = false, Size = Vector3.new(22.2, 0.2, 2.1), CFrame = origin * CFrame.new(0, 13.75, -half + 0.6), Color = PAL.Gold, Material = Enum.Material.Foil })
	local signLabel = WorldBuilder.Billboard(beam, "Freie Galerie", PAL.Frost, UDim2.fromScale(22, 3), 3.2, 250, true)

	-- 28 Präsentationssockel (7 × 4): Steinsockel, Eisplatte, Licht-Rand, Plakette
	local pedestals = {}
	for row = 0, ROWS - 1 do
		for col = 0, COLS - 1 do
			local cf = origin * CFrame.new(-39 + col * 13, 1.7, -14 + row * 15)
			local ped = make("Part", folder, {
				Name = "Pedestal",
				Anchored = true,
				Shape = Enum.PartType.Cylinder,
				Size = Vector3.new(1.4, 8.6, 8.6),
				CFrame = cf * CFrame.Angles(0, 0, math.rad(90)),
				Color = stone,
				Material = Enum.Material.Marble,
			})
			local top = make("Part", folder, {
				Name = "PedestalTop",
				Anchored = true,
				CanCollide = false,
				CanQuery = false,
				Shape = Enum.PartType.Cylinder,
				Size = Vector3.new(0.25, 7.4, 7.4),
				CFrame = cf * CFrame.new(0, 0.78, 0) * CFrame.Angles(0, 0, math.rad(90)),
				Color = LOCKED_COLOR,
				Material = Enum.Material.Ice,
			})
			local ring = make("Part", folder, {
				Anchored = true,
				CanCollide = false,
				CanQuery = false,
				CastShadow = false,
				Shape = Enum.PartType.Cylinder,
				Size = Vector3.new(0.3, 9, 9),
				CFrame = cf * CFrame.new(0, 0.62, 0) * CFrame.Angles(0, 0, math.rad(90)),
				Color = RIM_IDLE,
				Material = Enum.Material.Neon,
			})
			-- Plakette vorn (Richtung Tor), leicht nach oben geneigt
			local label, income = plaque(ped, folder, cf * CFrame.new(0, -0.15, -4.6) * CFrame.Angles(math.rad(20), 0, 0))
			showLabel(label, false)
			table.insert(pedestals, { part = ped, ring = ring, top = top, label = label, income = income, cf = cf })
		end
	end

	-- Tresor: dunkle Schatztruhe mit Goldbeschlägen und glühendem Spalt (vorne links, neben dem Tor)
	local vaultBase = origin * CFrame.new(-30, 2.2, -42)
	local vault = make("Part", folder, {
		Name = "Vault",
		Anchored = true,
		Size = Vector3.new(9, 4, 6),
		CFrame = vaultBase,
		Color = stone,
		Material = Enum.Material.Marble,
	})
	for _, x in { -3.6, 0, 3.6 } do
		local band = make("Part", vault, { Name = "Band", Anchored = false, CanCollide = false, CanQuery = false, Massless = true, Size = Vector3.new(0.5, 4.1, 6.1), Color = PAL.Gold, Material = Enum.Material.Foil })
		band.CFrame = vaultBase * CFrame.new(x, 0, 0)
		make("WeldConstraint", band, { Part0 = vault, Part1 = band })
	end
	local seam = make("Part", vault, { Name = "Seam", Anchored = false, CanCollide = false, CanQuery = false, Massless = true, CastShadow = false, Size = Vector3.new(9.1, 0.25, 6.1), Color = PAL.GoldBright, Material = Enum.Material.Neon })
	seam.CFrame = vaultBase * CFrame.new(0, 0.9, 0)
	make("WeldConstraint", seam, { Part0 = vault, Part1 = seam })
	local vaultLight = Instance.new("PointLight")
	vaultLight.Color = PAL.GoldBright
	vaultLight.Range = 18
	vaultLight.Brightness = 1.5
	vaultLight.Shadows = false
	vaultLight.Parent = vault
	local vaultLabel = WorldBuilder.Billboard(vault, "Tresor", PAL.GoldBright, UDim2.fromScale(10, 3), 5, 120)
	showLabel(vaultLabel, false)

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
-- Deko je Basis-Stufe (Config.BaseDecorText)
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
	local function d(props: { [string]: any }): Part
		props.CanQuery = false
		props.CanTouch = false
		return p(f, props)
	end
	if level >= 1 then
		-- Goldene Lichterketten auf den Mauerkanten
		for x = -half + 3, half - 3, 4 do
			d({ Shape = Enum.PartType.Ball, Size = Vector3.new(0.55, 0.55, 0.55), CFrame = o * CFrame.new(x, 4.45, half - 0.6), Color = PAL.GoldBright, Material = Enum.Material.Neon, CanCollide = false })
		end
	end
	if level >= 2 then
		-- Laternen entlang des Mittelgangs
		for _, sgn in { -1, 1 } do
			for z = -44, -26, 9 do
				d({ Size = Vector3.new(0.5, 6, 0.5), CFrame = o * CFrame.new(sgn * 5, 4.4, z), Color = PAL.Night, Material = Enum.Material.Metal })
				local lamp = d({ Size = Vector3.new(1.1, 1.4, 1.1), CFrame = o * CFrame.new(sgn * 5, 8, z), Color = Theme.World.Lantern, Material = Enum.Material.Neon, CanCollide = false })
				make("PointLight", lamp, { Range = 12, Brightness = 1.2, Color = Theme.World.Lantern, Shadows = false })
			end
		end
	end
	if level >= 3 then
		-- Tanne mit goldenen Lichtern in der Ecke
		local base = o * CFrame.new(32, 1.4, -40)
		for i, w in { 9, 7, 5 } do
			for k = 0, 3 do
				make("WedgePart", f, { Anchored = true, CanQuery = false, Size = Vector3.new(w, 4, w / 2), CFrame = base * CFrame.new(0, i * 3, 0) * CFrame.Angles(0, math.rad(k * 90), 0) * CFrame.new(0, 0, -w / 4) * CFrame.Angles(0, math.rad(180), 0), Color = Theme.World.FirNeedle, Material = Enum.Material.Grass })
			end
		end
		d({ Size = Vector3.new(1.6, 1.6, 0.4), CFrame = base * CFrame.new(0, 12.4, 0) * CFrame.Angles(0, 0, math.rad(45)), Color = PAL.GoldBright, Material = Enum.Material.Neon })
	end
	if level >= 4 then
		-- Samtläufer in tiefem Rot mit Goldrand
		d({ Size = Vector3.new(7, 0.1, 46), CFrame = o * CFrame.new(0, 1.46, -26), Color = PAL.RedDeep, Material = Enum.Material.Fabric, CanCollide = false })
		for _, sgn in { -1, 1 } do
			d({ Size = Vector3.new(0.3, 0.12, 46), CFrame = o * CFrame.new(sgn * 3.6, 1.48, -26), Color = PAL.Gold, Material = Enum.Material.Foil, CanCollide = false })
		end
	end
	if level >= 5 then
		-- Eisskulpturen: Kristallfiguren hinten in der Galerie
		for _, sgn in { -1, 1 } do
			for k = 0, 2 do
				d({ Size = Vector3.new(1.8, 6 - k * 1.2, 1.8), CFrame = o * CFrame.new(sgn * (44 - k * 1.5), 4 - k * 0.4, 42 + k) * CFrame.Angles(math.rad(k * 12), math.rad(45), 0), Color = Theme.World.IceCrystal, Material = Enum.Material.Glass, Transparency = 0.2 })
			end
		end
	end
	if level >= 6 then
		-- vergoldete Mauerkronen
		for _, sgn in { -1, 1 } do
			d({ Size = Vector3.new(0.5, 0.5, Config.PlotSize), CFrame = o * CFrame.new(sgn * (half - 0.6), 4.5, 0), Color = PAL.Gold, Material = Enum.Material.Foil, CanCollide = false })
		end
		d({ Size = Vector3.new(Config.PlotSize, 0.5, 0.5), CFrame = o * CFrame.new(0, 4.5, half - 0.6), Color = PAL.Gold, Material = Enum.Material.Foil, CanCollide = false })
	end
	if level >= 7 then
		-- Funkenfontänen am Tor (Cyan und Gold)
		for _, sgn in { -1, 1 } do
			local fountain = d({ Size = Vector3.new(2, 1, 2), CFrame = o * CFrame.new(sgn * 14, 1.9, -46), Color = Theme.World.Obsidian, Material = Enum.Material.Marble })
			make("ParticleEmitter", fountain, {
				Texture = "rbxasset://textures/particles/sparkles_main.dds",
				Color = ColorSequence.new(PAL.Cyan, PAL.GoldBright),
				LightEmission = 1,
				Size = NumberSequence.new(0.5, 0),
				Rate = 22,
				Lifetime = NumberRange.new(0.8, 1.2),
				Speed = NumberRange.new(14, 18),
				SpreadAngle = Vector2.new(10, 10),
				Acceleration = Vector3.new(0, -25, 0),
				EmissionDirection = Enum.NormalId.Top,
			})
		end
	end
	if level >= 8 then
		-- Nordlicht-Bogen über dem Tor
		local colors = { PAL.Aurora, PAL.Cyan, PAL.Nebula }
		for i = 0, 12 do
			local a = math.pi * i / 12
			d({ Size = Vector3.new(2.4, 2.4, 0.6), CFrame = o * CFrame.new(math.cos(a) * 15, 17 + math.sin(a) * 9, -half + 0.6) * CFrame.Angles(0, 0, a), Color = colors[i % 3 + 1], Material = Enum.Material.Neon, CanCollide = false, Transparency = 0.35 })
		end
	end
	if level >= 9 then
		local pyr = d({ Size = Vector3.new(5, 7, 5), CFrame = o * CFrame.new(-32, 5, 42) * CFrame.Angles(0, math.rad(45), 0), Color = PAL.Nebula, Material = Enum.Material.Glass, Transparency = 0.3 })
		make("PointLight", pyr, { Range = 16, Brightness = 2, Color = PAL.Nebula, Shadows = false })
	end
	if level >= 10 then
		-- Thron-Podest hinten in der Mitte
		local throne = d({ Size = Vector3.new(12, 1.2, 10), CFrame = o * CFrame.new(0, 2, 42), Color = Theme.World.Obsidian, Material = Enum.Material.Marble })
		d({ Size = Vector3.new(12.2, 0.2, 10.2), CFrame = o * CFrame.new(0, 2.65, 42), Color = PAL.Gold, Material = Enum.Material.Foil })
		make("ParticleEmitter", throne, {
			Texture = "rbxasset://textures/particles/sparkles_main.dds",
			Color = ColorSequence.new(PAL.GoldBright),
			LightEmission = 1,
			Size = NumberSequence.new(0.7, 0),
			Rate = 12,
			Lifetime = NumberRange.new(1, 2),
			Speed = NumberRange.new(2, 4),
			EmissionDirection = Enum.NormalId.Top,
		})
	end
end

----------------------------------------------------------------------
-- Effekte am Sockel je Seltenheit: Licht statt Bonbonfarben
--   Uncommon: leuchtender Rand · Rare: Spotlicht + Funken · Epic: aufsteigende Lichtfunken
--   Legendary: goldener Lichtschimmer · Mythic/Secret: Lichtsäule bis in den Himmel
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
	-- Münzfunken: „dieses Monster verdient Geld“ (dezent, immer)
	local anchor = make("Part", folder, { Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, Transparency = 1, Size = Vector3.new(6, 0.2, 6), CFrame = ped.cf * CFrame.new(0, 1, 0) })
	make("ParticleEmitter", anchor, {
		Texture = "rbxasset://textures/particles/sparkles_main.dds",
		Color = ColorSequence.new(PAL.GoldBright),
		LightEmission = 0.8,
		Size = NumberSequence.new(0.4, 0),
		Rate = 1.5 + stage.particles * 0.2,
		Lifetime = NumberRange.new(1, 1.6),
		Speed = NumberRange.new(1.5, 3),
		EmissionDirection = Enum.NormalId.Top,
	})
	if order >= 3 then
		-- Spotlicht von oben: das Monster steht im Rampenlicht
		local spotHolder = make("Part", folder, { Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, Transparency = 1, Size = Vector3.new(1, 1, 1), CFrame = ped.cf * CFrame.new(0, 16, 0) * CFrame.Angles(math.rad(-90), 0, 0) })
		make("SpotLight", spotHolder, { Color = color, Range = 22, Angle = 34, Brightness = stage.brightness * 1.6, Face = Enum.NormalId.Front, Shadows = false })
	end
	if stage.particles >= 9 then
		-- aufsteigende Lichtfunken in der Seltenheitsfarbe
		make("ParticleEmitter", anchor, {
			Texture = "rbxasset://textures/particles/sparkles_main.dds",
			Color = ColorSequence.new(color, PAL.Ice),
			LightEmission = 1,
			Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(0.5, 0.5), NumberSequenceKeypoint.new(1, 0) }),
			Transparency = NumberSequence.new(0.1, 1),
			Rate = stage.particles * 0.6,
			Lifetime = NumberRange.new(2, 3.2),
			Speed = NumberRange.new(1.5, 3.5),
			SpreadAngle = Vector2.new(25, 25),
			EmissionDirection = Enum.NormalId.Top,
		})
	end
	if order >= 5 then
		make("PointLight", anchor, { Color = color, Range = 14, Brightness = stage.brightness * 0.6, Shadows = false })
	end
	if Config.RarityFx[rarity] >= 3 then
		-- Lichtsäule bis in den Himmel, langsam atmend
		local pillar = make("Part", folder, {
			Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false,
			Shape = Enum.PartType.Cylinder, Material = Enum.Material.Neon, Color = color, Transparency = 0.8,
			Size = Vector3.new(60, 5.5, 5.5), CFrame = ped.cf * CFrame.new(0, 31, 0) * CFrame.Angles(0, 0, math.rad(90)),
		})
		TweenService:Create(pillar, Theme.Motion.Breathe, { Transparency = 0.92 }):Play()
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
		-- Tresor hüpft
		plot.vault.CFrame = plot.vaultBase * CFrame.new(0, 0.8, 0)
		TweenService:Create(plot.vault, TweenInfo.new(0.5, Enum.EasingStyle.Bounce), { CFrame = plot.vaultBase }):Play()
	end
	ctx.Progress.Track(player, "vault", "any", amount)
	updateVaultLabel(plot, data)
end

-- Welche Monster werden ausgestellt? Die mit dem höchsten Einkommen zuerst.
local function displayedMonsters(data: any, slots: number): { string }
	local ids = {}
	for id, count in data.monsters do
		if count > 0 and Config.Enemies[id] then
			table.insert(ids, id)
		end
	end
	table.sort(ids, function(a, b)
		return Config.Enemies[a].income > Config.Enemies[b].income
	end)
	local result = {}
	for _, id in ids do
		for _ = 1, data.monsters[id] do
			if #result >= slots then
				return result
			end
			table.insert(result, id)
		end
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
	for _, id in shown do
		income += Config.Enemies[id].income
	end
	plot.baseIncome = income * Config.BaseIncomeMult(baseLevel)
	recalcIncome(player, plot, data)
	buildDecor(plot, baseLevel)

	local signature = slots .. "|" .. baseLevel .. "|" .. table.concat(shown, ",")
	if signature ~= plot.signature then
		plot.signature = signature
		for i, ped in plot.pedestals do
			local id = shown[i]
			if ped.monsterId ~= id or not id then
				if ped.display then
					ped.display:Destroy()
					ped.display = nil
				end
				ped.monsterId = id
				if id then
					local def = Config.Enemies[id]
					local model = Models.Build(id, math.clamp(def.scale * 0.75, 0.6, 1.7))
					local top = ped.part.Position + Vector3.new(0, 0.95, 0)
					local look = (plot.origin * CFrame.new(0, 0, -100)).Position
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
				ped.top.Transparency = 0.2
				ped.ring.Color = RIM_IDLE
				showLabel(ped.label, false)
			elseif id then
				local def = Config.Enemies[id]
				local color = Config.RarityColors[def.rarity] or OPEN_COLOR
				ped.top.Color = OPEN_COLOR:Lerp(color, 0.25)
				ped.top.Transparency = 0
				ped.ring.Color = color
				ped.label.Text = def.name
				ped.label.TextColor3 = if (Config.RarityOrder[def.rarity] or 1) >= 5 then color else PAL.Ice
				ped.income.Text = "+" .. Util.Format(def.income * Config.BaseIncomeMult(baseLevel)) .. " / s"
				showLabel(ped.label, true)
			else
				ped.top.Color = OPEN_COLOR
				ped.top.Transparency = 0.1
				ped.ring.Color = PAL.CyanDeep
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
			plot.signLabel.Text = "Galerie von " .. player.DisplayName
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
	plot.signLabel.Text = "Freie Galerie"
	plot.signLabel.TextColor3 = PAL.Frost
	plot.vaultLabel.Text = "Tresor"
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
		local pos = (plot.origin * CFrame.new(0, 4, -38)).Position
		local look = (plot.origin * CFrame.new(0, 4, 0)).Position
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
