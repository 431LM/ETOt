-- Models: baut alle Monster, die Kamera und den Schneeball aus Bauteilen (keine externen Assets nötig).
-- Stil: ausgemergelt, überlang, zerfetzt – Horror für Kinder: unheimlich, aber nie blutig.
-- Jedes Modell steht mit den Füßen auf y = 0 und schaut in Richtung -Z.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config)
local Cameras = require(ReplicatedStorage.Shared.Cameras)
local Shop = require(ReplicatedStorage.Shared.Shop)

local Models = {}

local rad = math.rad
local SMOOTH = Enum.Material.SmoothPlastic
local NEON = Enum.Material.Neon
local FABRIC = Enum.Material.Fabric
local BALL = Enum.PartType.Ball
local CYL = Enum.PartType.Cylinder

local function P(model: Model, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or SMOOTH
	if shape then
		p.Shape = shape
	end
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = model
	return p
end

local function W(model: Model, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?): WedgePart
	local p = Instance.new("WedgePart")
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or SMOOTH
	p.Parent = model
	return p
end

local function at(x: number, y: number, z: number): CFrame
	return CFrame.new(x, y, z)
end

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

----------------------------------------------------------------------
-- Organische Helfer: Gliedmaßen als Zylinder zwischen zwei Punkten, Gelenke, Klauen, zerfetzter Stoff
----------------------------------------------------------------------
local function limb(m: Model, a: Vector3, b: Vector3, t: number, color: Color3, material: Enum.Material?): Part
	local len = (b - a).Magnitude
	return P(m, Vector3.new(len, t, t), CFrame.lookAt((a + b) / 2, b) * CFrame.Angles(0, rad(90), 0), color, material or SMOOTH, CYL)
end

local function ball(m: Model, pos: Vector3, d: number, color: Color3, material: Enum.Material?): Part
	return P(m, Vector3.new(d, d, d), CFrame.new(pos), color, material or SMOOTH, BALL)
end

-- Gelenkiger Arm/Bein: Schulter -> Ellbogen -> Hand, mit Kugelgelenk
local function chain(m: Model, points: { Vector3 }, t: number, color: Color3, material: Enum.Material?)
	for i = 1, #points - 1 do
		limb(m, points[i], points[i + 1], t * (1 - (i - 1) * 0.12), color, material)
		if i > 1 then
			ball(m, points[i], t * 1.05, color, material)
		end
	end
end

-- lange Klauenfinger, die von der Hand nach vorne/unten auffächern
local function claws(m: Model, hand: Vector3, dir: Vector3, count: number, len: number, color: Color3)
	local d = dir.Unit
	local side = d:Cross(Vector3.yAxis)
	if side.Magnitude < 0.01 then
		side = Vector3.xAxis
	end
	side = side.Unit
	for i = 1, count do
		local spread = (i - (count + 1) / 2) * 0.35
		local tip = hand + (d + side * spread).Unit * len + Vector3.new(0, -len * 0.25, 0)
		local mid = hand + (d + side * spread).Unit * len * 0.55
		limb(m, hand, mid, 0.13, color)
		limb(m, mid, tip, 0.09, color)
	end
end

-- zerfetzter Stoff: herabhängende Streifen rund um einen Mittelpunkt
local function strips(m: Model, center: Vector3, radius: number, top: number, bottom: number, count: number, color: Color3, material: Enum.Material?, transparency: number?)
	for i = 1, count do
		local a = (i / count) * math.pi * 2
		local len = (top - bottom) * (0.65 + ((i * 37) % 10) / 28)
		local x, z = math.cos(a) * radius, math.sin(a) * radius
		local part = P(m, Vector3.new(radius * 0.75, len, 0.12), CFrame.new(center.X + x, top - len / 2, center.Z + z) * CFrame.Angles(0, -a + math.pi / 2, 0) * CFrame.Angles(rad(((i * 13) % 9) - 4), 0, 0), color:Lerp(Color3.new(0, 0, 0), ((i * 7) % 5) / 14), material or FABRIC)
		if transparency then
			part.Transparency = transparency
		end
	end
end

-- Augen: dunkle Höhlen mit glühendem Punkt
local function sockets(m: Model, y: number, z: number, spread: number, size: number, color: Color3, x: number?)
	local cx = x or 0
	for _, s in { -1, 1 } do
		P(m, Vector3.new(size * 1.6, size * 1.3, 0.15), at(cx + s * spread, y, z + 0.05), rgb(4, 2, 4))
	end
	for _, s in { -1, 1 } do
		P(m, Vector3.new(size * 0.55, size * 0.55, size * 0.55), at(cx + s * spread, y, z - 0.05), color, NEON, BALL)
	end
	local glow = P(m, Vector3.new(0.1, 0.1, 0.1), at(cx, y, z - 0.3), color)
	glow.Transparency = 1
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 10
	light.Brightness = 2.5
	light.Shadows = false
	light.Parent = glow
end

-- spitze Zähne in einem dunklen Maul
local function fangs(m: Model, y: number, z: number, width: number, height: number, toothColor: Color3?, x: number?)
	local cx = x or 0
	P(m, Vector3.new(width, height, 0.12), at(cx, y, z + 0.04), rgb(16, 0, 4))
	local count = math.max(3, math.floor(width / 0.22))
	for i = 0, count - 1 do
		local tx = cx - width / 2 + (i + 0.5) * (width / count)
		local up = i % 2 == 0
		local cf = at(tx, y + (if up then height / 2 - height * 0.18 else -height / 2 + height * 0.18), z - 0.03)
		W(m, Vector3.new(width / count * 0.8, height * 0.45, 0.1), cf * CFrame.Angles(if up then rad(180) else 0, 0, 0), toothColor or rgb(232, 226, 205))
	end
end

-- gebogenes Horn aus Segmenten
local function horn(m: Model, base: Vector3, dirs: { Vector3 }, t: number, color: Color3)
	local p = base
	for i, d in dirs do
		local nextP = p + d
		limb(m, p, nextP, t * (1 - (i - 1) * 0.2), color)
		ball(m, nextP, t * (1 - (i - 1) * 0.2) * 0.95, color)
		p = nextP
	end
end

local Styles: { [string]: (Model) -> () } = {}

-- Böser Elf: bucklig, Spitzohren, riesige Augen, viel zu breites Grinsen, Krallen bis zu den Knien
Styles.elf = function(m)
	local skin = rgb(118, 132, 104)
	local tunic = rgb(30, 58, 38)
	local v = Vector3.new
	for _, s in { -1, 1 } do
		chain(m, { v(s * 0.35, 2.0, 0.1), v(s * 0.5, 1.1, -0.35), v(s * 0.4, 0.25, 0.05) }, 0.34, rgb(70, 18, 24), FABRIC)
		P(m, Vector3.new(0.5, 0.28, 1.3), at(s * 0.4, 0.14, -0.35), rgb(40, 14, 16))
		ball(m, v(s * 0.4, 0.4, -1.0), 0.3, rgb(170, 140, 40), Enum.Material.Metal)
	end
	ball(m, v(0, 2.55, 0), 1.75, tunic, FABRIC)
	limb(m, v(0, 2.5, 0.1), v(0, 3.55, -0.35), 1.25, tunic, FABRIC)
	strips(m, v(0, 0, 0), 0.85, 2.3, 1.5, 9, tunic, FABRIC)
	P(m, Vector3.new(1.9, 0.25, 1.9), at(0, 2.25, 0), rgb(24, 16, 12))
	ball(m, v(0, 3.75, -0.55), 0.7, skin)
	ball(m, v(0, 4.3, -0.75), 1.65, skin)
	P(m, Vector3.new(1.3, 0.55, 1.0), at(0, 3.8, -0.9), skin)
	for _, s in { -1, 1 } do
		W(m, Vector3.new(0.14, 0.55, 1.7), at(s * 1.25, 4.4, -0.55) * CFrame.Angles(0, rad(s * 95), rad(s * -25)), skin)
	end
	sockets(m, 4.45, -1.5, 0.36, 0.4, rgb(255, 196, 40))
	fangs(m, 3.82, -1.4, 1.15, 0.38)
	limb(m, v(0, 4.2, -1.5), v(0, 3.95, -2.05), 0.22, skin)
	for _, s in { -1, 1 } do
		local hand = v(s * 0.95, 1.45, -0.95)
		chain(m, { v(s * 0.75, 3.5, -0.4), v(s * 1.1, 2.5, -0.6), hand }, 0.26, skin)
		claws(m, hand, v(0, -1, -0.6), 3, 0.75, rgb(30, 26, 20))
	end
	-- herabhängende Zipfelmütze mit Glocke
	local hat = rgb(96, 14, 20)
	P(m, Vector3.new(1.7, 0.35, 1.7), at(0, 5.0, -0.7), rgb(190, 180, 160), FABRIC)
	local pts = { v(0, 5.1, -0.7), v(0.1, 5.9, -0.4), v(0.4, 6.4, 0.2), v(0.8, 6.3, 0.8) }
	for i = 1, #pts - 1 do
		limb(m, pts[i], pts[i + 1], 1.2 - i * 0.33, hat, FABRIC)
	end
	ball(m, v(0.85, 6.15, 0.95), 0.38, rgb(180, 150, 50), Enum.Material.Metal)
end

-- Spuk-Schneemann: klumpig, schief, hohle Augen, Eiszapfenzähne, Äste als Finger
Styles.snowman = function(m)
	local snow = rgb(196, 202, 212)
	local v = Vector3.new
	ball(m, v(0, 1.7, 0), 3.6, snow, Enum.Material.Snow)
	ball(m, v(0.9, 1.1, -0.8), 1.5, snow, Enum.Material.Snow)
	ball(m, v(-1.0, 0.9, 0.6), 1.3, snow, Enum.Material.Snow)
	ball(m, v(0.15, 4.25, 0), 2.7, snow, Enum.Material.Snow)
	ball(m, v(-0.55, 4.6, -0.7), 1.1, snow, Enum.Material.Snow)
	local hx = -0.3
	ball(m, v(hx, 6.3, -0.1), 2.05, snow, Enum.Material.Snow)
	sockets(m, 6.55, -1.02, 0.42, 0.45, rgb(255, 30, 30), hx)
	fangs(m, 5.85, -0.98, 1.2, 0.45, rgb(210, 235, 255), hx)
	limb(m, v(hx, 6.3, -1.0), v(hx + 0.2, 6.05, -1.95), 0.26, rgb(160, 72, 26))
	-- schiefer Hut
	local hatCf = CFrame.new(hx + 0.15, 7.35, 0) * CFrame.Angles(0, 0, rad(-14))
	P(m, Vector3.new(0.22, 2.5, 2.5), hatCf * CFrame.Angles(0, 0, rad(90)), rgb(14, 14, 16), SMOOTH, CYL)
	P(m, Vector3.new(1.6, 1.55, 1.55), hatCf * CFrame.new(0, 0.85, 0) * CFrame.Angles(0, 0, rad(90)), rgb(14, 14, 16), SMOOTH, CYL)
	P(m, Vector3.new(0.3, 1.58, 1.58), hatCf * CFrame.new(0, 0.3, 0) * CFrame.Angles(0, 0, rad(90)), rgb(90, 8, 14), SMOOTH, CYL)
	-- zerfetzter Schal
	P(m, Vector3.new(2.1, 0.45, 2.1), at(-0.1, 5.35, -0.05), rgb(100, 14, 20), FABRIC)
	P(m, Vector3.new(0.5, 1.8, 0.15), at(0.6, 4.5, -1.15) * CFrame.Angles(rad(-8), 0, rad(10)), rgb(90, 12, 18), FABRIC)
	for i = 0, 2 do
		ball(m, v(0.15, 3.6 + i * 0.55, -1.35 + i * 0.05), 0.34, rgb(18, 16, 18))
	end
	for _, s in { -1, 1 } do
		local hand = v(s * 3.1, 5.4, -0.7)
		chain(m, { v(s * 1.2, 4.6, 0), v(s * 2.2, 5.3, -0.3), hand }, 0.22, rgb(54, 36, 24), Enum.Material.Wood)
		claws(m, hand, v(s, 0.2, -0.4), 4, 0.9, rgb(46, 30, 20))
	end
end

-- Frostgeist: schwebendes Leichentuch aus Eis-Fetzen, Kapuze ohne Gesicht, Skelettarme
Styles.wraith = function(m)
	local ice = rgb(130, 170, 200)
	local v = Vector3.new
	local core = limb(m, v(0, 1.6, 0), v(0, 6.2, 0), 1.5, rgb(16, 22, 40), FABRIC)
	core.Transparency = 0.15
	strips(m, v(0, 0, 0), 1.35, 6.0, 0.2, 16, ice, FABRIC, 0.35)
	strips(m, v(0, 0, 0), 0.9, 5.6, 1.2, 10, rgb(60, 80, 110), FABRIC, 0.2)
	P(m, Vector3.new(2.8, 0.9, 1.5), at(0, 5.9, 0), ice, FABRIC)
	ball(m, v(0, 7.0, 0.1), 2.3, rgb(30, 40, 62), FABRIC)
	P(m, Vector3.new(1.4, 1.7, 0.4), at(0, 6.9, -0.95), rgb(2, 2, 6))
	sockets(m, 7.05, -1.15, 0.34, 0.36, rgb(110, 230, 255))
	for i = 0, 6 do
		local a = rad(-90 + i * 30)
		W(m, Vector3.new(0.25, 1.1 + (i % 2) * 0.5, 0.35), CFrame.new(math.sin(a) * 1.0, 8.2 + (i % 2) * 0.2, math.cos(a) * 0.4 + 0.2) * CFrame.Angles(0, 0, -a * 0.4), rgb(190, 235, 255), Enum.Material.Ice)
	end
	for _, s in { -1, 1 } do
		local hand = v(s * 1.7, 3.9, -2.3)
		chain(m, { v(s * 1.3, 5.8, -0.2), v(s * 2.1, 4.7, -1.1), hand }, 0.24, rgb(205, 220, 230))
		claws(m, hand, v(0, -0.4, -1), 4, 1.3, rgb(225, 240, 250))
	end
	local light = Instance.new("PointLight")
	light.Color = rgb(110, 200, 255)
	light.Range = 18
	light.Brightness = 1.2
	light.Shadows = false
	light.Parent = core
end

-- Lebkuchen-Ghoul: rissiger Keks, Zuckerguss wie Narben, ein abgebissener Arm, riesiges Maul
Styles.gingerbread = function(m)
	local dough = rgb(128, 70, 34)
	local icing = rgb(236, 232, 222)
	local v = Vector3.new
	for _, s in { -1, 1 } do
		chain(m, { v(s * 0.55, 2.2, 0), v(s * 0.65, 1.1, -0.2), v(s * 0.55, 0.3, 0) }, 0.85, dough, Enum.Material.Sand)
		for k = 0, 2 do
			P(m, Vector3.new(0.75, 0.1, 0.06), at(s * 0.62, 0.6 + k * 0.45, -0.46) * CFrame.Angles(0, 0, rad((k % 2 == 0 and 1 or -1) * 28)), icing)
		end
	end
	P(m, Vector3.new(2.3, 2.6, 0.95), at(0, 3.4, 0) * CFrame.Angles(rad(-10), 0, 0), dough, Enum.Material.Sand)
	-- Risse
	for i = 0, 3 do
		P(m, Vector3.new(0.08, 0.9, 0.05), at(-0.6 + i * 0.45, 3.2 + (i % 2) * 0.4, -0.55) * CFrame.Angles(0, 0, rad(i * 25 - 30)), rgb(40, 18, 8))
	end
	local gum = { rgb(150, 20, 30), rgb(30, 120, 60), rgb(170, 140, 20) }
	for i = 1, 3 do
		ball(m, v(0, 2.6 + i * 0.55, -0.58), 0.36, gum[i], Enum.Material.Glass)
	end
	-- runder Kekskopf
	P(m, Vector3.new(0.95, 2.5, 2.5), at(0, 5.55, -0.25) * CFrame.Angles(0, rad(90), 0), dough, Enum.Material.Sand, CYL)
	P(m, Vector3.new(1.0, 0.7, 0.7), at(0.95, 6.55, -0.25) * CFrame.Angles(0, rad(90), 0), rgb(20, 10, 6), SMOOTH, CYL)
	for _, s in { -1, 1 } do
		P(m, Vector3.new(0.75, 0.75, 0.08), at(s * 0.5, 5.95, -0.74), icing)
	end
	sockets(m, 5.95, -0.8, 0.5, 0.38, rgb(170, 255, 60))
	fangs(m, 5.05, -0.8, 1.5, 0.6, icing)
	-- ein langer Arm, ein abgebissener Stumpf
	local hand = v(-1.6, 2.5, -1.6)
	chain(m, { v(-1.15, 4.1, 0), v(-1.7, 3.4, -0.7), hand }, 0.6, dough, Enum.Material.Sand)
	claws(m, hand, v(0, -0.6, -1), 3, 0.8, icing)
	limb(m, v(1.15, 4.1, 0), v(1.7, 3.6, -0.3), 0.6, dough, Enum.Material.Sand)
	for i = 0, 3 do
		ball(m, v(1.8 + (i % 2) * 0.12, 3.5 - i * 0.1, -0.3 - i * 0.12), 0.25, rgb(90, 46, 20), Enum.Material.Sand)
	end
end

-- Nussknacker-Zombie: steif, verrottetes Holz, Unterkiefer hängt weit offen
Styles.nutcracker = function(m)
	local red = rgb(100, 18, 24)
	local gold = rgb(160, 126, 50)
	local wood = rgb(150, 128, 100)
	local v = Vector3.new
	for _, s in { -1, 1 } do
		P(m, Vector3.new(0.8, 1.7, 0.85), at(s * 0.5, 0.85, 0), rgb(12, 12, 14))
		P(m, Vector3.new(0.72, 1.6, 0.72), at(s * 0.5, 2.5, 0), rgb(190, 184, 170), FABRIC)
	end
	P(m, Vector3.new(2.2, 2.6, 1.3), at(0, 4.3, 0), red, FABRIC)
	P(m, Vector3.new(2.25, 0.35, 1.35), at(0, 3.25, 0), gold, Enum.Material.Metal)
	for i = 0, 3 do
		P(m, Vector3.new(1.6, 0.1, 0.06), at(0, 3.7 + i * 0.45, -0.67), gold, Enum.Material.Metal)
	end
	for _, s in { -1, 1 } do
		P(m, Vector3.new(0.9, 0.3, 1.0), at(s * 1.25, 5.65, 0), gold, Enum.Material.Metal)
		strips(m, v(s * 1.25, 0, 0), 0.4, 5.5, 5.0, 5, gold, Enum.Material.Metal)
	end
	local hand = v(1.55, 2.5, -1.2)
	chain(m, { v(1.35, 5.4, 0), v(1.6, 4.0, -0.6), hand }, 0.55, red, FABRIC)
	chain(m, { v(-1.35, 5.4, 0), v(-1.5, 4.0, 0.1), v(-1.4, 2.8, 0) }, 0.55, red, FABRIC)
	limb(m, hand, hand + v(0, 2.6, -1.2), 0.14, rgb(120, 110, 100), Enum.Material.CorrodedMetal)
	-- Kopf: Holzblock, Augenhöhlen, offener Kiefer
	P(m, Vector3.new(1.7, 1.6, 1.5), at(0, 6.7, 0), wood, Enum.Material.Wood)
	sockets(m, 6.9, -0.76, 0.4, 0.42, rgb(255, 50, 40))
	P(m, Vector3.new(0.35, 0.6, 0.5), at(0, 6.55, -0.95), wood, Enum.Material.Wood)
	fangs(m, 5.85, -0.76, 1.3, 0.5)
	P(m, Vector3.new(1.5, 0.45, 1.2), at(0, 5.25, -0.4) * CFrame.Angles(rad(-18), 0, 0), wood, Enum.Material.Wood)
	strips(m, v(0, 0, -0.4), 0.55, 5.3, 4.2, 7, rgb(220, 216, 205), FABRIC)
	P(m, Vector3.new(1.75, 2.4, 1.6), at(0, 8.7, 0.05), rgb(16, 16, 20), FABRIC)
	P(m, Vector3.new(0.8, 0.8, 0.1), at(0, 8.5, -0.82), gold, Enum.Material.Metal)
	ball(m, v(0, 10.0, 0), 0.45, rgb(160, 20, 30), FABRIC)
end

-- Zuckerhexe: überlang, vornübergebeugt, Hakennase, Spinnenfinger, zerfetzter Umhang
Styles.witch = function(m)
	local robe = rgb(40, 16, 46)
	local skin = rgb(110, 140, 90)
	local v = Vector3.new
	for i = 0, 3 do
		local s = 2.6 - i * 0.4
		P(m, Vector3.new(s, 1.2, s * 0.8), at(0, 0.6 + i * 1.15, 0.1 * i), robe, FABRIC)
	end
	strips(m, v(0, 0, 0), 1.35, 1.6, 0, 14, robe, FABRIC)
	limb(m, v(0, 4.4, 0.4), v(0, 5.6, -0.4), 1.5, robe, FABRIC)
	strips(m, v(0, 0, 0.3), 1.0, 5.6, 3.4, 10, rgb(30, 10, 34), FABRIC)
	ball(m, v(0, 6.2, -0.8), 1.5, skin)
	limb(m, v(0, 6.2, -1.45), v(0, 5.7, -2.5), 0.3, skin)
	ball(m, v(0, 5.65, -2.55), 0.3, rgb(90, 120, 70))
	P(m, Vector3.new(0.9, 0.6, 0.8), at(0, 5.5, -1.2), skin)
	sockets(m, 6.45, -1.48, 0.36, 0.34, rgb(255, 70, 210))
	fangs(m, 5.65, -1.55, 0.8, 0.3)
	strips(m, v(0, 0, -0.6), 0.85, 6.7, 4.6, 9, rgb(120, 120, 120), FABRIC)
	-- krummer Hut
	P(m, Vector3.new(3.4, 0.2, 3.4), at(0, 6.95, -0.7) * CFrame.Angles(rad(-8), 0, 0), rgb(16, 10, 20))
	local pts = { v(0, 7.0, -0.7), v(0, 8.3, -0.6), v(0.3, 9.3, -0.2), v(0.9, 9.8, 0.4) }
	for i = 1, #pts - 1 do
		limb(m, pts[i], pts[i + 1], 1.6 - i * 0.45, rgb(16, 10, 20), FABRIC)
	end
	for _, s in { -1, 1 } do
		local hand = v(s * 1.6, 3.6, -1.9)
		chain(m, { v(s * 0.9, 5.3, -0.2), v(s * 1.7, 4.6, -1.0), hand }, 0.3, robe, FABRIC)
		claws(m, hand, v(s * 0.2, -0.3, -1), 5, 1.1, skin)
	end
	-- Zuckerstangen-Stab, schwarz geworden
	for i = 0, 7 do
		local c = if i % 2 == 0 then rgb(120, 14, 22) else rgb(40, 36, 36)
		P(m, Vector3.new(0.32, 0.62, 0.32), at(2.3, 0.35 + i * 0.6, -1.1), c)
	end
	limb(m, v(2.3, 5.0, -1.1), v(2.0, 5.6, -1.7), 0.32, rgb(120, 14, 22))
end

-- Schiach-Percht: zottiges Fell, geschnitzte Holzmaske mit vier Hörnern, Glocken, lange Zunge
Styles.perchta = function(m)
	local fur = rgb(150, 142, 128)
	local v = Vector3.new
	for _, s in { -1, 1 } do
		chain(m, { v(s * 0.6, 2.6, 0), v(s * 0.7, 1.3, -0.2), v(s * 0.6, 0.2, 0) }, 0.8, fur, FABRIC)
	end
	P(m, Vector3.new(2.8, 3.2, 1.8), at(0, 4.0, 0), fur, FABRIC)
	strips(m, v(0, 0, 0), 1.4, 5.6, 1.6, 18, fur, FABRIC)
	strips(m, v(0, 0, 0), 1.0, 4.0, 1.0, 10, rgb(90, 84, 74), FABRIC)
	for i = 0, 4 do
		ball(m, v(-1.2 + i * 0.6, 2.7, -0.95), 0.55, rgb(150, 116, 40), Enum.Material.Metal)
	end
	-- Maske
	P(m, Vector3.new(1.9, 2.2, 1.4), at(0, 6.6, -0.35), rgb(96, 34, 22), Enum.Material.Wood)
	P(m, Vector3.new(0.6, 0.9, 0.7), at(0, 6.6, -1.25), rgb(80, 28, 18), Enum.Material.Wood)
	sockets(m, 7.1, -1.08, 0.5, 0.4, rgb(255, 120, 30))
	fangs(m, 5.9, -1.08, 1.4, 0.55)
	limb(m, v(0, 5.75, -1.1), v(0.1, 4.2, -1.6), 0.3, rgb(130, 20, 40))
	horn(m, v(0.55, 7.6, -0.3), { v(0.5, 0.9, 0.1), v(0.4, 0.8, 0.3), v(0, 0.7, 0.4) }, 0.45, rgb(210, 200, 180))
	horn(m, v(-0.55, 7.6, -0.3), { v(-0.5, 0.9, 0.1), v(-0.4, 0.8, 0.3), v(0, 0.7, 0.4) }, 0.45, rgb(210, 200, 180))
	horn(m, v(0.9, 7.2, -0.2), { v(0.8, 0.2, 0.2), v(0.5, -0.4, 0.2) }, 0.3, rgb(60, 50, 40))
	horn(m, v(-0.9, 7.2, -0.2), { v(-0.8, 0.2, 0.2), v(-0.5, -0.4, 0.2) }, 0.3, rgb(60, 50, 40))
	for _, s in { -1, 1 } do
		local hand = v(s * 1.9, 2.4, -1.1)
		chain(m, { v(s * 1.5, 5.2, 0), v(s * 2.0, 3.8, -0.5), hand }, 0.7, fur, FABRIC)
		claws(m, hand, v(0, -1, -0.5), 4, 0.8, rgb(26, 20, 18))
	end
end

-- Krampus: Ziegenbeine, Fellbüschel, gewundene Hörner, Kette, Rute und leerer Sack
Styles.krampus = function(m)
	local fur = rgb(44, 30, 24)
	local face = rgb(30, 16, 14)
	local v = Vector3.new
	for _, s in { -1, 1 } do
		chain(m, { v(s * 0.6, 2.9, 0.1), v(s * 0.7, 1.9, 0.7), v(s * 0.6, 0.9, -0.1), v(s * 0.6, 0.15, 0.2) }, 0.75, fur, FABRIC)
		P(m, Vector3.new(0.55, 0.3, 0.75), at(s * 0.6, 0.15, 0.0), rgb(14, 10, 10))
	end
	P(m, Vector3.new(2.6, 2.9, 1.6), at(0, 4.3, 0) * CFrame.Angles(rad(-12), 0, 0), fur, FABRIC)
	for i = 0, 9 do
		local a = i * 0.63
		ball(m, v(math.cos(a) * 1.1, 3.4 + (i % 4) * 0.6, math.sin(a) * 0.7), 1.0 + (i % 3) * 0.25, fur:Lerp(rgb(70, 52, 40), (i % 3) / 3), FABRIC)
	end
	strips(m, v(0, 0, 0), 1.2, 3.6, 2.2, 12, fur, FABRIC)
	-- Kette quer über die Brust
	for i = 0, 7 do
		ball(m, v(-1.2 + i * 0.34, 3.5 + i * 0.3, -0.85 - (i % 2) * 0.05), 0.28, rgb(90, 90, 96), Enum.Material.CorrodedMetal)
	end
	ball(m, v(0.6, 3.0, -0.9), 0.6, rgb(150, 110, 30), Enum.Material.Metal)
	-- Kopf mit Schnauze und langer Zunge
	ball(m, v(0, 6.5, -0.4), 1.8, face, FABRIC)
	P(m, Vector3.new(1.1, 0.9, 1.3), at(0, 6.05, -1.3), face)
	sockets(m, 6.85, -1.18, 0.45, 0.38, rgb(255, 190, 20))
	fangs(m, 5.85, -1.97, 1.0, 0.45)
	limb(m, v(0, 5.7, -1.95), v(0.15, 4.4, -2.4), 0.32, rgb(150, 24, 50))
	limb(m, v(0.15, 4.4, -2.4), v(0.05, 3.7, -2.2), 0.26, rgb(150, 24, 50))
	for _, s in { -1, 1 } do
		W(m, Vector3.new(0.2, 0.5, 1.1), at(s * 1.05, 6.9, -0.3) * CFrame.Angles(0, rad(s * 100), rad(s * -15)), face)
		horn(m, v(s * 0.6, 7.3, -0.3), { v(s * 0.6, 0.9, 0.3), v(s * 0.8, 0.6, 0.6), v(s * 0.5, -0.2, 0.7), v(s * 0.1, -0.5, 0.2) }, 0.5, rgb(26, 20, 16))
		local hand = v(s * 1.8, 2.3, -1.2)
		chain(m, { v(s * 1.5, 5.3, 0), v(s * 2.0, 3.8, -0.4), hand }, 0.6, fur, FABRIC)
		claws(m, hand, v(0, -1, -0.6), 4, 0.9, rgb(220, 210, 190))
	end
	-- Rute und Sack
	for i = 0, 6 do
		limb(m, v(1.8, 2.2, -1.2), v(2.1 + (i % 3) * 0.15, 4.8 + (i % 2) * 0.3, -2.4 - i * 0.05), 0.07, rgb(80, 56, 34), Enum.Material.Wood)
	end
	ball(m, v(0, 4.4, 1.6), 2.2, rgb(60, 46, 32), FABRIC)
	ball(m, v(0.3, 5.5, 1.5), 1.0, rgb(52, 40, 28), FABRIC)
end

-- Schatten-Rentier: abgemagert, Rippen, Schädelkopf, riesiges Geweih, rote Nase
Styles.reindeer = function(m)
	local body = rgb(26, 22, 28)
	local bone = rgb(200, 192, 176)
	local v = Vector3.new
	for _, x in { -0.65, 0.65 } do
		for _, z in { -1.5, 1.5 } do
			chain(m, { v(x, 3.2, z), v(x, 1.9, z + 0.35), v(x, 0.25, z) }, 0.32, body, FABRIC)
			P(m, Vector3.new(0.4, 0.3, 0.5), at(x, 0.15, z), rgb(8, 8, 8))
		end
	end
	limb(m, v(0, 3.6, 1.8), v(0, 3.8, -1.8), 1.5, body, FABRIC)
	for i = 0, 5 do
		local z = -1.3 + i * 0.5
		for _, s in { -1, 1 } do
			P(m, Vector3.new(0.1, 1.1, 0.14), at(s * 0.74, 3.55, z) * CFrame.Angles(0, 0, rad(s * 12)), bone)
		end
	end
	limb(m, v(0, 4.0, -1.8), v(0, 5.6, -2.7), 0.7, body, FABRIC)
	-- Schädel
	P(m, Vector3.new(1.0, 1.0, 1.9), at(0, 5.75, -3.3) * CFrame.Angles(rad(15), 0, 0), bone)
	sockets(m, 6.0, -3.0, 0.38, 0.3, rgb(255, 30, 30))
	ball(m, v(0, 5.45, -4.25), 0.48, rgb(255, 20, 20), NEON)
	fangs(m, 5.25, -4.0, 0.6, 0.25)
	local antler = rgb(64, 52, 40)
	for _, s in { -1, 1 } do
		local b0 = v(s * 0.35, 6.3, -3.0)
		local b1 = b0 + v(s * 0.6, 1.3, 0.3)
		local b2 = b1 + v(s * 0.9, 1.1, 0.4)
		local b3 = b2 + v(s * 0.5, 1.0, 0.2)
		chain(m, { b0, b1, b2, b3 }, 0.22, antler, Enum.Material.Wood)
		limb(m, b1, b1 + v(0, 0.9, -0.6), 0.14, antler, Enum.Material.Wood)
		limb(m, b2, b2 + v(s * 0.2, 0.9, -0.5), 0.13, antler, Enum.Material.Wood)
		limb(m, b2, b2 + v(s * 1.0, 0.2, 0.3), 0.12, antler, Enum.Material.Wood)
		limb(m, b3, b3 + v(s * 0.5, 0.6, -0.3), 0.1, antler, Enum.Material.Wood)
	end
	-- Geschirr mit Glocken
	P(m, Vector3.new(1.6, 0.25, 0.3), at(0, 4.2, -1.7), rgb(60, 20, 20))
	for i = -1, 1 do
		ball(m, v(i * 0.55, 3.85, -1.85), 0.32, rgb(140, 110, 40), Enum.Material.Metal)
	end
	limb(m, v(0, 3.8, 1.8), v(0, 3.2, 2.4), 0.35, body, FABRIC)
end

-- Der Dunkle Weihnachtsmann: riesig, kein Gesicht unter der Kapuze, Bart aus Schattenfäden, Sack voller Schemen
Styles.santa = function(m)
	local suit = rgb(70, 6, 12)
	local trim = rgb(150, 144, 136)
	local v = Vector3.new
	for _, s in { -1, 1 } do
		P(m, Vector3.new(1.2, 2.4, 1.3), at(s * 0.8, 1.2, 0), rgb(10, 10, 12))
	end
	P(m, Vector3.new(4.2, 4.6, 3.0), at(0, 4.6, 0), suit, FABRIC)
	strips(m, v(0, 0, 0), 1.9, 3.2, 1.6, 16, suit, FABRIC)
	P(m, Vector3.new(4.3, 0.6, 3.1), at(0, 3.1, 0), rgb(12, 12, 12))
	P(m, Vector3.new(0.9, 0.8, 0.1), at(0, 3.1, -1.6), rgb(150, 120, 40), Enum.Material.Metal)
	P(m, Vector3.new(4.4, 0.6, 3.2), at(0, 2.3, 0), trim, FABRIC)
	-- Kapuze und leeres Gesicht
	ball(m, v(0, 7.6, -0.1), 2.8, suit, FABRIC)
	P(m, Vector3.new(1.9, 2.0, 0.5), at(0, 7.4, -1.3), rgb(2, 1, 3))
	sockets(m, 7.7, -1.58, 0.55, 0.45, rgb(255, 0, 30))
	strips(m, v(0, 0, -1.1), 0.9, 6.9, 4.4, 12, rgb(110, 106, 104), FABRIC)
	P(m, Vector3.new(3.0, 0.6, 2.8), at(0, 9.0, -0.1), trim, FABRIC)
	local pts = { v(0, 9.2, -0.1), v(0.2, 10.4, 0.3), v(0.9, 11.0, 1.0), v(1.6, 10.6, 1.6) }
	for i = 1, #pts - 1 do
		limb(m, pts[i], pts[i + 1], 2.2 - i * 0.55, suit, FABRIC)
	end
	ball(m, v(1.7, 10.4, 1.7), 0.7, trim, FABRIC)
	for _, s in { -1, 1 } do
		local hand = v(s * 2.7, 2.8, -1.5)
		chain(m, { v(s * 2.3, 6.2, 0), v(s * 2.9, 4.6, -0.6), hand }, 0.95, suit, FABRIC)
		P(m, Vector3.new(1.1, 0.5, 1.1), at(s * 2.85, 4.2, -0.75), trim, FABRIC)
		claws(m, hand, v(0, -1, -0.6), 4, 1.3, rgb(16, 12, 12))
	end
	-- Sack mit Schemen darin
	ball(m, v(0, 5.4, 2.6), 3.6, rgb(54, 40, 28), FABRIC)
	ball(m, v(0.9, 6.6, 2.4), 1.6, rgb(48, 36, 24), FABRIC)
	ball(m, v(-1.0, 6.0, 3.3), 1.4, rgb(48, 36, 24), FABRIC)
	for i = 0, 7 do
		ball(m, v(-1.6 + i * 0.45, 6.2 - math.abs(i - 3.5) * 0.15, -1.55), 0.3, rgb(80, 80, 86), Enum.Material.CorrodedMetal)
	end
end

----------------------------------------------------------------------

local function finish(model: Model, scale: number): Model
	model.WorldPivot = CFrame.new(0, 0, 0)
	if scale ~= 1 then
		model:ScaleTo(scale)
	end
	local size = model:GetExtentsSize()
	local root = Instance.new("Part")
	root.Name = "Root"
	root.Anchored = true
	root.CanCollide = false
	root.CanTouch = false
	root.CanQuery = false
	root.Transparency = 1
	root.Size = Vector3.new(2, 2, 2)
	root.CFrame = CFrame.new(0, size.Y * 0.5, 0)
	root.PivotOffset = CFrame.new(0, -size.Y * 0.5, 0) -- Pivot liegt an den Füßen
	-- Alles an den Root schweißen: dann muss beim Bewegen nur ein Teil repliziert werden
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			local weld = Instance.new("Weld")
			weld.Part0 = root
			weld.Part1 = d
			weld.C0 = root.CFrame:Inverse() * d.CFrame
			weld.Parent = d
			d.Anchored = false
			d.Massless = true
		end
	end
	root.Parent = model
	model.PrimaryPart = root
	model:SetAttribute("Height", size.Y)
	return model
end

function Models.Build(enemyId: string, scaleOverride: number?): Model
	local def = Config.Enemies[enemyId]
	local model = Instance.new("Model")
	model.Name = def.name
	local style = Styles[def.style] or Styles.elf
	style(model)
	-- Secret-/Event-Varianten: eigene Farbe und Material, Augen leuchten weiter
	if def.tint then
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") and d.Material ~= NEON then
				d.Color = d.Color:Lerp(def.tint, 0.7)
				if def.tintMaterial then
					d.Material = def.tintMaterial
				end
			end
		end
	end
	return finish(model, scaleOverride or def.scale)
end

-- Schneeball (wird auch beim Start verwendet), optional mit Skin.
-- Aufbau: Hauptkugel + eingedrückte Schneeklumpen (machen das Rollen sichtbar) + leichtes Eigenleuchten in der Nacht.
-- Die Klumpen hängen per Weld an der Kugel; Models.ResizeSnowball passt alles an eine neue Größe an.
local CLUMP_DIRS = {
	Vector3.new(1, 0.3, 0.2), Vector3.new(-0.6, 0.7, 0.5), Vector3.new(0.2, -0.4, 1), Vector3.new(-0.3, 0.2, -1),
	Vector3.new(0.7, -0.6, -0.4), Vector3.new(-1, -0.2, -0.1), Vector3.new(0.1, 1, -0.3),
}

function Models.ResizeSnowball(ball: BasePart, diameter: number)
	ball.Size = Vector3.new(diameter, diameter, diameter)
	for _, clump in ball:GetChildren() do
		if clump:IsA("BasePart") and clump.Name == "Clump" then
			local weld = clump:FindFirstChildOfClass("Weld")
			local dir = clump:GetAttribute("Dir") :: Vector3
			local k = clump:GetAttribute("K") :: number
			local s = diameter * k
			clump.Size = Vector3.new(s, s, s)
			if weld and dir then
				weld.C0 = CFrame.new(dir * (diameter * 0.5 - s * 0.32))
			end
		end
	end
	local glow = ball:FindFirstChild("Glow") :: PointLight?
	if glow then
		glow.Range = math.clamp(diameter * 1.6, 6, 40)
	end
end

function Models.Snowball(diameter: number, skinId: string?): Part
	local skin = Shop.BallSkinById[skinId or "snow"] or Shop.BallSkinById.snow
	local ball = Instance.new("Part")
	ball.Name = "Snowball"
	ball.Shape = Enum.PartType.Ball
	ball.Material = skin.material
	ball.Color = skin.color
	ball.Anchored = true
	ball.CanCollide = false
	ball.CanTouch = false
	ball.CanQuery = false
	ball.CastShadow = true
	-- Klumpen: etwas hellere/dunklere Schneebrocken in der Oberfläche
	for i, dir in CLUMP_DIRS do
		local clump = Instance.new("Part")
		clump.Name = "Clump"
		clump.Shape = Enum.PartType.Ball
		clump.Material = skin.material
		clump.Color = skin.color:Lerp(if i % 2 == 0 then Color3.new(1, 1, 1) else Color3.fromRGB(120, 150, 200), 0.12)
		clump.CanCollide = false
		clump.CanTouch = false
		clump.CanQuery = false
		clump.Massless = true
		clump.CastShadow = false
		clump:SetAttribute("Dir", dir.Unit)
		clump:SetAttribute("K", 0.2 + (i % 3) * 0.05)
		local weld = Instance.new("Weld")
		weld.Part0 = ball
		weld.Part1 = clump
		weld.Parent = clump
		clump.Parent = ball
	end
	-- Eigenleuchten: der Schneeball ist in der Nacht immer das hellste Objekt um den Spieler
	local glow = Instance.new("PointLight")
	glow.Name = "Glow"
	glow.Color = skin.sparkle or Color3.fromRGB(150, 225, 255)
	glow.Brightness = if skin.sparkle then 1.4 else 0.7
	glow.Shadows = false
	glow.Parent = ball
	-- Funkelnder Pulverschnee, der von der Oberfläche stiebt
	local dust = Instance.new("ParticleEmitter")
	dust.Name = "Dust"
	dust.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	dust.Color = ColorSequence.new(skin.sparkle or Color3.fromRGB(220, 245, 255))
	dust.LightEmission = 0.7
	dust.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 0) })
	dust.Transparency = NumberSequence.new(0.2, 1)
	dust.Rate = if skin.sparkle then 14 else 6
	dust.Lifetime = NumberRange.new(0.6, 1.2)
	dust.Speed = NumberRange.new(1, 3)
	dust.SpreadAngle = Vector2.new(180, 180)
	dust.Parent = ball
	if skin.fire then
		local fire = Instance.new("Fire")
		fire.Size = 4
		fire.Heat = 6
		fire.Color = Color3.fromRGB(255, 120, 30)
		fire.SecondaryColor = Color3.fromRGB(255, 220, 90)
		fire.Parent = ball
	end
	Models.ResizeSnowball(ball, diameter)
	return ball
end

----------------------------------------------------------------------
-- Kamera: das Werkzeug des Spiels. Objektiv zeigt nach -Z (nach vorne), Blitz oben.
----------------------------------------------------------------------
local function camPart(tool: Tool, handle: BasePart, size: Vector3, offset: CFrame, color: Color3, material: Enum.Material?, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Size = size
	p.Color = color
	p.Material = material or SMOOTH
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	if shape then
		p.Shape = shape
	end
	p.CFrame = handle.CFrame * offset
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = handle
	weld.Part1 = p
	weld.Parent = p
	p.Parent = tool
	return p
end

function Models.Camera(cameraId: string?): Tool
	local def = Cameras.ById[cameraId or Cameras.Default] or Cameras.ById[Cameras.Default]
	local tool = Instance.new("Tool")
	tool.Name = def.name
	tool.ToolTip = "Halte FOTO gedrückt"
	tool.CanBeDropped = false
	tool.RequiresHandle = true
	tool:SetAttribute("CameraId", def.id)
	tool.Grip = CFrame.new(0, -0.2, 0.15)

	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.5, 0.9, 0.5)
	handle.Transparency = 1
	handle.CanCollide = false
	handle.CanQuery = false
	handle.CanTouch = false
	handle.Massless = true
	handle.Parent = tool

	camPart(tool, handle, Vector3.new(1.6, 1.0, 0.8), CFrame.new(0.4, 0.55, 0), def.body, Enum.Material.Leather)
	camPart(tool, handle, Vector3.new(1.62, 0.18, 0.82), CFrame.new(0.4, 0.95, 0), def.trim, Enum.Material.Metal)
	camPart(tool, handle, Vector3.new(0.6, 0.7, 0.7), CFrame.new(0.4, 0.55, -0.6) * CFrame.Angles(0, rad(90), 0), rgb(20, 20, 22), Enum.Material.Metal, CYL)
	local glass = camPart(tool, handle, Vector3.new(0.06, 0.55, 0.55), CFrame.new(0.4, 0.55, -0.92) * CFrame.Angles(0, rad(90), 0), rgb(40, 60, 90), Enum.Material.Glass, CYL)
	glass.Reflectance = 0.4
	camPart(tool, handle, Vector3.new(0.5, 0.4, 0.4), CFrame.new(0.4, 1.25, -0.05), rgb(30, 30, 32), Enum.Material.Metal)
	local bulb = camPart(tool, handle, Vector3.new(0.38, 0.32, 0.12), CFrame.new(0.4, 1.25, -0.27), def.color, NEON)
	bulb.Name = "Flash"
	bulb.Transparency = 0.5
	local light = Instance.new("SpotLight")
	light.Name = "FlashLight"
	light.Face = Enum.NormalId.Front
	light.Angle = 70
	light.Range = 60
	light.Brightness = 0
	light.Color = def.color
	light.Shadows = true
	light.Parent = bulb
	camPart(tool, handle, Vector3.new(0.25, 0.25, 0.25), CFrame.new(-0.2, 1.0, 0.1), rgb(150, 30, 30), Enum.Material.Metal)
	local shutter = Instance.new("Sound")
	shutter.Name = "Shutter"
	shutter.SoundId = "rbxasset://sounds/clickfast.wav"
	shutter.Volume = 0.9
	shutter.PlaybackSpeed = 0.6
	shutter.Parent = handle
	return tool
end

return Models
