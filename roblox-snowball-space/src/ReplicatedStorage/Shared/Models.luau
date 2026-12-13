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

-- ein Zahn als Dreieck, von vorn (-Z) gesehen; down = zeigt nach unten
local function tooth(m: Model, cf: CFrame, w: number, h: number, down: boolean, flip: boolean, color: Color3)
	local base = cf * CFrame.Angles(0, 0, if down then rad(180) else 0) * CFrame.Angles(0, rad(if flip then -90 else 90), 0)
	W(m, Vector3.new(0.07, h, w), base, color)
end

-- spitze, gezackte Zähne in einem dunklen Maul
local function fangs(m: Model, y: number, z: number, width: number, height: number, toothColor: Color3?, x: number?)
	local cx = x or 0
	P(m, Vector3.new(width, height, 0.12), at(cx, y, z + 0.04), rgb(16, 0, 4))
	local count = math.max(4, math.floor(width / 0.2))
	local w = width / count
	for i = 0, count - 1 do
		local tx = cx - width / 2 + (i + 0.5) * w
		local col = toothColor or rgb(232, 226, 205)
		tooth(m, at(tx, y + height / 2 - height * 0.22, z - 0.04), w * 0.95, height * 0.46, true, i % 2 == 0, col)
		tooth(m, at(tx, y - height / 2 + height * 0.2, z - 0.04), w * 0.9, height * 0.4, false, i % 2 == 1, col)
	end
end

-- Punkt auf einer Kugel-Vorderseite, nach außen ausgerichtet (-Z zeigt vom Kopf weg)
local function surf(c: Vector3, r: number, dx: number, dy: number, out: number?): CFrame
	local dz = math.sqrt(math.max(r * r - dx * dx - dy * dy, 0.01))
	local p = c + Vector3.new(dx, dy, -dz)
	local n = (p - c).Unit
	local o = out or 0
	return CFrame.lookAt(p + n * o, p + n * (1 + o))
end

-- flache Scheibe auf einer Fläche (Achse entlang -Z des Rahmens)
local function disc(m: Model, cf: CFrame, d: number, t: number, color: Color3, material: Enum.Material?): Part
	return P(m, Vector3.new(t, d, d), cf * CFrame.Angles(0, rad(90), 0), color, material, CYL)
end

local function glow(m: Model, pos: Vector3, color: Color3, range: number?)
	local g = P(m, Vector3.new(0.1, 0.1, 0.1), CFrame.new(pos), color)
	g.Transparency = 1
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = range or 10
	light.Brightness = 2.5
	light.Shadows = false
	light.Parent = g
end

-- hohle Augen auf einer Kugel: Rand, schwarze Höhle, winziger glühender Punkt
local function hollowEyes(m: Model, c: Vector3, r: number, dy: number, spread: number, d: number, rim: Color3?, pupil: Color3)
	for _, s in { -1, 1 } do
		if rim then
			disc(m, surf(c, r, s * spread, dy, 0.02), d * 1.3, 0.1, rim)
		end
		disc(m, surf(c, r, s * spread, dy, 0.06), d, 0.1, rgb(3, 2, 3))
		ball(m, surf(c, r, s * spread, dy, 0.12).Position, d * 0.22, pupil, NEON)
	end
	glow(m, surf(c, r, 0, dy, 0.6).Position, pupil)
end

-- breites Grinsen entlang einer Kopfkugel, Mundwinkel weit nach oben gezogen
local function grin(m: Model, c: Vector3, r: number, dy: number, width: number, height: number, n: number, curve: number, toothColor: Color3, gum: Color3)
	for i = 0, n - 1 do
		local u = ((i + 0.5) / n) * 2 - 1
		local cf = surf(c, r, u * width / 2, dy + curve * u * u, 0.02)
		local h = height * (1 - 0.45 * u * u)
		local segW = width / n * 1.25
		P(m, Vector3.new(segW, h, 0.1), cf, gum)
		tooth(m, cf * CFrame.new(0, h / 2 - h * 0.22, -0.06), segW * 0.9, h * 0.46, true, i % 2 == 0, toothColor)
		tooth(m, cf * CFrame.new(0, -h / 2 + h * 0.2, -0.06), segW * 0.85, h * 0.4, false, i % 2 == 1, toothColor)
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

-- Spuk-Schneemann: klumpig und schief, rot umrandete hohle Augen, Grinsen bis zu den Ohren, Äste als Finger
Styles.snowman = function(m)
	local snow = rgb(204, 208, 216)
	local v = Vector3.new
	ball(m, v(0, 1.7, 0), 3.6, snow, Enum.Material.Snow)
	ball(m, v(0.9, 1.1, -0.8), 1.5, snow, Enum.Material.Snow)
	ball(m, v(-1.0, 0.9, 0.6), 1.3, snow, Enum.Material.Snow)
	ball(m, v(0.15, 4.25, 0), 2.7, snow, Enum.Material.Snow)
	ball(m, v(-0.55, 4.6, -0.7), 1.1, snow, Enum.Material.Snow)
	local hx = -0.3
	local head = v(hx, 6.4, -0.1)
	local hr = 1.15
	ball(m, head, hr * 2, rgb(222, 224, 228), Enum.Material.Snow)
	-- rot entzündete, weit aufgerissene Augen
	hollowEyes(m, head, hr, 0.28, 0.44, 0.5, rgb(150, 20, 28), rgb(255, 40, 30))
	-- Grinsen von Ohr zu Ohr mit roten Lippen
	grin(m, head, hr, -0.58, 1.6, 0.42, 10, 0.22, rgb(236, 232, 214), rgb(110, 8, 18))
	limb(m, head + v(0, -0.05, -hr + 0.1), head + v(0.2, -0.15, -hr - 0.8), 0.2, rgb(170, 78, 26))
	-- schiefer Zylinder mit rotem Band
	local hatCf = CFrame.new(hx + 0.15, 7.55, 0) * CFrame.Angles(0, 0, rad(-14))
	P(m, Vector3.new(0.22, 2.6, 2.6), hatCf * CFrame.Angles(0, 0, rad(90)), rgb(14, 14, 16), SMOOTH, CYL)
	P(m, Vector3.new(1.7, 1.6, 1.6), hatCf * CFrame.new(0, 0.9, 0) * CFrame.Angles(0, 0, rad(90)), rgb(14, 14, 16), SMOOTH, CYL)
	P(m, Vector3.new(0.32, 1.63, 1.63), hatCf * CFrame.new(0, 0.32, 0) * CFrame.Angles(0, 0, rad(90)), rgb(120, 10, 20), SMOOTH, CYL)
	ball(m, (hatCf * CFrame.new(0.6, 0.35, -0.7)).Position, 0.3, rgb(30, 90, 40))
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

-- Frostgeist: schwebender Totenkopf-Nikolaus im schwarzen Pelzmantel, Zuckerstangen-Sense, Frostatem
Styles.wraith = function(m)
	local robe = rgb(14, 14, 18)
	local fur = rgb(214, 214, 218)
	local bone = rgb(226, 218, 196)
	local v = Vector3.new
	local core = limb(m, v(0, 1.6, 0), v(0, 6.2, 0), 1.7, robe, FABRIC)
	core.Transparency = 0.1
	strips(m, v(0, 0, 0), 1.45, 6.0, 0.2, 18, robe, FABRIC, 0.1)
	strips(m, v(0, 0, 0), 1.6, 1.3, 0.3, 14, fur, FABRIC, 0.15)
	P(m, Vector3.new(0.5, 4.4, 0.2), at(0, 3.9, -1.0), fur, FABRIC)
	P(m, Vector3.new(3.0, 1.0, 1.7), at(0, 5.9, 0), robe, FABRIC)
	-- Kapuze mit Pelzrand
	local hood = v(0, 7.1, 0.15)
	ball(m, hood, 2.5, robe, FABRIC)
	for i = 0, 13 do
		local a = (i / 14) * math.pi * 2
		ball(m, v(math.cos(a) * 0.95, 7.0 + math.sin(a) * 1.05, -0.85), 0.5, fur, FABRIC)
	end
	-- Kapuzenzipfel hängt nach hinten
	local pts = { v(0, 8.2, 0.3), v(0.2, 8.9, 0.9), v(0.6, 8.8, 1.7) }
	for i = 1, #pts - 1 do
		limb(m, pts[i], pts[i + 1], 1.1 - i * 0.35, robe, FABRIC)
	end
	ball(m, v(0.65, 8.6, 1.8), 0.5, fur, FABRIC)
	-- Totenschädel
	local skull = v(0, 7.05, -0.35)
	ball(m, skull, 1.45, bone)
	P(m, Vector3.new(0.9, 0.5, 0.7), at(0, 6.35, -0.65), bone)
	hollowEyes(m, skull, 0.72, 0.1, 0.27, 0.38, nil, rgb(110, 220, 255))
	tooth(m, surf(skull, 0.72, 0, -0.2, 0.05), 0.2, 0.22, true, false, rgb(20, 16, 16))
	for i = -2, 2 do
		P(m, Vector3.new(0.12, 0.2, 0.08), at(i * 0.15, 6.3, -1.02), rgb(240, 236, 220))
	end
	P(m, Vector3.new(0.8, 0.04, 0.06), at(0, 6.3, -1.05), rgb(30, 24, 22))
	-- Knochenhände
	for _, s in { -1, 1 } do
		local hand = v(s * 1.8, 4.0, -2.0)
		chain(m, { v(s * 1.4, 5.8, -0.2), v(s * 2.1, 4.8, -1.0), hand }, 0.6, robe, FABRIC)
		claws(m, hand, v(0, -0.4, -1), 4, 1.2, bone)
	end
	-- Zuckerstangen-Sense: rot-weißer Stiel, gebogene Krücke, fahle Eisklinge
	local sx, sz = 2.05, -2.0
	for i = 0, 13 do
		local c = if i % 2 == 0 then rgb(150, 16, 26) else rgb(230, 228, 222)
		P(m, Vector3.new(0.3, 0.6, 0.3), at(sx, 0.4 + i * 0.6, sz), c)
	end
	local crook = { v(sx, 8.6, sz), v(sx, 9.3, sz - 0.3), v(sx, 9.5, sz - 0.9), v(sx, 9.2, sz - 1.4) }
	for i = 1, #crook - 1 do
		limb(m, crook[i], crook[i + 1], 0.3, if i % 2 == 0 then rgb(230, 228, 222) else rgb(150, 16, 26))
	end
	W(m, Vector3.new(0.08, 0.7, 3.2), at(sx, 9.0, sz + 1.6) * CFrame.Angles(rad(8), 0, 0), rgb(170, 220, 240), Enum.Material.Ice)
	local light = Instance.new("PointLight")
	light.Color = rgb(110, 200, 255)
	light.Range = 16
	light.Brightness = 1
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
	sockets(m, 5.95, -0.8, 0.5, 0.38, rgb(255, 70, 40))
	-- wütende Zuckerguss-Brauen und Zickzack-Rand
	for _, sd in { -1, 1 } do
		P(m, Vector3.new(0.75, 0.16, 0.07), at(sd * 0.48, 6.42, -0.78) * CFrame.Angles(0, 0, rad(sd * 24)), icing)
	end
	for i = 0, 17 do
		local a = (i / 18) * math.pi * 2
		P(m, Vector3.new(0.34, 0.09, 0.05), at(math.cos(a) * 1.08, 5.55 + math.sin(a) * 1.08, -0.75) * CFrame.Angles(0, 0, a + (if i % 2 == 0 then 0.6 else -0.6)), icing)
	end
	fangs(m, 5.0, -0.8, 1.7, 0.7, icing)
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
	local fur = rgb(34, 24, 22)
	local face = rgb(16, 12, 14)
	local gold = rgb(176, 138, 58)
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
	-- rot glühende Augen mit hellem Rand, zornige Brauenwülste
	hollowEyes(m, v(0, 6.5, -0.4), 0.9, 0.35, 0.4, 0.4, rgb(140, 12, 16), rgb(255, 30, 20))
	for _, s in { -1, 1 } do
		P(m, Vector3.new(0.7, 0.2, 0.35), surf(v(0, 6.5, -0.4), 0.9, s * 0.4, 0.7, 0.05) * CFrame.Angles(0, 0, rad(s * 22)), face)
	end
	fangs(m, 5.85, -1.97, 1.05, 0.55)
	for _, s in { -1, 1 } do
		W(m, Vector3.new(0.12, 0.8, 0.22), at(s * 0.32, 5.5, -2.0), rgb(236, 230, 214))
	end
	-- lange rote Zunge
	local tongue = { v(0, 5.7, -1.95), v(0.1, 4.9, -2.35), v(0.25, 4.1, -2.4), v(0.05, 3.5, -2.2), v(-0.1, 3.2, -2.0) }
	for i = 1, #tongue - 1 do
		limb(m, tongue[i], tongue[i + 1], 0.36 - i * 0.04, rgb(170, 20, 40))
	end
	for _, s in { -1, 1 } do
		W(m, Vector3.new(0.2, 0.5, 1.1), at(s * 1.05, 6.9, -0.3) * CFrame.Angles(0, rad(s * 100), rad(s * -15)), face)
		-- goldene, eingerollte Widderhörner
		horn(m, v(s * 0.6, 7.3, -0.3), { v(s * 0.5, 0.9, 0.4), v(s * 0.8, 0.4, 0.6), v(s * 0.6, -0.5, 0.3), v(s * 0.1, -0.7, -0.3), v(s * -0.2, -0.3, -0.5) }, 0.65, gold)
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

-- Der Dunkle Weihnachtsmann: riesig und gebeugt, Porzellanmaske mit hohlen Augen und endlosem Grinsen,
-- verfilzter grauer Bart, verdreckter roter Mantel, Spinnenfinger und ein Sack, in dem sich etwas bewegt
Styles.santa = function(m)
	local suit = rgb(118, 14, 20)
	local trim = rgb(196, 188, 172)
	local mask = rgb(236, 226, 206)
	local v = Vector3.new
	for _, s in { -1, 1 } do
		P(m, Vector3.new(1.25, 1.4, 1.7), at(s * 0.85, 0.7, -0.2), rgb(12, 10, 10))
		P(m, Vector3.new(1.45, 0.45, 1.5), at(s * 0.85, 1.5, 0), trim, FABRIC)
		limb(m, v(s * 0.85, 1.5, 0), v(s * 0.95, 3.3, 0.1), 1.15, suit, FABRIC)
	end
	-- gebeugter Mantel
	local torso = CFrame.new(0, 4.9, 0) * CFrame.Angles(rad(-14), 0, 0)
	P(m, Vector3.new(4.0, 4.2, 2.8), torso, suit, FABRIC)
	ball(m, v(0, 4.3, -0.6), 3.4, suit, FABRIC)
	P(m, Vector3.new(0.75, 4.3, 0.25), torso * CFrame.new(0, 0, -1.45), trim, FABRIC)
	P(m, Vector3.new(4.15, 0.55, 3.0), at(0, 3.55, -0.15), rgb(14, 12, 12))
	P(m, Vector3.new(0.95, 0.75, 0.12), at(0, 3.55, -1.72), rgb(168, 130, 46), Enum.Material.Metal)
	P(m, Vector3.new(4.3, 0.6, 3.2), at(0, 2.75, 0), trim, FABRIC)
	strips(m, v(0, 0, 0), 2.0, 2.6, 1.6, 18, suit, FABRIC)
	-- Schultern und lange Arme mit Spinnenfingern
	for _, s in { -1, 1 } do
		local shoulder = v(s * 2.0, 6.4, -0.6)
		local elbow = v(s * 2.75, 4.9, -1.5)
		local hand = v(s * 2.3, 3.6, -2.7)
		chain(m, { shoulder, elbow, hand }, 1.0, suit, FABRIC)
		P(m, Vector3.new(0.55, 1.3, 1.3), CFrame.lookAt(elbow:Lerp(hand, 0.78), hand) * CFrame.Angles(0, rad(90), 0), trim, FABRIC, CYL)
		ball(m, hand, 0.85, rgb(22, 18, 18), FABRIC)
		claws(m, hand, v(s * 0.1, -0.2, -1), 4, 1.6, rgb(40, 34, 34))
	end
	-- Kopf weit nach vorn geschoben
	local head = v(0, 8.0, -1.4)
	local hr = 1.25
	limb(m, v(0, 6.6, -0.6), head, 1.3, suit, FABRIC)
	ball(m, head, hr * 2, mask)
	hollowEyes(m, head, hr, 0.3, 0.46, 0.62, nil, rgb(255, 20, 30))
	for _, s in { -1, 1 } do
		-- gemalte Brauen, rosige Bäckchen
		P(m, Vector3.new(0.6, 0.1, 0.06), surf(head, hr, s * 0.5, 0.72, 0.03) * CFrame.Angles(0, 0, rad(s * -18)), rgb(60, 50, 46))
		disc(m, surf(head, hr, s * 0.78, -0.15, 0.03), 0.48, 0.05, rgb(214, 120, 120))
	end
	ball(m, surf(head, hr, 0, 0.0, 0.05).Position, 0.42, rgb(220, 150, 140))
	grin(m, head, hr, -0.45, 1.9, 0.42, 14, 0.38, rgb(240, 236, 220), rgb(40, 4, 8))
	-- verfilzter Bart und Schnurrbart
	-- verfilzter Bart: Büschel entlang des Kiefers, darunter lange Strähnen
	for i = 0, 8 do
		local u = (i / 8) * 2 - 1
		ball(m, surf(head, hr, u * 1.0, -0.95 + 0.25 * u * u, -0.1).Position, 0.75 - math.abs(u) * 0.2, rgb(168, 162, 150), FABRIC)
	end
	strips(m, v(0, 0, -1.75), 0.85, 6.9, 4.6, 14, rgb(160, 154, 142), FABRIC)
	-- Mütze mit schmutzigem Pelz und hängendem Zipfel
	local brim = CFrame.new(0, 8.95, -1.35) * CFrame.Angles(rad(-12), 0, 0)
	P(m, Vector3.new(0.6, 2.75, 2.75), brim * CFrame.Angles(0, 0, rad(90)), trim, FABRIC, CYL)
	ball(m, (brim * CFrame.new(0, 0.45, 0)).Position, 2.3, suit, FABRIC)
	local pts = { (brim * CFrame.new(0, 0.9, 0.1)).Position, v(0.3, 10.5, -0.7), v(1.0, 10.6, 0.0), v(1.5, 9.7, 0.4) }
	for i = 1, #pts - 1 do
		limb(m, pts[i], pts[i + 1], 1.6 - i * 0.4, suit, FABRIC)
	end
	ball(m, v(1.55, 9.45, 0.45), 0.75, trim, FABRIC)
	-- Sack auf dem Rücken, ausgebeult von etwas, das sich darin bewegt
	ball(m, v(0, 5.6, 2.4), 3.6, rgb(54, 40, 28), FABRIC)
	ball(m, v(0.9, 6.8, 2.2), 1.6, rgb(48, 36, 24), FABRIC)
	ball(m, v(-1.0, 6.2, 3.1), 1.4, rgb(48, 36, 24), FABRIC)
	limb(m, v(-1.4, 6.6, -0.6), v(-0.6, 7.6, 2.2), 0.2, rgb(70, 52, 30), FABRIC)
	for _, s in { -1, 1 } do
		ball(m, v(s * 0.55, 5.9, 4.15), 0.22, rgb(255, 200, 60), NEON)
	end
end

-- Biss-Kugel: Christbaumkugel mit Haifischmaul, krabbelt auf dünnen Drahtbeinen
Styles.bauble = function(m)
	local glass = rgb(150, 18, 28)
	local wire = rgb(40, 38, 40)
	local v = Vector3.new
	local c = v(0, 3.3, 0)
	local r = 1.6
	local orb = ball(m, c, r * 2, glass, Enum.Material.Glass)
	orb.Reflectance = 0.25
	-- Goldband und Glitzerstreifen
	P(m, Vector3.new(0.18, 2.86, 2.86), CFrame.new(c + v(0, 0.75, 0)) * CFrame.Angles(0, 0, rad(90)), rgb(190, 150, 60), Enum.Material.Foil, CYL)
	-- Metallkappe und Aufhänger
	P(m, Vector3.new(0.6, 0.9, 0.9), CFrame.new(c + v(0, r + 0.15, 0)) * CFrame.Angles(0, 0, rad(90)), rgb(170, 170, 176), Enum.Material.Metal, CYL)
	limb(m, c + v(-0.25, r + 0.5, 0), c + v(0, r + 1.0, 0), 0.08, rgb(170, 170, 176), Enum.Material.Metal)
	limb(m, c + v(0, r + 1.0, 0), c + v(0.25, r + 0.5, 0), 0.08, rgb(170, 170, 176), Enum.Material.Metal)
	-- schiefe gelbe Augen und riesiges Maul
	for _, s in { -1, 1 } do
		P(m, Vector3.new(0.5, 0.16, 0.08), surf(c, r, s * 0.55, 0.55, 0.03) * CFrame.Angles(0, 0, rad(s * -16)), rgb(255, 210, 60), NEON)
	end
	glow(m, c + v(0, 0.5, -r - 0.6), rgb(255, 200, 60), 9)
	grin(m, c, r, -0.25, 2.6, 1.05, 14, 0.25, rgb(246, 240, 220), rgb(30, 2, 6))
	-- sechs Spinnenbeine aus Draht
	for _, sd in { -1, 1 } do
		for k = -1, 1 do
			local dir = Vector3.new(sd, 0, k * 0.85).Unit
			local root = c + dir * (r * 0.8) + v(0, -0.3, 0)
			local knee = c + dir * (r + 1.3) + v(0, 1.4, 0)
			local foot = Vector3.new(c.X, 0.1, c.Z) + dir * (r + 2.4)
			chain(m, { root, knee, foot }, 0.16, wire, Enum.Material.Metal)
		end
	end
end

-- Moder-Nikolaus: ausgemergelter, grauer Untoter im verblichenen Mantel, Bart wie Spinnweben, Hände nach dir ausgestreckt
Styles.rotten = function(m)
	local coat = rgb(92, 22, 26)
	local skin = rgb(122, 128, 116)
	local trim = rgb(150, 146, 136)
	local v = Vector3.new
	for _, s in { -1, 1 } do
		P(m, Vector3.new(0.75, 1.0, 1.1), at(s * 0.55, 0.5, -0.15), rgb(14, 12, 12))
		chain(m, { v(s * 0.55, 3.6, 0), v(s * 0.62, 2.0, -0.15), v(s * 0.55, 0.9, 0) }, 0.55, coat, FABRIC)
	end
	local torso = CFrame.new(0, 4.9, 0) * CFrame.Angles(rad(-18), 0, rad(6))
	P(m, Vector3.new(2.3, 3.0, 1.4), torso, coat, FABRIC)
	P(m, Vector3.new(0.45, 3.05, 0.2), torso * CFrame.new(0, 0, -0.72), trim, FABRIC)
	P(m, Vector3.new(2.4, 0.35, 1.5), at(0, 3.55, -0.15), rgb(20, 16, 14))
	strips(m, v(0, 0, 0), 1.15, 3.8, 2.4, 14, coat, FABRIC)
	strips(m, v(0, 0, 0), 1.25, 3.5, 3.0, 10, trim, FABRIC, 0.2)
	-- Arme nach vorn gestreckt
	for _, s in { -1, 1 } do
		local hand = v(s * 0.9, 5.6, -2.8)
		chain(m, { v(s * 1.25, 6.0, -0.4), v(s * 1.3, 5.6, -1.6), hand }, 0.45, coat, FABRIC)
		ball(m, v(s * 1.15, 5.6, -2.2), 0.55, trim, FABRIC)
		claws(m, hand, v(s * 0.2, 0.15, -1), 5, 1.0, skin)
	end
	-- eingefallener Kopf, schief geneigt
	local head = v(0.25, 7.05, -1.05)
	local hr = 0.85
	limb(m, v(0, 6.2, -0.5), head, 0.55, skin)
	ball(m, head, hr * 2, skin)
	hollowEyes(m, head, hr, 0.2, 0.32, 0.42, rgb(60, 50, 50), rgb(230, 240, 255))
	ball(m, surf(head, hr, 0, -0.05, 0.05).Position, 0.28, rgb(100, 104, 94))
	fangs(m, head.Y - 0.48, head.Z - 0.62, 0.7, 0.5, rgb(200, 190, 150), head.X)
	strips(m, head + v(0, 0, -0.2), 0.55, head.Y - 0.3, head.Y - 2.6, 12, rgb(180, 178, 170), FABRIC, 0.15)
	-- Spinnweben-Haar
	strips(m, head + v(0, 0, 0.1), 0.75, head.Y + 0.3, head.Y - 0.9, 10, rgb(170, 168, 160), FABRIC, 0.3)
	-- zerknautschte Mütze
	P(m, Vector3.new(1.9, 0.45, 1.9), CFrame.new(head + v(0, 0.75, 0)) * CFrame.Angles(0, 0, rad(-12)), trim, FABRIC)
	local pts = { head + v(0, 0.9, 0), head + v(-0.3, 1.6, 0.3), head + v(-0.9, 1.5, 0.8), head + v(-1.2, 0.9, 1.0) }
	for i = 1, #pts - 1 do
		limb(m, pts[i], pts[i + 1], 1.4 - i * 0.35, coat, FABRIC)
	end
	ball(m, head + v(-1.25, 0.75, 1.05), 0.45, trim, FABRIC)
end

-- Der Tiefenwurm: ein riesiger, gepanzerter Wurm, der sich aus dem Boden bäumt. Rundes Maul voller Zahnreihen.
Styles.worm = function(m)
	local v = Vector3.new
	local plate = rgb(58, 48, 70)
	local belly = rgb(120, 96, 110)
	-- Erdhügel, aus dem er kommt
	P(m, Vector3.new(0.8, 7, 7), at(0, 0.3, 2.2) * CFrame.Angles(0, 0, rad(90)), rgb(40, 34, 30), Enum.Material.Slate, CYL)
	for i = 1, 6 do
		local a = i / 6 * math.pi * 2
		P(m, Vector3.new(1.4, 0.8, 1.1), CFrame.new(math.cos(a) * 3, 0.5, 2.2 + math.sin(a) * 3) * CFrame.Angles(rad(20), a, 0), rgb(50, 44, 40), Enum.Material.Slate)
	end
	-- Körper als Bogen aus Segmenten
	local pts = {}
	for i = 0, 9 do
		local t = i / 9
		table.insert(pts, v(math.sin(t * 2.2) * 0.6, 0.6 + math.sin(t * math.pi * 0.62) * 6.6, 2.4 - t * 3.6))
	end
	for i, pt in pts do
		local d = 2.9 - i * 0.07
		ball(m, pt, d, plate, Enum.Material.Slate)
		-- Panzerringe
		local nextPt = pts[math.min(i + 1, #pts)]
		local dir = if (nextPt - pt).Magnitude > 0.01 then (nextPt - pt).Unit else v(0, 1, 0)
		P(m, Vector3.new(0.35, d * 1.08, d * 1.08), CFrame.lookAt(pt, pt + dir) * CFrame.Angles(0, rad(90), 0), rgb(36, 30, 46), Enum.Material.Basalt, CYL)
		if i % 2 == 0 then
			ball(m, pt + v(0, -d * 0.18, d * 0.25), d * 0.55, belly, SMOOTH)
		end
	end
	-- Kopf mit rundem Maul nach vorn (-Z)
	local head = pts[#pts] + v(0, 0.6, -1.2)
	ball(m, head, 3.6, plate, Enum.Material.Slate)
	local mouthCf = CFrame.new(head + v(0, -0.1, -1.55))
	P(m, Vector3.new(0.4, 2.6, 2.6), mouthCf * CFrame.Angles(0, rad(90), 0), rgb(8, 4, 10), SMOOTH, CYL)
	P(m, Vector3.new(0.3, 3.1, 3.1), mouthCf * CFrame.new(0, 0, 0.12) * CFrame.Angles(0, rad(90), 0), rgb(150, 70, 90), SMOOTH, CYL)
	for ring = 0, 1 do
		local r = 1.05 - ring * 0.45
		local n = 12 - ring * 4
		for i = 1, n do
			local a = i / n * math.pi * 2
			local pos = (mouthCf * CFrame.new(math.cos(a) * r, math.sin(a) * r, -0.15 - ring * 0.1)).Position
			local tcf = CFrame.lookAt(pos, mouthCf.Position + v(0, 0, -0.4)) * CFrame.Angles(rad(-90), 0, 0)
			P(m, Vector3.new(0.18, 0.55 - ring * 0.12, 0.18), tcf * CFrame.new(0, 0.2, 0), rgb(235, 228, 205), SMOOTH)
		end
	end
	-- vier leuchtende Augen im Kreis
	for _, o in { v(-1.0, 0.9), v(1.0, 0.9), v(-1.35, 0.25), v(1.35, 0.25) } do
		local eye = ball(m, head + v(o.X, o.Y, -1.05), 0.42, rgb(190, 120, 255), NEON)
		eye.CastShadow = false
	end
	glow(m, head + v(0, 0, -2), rgb(170, 100, 255), 18)
	-- Fühler
	for _, sx in { -1, 1 } do
		chain(m, { head + v(sx * 1.2, 1.4, -0.4), head + v(sx * 2.2, 2.6, -1.2), head + v(sx * 2.8, 3.0, -2.4) }, 0.2, plate, Enum.Material.Slate)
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

----------------------------------------------------------------------
-- Waffen, Spitzhacke und Rüstung (keine Schwerter, keine Klingen). Der Griff zeigt nach +Y.
----------------------------------------------------------------------
local function toolPart(tool: Tool, handle: BasePart, size: Vector3, offset: CFrame, color: Color3, material: Enum.Material?, shape: Enum.PartType?): Part
	return camPart(tool, handle, size, offset, color, material, shape)
end

local function makeTool(name: string, length: number, color: Color3, material: Enum.Material): (Tool, Part)
	local tool = Instance.new("Tool")
	tool.Name = name
	tool.CanBeDropped = false
	tool.RequiresHandle = true
	tool.Grip = CFrame.new(0, -(length / 2 - 0.7), 0)
	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.32, length, 0.32)
	handle.Color = color
	handle.Material = material
	handle.CanCollide = false
	handle.CanQuery = false
	handle.CanTouch = false
	handle.Massless = true
	handle.Parent = tool
	return tool, handle
end

local WOODC = rgb(90, 62, 40)

function Models.Weapon(weaponId: string): Tool
	local def = Config.WeaponById[weaponId] or Config.WeaponById.stick
	local id = def.id
	local c = def.color
	local tool: Tool, h: Part
	if id == "copper_spear" then
		tool, h = makeTool(def.name, 7, WOODC, Enum.Material.Wood)
		toolPart(tool, h, Vector3.new(0.7, 1.7, 0.7), CFrame.new(0, 4.2, 0) * CFrame.Angles(0, rad(45), 0), c, Enum.Material.Foil)
		toolPart(tool, h, Vector3.new(0.45, 0.9, 0.45), CFrame.new(0, 5.3, 0) * CFrame.Angles(0, rad(45), 0), c, Enum.Material.Foil)
		toolPart(tool, h, Vector3.new(0.5, 0.25, 0.5), CFrame.new(0, 3.3, 0), rgb(60, 40, 30), Enum.Material.Fabric)
	elseif id == "iron_club" then
		tool, h = makeTool(def.name, 4.2, WOODC, Enum.Material.Wood)
		toolPart(tool, h, Vector3.new(2.6, 1.4, 1.4), CFrame.new(0, 2.6, 0) * CFrame.Angles(0, 0, rad(90)), c, Enum.Material.Metal, CYL)
		for i = 0, 3 do
			local a = i * math.pi / 2
			toolPart(tool, h, Vector3.new(0.5, 0.5, 0.5), CFrame.new(math.cos(a) * 0.7, 2.6, math.sin(a) * 0.7), rgb(90, 90, 100), Enum.Material.Metal, BALL)
		end
	elseif id == "ice_crossbow" then
		tool, h = makeTool(def.name, 3, rgb(70, 90, 110), Enum.Material.Metal)
		toolPart(tool, h, Vector3.new(4, 0.3, 0.3), CFrame.new(0, 1.3, 0), c, Enum.Material.Ice)
		toolPart(tool, h, Vector3.new(3.8, 0.06, 0.06), CFrame.new(0, 1.0, 0.15), rgb(220, 240, 255), NEON)
		toolPart(tool, h, Vector3.new(0.25, 1.6, 0.25), CFrame.new(0, 1.8, 0), rgb(200, 240, 255), NEON)
	elseif id == "gold_hammer" then
		tool, h = makeTool(def.name, 5, WOODC, Enum.Material.Wood)
		toolPart(tool, h, Vector3.new(2.8, 1.5, 1.5), CFrame.new(0, 2.8, 0), c, Enum.Material.Foil)
		toolPart(tool, h, Vector3.new(0.3, 1.6, 1.6), CFrame.new(1.45, 2.8, 0), rgb(200, 150, 40), Enum.Material.Foil)
		toolPart(tool, h, Vector3.new(0.3, 1.6, 1.6), CFrame.new(-1.45, 2.8, 0), rgb(200, 150, 40), Enum.Material.Foil)
	elseif id == "frost_staff" then
		tool, h = makeTool(def.name, 6, rgb(60, 70, 90), Enum.Material.Wood)
		local orb = toolPart(tool, h, Vector3.new(1.1, 1.1, 1.1), CFrame.new(0, 3.7, 0), c, NEON, BALL)
		local l = Instance.new("PointLight")
		l.Color = c
		l.Range = 10
		l.Brightness = 1
		l.Parent = orb
		toolPart(tool, h, Vector3.new(0.2, 1.7, 1.7), CFrame.new(0, 3.7, 0) * CFrame.Angles(0, 0, rad(90)), rgb(200, 230, 255), Enum.Material.Ice, CYL).Transparency = 0.5
	elseif id == "krampus_chain" then
		tool, h = makeTool(def.name, 2.2, rgb(40, 30, 30), Enum.Material.Fabric)
		for i = 1, 6 do
			toolPart(tool, h, Vector3.new(0.18, 0.7, 0.7), CFrame.new(math.sin(i * 0.6) * 0.3, 1.2 + i * 0.55, 0) * CFrame.Angles(0, if i % 2 == 0 then rad(90) else 0, 0), rgb(110, 110, 118), Enum.Material.Metal, CYL)
		end
		toolPart(tool, h, Vector3.new(0.9, 0.9, 0.9), CFrame.new(0.2, 5.0, 0), c, Enum.Material.Metal, BALL)
		toolPart(tool, h, Vector3.new(0.6, 0.6, 0.6), CFrame.new(0.2, 5.6, 0), rgb(230, 180, 80), Enum.Material.Foil)
	elseif id == "star_trident" then
		tool, h = makeTool(def.name, 7.5, rgb(40, 30, 60), Enum.Material.Metal)
		toolPart(tool, h, Vector3.new(2.2, 0.3, 0.3), CFrame.new(0, 3.8, 0), rgb(200, 180, 255), Enum.Material.Metal)
		for _, x in { -1, 0, 1 } do
			toolPart(tool, h, Vector3.new(0.25, if x == 0 then 1.8 else 1.3, 0.25), CFrame.new(x * 0.95, 4.6 + (if x == 0 then 0.25 else 0), 0), rgb(200, 180, 255), Enum.Material.Metal)
			toolPart(tool, h, Vector3.new(0.38, 0.38, 0.38), CFrame.new(x * 0.95, if x == 0 then 5.75 else 5.35, 0), c, NEON, BALL)
		end
		local l = Instance.new("PointLight")
		l.Color = c
		l.Range = 12
		l.Brightness = 1
		l.Parent = h
	else
		-- Laternenstab
		tool, h = makeTool(def.name, 4.5, WOODC, Enum.Material.Wood)
		local glass = toolPart(tool, h, Vector3.new(0.7, 0.9, 0.7), CFrame.new(0, 2.6, 0), rgb(255, 170, 90), NEON)
		glass.Transparency = 0.25
		local l = Instance.new("PointLight")
		l.Color = rgb(255, 170, 90)
		l.Range = 12
		l.Brightness = 0.8
		l.Parent = glass
		toolPart(tool, h, Vector3.new(0.9, 0.2, 0.9), CFrame.new(0, 3.1, 0), rgb(30, 30, 32), Enum.Material.Metal)
	end
	tool.ToolTip = "ANGRIFF"
	tool:SetAttribute("WeaponId", def.id)
	return tool
end

function Models.Pickaxe(): Tool
	local tool, h = makeTool("Spitzhacke", 4.2, WOODC, Enum.Material.Wood)
	toolPart(tool, h, Vector3.new(0.45, 0.5, 2.6), CFrame.new(0, 2.0, 0), rgb(120, 122, 130), Enum.Material.Metal)
	toolPart(tool, h, Vector3.new(0.3, 0.35, 0.9), CFrame.new(0, 1.85, -1.6) * CFrame.Angles(rad(-15), 0, 0), rgb(150, 152, 160), Enum.Material.Metal)
	toolPart(tool, h, Vector3.new(0.3, 0.35, 0.9), CFrame.new(0, 1.85, 1.6) * CFrame.Angles(rad(15), 0, 0), rgb(150, 152, 160), Enum.Material.Metal)
	tool.ToolTip = "GRABEN"
	tool:SetAttribute("Pickaxe", true)
	return tool
end

-- Rüstung: Teile relativ zur Rumpfmitte (UpperTorso bzw. Torso). Der Server schweißt sie an.
function Models.Armor(armorId: string): Model?
	local def = Config.ArmorById[armorId]
	if not def then
		return nil
	end
	local m = Instance.new("Model")
	m.Name = "Armor"
	local function a(size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?, shape: Enum.PartType?): Part
		local p = P(m, size, cf, color, material or def.material, shape)
		p.Anchored = false
		p.Massless = true
		return p
	end
	a(Vector3.new(2.15, 1.75, 1.2), CFrame.new(0, 0.05, 0), def.color)
	for _, sx in { -1, 1 } do
		a(Vector3.new(1.25, 0.55, 1.35), CFrame.new(sx * 1.2, 0.85, 0) * CFrame.Angles(0, 0, rad(-sx * 12)), def.trim)
	end
	a(Vector3.new(2.25, 0.3, 1.3), CFrame.new(0, -0.75, 0), def.trim)
	a(Vector3.new(1.6, 0.3, 1.25), CFrame.new(0, 0.85, 0), def.trim)
	if def.id == "fur_coat" then
		for i = -2, 2 do
			a(Vector3.new(0.55, 0.55, 0.55), CFrame.new(i * 0.38, 0.95, -0.55), def.trim, Enum.Material.Fabric, BALL)
		end
	elseif def.id == "ginger_plate" then
		for i = -3, 3 do
			a(Vector3.new(0.12, 0.3, 0.05), CFrame.new(i * 0.28, 0.25, -0.62) * CFrame.Angles(0, 0, rad(if i % 2 == 0 then 35 else -35)), def.trim, SMOOTH)
		end
		a(Vector3.new(0.3, 0.3, 0.1), CFrame.new(0, -0.2, -0.62), rgb(220, 40, 60), SMOOTH, BALL)
	elseif def.id == "ice_armor" then
		for _, p in m:GetChildren() do
			if p:IsA("BasePart") then
				p.Transparency = 0.2
			end
		end
		for _, sx in { -1, 1 } do
			a(Vector3.new(0.3, 0.9, 0.3), CFrame.new(sx * 1.25, 1.3, 0) * CFrame.Angles(0, 0, rad(-sx * 20)), rgb(200, 240, 255), Enum.Material.Ice)
		end
	elseif def.id == "krampus_fur" then
		for _, sx in { -1, 1 } do
			a(Vector3.new(0.3, 0.9, 0.3), CFrame.new(sx * 1.3, 1.35, 0) * CFrame.Angles(0, 0, rad(-sx * 30)), def.trim, Enum.Material.Foil)
		end
	elseif def.id == "aurora_armor" then
		local glowStrip = a(Vector3.new(0.18, 1.5, 0.1), CFrame.new(0, 0.05, -0.62), def.trim, NEON)
		glowStrip.CastShadow = false
		for _, sx in { -1, 1 } do
			a(Vector3.new(1.3, 0.1, 1.4), CFrame.new(sx * 1.2, 1.15, 0) * CFrame.Angles(0, 0, rad(-sx * 12)), def.trim, NEON)
		end
	end
	return m
end

return Models
