-- WorldBuilder: erzeugt die komplette Map per Skript.
--   Frosthain: ein kleines, verschneites Dorf in ewiger Nacht – Schneefeld, das steinerne Tor, Scheunen, Kirchenruine.
--   Dimensionen: flache, abgeschlossene Welten weit weg vom Dorf (man sieht sie nie, man kommt nur durch das Tor hinein).
-- Stimmung: dunkel, neblig, gruselig – aber nie blutig. Warmes, schwaches Kerzenlicht gegen kalte Schwärze.
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Quests = require(ReplicatedStorage.Shared.Quests)
local Theme = require(ReplicatedStorage.Shared.Theme)

local WorldBuilder = {}
local PAL = Theme.Palette

export type PlanetInfo = {
	index: number,
	def: Config.PlanetDef,
	folder: Folder,
	center: Vector3,
	radius: number,
	landing: CFrame,
	safe: Vector3, -- Mitte des Lichtkreises
	portalPrompt: ProximityPrompt,
	arena: Vector3, -- Wächter-Lager
	treasure: Vector3,
	page: Vector3,
}

export type World = {
	planets: { PlanetInfo },
	rampPrompt: ProximityPrompt,
	rampTop: Vector3,
	plotOrigins: { CFrame },
	hubSpawn: CFrame,
	hubSafe: Vector3,
	hubPage: Vector3,
	map: Folder,
	mine: any,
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
	label.TextStrokeTransparency = 0.2
	label.Parent = gui
	return label
end

WorldBuilder.Billboard = billboard


local rgb = Color3.fromRGB
local WOOD_DARK = rgb(42, 30, 24)
local WOOD = rgb(66, 46, 34)
local STONE = rgb(56, 56, 62)
local SNOW = rgb(150, 156, 170)
local CANDLE = rgb(255, 170, 90)

----------------------------------------------------------------------
-- Licht: Grundstimmung des Dorfes (der Client blendet je Ort weich um)
----------------------------------------------------------------------
local function setupLighting()
	local look = Config.EarthLook
	Lighting.ClockTime = look.clock
	Lighting.Brightness = look.brightness
	Lighting.Ambient = look.ambient
	Lighting.OutdoorAmbient = look.outdoor
	Lighting.GlobalShadows = true
	Lighting.EnvironmentDiffuseScale = 0.25
	Lighting.EnvironmentSpecularScale = 0.6
	Lighting.ExposureCompensation = 0
	local sky = Instance.new("Sky")
	sky.StarCount = 5000
	sky.CelestialBodiesShown = true
	sky.MoonAngularSize = 14
	sky.SunAngularSize = 4
	sky.Parent = Lighting
	local bloom = Instance.new("BloomEffect")
	bloom.Intensity = 1
	bloom.Size = 30
	bloom.Threshold = 1.1
	bloom.Parent = Lighting
	local cc = Instance.new("ColorCorrectionEffect")
	cc.Saturation = -0.25
	cc.Contrast = 0.18
	cc.Brightness = 0.03
	cc.TintColor = look.tint
	cc.Parent = Lighting
	local atmosphere = Instance.new("Atmosphere")
	atmosphere.Density = look.density
	atmosphere.Offset = 0.1
	atmosphere.Color = look.atmos
	atmosphere.Decay = look.decay
	atmosphere.Glare = look.glare
	atmosphere.Haze = look.haze
	atmosphere.Parent = Lighting
end

----------------------------------------------------------------------
-- Bausteine
----------------------------------------------------------------------
local function cyl(parent: Instance, pos: Vector3, height: number, diameter: number, color: Color3, material: Enum.Material, props: { [string]: any }?): Part
	local t: { [string]: any } = { Shape = Enum.PartType.Cylinder, Size = Vector3.new(height, diameter, diameter), CFrame = CFrame.new(pos) * CFrame.Angles(0, 0, rad(90)), Color = color, Material = material }
	for k, v in (props or {}) :: { [string]: any } do
		t[k] = v
	end
	return part(parent, t)
end

local function stick(parent: Instance, a: Vector3, b: Vector3, t: number, color: Color3, material: Enum.Material?): Part
	return deco(parent, { Size = Vector3.new(t, t, (b - a).Magnitude), CFrame = CFrame.lookAt((a + b) / 2, b), Color = color, Material = material or Enum.Material.Wood })
end

-- dunkle Tanne: Stamm + drei gekreuzte Pyramiden-Ebenen (wenige Teile, große Silhouette)
local function darkPine(parent: Instance, pos: Vector3, h: number, rng: Random)
	part(parent, { Size = Vector3.new(h * 0.06, h * 0.35, h * 0.06), Position = pos + Vector3.new(0, h * 0.17, 0), Color = rgb(28, 20, 16), Material = Enum.Material.Wood, CanQuery = false })
	local yaw = rng:NextNumber(0, 90)
	for tier = 0, 2 do
		local w = h * (0.5 - tier * 0.13)
		local th = h * (0.38 - tier * 0.05)
		local y = h * (0.22 + tier * 0.24)
		for k = 0, 1 do
			local cf = CFrame.new(pos + Vector3.new(0, y + th / 2, 0)) * CFrame.Angles(0, rad(yaw + k * 90), 0)
			for side = 0, 1 do
				wedge(parent, { Size = Vector3.new(w * 0.2, th, w / 2), CFrame = cf * CFrame.Angles(0, rad(side * 180), 0) * CFrame.new(0, 0, -w / 4), Color = rgb(12, 26, 22):Lerp(rgb(26, 40, 34), tier * 0.3), Material = Enum.Material.Grass, CanQuery = false, CanTouch = false })
			end
		end
	end
end

-- toter Baum: krummer Stamm mit kahlen, kratzigen Ästen
local function deadTree(parent: Instance, pos: Vector3, h: number, rng: Random)
	local top = pos + Vector3.new(rng:NextNumber(-1.5, 1.5), h, rng:NextNumber(-1.5, 1.5))
	stick(parent, pos, top, h * 0.07, rgb(34, 28, 26))
	for i = 1, 5 do
		local from = pos:Lerp(top, 0.45 + i * 0.1)
		local a = rng:NextNumber(0, math.pi * 2)
		local len = h * rng:NextNumber(0.2, 0.38)
		local to = from + Vector3.new(math.cos(a) * len, len * rng:NextNumber(0.2, 0.7), math.sin(a) * len)
		stick(parent, from, to, h * 0.025, rgb(34, 28, 26))
	end
end

-- Laterne: schwaches, warmes Licht. Manche flackern (Client).
local function lantern(parent: Instance, pos: Vector3, color: Color3?, height: number?, flicker: boolean?)
	local h = height or 8
	local c = color or CANDLE
	deco(parent, { Size = Vector3.new(0.5, h, 0.5), Position = pos + Vector3.new(0, h / 2, 0), Color = rgb(18, 18, 20), Material = Enum.Material.Metal })
	deco(parent, { Size = Vector3.new(1.6, 0.3, 1.6), Position = pos + Vector3.new(0, h + 0.1, 0), Color = rgb(18, 18, 20), Material = Enum.Material.Metal })
	local glass = deco(parent, { Name = "LanternGlass", Size = Vector3.new(1, 1.4, 1), Position = pos + Vector3.new(0, h + 0.95, 0), Color = c, Material = Enum.Material.Neon, Transparency = 0.3, CanCollide = false })
	deco(parent, { Size = Vector3.new(1.6, 0.3, 1.6), Position = pos + Vector3.new(0, h + 1.8, 0), Color = rgb(18, 18, 20), Material = Enum.Material.Metal })
	local l = light(glass, c, 26, 1.25)
	l.Shadows = true
	if flicker then
		glass:SetAttribute("Flicker", true)
	end
end

local function crystalCluster(parent: Instance, pos: Vector3, scale: number, rng: Random, color: Color3?, withLight: boolean?)
	local c = color or rgb(120, 190, 220)
	for _ = 1, rng:NextInteger(3, 5) do
		local h = scale * rng:NextNumber(0.5, 1)
		local w = h * rng:NextNumber(0.18, 0.28)
		deco(parent, {
			Size = Vector3.new(w, h, w),
			CFrame = CFrame.new(pos + Vector3.new(rng:NextNumber(-1, 1) * scale * 0.25, h * 0.4, rng:NextNumber(-1, 1) * scale * 0.25)) * CFrame.Angles(rad(rng:NextNumber(-25, 25)), rad(rng:NextNumber(0, 90)), rad(rng:NextNumber(-25, 25))),
			Color = c,
			Material = Enum.Material.Glass,
			Transparency = 0.3,
			Reflectance = 0.1,
		})
	end
	if withLight then
		local anchor = deco(parent, { Size = Vector3.new(1, 1, 1), Position = pos + Vector3.new(0, scale * 0.5, 0), Transparency = 1, CanCollide = false })
		light(anchor, c, scale * 1.6, 0.8)
	end
end

-- Nebel, der über den Boden kriecht
local function groundMist(parent: Instance, pos: Vector3, size: number, color: Color3, rate: number?)
	local anchor = deco(parent, { Name = "Mist", Size = Vector3.new(size, 1, size), Position = pos + Vector3.new(0, 1, 0), Transparency = 1, CanCollide = false })
	local e = Instance.new("ParticleEmitter")
	e.Texture = "rbxasset://textures/particles/smoke_main.dds"
	e.Color = ColorSequence.new(color)
	e.LightInfluence = 1
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 10), NumberSequenceKeypoint.new(1, 22) })
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.4, 0.82), NumberSequenceKeypoint.new(1, 1) })
	e.Rate = rate or 2.5
	e.Lifetime = NumberRange.new(12, 18)
	e.Speed = NumberRange.new(0.5, 1.5)
	e.SpreadAngle = Vector2.new(180, 10)
	e.Rotation = NumberRange.new(0, 360)
	e.RotSpeed = NumberRange.new(-8, 8)
	e.Parent = anchor
end

-- Rabe: schwarze Silhouette auf Zäunen und Dächern
local function crow(parent: Instance, pos: Vector3, yaw: number)
	local cf = CFrame.new(pos) * CFrame.Angles(0, yaw, 0)
	deco(parent, { Shape = Enum.PartType.Ball, Size = Vector3.new(0.9, 0.9, 1.2), CFrame = cf * CFrame.new(0, 0.45, 0), Color = rgb(8, 8, 10), Material = Enum.Material.Fabric, CanCollide = false })
	deco(parent, { Shape = Enum.PartType.Ball, Size = Vector3.new(0.55, 0.55, 0.55), CFrame = cf * CFrame.new(0, 1.0, -0.45), Color = rgb(8, 8, 10), Material = Enum.Material.Fabric, CanCollide = false })
	wedge(parent, { Size = Vector3.new(0.15, 0.2, 0.45), CFrame = cf * CFrame.new(0, 0.95, -0.85) * CFrame.Angles(0, rad(180), 0), Color = rgb(40, 36, 30), CanCollide = false, CanQuery = false })
	deco(parent, { Size = Vector3.new(0.12, 0.12, 0.12), CFrame = cf * CFrame.new(0.18, 1.08, -0.65), Color = rgb(200, 30, 30), Material = Enum.Material.Neon, CanCollide = false })
end

-- Vogelscheuche
local function scarecrow(parent: Instance, pos: Vector3, yaw: number)
	local cf = CFrame.new(pos) * CFrame.Angles(0, yaw, 0)
	deco(parent, { Size = Vector3.new(0.5, 9, 0.5), CFrame = cf * CFrame.new(0, 4.5, 0), Color = WOOD_DARK, Material = Enum.Material.Wood })
	deco(parent, { Size = Vector3.new(6, 0.4, 0.4), CFrame = cf * CFrame.new(0, 6.8, 0) * CFrame.Angles(0, 0, rad(6)), Color = WOOD_DARK, Material = Enum.Material.Wood })
	deco(parent, { Size = Vector3.new(2.4, 3, 1.2), CFrame = cf * CFrame.new(0, 6.2, 0), Color = rgb(60, 40, 30), Material = Enum.Material.Fabric })
	for i = -2, 2 do
		deco(parent, { Size = Vector3.new(0.5, 1.4, 0.1), CFrame = cf * CFrame.new(i * 0.45, 4.2, -0.55) * CFrame.Angles(0, 0, rad(i * 6)), Color = rgb(70, 48, 34), Material = Enum.Material.Fabric })
	end
	deco(parent, { Shape = Enum.PartType.Ball, Size = Vector3.new(2, 2, 2), CFrame = cf * CFrame.new(0, 8.6, 0), Color = rgb(150, 120, 70), Material = Enum.Material.Fabric })
	for _, s in { -1, 1 } do
		deco(parent, { Size = Vector3.new(0.4, 0.4, 0.1), CFrame = cf * CFrame.new(s * 0.4, 8.8, -0.98), Color = rgb(255, 120, 20), Material = Enum.Material.Neon, CanCollide = false })
	end
	deco(parent, { Size = Vector3.new(1.0, 0.15, 0.1), CFrame = cf * CFrame.new(0, 8.2, -0.98), Color = rgb(10, 6, 4) })
	deco(parent, { Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.2, 3.4, 3.4), CFrame = cf * CFrame.new(0, 9.5, 0) * CFrame.Angles(0, 0, rad(90)), Color = rgb(40, 30, 22), Material = Enum.Material.Fabric })
	wedge(parent, { Size = Vector3.new(1.6, 1.8, 1.6), CFrame = cf * CFrame.new(0, 10.4, 0) * CFrame.Angles(0, 0, rad(12)), Color = rgb(40, 30, 22), Material = Enum.Material.Fabric, CanQuery = false })
end

-- schiefes Haus mit schwach erleuchtetem Fenster
local function house(parent: Instance, pos: Vector3, yaw: number, rng: Random)
	local cf = CFrame.new(pos) * CFrame.Angles(0, yaw, rad(rng:NextNumber(-2, 2)))
	local w, d, h = 18, 14, 12
	part(parent, { Size = Vector3.new(w, h, d), CFrame = cf * CFrame.new(0, h / 2, 0), Color = rgb(48, 40, 36), Material = Enum.Material.WoodPlanks })
	for _, s in { -1, 1 } do
		wedge(parent, { Size = Vector3.new(w + 1.5, 8, d / 2 + 0.8), CFrame = cf * CFrame.new(0, h + 4, s * (d / 4 + 0.2)) * CFrame.Angles(0, if s > 0 then rad(180) else 0, 0), Color = rgb(30, 26, 28), Material = Enum.Material.Slate })
	end
	deco(parent, { Size = Vector3.new(2.4, 7, 2.4), CFrame = cf * CFrame.new(w * 0.3, h + 5, 2), Color = STONE, Material = Enum.Material.Brick })
	deco(parent, { Size = Vector3.new(3.4, 6, 0.3), CFrame = cf * CFrame.new(-3, 3, -d / 2 - 0.1), Color = rgb(24, 16, 12), Material = Enum.Material.Wood })
	local lit = rng:NextNumber() < 0.6
	for _, x in { 3.5, -w / 2 + 2.5 } do
		local win = deco(parent, { Name = "Window", Size = Vector3.new(2.6, 2.8, 0.2), CFrame = cf * CFrame.new(x, h * 0.62, -d / 2 - 0.1), Color = if lit then rgb(255, 150, 70) else rgb(10, 10, 14), Material = if lit then Enum.Material.Neon else Enum.Material.Glass, Transparency = if lit then 0.25 else 0 })
		deco(parent, { Size = Vector3.new(0.25, 2.8, 0.25), CFrame = cf * CFrame.new(x, h * 0.62, -d / 2 - 0.25), Color = rgb(20, 14, 10) })
		deco(parent, { Size = Vector3.new(2.6, 0.25, 0.25), CFrame = cf * CFrame.new(x, h * 0.62, -d / 2 - 0.25), Color = rgb(20, 14, 10) })
		if lit then
			light(win, rgb(255, 140, 60), 12, 0.6)
			win:SetAttribute("Flicker", true)
		end
	end
	crow(parent, (cf * CFrame.new(rng:NextNumber(-6, 6), h + 7.6, 0)).Position, yaw + rng:NextNumber(-1, 1))
end

-- Grabstein
local function grave(parent: Instance, pos: Vector3, yaw: number, rng: Random)
	local tilt = CFrame.Angles(rad(rng:NextNumber(-12, 12)), yaw, rad(rng:NextNumber(-10, 10)))
	local h = rng:NextNumber(2.4, 4)
	part(parent, { Size = Vector3.new(2.4, h, 0.6), CFrame = CFrame.new(pos + Vector3.new(0, h / 2 - 0.3, 0)) * tilt, Color = rgb(70, 70, 76), Material = Enum.Material.Slate })
	if rng:NextNumber() < 0.5 then
		deco(parent, { Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.6, 2.4, 2.4), CFrame = CFrame.new(pos + Vector3.new(0, h - 0.3, 0)) * tilt * CFrame.Angles(0, rad(90), 0), Color = rgb(70, 70, 76), Material = Enum.Material.Slate })
	end
end

-- Tagebuchseite: schwebendes, schwach leuchtendes Papier
local function pageSpot(parent: Instance, pos: Vector3, pageId: string)
	local paper = deco(parent, { Name = "DiaryPage", Size = Vector3.new(1.6, 2.1, 0.08), CFrame = CFrame.new(pos + Vector3.new(0, 3, 0)) * CFrame.Angles(rad(10), 0, rad(8)), Color = rgb(210, 196, 160), Material = Enum.Material.Fabric, CanCollide = false })
	paper:SetAttribute("PageId", pageId)
	light(paper, rgb(255, 220, 160), 10, 0.8)
	local sparkle = Instance.new("ParticleEmitter")
	sparkle.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparkle.Color = ColorSequence.new(rgb(255, 220, 160))
	sparkle.LightEmission = 1
	sparkle.Size = NumberSequence.new(0.25, 0)
	sparkle.Rate = 5
	sparkle.Lifetime = NumberRange.new(1, 2)
	sparkle.Speed = NumberRange.new(0.3, 1)
	sparkle.Parent = paper
	return paper
end

-- Lichtkreis: sicherer Ort, an dem Monster aufgeben
local function lightCircle(parent: Instance, center: Vector3, radius: number, color: Color3)
	local folder = Instance.new("Folder")
	folder.Name = "Lichtkreis"
	folder.Parent = parent
	local n = 36
	for i = 0, n - 1 do
		local a = i / n * math.pi * 2
		local seg = deco(folder, { Size = Vector3.new(radius * 2 * math.pi / n + 0.3, 0.25, 0.8), CFrame = CFrame.new(center + Vector3.new(0, 0.15, 0)) * CFrame.Angles(0, -a, 0) * CFrame.new(0, 0, -radius), Color = color, Material = Enum.Material.Neon, CanCollide = false })
		seg.CastShadow = false
	end
	for i = 0, 5 do
		local a = i / 6 * math.pi * 2
		local p = center + Vector3.new(math.cos(a) * (radius + 1.5), 0, math.sin(a) * (radius + 1.5))
		deco(folder, { Size = Vector3.new(0.8, 2.4, 0.8), Position = p + Vector3.new(0, 1.2, 0), Color = rgb(30, 28, 26), Material = Enum.Material.Slate })
		local flame = deco(folder, { Name = "Candle", Size = Vector3.new(0.5, 0.8, 0.5), Position = p + Vector3.new(0, 2.8, 0), Color = color, Material = Enum.Material.Neon, CanCollide = false })
		flame:SetAttribute("Flicker", true)
		light(flame, color, 14, 0.9)
	end
	local glow = deco(folder, { Size = Vector3.new(1, 1, 1), Position = center + Vector3.new(0, 6, 0), Transparency = 1, CanCollide = false })
	light(glow, color, radius * 1.6, 0.8)
	return folder
end

-- Ring aus unsichtbaren Wänden: die Welt ist eine abgeschlossene Fläche
local function walls(parent: Instance, center: Vector3, half: number, height: number, floorY: number?)
	for _, d in { Vector3.xAxis, -Vector3.xAxis, Vector3.zAxis, -Vector3.zAxis } do
		part(parent, {
			Name = "Boundary",
			Size = if d.X ~= 0 then Vector3.new(4, height, half * 2 + 8) else Vector3.new(half * 2 + 8, height, 4),
			Position = center + d * (half + 2) + Vector3.new(0, height / 2, 0),
			Transparency = 1,
			CanQuery = false,
			CanTouch = false,
		})
	end
	-- Sicherheitsboden: niemand fällt ins Leere, falls der Boden einmal fehlt (Server holt dich dann zurück)
	part(parent, {
		Name = "SafetyFloor",
		Size = Vector3.new(math.min(half * 2 + 300, 2000), 2, math.min(half * 2 + 300, 2000)),
		Position = center + Vector3.new(0, floorY or -12, 0),
		Transparency = 1,
		CanQuery = false,
		CanTouch = false,
	})
end

----------------------------------------------------------------------
-- Frosthain
----------------------------------------------------------------------
local HUB_HALF = 180

local function deadChristmasTree(parent: Instance, pos: Vector3)
	local rng = Random.new(7)
	darkPine(parent, pos, 34, rng)
	-- nur noch wenige Lichter brennen, manche flackern
	local colors = { CANDLE, CANDLE, rgb(170, 30, 40), rgb(110, 190, 210) }
	for i = 1, 22 do
		local h = rng:NextNumber(8, 28)
		local r = (34 - h) * 0.26 + 0.8
		local a = i * 2.4
		local bulb = deco(parent, { Shape = Enum.PartType.Ball, Size = Vector3.new(0.8, 0.8, 0.8), Position = pos + Vector3.new(math.cos(a) * r, h, math.sin(a) * r), Color = colors[(i % #colors) + 1], Material = if i % 3 == 0 then Enum.Material.Glass else Enum.Material.Neon, CanCollide = false })
		if i % 4 == 0 then
			bulb:SetAttribute("Flicker", true)
		end
	end
	-- zerbrochener Stern, hängt schief
	deco(parent, { Name = "Star", Size = Vector3.new(2.8, 2.8, 0.4), CFrame = CFrame.new(pos + Vector3.new(0.6, 35, 0)) * CFrame.Angles(0, 0, rad(70)), Color = rgb(150, 120, 60), Material = Enum.Material.Foil })
end

-- Wegstein: verwitterter Obelisk mit Leuchtrune
local function waystone(parent: Instance, pos: Vector3, text: string, color: Color3)
	local stone = part(parent, { Size = Vector3.new(2.4, 9, 1.2), Position = pos + Vector3.new(0, 4.5, 0), Color = Color3.fromRGB(34, 34, 40), Material = Enum.Material.Slate })
	deco(parent, { Size = Vector3.new(1.6, 1.6, 1.3), CFrame = CFrame.new(pos + Vector3.new(0, 9.6, 0)) * CFrame.Angles(0, 0, rad(45)), Color = color, Material = Enum.Material.Neon })
	deco(parent, { Size = Vector3.new(2.5, 0.2, 1.3), Position = pos + Vector3.new(0, 7.6, 0), Color = Color3.fromRGB(120, 100, 70), Material = Enum.Material.Metal })
	billboard(stone, text, color, UDim2.fromScale(18, 2.2), 7.5, 300)
end


local function buildPortal(parent: Instance): (ProximityPrompt, Vector3)
	local p = Config.PortalPosition
	-- Stufen
	for i = 0, 2 do
		part(parent, { Size = Vector3.new(34 - i * 6, 1, 18 - i * 3), Position = p + Vector3.new(0, 0.5 + i, 4 - i), Color = STONE:Lerp(rgb(0, 0, 0), i * 0.15), Material = Enum.Material.Slate })
	end
	local base = p + Vector3.new(0, 3, 0)
	for _, s in { -1, 1 } do
		part(parent, { Size = Vector3.new(5, 26, 5), Position = base + Vector3.new(s * 11, 13, 0), Color = rgb(40, 40, 46), Material = Enum.Material.Slate })
		deco(parent, { Size = Vector3.new(6, 2, 6), Position = base + Vector3.new(s * 11, 1, 0), Color = rgb(30, 30, 34), Material = Enum.Material.Slate })
		for k = 0, 4 do
			deco(parent, { Size = Vector3.new(0.3, 1.4, 1.4), CFrame = CFrame.new(base + Vector3.new(s * 13.6, 5 + k * 4, 0)) * CFrame.Angles(rad(45), 0, 0), Color = rgb(150, 90, 255), Material = Enum.Material.Neon, CanCollide = false })
		end
	end
	part(parent, { Size = Vector3.new(30, 4, 6), Position = base + Vector3.new(0, 28, 0), Color = rgb(40, 40, 46), Material = Enum.Material.Slate })
	wedge(parent, { Size = Vector3.new(6, 6, 15), CFrame = CFrame.new(base + Vector3.new(7.5, 33, 0)) * CFrame.Angles(0, rad(-90), 0), Color = rgb(36, 36, 40), Material = Enum.Material.Slate })
	wedge(parent, { Size = Vector3.new(6, 6, 15), CFrame = CFrame.new(base + Vector3.new(-7.5, 33, 0)) * CFrame.Angles(0, rad(90), 0), Color = rgb(36, 36, 40), Material = Enum.Material.Slate })
	-- der Riss selbst
	local rift = deco(parent, { Name = "Rift", Size = Vector3.new(16, 24, 0.6), Position = base + Vector3.new(0, 13, 0), Color = rgb(40, 10, 70), Material = Enum.Material.Neon, Transparency = 0.25, CanCollide = false })
	deco(parent, { Name = "RiftCore", Size = Vector3.new(10, 18, 0.8), Position = base + Vector3.new(0, 13, 0), Color = rgb(4, 0, 10), Material = Enum.Material.SmoothPlastic, CanCollide = false })
	light(rift, rgb(150, 80, 255), 40, 1.6)
	local swirl = Instance.new("ParticleEmitter")
	swirl.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	swirl.Color = ColorSequence.new(rgb(170, 110, 255), rgb(80, 220, 255))
	swirl.LightEmission = 1
	swirl.Size = NumberSequence.new(0.6, 0)
	swirl.Rate = 30
	swirl.Lifetime = NumberRange.new(1.5, 2.5)
	swirl.Speed = NumberRange.new(1, 3)
	swirl.SpreadAngle = Vector2.new(180, 180)
	swirl.Acceleration = Vector3.new(0, 0, 3)
	swirl.Parent = rift
	billboard(rift, "DAS TOR", rgb(200, 170, 255), UDim2.fromScale(16, 2.2), 15, 260)
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Riss öffnen"
	prompt.ObjectText = "Das Tor"
	prompt.HoldDuration = 0.6
	prompt.MaxActivationDistance = 22
	prompt.RequiresLineOfSight = false
	prompt.Parent = rift
	-- Lichter und Raben auf dem Torbogen
	crow(parent, base + Vector3.new(-6, 30, 0), rad(10))
	crow(parent, base + Vector3.new(9, 30, 1), rad(-30))
	return prompt, base + Vector3.new(0, 13, 0)
end

local function buildChurch(parent: Instance, rng: Random): Vector3
	local c = Vector3.new(0, 0, 138)
	-- Ruine: Mauern mit Lücken, ein halber Glockenturm
	part(parent, { Size = Vector3.new(30, 16, 2), Position = c + Vector3.new(0, 8, 16), Color = STONE, Material = Enum.Material.Brick })
	part(parent, { Size = Vector3.new(2, 14, 32), Position = c + Vector3.new(-15, 7, 0), Color = STONE, Material = Enum.Material.Brick })
	part(parent, { Size = Vector3.new(2, 9, 20), Position = c + Vector3.new(15, 4.5, 6), Color = STONE, Material = Enum.Material.Brick })
	part(parent, { Size = Vector3.new(9, 12, 2), Position = c + Vector3.new(-10, 6, -16), Color = STONE, Material = Enum.Material.Brick })
	part(parent, { Size = Vector3.new(6, 7, 2), Position = c + Vector3.new(11, 3.5, -16), Color = STONE, Material = Enum.Material.Brick })
	part(parent, { Size = Vector3.new(8, 30, 8), Position = c + Vector3.new(-11, 15, 12), Color = rgb(48, 48, 54), Material = Enum.Material.Brick })
	wedge(parent, { Size = Vector3.new(8, 8, 8), CFrame = CFrame.new(c + Vector3.new(-11, 34, 12)) * CFrame.Angles(0, 0, rad(8)), Color = rgb(30, 28, 32), Material = Enum.Material.Slate })
	local bell = deco(parent, { Shape = Enum.PartType.Ball, Size = Vector3.new(3, 3, 3), Position = c + Vector3.new(-11, 25, 7.6), Color = rgb(90, 80, 50), Material = Enum.Material.CorrodedMetal })
	light(bell, rgb(255, 120, 60), 10, 0.4)
	-- Bleiglasfenster, nur noch ein Rest leuchtet
	deco(parent, { Size = Vector3.new(4, 8, 0.3), Position = c + Vector3.new(0, 9, 16.9), Color = rgb(170, 30, 40), Material = Enum.Material.Neon, Transparency = 0.4 })
	for i = 1, 6 do
		deco(parent, { Size = Vector3.new(rng:NextNumber(2, 4), rng:NextNumber(1, 2), rng:NextNumber(2, 4)), CFrame = CFrame.new(c + Vector3.new(rng:NextNumber(-12, 12), 0.6, rng:NextNumber(-12, 12))) * CFrame.Angles(rng:NextNumber(0, 1), rng:NextNumber(0, 3), 0), Color = STONE, Material = Enum.Material.Brick })
	end
	-- Friedhof davor
	for x = -3, 3 do
		for z = 0, 2 do
			if not (x == 0) then
				grave(parent, Vector3.new(x * 6 + rng:NextNumber(-1, 1), 0, 92 + z * 7 + rng:NextNumber(-1, 1)), rng:NextNumber(-0.3, 0.3), rng)
			end
		end
	end
	for i = 0, 14 do
		local x = -24 + i * 3.4
		deco(parent, { Size = Vector3.new(0.3, 4 + (i % 2) * 0.6, 0.3), Position = Vector3.new(x, 2, 86), Color = rgb(20, 20, 22), Material = Enum.Material.Metal })
	end
	deco(parent, { Size = Vector3.new(48, 0.3, 0.3), Position = Vector3.new(0, 3.6, 86), Color = rgb(20, 20, 22), Material = Enum.Material.Metal })
	groundMist(parent, Vector3.new(0, 0, 105), 50, rgb(80, 86, 100), 4)
	return c + Vector3.new(9, 0, 4)
end

----------------------------------------------------------------------
-- Deko: Requisiten für Mine, Grubenhütte und Dorf (nur Bauteile, wenige Lichter)
----------------------------------------------------------------------
local METAL = rgb(70, 70, 78)
local RUST = rgb(96, 60, 40)

local function crate(parent: Instance, cf: CFrame, s: number)
	deco(parent, { Size = Vector3.new(3, 3, 3) * s, CFrame = cf * CFrame.new(0, 1.5 * s, 0), Color = rgb(88, 64, 42), Material = Enum.Material.WoodPlanks })
	for _, y in { 0.15, 2.85 } do
		deco(parent, { Size = Vector3.new(3.1, 0.3, 3.1) * s, CFrame = cf * CFrame.new(0, y * s, 0), Color = WOOD_DARK, Material = Enum.Material.Wood })
	end
	deco(parent, { Size = Vector3.new(0.3, 3.3, 3.1) * s, CFrame = cf * CFrame.new(0, 1.5 * s, 0) * CFrame.Angles(rad(45), 0, 0), Color = WOOD_DARK, Material = Enum.Material.Wood })
end

local function barrel(parent: Instance, pos: Vector3)
	local body = deco(parent, { Shape = Enum.PartType.Cylinder, Size = Vector3.new(3, 2.4, 2.4), CFrame = CFrame.new(pos + Vector3.new(0, 1.5, 0)) * CFrame.Angles(0, 0, rad(90)), Color = rgb(92, 62, 40), Material = Enum.Material.Wood })
	for _, y in { 0.5, 2.5 } do
		deco(parent, { Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.25, 2.55, 2.55), CFrame = CFrame.new(pos + Vector3.new(0, y, 0)) * CFrame.Angles(0, 0, rad(90)), Color = METAL, Material = Enum.Material.Metal })
	end
	return body
end

local function rails(parent: Instance, a: Vector3, b: Vector3)
	local dir = (b - a)
	local len = dir.Magnitude
	local cf = CFrame.lookAt(a, b)
	for _, x in { -1.1, 1.1 } do
		deco(parent, { Size = Vector3.new(0.25, 0.3, len), CFrame = cf * CFrame.new(x, 0.45, -len / 2), Color = rgb(110, 104, 100), Material = Enum.Material.Metal })
	end
	for z = 1, len - 1, 2.6 do
		deco(parent, { Size = Vector3.new(3.4, 0.3, 0.7), CFrame = cf * CFrame.new(0, 0.18, -z), Color = WOOD_DARK, Material = Enum.Material.Wood, CanCollide = false })
	end
end

local function minecart(parent: Instance, cf: CFrame, oreColor: Color3, tipped: boolean)
	local c = if tipped then cf * CFrame.new(0, 1.3, 0) * CFrame.Angles(0, 0, rad(70)) else cf * CFrame.new(0, 1.6, 0)
	deco(parent, { Size = Vector3.new(3, 0.3, 4.4), CFrame = c * CFrame.new(0, -0.6, 0), Color = RUST, Material = Enum.Material.CorrodedMetal })
	for _, sx in { -1, 1 } do
		deco(parent, { Size = Vector3.new(0.25, 1.6, 4.4), CFrame = c * CFrame.new(sx * 1.4, 0.2, 0) * CFrame.Angles(0, 0, rad(-sx * 8)), Color = RUST, Material = Enum.Material.CorrodedMetal })
		deco(parent, { Size = Vector3.new(3, 1.6, 0.25), CFrame = c * CFrame.new(0, 0.2, sx * 2.1), Color = RUST, Material = Enum.Material.CorrodedMetal })
		for _, sz in { -1.4, 1.4 } do
			deco(parent, { Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.3, 1.1, 1.1), CFrame = c * CFrame.new(sx * 1.2, -0.95, sz), Color = rgb(40, 40, 44), Material = Enum.Material.Metal })
		end
	end
	for i = 1, 5 do
		deco(parent, { Shape = Enum.PartType.Ball, Size = Vector3.one * (0.8 + (i % 3) * 0.25), CFrame = c * CFrame.new(((i * 37) % 10) / 10 * 1.8 - 0.9, 0.9 + (i % 2) * 0.3, ((i * 53) % 10) / 10 * 3 - 1.5), Color = oreColor, Material = if i % 2 == 0 then Enum.Material.Foil else Enum.Material.Rock, CanCollide = false })
	end
end

-- Holzschild mit Aufschrift (SurfaceGui statt Billboard: billig und in der Welt verankert)
local function signpost(parent: Instance, pos: Vector3, yaw: number, text: string, color: Color3)
	deco(parent, { Size = Vector3.new(0.5, 5, 0.5), CFrame = CFrame.new(pos + Vector3.new(0, 2.5, 0)), Color = WOOD_DARK, Material = Enum.Material.Wood })
	local board = deco(parent, { Size = Vector3.new(5.2, 1.4, 0.25), CFrame = CFrame.new(pos + Vector3.new(0, 4.3, 0)) * CFrame.Angles(0, yaw, rad(-3)), Color = rgb(78, 56, 38), Material = Enum.Material.WoodPlanks })
	for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
		local gui = Instance.new("SurfaceGui")
		gui.Face = face
		gui.CanvasSize = Vector2.new(260, 70)
		gui.LightInfluence = 0.6
		gui.Parent = board
		local t = Instance.new("TextLabel")
		t.BackgroundTransparency = 1
		t.Size = UDim2.fromScale(1, 1)
		t.Text = text
		t.TextColor3 = color
		t.TextScaled = true
		t.Font = Enum.Font.Fondamento
		t.Parent = gui
	end
end

-- Lichterkette: hängt durch, bunte Glühbirnen (Neon, ohne echte Lichter)
local function stringLights(parent: Instance, a: Vector3, b: Vector3, n: number, colors: { Color3 })
	local prev = a
	for i = 1, n do
		local t = i / n
		local p = a:Lerp(b, t) - Vector3.new(0, math.sin(t * math.pi) * 2.2, 0)
		stick(parent, prev, p, 0.08, rgb(20, 20, 22), Enum.Material.SmoothPlastic)
		if i < n then
			local bulb = deco(parent, { Shape = Enum.PartType.Ball, Size = Vector3.new(0.45, 0.45, 0.45), Position = p - Vector3.new(0, 0.3, 0), Color = colors[(i % #colors) + 1], Material = Enum.Material.Neon, CanCollide = false })
			bulb.CastShadow = false
			if i % 3 == 0 then
				bulb:SetAttribute("Flicker", true)
			end
		end
		prev = p
	end
end

local function present(parent: Instance, pos: Vector3, size: Vector3, color: Color3, ribbon: Color3, yaw: number)
	local cf = CFrame.new(pos + Vector3.new(0, size.Y / 2, 0)) * CFrame.Angles(0, yaw, 0)
	deco(parent, { Size = size, CFrame = cf, Color = color, Material = Enum.Material.Fabric })
	deco(parent, { Size = Vector3.new(size.X + 0.05, size.Y + 0.05, 0.25), CFrame = cf, Color = ribbon, Material = Enum.Material.Foil, CanCollide = false })
	deco(parent, { Size = Vector3.new(0.25, size.Y + 0.05, size.Z + 0.05), CFrame = cf, Color = ribbon, Material = Enum.Material.Foil, CanCollide = false })
	deco(parent, { Shape = Enum.PartType.Ball, Size = Vector3.new(0.6, 0.4, 0.6), CFrame = cf * CFrame.new(0, size.Y / 2 + 0.15, 0), Color = ribbon, Material = Enum.Material.Foil, CanCollide = false })
end

local function sled(parent: Instance, pos: Vector3, yaw: number)
	local cf = CFrame.new(pos) * CFrame.Angles(0, yaw, 0)
	deco(parent, { Size = Vector3.new(2.2, 0.25, 4.4), CFrame = cf * CFrame.new(0, 1, 0), Color = rgb(120, 40, 34), Material = Enum.Material.WoodPlanks })
	for _, sx in { -0.9, 0.9 } do
		deco(parent, { Size = Vector3.new(0.18, 0.18, 4.8), CFrame = cf * CFrame.new(sx, 0.2, 0), Color = METAL, Material = Enum.Material.Metal })
		deco(parent, { Size = Vector3.new(0.18, 0.18, 1.3), CFrame = cf * CFrame.new(sx, 0.55, -2.55) * CFrame.Angles(rad(60), 0, 0), Color = METAL, Material = Enum.Material.Metal })
		for _, z in { -1.4, 1.4 } do
			deco(parent, { Size = Vector3.new(0.15, 0.8, 0.15), CFrame = cf * CFrame.new(sx, 0.6, z), Color = METAL, Material = Enum.Material.Metal })
		end
	end
end

local function wheelbarrow(parent: Instance, cf: CFrame, load: Color3)
	deco(parent, { Size = Vector3.new(2.4, 1, 3), CFrame = cf * CFrame.new(0, 1.6, 0), Color = RUST, Material = Enum.Material.CorrodedMetal })
	deco(parent, { Shape = Enum.PartType.Ball, Size = Vector3.new(2, 1, 2.6), CFrame = cf * CFrame.new(0, 2.1, 0), Color = load, Material = Enum.Material.Rock, CanCollide = false })
	deco(parent, { Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.4, 1.4, 1.4), CFrame = cf * CFrame.new(0, 0.7, -1.8), Color = rgb(30, 30, 32), Material = Enum.Material.Metal })
	for _, sx in { -0.9, 0.9 } do
		stick(parent, (cf * CFrame.new(sx, 1.3, 1.2)).Position, (cf * CFrame.new(sx * 1.1, 1.8, 3.4)).Position, 0.2, WOOD)
	end
end

-- Eiszapfen an der Höhlendecke
local function icicles(parent: Instance, center: Vector3, hx: number, hz: number, y: number, rng: Random, color: Color3)
	for _ = 1, 26 do
		local p = center + Vector3.new(rng:NextNumber(-hx, hx), 0, rng:NextNumber(-hz, hz))
		local len = rng:NextNumber(2, 6)
		local w = rng:NextNumber(0.5, 1.2)
		local ice = wedge(parent, { Size = Vector3.new(w, len, w), CFrame = CFrame.new(p.X, y - len / 2, p.Z) * CFrame.Angles(rad(180), rng:NextNumber(0, 6), 0), Color = color, Material = Enum.Material.Ice, Transparency = 0.2, CanCollide = false, CanQuery = false })
		ice.CastShadow = false
	end
end

-- Spinnweben in einer Ecke: ein Fächer aus dünnen, halbdurchsichtigen Fäden
local function cobweb(parent: Instance, corner: Vector3, dirA: Vector3, dirB: Vector3, size: number)
	for i = 0, 5 do
		local t = i / 5
		local d = (dirA * (1 - t) + dirB * t).Unit
		stick(parent, corner, corner + d * size, 0.06, rgb(220, 220, 225), Enum.Material.SmoothPlastic).Transparency = 0.35
	end
	for ring = 1, 3 do
		local r = size * ring / 3.4
		for i = 0, 4 do
			local a = corner + (dirA * (1 - i / 5) + dirB * (i / 5)).Unit * r
			local b = corner + (dirA * (1 - (i + 1) / 5) + dirB * ((i + 1) / 5)).Unit * r
			stick(parent, a, b, 0.05, rgb(220, 220, 225), Enum.Material.SmoothPlastic).Transparency = 0.45
		end
	end
end

-- hängende, verrostete Glocke
local function bell(parent: Instance, top: Vector3, chainLen: number, size: number)
	stick(parent, top, top - Vector3.new(0, chainLen, 0), 0.12, rgb(40, 40, 42), Enum.Material.Metal)
	local c = top - Vector3.new(0, chainLen + size * 0.5, 0)
	deco(parent, { Shape = Enum.PartType.Ball, Size = Vector3.new(size, size * 1.1, size), Position = c, Color = rgb(130, 96, 50), Material = Enum.Material.CorrodedMetal, CanCollide = false })
	deco(parent, { Shape = Enum.PartType.Cylinder, Size = Vector3.new(size * 0.35, size * 1.3, size * 1.3), CFrame = CFrame.new(c - Vector3.new(0, size * 0.45, 0)) * CFrame.Angles(0, 0, rad(90)), Color = rgb(110, 80, 42), Material = Enum.Material.CorrodedMetal, CanCollide = false })
	deco(parent, { Shape = Enum.PartType.Ball, Size = Vector3.one * size * 0.3, Position = c - Vector3.new(0, size * 0.7, 0), Color = rgb(40, 34, 30), Material = Enum.Material.Metal, CanCollide = false })
end

-- Glühpilze: schwaches Leuchten am Höhlenrand
local function glowShrooms(parent: Instance, pos: Vector3, rng: Random, color: Color3)
	for _ = 1, rng:NextInteger(3, 5) do
		local p = pos + Vector3.new(rng:NextNumber(-1.6, 1.6), 0, rng:NextNumber(-1.6, 1.6))
		local h = rng:NextNumber(0.6, 1.6)
		deco(parent, { Size = Vector3.new(0.25, h, 0.25), Position = p + Vector3.new(0, h / 2, 0), Color = rgb(220, 215, 200), Material = Enum.Material.SmoothPlastic, CanCollide = false })
		local cap = deco(parent, { Shape = Enum.PartType.Ball, Size = Vector3.new(h * 0.9, h * 0.4, h * 0.9), Position = p + Vector3.new(0, h, 0), Color = color, Material = Enum.Material.Neon, CanCollide = false })
		cap.CastShadow = false
	end
end

-- Höhle ausstatten: Gleise, Loren, Kisten, Fässer, Schilder – und je Tiefe ein eigenes Thema
local function decorateCavern(cave: Instance, k: number, layer: any, floor: number, ceil: number, rng: Random)
	local M = Config.Mine
	local cx, cz = (M.min.X + M.max.X) / 2, (M.min.Z + M.max.Z) / 2
	local hx, hz = (M.max.X - M.min.X) / 2, (M.max.Z - M.min.Z) / 2
	local liftZ = M.max.Z - 9
	-- Gleis vom Förderkorb quer durch die Höhle
	rails(cave, Vector3.new(M.min.X + 15, floor, liftZ), Vector3.new(M.max.X - 6, floor, liftZ))
	minecart(cave, CFrame.new(M.min.X + 22, floor, liftZ) * CFrame.Angles(0, rad(90), 0), Config.Ores[if k == 1 then "copper" elseif k == 2 then "iron" elseif k == 3 then "gold" else "frost"].color, false)
	minecart(cave, CFrame.new(M.max.X - 12, floor, liftZ - 3) * CFrame.Angles(0, rad(75), 0), layer.color, true)
	-- Kisten und Fässer an den Wänden
	for i = 1, 6 do
		local alongMin = rng:NextNumber() < 0.5
		local x = rng:NextNumber(M.min.X + 20, M.max.X - 6)
		local z = if alongMin then M.min.Z + 3.5 else M.max.Z - 3.5
		if rng:NextNumber() < 0.5 then
			crate(cave, CFrame.new(x, floor, z) * CFrame.Angles(0, rng:NextNumber(0, 1.5), 0), rng:NextNumber(0.8, 1.2))
			if rng:NextNumber() < 0.5 then
				crate(cave, CFrame.new(x + 0.3, floor + 3, z) * CFrame.Angles(0, rng:NextNumber(0, 1.5), 0), 0.75)
			end
		else
			barrel(cave, Vector3.new(x, floor, z))
			barrel(cave, Vector3.new(x + 2.6, floor, z + (if alongMin then 0.6 else -0.6)))
		end
	end
	signpost(cave, Vector3.new(M.min.X + 16, floor, liftZ - 5), rad(90), "Opas Stollen · " .. layer.cavern, layer.light)
	for _ = 1, 4 do
		glowShrooms(cave, Vector3.new(rng:NextNumber(M.min.X + 6, M.max.X - 6), floor, if rng:NextNumber() < 0.5 then M.min.Z + 2 else M.max.Z - 2), rng, layer.light)
	end
	if k == 1 then
		icicles(cave, Vector3.new(cx, 0, cz), hx - 4, hz - 4, ceil, rng, rgb(190, 225, 255))
	elseif k == 2 then
		for _, corner in { Vector3.new(M.min.X + 1, ceil - 0.5, M.min.Z + 1), Vector3.new(M.max.X - 1, ceil - 0.5, M.min.Z + 1), Vector3.new(M.max.X - 1, ceil - 0.5, M.max.Z - 1), Vector3.new(cx, ceil - 0.5, M.min.Z + 1) } do
			local inX = if corner.X < cx then 1 else -1
			local inZ = if corner.Z < cz then 1 else -1
			cobweb(cave, corner, Vector3.new(inX, -0.4, 0), Vector3.new(0, -0.4, inZ), 8)
		end
		for _ = 1, 8 do
			local p = Vector3.new(rng:NextNumber(M.min.X + 6, M.max.X - 6), ceil, rng:NextNumber(M.min.Z + 6, M.max.Z - 6))
			stick(cave, p, p - Vector3.new(0, rng:NextNumber(3, 7), 0), 0.05, rgb(220, 220, 225), Enum.Material.SmoothPlastic).Transparency = 0.4
		end
	elseif k == 3 then
		for i = 1, 7 do
			bell(cave, Vector3.new(M.min.X + 12 + i * 14, ceil, cz + (if i % 2 == 0 then 12 else -12)), rng:NextNumber(2, 6), rng:NextNumber(1.6, 3))
		end
		for _ = 1, 6 do
			local p = Vector3.new(rng:NextNumber(M.min.X + 6, M.max.X - 6), floor + 0.2, rng:NextNumber(M.min.Z + 6, M.max.Z - 6))
			local ember = deco(cave, { Size = Vector3.new(rng:NextNumber(1, 2.4), 0.3, rng:NextNumber(1, 2.4)), Position = p, Color = rgb(255, 110, 40), Material = Enum.Material.Neon, CanCollide = false })
			ember:SetAttribute("Flicker", true)
		end
	elseif k == 4 then
		for _ = 1, 5 do
			crystalCluster(cave, Vector3.new(rng:NextNumber(M.min.X + 10, M.max.X - 10), floor, rng:NextNumber(M.min.Z + 8, M.max.Z - 8)), rng:NextNumber(6, 10), rng, layer.light, false)
		end
		-- riesige Bissspuren in den Wänden: hier hat der Wurm gefressen
		for i = 1, 3 do
			local x = M.min.X + 20 + i * 26
			for j = 0, 4 do
				wedge(cave, { Size = Vector3.new(2, 4, 1.4), CFrame = CFrame.new(x + j * 3 - 6, floor + 10 + math.abs(j - 2) * 1.4, M.min.Z + 0.6) * CFrame.Angles(0, 0, rad(180)), Color = rgb(18, 14, 22), Material = Enum.Material.Basalt, CanCollide = false })
			end
		end
		icicles(cave, Vector3.new(cx, 0, cz), hx - 6, hz - 6, ceil, rng, layer.light)
	end
end

-- Opas Grubenhütte am Förderkorb: hier beginnt das Abenteuer
local function minersHut(parent: Instance, pos: Vector3, rng: Random)
	local base = CFrame.new(pos) * CFrame.Angles(0, rad(90), 0)
	part(parent, { Size = Vector3.new(10, 0.5, 8), CFrame = base * CFrame.new(0, 0.25, 0), Color = rgb(60, 44, 30), Material = Enum.Material.WoodPlanks })
	for _, sx in { -1, 1 } do
		part(parent, { Size = Vector3.new(0.6, 7, 8), CFrame = base * CFrame.new(sx * 4.7, 3.5, 0), Color = rgb(70, 50, 34), Material = Enum.Material.WoodPlanks })
	end
	part(parent, { Size = Vector3.new(10, 7, 0.6), CFrame = base * CFrame.new(0, 3.5, 3.7), Color = rgb(70, 50, 34), Material = Enum.Material.WoodPlanks })
	wedge(parent, { Size = Vector3.new(11, 2.5, 4.6), CFrame = base * CFrame.new(0, 8.2, -2) , Color = rgb(36, 30, 30), Material = Enum.Material.Slate })
	wedge(parent, { Size = Vector3.new(11, 2.5, 4.6), CFrame = base * CFrame.new(0, 8.2, 2) * CFrame.Angles(0, rad(180), 0), Color = rgb(36, 30, 30), Material = Enum.Material.Slate })
	deco(parent, { Size = Vector3.new(11, 0.5, 9.4), CFrame = base * CFrame.new(0, 9.3, 0), Color = SNOW, Material = Enum.Material.Snow })
	-- Werkbank mit Werkzeug, Laterne, Schild
	deco(parent, { Size = Vector3.new(4, 0.4, 1.8), CFrame = base * CFrame.new(-1.5, 2.6, 2.4), Color = WOOD, Material = Enum.Material.Wood })
	for _, sx in { -3.2, 0.2 } do
		deco(parent, { Size = Vector3.new(0.3, 2.4, 0.3), CFrame = base * CFrame.new(sx, 1.4, 2.4), Color = WOOD_DARK, Material = Enum.Material.Wood })
	end
	local lamp = deco(parent, { Name = "LanternGlass", Size = Vector3.new(0.8, 1, 0.8), CFrame = base * CFrame.new(1.8, 3.3, 2.4), Color = CANDLE, Material = Enum.Material.Neon, CanCollide = false })
	light(lamp, CANDLE, 22, 1.2)
	lamp:SetAttribute("Flicker", true)
	wheelbarrow(parent, base * CFrame.new(7.5, 0, -2) * CFrame.Angles(0, rad(30), 0), Config.Ores.copper.color)
	crate(parent, base * CFrame.new(-7, 0, 2), 0.9)
	barrel(parent, (base * CFrame.new(-7, 0, -1.5)).Position)
	signpost(parent, (base * CFrame.new(3, 0, -6)).Position, rad(0), "Opas Mine – Graben erlaubt!", rgb(255, 210, 140))
	local _ = rng
end

-- Dorfschmuck: Lichterketten, Geschenke, Schlitten, Wegweiser
local function villageDecor(hub: Instance, rng: Random)
	local warm = { rgb(255, 80, 70), rgb(255, 200, 90), rgb(110, 220, 140), rgb(120, 170, 255) }
	stringLights(hub, Vector3.new(-40, 10, -34), Vector3.new(-8, 9, -12), 14, warm)
	stringLights(hub, Vector3.new(40, 10, -34), Vector3.new(8, 9, -12), 14, warm)
	stringLights(hub, Vector3.new(-42, 10, 38), Vector3.new(-8, 9, 14), 14, warm)
	stringLights(hub, Vector3.new(42, 10, 38), Vector3.new(8, 9, 14), 14, warm)
	for _, x in { -8, 8 } do
		for _, z in { -12, 14 } do
			deco(hub, { Size = Vector3.new(0.5, 9.5, 0.5), Position = Vector3.new(x, 4.75, z), Color = WOOD_DARK, Material = Enum.Material.Wood })
		end
	end
	local presentColors = { rgb(140, 30, 36), rgb(30, 80, 60), rgb(40, 50, 110), rgb(110, 90, 40) }
	for i = 1, 9 do
		local a = i / 9 * math.pi * 2 + 0.3
		local r = rng:NextNumber(5.5, 8)
		local size = Vector3.new(rng:NextNumber(1.2, 2.4), rng:NextNumber(1, 2.2), rng:NextNumber(1.2, 2.4))
		present(hub, Vector3.new(math.cos(a) * r, 0, math.sin(a) * r), size, presentColors[(i % #presentColors) + 1], rgb(220, 190, 110), rng:NextNumber(0, 1.5))
	end
	sled(hub, Vector3.new(-16, 0, 18), rad(30))
	sled(hub, Vector3.new(30, 0, -60), rad(-60))
	signpost(hub, Vector3.new(-6, 0, -20), rad(0), "↑ Mine · Schmiede · Tor", rgb(255, 210, 140))
	signpost(hub, Vector3.new(6, 0, 20), rad(180), "↓ Kirche  ·  ← → Scheunen", rgb(255, 210, 140))
	for _ = 1, 8 do
		local side = if rng:NextNumber() < 0.5 then -1 else 1
		local p = Vector3.new(side * rng:NextNumber(20, 70), 0, rng:NextNumber(-60, 70))
		if math.abs(p.X) > 12 then
			if rng:NextNumber() < 0.5 then
				barrel(hub, p)
			else
				crate(hub, CFrame.new(p) * CFrame.Angles(0, rng:NextNumber(0, 1.5), 0), rng:NextNumber(0.7, 1))
			end
		end
	end
end

local function buildHub(map: Folder): (CFrame, ProximityPrompt, Vector3, Vector3, Vector3)
	local hub = Instance.new("Folder")
	hub.Name = "Earth"
	hub.Parent = map
	local rng = Random.new(42)

	-- Boden mit einem Loch, in dem die Mine liegt (die oberste Blockschicht ist das Schneefeld)
	do
		local g = HUB_HALF + 80
		local mmin, mmax = Config.Mine.min, Config.Mine.max
		local function ground(x0: number, x1: number, z0: number, z1: number)
			part(hub, { Name = "Ground", Size = Vector3.new(x1 - x0, 4, z1 - z0), Position = Vector3.new((x0 + x1) / 2, -2, (z0 + z1) / 2), Color = SNOW, Material = Enum.Material.Snow })
		end
		ground(-g, mmin.X, -g, g)
		ground(mmax.X, g, -g, g)
		ground(mmin.X, mmax.X, -g, mmin.Z)
		ground(mmin.X, mmax.X, mmax.Z, g)
	end
	walls(hub, Vector3.zero, HUB_HALF, 80, Config.Mine.bedrock - 30)

	-- Wege aus festgetretenem Schnee
	part(hub, { Size = Vector3.new(10, 0.2, 150), Position = Vector3.new(0, 0.05, 5), Color = rgb(96, 96, 104), Material = Enum.Material.Slate, CanCollide = false })
	-- Umweg zum Tor am Westrand der Mine (das Schneefeld selbst kann löchrig sein)
	part(hub, { Size = Vector3.new(8, 0.2, 120), Position = Vector3.new(-86, 0.05, -112), Color = rgb(96, 96, 104), Material = Enum.Material.Slate, CanCollide = false })
	part(hub, { Size = Vector3.new(90, 0.2, 8), Position = Vector3.new(-45, 0.05, -168), Color = rgb(96, 96, 104), Material = Enum.Material.Slate, CanCollide = false })
	part(hub, { Size = Vector3.new(240, 0.2, 10), Position = Vector3.new(0, 0.05, 0), Color = rgb(96, 96, 104), Material = Enum.Material.Slate, CanCollide = false })
	part(hub, { Size = Vector3.new(8, 0.2, 280), Position = Vector3.new(-90, 0.05, 0), Color = rgb(96, 96, 104), Material = Enum.Material.Slate, CanCollide = false })
	part(hub, { Size = Vector3.new(8, 0.2, 280), Position = Vector3.new(90, 0.05, 0), Color = rgb(96, 96, 104), Material = Enum.Material.Slate, CanCollide = false })

	-- Dorfplatz mit totem Weihnachtsbaum und Lichtkreis
	cyl(hub, Vector3.new(0, 0.15, 0), 0.3, 56, rgb(50, 50, 56), Enum.Material.Cobblestone, { CanCollide = false })
	deadChristmasTree(hub, Vector3.new(0, 0, 0))
	lightCircle(hub, Vector3.new(0, 0, 0), Config.HubSafeRadius, CANDLE)
	local spawn = Instance.new("SpawnLocation")
	spawn.Anchored = true
	spawn.Size = Vector3.new(8, 0.4, 8)
	spawn.CFrame = CFrame.new(0, 0.2, 26)
	spawn.Transparency = 1
	spawn.CanCollide = false
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.Parent = hub
	waystone(hub, Vector3.new(9, 0, -24), "SCHNEEFELD · TOR", rgb(170, 150, 230))
	waystone(hub, Vector3.new(-9, 0, 24), "SCHEUNEN · KIRCHE", rgb(200, 150, 110))

	-- Häuser rund um den Platz
	house(hub, Vector3.new(-46, 0, -40), rad(35), rng)
	house(hub, Vector3.new(46, 0, -40), rad(-35), rng)
	house(hub, Vector3.new(-48, 0, 44), rad(150), rng)
	house(hub, Vector3.new(48, 0, 44), rad(-150), rng)

	-- Schneefeld: klar begrenzt durch einen alten Zaun, etwas heller als der Rest
	local fmin, fmax = Config.SnowfieldMin, Config.SnowfieldMax
	local fc = (fmin + fmax) / 2
	local function fenceLine(a: Vector3, b: Vector3)
		local n = math.floor((b - a).Magnitude / 6)
		for i = 0, n do
			local pt = a:Lerp(b, i / n)
			if rng:NextNumber() < 0.85 then
				deco(hub, { Size = Vector3.new(0.6, 3.6, 0.6), CFrame = CFrame.new(pt + Vector3.new(0, 1.6, 0)) * CFrame.Angles(rad(rng:NextNumber(-8, 8)), 0, rad(rng:NextNumber(-8, 8))), Color = WOOD_DARK, Material = Enum.Material.Wood })
			end
			if i < n and rng:NextNumber() < 0.75 then
				stick(hub, pt + Vector3.new(0, 2.6, 0), a:Lerp(b, (i + 1) / n) + Vector3.new(0, 2.4 + rng:NextNumber(-0.4, 0.4), 0), 0.35, WOOD)
			end
			if rng:NextNumber() < 0.06 then
				crow(hub, pt + Vector3.new(0, 3.4, 0), rng:NextNumber(0, 6))
			end
		end
	end
	fenceLine(Vector3.new(fmin.X, 0, fmin.Z), Vector3.new(fmin.X, 0, fmax.Z))
	fenceLine(Vector3.new(fmax.X, 0, fmin.Z), Vector3.new(fmax.X, 0, fmax.Z))
	fenceLine(Vector3.new(fmin.X, 0, fmax.Z), Vector3.new(-8, 0, fmax.Z))
	fenceLine(Vector3.new(8, 0, fmax.Z), Vector3.new(fmax.X, 0, fmax.Z))
	fenceLine(Vector3.new(fmin.X, 0, fmin.Z), Vector3.new(-12, 0, fmin.Z))
	fenceLine(Vector3.new(12, 0, fmin.Z), Vector3.new(fmax.X, 0, fmin.Z))
	scarecrow(hub, Vector3.new(fmin.X - 6, 0, fc.Z + 10), rad(20))
	scarecrow(hub, Vector3.new(fmax.X + 6, 0, fc.Z - 18), rad(-30))
	for _, pt in { Vector3.new(-8, 0, fmax.Z + 4), Vector3.new(8, 0, fmax.Z + 4), Vector3.new(-12, 0, fmin.Z - 4), Vector3.new(12, 0, fmin.Z - 4) } do
		lantern(hub, pt, CANDLE, 8, true)
	end
	groundMist(hub, fc, 110, rgb(90, 96, 112), 3)

	villageDecor(hub, rng)
	local rampPrompt, rampTop = buildPortal(hub)
	local hubPage = buildChurch(hub, rng)
	pageSpot(hub, hubPage, Quests.Pages[1].id)

	-- Laternen entlang der Wege
	for z = -50, 60, 22 do
		lantern(hub, Vector3.new(7, 0, z), CANDLE, 8, z % 3 == 0)
	end
	for x = -80, 80, 32 do
		if math.abs(x) > 20 then
			lantern(hub, Vector3.new(x, 0, -7), CANDLE, 8, false)
		end
	end

	-- dichter, schwarzer Wald rundherum: hier endet die Welt
	for i = 1, 110 do
		local side = rng:NextInteger(1, 4)
		local t = rng:NextNumber(-HUB_HALF - 30, HUB_HALF + 30)
		local depth = rng:NextNumber(HUB_HALF - 8, HUB_HALF + 50)
		local pos = if side == 1 then Vector3.new(t, 0, -depth) elseif side == 2 then Vector3.new(t, 0, depth) elseif side == 3 then Vector3.new(-depth, 0, t) else Vector3.new(depth, 0, t)
		if (pos - Config.PortalPosition).Magnitude > 26 then
			if i % 3 == 0 then
				deadTree(hub, pos, rng:NextNumber(16, 30), rng)
			else
				darkPine(hub, pos, rng:NextNumber(26, 46), rng)
			end
		end
	end
	for _ = 1, 22 do
		local pos = Vector3.new(rng:NextNumber(-150, 150), 0, rng:NextNumber(-160, 160))
		local nearStuff = math.abs(pos.X) < 70 and pos.Z > -160 and pos.Z < 60 or math.abs(math.abs(pos.X) - 128) < 34
		if not nearStuff then
			deadTree(hub, pos, rng:NextNumber(10, 20), rng)
		end
	end
	for _, pos in { Vector3.new(-100, 0, -150), Vector3.new(100, 0, -150), Vector3.new(0, 0, 60), Vector3.new(-90, 0, 120), Vector3.new(90, 0, 120) } do
		groundMist(hub, pos, 80, rgb(70, 76, 92), 2)
	end

	-- Ankerpunkt für das Schwarze Loch (die Erscheinung baut der Client)
	deco(hub, { Name = "BlackHoleAnchor", Size = Vector3.new(1, 1, 1), Position = Config.BlackHole.position, Transparency = 1, CanCollide = false })

	return CFrame.new(0, 4, 26) * CFrame.Angles(0, 0, 0), rampPrompt, rampTop, Vector3.new(0, 0, 0), hubPage
end

----------------------------------------------------------------------
-- Opas Mine: Terrain-Gestein unter dem Schneefeld (man trägt es Schlag für Schlag ab),
-- darin Erzadern als eigenes Material, unter jeder Schicht eine Höhle mit Monstern
----------------------------------------------------------------------
export type MineInfo = {
	levels: { any },
	surfaceLift: CFrame,
	surfacePrompt: ProximityPrompt,
	forgePrompt: ProximityPrompt,
	forgePos: Vector3,
}

-- Gestein, Erzadern und Höhlenformen ins Terrain schreiben (auch für das Nachwachsen verwendet)
local function fillMineTerrain(rng: Random)
	local M = Config.Mine
	local terrain = workspace.Terrain
	local cx, cz = (M.min.X + M.max.X) / 2, (M.min.Z + M.max.Z) / 2
	local sx, sz = M.max.X - M.min.X, M.max.Z - M.min.Z
	pcall(function()
		terrain:SetMaterialColor(Enum.Material.Snow, rgb(206, 214, 230))
		for _, layer in M.layers do
			terrain:SetMaterialColor(layer.material, layer.color)
		end
		for id, mat in Config.OreTerrain do
			terrain:SetMaterialColor(mat, Config.Ores[id].color)
		end
	end)
	for _, layer in M.layers do
		local top, bottom, floor = layer.top :: number, layer.bottom :: number, layer.floor :: number
		terrain:FillBlock(CFrame.new(cx, (top + bottom) / 2, cz), Vector3.new(sx, layer.thickness, sz), layer.material)
		if layer.topMaterial then
			terrain:FillBlock(CFrame.new(cx, top - 2, cz), Vector3.new(sx, 4, sz), layer.topMaterial)
		end
		-- Höhlendecke mit hängenden Felsnasen, Geröll an den Wänden (nur Deko, außerhalb der Grabzone)
		for _ = 1, 26 do
			local r = rng:NextNumber(2.5, 5)
			terrain:FillBall(Vector3.new(rng:NextNumber(M.min.X + 6, M.max.X - 6), bottom, rng:NextNumber(M.min.Z + 6, M.max.Z - 6)), r, layer.material)
		end
		for _ = 1, 18 do
			local r = rng:NextNumber(3, 6)
			local alongX = rng:NextNumber() < 0.6
			local pos = if alongX
				then Vector3.new(rng:NextNumber(M.min.X + 22, M.max.X - 4), floor, if rng:NextNumber() < 0.5 then M.min.Z else M.max.Z)
				else Vector3.new(if rng:NextNumber() < 0.5 then M.min.X else M.max.X, floor, rng:NextNumber(M.min.Z + 4, M.max.Z - 24))
			terrain:FillBall(pos, r, Enum.Material.Rock)
		end
	end
end
WorldBuilder.FillMineTerrain = fillMineTerrain

local function liftCage(parent: Instance, pos: Vector3, color: Color3, label: string, action: string): ProximityPrompt
	part(parent, { Size = Vector3.new(9, 0.6, 9), Position = pos + Vector3.new(0, 0.3, 0), Color = rgb(60, 44, 30), Material = Enum.Material.WoodPlanks })
	for _, o in { Vector3.new(-4, 0, -4), Vector3.new(4, 0, -4), Vector3.new(-4, 0, 4), Vector3.new(4, 0, 4) } do
		deco(parent, { Size = Vector3.new(0.8, 12, 0.8), Position = pos + o + Vector3.new(0, 6, 0), Color = WOOD_DARK, Material = Enum.Material.Wood })
	end
	deco(parent, { Size = Vector3.new(9.6, 0.8, 9.6), Position = pos + Vector3.new(0, 12.2, 0), Color = rgb(40, 40, 46), Material = Enum.Material.Metal })
	for _, z in { -4, 4 } do
		deco(parent, { Size = Vector3.new(8, 0.3, 0.3), Position = pos + Vector3.new(0, 3.2, z), Color = rgb(90, 90, 96), Material = Enum.Material.Metal })
	end
	local lamp = deco(parent, { Name = "LanternGlass", Size = Vector3.new(1, 1.2, 1), Position = pos + Vector3.new(0, 11.2, 0), Color = color, Material = Enum.Material.Neon, CanCollide = false })
	light(lamp, color, 26, 1.1)
	lamp:SetAttribute("Flicker", true)
	local post = deco(parent, { Size = Vector3.new(1.2, 4, 1.2), Position = pos + Vector3.new(3.4, 2, 3.4), Color = rgb(30, 30, 34), Material = Enum.Material.Metal })
	billboard(post, label, color, UDim2.fromScale(12, 2), 6, 120)
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = action
	prompt.ObjectText = "Förderkorb"
	prompt.HoldDuration = 0.3
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = post
	return prompt
end

local function buildForge(parent: Instance): ProximityPrompt
	local c = Config.ForgePosition
	local f = Instance.new("Folder")
	f.Name = "Schmiede"
	f.Parent = parent
	part(f, { Size = Vector3.new(18, 1, 14), Position = c + Vector3.new(0, 0.5, 0), Color = rgb(50, 50, 56), Material = Enum.Material.Cobblestone })
	-- Rückwand und Esse
	part(f, { Size = Vector3.new(18, 12, 1.5), Position = c + Vector3.new(0, 7, 6.2), Color = rgb(58, 54, 56), Material = Enum.Material.Brick })
	part(f, { Size = Vector3.new(6, 4, 4), Position = c + Vector3.new(-4, 3, 3.6), Color = rgb(44, 42, 44), Material = Enum.Material.Slate })
	local coals = deco(f, { Name = "Coals", Size = Vector3.new(4.6, 0.6, 2.6), Position = c + Vector3.new(-4, 5.2, 3.6), Color = rgb(255, 110, 30), Material = Enum.Material.Neon, CanCollide = false })
	coals:SetAttribute("Flicker", true)
	local fire = light(coals, rgb(255, 130, 50), 30, 2)
	fire.Shadows = true
	local sparks = Instance.new("ParticleEmitter")
	sparks.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparks.Color = ColorSequence.new(rgb(255, 180, 80), rgb(255, 80, 20))
	sparks.LightEmission = 1
	sparks.Size = NumberSequence.new(0.3, 0)
	sparks.Rate = 12
	sparks.Lifetime = NumberRange.new(0.8, 1.6)
	sparks.Speed = NumberRange.new(3, 6)
	sparks.SpreadAngle = Vector2.new(20, 20)
	sparks.EmissionDirection = Enum.NormalId.Top
	sparks.Parent = coals
	part(f, { Size = Vector3.new(4, 14, 3), Position = c + Vector3.new(-4, 14, 5.4), Color = rgb(52, 48, 50), Material = Enum.Material.Brick })
	-- Dach auf vier Pfosten
	for _, o in { Vector3.new(-8.4, 0, -6.2), Vector3.new(8.4, 0, -6.2) } do
		part(f, { Size = Vector3.new(1, 11, 1), Position = c + o + Vector3.new(0, 6, 0), Color = WOOD_DARK, Material = Enum.Material.Wood })
	end
	wedge(f, { Size = Vector3.new(19, 3, 14), CFrame = CFrame.new(c + Vector3.new(0, 13.5, 0)) * CFrame.Angles(0, math.pi, 0), Color = rgb(40, 34, 32), Material = Enum.Material.Slate })
	-- Amboss
	part(f, { Size = Vector3.new(2, 2.4, 2), Position = c + Vector3.new(3, 2.2, 0), Color = rgb(60, 44, 30), Material = Enum.Material.Wood })
	local anvil = part(f, { Name = "Anvil", Size = Vector3.new(4, 1.2, 1.8), Position = c + Vector3.new(3, 4, 0), Color = rgb(36, 36, 40), Material = Enum.Material.Metal })
	wedge(f, { Size = Vector3.new(1.8, 1.2, 1.6), CFrame = CFrame.new(c + Vector3.new(5.8, 4, 0)) * CFrame.Angles(0, math.rad(-90), 0), Color = rgb(36, 36, 40), Material = Enum.Material.Metal })
	-- Waffen an der Wand (ohne Klingen)
	for i, col in { rgb(214, 120, 64), rgb(176, 176, 188), rgb(255, 204, 64) } do
		deco(f, { Size = Vector3.new(0.4, 6, 0.4), CFrame = CFrame.new(c + Vector3.new(2 + i * 1.6, 6, 5.2)) * CFrame.Angles(0, 0, math.rad(8)), Color = WOOD, Material = Enum.Material.Wood })
		deco(f, { Size = Vector3.new(1.2, 1.2, 1.2), Position = c + Vector3.new(2.4 + i * 1.6, 9.2, 5.2), Color = col, Material = Enum.Material.Metal })
	end
	billboard(anvil, "SCHMIEDE", rgb(255, 170, 90), UDim2.fromScale(14, 2.2), 8, 220)
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Schmieden"
	prompt.ObjectText = "Amboss"
	prompt.HoldDuration = 0.2
	prompt.MaxActivationDistance = 14
	prompt.RequiresLineOfSight = false
	prompt.Parent = anvil
	return prompt
end

local function buildMine(map: Folder, hub: Instance): MineInfo
	local M = Config.Mine
	local folder = Instance.new("Folder")
	folder.Name = "Mine"
	folder.Parent = map
	local rng = Random.new(1905)
	local cx, cz = (M.min.X + M.max.X) / 2, (M.min.Z + M.max.Z) / 2
	local halfX, halfZ = (M.max.X - M.min.X) / 2, (M.max.Z - M.min.Z) / 2
	fillMineTerrain(rng)

	-- Felswände rundherum und Grundgestein
	local bed = M.bedrock :: number
	local depth = -4 - bed + 8
	local wallY = -4 - depth / 2
	local rock = rgb(40, 38, 42)
	for _, d in { Vector3.xAxis, -Vector3.xAxis, Vector3.zAxis, -Vector3.zAxis } do
		part(folder, {
			Name = "MineWall",
			Size = if d.X ~= 0 then Vector3.new(8, depth, halfZ * 2 + 16) else Vector3.new(halfX * 2 + 16, depth, 8),
			Position = Vector3.new(cx, wallY, cz) + Vector3.new(d.X * (halfX + 4), 0, d.Z * (halfZ + 4)),
			Color = rock,
			Material = Enum.Material.Rock,
		})
	end
	part(folder, { Name = "Bedrock", Size = Vector3.new(halfX * 2 + 16, 8, halfZ * 2 + 16), Position = Vector3.new(cx, bed - 4, cz), Color = rgb(22, 20, 26), Material = Enum.Material.Basalt })

	-- Höhlen: Stützbalken, Grubenlampen, Kristalle, Förderkorb mit Lichtkreis
	local levels = {}
	local liftXZ = Vector3.new(M.min.X + 9, 0, M.max.Z - 9)
	for k, layer in M.layers do
		local floor = layer.floor :: number
		local ceil = layer.bottom :: number
		local h = ceil - floor
		local cave = Instance.new("Folder")
		cave.Name = "Cavern" .. k
		cave.Parent = folder
		for i = 0, 6 do
			local x = M.min.X + 6 + i * ((halfX * 2 - 12) / 6)
			for _, z in { M.min.Z + 1, M.max.Z - 1 } do
				deco(cave, { Size = Vector3.new(1.2, h, 1.2), Position = Vector3.new(x, floor + h / 2, z), Color = WOOD_DARK, Material = Enum.Material.Wood })
				deco(cave, { Size = Vector3.new(1, 1, 6), Position = Vector3.new(x, ceil - 0.6, z + (if z < cz then 3 else -3)), Color = WOOD_DARK, Material = Enum.Material.Wood })
			end
			if i % 2 == 1 then
				for _, z in { M.min.Z + 2.2, M.max.Z - 2.2 } do
					local glass = deco(cave, { Name = "LanternGlass", Size = Vector3.new(0.9, 1.2, 0.9), Position = Vector3.new(x, floor + h * 0.6, z), Color = layer.light, Material = Enum.Material.Neon, Transparency = 0.2, CanCollide = false })
					local l = light(glass, layer.light, 38, 1.5)
					l.Shadows = false
					if i == 3 then
						glass:SetAttribute("Flicker", true)
					end
				end
			end
		end
		for _ = 1, 5 do
			local p = Vector3.new(rng:NextNumber(M.min.X + 8, M.max.X - 8), floor, if rng:NextNumber() < 0.5 then M.min.Z + 4 else M.max.Z - 4)
			crystalCluster(cave, p, rng:NextNumber(3, 6), rng, layer.light, true)
		end
		-- Hängelampen an Ketten über der Höhlenmitte, damit man Monster früh sieht
		for ix = -1, 1 do
			for iz = -1, 1, 2 do
				local pos = Vector3.new(cx + ix * halfX * 0.55, ceil - 5, cz + iz * halfZ * 0.4)
				deco(cave, { Size = Vector3.new(0.15, 4.4, 0.15), Position = pos + Vector3.new(0, 2.8, 0), Color = rgb(30, 30, 32), Material = Enum.Material.Metal, CanCollide = false })
				deco(cave, { Size = Vector3.new(1.4, 0.25, 1.4), Position = pos + Vector3.new(0, 0.85, 0), Color = rgb(30, 30, 32), Material = Enum.Material.Metal, CanCollide = false })
				local glass = deco(cave, { Name = "LanternGlass", Size = Vector3.new(0.9, 1.3, 0.9), Position = pos, Color = CANDLE, Material = Enum.Material.Neon, Transparency = 0.2, CanCollide = false })
				local l = light(glass, CANDLE, 34, 1.2)
				l.Shadows = false
			end
		end
		decorateCavern(cave, k, layer, floor, ceil, rng)
		local liftPos = Vector3.new(liftXZ.X, floor, liftXZ.Z)
		lightCircle(cave, liftPos, 9, CANDLE)
		local prompt = liftCage(cave, liftPos, layer.light, "FÖRDERKORB · " .. string.upper(layer.cavern), "Nach oben")
		levels[k] = {
			index = 100 + k,
			depth = k,
			def = { name = layer.cavern, enemies = layer.enemies, boss = layer.boss, secrets = layer.secrets, maxEnemies = layer.maxEnemies, accentColor = layer.light },
			center = Vector3.new(cx, floor, cz),
			radius = math.min(halfX, halfZ),
			halfX = halfX - 9,
			halfZ = halfZ - 9,
			ceiling = ceil,
			safe = liftPos,
			safeR = 9,
			liftLanding = CFrame.new(liftPos + Vector3.new(0, 4, -6)),
			arena = Vector3.new(cx + halfX * 0.4, floor, cz - halfZ * 0.3),
			prompt = prompt,
			mine = true,
		}
	end

	local surfacePos = Vector3.new(M.min.X - 10, 0, M.max.Z + 6)
	local surfacePrompt = liftCage(hub, surfacePos, CANDLE, "FÖRDERKORB · IN DIE TIEFE", "Hinunterfahren")
	minersHut(hub, surfacePos + Vector3.new(-12, 0, 6), rng)
	local forgePrompt = buildForge(hub)
	return {
		levels = levels,
		surfaceLift = CFrame.new(surfacePos + Vector3.new(0, 4, 7)),
		surfacePrompt = surfacePrompt,
		forgePrompt = forgePrompt,
		forgePos = Config.ForgePosition,
	}
end

-- Scheunen-Grundstücke: vier links, vier rechts vom Dorf. -Z des CFrames zeigt zum Weg.
local function buildPlots(map: Folder): { CFrame }
	local origins = {}
	for _, x in { -128, 128 } do
		for _, z in { -84, -28, 28, 84 } do
			local pos = Vector3.new(x, 0, z)
			table.insert(origins, CFrame.lookAt(pos, Vector3.new(0, 0, z)))
		end
	end
	return origins
end

----------------------------------------------------------------------
-- Dimensionen
----------------------------------------------------------------------
-- zufälliger Punkt auf der Fläche, nicht im Lichtkreis, nicht im Wächter-Lager
local function scatter(c: Vector3, r: number, rng: Random, minD: number?): Vector3
	for _ = 1, 20 do
		local p = c + Vector3.new(rng:NextNumber(-r + 14, r - 14), 0, rng:NextNumber(-r + 14, r - 14))
		local nearSafe = (p - (c + Vector3.new(0, 0, r * 0.78))).Magnitude < 34
		local nearLair = (p - (c + Vector3.new(0, 0, -r * 0.55))).Magnitude < 30
		if not nearSafe and not nearLair and (p - c).Magnitude >= (minD or 0) then
			return p
		end
	end
	return c + Vector3.new(r * 0.5, 0, 0)
end

type Theme = { border: (Folder, Vector3, Random) -> (), fill: (Folder, Vector3, number, Random) -> (), mist: Color3, safe: Color3 }

local THEMES: { Theme } = {
	-- 1 · Frostmond: gefrorene Stille, Eisnadeln, tote Tannen unter Raureif
	{
		mist = rgb(120, 150, 190),
		safe = rgb(160, 220, 255),
		border = function(f, p, rng)
			if rng:NextNumber() < 0.5 then
				darkPine(f, p, rng:NextNumber(30, 50), rng)
			else
				local h = rng:NextNumber(18, 40)
				deco(f, { Size = Vector3.new(5, h, 5), CFrame = CFrame.new(p + Vector3.new(0, h * 0.4, 0)) * CFrame.Angles(rad(rng:NextNumber(-12, 12)), rad(45), rad(rng:NextNumber(-12, 12))), Color = rgb(120, 170, 200), Material = Enum.Material.Glass, Transparency = 0.25 })
			end
		end,
		fill = function(f, c, r, rng)
			for i = 1, 12 do
				crystalCluster(f, scatter(c, r, rng), rng:NextNumber(6, 14), rng, nil, i % 4 == 0)
			end
			for _ = 1, 16 do
				local p = scatter(c, r, rng)
				if rng:NextNumber() < 0.5 then
					deadTree(f, p, rng:NextNumber(12, 22), rng)
				else
					darkPine(f, p, rng:NextNumber(14, 26), rng)
				end
			end
			-- gefrorene Bögen
			for _ = 1, 3 do
				local p = scatter(c, r, rng, 30)
				local yaw = rng:NextNumber(0, math.pi)
				for k = 0, 8 do
					local t = k / 8 * math.pi
					deco(f, { Size = Vector3.new(2.4, 4, 2.4), CFrame = CFrame.new(p) * CFrame.Angles(0, yaw, 0) * CFrame.new(math.cos(t) * 9, math.sin(t) * 11, 0) * CFrame.Angles(0, 0, t), Color = rgb(150, 190, 215), Material = Enum.Material.Ice, Transparency = 0.2 })
				end
			end
			local floaters = Instance.new("Folder")
			floaters.Name = "Floaters"
			floaters.Parent = f
			for _ = 1, 14 do
				local p = scatter(c, r, rng) + Vector3.new(0, rng:NextNumber(12, 28), 0)
				deco(floaters, { Size = Vector3.new(1, rng:NextNumber(2.5, 5), 1), CFrame = CFrame.new(p) * CFrame.Angles(rng:NextNumber(0, 3), rng:NextNumber(0, 3), 0), Color = rgb(120, 200, 230), Material = Enum.Material.Neon, Transparency = 0.35, CanCollide = false })
			end
		end,
	},
	-- 2 · Lebkuchenland: süß und falsch. Riesige Zuckerstangen, verlassene Lebkuchenhäuser, Schokosümpfe
	{
		mist = rgb(140, 90, 100),
		safe = rgb(255, 180, 200),
		border = function(f, p, rng)
			local h = rng:NextNumber(16, 34)
			local segs = math.floor(h / 2.4)
			for k = 0, segs - 1 do
				deco(f, { Shape = Enum.PartType.Cylinder, Size = Vector3.new(2.4, 2.4, 2.4), CFrame = CFrame.new(p + Vector3.new(0, 1.2 + k * 2.4, 0)) * CFrame.Angles(0, 0, rad(90)), Color = if k % 2 == 0 then rgb(130, 20, 30) else rgb(190, 180, 170) })
			end
		end,
		fill = function(f, c, r, rng)
			for _ = 1, 5 do
				local p = scatter(c, r, rng, 30)
				local yaw = rng:NextNumber(0, 6.28)
				local cf = CFrame.new(p) * CFrame.Angles(0, yaw, rad(rng:NextNumber(-4, 4)))
				part(f, { Size = Vector3.new(14, 10, 12), CFrame = cf * CFrame.new(0, 5, 0), Color = rgb(110, 62, 30), Material = Enum.Material.Sand })
				for _, s in { -1, 1 } do
					wedge(f, { Size = Vector3.new(15, 7, 6.6), CFrame = cf * CFrame.new(0, 13.5, s * 3.1) * CFrame.Angles(0, if s > 0 then rad(180) else 0, 0), Color = rgb(200, 190, 180), Material = Enum.Material.SmoothPlastic })
				end
				deco(f, { Size = Vector3.new(3, 5, 0.3), CFrame = cf * CFrame.new(0, 2.5, -6.1), Color = rgb(10, 4, 4) })
				local win = deco(f, { Size = Vector3.new(2.2, 2.2, 0.2), CFrame = cf * CFrame.new(4, 6, -6.1), Color = rgb(255, 120, 60), Material = Enum.Material.Neon, Transparency = 0.3 })
				win:SetAttribute("Flicker", true)
				light(win, rgb(255, 120, 60), 12, 0.6)
			end
			local gum = { rgb(160, 60, 90), rgb(70, 130, 110), rgb(170, 120, 60), rgb(110, 80, 160) }
			for i = 1, 14 do
				local p = scatter(c, r, rng)
				local sz = rng:NextNumber(4, 8)
				deco(f, { Shape = Enum.PartType.Ball, Size = Vector3.new(sz, sz, sz), Position = p + Vector3.new(0, sz * 0.25, 0), Color = gum[i % #gum + 1], Material = Enum.Material.Glass, Transparency = 0.2 })
			end
			for _ = 1, 5 do
				local p = scatter(c, r, rng)
				local sz = rng:NextNumber(14, 24)
				cyl(f, p + Vector3.new(0, 0.2, 0), 0.3, sz, rgb(44, 22, 14), Enum.Material.Glass, { Reflectance = 0.2, CanCollide = false })
			end
			for _ = 1, 10 do
				deadTree(f, scatter(c, r, rng), rng:NextNumber(10, 18), rng)
			end
		end,
	},
	-- 3 · Krampusland: Vulkan, Basalt, Lava, brennende Glocken
	{
		mist = rgb(90, 40, 30),
		safe = rgb(255, 170, 90),
		border = function(f, p, rng)
			local h = rng:NextNumber(20, 44)
			wedge(f, { Size = Vector3.new(rng:NextNumber(8, 14), h, rng:NextNumber(8, 14)), CFrame = CFrame.new(p + Vector3.new(0, h / 2 - 1, 0)) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0), Color = rgb(30, 22, 24), Material = Enum.Material.Basalt })
		end,
		fill = function(f, c, r, rng)
			for _ = 1, 16 do
				local p = scatter(c, r, rng)
				local h = rng:NextNumber(8, 20)
				wedge(f, { Size = Vector3.new(rng:NextNumber(3, 6), h, rng:NextNumber(4, 8)), CFrame = CFrame.new(p + Vector3.new(0, h / 2 - 1, 0)) * CFrame.Angles(0, rng:NextNumber(0, 6.28), rad(rng:NextNumber(-10, 10))), Color = rgb(34, 26, 28), Material = Enum.Material.Basalt })
			end
			for _ = 1, 6 do
				local p = scatter(c, r, rng)
				local sz = rng:NextNumber(10, 18)
				local lava = cyl(f, p + Vector3.new(0, 0.2, 0), 0.4, sz, rgb(230, 80, 20), Enum.Material.Neon, { CanCollide = false })
				light(lava, rgb(255, 100, 40), sz * 1.3, 1.4)
				local smoke = Instance.new("Smoke")
				smoke.Color = rgb(30, 24, 24)
				smoke.Opacity = 0.2
				smoke.RiseVelocity = 4
				smoke.Size = 6
				smoke.Parent = lava
			end
			for _ = 1, 5 do
				local p = scatter(c, r, rng)
				deco(f, { Size = Vector3.new(1, 14, 1), Position = p + Vector3.new(0, 7, 0), Color = rgb(14, 12, 12), Material = Enum.Material.Metal })
				deco(f, { Size = Vector3.new(8, 1, 1), Position = p + Vector3.new(0, 14, 0), Color = rgb(14, 12, 12), Material = Enum.Material.Metal })
				local bell = cyl(f, p + Vector3.new(0, 11.4, 0), 4, 4, rgb(150, 110, 40), Enum.Material.Foil, { CanCollide = false })
				local fire = Instance.new("Fire")
				fire.Size = 5
				fire.Heat = 9
				fire.Color = rgb(255, 90, 30)
				fire.SecondaryColor = rgb(255, 200, 90)
				fire.Parent = bell
			end
			for _ = 1, 8 do
				deadTree(f, scatter(c, r, rng), rng:NextNumber(10, 18), rng)
			end
		end,
	},
	-- 4 · Schwarzer Nordpol: riesig, still, unter dem Schlund. Obsidian-Dornen, Leere-Risse, versunkene Kugeln
	{
		mist = rgb(50, 30, 80),
		safe = rgb(200, 160, 255),
		border = function(f, p, rng)
			local h = rng:NextNumber(40, 80)
			deco(f, { Size = Vector3.new(7, h, 7), CFrame = CFrame.new(p + Vector3.new(0, h * 0.42, 0)) * CFrame.Angles(rad(rng:NextNumber(-14, 14)), rad(45), rad(rng:NextNumber(-14, 14))), Color = rgb(14, 10, 22), Material = Enum.Material.Glass, Reflectance = 0.3 })
		end,
		fill = function(f, c, r, rng)
			for _ = 1, 12 do
				local p = scatter(c, r, rng)
				local h = rng:NextNumber(10, 24)
				deco(f, { Size = Vector3.new(4, h, 4), CFrame = CFrame.new(p + Vector3.new(0, h * 0.4, 0)) * CFrame.Angles(rad(rng:NextNumber(-20, 20)), rad(45), rad(rng:NextNumber(-20, 20))), Color = rgb(20, 14, 30), Material = Enum.Material.Basalt })
			end
			for _ = 1, 7 do
				local p = scatter(c, r, rng) + Vector3.new(0, rng:NextNumber(6, 14), 0)
				local rift = deco(f, { Size = Vector3.new(0.4, rng:NextNumber(8, 16), 2.4), CFrame = CFrame.new(p) * CFrame.Angles(0, rng:NextNumber(0, 6.28), rad(rng:NextNumber(-15, 15))), Color = PAL.Nebula, Material = Enum.Material.Neon, CanCollide = false })
				light(rift, PAL.Nebula, 20, 1.2)
			end
			for i = 1, 4 do
				local p = scatter(c, r, rng, 40)
				local sz = rng:NextNumber(14, 22)
				deco(f, { Shape = Enum.PartType.Ball, Size = Vector3.new(sz, sz, sz), Position = p + Vector3.new(0, sz * 0.15, 0), Color = if i % 2 == 0 then rgb(60, 16, 34) else rgb(34, 20, 70), Material = Enum.Material.Foil })
			end
			for _ = 1, 10 do
				deadTree(f, scatter(c, r, rng), rng:NextNumber(14, 26), rng)
			end
		end,
	},
}

local function buildPlanet(map: Folder, index: number, def: Config.PlanetDef): PlanetInfo
	local folder = Instance.new("Folder")
	folder.Name = "Planet_" .. index
	folder.Parent = map
	local rng = Random.new(index * 1000)
	local c = def.position
	local r = def.radius
	local theme = THEMES[index]

	part(folder, { Name = "Surface", Size = Vector3.new(r * 2 + 120, 4, r * 2 + 120), Position = c - Vector3.new(0, 2, 0), Color = def.groundColor, Material = def.groundMaterial })
	walls(folder, c, r, 90)
	-- dichter Rand: die Fläche endet in einer Wand aus Silhouetten
	for side = 0, 3 do
		for t = -r - 20, r + 20, 9 do
			local depth = r + rng:NextNumber(2, 30)
			local p = if side == 0 then c + Vector3.new(t, 0, -depth) elseif side == 1 then c + Vector3.new(t, 0, depth) elseif side == 2 then c + Vector3.new(-depth, 0, t) else c + Vector3.new(depth, 0, t)
			theme.border(folder, p, rng)
		end
	end
	theme.fill(folder, c, r, rng)
	for gx = -1, 1 do
		for gz = -1, 1 do
			groundMist(folder, c + Vector3.new(gx * r * 0.62, 0, gz * r * 0.62), r * 0.7, theme.mist, 2)
		end
	end

	-- Lichtkreis (sicherer Ort) am Landeplatz, Heimweg-Portal dahinter
	local safe = c + Vector3.new(0, 0, r * 0.78)
	lightCircle(folder, safe, Config.Photo.safeRadius, theme.safe)
	local portalPos = c + Vector3.new(0, 0, r * 0.78 + Config.Photo.safeRadius + 6)
	for _, s in { -1, 1 } do
		part(folder, { Size = Vector3.new(2.4, 16, 2.4), Position = portalPos + Vector3.new(s * 6.5, 8, 0), Color = rgb(36, 36, 42), Material = Enum.Material.Slate })
	end
	part(folder, { Size = Vector3.new(16, 2.4, 2.4), Position = portalPos + Vector3.new(0, 16, 0), Color = rgb(36, 36, 42), Material = Enum.Material.Slate })
	local portal = part(folder, { Name = "HomePortal", Size = Vector3.new(10.6, 14, 0.6), Position = portalPos + Vector3.new(0, 8, 0), Color = theme.safe, Material = Enum.Material.Neon, Transparency = 0.45, CanCollide = false })
	billboard(portal, "HEIMWEG", PAL.Ice, UDim2.fromScale(12, 2), 10, 200)
	local portalPrompt = Instance.new("ProximityPrompt")
	portalPrompt.ActionText = "Zurück nach Frosthain"
	portalPrompt.ObjectText = "Heimweg"
	portalPrompt.HoldDuration = 0.5
	portalPrompt.MaxActivationDistance = 12
	portalPrompt.RequiresLineOfSight = false
	portalPrompt.Parent = portal

	-- Wächter-Lager: so weit vom Lichtkreis entfernt wie möglich
	local arena = c + Vector3.new(0, 0, -r * 0.55)
	cyl(folder, arena + Vector3.new(0, 0.15, 0), 0.3, 56, def.planetColor:Lerp(rgb(0, 0, 0), 0.5), Enum.Material.Slate, { CanCollide = false })
	for i = 0, 7 do
		local a = i / 8 * math.pi * 2
		local p = arena + Vector3.new(math.cos(a) * 28, 0, math.sin(a) * 28)
		part(folder, { Size = Vector3.new(3, 14 + (i % 3) * 3, 3), CFrame = CFrame.new(p + Vector3.new(0, 7, 0)) * CFrame.Angles(rad(rng:NextNumber(-8, 8)), 0, rad(rng:NextNumber(-8, 8))), Color = rgb(30, 28, 34), Material = Enum.Material.Basalt })
		if i % 2 == 0 then
			local flame = deco(folder, { Size = Vector3.new(1.4, 1.4, 1.4), Position = p + Vector3.new(0, 16, 0), Color = def.accentColor, Material = Enum.Material.Neon, CanCollide = false })
			flame:SetAttribute("Flicker", true)
			light(flame, def.accentColor, 22, 1.2)
		end
	end

	-- Versteckter Schatz und Tagebuchseite in gegenüberliegenden Ecken
	local sx = if index % 2 == 0 then 1 else -1
	local treasure = c + Vector3.new(sx * (r - 18), 0, -r * 0.2)
	for k = 0, 2 do
		part(folder, { Size = Vector3.new(7 - k, 6 - k, 4), CFrame = CFrame.new(treasure + Vector3.new((k - 1) * 4, 3 - k * 0.5, -4)) * CFrame.Angles(0, rng:NextNumber(0, 1), 0), Color = def.groundColor:Lerp(rgb(0, 0, 0), 0.4), Material = Enum.Material.Rock })
	end
	local page = c + Vector3.new(-sx * (r - 16), 0, -r + 18)
	pageSpot(folder, page, Quests.Pages[index + 1].id)

	return {
		index = index,
		def = def,
		folder = folder,
		center = c,
		radius = r,
		landing = CFrame.new(safe + Vector3.new(0, 4, 0)) * CFrame.Angles(0, 0, 0),
		safe = safe,
		portalPrompt = portalPrompt,
		arena = arena,
		treasure = treasure,
		page = page,
	}
end

function WorldBuilder.Build(): World
	setupLighting()
	local map = Instance.new("Folder")
	map.Name = "Map"
	map.Parent = workspace

	local hubSpawn, rampPrompt, rampTop, hubSafe, hubPage = buildHub(map)
	local mine = buildMine(map, map:FindFirstChild("Earth") :: Instance)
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
		hubSafe = hubSafe,
		hubPage = hubPage,
		map = map,
		mine = mine,
	}
end

return WorldBuilder
