-- Models: baut alle Monster aus einfachen Bauteilen (keine externen Assets nötig).
-- Jedes Modell steht mit den Füßen auf y = 0 und schaut in Richtung -Z.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.Shared.Config)
local Weapons = require(ReplicatedStorage.Shared.Weapons)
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

-- Zwei leuchtende Augen
local function eyes(model: Model, y: number, z: number, spread: number, size: number, color: Color3)
	for _, side in { -1, 1 } do
		P(model, Vector3.new(size, size, size), at(side * spread, y, z), color, NEON, BALL)
	end
	local glow = P(model, Vector3.new(0.1, 0.1, 0.1), at(0, y, z), color)
	glow.Transparency = 1
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 8
	light.Brightness = 2
	light.Parent = glow
end

-- Zähnefletschender Mund
local function grin(model: Model, y: number, z: number, width: number)
	P(model, Vector3.new(width, 0.35, 0.1), at(0, y, z), rgb(20, 0, 0))
	local count = math.max(2, math.floor(width / 0.3))
	for i = 0, count - 1 do
		local x = -width / 2 + (i + 0.5) * (width / count)
		local up = i % 2 == 0
		P(model, Vector3.new(width / count * 0.6, 0.16, 0.12), at(x, y + (if up then 0.1 else -0.1), z - 0.02), rgb(245, 245, 230))
	end
end

local function legsAndArms(model: Model, legColor: Color3, armColor: Color3, hipY: number, shoulderY: number, bodyHalfWidth: number)
	for _, s in { -1, 1 } do
		P(model, Vector3.new(0.7, hipY, 0.7), at(s * 0.45, hipY / 2, 0), legColor)
		P(model, Vector3.new(0.6, 1.8, 0.6), at(s * (bodyHalfWidth + 0.35), shoulderY - 0.8, -0.2) * CFrame.Angles(rad(-25), 0, 0), armColor)
	end
end

-- Spitzer Hut aus gestapelten Blöcken
local function coneHat(model: Model, baseY: number, baseSize: number, height: number, color: Color3, tip: Color3?)
	local steps = 5
	for i = 0, steps - 1 do
		local t = i / steps
		local s = baseSize * (1 - t * 0.85)
		P(model, Vector3.new(s, height / steps, s), at(t * 0.25, baseY + (i + 0.5) * height / steps, t * 0.2) * CFrame.Angles(0, rad(i * 8), rad(-t * 12)), color)
	end
	if tip then
		P(model, Vector3.new(0.6, 0.6, 0.6), at(0.4, baseY + height + 0.2, 0.25), tip, SMOOTH, BALL)
	end
end

local Styles: { [string]: (Model) -> () } = {}

Styles.elf = function(m)
	local skin = rgb(160, 185, 140)
	legsAndArms(m, rgb(150, 20, 30), rgb(30, 110, 50), 1.6, 3.3, 0.9)
	P(m, Vector3.new(1.8, 1.8, 1.1), at(0, 2.5, 0), rgb(30, 110, 50))
	P(m, Vector3.new(1.85, 0.3, 1.15), at(0, 2.0, 0), rgb(25, 20, 20))
	P(m, Vector3.new(0.4, 0.3, 0.05), at(0, 2.0, -0.6), rgb(230, 190, 40), NEON)
	P(m, Vector3.new(1.4, 1.4, 1.3), at(0, 4.1, 0), skin)
	for _, s in { -1, 1 } do
		W(m, Vector3.new(0.2, 0.6, 1.1), at(s * 0.85, 4.4, 0.1) * CFrame.Angles(0, rad(s * 90), rad(s * 20)), skin)
	end
	eyes(m, 4.3, -0.67, 0.32, 0.32, rgb(255, 30, 30))
	grin(m, 3.75, -0.67, 0.9)
	P(m, Vector3.new(1.6, 0.3, 1.5), at(0, 4.9, 0), rgb(235, 235, 235))
	coneHat(m, 5.0, 1.4, 1.6, rgb(170, 20, 30), rgb(240, 240, 240))
	P(m, Vector3.new(0.18, 1.3, 0.25), at(1.45, 2.0, -1.0) * CFrame.Angles(rad(-60), 0, 0), rgb(190, 195, 200), Enum.Material.Metal)
end

Styles.snowman = function(m)
	local snow = rgb(235, 240, 248)
	P(m, Vector3.new(3.6, 3.6, 3.6), at(0, 1.8, 0), snow, Enum.Material.Snow, BALL)
	P(m, Vector3.new(2.8, 2.8, 2.8), at(0, 4.5, 0), snow, Enum.Material.Snow, BALL)
	P(m, Vector3.new(2.1, 2.1, 2.1), at(0, 6.5, 0), snow, Enum.Material.Snow, BALL)
	eyes(m, 6.75, -0.88, 0.4, 0.42, rgb(255, 20, 20))
	for i = -2, 2 do
		P(m, Vector3.new(0.22, 0.22, 0.22), at(i * 0.28, 6.05 - math.abs(i) * -0.07, -0.95), rgb(20, 20, 20), SMOOTH, BALL)
	end
	P(m, Vector3.new(1.1, 0.3, 0.3), at(0, 6.5, -1.4) * CFrame.Angles(0, rad(90), 0), rgb(235, 120, 20), SMOOTH, CYL)
	P(m, Vector3.new(0.25, 2.6, 2.6), at(0, 7.5, 0) * CFrame.Angles(0, 0, rad(90)), rgb(20, 20, 25), SMOOTH, CYL)
	P(m, Vector3.new(1.6, 1.6, 1.6), at(0, 8.3, 0) * CFrame.Angles(0, 0, rad(90)), rgb(20, 20, 25), SMOOTH, CYL)
	P(m, Vector3.new(0.3, 1.62, 1.62), at(0, 7.8, 0) * CFrame.Angles(0, 0, rad(90)), rgb(140, 10, 20), SMOOTH, CYL)
	for _, s in { -1, 1 } do
		P(m, Vector3.new(3, 0.25, 0.25), at(s * 2.4, 5.0, 0) * CFrame.Angles(0, 0, rad(s * 30)), rgb(90, 55, 30))
		P(m, Vector3.new(0.9, 0.2, 0.2), at(s * 3.6, 6.0, 0) * CFrame.Angles(0, 0, rad(s * 70)), rgb(90, 55, 30))
	end
	for i = 0, 2 do
		P(m, Vector3.new(0.35, 0.35, 0.35), at(0, 3.9 + i * 0.5, -1.35 + i * 0.05), rgb(20, 20, 20), SMOOTH, BALL)
	end
end

Styles.wraith = function(m)
	local ice = rgb(170, 220, 255)
	for i = 0, 4 do
		local s = 3.2 - i * 0.45
		local part = P(m, Vector3.new(s, 1.1, s * 0.8), at(0, 1.4 + i * 1.0, 0) * CFrame.Angles(0, rad(i * 12), 0), ice, Enum.Material.Ice)
		part.Transparency = 0.25
	end
	P(m, Vector3.new(2.0, 2.2, 1.8), at(0, 6.4, 0.1), rgb(30, 40, 70), FABRIC)
	P(m, Vector3.new(1.6, 1.6, 0.2), at(0, 6.3, -0.85), rgb(5, 5, 15))
	eyes(m, 6.5, -0.98, 0.35, 0.35, rgb(90, 230, 255))
	for _, s in { -1, 1 } do
		P(m, Vector3.new(0.5, 2.6, 0.5), at(s * 1.7, 4.4, -0.6) * CFrame.Angles(rad(-50), 0, rad(s * 15)), ice, Enum.Material.Ice)
		for f = -1, 1 do
			P(m, Vector3.new(0.12, 0.9, 0.12), at(s * 1.75 + f * 0.18, 3.6, -1.8) * CFrame.Angles(rad(-80), 0, 0), rgb(230, 250, 255), NEON)
		end
	end
	local light = Instance.new("PointLight")
	light.Color = ice
	light.Range = 18
	light.Brightness = 1.5
	light.Parent = m:FindFirstChildWhichIsA("BasePart")
end

Styles.gingerbread = function(m)
	local dough = rgb(165, 98, 45)
	local icing = rgb(250, 250, 250)
	legsAndArms(m, dough, dough, 1.8, 3.8, 1.0)
	P(m, Vector3.new(2.0, 2.2, 1.0), at(0, 2.9, 0), dough)
	P(m, Vector3.new(1.9, 1.8, 1.0), at(0, 5.0, 0), dough)
	for _, s in { -1, 1 } do
		for k = 0, 2 do
			P(m, Vector3.new(0.65, 0.12, 0.05), at(s * 0.45, 0.4 + k * 0.4, -0.37) * CFrame.Angles(0, 0, rad((k % 2 == 0 and 1 or -1) * 25)), icing)
		end
	end
	local gum = { rgb(220, 30, 40), rgb(40, 200, 80), rgb(240, 200, 30) }
	for i = 1, 3 do
		P(m, Vector3.new(0.35, 0.35, 0.35), at(0, 2.2 + i * 0.5, -0.52), gum[i], SMOOTH, BALL)
	end
	eyes(m, 5.3, -0.52, 0.45, 0.4, rgb(190, 255, 60))
	P(m, Vector3.new(1.2, 0.6, 0.08), at(0, 4.55, -0.52), rgb(30, 5, 5))
	for i = 0, 4 do
		P(m, Vector3.new(0.12, 0.25, 0.1), at(-0.45 + i * 0.22, 4.75, -0.56), icing)
		P(m, Vector3.new(0.12, 0.25, 0.1), at(-0.35 + i * 0.22, 4.35, -0.56), icing)
	end
	P(m, Vector3.new(0.5, 0.25, 0.3), at(0.7, 5.95, -0.1) * CFrame.Angles(0, 0, rad(25)), dough)
end

Styles.nutcracker = function(m)
	local red = rgb(170, 20, 30)
	local gold = rgb(230, 180, 40)
	local skin = rgb(150, 175, 140)
	for _, s in { -1, 1 } do
		P(m, Vector3.new(0.75, 1.6, 0.75), at(s * 0.45, 0.8, 0), rgb(20, 20, 20))
		P(m, Vector3.new(0.7, 1.3, 0.7), at(s * 0.45, 2.2, 0), rgb(240, 240, 240))
		P(m, Vector3.new(0.6, 2.0, 0.6), at(s * 1.35, 3.6, -0.2) * CFrame.Angles(rad(-20), 0, 0), red)
		P(m, Vector3.new(0.8, 0.3, 0.9), at(s * 1.15, 4.65, 0), gold, Enum.Material.Metal)
	end
	P(m, Vector3.new(2.0, 2.4, 1.2), at(0, 3.8, 0), red)
	P(m, Vector3.new(2.05, 0.35, 1.25), at(0, 2.9, 0), gold, Enum.Material.Metal)
	for i = 0, 2 do
		P(m, Vector3.new(0.25, 0.25, 0.1), at(0, 3.4 + i * 0.5, -0.62), gold, NEON)
	end
	P(m, Vector3.new(1.6, 1.4, 1.4), at(0, 5.7, 0), skin)
	P(m, Vector3.new(1.4, 0.6, 1.0), at(0, 4.95, -0.35), rgb(230, 230, 220))
	P(m, Vector3.new(1.3, 0.1, 0.05), at(0, 5.0, -0.86), rgb(20, 0, 0))
	eyes(m, 5.95, -0.71, 0.38, 0.35, rgb(255, 60, 60))
	P(m, Vector3.new(1.7, 2.2, 1.5), at(0, 7.5, 0), rgb(25, 25, 30), FABRIC)
	P(m, Vector3.new(0.7, 0.7, 0.1), at(0, 7.3, -0.78), gold, Enum.Material.Metal)
	P(m, Vector3.new(0.15, 3.2, 0.15), at(1.5, 3.0, -1.2), rgb(200, 200, 210), Enum.Material.Metal)
end

Styles.witch = function(m)
	local robe = rgb(110, 30, 130)
	local skin = rgb(120, 190, 90)
	for i = 0, 3 do
		local s = 2.8 - i * 0.35
		P(m, Vector3.new(s, 1.2, s * 0.8), at(0, 0.6 + i * 1.2, 0), robe, FABRIC)
	end
	P(m, Vector3.new(1.5, 1.5, 1.4), at(0, 5.6, 0), skin)
	W(m, Vector3.new(0.3, 0.5, 0.8), at(0, 5.5, -1.0) * CFrame.Angles(0, rad(180), 0), skin)
	eyes(m, 5.9, -0.72, 0.38, 0.32, rgb(255, 80, 220))
	grin(m, 5.15, -0.72, 0.9)
	P(m, Vector3.new(3.4, 0.25, 3.4), at(0, 6.45, 0), rgb(30, 20, 40))
	coneHat(m, 6.5, 1.8, 2.6, rgb(30, 20, 40), rgb(255, 80, 220))
	for i = 0, 5 do
		local c = if i % 2 == 0 then rgb(230, 30, 40) else rgb(250, 250, 250)
		P(m, Vector3.new(0.35, 0.6, 0.35), at(1.8, 0.8 + i * 0.6, -0.6), c)
	end
	P(m, Vector3.new(0.35, 0.35, 1.2), at(1.8, 4.5, -1.0), rgb(230, 30, 40))
	for _, s in { -1, 1 } do
		P(m, Vector3.new(0.6, 2.0, 0.6), at(s * 1.4, 3.6, -0.2) * CFrame.Angles(rad(-30), 0, 0), robe, FABRIC)
	end
end

local function horns(m: Model, y: number, color: Color3, size: number)
	for _, s in { -1, 1 } do
		P(m, Vector3.new(0.35, 1.1, 0.35) * size, at(s * 0.7 * size, y + 0.4 * size, 0) * CFrame.Angles(0, 0, rad(s * -35)), color)
		P(m, Vector3.new(0.28, 1.0, 0.28) * size, at(s * 1.15 * size, y + 1.15 * size, 0.15) * CFrame.Angles(rad(20), 0, rad(s * -5)), color)
		P(m, Vector3.new(0.2, 0.8, 0.2) * size, at(s * 1.0 * size, y + 1.8 * size, 0.45) * CFrame.Angles(rad(45), 0, rad(s * 30)), color)
	end
end

Styles.krampus = function(m)
	local fur = rgb(55, 38, 30)
	local face = rgb(35, 20, 18)
	for _, s in { -1, 1 } do
		P(m, Vector3.new(0.8, 1.2, 0.9), at(s * 0.55, 2.0, 0.1) * CFrame.Angles(rad(20), 0, 0), fur, FABRIC)
		P(m, Vector3.new(0.6, 1.4, 0.6), at(s * 0.55, 0.8, 0.2) * CFrame.Angles(rad(-20), 0, 0), fur, FABRIC)
		P(m, Vector3.new(0.6, 0.3, 0.8), at(s * 0.55, 0.15, 0), rgb(20, 15, 15))
		P(m, Vector3.new(0.7, 2.4, 0.7), at(s * 1.65, 3.8, -0.3) * CFrame.Angles(rad(-20), 0, rad(s * 8)), fur, FABRIC)
		P(m, Vector3.new(0.25, 0.6, 0.25), at(s * 1.75, 2.55, -0.95), rgb(230, 220, 200))
	end
	P(m, Vector3.new(2.6, 2.8, 1.5), at(0, 3.9, 0), fur, FABRIC)
	P(m, Vector3.new(2.9, 1.0, 1.7), at(0, 4.9, 0.05), rgb(75, 55, 45), FABRIC)
	for i = 0, 3 do
		P(m, Vector3.new(0.3, 0.3, 0.3), at(-1.0 + i * 0.66, 3.2 + i * 0.35, -0.78), rgb(120, 120, 130), Enum.Material.Metal, BALL)
	end
	P(m, Vector3.new(0.6, 0.6, 0.6), at(0.9, 2.7, -0.8), rgb(220, 170, 40), Enum.Material.Metal, BALL)
	P(m, Vector3.new(1.7, 1.8, 1.6), at(0, 6.0, -0.1), face)
	W(m, Vector3.new(1.2, 0.9, 0.9), at(0, 5.5, -1.2) * CFrame.Angles(0, rad(180), 0), face)
	eyes(m, 6.35, -0.92, 0.45, 0.36, rgb(255, 200, 20))
	grin(m, 5.45, -1.62, 0.8)
	P(m, Vector3.new(0.35, 0.08, 1.6), at(0, 4.9, -1.9) * CFrame.Angles(rad(-55), 0, 0), rgb(200, 30, 60))
	horns(m, 6.7, rgb(25, 18, 15), 1)
	for i = 0, 5 do
		P(m, Vector3.new(0.08, 2.6, 0.08), at(2.1 + (i % 3) * 0.08, 3.4, -1.4 + math.floor(i / 3) * 0.1) * CFrame.Angles(rad(-25), 0, rad(i * 3 - 6)), rgb(110, 75, 45))
	end
end

Styles.perchta = function(m)
	local fur = rgb(225, 220, 205)
	for _, s in { -1, 1 } do
		P(m, Vector3.new(0.8, 2.2, 0.8), at(s * 0.55, 1.1, 0), fur, FABRIC)
		P(m, Vector3.new(0.8, 2.4, 0.8), at(s * 1.7, 3.6, -0.2) * CFrame.Angles(rad(-15), 0, 0), fur, FABRIC)
	end
	P(m, Vector3.new(2.8, 3.0, 1.8), at(0, 3.6, 0), fur, FABRIC)
	for i = 0, 3 do
		P(m, Vector3.new(0.5, 0.5, 0.5), at(-1.2 + i * 0.8, 2.3, -0.9), rgb(210, 160, 40), Enum.Material.Metal, BALL)
	end
	P(m, Vector3.new(1.8, 2.0, 1.4), at(0, 6.0, -0.2), rgb(150, 55, 35), Enum.Material.Wood)
	eyes(m, 6.4, -0.93, 0.42, 0.34, rgb(255, 120, 20))
	grin(m, 5.5, -0.93, 1.2)
	horns(m, 6.8, rgb(240, 235, 220), 1.1)
	for _, s in { -1, 1 } do
		P(m, Vector3.new(0.6, 1.6, 0.6), at(s * 1.2, 6.0, 0.1) * CFrame.Angles(0, 0, rad(s * 25)), fur, FABRIC)
	end
end

Styles.reindeer = function(m)
	local body = rgb(30, 25, 35)
	for _, x in { -0.7, 0.7 } do
		for _, z in { -1.4, 1.4 } do
			P(m, Vector3.new(0.5, 2.6, 0.5), at(x, 1.3, z), body, FABRIC)
			P(m, Vector3.new(0.55, 0.3, 0.6), at(x, 0.15, z), rgb(10, 10, 10))
		end
	end
	P(m, Vector3.new(2.0, 1.9, 4.2), at(0, 3.4, 0), body, FABRIC)
	P(m, Vector3.new(1.0, 2.0, 1.0), at(0, 4.6, -2.0) * CFrame.Angles(rad(-30), 0, 0), body, FABRIC)
	P(m, Vector3.new(1.2, 1.1, 1.9), at(0, 5.6, -2.8), body, FABRIC)
	P(m, Vector3.new(0.5, 0.5, 0.5), at(0, 5.5, -3.8), rgb(255, 20, 20), NEON, BALL)
	eyes(m, 5.9, -3.2, 0.45, 0.28, rgb(255, 40, 40))
	local antler = rgb(70, 45, 30)
	for _, s in { -1, 1 } do
		P(m, Vector3.new(0.18, 1.6, 0.18), at(s * 0.5, 6.8, -2.6) * CFrame.Angles(0, 0, rad(s * -25)), antler)
		P(m, Vector3.new(0.16, 1.2, 0.16), at(s * 1.0, 7.8, -2.4) * CFrame.Angles(rad(15), 0, rad(s * -50)), antler)
		P(m, Vector3.new(0.14, 0.8, 0.14), at(s * 0.7, 7.9, -2.9) * CFrame.Angles(rad(-30), 0, rad(s * 10)), antler)
	end
	P(m, Vector3.new(0.4, 0.3, 0.8), at(0, 3.9, 2.2), body, FABRIC)
end

Styles.santa = function(m)
	local suit = rgb(120, 10, 20)
	local trim = rgb(225, 225, 225)
	for _, s in { -1, 1 } do
		P(m, Vector3.new(1.1, 2.2, 1.1), at(s * 0.75, 1.1, 0), rgb(20, 20, 20))
		P(m, Vector3.new(0.9, 2.8, 0.9), at(s * 2.4, 4.6, -0.3) * CFrame.Angles(rad(-20), 0, rad(s * 10)), suit, FABRIC)
		P(m, Vector3.new(1.0, 0.5, 1.0), at(s * 2.55, 3.2, -0.8), trim, FABRIC)
	end
	P(m, Vector3.new(4.0, 4.0, 2.8), at(0, 4.2, 0), suit, FABRIC)
	P(m, Vector3.new(4.05, 0.6, 2.85), at(0, 3.0, 0), rgb(15, 15, 15))
	P(m, Vector3.new(0.9, 0.8, 0.1), at(0, 3.0, -1.45), rgb(230, 180, 40), Enum.Material.Metal)
	P(m, Vector3.new(4.1, 0.6, 2.9), at(0, 2.3, 0), trim, FABRIC)
	P(m, Vector3.new(2.4, 2.3, 2.2), at(0, 7.4, 0), rgb(110, 100, 100))
	P(m, Vector3.new(2.7, 2.0, 0.7), at(0, 6.6, -1.2), trim, FABRIC)
	eyes(m, 7.8, -1.12, 0.55, 0.42, rgb(255, 0, 30))
	P(m, Vector3.new(1.4, 0.35, 0.1), at(0, 7.05, -1.58), rgb(20, 0, 0))
	P(m, Vector3.new(2.7, 0.6, 2.5), at(0, 8.6, 0), trim, FABRIC)
	coneHat(m, 8.8, 2.3, 2.4, suit, trim)
	P(m, Vector3.new(3.4, 3.4, 3.4), at(0, 4.8, 2.4), rgb(90, 65, 40), FABRIC, BALL)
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
-- Waffen: jedes Modell ist ein Tool. Konvention: der Griff liegt in der Hand,
-- die Klinge zeigt Richtung -Z, "oben" ist +Y (wie die ursprüngliche Zuckerstange).
----------------------------------------------------------------------
local function weaponPart(tool: Tool, handle: BasePart, size: Vector3, offset: CFrame, color: Color3, material: Enum.Material?, shape: Enum.PartType?, blade: boolean?): Part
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
	if blade then
		p:SetAttribute("Blade", true)
	end
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = handle
	weld.Part1 = p
	weld.Parent = p
	p.Parent = tool
	return p
end

local WeaponBuilders: { [string]: (Tool, BasePart, Color3) -> BasePart } = {}

local function caneStripes(tool: Tool, handle: BasePart, a: Color3, b: Color3)
	for i = -3, 3 do
		weaponPart(tool, handle, Vector3.new(0.18, 0.56, 0.56), CFrame.new(0, 0, i * 0.6) * CFrame.Angles(0, rad(90), 0), if i % 2 == 0 then b else a, SMOOTH, CYL, true)
	end
	weaponPart(tool, handle, Vector3.new(0.5, 1.4, 0.5), CFrame.new(0, 0.45, -2.25), a, SMOOTH, nil, true)
	return weaponPart(tool, handle, Vector3.new(0.5, 0.5, 1.0), CFrame.new(0, 1.15, -1.9), b, SMOOTH, nil, true)
end

WeaponBuilders.candy_cane = function(tool, handle, _)
	handle.Size = Vector3.new(0.5, 0.5, 4.5)
	handle.Color = rgb(230, 30, 40)
	return caneStripes(tool, handle, rgb(230, 30, 40), rgb(250, 250, 250))
end

WeaponBuilders.star_cane = function(tool, handle, color)
	handle.Size = Vector3.new(0.5, 0.5, 4.5)
	handle.Color = rgb(255, 200, 50)
	caneStripes(tool, handle, rgb(255, 200, 50), rgb(250, 250, 250))
	return weaponPart(tool, handle, Vector3.new(0.9, 0.9, 0.9), CFrame.new(0, 1.6, -1.4), color, NEON, BALL)
end

WeaponBuilders.ice_blade = function(tool, handle, color)
	handle.Size = Vector3.new(0.4, 0.4, 1.4)
	handle.Color = rgb(40, 50, 70)
	weaponPart(tool, handle, Vector3.new(1.8, 0.3, 0.3), CFrame.new(0, 0, -0.8), rgb(180, 220, 255), Enum.Material.Metal)
	weaponPart(tool, handle, Vector3.new(0.22, 0.75, 4.2), CFrame.new(0, 0, -3), rgb(170, 225, 255), Enum.Material.Glass, nil, true)
	return weaponPart(tool, handle, Vector3.new(0.1, 0.2, 4), CFrame.new(0, 0.3, -3), color, NEON, nil, true)
end

WeaponBuilders.ginger_hammer = function(tool, handle, _)
	handle.Size = Vector3.new(0.45, 0.45, 4.2)
	handle.Color = rgb(150, 95, 50)
	handle.Material = Enum.Material.Wood
	local head = weaponPart(tool, handle, Vector3.new(1.8, 1.8, 2.6), CFrame.new(0, 0, -2.4) * CFrame.Angles(0, rad(90), 0), rgb(175, 105, 55), Enum.Material.Sand, nil, true)
	for _, x in { -0.9, 0, 0.9 } do
		weaponPart(tool, handle, Vector3.new(0.25, 1.85, 1.85), CFrame.new(0, 0, -2.4) * CFrame.Angles(0, rad(90), 0) * CFrame.new(0, 0, x), rgb(250, 250, 250))
	end
	return head
end

WeaponBuilders.frost_twins = function(tool, handle, color)
	handle.Size = Vector3.new(0.4, 0.4, 1.6)
	handle.Color = rgb(30, 40, 60)
	for _, dir in { -1, 1 } do
		weaponPart(tool, handle, Vector3.new(0.2, 0.6, 3.4), CFrame.new(0, 0, dir * 2.4), rgb(200, 225, 255), Enum.Material.Metal, nil, true)
		weaponPart(tool, handle, Vector3.new(0.08, 0.15, 3.2), CFrame.new(0, 0.25, dir * 2.4), color, NEON, nil, true)
		weaponPart(tool, handle, Vector3.new(1.2, 0.25, 0.25), CFrame.new(0, 0, dir * 0.8), rgb(140, 180, 230), Enum.Material.Metal)
	end
	return handle
end

WeaponBuilders.krampus_axe = function(tool, handle, color)
	handle.Size = Vector3.new(0.45, 0.45, 4.6)
	handle.Color = rgb(55, 30, 25)
	handle.Material = Enum.Material.Wood
	local head = weaponPart(tool, handle, Vector3.new(0.35, 2.4, 2), CFrame.new(0, 0.9, -1.8), rgb(60, 55, 60), Enum.Material.Metal, nil, true)
	weaponPart(tool, handle, Vector3.new(0.38, 2.2, 0.25), CFrame.new(0, 0.95, -0.85), color, NEON, nil, true)
	weaponPart(tool, handle, Vector3.new(0.5, 0.9, 0.9), CFrame.new(0, -0.3, -2.2), rgb(60, 55, 60), Enum.Material.Metal)
	-- Hörner-Verzierung
	weaponPart(tool, handle, Vector3.new(0.3, 0.3, 1.2), CFrame.new(0, 0, -2.9) * CFrame.Angles(rad(-35), 0, 0), rgb(230, 220, 200))
	return head
end

WeaponBuilders.shadow_blade = function(tool, handle, color)
	handle.Size = Vector3.new(0.35, 0.35, 1.5)
	handle.Color = rgb(20, 15, 25)
	weaponPart(tool, handle, Vector3.new(0.9, 0.2, 0.9), CFrame.new(0, 0, -0.8) * CFrame.Angles(0, rad(45), 0), color, NEON)
	local last = handle
	for i = 0, 4 do
		last = weaponPart(tool, handle, Vector3.new(0.18, 0.55, 1.05), CFrame.new(0, i * 0.07, -1.4 - i * 0.95) * CFrame.Angles(rad(-i * 2.5), 0, 0), rgb(35, 20, 50), Enum.Material.Metal, nil, true)
	end
	weaponPart(tool, handle, Vector3.new(0.06, 0.12, 4.6), CFrame.new(0, 0.28, -3.3), color, NEON, nil, true)
	return last
end

WeaponBuilders.aurora_blade = function(tool, handle, color)
	handle.Size = Vector3.new(0.4, 0.4, 1.6)
	handle.Color = rgb(230, 230, 240)
	weaponPart(tool, handle, Vector3.new(2.2, 0.35, 0.35), CFrame.new(0, 0, -0.9), rgb(255, 215, 90), Enum.Material.Foil)
	local blade = weaponPart(tool, handle, Vector3.new(0.3, 1.1, 5.2), CFrame.new(0, 0, -3.6), rgb(170, 255, 230), Enum.Material.Glass, nil, true)
	weaponPart(tool, handle, Vector3.new(0.12, 0.4, 5), CFrame.new(0, 0, -3.6), color, NEON, nil, true)
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 10
	light.Brightness = 2
	light.Parent = blade
	local sparkle = Instance.new("ParticleEmitter")
	sparkle.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparkle.Color = ColorSequence.new(color, rgb(170, 110, 255))
	sparkle.LightEmission = 1
	sparkle.Size = NumberSequence.new(0.4, 0)
	sparkle.Rate = 10
	sparkle.Lifetime = NumberRange.new(0.4, 0.8)
	sparkle.Speed = NumberRange.new(0.5, 1.5)
	sparkle.Parent = blade
	return blade
end

function Models.Weapon(weaponId: string, skinId: string?): Tool
	local def = Weapons.ById[weaponId] or Weapons.ById[Weapons.Default]
	local tool = Instance.new("Tool")
	tool.Name = def.name
	tool.ToolTip = def.special.name .. " (Spezial)"
	tool.CanBeDropped = false
	tool.RequiresHandle = true
	tool:SetAttribute("WeaponId", def.id)

	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Material = SMOOTH
	handle.CanCollide = false
	handle.CanQuery = false
	handle.CanTouch = false
	handle.Massless = true
	handle.Parent = tool

	local builder = WeaponBuilders[def.id] or WeaponBuilders.candy_cane
	local tip = builder(tool, handle, def.color)

	-- Schwung-Spur (wird beim Angriff kurz eingeschaltet)
	local a0 = Instance.new("Attachment")
	a0.Name = "TrailA"
	a0.Parent = handle
	local a1 = Instance.new("Attachment")
	a1.Name = "TrailB"
	a1.Parent = tip
	local trail = Instance.new("Trail")
	trail.Name = "SwingTrail"
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Color = ColorSequence.new(def.color)
	trail.LightEmission = 0.8
	trail.Transparency = NumberSequence.new(0.2, 1)
	trail.Lifetime = 0.18
	trail.FaceCamera = true
	trail.Enabled = false
	trail.Parent = handle

	-- Waffen-Skin färbt die Klingenteile
	local skin = Weapons.SkinById[skinId or "none"]
	if skin and skin.color then
		for _, d in tool:GetDescendants() do
			if d:IsA("BasePart") and d:GetAttribute("Blade") then
				d.Color = skin.color
				if skin.material then
					d.Material = skin.material
				end
			end
		end
		trail.Color = ColorSequence.new(skin.color)
	end

	local slash = Instance.new("Sound")
	slash.Name = "Swing"
	slash.SoundId = "rbxasset://sounds/swordslash.wav"
	slash.Volume = 0.6
	slash.PlaybackSpeed = math.clamp(0.45 / def.cooldown, 0.7, 1.4)
	slash.Parent = handle
	return tool
end

return Models
