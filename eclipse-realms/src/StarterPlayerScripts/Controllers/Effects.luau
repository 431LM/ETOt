--!strict
-- Effects: sichtbare Rückmeldung (ohne Blut): Funken, Schadenszahlen, Geschosse, Warnzeichen vor Angriffen,
-- Banner für Aufgaben und Stufenaufstieg, Regen, Lagerfeuer-Flackern und Bewegung der Kreaturen.
-- Hinweis: Es werden keine Sound- oder Animations-Asset-IDs verwendet (keine erfundenen IDs).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Items = require(ReplicatedStorage.Shared.Items)
local Theme = require(script.Parent:WaitForChild("Theme"))

local Effects = {}

local App: any
local C = Theme.C
local fxFolder: Instance = workspace

local function spark(at: Vector3, color: Color3, n: number, speed: number, size: number?)
	for _ = 1, n do
		local p = Instance.new("Part")
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Material = Enum.Material.Neon
		p.Color = color
		local s = size or 0.3
		p.Size = Vector3.new(s, s, s)
		p.CFrame = CFrame.new(at)
		p.Parent = fxFolder
		local dir = Vector3.new(math.random() - 0.5, math.random() * 0.8, math.random() - 0.5).Unit
		local tw = TweenService:Create(p, TweenInfo.new(0.35 + math.random() * 0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			CFrame = CFrame.new(at + dir * speed * (0.6 + math.random() * 0.6)),
			Transparency = 1,
			Size = Vector3.new(0.05, 0.05, 0.05),
		})
		tw:Play()
		task.delay(0.6, function()
			p:Destroy()
		end)
	end
end

local function floatText(at: Vector3, text: string, color: Color3, size: number?)
	local holder = Instance.new("Part")
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.CanTouch = false
	holder.Transparency = 1
	holder.Size = Vector3.new(0.2, 0.2, 0.2)
	holder.CFrame = CFrame.new(at + Vector3.new((math.random() - 0.5) * 1.5, 0, (math.random() - 0.5) * 1.5))
	holder.Parent = fxFolder
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.new(0, 160, 0, 40)
	bb.AlwaysOnTop = true
	bb.LightInfluence = 0
	bb.Parent = holder
	local l = Theme.Label(bb, text, UDim2.new(1, 0, 1, 0), size or 24, color, Theme.Bold)
	l.TextXAlignment = Enum.TextXAlignment.Center
	l.TextStrokeTransparency = 0.2
	TweenService:Create(holder, TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { CFrame = holder.CFrame + Vector3.new(0, 3.5, 0) }):Play()
	TweenService:Create(l, TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
	task.delay(1, function()
		holder:Destroy()
	end)
end

local function banner(title: string, sub: string, color: Color3)
	local f = Theme.Frame(App.gui, UDim2.new(0, 520, 0, 92), UDim2.new(0.5, 0, 0.24, 0), C.panel, 0.1)
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.ZIndex = 40
	Theme.Corner(f, 12)
	Theme.Stroke(f, color, 2.5)
	local t = Theme.Label(f, title, UDim2.new(1, 0, 0, 50), 36, color, Theme.Title)
	t.TextXAlignment = Enum.TextXAlignment.Center
	t.Position = UDim2.new(0, 0, 0, 6)
	t.ZIndex = 41
	local s = Theme.Label(f, sub, UDim2.new(1, 0, 0, 26), 18, C.text)
	s.TextXAlignment = Enum.TextXAlignment.Center
	s.Position = UDim2.new(0, 0, 0, 56)
	s.ZIndex = 41
	task.delay(2.8, function()
		f:Destroy()
	end)
end

local vignette: Frame
local function flash(color: Color3, strength: number)
	vignette.BackgroundColor3 = color
	vignette.BackgroundTransparency = 1 - strength
	TweenService:Create(vignette, TweenInfo.new(0.45), { BackgroundTransparency = 1 }):Play()
end

local function creatureModel(uid: number?): Model?
	if not uid then
		return nil
	end
	local folder = workspace:FindFirstChild("Creatures")
	if not folder then
		return nil
	end
	for _, m in folder:GetChildren() do
		if m:GetAttribute("CreatureUid") == uid then
			return m :: Model
		end
	end
	return nil
end

-- Warnzeichen über einer Kreatur, die ausholt (Zeit zum Blocken/Ausweichen)
local function warnSign(at: Vector3, ranged: boolean)
	local holder = Instance.new("Part")
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.CanTouch = false
	holder.Transparency = 1
	holder.Size = Vector3.new(0.2, 0.2, 0.2)
	holder.CFrame = CFrame.new(at + Vector3.new(0, 1.5, 0))
	holder.Parent = fxFolder
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.new(0, 60, 0, 60)
	bb.AlwaysOnTop = true
	bb.LightInfluence = 0
	bb.Parent = holder
	local l = Theme.Label(bb, if ranged then "◎" else "!", UDim2.new(1, 0, 1, 0), 46, if ranged then Color3.fromRGB(170, 255, 120) else Color3.fromRGB(255, 80, 60), Theme.Bold)
	l.TextXAlignment = Enum.TextXAlignment.Center
	l.TextStrokeTransparency = 0
	task.delay(0.9, function()
		holder:Destroy()
	end)
end

local function projectile(from: Vector3, to: Vector3, style: string?, element: string?, time: number?)
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Material = Enum.Material.Neon
	if style == "spore" then
		p.Shape = Enum.PartType.Ball
		p.Size = Vector3.new(1, 1, 1)
		p.Color = Color3.fromRGB(150, 220, 80)
	elseif style == "staff" or element == "fire" then
		p.Shape = Enum.PartType.Ball
		p.Size = Vector3.new(1.3, 1.3, 1.3)
		p.Color = C.ember
		local l = Instance.new("PointLight")
		l.Color = C.ember
		l.Range = 12
		l.Parent = p
	else
		p.Size = Vector3.new(0.15, 0.15, 2.6)
		p.Color = Color3.fromRGB(200, 180, 140)
		p.Material = Enum.Material.Wood
	end
	p.CFrame = CFrame.lookAt(from, to)
	p.Parent = fxFolder
	local t = time or math.max(0.08, (to - from).Magnitude / 160)
	TweenService:Create(p, TweenInfo.new(t, Enum.EasingStyle.Linear), { CFrame = CFrame.lookAt(to, to + (to - from).Unit) }):Play()
	task.delay(t, function()
		if style == "spore" then
			spark(to, Color3.fromRGB(150, 220, 80), 6, 4)
		elseif style == "staff" or element == "fire" then
			spark(to, C.ember, 10, 5)
		end
		p:Destroy()
	end)
end

local HANDLERS: { [string]: (any) -> () } = {
	hit = function(fx)
		local col = if fx.element == "fire" then C.ember elseif fx.element == "poison" then Color3.fromRGB(150, 220, 80) else Color3.fromRGB(255, 230, 160)
		spark(fx.at, col, 7, 3)
		floatText(fx.at, tostring(fx.amount), col)
	end,
	hurt = function(fx)
		flash(Color3.fromRGB(160, 20, 20), 0.35)
		if fx.by then
			App.LastHitBy = fx.by
		end
	end,
	blocked = function(fx)
		spark(fx.at, Color3.fromRGB(180, 200, 255), 8, 3)
	end,
	parry = function(fx)
		spark(fx.at, Color3.fromRGB(255, 255, 200), 16, 5, 0.4)
		floatText(fx.at, "PARADE!", C.gold, 28)
	end,
	parried = function()
		flash(Color3.fromRGB(255, 240, 170), 0.25)
	end,
	staggered = function()
		App.Notify("Pariert! Du taumelst.", C.bad)
	end,
	guardBreak = function()
		App.Notify("Deckung durchbrochen – keine Ausdauer mehr!", C.bad)
		flash(Color3.fromRGB(90, 90, 160), 0.3)
	end,
	dodged = function(fx)
		floatText(fx.at, "ausgewichen", C.dim, 18)
	end,
	tired = function()
		App.Notify("Zu erschöpft. Lass die Ausdauer kurz auffüllen.", C.stamina)
	end,
	gather = function(fx)
		if fx.blocked then
			spark(fx.at, Color3.fromRGB(200, 200, 200), 4, 2)
			return
		end
		spark(fx.at, if fx.node == "tree" then Color3.fromRGB(150, 110, 70) else Color3.fromRGB(170, 170, 170), 5, 3)
		if fx.item and fx.n then
			local def = Items.ById[fx.item]
			floatText(fx.at, "+" .. fx.n .. " " .. (if def then def.icon else ""), C.good, 22)
		end
	end,
	hitNode = function(fx)
		spark(fx.at, if fx.node == "tree" then Color3.fromRGB(150, 110, 70) else Color3.fromRGB(170, 170, 170), 4, 3)
	end,
	deplete = function(fx)
		spark(fx.at, Color3.fromRGB(140, 120, 90), 12, 5, 0.5)
	end,
	crafted = function(fx)
		local def = Items.ById[fx.id]
		if def then
			App.Notify("Hergestellt: " .. (fx.n or 1) .. "× " .. def.icon .. " " .. def.name, C.good)
		end
	end,
	consume = function()
		flash(Color3.fromRGB(120, 200, 120), 0.12)
	end,
	loot = function(fx)
		local text = fx.name .. " besiegt  (+" .. fx.xp .. " EP)"
		if fx.lines and #fx.lines > 0 then
			text ..= "\n" .. table.concat(fx.lines, ", ")
		end
		App.Notify(text, C.gold)
	end,
	creatureDeath = function(fx)
		spark(fx.at, Color3.fromRGB(230, 220, 200), 16, (fx.size or 4) * 0.8, 0.45)
	end,
	cwindup = function(fx)
		warnSign(fx.at, fx.ranged == true)
		local m = creatureModel(fx.uid)
		if m then
			m:SetAttribute("Windup", os.clock())
		end
	end,
	cstrike = function(fx)
		spark(fx.at + Vector3.new(0, 1.5, 0), Color3.fromRGB(255, 200, 140), 6, 3)
		local m = creatureModel(fx.uid)
		if m then
			m:SetAttribute("Strike", os.clock())
		end
	end,
	staggerC = function(fx)
		floatText(fx.at, "betäubt", Color3.fromRGB(200, 200, 255), 20)
	end,
	projectile = function(fx)
		projectile(fx.from, fx.to, fx.style, fx.element, fx.time)
	end,
	aggro = function(fx)
		App.Notify("⚠ " .. tostring(fx.name) .. " hat dich entdeckt!", C.bad)
	end,
	feed = function(fx)
		spark(fx.at, Color3.fromRGB(255, 220, 120), 8, 2.5)
	end,
	tamed = function(fx)
		spark(fx.at, C.gold, 24, 6, 0.4)
		floatText(fx.at, "GEZÄHMT", C.gold, 30)
	end,
	placed = function(fx)
		spark(fx.at, Color3.fromRGB(200, 190, 160), 8, 4, 0.4)
	end,
	upgraded = function(fx)
		spark(fx.at, C.gold, 14, 5, 0.4)
	end,
	collapse = function(fx)
		spark(fx.at, Color3.fromRGB(120, 110, 100), 14, 6, 0.7)
	end,
	structHit = function(fx)
		spark(fx.at, if fx.tier == "stone" then Color3.fromRGB(190, 190, 190) else Color3.fromRGB(160, 120, 80), 6, 3)
	end,
	ward = function(fx)
		spark(fx.at, Color3.fromRGB(130, 180, 255), 6, 3)
	end,
	levelup = function(fx)
		banner("Stufe " .. fx.level .. "!", "Du hast einen Talentpunkt erhalten (Charakter).", C.gold)
		flash(C.gold, 0.25)
	end,
	questDone = function(fx)
		banner("Aufgabe erfüllt", fx.title .. "   +" .. fx.xp .. " EP", C.good)
	end,
	bagAt = function()
		App.Notify("Kehre zurück und hole deinen Beutel (Gedrückthalten zum Öffnen).", C.dim)
	end,
}

function Effects.Handle(fx: any)
	local h = HANDLERS[fx.kind]
	if h then
		local ok, err = pcall(function()
			h(fx)
		end)
		if not ok then
			warn("[Effects]", fx.kind, err)
		end
	end
end

----------------------------------------------------------------------
-- Kreaturen: Beine, Arme und Schwanz bewegen; Ausholen und Zuschlagen andeuten
----------------------------------------------------------------------
type Limb = { weld: Weld, base: CFrame, phase: number, half: number, kind: string }
local rigs: { [Model]: { limbs: { Limb }, t: number } } = {}

local function rig(m: Model)
	local limbs: { Limb } = {}
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") and d:GetAttribute("Swing") ~= nil then
			local w = d:FindFirstChild("Joint")
			if w and w:IsA("Weld") then
				table.insert(limbs, { weld = w, base = w.C0, phase = (d:GetAttribute("Swing") :: number) * math.pi, half = d.Size.Y / 2, kind = d.Name })
			end
		end
	end
	rigs[m] = { limbs = limbs, t = math.random() * 10 }
end

local function animate(dt: number)
	local folder = workspace:FindFirstChild("Creatures")
	if not folder then
		return
	end
	local cam = workspace.CurrentCamera
	local camPos = if cam then cam.CFrame.Position else Vector3.zero
	local now = os.clock()
	for _, m in folder:GetChildren() do
		if not m:IsA("Model") then
			continue
		end
		local r = rigs[m]
		if not r then
			rig(m)
			r = rigs[m]
		end
		local pp = m.PrimaryPart
		if not pp or (pp.Position - camPos).Magnitude > 180 then
			continue
		end
		local speed = (m:GetAttribute("Speed") or 0) :: number
		local state = m:GetAttribute("State")
		r.t += dt * (2 + speed * 0.45)
		local amp = math.clamp(speed / 14, 0, 1) * 0.75
		local windup = (m:GetAttribute("Windup") or 0) :: number
		local strike = (m:GetAttribute("Strike") or 0) :: number
		for _, l in r.limbs do
			local a: number
			if l.kind == "Tail" then
				a = math.sin(r.t * 1.6 + l.phase) * 0.35
			elseif l.kind == "Arm" then
				if now - windup < 1.0 and now - strike > 0.3 and state == "windup" then
					a = -1.5 -- Arme hoch: gleich kommt ein Schlag
				elseif now - strike < 0.3 then
					a = 1.1
				else
					a = math.sin(r.t + l.phase) * (0.25 + amp)
				end
			else
				a = math.sin(r.t + l.phase) * amp
				if state == "exhausted" then
					a = 0.5
				end
			end
			l.weld.C0 = l.base * CFrame.new(0, l.half, 0) * CFrame.Angles(a, 0, 0) * CFrame.new(0, -l.half, 0)
		end
	end
	for m in rigs do
		if m.Parent == nil then
			rigs[m] = nil
		end
	end
end

----------------------------------------------------------------------
-- Wetter: Regen um die Kamera
----------------------------------------------------------------------
local rainPart: Part
local rainEmitter: ParticleEmitter
local function buildRain()
	rainPart = Instance.new("Part")
	rainPart.Name = "Rain"
	rainPart.Anchored = true
	rainPart.CanCollide = false
	rainPart.CanQuery = false
	rainPart.CanTouch = false
	rainPart.Transparency = 1
	rainPart.Size = Vector3.new(90, 1, 90)
	rainPart.Parent = workspace
	rainEmitter = Instance.new("ParticleEmitter")
	rainEmitter.Color = ColorSequence.new(Color3.fromRGB(190, 210, 235))
	rainEmitter.LightEmission = 0.2
	rainEmitter.Transparency = NumberSequence.new(0.45)
	rainEmitter.Size = NumberSequence.new(0.12)
	rainEmitter.Lifetime = NumberRange.new(0.9, 1.1)
	rainEmitter.Speed = NumberRange.new(70, 80)
	rainEmitter.EmissionDirection = Enum.NormalId.Bottom
	rainEmitter.Orientation = Enum.ParticleOrientation.FacingCameraWorldUp
	rainEmitter.Squash = NumberSequence.new(-4)
	rainEmitter.Rate = 0
	rainEmitter.Parent = rainPart
end

function Effects.Init(app: any)
	App = app
	local f = workspace:FindFirstChild("Effects")
	if f then
		fxFolder = f
	end
	vignette = Theme.Frame(App.gui, UDim2.new(1, 0, 1, 0), nil, Color3.new(1, 0, 0), 1)
	vignette.ZIndex = 45
	vignette.Active = false
	buildRain()
	local flickerT, scanT = 0, 99
	local flickers: { BasePart } = {}
	RunService.RenderStepped:Connect(function(dt)
		animate(dt)
		local cam = workspace.CurrentCamera
		if cam then
			rainPart.CFrame = CFrame.new(cam.CFrame.Position + Vector3.new(0, 40, 0))
		end
		rainEmitter.Rate = if workspace:GetAttribute("Weather") == "rain" then 900 else 0
		-- Lagerfeuer und Schmieden flackern (Liste alle 4 s neu aufbauen)
		scanT += dt
		if scanT > 4 then
			scanT = 0
			table.clear(flickers)
			for _, root in { workspace:FindFirstChild("World"), workspace:FindFirstChild("PlayerBases") } do
				if root then
					for _, d in root:GetDescendants() do
						if d:IsA("BasePart") and d:GetAttribute("Flicker") then
							table.insert(flickers, d)
						end
					end
				end
			end
		end
		flickerT += dt
		if flickerT > 0.12 then
			flickerT = 0
			for _, d in flickers do
				local l = d:FindFirstChildOfClass("PointLight")
				if l then
					l.Brightness = 1.3 + math.random() * 0.6
				end
			end
		end
	end)
end

return Effects
