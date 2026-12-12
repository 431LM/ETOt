-- WorldBuilder: erzeugt die komplette Map per Skript (Erde, Schneefeld, Rampe, Grundstücke, Planeten).
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local WorldBuilder = {}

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

local function wedge(parent: Instance, props: { [string]: any }): WedgePart
	local p = Instance.new("WedgePart")
	p.Anchored = true
	for k, v in props do
		(p :: any)[k] = v
	end
	p.Parent = parent
	return p
end

local function billboard(adornee: BasePart, text: string, color: Color3, size: UDim2, offsetY: number, maxDistance: number?): TextLabel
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
	label.Font = Enum.Font.FredokaOne
	label.TextStrokeTransparency = 0.2
	label.Parent = gui
	return label
end

WorldBuilder.Billboard = billboard

local function setupLighting()
	Lighting.ClockTime = 14
	Lighting.Brightness = 2.2
	Lighting.Ambient = Color3.fromRGB(110, 120, 140)
	Lighting.OutdoorAmbient = Color3.fromRGB(150, 160, 180)
	Lighting.GlobalShadows = true
	local sky = Instance.new("Sky")
	sky.StarCount = 5000
	sky.CelestialBodiesShown = true
	sky.Parent = Lighting
	local bloom = Instance.new("BloomEffect")
	bloom.Intensity = 0.6
	bloom.Size = 30
	bloom.Threshold = 1.6
	bloom.Parent = Lighting
	local cc = Instance.new("ColorCorrectionEffect")
	cc.Saturation = 0.15
	cc.Contrast = 0.05
	cc.Parent = Lighting
	Lighting.EnvironmentDiffuseScale = 0.6
	Lighting.EnvironmentSpecularScale = 0.6
	local atmosphere = Instance.new("Atmosphere")
	atmosphere.Density = 0.18
	atmosphere.Offset = 0.3
	atmosphere.Color = Color3.fromRGB(205, 225, 255)
	atmosphere.Decay = Color3.fromRGB(110, 140, 190)
	atmosphere.Glare = 0.2
	atmosphere.Haze = 1.2
	atmosphere.Parent = Lighting
	local sunRays = Instance.new("SunRaysEffect")
	sunRays.Intensity = 0.04
	sunRays.Spread = 0.6
	sunRays.Parent = Lighting
end

-- Echtes Gelände: Schneehügel, Berge mit Schneegipfeln, zugefrorener See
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

local function pineTree(parent: Instance, pos: Vector3, height: number, rng: Random)
	part(parent, {
		Size = Vector3.new(height * 0.08, height * 0.25, height * 0.08),
		Position = pos + Vector3.new(0, height * 0.125, 0),
		Color = Color3.fromRGB(95, 60, 35),
		Material = Enum.Material.Wood,
	})
	for i = 0, 3 do
		local w = height * (0.5 - i * 0.1)
		local y = height * (0.3 + i * 0.17)
		part(parent, {
			Size = Vector3.new(w, height * 0.18, w),
			Position = pos + Vector3.new(0, y, 0),
			Orientation = Vector3.new(0, rng:NextNumber(0, 90), 0),
			Color = Color3.fromRGB(30, 110 + i * 8, 55),
			Material = Enum.Material.Grass,
		})
		part(parent, {
			Size = Vector3.new(w * 0.9, height * 0.04, w * 0.9),
			Position = pos + Vector3.new(0, y + height * 0.09, 0),
			Orientation = Vector3.new(0, rng:NextNumber(0, 90), 0),
			Color = Color3.fromRGB(245, 248, 255),
			Material = Enum.Material.Snow,
		})
	end
end

local function christmasTree(parent: Instance, pos: Vector3)
	local rng = Random.new(7)
	pineTree(parent, pos, 34, rng)
	local colors = { Color3.fromRGB(255, 60, 60), Color3.fromRGB(255, 210, 40), Color3.fromRGB(60, 160, 255), Color3.fromRGB(80, 255, 120) }
	for i = 1, 40 do
		local h = rng:NextNumber(10, 30)
		local r = (34 - h) * 0.27 + 0.5
		local a = rng:NextNumber(0, math.pi * 2)
		local ball = part(parent, {
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(1.1, 1.1, 1.1),
			Position = pos + Vector3.new(math.cos(a) * r, h, math.sin(a) * r),
			Color = colors[(i % #colors) + 1],
			Material = Enum.Material.Neon,
			CanCollide = false,
		})
		ball.Name = "Light"
	end
	local star = part(parent, {
		Size = Vector3.new(3, 3, 0.6),
		Position = pos + Vector3.new(0, 36, 0),
		Orientation = Vector3.new(0, 0, 45),
		Color = Color3.fromRGB(255, 220, 60),
		Material = Enum.Material.Neon,
	})
	local light = Instance.new("PointLight")
	light.Range = 30
	light.Color = Color3.fromRGB(255, 220, 120)
	light.Parent = star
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
		Color = Color3.fromRGB(240, 245, 252),
		Material = Enum.Material.Snow,
	})

	-- Platz in der Mitte mit Weihnachtsbaum
	part(earth, {
		Name = "Plaza",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.6, 90, 90),
		CFrame = CFrame.new(0, 0.3, 0) * CFrame.Angles(0, 0, rad(90)),
		Color = Color3.fromRGB(150, 160, 175),
		Material = Enum.Material.Cobblestone,
	})
	christmasTree(earth, Vector3.new(0, 0.6, 0))

	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "HubSpawn"
	spawn.Anchored = true
	spawn.Neutral = true
	spawn.Size = Vector3.new(14, 1, 14)
	spawn.Position = Vector3.new(0, 0.6, 30)
	spawn.Color = Color3.fromRGB(220, 40, 50)
	spawn.Material = Enum.Material.SmoothPlastic
	spawn.Duration = 0
	spawn.Parent = earth

	-- Wegweiser
	local signPost = part(earth, {
		Size = Vector3.new(1, 10, 1),
		Position = Vector3.new(0, 5, -50),
		Color = Color3.fromRGB(110, 70, 40),
		Material = Enum.Material.Wood,
	})
	billboard(signPost, "❄️ SCHNEEFELD & STARTRAMPE ↓", Color3.fromRGB(140, 220, 255), UDim2.fromScale(20, 3), 7, 300)
	local signPost2 = part(earth, {
		Size = Vector3.new(1, 10, 1),
		Position = Vector3.new(0, 5, 70),
		Color = Color3.fromRGB(110, 70, 40),
		Material = Enum.Material.Wood,
	})
	billboard(signPost2, "🏰 BASEN ↓", Color3.fromRGB(255, 220, 90), UDim2.fromScale(12, 3), 7, 300)

	-- Schneefeld
	local fieldMin, fieldMax = Config.SnowfieldMin, Config.SnowfieldMax
	local fieldSize = fieldMax - fieldMin
	part(earth, {
		Name = "Snowfield",
		Size = Vector3.new(fieldSize.X, 0.4, fieldSize.Z),
		Position = (fieldMin + fieldMax) / 2 + Vector3.new(0, 0.2, 0),
		Color = Color3.fromRGB(225, 238, 255),
		Material = Enum.Material.Snow,
	})
	for _ = 1, 26 do
		local side = if rng:NextNumber() < 0.5 then -1 else 1
		local x = side * rng:NextNumber(fieldMax.X + 10, fieldMax.X + 120)
		local z = rng:NextNumber(fieldMin.Z, fieldMax.Z)
		pineTree(earth, Vector3.new(x, 0, z), rng:NextNumber(18, 34), rng)
	end
	for _ = 1, 30 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(520, 660)
		pineTree(earth, Vector3.new(math.cos(a) * r, 0, math.sin(a) * r), rng:NextNumber(25, 50), rng)
	end

	-- Startrampe (rot-weiß gestreift, steigt Richtung -Z an)
	local rampBase = Config.RampPosition
	local stripes = 6
	local rampWidth, rampHeight, rampLength = 26, 32, 70
	for i = 0, stripes - 1 do
		local w = rampWidth / stripes
		wedge(earth, {
			Name = "Ramp",
			Size = Vector3.new(w, rampHeight, rampLength),
			CFrame = CFrame.new(rampBase.X - rampWidth / 2 + (i + 0.5) * w, rampHeight / 2, rampBase.Z - 15 - rampLength / 2)
				* CFrame.Angles(0, rad(180), 0),
			Color = if i % 2 == 0 then Color3.fromRGB(220, 30, 40) else Color3.fromRGB(250, 250, 250),
			Material = Enum.Material.SmoothPlastic,
		})
	end
	local rampTop = Vector3.new(rampBase.X, rampHeight + 4, rampBase.Z - 15 - rampLength)

	local pad = part(earth, {
		Name = "LaunchPad",
		Size = Vector3.new(26, 1, 14),
		Position = rampBase + Vector3.new(0, 0.5, 0),
		Color = Color3.fromRGB(60, 200, 255),
		Material = Enum.Material.Neon,
	})
	billboard(pad, "🚀 STARTRAMPE\nSchnee sammeln, dann hier starten!", Color3.fromRGB(255, 255, 255), UDim2.fromScale(26, 6.5), 12, 600)
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Schneeball starten!"
	prompt.ObjectText = "Startrampe"
	prompt.HoldDuration = 0.3
	prompt.MaxActivationDistance = 16
	prompt.RequiresLineOfSight = false
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.Parent = pad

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
				Color = Color3.fromRGB(190, 205, 225),
				Material = Enum.Material.Concrete,
			})
		end
	end
	return origins
end

local DECOR_COLORS = {
	Color3.fromRGB(120, 200, 255),
	Color3.fromRGB(255, 120, 200),
	Color3.fromRGB(255, 90, 30),
	Color3.fromRGB(170, 60, 255),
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
			Transparency = 0.45,
			CanCollide = false,
			CanQuery = false,
			CanTouch = false,
		})
		seg.CastShadow = false
	end

	-- Laternen am Rand
	for i = 0, 15 do
		local a = i / 16 * math.pi * 2
		local p = c + Vector3.new(math.cos(a) * (r - 4), 0, math.sin(a) * (r - 4))
		part(folder, {
			Size = Vector3.new(1, 9, 1),
			Position = p + Vector3.new(0, 4.5, 0),
			Color = Color3.fromRGB(30, 30, 35),
			Material = Enum.Material.Metal,
		})
		local lamp = part(folder, {
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(2.2, 2.2, 2.2),
			Position = p + Vector3.new(0, 9.6, 0),
			Color = def.accentColor,
			Material = Enum.Material.Neon,
			CanCollide = false,
		})
		local light = Instance.new("PointLight")
		light.Color = def.accentColor
		light.Range = 22
		light.Brightness = 1.5
		light.Parent = lamp
	end

	-- Deko je Planet
	local accent = DECOR_COLORS[index]
	for _ = 1, 22 do
		local a = rng:NextNumber(0, math.pi * 2)
		local d = rng:NextNumber(25, r - 15)
		local p = c + Vector3.new(math.cos(a) * d, 0, math.sin(a) * d)
		local kind = rng:NextInteger(1, 3)
		if kind == 1 then
			local s = rng:NextNumber(3, 9)
			part(folder, {
				Size = Vector3.new(s, s * 0.7, s * 1.2),
				CFrame = CFrame.new(p + Vector3.new(0, s * 0.25, 0)) * CFrame.Angles(rng:NextNumber(-0.4, 0.4), rng:NextNumber(0, 6), rng:NextNumber(-0.4, 0.4)),
				Color = def.planetColor:Lerp(Color3.new(0, 0, 0), 0.25),
				Material = Enum.Material.Rock,
			})
		elseif kind == 2 then
			local h = rng:NextNumber(5, 14)
			local crystal = part(folder, {
				Size = Vector3.new(1.6, h, 1.6),
				CFrame = CFrame.new(p + Vector3.new(0, h / 2 - 1, 0)) * CFrame.Angles(rng:NextNumber(-0.3, 0.3), rng:NextNumber(0, 6), rng:NextNumber(-0.3, 0.3)),
				Color = accent,
				Material = Enum.Material.Neon,
				Transparency = 0.15,
			})
			crystal.CastShadow = false
		else
			-- toter Baum / Zuckerstange je nach Planet
			if index == 2 then
				for k = 0, 5 do
					part(folder, {
						Size = Vector3.new(1.4, 2, 1.4),
						Position = p + Vector3.new(0, 1 + k * 2, 0),
						Color = if k % 2 == 0 then Color3.fromRGB(230, 30, 40) else Color3.fromRGB(250, 250, 250),
					})
				end
				part(folder, {
					Size = Vector3.new(1.4, 1.4, 4),
					Position = p + Vector3.new(0, 12.5, -1.3),
					Color = Color3.fromRGB(230, 30, 40),
				})
			else
				local h = rng:NextNumber(10, 18)
				part(folder, {
					Size = Vector3.new(1.2, h, 1.2),
					Position = p + Vector3.new(0, h / 2, 0),
					Color = Color3.fromRGB(45, 35, 30),
					Material = Enum.Material.Wood,
				})
				for b = 1, 3 do
					part(folder, {
						Size = Vector3.new(0.5, h * 0.35, 0.5),
						CFrame = CFrame.new(p + Vector3.new(0, h * (0.45 + b * 0.13), 0)) * CFrame.Angles(0, b * 2.1, rad(50)) * CFrame.new(0, h * 0.15, 0),
						Color = Color3.fromRGB(45, 35, 30),
						Material = Enum.Material.Wood,
					})
				end
			end
		end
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
			Color = Color3.fromRGB(40, 40, 50),
			Material = Enum.Material.Metal,
		})
	end
	part(folder, {
		Size = Vector3.new(14, 2, 2),
		Position = portalPos + Vector3.new(0, 14, 0),
		Color = Color3.fromRGB(40, 40, 50),
		Material = Enum.Material.Metal,
	})
	local portal = part(folder, {
		Name = "HomePortal",
		Size = Vector3.new(10, 12, 0.6),
		Position = portalPos + Vector3.new(0, 7, 0),
		Color = Color3.fromRGB(80, 255, 160),
		Material = Enum.Material.Neon,
		Transparency = 0.25,
		CanCollide = false,
	})
	billboard(portal, "🏠 Zurück zur Basis", Color3.fromRGB(180, 255, 210), UDim2.fromScale(14, 2.6), 9, 250)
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
	billboard(part(folder, { Size = Vector3.new(1, 1, 1), Position = arena + Vector3.new(0, 24, 0), Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false }), "⚔️ BOSS-ARENA", def.accentColor, UDim2.fromScale(22, 4), 0, 400)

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
	billboard(nameAnchor, def.name, def.accentColor, UDim2.fromScale(80, 14), 0, 3000)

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
