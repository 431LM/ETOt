-- Effects: alle optischen Effekte in der Welt (nur auf dem Client, daher performant und ohne Netzwerklast).
-- Partikel werden aus wenigen wiederverwendeten Emittern ausgestoßen statt ständig neue Objekte zu erzeugen.
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Util = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Util"))
local Theme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Theme"))
local PAL = Theme.Palette

local Effects = {}

local folder = Instance.new("Folder")
folder.Name = "ClientFX"
folder.Parent = workspace

local SPARK = "rbxasset://textures/particles/sparkles_main.dds"
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"

local function basePart(props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	for k, v in props do
		(p :: any)[k] = v
	end
	p.Parent = folder
	return p
end

----------------------------------------------------------------------
-- Partikel-Pool
----------------------------------------------------------------------
type Emitter = { part: Part, emitter: ParticleEmitter }
local pool: { [string]: Emitter } = {}

local function emitter(name: string, props: { [string]: any }): Emitter
	local part = basePart({ Name = "Emitter_" .. name, Size = Vector3.new(0.2, 0.2, 0.2), Transparency = 1 })
	local e = Instance.new("ParticleEmitter")
	e.Rate = 0
	e.Texture = SPARK
	e.LightEmission = 1
	for k, v in props do
		(e :: any)[k] = v
	end
	e.Parent = part
	local entry = { part = part, emitter = e }
	pool[name] = entry
	return entry
end

emitter("hit", { Color = ColorSequence.new(Color3.fromRGB(255, 240, 200), Color3.fromRGB(255, 120, 60)), Size = NumberSequence.new(0.8, 0), Speed = NumberRange.new(10, 22), SpreadAngle = Vector2.new(180, 180), Lifetime = NumberRange.new(0.2, 0.45), Drag = 6 })
emitter("crit", { Color = ColorSequence.new(Color3.fromRGB(255, 230, 80), Color3.fromRGB(255, 90, 40)), Size = NumberSequence.new(1.4, 0), Speed = NumberRange.new(18, 34), SpreadAngle = Vector2.new(180, 180), Lifetime = NumberRange.new(0.3, 0.6), Drag = 5 })
emitter("snow", { Color = ColorSequence.new(PAL.Ice, PAL.Cyan), Size = NumberSequence.new(1.2, 0), Speed = NumberRange.new(8, 20), SpreadAngle = Vector2.new(180, 180), Lifetime = NumberRange.new(0.5, 1), Drag = 3, Acceleration = Vector3.new(0, -15, 0) })
emitter("coin", { Color = ColorSequence.new(PAL.GoldBright, PAL.Gold), Size = NumberSequence.new(1, 0.2), Speed = NumberRange.new(16, 26), SpreadAngle = Vector2.new(50, 50), Lifetime = NumberRange.new(0.7, 1.1), Acceleration = Vector3.new(0, -45, 0), EmissionDirection = Enum.NormalId.Top })
emitter("smoke", { Texture = SMOKE, LightEmission = 0, Color = ColorSequence.new(Color3.fromRGB(70, 60, 80)), Transparency = NumberSequence.new(0.3, 1), Size = NumberSequence.new(3, 7), Speed = NumberRange.new(4, 10), SpreadAngle = Vector2.new(180, 180), Lifetime = NumberRange.new(0.8, 1.3) })
emitter("magic", { Color = ColorSequence.new(PAL.Aurora, PAL.Nebula), Size = NumberSequence.new(1.2, 0), Speed = NumberRange.new(6, 18), SpreadAngle = Vector2.new(180, 180), Lifetime = NumberRange.new(0.6, 1.2), Drag = 2 })

function Effects.Burst(kind: string, at: Vector3, count: number, color: Color3?)
	local entry = pool[kind]
	if not entry then
		return
	end
	entry.part.Position = at
	if color then
		entry.emitter.Color = ColorSequence.new(color, Color3.new(1, 1, 1))
	end
	entry.emitter:Emit(count)
end

----------------------------------------------------------------------
-- Formen
----------------------------------------------------------------------
local function disc(at: Vector3, radius: number, color: Color3, transparency: number, height: number?): Part
	return basePart({
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(height or 0.3, radius * 2, radius * 2),
		CFrame = CFrame.new(at) * CFrame.Angles(0, 0, math.rad(90)),
		Color = color,
		Transparency = transparency,
	})
end

-- sich ausbreitender Ring
function Effects.Ring(at: Vector3, radius: number, color: Color3, duration: number?)
	local d = duration or 0.45
	local ring = disc(at + Vector3.new(0, 0.4, 0), 1, color, 0.15, 0.5)
	TweenService:Create(ring, TweenInfo.new(d, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = Vector3.new(0.5, radius * 2, radius * 2), Transparency = 1 }):Play()
	Debris:AddItem(ring, d + 0.1)
end

-- Warnkreis: roter Rand, Füllung wächst bis zum Treffer -> ausweichen!
function Effects.Telegraph(at: Vector3, radius: number, duration: number, boss: boolean?)
	local ground = at + Vector3.new(0, 0.25, 0)
	local edge = disc(ground, radius, Color3.fromRGB(255, 40, 40), 0.55, 0.2)
	local fill = disc(ground + Vector3.new(0, 0.05, 0), 0.2, Color3.fromRGB(255, 70, 50), 0.35, 0.22)
	if boss then
		edge.Color = Color3.fromRGB(255, 0, 60)
	end
	TweenService:Create(fill, TweenInfo.new(duration, Enum.EasingStyle.Linear), { Size = Vector3.new(0.22, radius * 2, radius * 2) }):Play()
	Debris:AddItem(edge, duration)
	Debris:AddItem(fill, duration)
end

function Effects.TelegraphLine(from: Vector3, to: Vector3, width: number, duration: number)
	local flat = Vector3.new(to.X, from.Y, to.Z)
	local length = (flat - from).Magnitude
	if length < 0.5 then
		return
	end
	local cf = CFrame.lookAt(from, flat) * CFrame.new(0, 0.25, -length / 2)
	local edge = basePart({ Size = Vector3.new(width, 0.2, length), CFrame = cf, Color = Color3.fromRGB(255, 30, 60), Transparency = 0.5 })
	local fill = basePart({ Size = Vector3.new(width * 0.9, 0.22, 0.2), CFrame = CFrame.lookAt(from, flat) * CFrame.new(0, 0.3, -0.1), Color = Color3.fromRGB(255, 80, 60), Transparency = 0.3 })
	TweenService:Create(fill, TweenInfo.new(duration, Enum.EasingStyle.Linear), { Size = Vector3.new(width * 0.9, 0.22, length), CFrame = cf * CFrame.new(0, 0.05, 0) }):Play()
	Debris:AddItem(edge, duration)
	Debris:AddItem(fill, duration)
end

function Effects.Beam(from: Vector3, to: Vector3, color: Color3, width: number, duration: number)
	local length = (to - from).Magnitude
	if length < 0.5 then
		return
	end
	local p = basePart({ Size = Vector3.new(width, width, length), CFrame = CFrame.lookAt(from, to) * CFrame.new(0, 0, -length / 2), Color = color, Transparency = 0.1 })
	TweenService:Create(p, TweenInfo.new(duration), { Size = Vector3.new(0.1, 0.1, length), Transparency = 1 }):Play()
	Debris:AddItem(p, duration + 0.05)
end

function Effects.Pillar(at: Vector3, color: Color3, height: number, duration: number)
	local p = basePart({
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(height, 2, 2),
		CFrame = CFrame.new(at + Vector3.new(0, height / 2, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = color,
		Transparency = 0.2,
	})
	TweenService:Create(p, TweenInfo.new(duration * 0.3, Enum.EasingStyle.Back), { Size = Vector3.new(height, 14, 14) }):Play()
	task.delay(duration * 0.3, function()
		TweenService:Create(p, TweenInfo.new(duration * 0.7), { Size = Vector3.new(height, 0.5, 0.5), Transparency = 1 }):Play()
	end)
	Debris:AddItem(p, duration + 0.1)
end

-- Verwandlung des Schneeballs in eine neue Wachstumsstufe
function Effects.Tier(at: Vector3, size: number)
	Effects.Ring(at - Vector3.new(0, size / 2 - 0.3, 0), size * 2.4, PAL.Cyan, 0.7)
	Effects.Ring(at - Vector3.new(0, size / 2 - 0.2, 0), size * 1.5, PAL.Ice, 0.5)
	Effects.Pillar(at - Vector3.new(0, size / 2, 0), PAL.Ice, 40 + size * 2, 1)
	Effects.Burst("snow", at, 90)
	Effects.Burst("magic", at, 30)
end

function Effects.Slash(at: Vector3, color: Color3)
	local p = basePart({ Size = Vector3.new(7, 0.3, 1.2), CFrame = CFrame.new(at) * CFrame.Angles(math.random() * 0.6 - 0.3, math.random() * 6.28, math.random() * 0.8 - 0.4), Color = color, Transparency = 0.1 })
	TweenService:Create(p, TweenInfo.new(0.2), { Size = Vector3.new(9, 0.1, 0.3), Transparency = 1 }):Play()
	Debris:AddItem(p, 0.25)
end

----------------------------------------------------------------------
-- Ereignisse vom Server
----------------------------------------------------------------------
function Effects.Play(fx: any, popup: (Vector3, string, Color3, boolean?) -> ())
	local kind = fx.kind
	if kind == "tele" then
		Effects.Telegraph(fx.at, fx.radius, fx.duration, fx.boss)
	elseif kind == "teleLine" then
		Effects.TelegraphLine(fx.from, fx.to, fx.width, fx.duration)
	elseif kind == "shock" then
		Effects.Ring(fx.at, fx.radius, fx.color, 0.5)
		Effects.Burst("smoke", fx.at, 25)
	elseif kind == "slam" then
		Effects.Ring(fx.at, fx.radius, fx.color, 0.3)
	elseif kind == "hit" then
		Effects.Burst(if fx.crit then "crit" else "hit", fx.at, if fx.crit then 26 else 12)
	elseif kind == "death" then
		Effects.Burst("smoke", fx.at, if fx.big then 60 else 18)
		Effects.Burst("magic", fx.at, if fx.big then 80 else 20, fx.color)
		if fx.big then
			Effects.Ring(fx.at, 30, fx.color, 0.7)
		end
	elseif kind == "finisher" then
		Effects.Ring(fx.at, fx.radius, fx.color, 0.3)
		Effects.Burst("hit", fx.at, 16)
	elseif kind == "spin" then
		Effects.Ring(fx.at, fx.radius, fx.color, 0.35)
		Effects.Ring(fx.at + Vector3.new(0, 2, 0), fx.radius * 0.8, Color3.new(1, 1, 1), 0.3)
	elseif kind == "aurora" then
		Effects.Pillar(fx.at, fx.color, 60, 1.2)
		Effects.Ring(fx.at, fx.radius, fx.color, 0.6)
		Effects.Ring(fx.at, fx.radius * 0.6, Color3.fromRGB(180, 120, 255), 0.5)
		Effects.Burst("magic", fx.at + Vector3.new(0, 3, 0), 80)
	elseif kind == "nova" then
		Effects.Ring(fx.at, fx.radius, fx.color, 0.5)
		Effects.Burst("snow", fx.at + Vector3.new(0, 2, 0), 60)
	elseif kind == "quake" then
		Effects.Ring(fx.at, fx.radius, fx.color, 0.45)
		Effects.Ring(fx.at, fx.radius * 0.6, Color3.fromRGB(120, 80, 50), 0.35)
		Effects.Burst("smoke", fx.at, 40)
	elseif kind == "slash" then
		Effects.Slash(fx.at + Vector3.new(0, 2.5, 0), fx.color)
	elseif kind == "line" then
		Effects.Beam(fx.from + Vector3.new(0, 2, 0), fx.to + Vector3.new(0, 2, 0), fx.color, 2, 0.4)
	elseif kind == "dash" then
		Effects.Beam(fx.from + Vector3.new(0, 2, 0), fx.to + Vector3.new(0, 2, 0), fx.color, 1.4, 0.35)
		Effects.Burst("magic", fx.to + Vector3.new(0, 2, 0), 30, fx.color)
	elseif kind == "summon" then
		Effects.Ring(fx.at, 16, fx.color, 0.6)
		Effects.Burst("smoke", fx.at, 40)
	elseif kind == "bossSpawn" then
		Effects.Pillar(fx.at, fx.color, 120, 2)
		Effects.Ring(fx.at, 40, fx.color, 1)
		Effects.Burst("smoke", fx.at, 80)
	elseif kind == "launch" then
		Effects.Burst("snow", fx.at, 80)
		Effects.Ring(fx.at, 24, PAL.Cyan, 0.6)
		Effects.Ring(fx.at, 14, PAL.Ice, 0.45)
		Effects.Pillar(fx.at, PAL.Cyan, 90, 1.2)
	elseif kind == "grow" then
		Effects.Burst("snow", fx.at, 24)
		Effects.Ring(fx.at - Vector3.new(0, fx.size / 2 - 0.2, 0), fx.size * 0.9, PAL.Cyan, 0.4)
	elseif kind == "golden" then
		-- goldene Flocke: kurzer, klarer Unterschied zur normalen Flocke
		Effects.Pillar(fx.at - Vector3.new(0, 2, 0), PAL.GoldBright, 26, 0.8)
		Effects.Ring(fx.at - Vector3.new(0, 1.8, 0), 12, PAL.GoldBright, 0.5)
		Effects.Ring(fx.at - Vector3.new(0, 1.6, 0), 7, PAL.Ice, 0.35)
		Effects.Burst("coin", fx.at, 40)
	elseif kind == "vault" then
		Effects.Burst("coin", fx.at, 45)
		Effects.Ring(fx.at - Vector3.new(0, 4.5, 0), 10, PAL.GoldBright, 0.5)
		popup(fx.at + Vector3.new(0, 3, 0), "+" .. Util.Format(fx.amount), PAL.GoldBright, true)
	elseif kind == "chest" then
		Effects.Burst("coin", fx.at, 30)
		Effects.Burst("magic", fx.at, 20, fx.color)
	elseif kind == "text" then
		popup(fx.at or Vector3.zero, fx.text, fx.color, true)
	end
end

return Effects
