--!strict
-- WorldService: die Welt Verdantia.
--   Gelände: Höhenkarte aus Rauschen (Wälder, Lichtungen, Fluss, Hügel mit Höhle, Randgebirge) -> Terrain-Voxel.
--   Atmosphäre: Future-Licht, Nebel, Wolken, Bloom, Sonnenstrahlen; Tag-Nacht-Zyklus; Wetter (klar/Nebel/Regen).
--   Orte: Lager der Wanderer (Safezone, Start), zwei Ruinenfelder, Höhle im Hügel.
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Models = require(ReplicatedStorage.Shared.Models)

local WorldService = {}

local W = Config.World
local HALF = W.halfSize
local SEED = W.seed
local terrain = workspace.Terrain
local worldFolder: Folder
local rng = Random.new(SEED)
local rgb = Color3.fromRGB
local rad = math.rad

-- Orte (in Weltkoordinaten, Y kommt aus der Höhenkarte)
local HILL = Vector3.new(170, 0, -170)
local CAVE_ENTRANCE = Vector3.new(100, 0, -118)
local CAVE_CHAMBER = Vector3.new(176, 0, -178)
local RUINS = { Vector3.new(-205, 0, -110), Vector3.new(55, 0, -235) }

local function smooth(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

local function riverZ(x: number): number
	return 92 + 38 * math.sin(x / 70) + 12 * math.sin(x / 23 + 1.3)
end

-- nächster Uferpunkt (für den Leitpfeil "Trinken")
function WorldService.RiverPoint(x: number): Vector3
	local z = riverZ(x)
	return Vector3.new(x, WorldService.HeightAt(x, z), z)
end

function WorldService.RiverDistance(x: number, z: number): number
	return math.abs(z - riverZ(x))
end

-- Geländehöhe (Oberkante) an einer Stelle – deterministisch, auch für Platzierung ohne Raycasts
function WorldService.HeightAt(x: number, z: number): number
	local h = 12 + 13 * math.noise(x / 190, z / 190, SEED * 0.001) + 6 * math.noise(x / 64, z / 64, 3.7) + 1.8 * math.noise(x / 19, z / 19, 9.1)
	-- großer Hügel mit Höhle
	local dh = (Vector3.new(x, 0, z) - HILL).Magnitude
	h += 46 * math.exp(-(dh * dh) / (105 * 105))
	-- Lager: flach
	local dc = math.sqrt(x * x + z * z)
	h = h + (13 - h) * (1 - smooth((dc - 50) / 40))
	-- Ruinen: etwas eingeebnet
	for _, r in RUINS do
		local dr = (Vector3.new(x, 0, z) - r).Magnitude
		h = h + (14 - h) * 0.6 * (1 - smooth((dr - 26) / 20))
	end
	-- Fluss
	local dRiver = WorldService.RiverDistance(x, z)
	if dRiver < 26 then
		h = h + (-4 - h) * (1 - smooth((dRiver - 9) / 17))
	end
	-- Randgebirge
	local edge = math.max(math.abs(x), math.abs(z)) - (HALF - 50)
	if edge > 0 then
		h += (edge / 40) ^ 2 * 55
	end
	return h
end

function WorldService.Biome(x: number, z: number): string
	local dc = math.sqrt(x * x + z * z)
	if dc < W.safeRadius + 10 then
		return "camp"
	end
	for _, r in RUINS do
		if (Vector3.new(x, 0, z) - r).Magnitude < 40 then
			return "ruins"
		end
	end
	if (Vector3.new(x, 0, z) - HILL).Magnitude < 120 then
		return "hills"
	end
	if WorldService.RiverDistance(x, z) < 14 then
		return "river"
	end
	if math.max(math.abs(x), math.abs(z)) > HALF - 45 then
		return "edge"
	end
	if dc < 140 or math.noise(x / 130 + 40, z / 130, 1.1) < -0.12 then
		return "meadow"
	end
	return "forest"
end

function WorldService.InSafe(pos: Vector3): boolean
	return math.sqrt(pos.X * pos.X + pos.Z * pos.Z) < W.safeRadius
end

function WorldService.InWater(pos: Vector3): boolean
	if WorldService.RiverDistance(pos.X, pos.Z) < 15 and pos.Y < W.waterLevel + 3.5 then
		return true
	end
	-- echte Voxel-Prüfung (Wasser kann auch woanders sein)
	local ok, isWater = pcall(function()
		local p = Vector3.new(math.floor(pos.X / 4) * 4, math.floor((pos.Y - 2) / 4) * 4, math.floor(pos.Z / 4) * 4)
		local mats = terrain:ReadVoxels(Region3.new(p, p + Vector3.new(4, 4, 4)), 4)
		return mats[1][1][1] == Enum.Material.Water
	end)
	return ok and isWater == true
end

----------------------------------------------------------------------
-- Gelände
----------------------------------------------------------------------
local function topMaterial(x: number, z: number, h: number): Enum.Material
	local slope = math.max(math.abs(WorldService.HeightAt(x + 4, z) - h), math.abs(WorldService.HeightAt(x, z + 4) - h)) / 4
	local biome = WorldService.Biome(x, z)
	if slope > 0.9 or biome == "edge" and h > 30 then
		return Enum.Material.Rock
	end
	if WorldService.RiverDistance(x, z) < 20 then
		return if h < W.waterLevel + 1.5 then Enum.Material.Mud else Enum.Material.Sand
	end
	if biome == "camp" then
		return if math.noise(x / 9, z / 9) > 0.15 then Enum.Material.Ground else Enum.Material.Grass
	elseif biome == "hills" then
		return if slope > 0.55 then Enum.Material.Rock elseif math.noise(x / 14, z / 14, 2) > 0.2 then Enum.Material.Ground else Enum.Material.Grass
	elseif biome == "ruins" then
		return if math.noise(x / 7, z / 7, 4) > 0 then Enum.Material.Ground else Enum.Material.LeafyGrass
	elseif biome == "forest" then
		return Enum.Material.LeafyGrass
	end
	return Enum.Material.Grass
end

local function buildTerrain()
	terrain:Clear()
	local V = 4
	local yMin = -28
	local chunk = 64
	for cx = -HALF, HALF - chunk, chunk do
		for cz = -HALF, HALF - chunk, chunk do
			local n = chunk // V
			local heights = {}
			local topMats = {}
			local maxH = W.waterLevel
			for ix = 1, n do
				heights[ix] = {}
				topMats[ix] = {}
				for iz = 1, n do
					local x, z = cx + (ix - 0.5) * V, cz + (iz - 0.5) * V
					local h = WorldService.HeightAt(x, z)
					heights[ix][iz] = h
					topMats[ix][iz] = topMaterial(x, z, h)
					maxH = math.max(maxH, h)
				end
			end
			local yTop = math.ceil((maxH + 4) / V) * V
			local ny = (yTop - yMin) // V
			local mats, occs = {}, {}
			for ix = 1, n do
				mats[ix], occs[ix] = {}, {}
				for iy = 1, ny do
					mats[ix][iy], occs[ix][iy] = {}, {}
					local y0 = yMin + (iy - 1) * V
					for iz = 1, n do
						local h = heights[ix][iz]
						local fill = math.clamp((h - y0) / V, 0, 1)
						if fill > 0 then
							mats[ix][iy][iz] = if h - y0 > 7 then (if y0 < h - 14 then Enum.Material.Rock else Enum.Material.Ground) else topMats[ix][iz]
							occs[ix][iy][iz] = fill
						elseif y0 < W.waterLevel then
							mats[ix][iy][iz] = Enum.Material.Water
							occs[ix][iy][iz] = math.clamp((W.waterLevel - y0) / V, 0, 1)
						else
							mats[ix][iy][iz] = Enum.Material.Air
							occs[ix][iy][iz] = 0
						end
					end
				end
			end
			local region = Region3.new(Vector3.new(cx, yMin, cz), Vector3.new(cx + chunk, yTop, cz + chunk))
			terrain:WriteVoxels(region, V, mats, occs)
		end
	end
	-- Höhle: Tunnel vom Hang in eine Kammer tief im Hügel
	local entranceY = WorldService.HeightAt(CAVE_ENTRANCE.X, CAVE_ENTRANCE.Z) + 3
	local chamberY = entranceY - 2
	local steps = 22
	for i = 0, steps do
		local t = i / steps
		local p = CAVE_ENTRANCE:Lerp(CAVE_CHAMBER, t)
		local y = entranceY + (chamberY - entranceY) * t + math.sin(t * math.pi) * 3
		terrain:FillBall(Vector3.new(p.X, y, p.Z), 7.5 + math.sin(t * 9) * 0.8, Enum.Material.Air)
	end
	terrain:FillBall(Vector3.new(CAVE_CHAMBER.X, chamberY + 4, CAVE_CHAMBER.Z), 15, Enum.Material.Air)
	-- Höhlenboden glätten
	terrain:FillBlock(CFrame.new(CAVE_CHAMBER.X, chamberY - 9, CAVE_CHAMBER.Z), Vector3.new(30, 4, 30), Enum.Material.Slate)
	WorldService.CaveFloorY = chamberY - 7
	WorldService.CaveChamber = Vector3.new(CAVE_CHAMBER.X, chamberY - 7, CAVE_CHAMBER.Z)
	WorldService.CaveEntrance = Vector3.new(CAVE_ENTRANCE.X, entranceY - 4, CAVE_ENTRANCE.Z)
	-- Terrainfarben (natürlicher, satter)
	pcall(function()
		terrain:SetMaterialColor(Enum.Material.Grass, rgb(92, 128, 62))
		terrain:SetMaterialColor(Enum.Material.LeafyGrass, rgb(70, 104, 52))
		terrain:SetMaterialColor(Enum.Material.Ground, rgb(96, 78, 58))
		terrain:SetMaterialColor(Enum.Material.Mud, rgb(70, 58, 44))
		terrain:SetMaterialColor(Enum.Material.Rock, rgb(104, 102, 98))
		terrain:SetMaterialColor(Enum.Material.Sand, rgb(160, 146, 112))
	end)
	terrain.WaterColor = rgb(40, 92, 88)
	terrain.WaterTransparency = 0.6
	terrain.WaterReflectance = 0.6
	terrain.WaterWaveSize = 0.12
	terrain.WaterWaveSpeed = 8
	terrain.Decoration = true -- animiertes Gras
end

----------------------------------------------------------------------
-- Licht und Atmosphäre
----------------------------------------------------------------------
local atmosphere: Atmosphere
local function buildLighting()
	for _, c in Lighting:GetChildren() do
		c:Destroy()
	end
	Lighting.Brightness = 2.4
	Lighting.Ambient = rgb(40, 46, 44)
	Lighting.OutdoorAmbient = rgb(108, 116, 106)
	Lighting.ColorShift_Top = rgb(255, 236, 205)
	Lighting.ColorShift_Bottom = rgb(40, 60, 50)
	Lighting.EnvironmentDiffuseScale = 1
	Lighting.EnvironmentSpecularScale = 1
	Lighting.ExposureCompensation = 0.1
	Lighting.ClockTime = 9
	Lighting.GeographicLatitude = 35
	atmosphere = Instance.new("Atmosphere")
	atmosphere.Density = 0.34
	atmosphere.Offset = 0.12
	atmosphere.Color = rgb(196, 214, 200)
	atmosphere.Decay = rgb(92, 112, 96)
	atmosphere.Glare = 0.25
	atmosphere.Haze = 1.6
	atmosphere.Parent = Lighting
	local bloom = Instance.new("BloomEffect")
	bloom.Intensity = 0.55
	bloom.Size = 28
	bloom.Threshold = 1.6
	bloom.Parent = Lighting
	local rays = Instance.new("SunRaysEffect")
	rays.Intensity = 0.06
	rays.Spread = 0.6
	rays.Parent = Lighting
	local cc = Instance.new("ColorCorrectionEffect")
	cc.Name = "Grade"
	cc.Contrast = 0.08
	cc.Saturation = 0.06
	cc.TintColor = rgb(255, 250, 240)
	cc.Parent = Lighting
	local clouds = Instance.new("Clouds")
	clouds.Cover = 0.55
	clouds.Density = 0.55
	clouds.Color = rgb(235, 235, 230)
	clouds.Parent = terrain
end

-- Tag (Config.dayMinutes) von 6 bis 18 Uhr, Nacht (Config.nightMinutes) von 18 bis 6 Uhr
local function dayNightLoop()
	local dayRate = 12 / (W.dayMinutes * 60)
	local nightRate = 12 / (W.nightMinutes * 60)
	while true do
		local dt = task.wait(0.5)
		local t = Lighting.ClockTime
		local night = t >= 18.5 or t < 5.5
		Lighting.ClockTime = (t + dt * (if t >= 6 and t < 18 then dayRate else nightRate)) % 24
		if workspace:GetAttribute("Night") ~= night then
			workspace:SetAttribute("Night", night)
			Lighting.OutdoorAmbient = if night then rgb(52, 60, 82) else rgb(108, 116, 106)
			Lighting.Ambient = if night then rgb(26, 30, 42) else rgb(40, 46, 44)
		end
	end
end

local WEATHER = {
	clear = { density = 0.32, haze = 1.4, cover = 0.5 },
	fog = { density = 0.52, haze = 2.6, cover = 0.7 },
	rain = { density = 0.42, haze = 2.2, cover = 0.85 },
}
local function weatherLoop()
	local current = "clear"
	workspace:SetAttribute("Weather", current)
	while true do
		task.wait(rng:NextNumber(240, 420))
		local roll = rng:NextNumber()
		local nextW = if roll < 0.55 then "clear" elseif roll < 0.8 then "rain" else "fog"
		if nextW ~= current then
			current = nextW
			workspace:SetAttribute("Weather", current)
			local target = WEATHER[current]
			local clouds = terrain:FindFirstChildOfClass("Clouds")
			local d0, h0 = atmosphere.Density, atmosphere.Haze
			local c0 = if clouds then clouds.Cover else target.cover
			for i = 1, 40 do
				task.wait(0.5)
				local a = i / 40
				atmosphere.Density = d0 + (target.density - d0) * a
				atmosphere.Haze = h0 + (target.haze - h0) * a
				if clouds then
					clouds.Cover = c0 + (target.cover - c0) * a
				end
			end
		end
	end
end

----------------------------------------------------------------------
-- Orte
----------------------------------------------------------------------
local P = Models.Part
local M = Enum.Material

local function ground(x: number, z: number): number
	return WorldService.HeightAt(x, z)
end

local function lantern(parent: Instance, pos: Vector3)
	P(parent, Vector3.new(0.4, 7, 0.4), CFrame.new(pos + Vector3.new(0, 3.5, 0)), rgb(70, 50, 34), M.Wood)
	P(parent, Vector3.new(1.6, 0.3, 0.3), CFrame.new(pos + Vector3.new(0.6, 6.8, 0)), rgb(70, 50, 34), M.Wood)
	local lamp = P(parent, Vector3.new(0.8, 1, 0.8), CFrame.new(pos + Vector3.new(1.2, 6.1, 0)), rgb(255, 190, 110), M.Neon)
	lamp:SetAttribute("Flicker", true)
	local l = Instance.new("PointLight")
	l.Color = rgb(255, 180, 100)
	l.Range = 20
	l.Brightness = 1.3
	l.Parent = lamp
end

local function tent(parent: Instance, cf: CFrame, color: Color3)
	for _, s in { -1, 1 } do
		local w = Instance.new("WedgePart")
		w.Size = Vector3.new(7, 5, 3.5)
		w.CFrame = cf * CFrame.new(1.75 * s, 2.5, 0) * CFrame.Angles(0, rad(if s > 0 then -90 else 90), 0)
		w.Color = color
		w.Material = M.Fabric
		w.Anchored = true
		w.Parent = parent
	end
	P(parent, Vector3.new(0.3, 5.4, 0.3), cf * CFrame.new(0, 2.7, -3.6), rgb(80, 58, 40), M.Wood)
end

local function buildCamp()
	local camp = Instance.new("Folder")
	camp.Name = "Camp"
	camp.Parent = worldFolder
	local y = ground(0, 0)
	WorldService.CampY = y
	-- großes Lagerfeuer in der Mitte (öffentliche Station)
	local fire = Models.Deployable("campfire", CFrame.new(0, y, 0))
	fire.Name = "CampFire"
	fire:ScaleTo(1.6)
	fire:SetAttribute("Station", "campfire")
	fire:SetAttribute("Public", true)
	fire.Parent = camp
	-- öffentliche Werkbank
	local bench = Models.Deployable("workbench", CFrame.new(14, ground(14, -10), -10) * CFrame.Angles(0, rad(-30), 0))
	bench.Name = "CampBench"
	bench:SetAttribute("Station", "workbench")
	bench:SetAttribute("Public", true)
	bench.Parent = camp
	-- Palisade mit vier Toren
	local r = W.safeRadius - 3
	local n = 44
	for i = 1, n do
		local a = i / n * math.pi * 2
		local gate = false
		for k = 0, 3 do
			if math.abs(((a - k * math.pi / 2 + math.pi) % (math.pi * 2)) - math.pi) < 0.13 then
				gate = true
			end
		end
		if not gate then
			local x, z = math.cos(a) * r, math.sin(a) * r
			local gy = ground(x, z)
			local h = 7 + (i % 3) * 0.6
			local post = P(camp, Vector3.new(h, 1.5, 1.5), CFrame.new(x, gy + h / 2 - 0.6, z) * CFrame.Angles(0, 0, rad(90)), rgb(92, 66, 44), M.Wood, Enum.PartType.Cylinder)
			post.Name = "Palisade"
			P(camp, Vector3.new(0.9, 1.2, 0.9), CFrame.new(x, gy + h - 0.3, z) * CFrame.Angles(rad(45), 0, rad(45)), rgb(110, 84, 58), M.Wood)
		end
	end
	-- Zelte, Laternen, Schild
	for i, a in { 0.6, 1.5, 2.4, 3.6, 4.5, 5.4 } do
		local x, z = math.cos(a) * 32, math.sin(a) * 32
		tent(camp, CFrame.new(x, ground(x, z), z) * CFrame.Angles(0, -a + rad(90), 0), if i % 2 == 0 then rgb(130, 96, 64) else rgb(96, 104, 86))
	end
	for k = 0, 3 do
		local a = k * math.pi / 2
		for _, off in { -0.17, 0.17 } do
			local x, z = math.cos(a + off) * (r + 1), math.sin(a + off) * (r + 1)
			lantern(camp, Vector3.new(x, ground(x, z), z))
		end
	end
	local signCf = CFrame.new(0, ground(0, -20), -20)
	P(camp, Vector3.new(0.5, 6, 0.5), signCf * CFrame.new(-2.6, 3, 0), rgb(80, 58, 40), M.Wood)
	P(camp, Vector3.new(0.5, 6, 0.5), signCf * CFrame.new(2.6, 3, 0), rgb(80, 58, 40), M.Wood)
	local board = P(camp, Vector3.new(6.4, 2.6, 0.4), signCf * CFrame.new(0, 4.6, 0), rgb(110, 80, 52), M.WoodPlanks)
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Back
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.Parent = board
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.Fantasy
	label.TextScaled = true
	label.TextColor3 = rgb(250, 230, 190)
	label.Text = "LAGER DER WANDERER\nSicherer Ort – kein Kampf"
	label.Parent = gui
end

local function buildRuins()
	for idx, c in RUINS do
		local f = Instance.new("Folder")
		f.Name = "Ruins" .. idx
		f.Parent = worldFolder
		local stone, moss = rgb(120, 118, 110), rgb(70, 104, 60)
		for i = 1, 9 do
			local a = i / 9 * math.pi * 2
			local x, z = c.X + math.cos(a) * 18, c.Z + math.sin(a) * 18
			local y = ground(x, z)
			local h = if i % 3 == 0 then rng:NextNumber(3, 6) else rng:NextNumber(10, 18)
			local pillar = P(f, Vector3.new(2.6, h, 2.6), CFrame.new(x, y + h / 2 - 0.5, z) * CFrame.Angles(0, a, rad(rng:NextNumber(-6, 6))), stone, M.Cobblestone)
			pillar.Name = "Pillar"
			P(f, Vector3.new(2.9, 0.8, 2.9), CFrame.new(x, y + h - 0.2, z) * CFrame.Angles(0, a, 0), moss, M.Grass)
			if i % 3 == 0 then
				P(f, Vector3.new(2.4, 2.4, 7), CFrame.new(x + 3, y + 0.8, z + 1) * CFrame.Angles(rad(8), a, rad(80)), stone, M.Cobblestone)
			end
		end
		-- Torbogen
		local gy = ground(c.X, c.Z - 22)
		local gate = CFrame.new(c.X, gy, c.Z - 22)
		P(f, Vector3.new(3, 14, 3), gate * CFrame.new(-5, 7, 0), stone, M.Slate)
		P(f, Vector3.new(3, 11, 3), gate * CFrame.new(5, 5.5, 0), stone, M.Slate)
		P(f, Vector3.new(13, 2.4, 3.4), gate * CFrame.new(-1, 13.4, 0) * CFrame.Angles(0, 0, rad(-9)), stone, M.Slate)
		-- leuchtende Runen im Boden
		for k = 1, 4 do
			local a = k / 4 * math.pi * 2 + 0.4
			local x, z = c.X + math.cos(a) * 7, c.Z + math.sin(a) * 7
			local rune = P(f, Vector3.new(1.6, 0.15, 1.6), CFrame.new(x, ground(x, z) + 0.1, z) * CFrame.Angles(0, a, 0), rgb(120, 255, 170), M.Neon)
			rune.Transparency = 0.3
			rune.CanCollide = false
		end
	end
end

local function buildCaveDecor()
	local f = Instance.new("Folder")
	f.Name = "Cave"
	f.Parent = worldFolder
	local e = WorldService.CaveEntrance
	-- Holzstützen am Eingang + Laterne
	for _, s in { -1, 1 } do
		P(f, Vector3.new(1, 11, 1), CFrame.new(e + Vector3.new(4.5 * s, 5.5, 2)), rgb(80, 58, 40), M.Wood)
	end
	P(f, Vector3.new(11, 1, 1.2), CFrame.new(e + Vector3.new(0, 11, 2)), rgb(80, 58, 40), M.Wood)
	lantern(f, e + Vector3.new(-6, 0, 4))
	-- schwache Kristall-Glut in der Kammer
	local glow = P(f, Vector3.new(1, 1, 1), CFrame.new(WorldService.CaveChamber + Vector3.new(0, 10, 0)), rgb(120, 200, 255), M.Neon)
	glow.Transparency = 1
	glow.CanCollide = false
	local l = Instance.new("PointLight")
	l.Color = rgb(120, 200, 255)
	l.Range = 40
	l.Brightness = 0.7
	l.Parent = glow
end

-- Startpunkt am Lagerfeuer (leicht verteilt)
function WorldService.CampSpawn(): CFrame
	local a = rng:NextNumber(0, math.pi * 2)
	local x, z = math.cos(a) * 12, math.sin(a) * 12
	return CFrame.new(x, ground(x, z) + 4, z) * CFrame.Angles(0, -a - math.pi / 2, 0)
end

WorldService.Ruins = RUINS
WorldService.Hill = HILL

function WorldService.Init(c: any)
	worldFolder = Instance.new("Folder")
	worldFolder.Name = "World"
	worldFolder.Parent = workspace
	for _, name in { "Resources", "Creatures", "PlayerBases", "Drops", "Effects" } do
		local f = Instance.new("Folder")
		f.Name = name
		f.Parent = workspace
	end
	buildLighting()
	buildTerrain()
	buildCamp()
	buildRuins()
	buildCaveDecor()
	workspace:SetAttribute("Night", false)
	task.spawn(dayNightLoop)
	task.spawn(weatherLoop)
end

return WorldService
