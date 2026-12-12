-- Client: komplette Oberfläche (HUD, Ziele, Tutorial-Pfeil, Fenster, Belohnungen), Kampfsteuerung,
-- Effekte und Umgebung. Optimiert für Tablet, Handy und PC. Spiellogik passiert ausschließlich auf dem Server.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")
local SoundService = game:GetService("SoundService")
local MarketplaceService = game:GetService("MarketplaceService")
local UserInputService = game:GetService("UserInputService")
local StarterGui = game:GetService("StarterGui")
local Debris = game:GetService("Debris")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))
local Weapons = require(Shared:WaitForChild("Weapons"))
local Shop = require(Shared:WaitForChild("Shop"))
local Quests = require(Shared:WaitForChild("Quests"))
local UIFolder = script.Parent:WaitForChild("UI")
local Kit = require(UIFolder:WaitForChild("Kit"))
local Effects = require(UIFolder:WaitForChild("Effects"))
local RemotesFolder = ReplicatedStorage:WaitForChild("Remotes")

local R: any = setmetatable({}, {
	__index = function(t, name)
		local r = RemotesFolder:WaitForChild(name)
		rawset(t, name, r)
		return r
	end,
})

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local state: any = nil
local fmt = Util.Format
local C = Kit.Colors
local new, px = Kit.new, Kit.px

local isTouch = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled

-- Die eigene Waffenleiste ersetzt die Roblox-Werkzeugleiste (sonst liegt sie unter unseren Knöpfen)
pcall(function()
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
end)

----------------------------------------------------------------------
-- Sounds
----------------------------------------------------------------------
local SOUNDS = {
	flake = { "rbxasset://sounds/electronicpingshort.wav", 1.2, 0.3 },
	golden = { "rbxasset://sounds/electronicpingshort.wav", 1.8, 0.6 },
	collect = { "rbxasset://sounds/electronicpingshort.wav", 0.8, 0.7 },
	capture = { "rbxasset://sounds/victory.wav", 1, 0.6 },
	chest = { "rbxasset://sounds/electronicpingshort.wav", 0.6, 0.7 },
	upgrade = { "rbxasset://sounds/button.wav", 1, 0.7 },
	launch = { "rbxasset://sounds/Rocket whoosh 01.wav", 0.8, 0.9 },
	boss = { "rbxasset://sounds/HalloweenGhost.wav", 0.8, 0.8 },
	hit = { "rbxasset://sounds/hit.wav", 1, 0.5 },
	quest = { "rbxasset://sounds/electronicpingshort.wav", 1.4, 0.7 },
	levelup = { "rbxasset://sounds/victory.wav", 1.2, 0.7 },
	click = { "rbxasset://sounds/clickfast.wav", 1, 0.5 },
	dodge = { "rbxasset://sounds/swordlunge.wav", 1.3, 0.5 },
	ability = { "rbxasset://sounds/swordlunge.wav", 0.8, 0.8 },
	hatch = { "rbxasset://sounds/electronicpingshort.wav", 0.5, 0.8 },
}
local soundCache: { [string]: Sound } = {}
local function playSound(name: string)
	local info = SOUNDS[name]
	if not info then
		return
	end
	local s = soundCache[name]
	if not s then
		s = new("Sound", { SoundId = info[1], PlaybackSpeed = info[2], Volume = info[3], Parent = SoundService })
		soundCache[name] = s
	end
	s:Play()
end
Kit.click = function()
	playSound("click")
end

----------------------------------------------------------------------
-- Hilfen
----------------------------------------------------------------------
local function rarityColor(rarity: string): Color3
	return Config.RarityColors[rarity] or Color3.new(1, 1, 1)
end

local function getRoot(): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local monsterPlanet: { [string]: number } = {}
for i, def in Config.Planets do
	for _, id in def.enemies do
		monsterPlanet[id] = monsterPlanet[id] or i
	end
	if def.boss then
		monsterPlanet[def.boss] = monsterPlanet[def.boss] or i
	end
	for _, s in def.secrets or {} do
		monsterPlanet[s.id] = monsterPlanet[s.id] or i
	end
end

local monsterOrder = {}
for id in Config.Enemies do
	table.insert(monsterOrder, id)
end
table.sort(monsterOrder, function(a, b)
	local da, db = Config.Enemies[a], Config.Enemies[b]
	local ra, rb = Config.RarityOrder[da.rarity] or 0, Config.RarityOrder[db.rarity] or 0
	if ra ~= rb then
		return ra < rb
	end
	return da.income < db.income
end)

local function rewardText(reward: any): string
	local parts = {}
	if reward.coins then
		table.insert(parts, "💰 " .. fmt(reward.coins))
	end
	if reward.planetEgg then
		table.insert(parts, "🥚 ×" .. reward.planetEgg)
	end
	if reward.eggs then
		for id, n in reward.eggs do
			local egg = Config.Eggs[id]
			table.insert(parts, (if egg then egg.icon else "🥚") .. " ×" .. n)
		end
	end
	if reward.boost then
		table.insert(parts, "⏱️ " .. (Shop.Boosts[reward.boost.kind] and Shop.Boosts[reward.boost.kind].name or reward.boost.kind) .. " " .. reward.boost.minutes .. "m")
	end
	if reward.xp then
		table.insert(parts, "⭐ " .. reward.xp)
	end
	return table.concat(parts, " · ")
end

-- Preise live von Roblox (nie im Code festgelegt)
local priceCache: { [string]: string } = {}
local function priceText(kind: string, id: number, onReady: (string) -> ())
	if id == 0 then
		onReady("Bald verfügbar")
		return
	end
	local key = kind .. id
	if priceCache[key] then
		onReady(priceCache[key])
		return
	end
	onReady("…")
	task.spawn(function()
		local ok, info = pcall(function()
			return MarketplaceService:GetProductInfo(id, if kind == "pass" then Enum.InfoType.GamePass else Enum.InfoType.Product)
		end)
		local text = if ok and info and info.PriceInRobux then "R$ " .. tostring(info.PriceInRobux) else "Preis nicht verfügbar"
		priceCache[key] = text
		onReady(text)
	end)
end

local function buyProduct(product: any)
	if product.id ~= 0 then
		MarketplaceService:PromptProductPurchase(player, product.id)
	end
end

local function buyPass(pass: any)
	if pass.id ~= 0 then
		MarketplaceService:PromptGamePassPurchase(player, pass.id)
	end
end

-- Eier-Chancen genau wie auf dem Server berechnet (Transparenz bei zufälligen Belohnungen)
local function eggOdds(eggId: string): { { id: string, chance: number } }
	local egg = Config.Eggs[eggId]
	local luck = 1
	if state and state.passes and state.passes.LuckyHatch then
		luck *= Config.LuckRareBonus
	end
	if state and state.boosts and state.boosts.luck then
		luck *= Config.LuckRareBonus
	end
	local list, total = {}, 0
	for _, entry in egg.pool do
		local def = Config.Enemies[entry.id]
		local allowed = eggId ~= "premium" or (monsterPlanet[entry.id] or 1) <= math.max(1, if state then state.maxPlanet else 1)
		if def and allowed then
			local w = entry.weight
			if (Config.RarityOrder[def.rarity] or 0) >= Config.RarityOrder.Rare then
				w *= luck
			end
			total += w
			table.insert(list, { id = entry.id, chance = w })
		end
	end
	for _, e in list do
		e.chance = e.chance / total
	end
	return list
end

----------------------------------------------------------------------
-- Bildschirm-Skalierung & Wurzel-GUI
----------------------------------------------------------------------
local screen = new("ScreenGui", {
	Name = "SnowballHUD",
	ResetOnSpawn = false,
	IgnoreGuiInset = false,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	Parent = player:WaitForChild("PlayerGui"),
})
pcall(function()
	screen.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
end)

local function computeScale(): number
	local vp = camera.ViewportSize
	return math.clamp(math.min(vp.X / 1200, vp.Y / 700), 0.5, 1.2)
end

local ui: any = {}
local refresh: () -> ()
local openWindow: (string, string?) -> ()

----------------------------------------------------------------------
-- Overlays: Meldungen, Banner, Karten (bleiben über allem)
----------------------------------------------------------------------
local toastCounter = 0
local function toast(text: string, color: Color3?)
	if not ui.toasts then
		return
	end
	toastCounter += 1
	local items = {}
	for _, c in ui.toasts:GetChildren() do
		if c:IsA("Frame") then
			table.insert(items, c)
		end
	end
	table.sort(items, function(a, b)
		return a.LayoutOrder < b.LayoutOrder
	end)
	if #items >= 3 then
		items[1]:Destroy()
	end
	local frame = Kit.panel({ Size = UDim2.new(1, 0, 0, px(38)), LayoutOrder = toastCounter, ZIndex = 40, BackgroundTransparency = 0.12, Parent = ui.toasts }, color or C.Accent)
	local t = Kit.text({ Text = text, Size = UDim2.new(1, -px(16), 1, -px(8)), Position = UDim2.fromOffset(px(8), px(4)), TextColor3 = color or C.Text, ZIndex = 41, MaxText = 20, Parent = frame })
	frame.Position = UDim2.fromOffset(0, px(-10))
	task.delay(4, function()
		if frame.Parent then
			TweenService:Create(frame, TweenInfo.new(0.35), { BackgroundTransparency = 1 }):Play()
			TweenService:Create(t, TweenInfo.new(0.35), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
			local s = frame:FindFirstChildOfClass("UIStroke")
			if s then
				TweenService:Create(s, TweenInfo.new(0.35), { Transparency = 1 }):Play()
			end
			Debris:AddItem(frame, 0.4)
		end
	end)
end

local function banner(text: string, color: Color3, seconds: number?)
	if not ui.overlay then
		return
	end
	local label = Kit.text({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.3),
		Size = Kit.size(700, 80),
		Text = text,
		TextColor3 = color,
		TextStrokeTransparency = 0,
		MaxText = 64,
		ZIndex = 60,
		Parent = ui.overlay,
	})
	local scale = new("UIScale", { Scale = 0.4, Parent = label })
	TweenService:Create(scale, TweenInfo.new(0.35, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	task.delay(seconds or 2.2, function()
		TweenService:Create(label, TweenInfo.new(0.4), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
		Debris:AddItem(label, 0.45)
	end)
end

local function flash(color: Color3, strength: number)
	if not ui.overlay then
		return
	end
	local f = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = color, BackgroundTransparency = 1 - strength, ZIndex = 55, BorderSizePixel = 0, Parent = ui.overlay })
	TweenService:Create(f, TweenInfo.new(0.6), { BackgroundTransparency = 1 }):Play()
	Debris:AddItem(f, 0.65)
end

local function confetti(colors: { Color3 })
	if not ui.overlay then
		return
	end
	for i = 1, 40 do
		local c = colors[(i % #colors) + 1]
		local piece = new("Frame", {
			Size = Kit.size(math.random(8, 14), math.random(14, 22)),
			Position = UDim2.new(math.random(), 0, 0, -px(30)),
			BackgroundColor3 = c,
			BorderSizePixel = 0,
			Rotation = math.random(0, 360),
			ZIndex = 58,
			Parent = ui.overlay,
		})
		local d = math.random(15, 30) / 10
		TweenService:Create(piece, TweenInfo.new(d, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			Position = UDim2.new(piece.Position.X.Scale + (math.random() - 0.5) * 0.2, 0, 1.1, 0),
			Rotation = piece.Rotation + math.random(-360, 360),
		}):Play()
		Debris:AddItem(piece, d + 0.1)
	end
end

-- große Monster-Karte (Fang, Ei, Belohnung)
local function monsterCard(monsterId: string, headline: string, isNew: boolean)
	if not ui.overlay then
		return
	end
	local def = Config.Enemies[monsterId]
	local color = rarityColor(def.rarity)
	local fxLevel = Config.RarityFx[def.rarity] or 0
	local card = Kit.panel({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.45),
		Size = Kit.size(380, 230),
		ZIndex = 70,
		BackgroundTransparency = 0.05,
		Parent = ui.overlay,
	}, color)
	-- drehender Glanz im Hintergrund
	local shine = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = color, BackgroundTransparency = 0.6, ZIndex = 70, BorderSizePixel = 0, Parent = card }, {
		Kit.corner(14),
		new("UIGradient", { Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.5, 0.2), NumberSequenceKeypoint.new(1, 1) }) }),
	})
	local grad = shine:FindFirstChildOfClass("UIGradient") :: UIGradient
	TweenService:Create(grad, TweenInfo.new(1.6, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1), { Rotation = 360 }):Play()
	Kit.text({ Text = headline, Size = UDim2.new(1, -px(20), 0, px(34)), Position = UDim2.fromOffset(px(10), px(12)), TextColor3 = C.Text, ZIndex = 72, MaxText = 30, Parent = card })
	Kit.text({ Text = def.name, Size = UDim2.new(1, -px(20), 0, px(50)), Position = UDim2.fromOffset(px(10), px(52)), TextColor3 = color, TextStrokeTransparency = 0.2, ZIndex = 72, MaxText = 44, Parent = card })
	local tag = new("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, px(108)), Size = Kit.size(170, 32), BackgroundColor3 = color, ZIndex = 72, Parent = card }, { Kit.round() })
	Kit.text({ Text = string.upper(def.rarity), Size = UDim2.fromScale(1, 1), TextColor3 = Color3.fromRGB(20, 20, 30), TextStrokeTransparency = 1, ZIndex = 73, MaxText = 22, Parent = tag })
	Kit.text({ Text = "+" .. fmt(def.income) .. " Münzen/s in deiner Basis", Size = UDim2.new(1, -px(20), 0, px(28)), Position = UDim2.fromOffset(px(10), px(150)), TextColor3 = C.Coin, ZIndex = 72, MaxText = 22, Parent = card })
	Kit.text({ Text = if isNew then "✨ NEU IM BESTIARIUM ✨" else "Sammlung aktualisiert", Size = UDim2.new(1, -px(20), 0, px(24)), Position = UDim2.fromOffset(px(10), px(186)), TextColor3 = if isNew then C.Level else C.Muted, ZIndex = 72, MaxText = 18, Parent = card })
	local scale = new("UIScale", { Scale = 0.3, Parent = card })
	TweenService:Create(scale, TweenInfo.new(0.4, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	if fxLevel >= 2 then
		flash(color, 0.5)
		confetti({ color, Color3.new(1, 1, 1), C.Gold })
		playSound("levelup")
	end
	task.delay(if fxLevel >= 2 then 3.6 else 2.6, function()
		if card.Parent then
			TweenService:Create(scale, TweenInfo.new(0.25), { Scale = 0 }):Play()
			Debris:AddItem(card, 0.3)
		end
	end)
end

-- Belohnungs-Karte (Quests, Login, Käufe)
local function rewardCard(title: string, lines: { string })
	if not ui.overlay or #lines == 0 then
		return
	end
	local card = Kit.panel({
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, px(150)),
		Size = Kit.size(400, 50 + #lines * 26),
		ZIndex = 65,
		BackgroundTransparency = 0.08,
		Parent = ui.overlay,
	}, C.Gold)
	Kit.text({ Text = "🎁 " .. title, Size = UDim2.new(1, -px(20), 0, px(30)), Position = UDim2.fromOffset(px(10), px(8)), TextColor3 = C.Gold, ZIndex = 66, MaxText = 22, Parent = card })
	for i, line in lines do
		Kit.text({ Text = line, Size = UDim2.new(1, -px(20), 0, px(24)), Position = UDim2.fromOffset(px(10), px(38 + (i - 1) * 26)), ZIndex = 66, MaxText = 20, Parent = card })
	end
	local scale = new("UIScale", { Scale = 0.5, Parent = card })
	TweenService:Create(scale, TweenInfo.new(0.3, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	task.delay(3.4, function()
		TweenService:Create(scale, TweenInfo.new(0.2), { Scale = 0 }):Play()
		Debris:AddItem(card, 0.25)
	end)
end

-- Ei ausbrüten: wackeln, aufbrechen, Karte
local function hatchAnimation(eggId: string, monsterId: string, isNew: boolean)
	if not ui.overlay then
		return
	end
	local egg = Config.Eggs[eggId]
	local dim = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.45, ZIndex = 68, BorderSizePixel = 0, Parent = ui.overlay })
	local icon = Kit.text({ AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.45), Size = Kit.size(180, 180), Text = egg.icon, MaxText = 150, TextStrokeTransparency = 1, ZIndex = 69, Parent = ui.overlay })
	playSound("hatch")
	for i = 1, 8 do
		task.delay(i * 0.13, function()
			icon.Rotation = if i % 2 == 0 then 14 else -14
		end)
	end
	task.delay(1.15, function()
		icon:Destroy()
		dim:Destroy()
		flash(egg.color, 0.7)
		monsterCard(monsterId, egg.name .. " geöffnet!", isNew)
	end)
end

----------------------------------------------------------------------
-- Weltpopups (Schaden, Münzen, Schnee)
----------------------------------------------------------------------
local function worldPopup(position: Vector3, text: string, color: Color3, big: boolean?)
	local anchor = new("Part", {
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		Transparency = 1,
		Size = Vector3.new(0.2, 0.2, 0.2),
		Position = position,
		Parent = workspace,
	})
	local bb = new("BillboardGui", { Size = if big then UDim2.fromOffset(px(240), px(64)) else UDim2.fromOffset(px(170), px(42)), AlwaysOnTop = true, LightInfluence = 0, MaxDistance = 160, Parent = anchor })
	local t = Kit.text({ Text = text, Size = UDim2.fromScale(1, 1), TextColor3 = color, TextStrokeTransparency = 0, MaxText = if big then 48 else 30, Parent = bb })
	local scale = new("UIScale", { Scale = if big then 0.4 else 0.7, Parent = t })
	TweenService:Create(scale, TweenInfo.new(0.25, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	TweenService:Create(bb, TweenInfo.new(1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { StudsOffset = Vector3.new(0, 4, 0) }):Play()
	TweenService:Create(t, TweenInfo.new(1, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
	Debris:AddItem(anchor, 1.1)
end

----------------------------------------------------------------------
-- Kamera-Wackeln
----------------------------------------------------------------------
local shakeUntil, shakeStrength = 0, 0
local function shake(seconds: number, strength: number)
	shakeUntil = math.max(shakeUntil, os.clock() + seconds)
	shakeStrength = math.max(shakeStrength, strength)
end

----------------------------------------------------------------------
-- Ausweichen & Rückstoß (der Client besitzt die Physik seines Charakters)
----------------------------------------------------------------------
local function push(velocity: Vector3, duration: number)
	local root = getRoot()
	if not root then
		return
	end
	local att = new("Attachment", { Name = "PushAttachment", Parent = root })
	local lv = new("LinearVelocity", {
		Attachment0 = att,
		MaxForce = 1e6,
		VectorVelocity = velocity,
		RelativeTo = Enum.ActuatorRelativeTo.World,
		Parent = root,
	})
	Debris:AddItem(lv, duration)
	Debris:AddItem(att, duration)
end

local DODGE_COOLDOWN = 1.2
local dodgeReady = 0
local function dodge()
	local now = os.clock()
	local root = getRoot()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if now < dodgeReady or not root or not humanoid or humanoid.Health <= 0 then
		return
	end
	dodgeReady = now + DODGE_COOLDOWN
	local dir = humanoid.MoveDirection * Vector3.new(1, 0, 1)
	if dir.Magnitude < 0.1 then
		dir = -(root.CFrame.LookVector * Vector3.new(1, 0, 1))
	end
	push(dir.Unit * 75 + Vector3.new(0, 8, 0), 0.18)
	R.Dodge:FireServer()
	playSound("dodge")
	Effects.Burst("snow", root.Position, 14)
end

local attackThrottle = 0
local function attack()
	local now = os.clock()
	if now < attackThrottle then
		return
	end
	attackThrottle = now + 0.12
	R.Attack:FireServer()
end

local abilityReadyAt = 0
local abilityCooldown = 1
local function useAbility()
	if os.clock() < abilityReadyAt then
		return
	end
	R.Ability:FireServer()
	playSound("ability")
end

----------------------------------------------------------------------
-- Fenster
----------------------------------------------------------------------
type Window = { frame: Frame, content: ScrollingFrame, tabs: { string }?, tab: string?, render: (Window) -> (), updaters: { () -> () } }
local windows: { [string]: Window } = {}
local currentWindow: string? = nil

local function closeWindows()
	for _, w in windows do
		w.frame.Visible = false
	end
	currentWindow = nil
end

local function clearContent(w: Window)
	for _, c in w.content:GetChildren() do
		if not c:IsA("UIListLayout") and not c:IsA("UIPadding") then
			c:Destroy()
		end
	end
	table.clear(w.updaters)
end

local function makeWindow(name: string, title: string, color: Color3, tabs: { string }?, render: (Window) -> ())
	local frame = Kit.panel({
		Name = name,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.52),
		Size = Kit.size(740, 500),
		BackgroundTransparency = 0.04,
		Visible = false,
		ZIndex = 30,
		Parent = ui.windows,
	}, color)
	local header = new("Frame", { Size = UDim2.new(1, 0, 0, px(52)), BackgroundColor3 = color, ZIndex = 31, BorderSizePixel = 0, Parent = frame }, { Kit.corner(14), Kit.gradient(Color3.new(1, 1, 1), Color3.fromRGB(170, 170, 170)) })
	Kit.text({ Text = title, Position = UDim2.fromOffset(px(16), px(8)), Size = UDim2.new(0.5, 0, 0, px(36)), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 32, MaxText = 30, Parent = header })
	Kit.button({ Text = "✕", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -px(8), 0, px(6)), Size = Kit.size(44, 40), ZIndex = 33, Parent = header }, C.Bad, closeWindows)

	local w: Window = { frame = frame, content = nil :: any, tabs = tabs, tab = tabs and tabs[1], render = render, updaters = {} }
	local top = 60
	if tabs then
		local bar = new("Frame", { Position = UDim2.fromOffset(px(14), px(60)), Size = UDim2.new(1, -px(28), 0, px(38)), BackgroundTransparency = 1, ZIndex = 31, Parent = frame }, { Kit.list(Enum.FillDirection.Horizontal, 8) })
		local buttons = {}
		for i, tabName in tabs do
			local b = Kit.button({ Text = tabName, Size = Kit.size(150, 36), LayoutOrder = i, ZIndex = 32, MaxText = 20, Parent = bar }, C.PanelLight)
			buttons[tabName] = b
			b.Activated:Connect(function()
				w.tab = tabName
				for n, other in buttons do
					other.BackgroundColor3 = if n == tabName then color else C.PanelLight
				end
				clearContent(w)
				w.render(w)
				w.content.CanvasPosition = Vector2.zero
			end)
			b.BackgroundColor3 = if i == 1 then color else C.PanelLight
		end
		(w :: any).tabButtons = buttons
		top = 106
	end
	w.content = new("ScrollingFrame", {
		Position = UDim2.fromOffset(px(14), px(top)),
		Size = UDim2.new(1, -px(28), 1, -px(top + 12)),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = px(8),
		ScrollBarImageColor3 = color,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ZIndex = 31,
		Parent = frame,
	}, { Kit.list(Enum.FillDirection.Vertical, 8), new("UIPadding", { PaddingRight = UDim.new(0, px(10)), PaddingBottom = UDim.new(0, px(6)) }) })
	windows[name] = w
end

openWindow = function(name: string, tab: string?)
	local w = windows[name]
	if not w then
		return
	end
	local wasOpen = w.frame.Visible and (not tab or w.tab == tab)
	closeWindows()
	if wasOpen then
		return
	end
	if tab and w.tabs then
		w.tab = tab
		for n, b in (w :: any).tabButtons do
			b.BackgroundColor3 = if n == tab then (w.frame:FindFirstChildOfClass("UIStroke") :: UIStroke).Color else C.PanelLight
		end
	end
	clearContent(w)
	w.render(w)
	w.frame.Visible = true
	currentWindow = name
	local scale = w.frame:FindFirstChildOfClass("UIScale") or new("UIScale", { Parent = w.frame })
	scale.Scale = 0.85
	TweenService:Create(scale, TweenInfo.new(0.22, Enum.EasingStyle.Back), { Scale = 1 }):Play()
end

-- Bausteine für Fensterinhalte
local function row(w: Window, height: number, order: number, color: Color3?): Frame
	return new("Frame", { Size = UDim2.new(1, 0, 0, px(height)), BackgroundColor3 = color or C.Card, BorderSizePixel = 0, LayoutOrder = order, ZIndex = 31, Parent = w.content }, { Kit.corner(12) })
end

local function section(w: Window, text: string, order: number)
	Kit.text({ Text = text, Size = UDim2.new(1, 0, 0, px(28)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = C.Muted, LayoutOrder = order, ZIndex = 31, MaxText = 20, Parent = w.content })
end

local function grid(w: Window, cellW: number, cellH: number, order: number): Frame
	return new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = order, ZIndex = 31, Parent = w.content }, {
		new("UIGridLayout", { CellSize = Kit.size(cellW, cellH), CellPadding = Kit.size(8, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
end

local function onUpdate(w: Window, fn: () -> ())
	table.insert(w.updaters, fn)
	fn()
end

----------------------------------------------------------------------
-- Fenster-Inhalte
----------------------------------------------------------------------
local function renderUpgrades(w: Window)
	if w.tab == "⬆️ Upgrades" then
		for i, def in Config.Upgrades do
			local r = row(w, 84, i)
			Kit.text({ Text = def.icon .. " " .. def.name, Position = UDim2.fromOffset(px(12), px(6)), Size = UDim2.new(0.62, 0, 0, px(30)), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 32, MaxText = 24, Parent = r })
			local level = Kit.text({ Position = UDim2.fromOffset(px(12), px(38)), Size = UDim2.new(0.62, 0, 0, px(18)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = C.Muted, ZIndex = 32, MaxText = 16, Parent = r })
			local effect = Kit.text({ Position = UDim2.fromOffset(px(12), px(58)), Size = UDim2.new(0.62, 0, 0, px(18)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = C.Level, ZIndex = 32, MaxText = 16, Parent = r })
			local buy = Kit.button({ AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -px(10), 0.5, 0), Size = UDim2.new(0.34, 0, 0, px(58)), ZIndex = 32, Parent = r }, C.Gold)
			buy.Activated:Connect(function()
				local ok, msg = R.BuyUpgrade:InvokeServer(def.id)
				if msg then
					toast(msg, if ok then C.Level else Color3.fromRGB(255, 140, 140))
				end
				if not ok then
					playSound("hit")
				end
			end)
			onUpdate(w, function()
				if not state then
					return
				end
				local lvl = state.upgrades[def.id] or 0
				level.Text = string.format("Stufe %d / %d · %s", lvl, def.max, def.desc)
				if lvl >= def.max then
					effect.Text = Config.UpgradeEffectText(def.id, lvl)
					buy.Text = "MAX"
					buy.BackgroundColor3 = Color3.fromRGB(90, 90, 110)
				else
					effect.Text = Config.UpgradeEffectText(def.id, lvl) .. "  →  " .. Config.UpgradeEffectText(def.id, lvl + 1)
					local cost = Config.UpgradeCost(def, lvl)
					buy.Text = "💰 " .. fmt(cost)
					buy.BackgroundColor3 = if state.coins >= cost then C.Good else Color3.fromRGB(110, 100, 80)
				end
			end)
		end
	else
		local base = Config.SwordDamage(if state then state.upgrades.sword or 0 else 0)
		Kit.text({ Text = "Jede Waffe spielt sich anders. Grundschaden aus der Waffenschmiede: " .. base .. " · Spezial: Taste F / ⚡", Size = UDim2.new(1, 0, 0, px(40)), TextColor3 = C.Muted, LayoutOrder = 0, ZIndex = 31, MaxText = 17, Parent = w.content })
		for i, def in Weapons.List do
			local r = row(w, 104, i)
			new("UIStroke", { Color = def.color, Thickness = px(2), Transparency = 0.4, Parent = r })
			Kit.text({ Text = def.icon .. " " .. def.name, Position = UDim2.fromOffset(px(12), px(6)), Size = UDim2.new(0.64, 0, 0, px(28)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = def.color, ZIndex = 32, MaxText = 24, Parent = r })
			Kit.text({ Text = def.strength, Position = UDim2.fromOffset(px(12), px(36)), Size = UDim2.new(0.64, 0, 0, px(20)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = C.Text, ZIndex = 32, MaxText = 16, Parent = r })
			Kit.text({
				Text = string.format("⚔️ %s Schaden/s · ⏱️ %.2fs · ⚡ %s", fmt(Weapons.Dps(def, base)), def.cooldown, def.special.name),
				Position = UDim2.fromOffset(px(12), px(58)), Size = UDim2.new(0.64, 0, 0, px(18)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = C.Muted, ZIndex = 32, MaxText = 15, Parent = r,
			})
			Kit.text({ Text = def.special.desc, Position = UDim2.fromOffset(px(12), px(78)), Size = UDim2.new(0.64, 0, 0, px(18)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = C.Muted, ZIndex = 32, MaxText = 14, Parent = r })
			local b = Kit.button({ AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -px(10), 0.5, 0), Size = UDim2.new(0.32, 0, 0, px(58)), ZIndex = 32, MaxText = 20, Parent = r }, C.Gold)
			b.Activated:Connect(function()
				if not state then
					return
				end
				local fn = if state.weapons[def.id] then R.EquipWeapon else R.BuyWeapon
				local ok, msg = fn:InvokeServer(def.id)
				if msg then
					toast(msg, if ok then C.Level else Color3.fromRGB(255, 140, 140))
				end
			end)
			onUpdate(w, function()
				if not state then
					return
				end
				if state.equippedWeapon == def.id then
					b.Text, b.BackgroundColor3 = "✔ Ausgerüstet", Color3.fromRGB(60, 120, 90)
				elseif state.weapons[def.id] then
					b.Text, b.BackgroundColor3 = "Ausrüsten", C.Accent
				elseif def.source == "drop" then
					b.Text, b.BackgroundColor3 = "🎲 Boss-Beute", Color3.fromRGB(90, 90, 110)
				elseif def.source == "starter" then
					b.Text, b.BackgroundColor3 = "🎁 Starterpaket", Color3.fromRGB(90, 90, 110)
				elseif state.maxPlanet < def.requiresPlanet then
					b.Text, b.BackgroundColor3 = "🔒 " .. Config.Planets[def.requiresPlanet].name, Color3.fromRGB(90, 90, 110)
				else
					b.Text = "💰 " .. fmt(def.price)
					b.BackgroundColor3 = if state.coins >= def.price then C.Good else Color3.fromRGB(110, 100, 80)
				end
			end)
		end
	end
end

local function productCard(parent: Instance, order: number, icon: string, name: string, desc: string, color: Color3, kind: string, id: number, owned: () -> boolean, onBuy: () -> (), w: Window)
	local card = new("Frame", { BackgroundColor3 = C.Card, LayoutOrder = order, ZIndex = 31, Parent = parent }, { Kit.corner(12), Kit.stroke(color, 2, 0.35) })
	Kit.text({ Text = icon, Position = UDim2.fromOffset(px(8), px(8)), Size = Kit.size(44, 44), TextStrokeTransparency = 1, ZIndex = 32, MaxText = 40, Parent = card })
	Kit.text({ Text = name, Position = UDim2.fromOffset(px(58), px(8)), Size = UDim2.new(1, -px(66), 0, px(26)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = color, ZIndex = 32, MaxText = 20, Parent = card })
	Kit.text({ Text = desc, Position = UDim2.fromOffset(px(10), px(56)), Size = UDim2.new(1, -px(20), 0, px(48)), TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, TextColor3 = C.Muted, Font = Kit.FontBody, ZIndex = 32, MaxText = 14, Parent = card })
	local b = Kit.button({ AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -px(8)), Size = UDim2.new(1, -px(20), 0, px(38)), ZIndex = 32, MaxText = 18, Parent = card }, C.Good)
	b.Activated:Connect(function()
		if id ~= 0 and not owned() then
			onBuy()
		end
	end)
	local price = "…"
	priceText(kind, id, function(text)
		price = text
		if b.Parent and not owned() then
			b.Text = text
		end
	end)
	onUpdate(w, function()
		if owned() then
			b.Text, b.BackgroundColor3 = "✔ Im Besitz", Color3.fromRGB(60, 120, 90)
		elseif id == 0 then
			b.Text, b.BackgroundColor3 = "Bald verfügbar", Color3.fromRGB(90, 90, 110)
		else
			b.Text, b.BackgroundColor3 = price, C.Good
		end
	end)
	return card
end

local function renderShop(w: Window)
	if w.tab == "🎁 Angebote" then
		local starter = Shop.ProductByKey.StarterPack
		if not (state and state.purchases and state.purchases.StarterPack) then
			local r = row(w, 210, 1, Color3.fromRGB(45, 35, 80))
			new("UIStroke", { Color = C.Gold, Thickness = px(3), Parent = r })
			Kit.text({ Text = "🎁 STARTERPAKET", Position = UDim2.fromOffset(px(14), px(8)), Size = UDim2.new(0.6, 0, 0, px(34)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = C.Gold, ZIndex = 32, MaxText = 30, Parent = r })
			Kit.text({ Text = "Einmal pro Spieler · alles sofort", Position = UDim2.fromOffset(px(14), px(42)), Size = UDim2.new(0.6, 0, 0, px(20)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = C.Muted, ZIndex = 32, MaxText = 15, Parent = r })
			local g = starter.grant
			local items = {
				"🌟 " .. Weapons.ById[g.weapon].name .. " (exklusive Waffe)",
				"🌈 Schneeball-Skin „" .. Shop.BallSkinById[g.ballSkin].name .. "“",
				"💎 1× Premium-Ei",
				"💰 " .. fmt(g.coins) .. " Münzen",
				"⏱️ 2× Münzen für " .. g.boost.minutes .. " Minuten",
				"⭐ Titel „" .. g.title .. "“ über deinem Kopf",
			}
			for i, line in items do
				local col = (i - 1) % 2
				local rowI = (i - 1) // 2
				Kit.text({ Text = line, Position = UDim2.new(col * 0.5, px(14), 0, px(70 + rowI * 30)), Size = UDim2.new(0.5, -px(20), 0, px(26)), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 32, MaxText = 16, Font = Kit.FontBody, Parent = r })
			end
			local b = Kit.button({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -px(14), 0, px(12)), Size = Kit.size(200, 50), ZIndex = 33, MaxText = 22, Parent = r }, C.Good)
			priceText("product", starter.id, function(text)
				if b.Parent then
					b.Text = text
					b.BackgroundColor3 = if starter.id == 0 then Color3.fromRGB(90, 90, 110) else C.Good
				end
			end)
			b.Activated:Connect(function()
				buyProduct(starter)
			end)
		end
		section(w, "Eier & Boosts", 2)
		local g = grid(w, 225, 160, 3)
		for i, key in { "PremiumEgg", "PremiumEgg3", "BoostCoins", "BoostSnow", "BoostLuck" } do
			local p = Shop.ProductByKey[key]
			productCard(g, i, p.icon, p.name, p.desc, C.Purple, "product", p.id, function()
				return false
			end, function()
				buyProduct(p)
			end, w)
		end
		Kit.text({ Text = "Chancen der Premium-Eier siehst du im Fenster 🥚 Eier.", Size = UDim2.new(1, 0, 0, px(24)), TextColor3 = C.Muted, LayoutOrder = 4, ZIndex = 31, MaxText = 15, Parent = w.content })
	elseif w.tab == "⭐ Pässe" then
		local g = grid(w, 225, 160, 1)
		for i, pass in Shop.GamePasses do
			productCard(g, i, pass.icon, pass.name, pass.desc, C.Gold, "pass", pass.id, function()
				return state ~= nil and state.passes[pass.key] == true
			end, function()
				buyPass(pass)
			end, w)
		end
	else
		section(w, "Schneeball-Skins", 1)
		local g = grid(w, 168, 150, 2)
		for i, skin in Shop.BallSkins do
			local card = new("Frame", { BackgroundColor3 = C.Card, LayoutOrder = i, ZIndex = 31, Parent = g }, { Kit.corner(12) })
			new("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, px(8)), Size = Kit.size(56, 56), BackgroundColor3 = skin.color, ZIndex = 32, Parent = card }, { Kit.round(), Kit.stroke(skin.sparkle or Color3.new(1, 1, 1), 3, 0.2) })
			Kit.text({ Text = skin.name, Position = UDim2.fromOffset(px(6), px(68)), Size = UDim2.new(1, -px(12), 0, px(24)), ZIndex = 32, MaxText = 18, Parent = card })
			local b = Kit.button({ AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -px(8)), Size = UDim2.new(1, -px(16), 0, px(40)), ZIndex = 32, MaxText = 15, Parent = card }, C.Accent)
			local product: any = nil
			for _, p in Shop.Products do
				if p.grant.ballSkin == skin.id and p.key ~= "StarterPack" then
					product = p
				end
			end
			b.Activated:Connect(function()
				if not state then
					return
				end
				if state.ballSkins[skin.id] then
					local ok, msg = R.EquipSkin:InvokeServer("ball", skin.id)
					toast(msg, if ok then C.Level else Color3.fromRGB(255, 140, 140))
				elseif product then
					buyProduct(product)
				elseif skin.source == "vip" then
					buyPass(Shop.PassByKey.VIP)
				elseif skin.source == "starter" then
					openWindow("Shop", "🎁 Angebote")
				end
			end)
			onUpdate(w, function()
				if not state then
					return
				end
				if state.equippedBall == skin.id then
					b.Text, b.BackgroundColor3 = "✔ Aktiv", Color3.fromRGB(60, 120, 90)
				elseif state.ballSkins[skin.id] then
					b.Text, b.BackgroundColor3 = "Ausrüsten", C.Accent
				elseif skin.source == "level" then
					b.Text, b.BackgroundColor3 = "🔒 Level " .. skin.level, Color3.fromRGB(90, 90, 110)
				elseif skin.source == "planet" then
					b.Text, b.BackgroundColor3 = "🔒 " .. Config.Planets[skin.planet].name, Color3.fromRGB(90, 90, 110)
				elseif skin.source == "vip" then
					b.Text, b.BackgroundColor3 = "👑 VIP-Pass", C.Gold
				elseif skin.source == "starter" then
					b.Text, b.BackgroundColor3 = "🎁 Starterpaket", C.Gold
				elseif product and product.id ~= 0 then
					b.BackgroundColor3 = C.Good
					priceText("product", product.id, function(text)
						if b.Parent and not state.ballSkins[skin.id] then
							b.Text = text
						end
					end)
				else
					b.Text, b.BackgroundColor3 = "Bald verfügbar", Color3.fromRGB(90, 90, 110)
				end
			end)
		end
		section(w, "Waffen-Skins (für alle Waffen)", 3)
		local g2 = grid(w, 168, 130, 4)
		for i, skin in Weapons.Skins do
			local card = new("Frame", { BackgroundColor3 = C.Card, LayoutOrder = i, ZIndex = 31, Parent = g2 }, { Kit.corner(12) })
			new("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, px(10)), Size = Kit.size(80, 16), BackgroundColor3 = skin.color or Color3.fromRGB(230, 60, 70), ZIndex = 32, Parent = card }, { Kit.round() })
			Kit.text({ Text = skin.name, Position = UDim2.fromOffset(px(6), px(34)), Size = UDim2.new(1, -px(12), 0, px(24)), ZIndex = 32, MaxText = 18, Parent = card })
			local b = Kit.button({ AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -px(8)), Size = UDim2.new(1, -px(16), 0, px(40)), ZIndex = 32, MaxText = 15, Parent = card }, C.Accent)
			local product: any = nil
			for _, p in Shop.Products do
				if p.grant.weaponSkin == skin.id then
					product = p
				end
			end
			b.Activated:Connect(function()
				if not state then
					return
				end
				if skin.id == "none" or state.weaponSkins[skin.id] then
					local ok, msg = R.EquipSkin:InvokeServer("weapon", skin.id)
					toast(msg, if ok then C.Level else Color3.fromRGB(255, 140, 140))
				elseif product then
					buyProduct(product)
				end
			end)
			onUpdate(w, function()
				if not state then
					return
				end
				local owned = skin.id == "none" or state.weaponSkins[skin.id]
				if state.equippedWeaponSkin == skin.id then
					b.Text, b.BackgroundColor3 = "✔ Aktiv", Color3.fromRGB(60, 120, 90)
				elseif owned then
					b.Text, b.BackgroundColor3 = "Ausrüsten", C.Accent
				elseif product and product.id ~= 0 then
					b.BackgroundColor3 = C.Good
					priceText("product", product.id, function(text)
						if b.Parent then
							b.Text = text
						end
					end)
				else
					b.Text, b.BackgroundColor3 = if product then "Bald verfügbar" else "Bald verfügbar", Color3.fromRGB(90, 90, 110)
				end
			end)
		end
	end
end

local function renderEggs(w: Window)
	Kit.text({ Text = "Eier findest du in Truhen, als Quest- und Login-Belohnung. Alle Chancen sind exakt so, wie der Server würfelt.", Size = UDim2.new(1, 0, 0, px(40)), TextColor3 = C.Muted, LayoutOrder = 0, ZIndex = 31, MaxText = 16, Parent = w.content })
	for i, eggId in Config.EggOrder do
		local egg = Config.Eggs[eggId]
		local r = row(w, 118, i)
		new("UIStroke", { Color = egg.color, Thickness = px(2), Transparency = 0.35, Parent = r })
		Kit.text({ Text = egg.icon, Position = UDim2.fromOffset(px(8), px(10)), Size = Kit.size(60, 60), TextStrokeTransparency = 1, ZIndex = 32, MaxText = 50, Parent = r })
		local title = Kit.text({ Position = UDim2.fromOffset(px(74), px(8)), Size = UDim2.new(0.55, 0, 0, px(28)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = egg.color, ZIndex = 32, MaxText = 22, Parent = r })
		local odds = Kit.text({ Position = UDim2.fromOffset(px(74), px(38)), Size = UDim2.new(1, -px(270), 0, px(72)), TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, Font = Kit.FontBody, TextColor3 = C.Muted, ZIndex = 32, MaxText = 13, RichText = true, Parent = r })
		local b = Kit.button({ AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -px(10), 0.5, 0), Size = Kit.size(170, 56), ZIndex = 32, MaxText = 20, Parent = r }, C.Good)
		b.Activated:Connect(function()
			if not state then
				return
			end
			if (state.eggs[eggId] or 0) > 0 then
				local ok, msg = R.HatchEgg:InvokeServer(eggId)
				if not ok and msg then
					toast(msg, Color3.fromRGB(255, 140, 140))
				end
			elseif eggId == "premium" then
				openWindow("Shop", "🎁 Angebote")
			end
		end)
		onUpdate(w, function()
			if not state then
				return
			end
			local count = state.eggs[eggId] or 0
			title.Text = egg.name .. "  ×" .. count
			local parts = {}
			for _, e in eggOdds(eggId) do
				local def = Config.Enemies[e.id]
				local c = rarityColor(def.rarity)
				table.insert(parts, string.format('<font color="#%s">%s</font> %.1f%%', c:ToHex(), def.name, e.chance * 100))
			end
			odds.Text = table.concat(parts, " · ")
			if count > 0 then
				b.Text, b.BackgroundColor3 = "🥚 Öffnen", C.Good
			elseif eggId == "premium" then
				b.Text, b.BackgroundColor3 = "💎 Im Shop", C.Purple
			else
				b.Text, b.BackgroundColor3 = "Keine Eier", Color3.fromRGB(90, 90, 110)
			end
		end)
	end
end

local function renderCollection(w: Window)
	local stats = Kit.text({ Size = UDim2.new(1, 0, 0, px(30)), TextColor3 = C.Text, LayoutOrder = 0, ZIndex = 31, MaxText = 20, Parent = w.content })
	local g = grid(w, 168, 150, 1)
	local cards = {}
	for i, id in monsterOrder do
		local def = Config.Enemies[id]
		local color = rarityColor(def.rarity)
		local card = new("Frame", { BackgroundColor3 = C.Card, LayoutOrder = i, ZIndex = 31, Parent = g }, { Kit.corner(12), Kit.stroke(color, 2, 0.25) })
		local tag = new("Frame", { Position = UDim2.fromOffset(px(6), px(6)), Size = UDim2.new(1, -px(12), 0, px(20)), BackgroundColor3 = color, ZIndex = 32, Parent = card }, { Kit.round() })
		Kit.text({ Text = string.upper(def.rarity) .. (if def.boss then " · BOSS" else ""), Size = UDim2.fromScale(1, 1), TextColor3 = Color3.fromRGB(20, 20, 30), TextStrokeTransparency = 1, ZIndex = 33, MaxText = 13, Parent = tag })
		local name = Kit.text({ Position = UDim2.fromOffset(px(6), px(30)), Size = UDim2.new(1, -px(12), 0, px(40)), ZIndex = 32, MaxText = 18, Parent = card })
		local info = Kit.text({ Position = UDim2.fromOffset(px(6), px(72)), Size = UDim2.new(1, -px(12), 0, px(72)), TextYAlignment = Enum.TextYAlignment.Top, Font = Kit.FontBody, TextColor3 = C.Muted, ZIndex = 32, MaxText = 13, Parent = card })
		cards[id] = { card = card, name = name, info = info }
		if (Config.RarityFx[def.rarity] or 0) >= 2 then
			Kit.gradient(Color3.fromRGB(60, 60, 90), color:Lerp(Color3.new(0, 0, 0), 0.6), 45).Parent = card
		end
	end
	onUpdate(w, function()
		if not state then
			return
		end
		local discovered, total, owned = 0, 0, 0
		for _, id in monsterOrder do
			local def = Config.Enemies[id]
			local count = state.monsters[id] or 0
			local seen = state.discovered[id] or count > 0
			total += 1
			if seen then
				discovered += 1
			end
			if count > 0 then
				owned += 1
			end
			local c = cards[id]
			if seen then
				c.name.Text = def.name .. (if count > 0 then "  ×" .. count else "")
				c.name.TextColor3 = if count > 0 then Color3.new(1, 1, 1) else C.Muted
				c.info.Text = string.format("💰 +%s/s\n🎯 Fang: %d%%\n📍 %s", fmt(def.income), math.floor(def.captureChance * 100 + 0.5), def.location)
				c.card.BackgroundTransparency = 0
			else
				c.name.Text = "???"
				c.name.TextColor3 = Color3.fromRGB(120, 120, 140)
				c.info.Text = "Noch nicht entdeckt\n📍 " .. def.location
				c.card.BackgroundTransparency = 0.4
			end
		end
		local used = 0
		for _, n in state.monsters do
			used += n
		end
		stats.Text = string.format("📖 Entdeckt %d/%d · 👻 Arten gefangen %d · 🏛️ Sockel %d/%d", discovered, total, owned, math.min(used, state.slots), state.slots)
	end)
end

local function renderPlanets(w: Window)
	Kit.text({ Text = "Sammle Schnee und starte an der Rampe. Mehr Startkraft = weiter weg. Erreichte Planeten kannst du hier jederzeit besuchen.", Size = UDim2.new(1, 0, 0, px(40)), TextColor3 = C.Muted, LayoutOrder = 0, ZIndex = 31, MaxText = 16, Parent = w.content })
	for i, def in Config.Planets do
		local r = row(w, 92, i)
		new("UIStroke", { Color = def.accentColor, Thickness = px(2), Transparency = 0.3, Parent = r })
		Kit.text({ Text = "🪐 " .. def.name, Position = UDim2.fromOffset(px(12), px(6)), Size = UDim2.new(0.62, 0, 0, px(30)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = def.accentColor, ZIndex = 32, MaxText = 24, Parent = r })
		local names = {}
		for _, id in def.enemies do
			table.insert(names, Config.Enemies[id].name)
		end
		Kit.text({ Text = table.concat(names, ", ") .. (if def.boss then " · 👑 " .. Config.Enemies[def.boss].name else ""), Position = UDim2.fromOffset(px(12), px(38)), Size = UDim2.new(0.62, 0, 0, px(20)), TextXAlignment = Enum.TextXAlignment.Left, Font = Kit.FontBody, TextColor3 = C.Muted, ZIndex = 32, MaxText = 14, Parent = r })
		Kit.text({ Text = "🚀 " .. fmt(def.required) .. " Startkraft nötig · " .. def.chestName .. " · versteckter Schatz", Position = UDim2.fromOffset(px(12), px(62)), Size = UDim2.new(0.62, 0, 0, px(20)), TextXAlignment = Enum.TextXAlignment.Left, Font = Kit.FontBody, TextColor3 = C.Muted, ZIndex = 32, MaxText = 14, Parent = r })
		local go = Kit.button({ AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -px(10), 0.5, 0), Size = UDim2.new(0.33, 0, 0, px(58)), ZIndex = 32, MaxText = 20, Parent = r }, C.Good)
		go.Activated:Connect(function()
			if state and state.maxPlanet >= i then
				R.Teleport:FireServer(i)
				closeWindows()
			end
		end)
		onUpdate(w, function()
			if not state then
				return
			end
			if state.maxPlanet >= i then
				go.Text, go.BackgroundColor3 = "✈️ Reisen", C.Good
			else
				go.Text, go.BackgroundColor3 = "🔒 " .. fmt(def.required) .. " Kraft", Color3.fromRGB(90, 90, 110)
			end
		end)
	end
end

local function questRow(w: Window, order: number, getQuest: () -> any?)
	local r = row(w, 70, order)
	local text = Kit.text({ Position = UDim2.fromOffset(px(12), px(6)), Size = UDim2.new(0.66, 0, 0, px(26)), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 32, MaxText = 19, Parent = r })
	local reward = Kit.text({ Position = UDim2.fromOffset(px(12), px(36)), Size = UDim2.new(0.66, 0, 0, px(24)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = C.Coin, Font = Kit.FontBody, ZIndex = 32, MaxText = 15, Parent = r })
	local fill, barText = Kit.bar(r, { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -px(12), 0.5, 0), Size = UDim2.new(0.3, 0, 0, px(26)), ZIndex = 32 }, C.Good, C.Level)
	onUpdate(w, function()
		local q = getQuest()
		if not q then
			r.Visible = false
			return
		end
		r.Visible = true
		text.Text = (if q.done then "✅ " else "") .. q.text
		reward.Text = "Belohnung: " .. rewardText(q.reward)
		Kit.setBar(fill, q.progress / q.amount)
		barText.Text = if q.done then "Erledigt!" else fmt(q.progress) .. " / " .. fmt(q.amount)
		r.BackgroundColor3 = if q.done then Color3.fromRGB(35, 70, 55) else C.Card
	end)
end

local function renderQuests(w: Window)
	section(w, "🧭 Mission", 1)
	questRow(w, 2, function()
		if not state or not state.mission then
			return nil
		end
		local m = Quests.Missions[state.mission.index]
		return m and { text = string.format("%d/%d · %s", state.mission.index, state.mission.total, m.text), reward = m.reward, progress = state.mission.progress, amount = state.mission.amount, done = false }
	end)
	local resetLabel = Kit.text({ Size = UDim2.new(1, 0, 0, px(28)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = C.Muted, LayoutOrder = 3, ZIndex = 31, MaxText = 20, Parent = w.content })
	onUpdate(w, function()
		local now = os.time()
		resetLabel.Text = "📅 Tagesaufgaben · neu in " .. Kit.formatTime(86400 - now % 86400)
	end)
	for i = 1, 3 do
		questRow(w, 3 + i, function()
			return state and state.daily[i]
		end)
	end
	section(w, "🏆 Wochen-Challenges", 10)
	for i = 1, 3 do
		questRow(w, 10 + i, function()
			return state and state.weekly[i]
		end)
	end
	section(w, "🎯 Kopfgeld (endlos wiederholbar)", 20)
	questRow(w, 21, function()
		if not state then
			return nil
		end
		return { text = "Besiege " .. state.bounty.amount .. " Monster (erfüllt: " .. state.bounty.completed .. "×)", reward = Quests.BountyReward(state.maxPlanet), progress = state.bounty.progress, amount = state.bounty.amount, done = false }
	end)
	section(w, "📆 Login-Serie", 30)
	local strip = new("Frame", { Size = UDim2.new(1, 0, 0, px(84)), BackgroundTransparency = 1, LayoutOrder = 31, ZIndex = 31, Parent = w.content }, { Kit.list(Enum.FillDirection.Horizontal, 6) })
	local tiles = {}
	for i, entry in Quests.LoginRewards do
		local tile = new("Frame", { Size = UDim2.new(1 / 7, -px(6), 1, 0), BackgroundColor3 = C.Card, LayoutOrder = i, ZIndex = 32, Parent = strip }, { Kit.corner(10) })
		Kit.text({ Text = "Tag " .. i, Size = UDim2.new(1, 0, 0, px(24)), TextColor3 = C.Muted, ZIndex = 33, MaxText = 15, Parent = tile })
		Kit.text({ Text = entry.text, Position = UDim2.fromOffset(0, px(26)), Size = UDim2.new(1, 0, 1, -px(30)), Font = Kit.FontBody, ZIndex = 33, MaxText = 13, Parent = tile })
		tiles[i] = tile
	end
	onUpdate(w, function()
		if not state then
			return
		end
		local today = ((math.max(1, state.streak) - 1) % 7) + 1
		for i, tile in tiles do
			tile.BackgroundColor3 = if i == today then Color3.fromRGB(60, 130, 90) elseif i < today then Color3.fromRGB(40, 60, 55) else C.Card
		end
	end)
end

----------------------------------------------------------------------
-- HUD aufbauen (bei Größenänderung komplett neu)
----------------------------------------------------------------------
local function pill(parent: Instance, order: number, width: number, color: Color3): (Frame, TextLabel, TextLabel)
	local frame = Kit.panel({ Size = Kit.size(width, 50), LayoutOrder = order, Parent = parent }, color)
	local main = Kit.text({ Position = UDim2.fromOffset(px(10), px(3)), Size = UDim2.new(1, -px(20), 0, px(28)), TextColor3 = color, TextXAlignment = Enum.TextXAlignment.Left, MaxText = 24, Parent = frame })
	local sub = Kit.text({ Position = UDim2.fromOffset(px(10), px(30)), Size = UDim2.new(1, -px(20), 0, px(16)), TextColor3 = C.Muted, TextXAlignment = Enum.TextXAlignment.Left, Font = Kit.FontBody, MaxText = 13, Parent = frame })
	return frame, main, sub
end

local function menuButton(parent: Instance, order: number, icon: string, caption: string, color: Color3, onClick: () -> ()): TextButton
	local b = Kit.button({ Size = Kit.size(62, 62), LayoutOrder = order, Parent = parent }, color, onClick)
	Kit.text({ Text = icon, Size = UDim2.new(1, 0, 0.62, 0), TextStrokeTransparency = 1, MaxText = 30, Parent = b })
	Kit.text({ Text = caption, Position = UDim2.fromScale(0, 0.6), Size = UDim2.new(1, 0, 0.4, 0), MaxText = 13, Parent = b })
	return b
end

local function badge(parent: Instance): TextLabel
	local f = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(1, -px(4), 0, px(4)), Size = Kit.size(24, 24), BackgroundColor3 = C.Bad, Visible = false, ZIndex = 5, Parent = parent }, { Kit.round(), Kit.stroke(Color3.new(1, 1, 1), 2, 0) })
	return Kit.text({ Size = UDim2.fromScale(1, 1), ZIndex = 6, MaxText = 14, Parent = f })
end

local function buildUI()
	if ui.root then
		ui.root:Destroy()
	end
	Kit.SetScale(computeScale())
	ui = {}
	local root = new("Frame", { Name = "Root", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = screen })
	ui.root = root

	-- OBEN: Was habe ich?
	local top = new("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, px(6)), Size = UDim2.new(0, 0, 0, px(50)), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 1, Parent = root }, { Kit.list(Enum.FillDirection.Horizontal, 6) })
	local coinFrame
	coinFrame, ui.coins, ui.income = pill(top, 1, 170, C.Coin)
	ui.coinFrame = coinFrame
	_, ui.snow, ui.snowSub = pill(top, 2, 140, C.Snow)
	_, ui.power, ui.powerSub = pill(top, 3, 160, C.Power)
	local levelFrame
	levelFrame, ui.level, ui.levelSub = pill(top, 4, 150, C.Level)
	ui.levelSub.Visible = false
	ui.xpFill, ui.xpText = Kit.bar(levelFrame, { Position = UDim2.fromOffset(px(10), px(31)), Size = UDim2.new(1, -px(20), 0, px(14)) }, C.Good, C.Level)
	ui.xpText.Visible = false
	_, ui.location, ui.locationSub = pill(top, 5, 160, C.Text)

	-- LINKS: Menü (2 Spalten, kompakt)
	local menu = new("Frame", { Position = UDim2.fromOffset(px(8), px(64)), Size = Kit.size(132, 204), BackgroundTransparency = 1, Parent = root }, {
		new("UIGridLayout", { CellSize = Kit.size(62, 62), CellPadding = Kit.size(8, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	menuButton(menu, 1, "⭐", "Shop", Color3.fromRGB(235, 160, 30), function()
		openWindow("Shop")
	end)
	menuButton(menu, 2, "⬆️", "Upgrades", Color3.fromRGB(45, 170, 85), function()
		openWindow("Upgrades")
	end)
	local eggButton = menuButton(menu, 3, "🥚", "Eier", Color3.fromRGB(200, 90, 160), function()
		openWindow("Eggs")
	end)
	ui.eggBadge = badge(eggButton)
	menuButton(menu, 4, "👻", "Sammlung", Color3.fromRGB(140, 75, 225), function()
		openWindow("Collection")
	end)
	menuButton(menu, 5, "🌍", "Planeten", Color3.fromRGB(45, 130, 230), function()
		openWindow("Planets")
	end)
	local questButton = menuButton(menu, 6, "📜", "Quests", Color3.fromRGB(230, 90, 60), function()
		openWindow("Quests")
	end)
	ui.questBadge = badge(questButton)

	-- RECHTS: Was ist mein nächstes Ziel?
	local right = new("Frame", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -px(8), 0, px(64)), Size = UDim2.new(0, px(280), 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Parent = root }, { Kit.list(Enum.FillDirection.Vertical, 6) })
	ui.right = right
	-- Event
	local eventFrame = Kit.panel({ Size = UDim2.new(1, 0, 0, px(40)), LayoutOrder = 1, Visible = false, Parent = right }, Color3.fromRGB(255, 70, 90))
	ui.eventFrame = eventFrame
	ui.eventText = Kit.text({ Position = UDim2.fromOffset(px(8), px(4)), Size = UDim2.new(1, -px(16), 1, -px(8)), MaxText = 16, Parent = eventFrame })
	-- Ziel (Tutorial / Mission)
	local goal = Kit.panel({ Size = UDim2.new(1, 0, 0, px(96)), LayoutOrder = 2, Parent = right }, C.Gold)
	ui.goal = goal
	ui.goalTitle = Kit.text({ Position = UDim2.fromOffset(px(10), px(6)), Size = UDim2.new(1, -px(60), 0, px(20)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = C.Gold, MaxText = 15, Parent = goal })
	ui.goalText = Kit.text({ Position = UDim2.fromOffset(px(10), px(28)), Size = UDim2.new(1, -px(20), 0, px(36)), TextXAlignment = Enum.TextXAlignment.Left, MaxText = 18, Parent = goal })
	ui.goalFill, ui.goalBar = Kit.bar(goal, { Position = UDim2.fromOffset(px(10), px(68)), Size = UDim2.new(1, -px(20), 0, px(18)) }, C.Gold, Color3.fromRGB(255, 120, 60))
	ui.skip = Kit.button({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -px(6), 0, px(4)), Size = Kit.size(56, 22), Text = "Skip ⏭", MaxText = 12, Visible = false, Parent = goal }, Color3.fromRGB(80, 80, 100), function()
		R.TutorialSkip:FireServer()
	end)
	-- Nächste Freischaltung
	local nextFrame = Kit.panel({ Size = UDim2.new(1, 0, 0, px(60)), LayoutOrder = 3, Parent = right }, C.Snow)
	ui.nextText = Kit.text({ Position = UDim2.fromOffset(px(10), px(4)), Size = UDim2.new(1, -px(20), 0, px(24)), TextXAlignment = Enum.TextXAlignment.Left, MaxText = 16, Parent = nextFrame })
	ui.nextFill, ui.nextBar = Kit.bar(nextFrame, { Position = UDim2.fromOffset(px(10), px(32)), Size = UDim2.new(1, -px(20), 0, px(20)) }, Color3.fromRGB(80, 200, 255), Color3.fromRGB(170, 110, 255))
	-- Tagesaufgaben (kompakt)
	local daily = Kit.panel({ Size = UDim2.new(1, 0, 0, px(112)), LayoutOrder = 4, Parent = right }, Color3.fromRGB(230, 90, 60))
	ui.daily = daily
	Kit.text({ Text = "📅 Tagesaufgaben", Position = UDim2.fromOffset(px(10), px(4)), Size = UDim2.new(1, -px(20), 0, px(20)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Color3.fromRGB(255, 160, 120), MaxText = 15, Parent = daily })
	ui.dailyRows = {}
	for i = 1, 3 do
		ui.dailyRows[i] = Kit.text({ Position = UDim2.fromOffset(px(10), px(26 + (i - 1) * 28)), Size = UDim2.new(1, -px(20), 0, px(26)), TextXAlignment = Enum.TextXAlignment.Left, Font = Kit.FontBody, MaxText = 14, Parent = daily })
	end
	-- aktive Boosts
	local boosts = Kit.panel({ Size = UDim2.new(1, 0, 0, px(34)), LayoutOrder = 5, Visible = false, Parent = right }, C.Purple)
	ui.boosts = boosts
	ui.boostText = Kit.text({ Position = UDim2.fromOffset(px(8), px(4)), Size = UDim2.new(1, -px(16), 1, -px(8)), MaxText = 15, Parent = boosts })
	-- auf kleinen Bildschirmen: Tagesaufgaben einklappen (stehen im Quest-Fenster)
	if Kit.Scale < 0.66 then
		daily.Visible = false
	end

	-- UNTEN: Was kann ich jetzt machen?
	ui.hint = Kit.panel({ AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -px(84)), Size = Kit.size(480, 38), BackgroundTransparency = 0.3, Parent = root }, C.Snow)
	ui.hintText = Kit.text({ Position = UDim2.fromOffset(px(10), px(4)), Size = UDim2.new(1, -px(20), 1, -px(8)), MaxText = 19, Parent = ui.hint })
	ui.actions = new("Frame", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -px(12)), Size = UDim2.new(0, 0, 0, px(62)), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 1, Parent = root }, { Kit.list(Enum.FillDirection.Horizontal, 10, Enum.HorizontalAlignment.Center) })
	ui.actionKey = ""

	-- Kampf (nur auf Planeten), neben dem Sprung-Knopf von Roblox
	local vp = camera.ViewportSize
	local padRight, padBottom = 16, 16
	if isTouch then
		if math.min(vp.X, vp.Y) > 500 then
			padRight, padBottom = 190, 24
		else
			padRight, padBottom = 108, 12
		end
	end
	local pad = new("Frame", { AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -padRight, 1, -padBottom), Size = Kit.size(220, 170), BackgroundTransparency = 1, Visible = false, Parent = root })
	ui.pad = pad
	-- Hinweiszeile weicht dem Kampf-Pad aus, falls sie sich sonst überlappen würden
	local hintHalf = px(480) / 2
	local padLeft = vp.X - padRight - px(220)
	ui.hintNormal = ui.hint.Position
	ui.hintCombat = if vp.X / 2 + hintHalf > padLeft - px(8) then UDim2.new(0.5, 0, 1, -(padBottom + px(170) + px(8))) else ui.hint.Position
	local attackButton = Kit.button({ AnchorPoint = Vector2.new(1, 1), Position = UDim2.fromScale(1, 1), Size = Kit.size(104, 104), Text = "", Parent = pad }, Color3.fromRGB(220, 60, 60))
	attackButton:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(0.5, 0)
	Kit.text({ Text = "⚔️", Size = UDim2.fromScale(1, 0.7), TextStrokeTransparency = 1, MaxText = 46, Parent = attackButton })
	ui.combo = Kit.text({ Text = "", Position = UDim2.fromScale(0, 0.66), Size = UDim2.fromScale(1, 0.3), MaxText = 14, Parent = attackButton })
	local holding = false
	attackButton.MouseButton1Down:Connect(function()
		holding = true
		task.spawn(function()
			while holding and attackButton.Parent do
				attack()
				task.wait(0.15)
			end
		end)
	end)
	attackButton.MouseButton1Up:Connect(function()
		holding = false
	end)
	attackButton.MouseLeave:Connect(function()
		holding = false
	end)
	local abilityButton = Kit.button({ AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -px(112), 1, -px(36)), Size = Kit.size(76, 76), Parent = pad }, Color3.fromRGB(120, 80, 230), useAbility)
	abilityButton:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(0.5, 0)
	Kit.text({ Text = "⚡", Size = UDim2.fromScale(1, 0.6), TextStrokeTransparency = 1, MaxText = 32, Parent = abilityButton })
	ui.abilityName = Kit.text({ Position = UDim2.fromScale(0, 0.55), Size = UDim2.fromScale(1, 0.4), MaxText = 11, Parent = abilityButton })
	ui.abilityShade = new("Frame", { Size = UDim2.fromScale(1, 0), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.35, ZIndex = 5, Parent = abilityButton }, { Kit.round() })
	ui.abilityTime = Kit.text({ Size = UDim2.fromScale(1, 1), ZIndex = 6, MaxText = 26, Text = "", Parent = abilityButton })
	local dodgeButton = Kit.button({ AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -px(16), 1, -px(114)), Size = Kit.size(60, 60), Parent = pad }, Color3.fromRGB(60, 160, 200), dodge)
	dodgeButton:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(0.5, 0)
	Kit.text({ Text = "💨", Size = UDim2.fromScale(1, 1), TextStrokeTransparency = 1, MaxText = 28, Parent = dodgeButton })

	-- Meldungen oben Mitte, Fenster, Overlays
	ui.toasts = new("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, px(62)), Size = Kit.size(480, 130), BackgroundTransparency = 1, ZIndex = 40, Parent = root }, { Kit.list(Enum.FillDirection.Vertical, 4, Enum.HorizontalAlignment.Center) })
	ui.windows = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 30, Parent = root })
	ui.overlay = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 50, Parent = root })

	windows = {}
	makeWindow("Upgrades", "⬆️ Upgrades & Waffen", Color3.fromRGB(45, 170, 85), { "⬆️ Upgrades", "⚔️ Waffen" }, renderUpgrades)
	makeWindow("Shop", "⭐ Shop", Color3.fromRGB(235, 160, 30), { "🎁 Angebote", "⭐ Pässe", "🎨 Skins" }, renderShop)
	makeWindow("Eggs", "🥚 Eier", Color3.fromRGB(200, 90, 160), nil, renderEggs)
	makeWindow("Collection", "👻 Bestiarium", Color3.fromRGB(140, 75, 225), nil, renderCollection)
	makeWindow("Planets", "🌍 Planeten", Color3.fromRGB(45, 130, 230), nil, renderPlanets)
	makeWindow("Quests", "📜 Quests", Color3.fromRGB(230, 90, 60), nil, renderQuests)
	currentWindow = nil
	refresh()
end

----------------------------------------------------------------------
-- Kontext: Wo bin ich, was kann ich jetzt tun?
----------------------------------------------------------------------
local function context(): string
	if not state then
		return "earth"
	end
	if state.planet and state.planet > 0 then
		return "planet"
	end
	local root = getRoot()
	if root then
		if (root.Position - Config.RampPosition).Magnitude < 38 then
			return "ramp"
		end
		if state.base and (root.Position - state.base).Magnitude < 62 then
			return "base"
		end
	end
	return "earth"
end

local function actionButton(order: number, text: string, color: Color3, width: number, onClick: () -> ()): TextButton
	return Kit.button({ Size = Kit.size(width, 62), Text = text, LayoutOrder = order, MaxText = 24, Parent = ui.actions }, color, onClick)
end

local function buildActions(ctxName: string)
	for _, c in ui.actions:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
	local function tp(target: any)
		return function()
			R.Teleport:FireServer(target)
		end
	end
	if ctxName == "planet" then
		actionButton(1, "🏠 Basis", Color3.fromRGB(230, 140, 30), 150, tp("base"))
	elseif ctxName == "ramp" then
		local b = actionButton(1, "🚀 STARTEN!", Color3.fromRGB(230, 60, 60), 220, function()
			R.Launch:FireServer()
		end)
		ui.launchButton = b
		-- pulsierender Leuchtrand (die UIScale des Knopfs gehört der Hover-Animation)
		local stroke = b:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Color = C.Gold
			TweenService:Create(stroke, TweenInfo.new(0.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Thickness = px(6), Transparency = 0 }):Play()
		end
		actionButton(2, "❄️ Schneefeld", Color3.fromRGB(60, 150, 220), 150, tp("snowfield"))
	elseif ctxName == "base" then
		ui.vaultButton = actionButton(1, "💰 Einsammeln", Color3.fromRGB(220, 170, 30), 190, function()
			R.CollectVault:FireServer()
		end)
		actionButton(2, "❄️ Schneefeld", Color3.fromRGB(60, 150, 220), 150, tp("snowfield"))
		actionButton(3, "🚀 Rampe", Color3.fromRGB(230, 80, 60), 130, tp("ramp"))
	else
		actionButton(1, "❄️ Schneefeld", Color3.fromRGB(60, 150, 220), 150, tp("snowfield"))
		actionButton(2, "🚀 Rampe", Color3.fromRGB(230, 80, 60), 130, tp("ramp"))
		actionButton(3, "🏠 Basis", Color3.fromRGB(230, 140, 30), 130, tp("base"))
	end
end

local function nextPlanetInfo(): (number?, number?)
	local reach, nextIndex = nil, nil
	for i, def in Config.Planets do
		if state.power >= def.required then
			reach = i
		elseif not nextIndex then
			nextIndex = i
		end
	end
	return reach, nextIndex
end

local function contextHint(ctxName: string): string
	if state.tutorial then
		return "💡 " .. state.tutorial.hint
	end
	local reach, nextIndex = nextPlanetInfo()
	local boosterMult = 1 + 0.2 * (state.upgrades.booster or 0)
	if ctxName == "planet" then
		local planet = Config.Planets[state.planet]
		return "⚔️ Besiege Monster auf dem " .. planet.name .. ", fange ihre Seelen und öffne Truhen! Rote Kreise = ausweichen 💨"
	end
	if ctxName == "base" and state.vault >= 1 then
		return "💰 Dein Tresor enthält " .. fmt(state.vault) .. " Münzen! Tippe auf Einsammeln."
	end
	if (state.eggs and next(state.eggs)) then
		local n = 0
		for _, c in state.eggs do
			n += c
		end
		if n > 0 and ctxName == "base" then
			return "🥚 Du hast " .. n .. " ungeöffnete Eier – öffne sie unter „Eier“!"
		end
	end
	if ctxName == "ramp" then
		if reach then
			return "🚀 Bereit für " .. Config.Planets[reach].name .. "! Tippe auf STARTEN."
		end
		return "❄️ Zu wenig Startkraft – sammle erst Schnee im Schneefeld."
	end
	if nextIndex and state.maxPlanet < nextIndex then
		local def = Config.Planets[nextIndex]
		local snowNeeded = math.ceil(def.required / boosterMult) - state.snow
		if snowNeeded > 0 then
			return string.format("❄️ Noch %s Schnee bis zum %s!", fmt(snowNeeded), def.name)
		end
	end
	if reach and state.snow > 0 then
		return "🚀 Genug Schnee für " .. Config.Planets[reach].name .. "! Ab zur Rampe."
	end
	-- günstigstes Upgrade als nächstes Ziel
	local bestDef, bestCost = nil, math.huge
	for _, def in Config.Upgrades do
		local lvl = state.upgrades[def.id] or 0
		if lvl < def.max then
			local cost = Config.UpgradeCost(def, lvl)
			if cost < bestCost then
				bestDef, bestCost = def, cost
			end
		end
	end
	if bestDef then
		if state.coins >= bestCost then
			return "⬆️ Du kannst dir " .. bestDef.name .. " leisten! Öffne „Upgrades“."
		end
		return string.format("💰 Noch %s Münzen bis zum Upgrade %s!", fmt(bestCost - state.coins), bestDef.name)
	end
	return "❄️ Sammle Schnee, fliege zu den Planeten und fange Monster!"
end

----------------------------------------------------------------------
-- Tutorial-Pfeil
----------------------------------------------------------------------
local guide = { part = nil :: Part?, beam = nil :: Beam?, a0 = nil :: Attachment?, marker = nil :: TextLabel? }
local function updateGuide(target: Vector3?)
	local root = getRoot()
	if not target or not root then
		if guide.part then
			guide.part:Destroy()
			guide.part = nil
		end
		if guide.a0 then
			guide.a0:Destroy()
			guide.a0 = nil
		end
		return
	end
	if not guide.part then
		local p = new("Part", { Name = "GuideTarget", Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, Transparency = 1, Size = Vector3.new(1, 1, 1), Parent = workspace })
		local a1 = new("Attachment", { Parent = p })
		local bb = new("BillboardGui", { Size = UDim2.fromOffset(px(160), px(70)), AlwaysOnTop = true, LightInfluence = 0, StudsOffset = Vector3.new(0, 6, 0), Parent = p })
		guide.marker = Kit.text({ Size = UDim2.fromScale(1, 1), TextColor3 = C.Gold, TextStrokeTransparency = 0, MaxText = 26, Parent = bb })
		guide.part = p
		guide.beam = new("Beam", {
			Attachment1 = a1,
			Color = ColorSequence.new(C.Gold, Color3.fromRGB(255, 120, 60)),
			Texture = "rbxasset://textures/particles/sparkles_main.dds",
			TextureMode = Enum.TextureMode.Wrap,
			TextureLength = 3,
			TextureSpeed = 2,
			LightEmission = 1,
			Width0 = 1.4,
			Width1 = 1.4,
			FaceCamera = true,
			Transparency = NumberSequence.new(0.1, 0.4),
			Parent = p,
		})
	end
	if not guide.a0 or guide.a0.Parent ~= root then
		if guide.a0 then
			guide.a0:Destroy()
		end
		guide.a0 = new("Attachment", { Name = "GuideFrom", Position = Vector3.new(0, -1.5, 0), Parent = root })
		guide.beam.Attachment0 = guide.a0
	end
	local p = guide.part :: Part
	p.Position = target
	local dist = (root.Position - target).Magnitude
	guide.marker.Text = string.format("⬇️ ZIEL\n%dm", math.floor(dist))
	-- weit weg auf einem anderen Planeten/der Erde: keinen Strahl quer durchs All ziehen
	guide.beam.Enabled = dist < 700
end

----------------------------------------------------------------------
-- Status anzeigen
----------------------------------------------------------------------
local lastCoins = -1
refresh = function()
	if not state or not ui.coins then
		return
	end
	-- oben
	ui.coins.Text = "💰 " .. fmt(state.coins)
	ui.income.Text = "+" .. fmt(state.income) .. "/s · Tresor " .. fmt(state.vault)
	if lastCoins >= 0 and state.coins > lastCoins then
		Kit.pop(ui.coinFrame)
	end
	lastCoins = state.coins
	ui.snow.Text = "❄️ " .. fmt(state.snow)
	ui.snowSub.Text = "+" .. fmt(Config.SnowPerFlake(state.upgrades.growth or 0)) .. " pro Flocke"
	local reach, nextIndex = nextPlanetInfo()
	ui.power.Text = "🚀 " .. fmt(state.power)
	ui.powerSub.Text = if reach then "→ " .. Config.Planets[reach].name else "Startkraft"
	ui.level.Text = "⭐ Level " .. state.level
	Kit.setBar(ui.xpFill, state.xp / math.max(1, state.xpNeed))
	if state.planet > 0 then
		local def = Config.Planets[state.planet]
		ui.location.Text = "🪐 " .. def.name
		ui.location.TextColor3 = def.accentColor
		ui.locationSub.Text = "Planet " .. state.planet .. " von " .. #Config.Planets
	else
		ui.location.Text = "🌍 Erde"
		ui.location.TextColor3 = C.Text
		ui.locationSub.Text = "Planeten: " .. state.maxPlanet .. "/" .. #Config.Planets
	end

	-- Badges
	local eggCount = 0
	for _, n in state.eggs do
		eggCount += n
	end
	ui.eggBadge.Text = tostring(eggCount)
	ui.eggBadge.Parent.Visible = eggCount > 0
	local openQuests = 0
	for _, q in state.daily do
		if not q.done then
			openQuests += 1
		end
	end
	ui.questBadge.Text = tostring(openQuests)
	ui.questBadge.Parent.Visible = openQuests > 0

	-- rechts: Event
	if state.event then
		ui.eventFrame.Visible = true
		ui.eventText.Text = state.event.icon .. " " .. state.event.name .. " · noch " .. Kit.formatTime(state.event.endsIn)
	else
		ui.eventFrame.Visible = false
	end
	-- rechts: Ziel
	if state.tutorial then
		ui.goalTitle.Text = string.format("🎓 TUTORIAL %d/%d", state.tutorial.step, state.tutorial.total)
		ui.goalText.Text = state.tutorial.text
		Kit.setBar(ui.goalFill, (state.tutorial.step - 1) / state.tutorial.total)
		ui.goalBar.Text = math.floor((state.tutorial.step - 1) / state.tutorial.total * 100) .. "%"
		ui.skip.Visible = true
	elseif state.mission then
		ui.goalTitle.Text = string.format("🧭 MISSION %d/%d", state.mission.index, state.mission.total)
		ui.goalText.Text = Quests.Missions[state.mission.index].text
		Kit.setBar(ui.goalFill, state.mission.progress / state.mission.amount)
		ui.goalBar.Text = fmt(state.mission.progress) .. " / " .. fmt(state.mission.amount)
		ui.skip.Visible = false
	else
		ui.goalTitle.Text = "🏆 ALLE MISSIONEN GESCHAFFT"
		ui.goalText.Text = "Jage Secret-Monster und erfülle Wochen-Challenges!"
		Kit.setBar(ui.goalFill, 1)
		ui.goalBar.Text = "100%"
		ui.skip.Visible = false
	end
	-- rechts: Nächste Freischaltung
	if nextIndex then
		local def = Config.Planets[nextIndex]
		ui.nextText.Text = "🔓 Nächster Planet: " .. def.name
		ui.nextText.TextColor3 = def.accentColor
		Kit.setBar(ui.nextFill, state.power / def.required)
		ui.nextBar.Text = fmt(state.power) .. " / " .. fmt(def.required) .. " Kraft"
	else
		ui.nextText.Text = "🚀 Alle Planeten in Reichweite!"
		ui.nextText.TextColor3 = C.Gold
		Kit.setBar(ui.nextFill, 1)
		ui.nextBar.Text = fmt(state.power) .. " Kraft"
	end
	-- rechts: Tagesaufgaben
	for i, label in ui.dailyRows do
		local q = state.daily[i]
		if q then
			label.Text = (if q.done then "✅ " else "▫️ ") .. q.text .. (if q.done then "" else string.format("  %s/%s", fmt(q.progress), fmt(q.amount)))
			label.TextColor3 = if q.done then C.Level else C.Text
		else
			label.Text = ""
		end
	end
	-- rechts: Boosts
	local boostParts = {}
	for kind, seconds in state.boosts do
		local b = Shop.Boosts[kind]
		if b then
			table.insert(boostParts, b.icon .. " " .. b.name .. " " .. Kit.formatTime(seconds))
		end
	end
	ui.boosts.Visible = #boostParts > 0
	ui.boostText.Text = table.concat(boostParts, "  ")

	-- unten
	local ctxName = context()
	local key = ctxName
	if key ~= ui.actionKey then
		ui.actionKey = key
		buildActions(ctxName)
	end
	if ctxName == "base" and ui.vaultButton and ui.vaultButton.Parent then
		ui.vaultButton.Text = "💰 " .. fmt(state.vault)
	end
	if ctxName == "ramp" and ui.launchButton and ui.launchButton.Parent then
		ui.launchButton.Text = if reach then "🚀 STARTEN!" else "❄️ Mehr Schnee nötig"
		ui.launchButton.BackgroundColor3 = if reach then Color3.fromRGB(230, 60, 60) else Color3.fromRGB(90, 90, 110)
	end
	ui.hintText.Text = contextHint(ctxName)
	ui.pad.Visible = ctxName == "planet"
	ui.hint.Position = if ui.pad.Visible then ui.hintCombat else ui.hintNormal
	local weapon = Weapons.ById[state.equippedWeapon] or Weapons.ById[Weapons.Default]
	ui.abilityName.Text = weapon.special.name

	-- offene Fenster aktualisieren
	if currentWindow then
		for _, fn in windows[currentWindow].updaters do
			fn()
		end
	end
end

----------------------------------------------------------------------
-- Ereignisse vom Server
----------------------------------------------------------------------
local lastPlanet = -1
R.State.OnClientEvent:Connect(function(newState)
	state = newState
	if lastPlanet ~= -1 and state.planet ~= lastPlanet and state.planet > 0 then
		local def = Config.Planets[state.planet]
		banner("🪐 " .. string.upper(def.name), def.accentColor, 1.8)
	end
	lastPlanet = state.planet
	refresh()
end)

R.Notify.OnClientEvent:Connect(function(text: string, color: Color3?)
	toast(text, color)
end)

R.Popup.OnClientEvent:Connect(function(position: Vector3, text: string, color: Color3, big: boolean?)
	worldPopup(position, text, color, big)
end)

R.Sound.OnClientEvent:Connect(function(name: string)
	playSound(name)
end)

R.FX.OnClientEvent:Connect(function(fx: any)
	if fx.kind == "upgrade" then
		local root = getRoot()
		if root then
			Effects.Ring(root.Position - Vector3.new(0, 2.5, 0), 8, C.Level, 0.5)
			Effects.Burst("magic", root.Position, 25, C.Level)
		end
		return
	end
	Effects.Play(fx, worldPopup)
	if fx.kind == "shock" or fx.kind == "quake" or fx.kind == "bossSpawn" then
		shake(0.35, 0.8)
	end
end)

R.Hit.OnClientEvent:Connect(function(_amount: number, knock: Vector3?)
	if ui.overlay then
		flash(Color3.fromRGB(255, 0, 0), 0.35)
	end
	shake(0.2, 0.45)
	playSound("hit")
	if knock and knock.Magnitude > 1 then
		push(knock, 0.15)
	end
end)

R.Capture.OnClientEvent:Connect(function(monsterId: string, isNew: boolean)
	monsterCard(monsterId, "🎉 GEFANGEN!", isNew)
end)

R.Hatch.OnClientEvent:Connect(function(eggId: string, monsterId: string, isNew: boolean)
	hatchAnimation(eggId, monsterId, isNew)
end)

R.Reward.OnClientEvent:Connect(function(info: any)
	if info.kind == "grant" then
		rewardCard(info.title, info.lines)
	elseif info.kind == "weapon" then
		local def = Weapons.ById[info.id]
		if def then
			banner(def.icon .. " " .. string.upper(def.name), def.color, 2.4)
			flash(def.color, 0.4)
			if def.source == "drop" then
				confetti({ def.color, C.Gold, Color3.new(1, 1, 1) })
			end
		end
	end
end)

R.Banner.OnClientEvent:Connect(function(text: string, color: Color3)
	banner(text, color)
end)

R.LevelUp.OnClientEvent:Connect(function(level: number, coins: number)
	banner("⭐ LEVEL " .. level .. "!", C.Level, 2)
	toast("Level-Belohnung: +" .. fmt(coins) .. " Münzen", C.Coin)
	playSound("levelup")
	local root = getRoot()
	if root then
		Effects.Ring(root.Position - Vector3.new(0, 2.5, 0), 14, C.Level, 0.7)
		Effects.Burst("magic", root.Position, 50, C.Gold)
	end
end)

R.Discover.OnClientEvent:Connect(function(index: number)
	local def = Config.Planets[index]
	flash(def.accentColor, 0.8)
	banner("🔭 NEUER PLANET ENTDECKT!", C.Text, 2.2)
	task.delay(0.9, function()
		banner("🪐 " .. string.upper(def.name), def.accentColor, 2.6)
	end)
	confetti({ def.accentColor, Color3.new(1, 1, 1) })
	playSound("levelup")
end)

R.Combo.OnClientEvent:Connect(function(index: number, length: number, finisher: boolean)
	if not ui.combo then
		return
	end
	if finisher then
		ui.combo.Text = "FINISHER!"
		ui.combo.TextColor3 = C.Gold
	else
		ui.combo.Text = string.rep("●", index) .. string.rep("○", length - index)
		ui.combo.TextColor3 = C.Text
	end
end)

R.AbilityState.OnClientEvent:Connect(function(cooldown: number)
	abilityCooldown = cooldown
	abilityReadyAt = os.clock() + cooldown
end)

R.Login.OnClientEvent:Connect(function(streak: number, _index: number)
	banner("📆 TAG " .. streak .. " IN FOLGE!", C.Gold, 2)
end)

R.Offer.OnClientEvent:Connect(function(_key: string)
	task.delay(1, function()
		openWindow("Shop", "🎁 Angebote")
	end)
end)

R.LaunchFX.OnClientEvent:Connect(function(planetName: string, duration: number)
	flash(Color3.new(1, 1, 1), 1)
	banner("🚀 ZIEL: " .. string.upper(planetName) .. "!", C.Gold, duration - 0.5)
	shake(duration, 0.6)
	closeWindows()
	TweenService:Create(camera, TweenInfo.new(0.8, Enum.EasingStyle.Quad), { FieldOfView = 100 }):Play()
	task.delay(duration, function()
		TweenService:Create(camera, TweenInfo.new(0.8, Enum.EasingStyle.Quad), { FieldOfView = 70 }):Play()
		flash(Color3.new(1, 1, 1), 0.7)
	end)
end)

----------------------------------------------------------------------
-- Umgebung: Licht je Ort, Schneefall, Musik, Kamera
----------------------------------------------------------------------
local currentEnv = ""
local colorCorrection = Lighting:FindFirstChildOfClass("ColorCorrectionEffect")
local function setEnvironment(planetIndex: number)
	local key = tostring(planetIndex)
	if key == currentEnv then
		return
	end
	currentEnv = key
	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
	if planetIndex > 0 then
		local def = Config.Planets[planetIndex]
		TweenService:Create(Lighting, TweenInfo.new(1.5), { ClockTime = 0, Brightness = 2.6, Ambient = def.ambient, OutdoorAmbient = def.ambient:Lerp(Color3.new(1, 1, 1), 0.15) }):Play()
		if atmosphere then
			TweenService:Create(atmosphere, TweenInfo.new(1.5), { Density = 0.05, Color = def.fog, Haze = 0 }):Play()
		end
		if colorCorrection then
			TweenService:Create(colorCorrection, TweenInfo.new(1.5), { TintColor = Color3.new(1, 1, 1):Lerp(def.fog, 0.12) }):Play()
		end
	else
		TweenService:Create(Lighting, TweenInfo.new(1.5), { ClockTime = 14, Brightness = 2.2, Ambient = Color3.fromRGB(110, 120, 140), OutdoorAmbient = Color3.fromRGB(150, 160, 180) }):Play()
		if atmosphere then
			TweenService:Create(atmosphere, TweenInfo.new(1.5), { Density = 0.18, Color = Color3.fromRGB(205, 225, 255), Haze = 1.2 }):Play()
		end
		if colorCorrection then
			TweenService:Create(colorCorrection, TweenInfo.new(1.5), { TintColor = Color3.new(1, 1, 1) }):Play()
		end
	end
	-- Musik (nur wenn eine Audio-ID in Config eingetragen ist)
	local musicId = if planetIndex > 0 then Config.Planets[planetIndex].music else Config.EarthMusic
	local music = SoundService:FindFirstChild("Music") :: Sound?
	if musicId and musicId ~= 0 then
		if not music then
			music = new("Sound", { Name = "Music", Looped = true, Volume = 0.35, Parent = SoundService })
		end
		local m = music :: Sound
		m.SoundId = "rbxassetid://" .. musicId
		m:Play()
	elseif music then
		music:Stop()
	end
end

local snowAnchor = new("Part", {
	Name = "SnowfallAnchor",
	Anchored = true,
	CanCollide = false,
	CanQuery = false,
	CanTouch = false,
	Transparency = 1,
	Size = Vector3.new(160, 1, 160),
	Parent = workspace,
})
local snowfall = new("ParticleEmitter", {
	Texture = "rbxasset://textures/particles/sparkles_main.dds",
	Color = ColorSequence.new(Color3.new(1, 1, 1)),
	LightEmission = 0.4,
	Size = NumberSequence.new(0.35),
	Transparency = NumberSequence.new(0.1),
	Rate = if isTouch then 120 else 220,
	Lifetime = NumberRange.new(6, 9),
	Speed = NumberRange.new(6, 10),
	SpreadAngle = Vector2.new(15, 15),
	EmissionDirection = Enum.NormalId.Bottom,
	Acceleration = Vector3.new(2, -1, 1),
	Rotation = NumberRange.new(0, 360),
	RotSpeed = NumberRange.new(-60, 60),
	Parent = snowAnchor,
})

local envAcc = 0
RunService.RenderStepped:Connect(function(dt)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = getRoot()

	snowAnchor.CFrame = CFrame.new(camera.CFrame.Position + Vector3.new(0, 40, 0))

	if humanoid then
		if os.clock() < shakeUntil then
			humanoid.CameraOffset = Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * shakeStrength
		elseif humanoid.CameraOffset ~= Vector3.zero then
			humanoid.CameraOffset = Vector3.zero
			shakeStrength = 0
		end
	end

	-- Abklingzeit der Spezialfähigkeit
	if ui.abilityShade then
		local left = abilityReadyAt - os.clock()
		if left > 0 then
			ui.abilityShade.Size = UDim2.fromScale(1, math.clamp(left / abilityCooldown, 0, 1))
			ui.abilityTime.Text = tostring(math.ceil(left))
		else
			ui.abilityShade.Size = UDim2.fromScale(1, 0)
			ui.abilityTime.Text = ""
		end
	end

	envAcc += dt
	if envAcc < 0.25 or not root or not humanoid then
		return
	end
	envAcc = 0
	local onPlanet = state ~= nil and state.planet > 0
	local inSpace = root.Position.Y > 500
	snowfall.Enabled = not inSpace
	setEnvironment(if onPlanet then state.planet elseif inSpace then -1 else 0)

	-- Kamera weiter weg, wenn der Schneeball groß ist (sonst verdeckt er die Sicht)
	local minZoom = 0.5
	if state and state.snow > 0 and root.Position.Y < 300 then
		minZoom = math.clamp(Config.BallDiameter(state.snow) * 2.4 + 8, 0.5, 70)
	end
	if player.CameraMinZoomDistance ~= minZoom then
		player.CameraMinZoomDistance = minZoom
	end

	-- Sprungkraft je Planet
	local jump = 50
	for _, def in Config.Planets do
		local offset = root.Position - def.position
		if Vector3.new(offset.X, 0, offset.Z).Magnitude < def.radius + 20 and offset.Y > -30 and offset.Y < 200 then
			jump = def.jumpPower
		end
	end
	humanoid.UseJumpPower = true
	if humanoid.JumpPower ~= jump then
		humanoid.JumpPower = jump
	end

	-- Waffe automatisch in die Hand auf Planeten, weg auf der Erde (Schneeball rollen)
	local tool = character:FindFirstChildOfClass("Tool")
	if onPlanet and not tool then
		local backpack = player:FindFirstChildOfClass("Backpack")
		local item = backpack and backpack:FindFirstChildOfClass("Tool")
		if item then
			humanoid:EquipTool(item)
		end
	elseif not onPlanet and tool and not inSpace then
		humanoid:UnequipTools()
	end

	-- Kontext (Rampe/Basis) kann sich durch Laufen ändern
	if state then
		local ctxName = context()
		if ctxName ~= ui.actionKey then
			refresh()
		end
		updateGuide(if state.tutorial then state.tutorial.target else nil)
	end
end)

-- Tastatur am PC
UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	local key = input.KeyCode
	if key == Enum.KeyCode.F then
		useAbility()
	elseif key == Enum.KeyCode.Q then
		dodge()
	elseif key == Enum.KeyCode.B then
		openWindow("Upgrades")
	elseif key == Enum.KeyCode.P then
		openWindow("Planets")
	elseif key == Enum.KeyCode.C then
		openWindow("Collection")
	elseif key == Enum.KeyCode.G then
		openWindow("Eggs")
	elseif key == Enum.KeyCode.J then
		openWindow("Quests")
	elseif key == Enum.KeyCode.H then
		R.Teleport:FireServer("base")
	elseif key == Enum.KeyCode.Escape then
		closeWindows()
	end
end)

----------------------------------------------------------------------
-- Start & Bildschirmgröße
----------------------------------------------------------------------
buildUI()
local rebuildToken = 0
camera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
	rebuildToken += 1
	local token = rebuildToken
	task.delay(0.4, function()
		if token == rebuildToken and math.abs(computeScale() - Kit.Scale) > 0.01 then
			local reopen = currentWindow
			buildUI()
			if reopen then
				openWindow(reopen)
			end
		end
	end)
end)
workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
	camera = workspace.CurrentCamera
end)
