-- WorldBuilder: erzeugt die komplette Map per Skript (Erde, Schneefeld, Sternenport, Galerie-Grundstücke, Planeten).
-- Art Direction „Cosmic Christmas Nightmare“: eine stille Winternacht unter Polarlicht, warme Laternen gegen kalte
-- Magie, dunkler polierter Stein mit Goldintarsien. Farben kommen aus Shared/Theme.
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Theme = require(ReplicatedStorage.Shared.Theme)

local WorldBuilder = {}
local PAL = Theme.Palette
local W = Theme.World

export type PlanetInfo = {
	index: number,
	def: Config.PlanetDef,
	folder: Folder,
	center: Vector3,
	radius: number,
	landing: CFrame,
	portalPrompt: ProximityPrompt,
	arena: Vector3,
	treasure: Vector3,
}

export type World = {
	planets: { PlanetInfo },
	rampPrompt: ProximityPrompt,
	rampTop: Vector3,
	plotOrigins: { CFrame },
	hubSpawn: CFrame,
	map: Folder,
}

local rad = math.rad

local function part(parent: Instance, props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for k, v in props do
		(p :: any)[k] = v
	end
	p.Parent = parent
	return p
end

local function deco(parent: Instance, props: { [string]: any }): Part
	-- reine Deko: keine Kollision mit Effekten, kein Schatten bei Leuchtteilen
	props.CanTouch = false
	props.CanQuery = false
	local p = part(parent, props)
	if p.Material == Enum.Material.Neon then
		p.CastShadow = false
	end
	return p
end

local function wedge(parent: Instance, props: { [string]: any }): WedgePart
	local p = Instance.new("WedgePart")
	p.Anchored = true
	for k, v in props do
		(p :: any)[k] = v
	end
	p.Parent = parent
	return p
end

local function light(parent: Instance, color: Color3, range: number, brightness: number?): PointLight
	local l = Instance.new("PointLight")
	l.Color = color
	l.Range = range
	l.Brightness = brightness or 1.2
	l.Shadows = false
	l.Parent = parent
	return l
end

-- Weltbeschriftung: ruhige Großbuchstaben (Michroma) oder märchenhafte Namen (Fondamento), nie Emoji-Schilder
local function billboard(adornee: BasePart, text: string, color: Color3, size: UDim2, offsetY: number, maxDistance: number?, display: boolean?): TextLabel
	local gui = Instance.new("BillboardGui")
	gui.Size = size
	gui.StudsOffset = Vector3.new(0, offsetY, 0)
	gui.AlwaysOnTop = false
	gui.MaxDistance = maxDistance or 250
	gui.LightInfluence = 0
	gui.Adornee = adornee
	gui.Parent = adornee
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextColor3 = color
	label.TextScaled = true
	label.Font = if display then Theme.Fonts.Display else Theme.Fonts.Label
	label.TextStrokeColor3 = PAL.Night
	label.TextStrokeTransparency = 0.35
	label.Parent = gui
	return label
end

WorldBuilder.Billboard = billboard

----------------------------------------------------------------------
-- Licht: Grundstimmung der Erde (der Client blendet je Ort weich um, siehe Config.EarthLook / planet.look)
----------------------------------------------------------------------
local function setupLighting()
	local look = Config.EarthLook
	Lighting.ClockTime = look.clock
	Lighting.Brightness = look.brightness
	Lighting.Ambient = look.ambient
	Lighting.OutdoorAmbient = look.outdoor
	Lighting.GlobalShadows = true
	Lighting.EnvironmentDiffuseScale = 0.5
	Lighting.EnvironmentSpecularScale = 1
	Lighting.ExposureCompensation = 0.15
	local sky = Instance.new("Sky")
	sky.StarCount = 6000
	sky.CelestialBodiesShown = true
	sky.MoonAngularSize = 22
	sky.SunAngularSize = 8
	sky.Parent = Lighting
	local bloom = Instance.new("BloomEffect")
	bloom.Intensity = 0.9
	bloom.Size = 28
	bloom.Threshold = 1.25
	bloom.Parent = Lighting
	local cc = Instance.new("ColorCorrectionEffect")
	cc.Saturation = -0.04
	cc.Contrast = 0.12
	cc.Brightness = 0.02
	cc.TintColor = look.tint
	cc.Parent = Lighting
	local atmosphere = Instance.new("Atmosphere")
	atmosphere.Density = look.density
	atmosphere.Offset = 0.25
	atmosphere.Color = look.atmos
	atmosphere.Decay = look.decay
	atmosphere.Glare = look.glare
	atmosphere.Haze = look.haze
	atmosphere.Parent = Lighting
	local sunRays = Instance.new("SunRaysEffect")
	sunRays.Intensity = 0.03
	sunRays.Spread = 0.5
	sunRays.Parent = Lighting
end

-- Polarlicht: riesige, halbtransparente Lichtvorhänge am Himmel (Richtung Startrampe = Richtung All)
local AURORA_COLORS = { PAL.Aurora, PAL.Cyan, Color3.fromRGB(110, 160, 255), PAL.Nebula }
local function aurora(parent: Instance, center: Vector3, width: number, height: number, segments: number, seed: number, name: string?)
	local folder = Instance.new("Folder")
	folder.Name = name or "Aurora"
	folder.Parent = parent
	local rng = Random.new(seed)
	local segW = width / segments
	for i = 0, segments - 1 do
		local t = i / (segments - 1)
		local x = (t - 0.5) * width
		local z = math.sin(t * math.pi * 2.3 + seed) * width * 0.08
		local y = math.sin(t * math.pi * 3.1) * height * 0.12
		local c = AURORA_COLORS[(i // 3) % #AURORA_COLORS + 1]:Lerp(AURORA_COLORS[((i // 3) + 1) % #AURORA_COLORS + 1], (i % 3) / 3)
		local seg = deco(folder, {
			Name = "Curtain",
			Size = Vector3.new(segW * 1.15, height * rng:NextNumber(0.75, 1.1), 0.4),
			CFrame = CFrame.new(center + Vector3.new(x, y, z)) * CFrame.Angles(rad(rng:NextNumber(-6, 6)), rad(math.cos(t * math.pi * 2.3 + seed) * 25), 0),
			Color = c,
			Material = Enum.Material.Neon,
			Transparency = 0.84,
			CanCollide = false,
			CastShadow = false,
		})
		seg:SetAttribute("Phase", t * 6.28)
	end
	return folder
end

local function buildEarthTerrain(rng: Random)
	local terrain = workspace.Terrain
	terrain:SetMaterialColor(Enum.Material.Snow, Color3.fromRGB(240, 246, 255))
	terrain:SetMaterialColor(Enum.Material.Glacier, Color3.fromRGB(170, 215, 245))
	terrain:FillBlock(CFrame.new(0, -6, 0), Vector3.new(2400, 8, 2400), Enum.Material.Snow)

	local lake = Vector3.new(520, 0, -320)
	local function hill(x: number, z: number, radius: number)
		if (Vector3.new(x, 0, z) - lake).Magnitude < 75 + radius then
			return
		end
		terrain:FillBall(Vector3.new(x, -radius * 0.55, z), radius, Enum.Material.Snow)
	end
	for _ = 1, 38 do
		local side = if rng:NextNumber() < 0.5 then -1 else 1
		hill(side * rng:NextNumber(400, 660), rng:NextNumber(-650, 120), rng:NextNumber(25, 60))
	end
	for _ = 1, 16 do
		hill(rng:NextNumber(-650, 650), rng:NextNumber(450, 660), rng:NextNumber(25, 60))
	end
	for _ = 1, 8 do
		hill(rng:NextNumber(-380, 380), rng:NextNumber(-690, -630), rng:NextNumber(20, 45))
	end

	-- Bergkette rundherum
	for i = 0, 23 do
		local a = i / 24 * math.pi * 2 + rng:NextNumber(-0.08, 0.08)
		local d = rng:NextNumber(780, 880)
		local radius = rng:NextNumber(90, 140)
		local base = Vector3.new(math.cos(a) * d, -radius * 0.3, math.sin(a) * d)
		terrain:FillBall(base, radius, Enum.Material.Rock)
		terrain:FillBall(base + Vector3.new(0, radius * 0.55, 0), radius * 0.62, Enum.Material.Snow)
		terrain:FillBall(base + Vector3.new(0, radius * 0.95, 0), radius * 0.35, Enum.Material.Snow)
	end

	-- zugefrorener See
	terrain:FillCylinder(CFrame.new(lake + Vector3.new(0, 20, 0)), 44, 70, Enum.Material.Air)
	terrain:FillCylinder(CFrame.new(lake + Vector3.new(0, -2.5, 0)), 3, 65, Enum.Material.Glacier)
end

-- Tanne: drei Ebenen aus je vier Keilen (spitze Pyramiden statt Klötze), Schneekappen, dunkles Tannengrün
local function pineTree(parent: Instance, pos: Vector3, height: number, rng: Random)
	local yaw = rng:NextNumber(0, 90)
	part(parent, {
		Size = Vector3.new(height * 0.07, height * 0.3, height * 0.07),
		Position = pos + Vector3.new(0, height * 0.15, 0),
		Color = W.Bark,
		Material = Enum.Material.Wood,
		CanQuery = false,
	})
	for tier = 0, 2 do
		local w = height * (0.56 - tier * 0.14)
		local h = height * (0.36 - tier * 0.04)
		local y = height * (0.22 + tier * 0.24)
		local needle = W.FirNeedle:Lerp(PAL.FirLight, tier * 0.12)
		for k = 0, 3 do
			local cf = CFrame.new(pos + Vector3.new(0, y + h / 2, 0)) * CFrame.Angles(0, rad(yaw + k * 90), 0)
			wedge(parent, {
				Size = Vector3.new(w, h, w / 2),
				CFrame = cf * CFrame.new(0, 0, -w / 4) * CFrame.Angles(0, rad(180), 0),
				Color = needle,
				Material = Enum.Material.Grass,
				CanQuery = false,
				CanTouch = false,
			})
			-- Schneekappe auf der oberen Hälfte jeder Ebene
			wedge(parent, {
				Size = Vector3.new(w * 0.52, h * 0.5, w * 0.27),
				CFrame = cf * CFrame.new(0, h * 0.27, -w * 0.13) * CFrame.Angles(0, rad(180), 0),
				Color = W.Snow,
				Material = Enum.Material.Snow,
				CanQuery = false,
				CanTouch = false,
				CanCollide = false,
			})
		end
	end
end

-- Laterne: warmes Licht als Gegenpol zur kalten Nacht
local function lantern(parent: Instance, pos: Vector3, color: Color3?, height: number?)
	local h = height or 9
	local c = color or W.Lantern
	deco(parent, { Size = Vector3.new(0.7, h, 0.7), Position = pos + Vector3.new(0, h / 2, 0), Color = PAL.Night, Material = Enum.Material.Metal })
	deco(parent, { Size = Vector3.new(2.2, 0.4, 2.2), Position = pos + Vector3.new(0, h + 0.2, 0), Color = PAL.Night, Material = Enum.Material.Metal })
	local glass = deco(parent, { Size = Vector3.new(1.5, 1.9, 1.5), Position = pos + Vector3.new(0, h + 1.35, 0), Color = c, Material = Enum.Material.Neon, Transparency = 0.15, CanCollide = false })
	deco(parent, { Size = Vector3.new(2.2, 0.4, 2.2), Position = pos + Vector3.new(0, h + 2.5, 0), Color = PAL.Night, Material = Enum.Material.Metal })
	deco(parent, { Size = Vector3.new(1, 0.6, 1), Position = pos + Vector3.new(0, h + 2.95, 0), Color = PAL.Gold, Material = Enum.Material.Foil })
	light(glass, c, 20, 1.4)
end

-- Eiskristall-Gruppe: magisches Cyan, leicht durchscheinend
local function crystalCluster(parent: Instance, pos: Vector3, scale: number, rng: Random, color: Color3?, withLight: boolean?)
	local c = color or W.IceCrystal
	for k = 1, rng:NextInteger(3, 5) do
		local h = scale * rng:NextNumber(0.5, 1)
		local w = h * rng:NextNumber(0.18, 0.28)
		deco(parent, {
			Size = Vector3.new(w, h, w),
			CFrame = CFrame.new(pos + Vector3.new(rng:NextNumber(-1, 1) * scale * 0.25, h * 0.4, rng:NextNumber(-1, 1) * scale * 0.25))
				* CFrame.Angles(rad(rng:NextNumber(-25, 25)), rad(rng:NextNumber(0, 90)), rad(rng:NextNumber(-25, 25))),
			Color = c,
			Material = Enum.Material.Glass,
			Transparency = 0.25,
			Reflectance = 0.15,
		})
		if k == 1 then
			-- leuchtender Kern
			deco(parent, {
				Size = Vector3.new(w * 0.4, h * 0.7, w * 0.4),
				CFrame = CFrame.new(pos + Vector3.new(0, h * 0.4, 0)),
				Color = c,
				Material = Enum.Material.Neon,
				Transparency = 0.3,
				CanCollide = false,
			})
		end
	end
	if withLight then
		local anchor = deco(parent, { Size = Vector3.new(1, 1, 1), Position = pos + Vector3.new(0, scale * 0.5, 0), Transparency = 1, CanCollide = false })
		light(anchor, c, scale * 1.8, 1.1)
	end
end

local function christmasTree(parent: Instance, pos: Vector3)
	local rng = Random.new(7)
	pineTree(parent, pos, 40, rng)
	-- warme Goldlichter, wenige rote Akzente, ein paar kalte Cyan-Funken
	local colors = { PAL.GoldBright, PAL.GoldBright, PAL.Red, PAL.Cyan }
	for i = 1, 46 do
		local h = rng:NextNumber(9, 34)
		local r = (40 - h) * 0.27 + 0.6
		local a = i * 2.4
		local bulb = deco(parent, {
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(0.9, 0.9, 0.9),
			Position = pos + Vector3.new(math.cos(a) * r, h, math.sin(a) * r),
			Color = colors[(i % #colors) + 1],
			Material = Enum.Material.Neon,
			CanCollide = false,
		})
		bulb.Name = "Light"
	end
	-- Stern: zwei gekreuzte, gedrehte Platten in Gold
	for k = 0, 1 do
		deco(parent, {
			Name = "Star",
			Size = Vector3.new(3.4, 3.4, 0.5),
			CFrame = CFrame.new(pos + Vector3.new(0, 42, 0)) * CFrame.Angles(0, rad(k * 90), rad(45)),
			Color = PAL.GoldBright,
			Material = Enum.Material.Neon,
		})
	end
	local starAnchor = deco(parent, { Size = Vector3.new(1, 1, 1), Position = pos + Vector3.new(0, 42, 0), Transparency = 1, CanCollide = false })
	light(starAnchor, PAL.GoldBright, 40, 2)
end

-- Wegstein: dunkler Obelisk mit goldener Gravur statt Holzschild
local function waystone(parent: Instance, pos: Vector3, text: string, color: Color3)
	local stone = part(parent, { Size = Vector3.new(2.4, 9, 1.2), Position = pos + Vector3.new(0, 4.5, 0), Color = W.Obsidian, Material = Enum.Material.Slate })
	deco(parent, { Size = Vector3.new(1.6, 1.6, 1.3), CFrame = CFrame.new(pos + Vector3.new(0, 9.6, 0)) * CFrame.Angles(0, 0, rad(45)), Color = color, Material = Enum.Material.Neon })
	deco(parent, { Size = Vector3.new(2.5, 0.2, 1.3), Position = pos + Vector3.new(0, 7.6, 0), Color = PAL.Gold, Material = Enum.Material.Foil })
	billboard(stone, text, color, UDim2.fromScale(18, 2.2), 7.5, 300)
end

local function buildEarth(map: Folder): (CFrame, ProximityPrompt, Vector3)
	local earth = Instance.new("Folder")
	earth.Name = "Earth"
	earth.Parent = map
	local rng = Random.new(42)

	part(earth, {
		Name = "Ground",
		Size = Vector3.new(1400, 4, 1400),
		Position = Vector3.new(0, -2, 0),
		Color = W.Snow,
		Material = Enum.Material.Snow,
	})

	-- Platz in der Mitte: dunkler Stein, Goldring, großer Baum
	part(earth, {
		Name = "Plaza",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.6, 90, 90),
		CFrame = CFrame.new(0, 0.3, 0) * CFrame.Angles(0, 0, rad(90)),
		Color = Color3.fromRGB(60, 68, 90),
		Material = Enum.Material.Slate,
	})
	for i = 0, 47 do
		local a = i / 48 * math.pi * 2
		deco(earth, {
			Size = Vector3.new(90 * math.pi / 48 + 0.3, 0.12, 0.7),
			CFrame = CFrame.new(0, 0.62, 0) * CFrame.Angles(0, -a, 0) * CFrame.new(0, 0, -41),
			Color = PAL.Gold,
			Material = Enum.Material.Foil,
			CanCollide = false,
		})
	end
	christmasTree(earth, Vector3.new(0, 0.6, 0))
	for i = 0, 7 do
		local a = i / 8 * math.pi * 2 + 0.2
		lantern(earth, Vector3.new(math.cos(a) * 38, 0.6, math.sin(a) * 38))
	end

	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "HubSpawn"
	spawn.Anchored = true
	spawn.Neutral = true
	spawn.Size = Vector3.new(14, 1, 14)
	spawn.Position = Vector3.new(0, 0.6, 30)
	spawn.Color = Color3.fromRGB(60, 68, 90)
	spawn.Material = Enum.Material.Slate
	spawn.Duration = 0
	spawn.Parent = earth
	-- Spawn-Siegel: Ring in Cyan
	for i = 0, 23 do
		local a = i / 24 * math.pi * 2
		deco(earth, {
			Size = Vector3.new(14 * math.pi / 24 + 0.2, 0.1, 0.35),
			CFrame = CFrame.new(0, 1.12, 30) * CFrame.Angles(0, -a, 0) * CFrame.new(0, 0, -6.2),
			Color = PAL.Cyan,
			Material = Enum.Material.Neon,
			CanCollide = false,
		})
	end

	waystone(earth, Vector3.new(-6, 0, -52), "SCHNEEFELD · STARTRAMPE", PAL.Cyan)
	waystone(earth, Vector3.new(6, 0, 72), "GALERIEN", PAL.GoldBright)

	-- Laternenwege: Platz → Schneefeld und Platz → Galerien
	for z = -60, -100, -20 do
		lantern(earth, Vector3.new(-12, 0, z))
		lantern(earth, Vector3.new(12, 0, z - 10))
	end
	for z = 90, 190, 25 do
		lantern(earth, Vector3.new(-14, 0, z))
		lantern(earth, Vector3.new(14, 0, z + 12))
	end

	-- Schneefeld: leicht bläulicher, frischer Pulverschnee, gerahmt von Eiskristallen
	local fieldMin, fieldMax = Config.SnowfieldMin, Config.SnowfieldMax
	local fieldSize = fieldMax - fieldMin
	part(earth, {
		Name = "Snowfield",
		Size = Vector3.new(fieldSize.X, 0.4, fieldSize.Z),
		Position = (fieldMin + fieldMax) / 2 + Vector3.new(0, 0.2, 0),
		Color = Color3.fromRGB(214, 232, 252),
		Material = Enum.Material.Snow,
	})
	for i = 0, 13 do
		local t = i / 13
		for _, side in { -1, 1 } do
			local x = if side < 0 then fieldMin.X - 6 else fieldMax.X + 6
			crystalCluster(earth, Vector3.new(x, 0, fieldMin.Z + fieldSize.Z * t), rng:NextNumber(5, 10), rng, nil, i % 4 == 0)
		end
	end
	for _ = 1, 26 do
		local side = if rng:NextNumber() < 0.5 then -1 else 1
		local x = side * rng:NextNumber(fieldMax.X + 18, fieldMax.X + 120)
		local z = rng:NextNumber(fieldMin.Z, fieldMax.Z)
		pineTree(earth, Vector3.new(x, 0, z), rng:NextNumber(20, 38), rng)
	end
	for _ = 1, 34 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(520, 660)
		pineTree(earth, Vector3.new(math.cos(a) * r, 0, math.sin(a) * r), rng:NextNumber(28, 56), rng)
	end

	-- Sternenport: dunkler Stahl, Cyan-Leitlinien, Goldkanten und ein Beschleuniger-Bogen aus Lichtringen
	local rampBase = Config.RampPosition
	local rampWidth, rampHeight, rampLength = 26, 32, 70
	wedge(earth, {
		Name = "Ramp",
		Size = Vector3.new(rampWidth, rampHeight, rampLength),
		CFrame = CFrame.new(rampBase.X, rampHeight / 2, rampBase.Z - 15 - rampLength / 2) * CFrame.Angles(0, rad(180), 0),
		Color = Color3.fromRGB(34, 42, 70),
		Material = Enum.Material.DiamondPlate,
	})
	local slope = math.atan2(rampHeight, rampLength)
	local slopeLen = math.sqrt(rampHeight ^ 2 + rampLength ^ 2)
	for _, x in { -rampWidth / 2 + 1.5, -3, 3, rampWidth / 2 - 1.5 } do
		local isEdge = math.abs(x) > 5
		deco(earth, {
			Name = "RampLine",
			Size = Vector3.new(if isEdge then 0.8 else 0.4, 0.25, slopeLen),
			CFrame = CFrame.new(rampBase.X + x, rampHeight / 2 + 0.2, rampBase.Z - 15 - rampLength / 2) * CFrame.Angles(slope, 0, 0),
			Color = if isEdge then PAL.Gold else PAL.Cyan,
			Material = if isEdge then Enum.Material.Foil else Enum.Material.Neon,
			CanCollide = false,
		})
	end
	local rampTop = Vector3.new(rampBase.X, rampHeight + 4, rampBase.Z - 15 - rampLength)
	-- Beschleuniger-Ringe entlang der Flugbahn (werden vom Client sanft pulsierend animiert)
	local rings = Instance.new("Folder")
	rings.Name = "LaunchRings"
	rings.Parent = earth
	for k = 0, 3 do
		local center = rampTop + Vector3.new(0, 10 + k * 14, -12 - k * 16)
		local radius = 16 - k * 1.5
		for i = 0, 23 do
			local a = i / 24 * math.pi * 2
			deco(rings, {
				Name = "Ring" .. k,
				Size = Vector3.new(radius * math.pi / 12 + 0.3, 1, 1),
				CFrame = CFrame.new(center) * CFrame.Angles(rad(35), 0, 0) * CFrame.Angles(0, 0, a) * CFrame.new(0, radius, 0),
				Color = if k % 2 == 0 then PAL.Cyan else PAL.Ice,
				Material = Enum.Material.Neon,
				Transparency = 0.25,
				CanCollide = false,
			})
		end
	end
	for _, s in { -1, 1 } do
		-- Pylone am Fuß der Rampe
		part(earth, { Size = Vector3.new(3, 22, 3), Position = rampBase + Vector3.new(s * 17, 11, -6), Color = PAL.Night, Material = Enum.Material.Metal })
		local tip = deco(earth, { Size = Vector3.new(2, 2, 2), CFrame = CFrame.new(rampBase + Vector3.new(s * 17, 23, -6)) * CFrame.Angles(0, rad(45), rad(45)), Color = PAL.Cyan, Material = Enum.Material.Neon })
		light(tip, PAL.Cyan, 30, 1.6)
	end

	-- Startsiegel: Kreis aus Licht statt Neon-Matte
	local pad = part(earth, {
		Name = "LaunchPad",
		Size = Vector3.new(26, 1, 14),
		Position = rampBase + Vector3.new(0, 0.5, 0),
		Color = Color3.fromRGB(34, 42, 70),
		Material = Enum.Material.Metal,
	})
	for i = 0, 31 do
		local a = i / 32 * math.pi * 2
		deco(earth, {
			Size = Vector3.new(12 * math.pi / 16 + 0.2, 0.15, 0.5),
			CFrame = CFrame.new(rampBase + Vector3.new(0, 1.05, 0)) * CFrame.Angles(0, -a, 0) * CFrame.new(0, 0, -6),
			Color = PAL.Cyan,
			Material = Enum.Material.Neon,
			CanCollide = false,
		})
	end
	billboard(pad, "STERNENPORT", PAL.Ice, UDim2.fromScale(24, 3), 14, 600)
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Schneeball starten"
	prompt.ObjectText = "Sternenport"
	prompt.HoldDuration = 0.3
	prompt.MaxActivationDistance = 16
	prompt.RequiresLineOfSight = false
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.Parent = pad

	-- Polarlicht über dem Sternenport und ein zweites, fernes Band hinter den Galerien
	aurora(earth, Vector3.new(0, 520, -1150), 1700, 340, 36, 1, "Aurora")
	aurora(earth, Vector3.new(200, 460, 1050), 1300, 260, 26, 4, "Aurora2")

	return spawn.CFrame + Vector3.new(0, 3, 0), prompt, rampTop
end

local function buildPlots(map: Folder): { CFrame }
	local folder = Instance.new("Folder")
	folder.Name = "Plots"
	folder.Parent = map
	local origins = {}
	local xs = { -330, -198, -66, 66, 198, 330 }
	local zs = { 220, 345 }
	for _, z in zs do
		for _, x in xs do
			local origin = CFrame.new(x, 0, z)
			table.insert(origins, origin)
			part(folder, {
				Name = "PlotFloor" .. #origins,
				Size = Vector3.new(Config.PlotSize, 1, Config.PlotSize),
				CFrame = origin * CFrame.new(0, 0.5, 0),
				Color = W.Obsidian,
				Material = Enum.Material.Slate,
			})
		end
	end
	return origins
end

----------------------------------------------------------------------
-- Planeten-Themen
----------------------------------------------------------------------
local function scatter(c: Vector3, r: number, rng: Random, minD: number?): Vector3
	-- zufälliger Punkt auf der Spielfläche, aber nicht auf Landeplatz (vorne) oder Arena (hinten)
	for _ = 1, 12 do
		local a = rng:NextNumber(0, math.pi * 2)
		local d = rng:NextNumber(minD or 25, r - 14)
		local p = c + Vector3.new(math.cos(a) * d, 0, math.sin(a) * d)
		local nearLanding = (p - (c + Vector3.new(0, 0, r * 0.55))).Magnitude < 26
		local nearPortal = (p - (c + Vector3.new(0, 0, r * 0.8))).Magnitude < 16
		local nearArena = (p - (c + Vector3.new(0, 0, -r * 0.45))).Magnitude < 42
		if not nearLanding and not nearArena and not nearPortal then
			return p
		end
	end
	return c + Vector3.new(r * 0.6, 0, 0)
end

local PLANET_THEMES: { (Folder, Vector3, number, Random, any) -> () } = {
	-- 1 · Frostmond: magische, gefrorene Stille. Eisnadeln, gefrorene Bögen, schwebende Splitter.
	function(folder, c, r, rng, def)
		for i = 1, 14 do
			crystalCluster(folder, scatter(c, r, rng), rng:NextNumber(8, 20), rng, nil, i % 3 == 0)
		end
		-- riesige Eisnadeln am Horizont des Mondes
		for i = 0, 9 do
			local a = i / 10 * math.pi * 2 + rng:NextNumber(-0.15, 0.15)
			local p = c + Vector3.new(math.cos(a) * (r - 10), 0, math.sin(a) * (r - 10))
			if (p - (c + Vector3.new(0, 0, r * 0.8))).Magnitude > 30 then
				local h = rng:NextNumber(30, 55)
				deco(folder, { Size = Vector3.new(5, h, 5), CFrame = CFrame.new(p + Vector3.new(0, h * 0.45, 0)) * CFrame.Angles(rad(rng:NextNumber(-12, 12)), rad(45), rad(rng:NextNumber(-12, 12))), Color = W.IceCrystal, Material = Enum.Material.Glass, Transparency = 0.3, Reflectance = 0.2 })
			end
		end
		-- gefrorene Bögen
		for _ = 1, 3 do
			local p = scatter(c, r, rng, 40)
			local yaw = rng:NextNumber(0, math.pi)
			for k = 0, 8 do
				local t = k / 8 * math.pi
				deco(folder, { Size = Vector3.new(2.6, 4.2, 2.6), CFrame = CFrame.new(p) * CFrame.Angles(0, yaw, 0) * CFrame.new(math.cos(t) * 10, math.sin(t) * 12, 0) * CFrame.Angles(0, 0, t), Color = Color3.fromRGB(190, 235, 255), Material = Enum.Material.Ice, Transparency = 0.15 })
			end
		end
		-- schwebende Splitter (Client lässt sie langsam kreisen)
		local floaters = Instance.new("Folder")
		floaters.Name = "Floaters"
		floaters.Parent = folder
		for _ = 1, 18 do
			local p = scatter(c, r, rng) + Vector3.new(0, rng:NextNumber(14, 34), 0)
			deco(floaters, { Size = Vector3.new(1.2, rng:NextNumber(3, 6), 1.2), CFrame = CFrame.new(p) * CFrame.Angles(rng:NextNumber(0, 3), rng:NextNumber(0, 3), 0), Color = PAL.Cyan, Material = Enum.Material.Neon, Transparency = 0.2, CanCollide = false })
		end
	end,
	-- 2 · Lebkuchen-Planet: verführerisch und falsch. Zuckerstangen, Gummidrops, Schokoladentümpel, Zuckerwatte.
	function(folder, c, r, rng, def)
		for _ = 1, 10 do
			local p = scatter(c, r, rng)
			local h = rng:NextNumber(10, 18)
			local segs = math.floor(h / 2)
			for k = 0, segs - 1 do
				deco(folder, { Shape = Enum.PartType.Cylinder, Size = Vector3.new(2, 1.6, 1.6), CFrame = CFrame.new(p + Vector3.new(0, 1 + k * 2, 0)) * CFrame.Angles(0, 0, rad(90)), Color = if k % 2 == 0 then PAL.Red else PAL.Ice, Material = Enum.Material.SmoothPlastic })
			end
			for k = 0, 4 do
				local t = k / 4 * math.pi
				deco(folder, { Size = Vector3.new(1.6, 2.2, 1.6), CFrame = CFrame.new(p + Vector3.new(0, segs * 2, 0)) * CFrame.new(0, math.sin(t) * 2.4, -2.4 + math.cos(t) * 2.4) * CFrame.Angles(t, 0, 0), Color = if k % 2 == 0 then PAL.Red else PAL.Ice })
			end
		end
		local gum = { Color3.fromRGB(255, 120, 170), Color3.fromRGB(140, 230, 190), Color3.fromRGB(255, 200, 120), Color3.fromRGB(190, 150, 255) }
		for i = 1, 16 do
			local p = scatter(c, r, rng)
			local s = rng:NextNumber(4, 9)
			local drop = deco(folder, { Shape = Enum.PartType.Ball, Size = Vector3.new(s, s, s), Position = p + Vector3.new(0, s * 0.25, 0), Color = gum[i % #gum + 1], Material = Enum.Material.Glass, Transparency = 0.15 })
			if i % 4 == 0 then
				light(drop, drop.Color, 14, 0.8)
			end
		end
		for _ = 1, 5 do
			local p = scatter(c, r, rng)
			local s = rng:NextNumber(14, 24)
			deco(folder, { Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.3, s, s * 0.7), CFrame = CFrame.new(p + Vector3.new(0, 0.2, 0)) * CFrame.Angles(0, 0, rad(90)), Color = Color3.fromRGB(70, 36, 22), Material = Enum.Material.Glass, Reflectance = 0.25, CanCollide = false })
		end
		for _ = 1, 8 do
			local p = scatter(c, r, rng)
			local h = rng:NextNumber(10, 16)
			deco(folder, { Size = Vector3.new(0.8, h, 0.8), Position = p + Vector3.new(0, h / 2, 0), Color = Color3.fromRGB(120, 70, 40), Material = Enum.Material.Wood })
			for k = 1, 4 do
				local s = rng:NextNumber(4, 7)
				deco(folder, { Shape = Enum.PartType.Ball, Size = Vector3.new(s, s, s), Position = p + Vector3.new(rng:NextNumber(-2, 2), h + rng:NextNumber(-1, 3), rng:NextNumber(-2, 2)), Color = Color3.fromRGB(255, 170, 210), Material = Enum.Material.Fabric, CanCollide = false })
			end
		end
	end,
	-- 3 · Krampus-Planet: düstere Vulkanwelt. Basaltzacken, Lavatümpel, brennende Glocken, Rauch.
	function(folder, c, r, rng, def)
		for _ = 1, 16 do
			local p = scatter(c, r, rng)
			local h = rng:NextNumber(8, 22)
			wedge(folder, { Size = Vector3.new(rng:NextNumber(3, 6), h, rng:NextNumber(4, 8)), CFrame = CFrame.new(p + Vector3.new(0, h / 2 - 1, 0)) * CFrame.Angles(0, rng:NextNumber(0, 6.28), rad(rng:NextNumber(-10, 10))), Color = Color3.fromRGB(34, 26, 28), Material = Enum.Material.Basalt })
		end
		for i = 1, 6 do
			local p = scatter(c, r, rng)
			local s = rng:NextNumber(10, 18)
			local lava = deco(folder, { Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.4, s, s), CFrame = CFrame.new(p + Vector3.new(0, 0.25, 0)) * CFrame.Angles(0, 0, rad(90)), Color = Color3.fromRGB(255, 96, 24), Material = Enum.Material.Neon, CanCollide = false })
			light(lava, Color3.fromRGB(255, 110, 40), s * 1.4, 1.8)
			local smoke = Instance.new("Smoke")
			smoke.Color = Color3.fromRGB(40, 30, 30)
			smoke.Opacity = 0.18
			smoke.RiseVelocity = 4
			smoke.Size = 6
			smoke.Parent = lava
			if i % 2 == 0 then
				deco(folder, { Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.5, s + 3, s + 3), CFrame = CFrame.new(p + Vector3.new(0, 0.2, 0)) * CFrame.Angles(0, 0, rad(90)), Color = Color3.fromRGB(30, 22, 22), Material = Enum.Material.CrackedLava, CanCollide = false })
			end
		end
		for _ = 1, 5 do
			local p = scatter(c, r, rng)
			deco(folder, { Size = Vector3.new(1, 14, 1), Position = p + Vector3.new(0, 7, 0), Color = PAL.Night, Material = Enum.Material.Metal })
			deco(folder, { Size = Vector3.new(8, 1, 1), Position = p + Vector3.new(0, 14, 0), Color = PAL.Night, Material = Enum.Material.Metal })
			local bell = deco(folder, { Shape = Enum.PartType.Cylinder, Size = Vector3.new(4, 4, 4), CFrame = CFrame.new(p + Vector3.new(0, 11.4, 0)) * CFrame.Angles(0, 0, rad(90)), Color = PAL.Gold, Material = Enum.Material.Foil })
			local fire = Instance.new("Fire")
			fire.Size = 5
			fire.Heat = 9
			fire.Color = Color3.fromRGB(255, 90, 30)
			fire.SecondaryColor = Color3.fromRGB(255, 200, 90)
			fire.Parent = bell
		end
	end,
	-- 4 · Schwarzer Nordpol: gigantische, unheimliche Endgame-Welt. Obsidian-Dornen, Leere-Risse, versunkene Riesenkugeln.
	function(folder, c, r, rng, def)
		for i = 0, 11 do
			local a = i / 12 * math.pi * 2 + rng:NextNumber(-0.1, 0.1)
			local p = c + Vector3.new(math.cos(a) * (r - 12), 0, math.sin(a) * (r - 12))
			if (p - (c + Vector3.new(0, 0, r * 0.8))).Magnitude > 34 then
				local h = rng:NextNumber(45, 80)
				deco(folder, { Size = Vector3.new(7, h, 7), CFrame = CFrame.new(p + Vector3.new(0, h * 0.42, 0)) * CFrame.Angles(rad(rng:NextNumber(-14, 14)), rad(45), rad(rng:NextNumber(-14, 14))), Color = Color3.fromRGB(14, 10, 22), Material = Enum.Material.Glass, Reflectance = 0.3 })
			end
		end
		for _ = 1, 10 do
			local p = scatter(c, r, rng)
			local h = rng:NextNumber(10, 22)
			deco(folder, { Size = Vector3.new(4, h, 4), CFrame = CFrame.new(p + Vector3.new(0, h * 0.4, 0)) * CFrame.Angles(rad(rng:NextNumber(-20, 20)), rad(45), rad(rng:NextNumber(-20, 20))), Color = Color3.fromRGB(20, 14, 30), Material = Enum.Material.Basalt })
		end
		-- Leere-Risse: schmale, schwebende Lichtspalten
		for _ = 1, 7 do
			local p = scatter(c, r, rng) + Vector3.new(0, rng:NextNumber(6, 14), 0)
			local rift = deco(folder, { Size = Vector3.new(0.4, rng:NextNumber(8, 16), 2.4), CFrame = CFrame.new(p) * CFrame.Angles(0, rng:NextNumber(0, 6.28), rad(rng:NextNumber(-15, 15))), Color = PAL.Nebula, Material = Enum.Material.Neon, CanCollide = false })
			light(rift, PAL.Nebula, 22, 1.6)
		end
		-- halb versunkene, zerbrochene Riesen-Christbaumkugeln
		for i = 1, 4 do
			local p = scatter(c, r, rng, 40)
			local s = rng:NextNumber(14, 22)
			deco(folder, { Shape = Enum.PartType.Ball, Size = Vector3.new(s, s, s), Position = p + Vector3.new(0, s * 0.15, 0), Color = if i % 2 == 0 then Color3.fromRGB(70, 20, 40) else Color3.fromRGB(40, 24, 80), Material = Enum.Material.Foil })
			deco(folder, { Shape = Enum.PartType.Cylinder, Size = Vector3.new(2, s * 0.25, s * 0.25), CFrame = CFrame.new(p + Vector3.new(0, s * 0.68, 0)) * CFrame.Angles(0, 0, rad(90)), Color = PAL.Gold, Material = Enum.Material.Foil })
		end
	end,
}


local function buildPlanet(map: Folder, index: number, def: Config.PlanetDef): PlanetInfo
	local folder = Instance.new("Folder")
	folder.Name = "Planet_" .. index
	folder.Parent = map
	local rng = Random.new(index * 1000)
	local c = def.position
	local r = def.radius

	part(folder, {
		Name = "Surface",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(14, r * 2, r * 2),
		CFrame = CFrame.new(c - Vector3.new(0, 7, 0)) * CFrame.Angles(0, 0, rad(90)),
		Color = def.groundColor,
		Material = def.groundMaterial,
	})
	-- Planetenkörper aus Gelände: Kugel, oben flach abgeschnitten (dort liegt die Spielfläche)
	local terrain = workspace.Terrain
	terrain:SetMaterialColor(def.terrain, def.terrainColor)
	local sphereRadius = r / 0.866
	local sphereCenter = c - Vector3.new(0, sphereRadius * 0.5 + 1, 0)
	terrain:FillBall(sphereCenter, sphereRadius, def.terrain)
	terrain:FillBlock(CFrame.new(c + Vector3.new(0, sphereRadius / 2 - 1, 0)), Vector3.new(sphereRadius * 2.4, sphereRadius, sphereRadius * 2.4), Enum.Material.Air)

	-- Ring wie bei Saturn (aus Segmenten, damit er wirklich ein Ring ist)
	local ringRadius = sphereRadius * 1.55
	local segments = 48
	local ringTilt = CFrame.new(sphereCenter) * CFrame.Angles(rad(18), rad(index * 40), 0)
	for i = 0, segments - 1 do
		local a = i / segments * math.pi * 2
		local seg = part(folder, {
			Name = "Ring",
			Size = Vector3.new(ringRadius * 2 * math.pi / segments + 1, 1.5, sphereRadius * 0.35),
			CFrame = ringTilt * CFrame.Angles(0, -a, 0) * CFrame.new(0, 0, -ringRadius),
			Color = def.accentColor,
			Material = Enum.Material.Neon,
			Transparency = 0.62,
			CanCollide = false,
			CanQuery = false,
			CanTouch = false,
		})
		seg.CastShadow = false
	end

	-- Rand: Laternen in der Lichtfarbe des Planeten
	for i = 0, 11 do
		local ang = i / 12 * math.pi * 2
		lantern(folder, c + Vector3.new(math.cos(ang) * (r - 5), 0, math.sin(ang) * (r - 5)), def.accentColor, 10)
	end

	-- Eigenes visuelles Thema je Planet
	local theme = PLANET_THEMES[index]
	if theme then
		theme(folder, c, r, rng, def)
	end

	-- Landeplatz + Portal nach Hause
	local landingPos = c + Vector3.new(0, 0, r * 0.55)
	part(folder, {
		Name = "LandingPad",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.4, 22, 22),
		CFrame = CFrame.new(landingPos + Vector3.new(0, 0.2, 0)) * CFrame.Angles(0, 0, rad(90)),
		Color = def.accentColor,
		Material = Enum.Material.Neon,
		Transparency = 0.3,
		CanCollide = false,
	})
	local portalPos = c + Vector3.new(0, 0, r * 0.8)
	for _, s in { -1, 1 } do
		part(folder, {
			Size = Vector3.new(2, 14, 2),
			Position = portalPos + Vector3.new(s * 6, 7, 0),
			Color = W.Obsidian,
			Material = Enum.Material.Slate,
		})
	end
	part(folder, {
		Size = Vector3.new(14, 2, 2),
		Position = portalPos + Vector3.new(0, 14, 0),
		Color = W.Obsidian,
		Material = Enum.Material.Slate,
	})
	local portal = part(folder, {
		Name = "HomePortal",
		Size = Vector3.new(10, 12, 0.6),
		Position = portalPos + Vector3.new(0, 7, 0),
		Color = PAL.Cyan,
		Material = Enum.Material.Neon,
		Transparency = 0.35,
		CanCollide = false,
	})
	billboard(portal, "HEIMKEHR", PAL.Ice, UDim2.fromScale(12, 2), 9, 250)
	local portalPrompt = Instance.new("ProximityPrompt")
	portalPrompt.ActionText = "Zurück zur Basis"
	portalPrompt.ObjectText = "Portal"
	portalPrompt.HoldDuration = 0.5
	portalPrompt.MaxActivationDistance = 12
	portalPrompt.RequiresLineOfSight = false
	portalPrompt.Parent = portal

	-- Boss-Arena: leuchtender Ring mit Säulen, gegenüber vom Landeplatz
	local arena = c + Vector3.new(0, 0, -r * 0.45)
	local arenaRadius = 34
	part(folder, {
		Name = "ArenaFloor",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.3, arenaRadius * 2, arenaRadius * 2),
		CFrame = CFrame.new(arena + Vector3.new(0, 0.15, 0)) * CFrame.Angles(0, 0, rad(90)),
		Color = def.planetColor:Lerp(Color3.new(0, 0, 0), 0.4),
		Material = Enum.Material.Slate,
		CanCollide = false,
	})
	for i = 0, 7 do
		local a = i / 8 * math.pi * 2
		local p = arena + Vector3.new(math.cos(a) * arenaRadius, 0, math.sin(a) * arenaRadius)
		part(folder, {
			Size = Vector3.new(3, 16, 3),
			Position = p + Vector3.new(0, 8, 0),
			Color = Color3.fromRGB(35, 30, 40),
			Material = Enum.Material.Basalt,
		})
		local flame = part(folder, {
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(3, 3, 3),
			Position = p + Vector3.new(0, 17.5, 0),
			Color = def.accentColor,
			Material = Enum.Material.Neon,
			CanCollide = false,
		})
		local fire = Instance.new("Fire")
		fire.Color = def.accentColor
		fire.SecondaryColor = Color3.new(1, 1, 1)
		fire.Size = 5
		fire.Parent = flame
	end
	for i = 0, 31 do
		local a = i / 32 * math.pi * 2
		local seg = part(folder, {
			Size = Vector3.new(arenaRadius * 2 * math.pi / 32 + 0.4, 0.3, 1.2),
			CFrame = CFrame.new(arena + Vector3.new(0, 0.35, 0)) * CFrame.Angles(0, -a, 0) * CFrame.new(0, 0, -arenaRadius),
			Color = def.accentColor,
			Material = Enum.Material.Neon,
			CanCollide = false,
		})
		seg.CastShadow = false
	end
	billboard(part(folder, { Size = Vector3.new(1, 1, 1), Position = arena + Vector3.new(0, 24, 0), Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false }), "ARENA", def.accentColor, UDim2.fromScale(18, 3), 0, 400)

	-- Versteckter Schatz: hinter einem Felsen am Rand, seitlich vom Landeplatz
	local tAngle = rng:NextNumber(0.3, 1.2) * (if index % 2 == 0 then 1 else -1)
	local treasure = c + Vector3.new(math.sin(tAngle) * (r - 14), 0, math.cos(tAngle) * (r - 14) - r * 0.2)
	for k = 0, 2 do
		part(folder, {
			Size = Vector3.new(7 - k, 6 - k, 4),
			CFrame = CFrame.new(treasure + Vector3.new((k - 1) * 4, 3 - k * 0.5, -4)) * CFrame.Angles(0, rng:NextNumber(0, 1), 0),
			Color = def.planetColor:Lerp(Color3.new(0, 0, 0), 0.3),
			Material = Enum.Material.Rock,
		})
	end

	-- Großer Name über dem Planeten
	local nameAnchor = part(folder, {
		Size = Vector3.new(1, 1, 1),
		Position = c + Vector3.new(0, 45, 0),
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
	})
	billboard(nameAnchor, def.name, def.accentColor, UDim2.fromScale(80, 14), 0, 3000, true)

	return {
		index = index,
		def = def,
		folder = folder,
		center = c,
		radius = r,
		landing = CFrame.new(landingPos + Vector3.new(0, 4, 0)) * CFrame.Angles(0, 0, 0),
		portalPrompt = portalPrompt,
		arena = arena,
		treasure = treasure,
	}
end

function WorldBuilder.Build(): World
	setupLighting()
	local map = Instance.new("Folder")
	map.Name = "Map"
	map.Parent = workspace

	local hubSpawn, rampPrompt, rampTop = buildEarth(map)
	buildEarthTerrain(Random.new(99))
	local plotOrigins = buildPlots(map)
	local planets = {}
	for i, def in Config.Planets do
		planets[i] = buildPlanet(map, i, def)
	end

	return {
		planets = planets,
		rampPrompt = rampPrompt,
		rampTop = rampTop,
		plotOrigins = plotOrigins,
		hubSpawn = hubSpawn,
		map = map,
	}
end

return WorldBuilder
