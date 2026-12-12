-- Client: Oberfläche, Inszenierung und Game Feel im Stil „Cosmic Christmas Nightmare“.
--
-- Aufbau des Bildschirms (die Welt bleibt im Mittelpunkt):
--   oben links   Expeditions-Anzeige: Stufe · Münzen · Schnee · Schneeball · Startkraft, darunter der Weg zum nächsten Planeten
--   links        Navigation: Schatzkammer, Bestiarium, Sternenkarte, Expeditionsbuch, Arsenal, Galerie
--   oben rechts  aktueller Auftrag (Tutorial/Mission), Event-Hinweis, aktive Verstärker
--   unten        eine Hauptaktion passend zum Ort + ein Satz, was als Nächstes zu tun ist
--   rechts unten Kampf (nur auf Planeten)
-- Spiellogik läuft ausschließlich auf dem Server.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")
local SoundService = game:GetService("SoundService")
local MarketplaceService = game:GetService("MarketplaceService")
local UserInputService = game:GetService("UserInputService")
local StarterGui = game:GetService("StarterGui")
local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Util = require(Shared:WaitForChild("Util"))
local Weapons = require(Shared:WaitForChild("Weapons"))
local Shop = require(Shared:WaitForChild("Shop"))
local Quests = require(Shared:WaitForChild("Quests"))
local Theme = require(Shared:WaitForChild("Theme"))
local UIFolder = script.Parent:WaitForChild("UI")
local Kit = require(UIFolder:WaitForChild("Kit"))
local Effects = require(UIFolder:WaitForChild("Effects"))
local Preview = require(UIFolder:WaitForChild("Preview"))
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
local PAL = Theme.Palette
local SECTIONS = Theme.Sections
local M = Theme.Motion
local new, px = Kit.new, Kit.px

local isTouch = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled

pcall(function()
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
end)

----------------------------------------------------------------------
-- Klang
----------------------------------------------------------------------
local SOUNDS = {
	flake = { "rbxasset://sounds/electronicpingshort.wav", 1.25, 0.25 },
	golden = { "rbxasset://sounds/electronicpingshort.wav", 1.9, 0.6 },
	collect = { "rbxasset://sounds/electronicpingshort.wav", 0.8, 0.6 },
	capture = { "rbxasset://sounds/victory.wav", 1, 0.55 },
	chest = { "rbxasset://sounds/electronicpingshort.wav", 0.6, 0.6 },
	upgrade = { "rbxasset://sounds/button.wav", 0.9, 0.6 },
	launch = { "rbxasset://sounds/Rocket whoosh 01.wav", 0.8, 0.9 },
	boss = { "rbxasset://sounds/HalloweenGhost.wav", 0.8, 0.8 },
	hit = { "rbxasset://sounds/hit.wav", 1, 0.45 },
	quest = { "rbxasset://sounds/electronicpingshort.wav", 1.4, 0.6 },
	levelup = { "rbxasset://sounds/victory.wav", 1.2, 0.6 },
	click = { "rbxasset://sounds/clickfast.wav", 1.1, 0.35 },
	open = { "rbxasset://sounds/swoosh.wav", 1.4, 0.25 },
	dodge = { "rbxasset://sounds/swordlunge.wav", 1.3, 0.5 },
	ability = { "rbxasset://sounds/swordlunge.wav", 0.8, 0.8 },
	hatch = { "rbxasset://sounds/electronicpingshort.wav", 0.5, 0.8 },
	tier = { "rbxasset://sounds/electronicpingshort.wav", 0.7, 0.7 },
	reveal = { "rbxasset://sounds/victory.wav", 0.85, 0.7 },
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
-- Server-Texte enthalten teils Emoji; die Designsprache verzichtet darauf.
local function clean(text: string): string
	local out = {}
	for _, code in utf8.codes(text) do
		local keep = code < 0x2190 or (code >= 0x2013 and code <= 0x2026)
		if code == 0xFE0F or code == 0x200D or code == 0x20E3 then
			keep = false
		end
		if keep then
			table.insert(out, utf8.char(code))
		end
	end
	local s = table.concat(out)
	s = s:gsub("^%s+", ""):gsub("%s+$", ""):gsub("  +", " ")
	return s
end

local function rarityColor(rarity: string): Color3
	return Config.RarityColors[rarity] or PAL.Ice
end

local function rarityRank(rarity: string): number
	return Config.RarityOrder[rarity] or 1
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
	local ra, rb = rarityRank(da.rarity), rarityRank(db.rarity)
	if ra ~= rb then
		return ra < rb
	end
	return da.income < db.income
end)

local ROMAN = { "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X" }

local function rewardText(reward: any): string
	local parts = {}
	if reward.coins then
		table.insert(parts, fmt(reward.coins) .. " Münzen")
	end
	if reward.planetEgg then
		table.insert(parts, reward.planetEgg .. "× Planeten-Ei")
	end
	if reward.eggs then
		for id, n in reward.eggs do
			local egg = Config.Eggs[id]
			table.insert(parts, n .. "× " .. (if egg then egg.name else "Ei"))
		end
	end
	if reward.boost then
		local b = Shop.Boosts[reward.boost.kind]
		table.insert(parts, (if b then b.name else reward.boost.kind) .. " " .. reward.boost.minutes .. " Min")
	end
	if reward.xp then
		table.insert(parts, reward.xp .. " EP")
	end
	return table.concat(parts, " · ")
end

-- Preise kommen live von Roblox, nie aus dem Code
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

-- Eier-Chancen exakt wie auf dem Server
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
			if rarityRank(def.rarity) >= Config.RarityOrder.Rare then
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

----------------------------------------------------------------------
-- Bildschirm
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
local closeWindows: () -> ()

local blur = Lighting:FindFirstChild("UIBlur") or new("BlurEffect", { Name = "UIBlur", Size = 0, Parent = Lighting })

----------------------------------------------------------------------
-- Overlays: Meldungen, Titel, Vignette, Kino-Balken
----------------------------------------------------------------------
local toastCounter = 0
local function toast(text: string, color: Color3?)
	if not ui.toasts then
		return
	end
	text = clean(text)
	if text == "" then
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
	local accent = color or PAL.Cyan
	local frame = new("Frame", { Size = UDim2.new(1, 0, 0, px(34)), LayoutOrder = toastCounter, BackgroundColor3 = PAL.Night, BackgroundTransparency = 0.15, BorderSizePixel = 0, ZIndex = 40, Parent = ui.toasts }, { Kit.corner(3) })
	new("Frame", { Size = UDim2.new(0, px(3), 1, 0), BackgroundColor3 = accent, BorderSizePixel = 0, ZIndex = 41, Parent = frame })
	local t = Kit.text({ Text = text, Position = UDim2.fromOffset(px(14), px(4)), Size = UDim2.new(1, -px(22), 1, -px(8)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = PAL.Ice, ZIndex = 41, MaxText = 15, Parent = frame })
	local scale = new("UIScale", { Scale = 0.94, Parent = frame })
	TweenService:Create(scale, M.Normal, { Scale = 1 }):Play()
	task.delay(4, function()
		if frame.Parent then
			TweenService:Create(frame, M.Normal, { BackgroundTransparency = 1 }):Play()
			TweenService:Create(t, M.Normal, { TextTransparency = 1 }):Play()
			Debris:AddItem(frame, 0.35)
		end
	end)
end

-- großer Titel mitten im Bild: Name in Fondamento, darunter Haarlinie und Untertitel
local function banner(text: string, color: Color3, sub: string?, seconds: number?)
	if not ui.overlay then
		return
	end
	local holder = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.27), Size = Kit.size(700, 110), BackgroundTransparency = 1, ZIndex = 60, Parent = ui.overlay })
	local title = Kit.display({ Text = clean(text), Size = UDim2.new(1, 0, 0, px(58)), TextColor3 = color, TextStrokeColor3 = PAL.Night, TextStrokeTransparency = 0.5, MaxText = 52, ZIndex = 61, Parent = holder })
	local line = Kit.divider(holder, color, { Position = UDim2.new(0.2, 0, 0, px(64)), Size = UDim2.new(0.6, 0, 0, px(8)), ZIndex = 61 })
	local subLabel = Kit.label({ Text = sub or "", Position = UDim2.fromOffset(0, px(76)), Size = UDim2.new(1, 0, 0, px(18)), TextColor3 = PAL.Ice, MaxText = 14, ZIndex = 61, Parent = holder })
	local scale = new("UIScale", { Scale = 0.9, Parent = holder })
	title.TextTransparency = 1
	subLabel.TextTransparency = 1
	TweenService:Create(scale, M.Slow, { Scale = 1 }):Play()
	TweenService:Create(title, M.Normal, { TextTransparency = 0 }):Play()
	TweenService:Create(subLabel, M.Slow, { TextTransparency = 0 }):Play()
	task.delay(seconds or 2.2, function()
		TweenService:Create(title, M.Normal, { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
		TweenService:Create(subLabel, M.Normal, { TextTransparency = 1 }):Play()
		for _, d in line:GetDescendants() do
			if d:IsA("Frame") then
				TweenService:Create(d, M.Normal, { BackgroundTransparency = 1 }):Play()
			end
		end
		Debris:AddItem(holder, 0.35)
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

-- Vignette: farbige Ränder (Gold = Belohnung, Rot = Treffer)
local function vignette(color: Color3, strength: number, duration: number?)
	if not ui.overlay then
		return
	end
	local d = duration or 0.6
	local holder = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 54, Parent = ui.overlay })
	for _, side in { { 0, 0.5, 0.18, 1, 0 }, { 1, 0.5, 0.18, 1, 180 }, { 0.5, 0, 1, 0.22, 90 }, { 0.5, 1, 1, 0.22, 270 } } do
		local f = new("Frame", {
			AnchorPoint = Vector2.new(side[1], side[2]),
			Position = UDim2.fromScale(side[1], side[2]),
			Size = UDim2.fromScale(side[3], side[4]),
			BackgroundColor3 = color,
			BackgroundTransparency = 1 - strength,
			BorderSizePixel = 0,
			ZIndex = 54,
			Parent = holder,
		}, { new("UIGradient", { Rotation = side[5], Transparency = NumberSequence.new(0, 1) }) })
		TweenService:Create(f, TweenInfo.new(d, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { BackgroundTransparency = 1 }):Play()
	end
	Debris:AddItem(holder, d + 0.05)
end

-- Kino-Balken für Start, Ankunft und große Momente
local function letterbox(show: boolean)
	if not ui.bars then
		return
	end
	for i, bar in ui.bars do
		local y = if i == 1 then (if show then 0 else -0.12) else (if show then 1 else 1.12)
		TweenService:Create(bar, M.Slow, { Position = UDim2.fromScale(0, y) }):Play()
	end
end

-- Funkelnde Rauten, die aus der Bildmitte sprühen (statt Konfetti)
local function sparkleBurst(colors: { Color3 }, count: number?)
	if not ui.overlay then
		return
	end
	for i = 1, count or 28 do
		local c = colors[(i % #colors) + 1]
		local a = math.random() * math.pi * 2
		local dist = 0.18 + math.random() * 0.32
		local d = Kit.diamond(ui.overlay, math.random(5, 11), c, { Position = UDim2.fromScale(0.5, 0.42), ZIndex = 58 })
		local dur = 0.8 + math.random() * 0.6
		TweenService:Create(d, TweenInfo.new(dur, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), {
			Position = UDim2.fromScale(0.5 + math.cos(a) * dist * 0.6, 0.42 + math.sin(a) * dist),
			BackgroundTransparency = 1,
			Rotation = 45 + math.random(-90, 90),
		}):Play()
		Debris:AddItem(d, dur + 0.05)
	end
end

-- Lichtstrahlen hinter einer Enthüllung (langsam drehend)
local function rays(parent: Instance, color: Color3, z: number): Frame
	local holder = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = Kit.size(900, 900), BackgroundTransparency = 1, ZIndex = z, Parent = parent })
	for i = 0, 11 do
		new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.new(0, px(46), 1, 0),
			Rotation = i * 15,
			BackgroundColor3 = color,
			BorderSizePixel = 0,
			ZIndex = z,
			Parent = holder,
		}, { new("UIGradient", { Rotation = 90, Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.5, 0.72), NumberSequenceKeypoint.new(1, 1) }) }) })
	end
	TweenService:Create(holder, TweenInfo.new(24, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1), { Rotation = 360 }):Play()
	return holder
end

-- Enthüllung einer Kreatur (Fang, Ei): der besondere Sammelmoment
local revealing = false
local function revealCreature(monsterId: string, headline: string, isNew: boolean)
	if not ui.overlay then
		return
	end
	local def = Config.Enemies[monsterId]
	local color = rarityColor(def.rarity)
	local rank = rarityRank(def.rarity)
	local grand = rank >= Config.RarityOrder.Legendary
	revealing = true
	local layer = new("TextButton", { Text = "", AutoButtonColor = false, Size = UDim2.fromScale(1, 1), BackgroundColor3 = PAL.Void, BackgroundTransparency = 1, ZIndex = 70, Parent = ui.overlay })
	TweenService:Create(layer, M.Normal, { BackgroundTransparency = if grand then 0.25 else 0.45 }):Play()
	if rank >= Config.RarityOrder.Rare then
		rays(layer, color, 70)
	end
	local card = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.48), Size = Kit.size(420, 420), BackgroundTransparency = 1, ZIndex = 71, Parent = layer })
	Kit.label({ Text = headline, Size = UDim2.new(1, 0, 0, px(18)), TextColor3 = PAL.Frost, MaxText = 14, ZIndex = 72, Parent = card })
	local vp = Kit.viewport({ Position = UDim2.fromOffset(px(60), px(24)), Size = Kit.size(300, 250), ZIndex = 72, Parent = card })
	Preview.monster(vp, monsterId, true)
	local name = Kit.display({ Text = def.name, Position = UDim2.fromOffset(0, px(276)), Size = UDim2.new(1, 0, 0, px(50)), TextColor3 = if grand then color else PAL.Ice, MaxText = 44, ZIndex = 72, Parent = card })
	local tagRow = new("Frame", { Position = UDim2.fromOffset(0, px(330)), Size = UDim2.new(1, 0, 0, px(18)), BackgroundTransparency = 1, ZIndex = 72, Parent = card })
	Kit.label({ Text = def.rarity .. (if def.boss then " · Wächter" else ""), Size = UDim2.fromScale(1, 1), TextColor3 = color, MaxText = 14, ZIndex = 72, Parent = tagRow })
	Kit.diamond(tagRow, 6, color, { Position = UDim2.new(0.5, -px(90), 0.5, 0), ZIndex = 72 })
	Kit.diamond(tagRow, 6, color, { Position = UDim2.new(0.5, px(90), 0.5, 0), ZIndex = 72 })
	Kit.text({ Text = "+" .. fmt(def.income) .. " Münzen pro Sekunde in deiner Galerie", Position = UDim2.fromOffset(0, px(356)), Size = UDim2.new(1, 0, 0, px(20)), TextColor3 = PAL.Gold, MaxText = 15, ZIndex = 72, Parent = card })
	if isNew then
		Kit.label({ Text = "Neu im Bestiarium", Position = UDim2.fromOffset(0, px(384)), Size = UDim2.new(1, 0, 0, px(16)), TextColor3 = PAL.Aurora, MaxText = 12, ZIndex = 72, Parent = card })
	end
	local scale = new("UIScale", { Scale = 0.86, Parent = card })
	TweenService:Create(scale, M.Slow, { Scale = 1 }):Play()
	name.TextTransparency = 1
	TweenService:Create(name, M.Slow, { TextTransparency = 0 }):Play()
	if grand then
		flash(color, 0.55)
		sparkleBurst({ color, PAL.Ice, PAL.GoldBright }, 40)
		playSound("reveal")
	elseif rank >= Config.RarityOrder.Rare then
		sparkleBurst({ color, PAL.Ice }, 20)
	end
	local closed = false
	local function close()
		if closed then
			return
		end
		closed = true
		revealing = false
		TweenService:Create(layer, M.Normal, { BackgroundTransparency = 1 }):Play()
		TweenService:Create(scale, M.Normal, { Scale = 0.9 }):Play()
		for _, d in card:GetDescendants() do
			if d:IsA("TextLabel") then
				TweenService:Create(d, M.Fast, { TextTransparency = 1 }):Play()
			elseif d:IsA("ViewportFrame") then
				TweenService:Create(d, M.Fast, { ImageTransparency = 1 }):Play()
			end
		end
		Debris:AddItem(layer, 0.3)
	end
	layer.Activated:Connect(close)
	task.delay(if grand then 4.2 else 2.8, close)
end

local function rewardCard(title: string, lines: { string })
	if not ui.overlay or #lines == 0 then
		return
	end
	local card = Kit.panel({
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, px(130)),
		Size = Kit.size(380, 64 + #lines * 22),
		BackgroundTransparency = 0.06,
		ZIndex = 65,
		Parent = ui.overlay,
	}, PAL.Gold)
	Kit.cornerMarks(card, PAL.Gold, 10)
	Kit.label({ Text = "Belohnung", Position = UDim2.fromOffset(0, px(10)), Size = UDim2.new(1, 0, 0, px(14)), TextColor3 = PAL.Gold, ZIndex = 66, Parent = card })
	Kit.display({ Text = clean(title), Position = UDim2.fromOffset(px(12), px(24)), Size = UDim2.new(1, -px(24), 0, px(28)), ZIndex = 66, MaxText = 24, Parent = card })
	for i, line in lines do
		Kit.text({ Text = clean(line), Position = UDim2.fromOffset(px(12), px(56 + (i - 1) * 22)), Size = UDim2.new(1, -px(24), 0, px(20)), TextColor3 = PAL.Ice, ZIndex = 66, MaxText = 14, Parent = card })
	end
	local scale = new("UIScale", { Scale = 0.9, Parent = card })
	TweenService:Create(scale, M.Normal, { Scale = 1 }):Play()
	task.delay(3.4, function()
		TweenService:Create(scale, M.Normal, { Scale = 0.85 }):Play()
		TweenService:Create(card, M.Normal, { BackgroundTransparency = 1 }):Play()
		Debris:AddItem(card, 0.3)
	end)
end

-- Ei ausbrüten: das Ei zittert, bricht in einem Lichtblitz auf, die Kreatur erscheint
local function hatchAnimation(eggId: string, monsterId: string, isNew: boolean)
	if not ui.overlay then
		return
	end
	local egg = Config.Eggs[eggId]
	local layer = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = PAL.Void, BackgroundTransparency = 0.45, ZIndex = 68, BorderSizePixel = 0, Parent = ui.overlay })
	local vp = Kit.viewport({ AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.46), Size = Kit.size(280, 280), ZIndex = 69, Parent = layer })
	Preview.egg(vp, eggId)
	Kit.display({ Text = egg.name, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0.46, px(150)), Size = Kit.size(400, 36), ZIndex = 69, Parent = layer })
	playSound("hatch")
	for i = 1, 10 do
		task.delay(i * 0.11, function()
			vp.Rotation = (if i % 2 == 0 then 1 else -1) * (2 + i * 0.8)
		end)
	end
	task.delay(1.2, function()
		layer:Destroy()
		flash(egg.color, 0.8)
		revealCreature(monsterId, egg.name, isNew)
	end)
end

----------------------------------------------------------------------
-- Zahlen in der Welt (Schaden, Münzen, Schnee)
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
	local bb = new("BillboardGui", { Size = if big then UDim2.fromOffset(px(240), px(56)) else UDim2.fromOffset(px(160), px(36)), AlwaysOnTop = true, LightInfluence = 0, MaxDistance = 160, Parent = anchor })
	local t = Kit.value({ Text = clean(text), Size = UDim2.fromScale(1, 1), TextColor3 = color, TextStrokeColor3 = PAL.Night, TextStrokeTransparency = 0.25, MaxText = if big then 34 else 20, Parent = bb })
	local scale = new("UIScale", { Scale = if big then 0.5 else 0.75, Parent = t })
	TweenService:Create(scale, TweenInfo.new(0.22, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	TweenService:Create(bb, TweenInfo.new(1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { StudsOffset = Vector3.new(0, 4, 0) }):Play()
	TweenService:Create(t, TweenInfo.new(1, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
	Debris:AddItem(anchor, 1.1)
end

----------------------------------------------------------------------
-- Kamera
----------------------------------------------------------------------
local shakeUntil, shakeStrength = 0, 0
local function shake(seconds: number, strength: number)
	shakeUntil = math.max(shakeUntil, os.clock() + seconds)
	shakeStrength = math.max(shakeStrength, strength)
end

----------------------------------------------------------------------
-- Kampf: Ausweichen & Rückstoß (der Client besitzt die Physik seines Charakters)
----------------------------------------------------------------------
local function push(velocity: Vector3, duration: number)
	local root = getRoot()
	if not root then
		return
	end
	local att = new("Attachment", { Name = "PushAttachment", Parent = root })
	local lv = new("LinearVelocity", { Attachment0 = att, MaxForce = 1e6, VectorVelocity = velocity, RelativeTo = Enum.ActuatorRelativeTo.World, Parent = root })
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
-- Fenster („Codex“): jedes Fenster ist ein Bereich mit eigener Signaturfarbe und Ausstattung
----------------------------------------------------------------------
type Window = {
	key: string,
	frame: CanvasGroup,
	content: ScrollingFrame,
	tabs: { string }?,
	tab: string?,
	tabButtons: { [string]: { button: TextButton, line: Frame } },
	render: (Window) -> (),
	updaters: { () -> () },
	accent: Color3,
}
local windows: { [string]: Window } = {}
local currentWindow: string? = nil
local windowBusy = false

local function clearContent(w: Window)
	for _, c in w.content:GetChildren() do
		if not c:IsA("UIListLayout") and not c:IsA("UIPadding") then
			c:Destroy()
		end
	end
	table.clear(w.updaters)
end

local function selectTab(w: Window, tab: string)
	w.tab = tab
	for name, t in w.tabButtons do
		local active = name == tab
		t.button.TextColor3 = if active then PAL.Ice else PAL.Frost
		TweenService:Create(t.line, M.Fast, { Size = UDim2.new(if active then 1 else 0, 0, 0, px(2)) }):Play()
	end
end

-- Hintergrund-Ausstattung je Bereich
local function decorate(key: string, bg: Frame, accent: Color3)
	if key == "Planets" or key == "Collection" then
		-- Sternenstaub
		local rng = Random.new(#key * 31)
		for _ = 1, 46 do
			local s = rng:NextInteger(1, 3)
			new("Frame", { Position = UDim2.fromScale(rng:NextNumber(), rng:NextNumber()), Size = UDim2.fromOffset(s, s), BackgroundColor3 = if rng:NextNumber() < 0.2 then accent else PAL.Ice, BackgroundTransparency = rng:NextNumber(0.3, 0.8), BorderSizePixel = 0, ZIndex = bg.ZIndex, Parent = bg })
		end
	elseif key == "Weapons" then
		-- feine diagonale Klingenlinien
		for i = 0, 5 do
			new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.75 + i * 0.05, 0.5), Size = UDim2.new(0, 1, 1.6, 0), Rotation = 28, BackgroundColor3 = accent, BackgroundTransparency = 0.9, BorderSizePixel = 0, ZIndex = bg.ZIndex, Parent = bg })
		end
	elseif key == "Shop" then
		-- warmer Goldschimmer am oberen Rand
		new("Frame", { Size = UDim2.new(1, 0, 0, px(140)), BackgroundColor3 = accent, BackgroundTransparency = 0.88, BorderSizePixel = 0, ZIndex = bg.ZIndex, Parent = bg }, { new("UIGradient", { Rotation = 90, Transparency = NumberSequence.new(0.2, 1) }) })
	end
end

local function makeWindow(key: string, tabs: { string }?, render: (Window) -> ())
	local sec = SECTIONS[key]
	local accent = sec.accent
	local vp = camera.ViewportSize
	local width = math.min(px(800), vp.X * 0.94)
	local height = math.min(px(540), vp.Y * 0.88)
	local frame = new("CanvasGroup", {
		Name = key,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(width, height),
		BackgroundTransparency = 1,
		GroupTransparency = 1,
		Visible = false,
		ZIndex = 30,
		Parent = ui.windows,
	})
	local bg = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = PAL.Night, BackgroundTransparency = 0.04, BorderSizePixel = 0, ZIndex = 30, Parent = frame }, {
		Kit.corner(4),
		new("UIGradient", { Color = ColorSequence.new(sec.tint:Lerp(Color3.new(1, 1, 1), 0.08), PAL.Night), Rotation = 60 }),
	})
	Kit.stroke(accent, 1, 0.45).Parent = bg
	decorate(key, bg, accent)
	Kit.cornerMarks(bg, accent, 14)
	-- Kopf: kleine Kategorie, großer Name, Schließen
	Kit.label({ Text = sec.sub, Position = UDim2.fromOffset(px(26), px(18)), Size = Kit.size(240, 13), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = accent, ZIndex = 32, Parent = frame })
	Kit.display({ Text = sec.title, Position = UDim2.fromOffset(px(24), px(32)), Size = UDim2.new(0.6, 0, 0, px(40)), TextXAlignment = Enum.TextXAlignment.Left, MaxText = 36, ZIndex = 32, Parent = frame })
	local close = Kit.button({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -px(16), 0, px(16)), Size = Kit.size(38, 38), ZIndex = 33, Parent = frame }, PAL.Frost, function()
		closeWindows()
	end)
	Kit.glyph("close", PAL.Ice, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.5, 0.5), ZIndex = 34, Parent = close })

	local w: Window = { key = key, frame = frame, content = nil :: any, tabs = tabs, tab = tabs and tabs[1], tabButtons = {}, render = render, updaters = {}, accent = accent }
	local top = 82
	if tabs then
		local bar = new("Frame", { Position = UDim2.fromOffset(px(24), px(80)), Size = UDim2.new(1, -px(48), 0, px(28)), BackgroundTransparency = 1, ZIndex = 32, Parent = frame }, { Kit.list(Enum.FillDirection.Horizontal, 22) })
		for i, tabName in tabs do
			local b = new("TextButton", { Text = string.upper(tabName), Font = Kit.Font, TextScaled = true, BackgroundTransparency = 1, AutoButtonColor = false, Size = UDim2.new(0, px(30 + #tabName * 9), 1, 0), LayoutOrder = i, ZIndex = 33, Parent = bar })
			new("UITextSizeConstraint", { MaxTextSize = px(12), MinTextSize = 6, Parent = b })
			local line = new("Frame", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.fromScale(0.5, 1), Size = UDim2.new(0, 0, 0, px(2)), BackgroundColor3 = accent, BorderSizePixel = 0, ZIndex = 33, Parent = b })
			w.tabButtons[tabName] = { button = b, line = line }
			b.Activated:Connect(function()
				Kit.click()
				selectTab(w, tabName)
				clearContent(w)
				w.render(w)
				w.content.CanvasPosition = Vector2.zero
			end)
		end
		top = 114
	end
	Kit.divider(frame, accent, { Position = UDim2.fromOffset(px(24), px(top)), Size = UDim2.new(1, -px(48), 0, px(8)), ZIndex = 32 })
	w.content = new("ScrollingFrame", {
		Position = UDim2.fromOffset(px(24), px(top + 14)),
		Size = UDim2.new(1, -px(36), 1, -px(top + 26)),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = px(4),
		ScrollBarImageColor3 = accent,
		ScrollBarImageTransparency = 0.3,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ZIndex = 31,
		Parent = frame,
	}, { Kit.list(Enum.FillDirection.Vertical, 10), new("UIPadding", { PaddingRight = UDim.new(0, px(12)), PaddingBottom = UDim.new(0, px(10)) }) })
	if tabs then
		selectTab(w, tabs[1])
	end
	windows[key] = w
end

closeWindows = function()
	local name = currentWindow
	currentWindow = nil
	if ui.dim then
		TweenService:Create(ui.dim, M.Normal, { BackgroundTransparency = 1 }):Play()
		ui.dim.Active = false
		ui.dim.Visible = false
	end
	TweenService:Create(blur, M.Normal, { Size = 0 }):Play()
	if name and windows[name] then
		local f = windows[name].frame
		TweenService:Create(f, TweenInfo.new(0.16), { GroupTransparency = 1, Position = UDim2.new(0.5, 0, 0.5, px(18)) }):Play()
		task.delay(0.17, function()
			if currentWindow ~= name then
				f.Visible = false
			end
		end)
	end
end

openWindow = function(name: string, tab: string?)
	local w = windows[name]
	if not w or windowBusy then
		return
	end
	if currentWindow == name and (not tab or w.tab == tab) then
		closeWindows()
		return
	end
	for key, other in windows do
		if key ~= name then
			other.frame.Visible = false
			other.frame.GroupTransparency = 1
		end
	end
	if tab and w.tabs then
		selectTab(w, tab)
	end
	clearContent(w)
	w.render(w)
	w.content.CanvasPosition = Vector2.zero
	currentWindow = name
	playSound("open")
	ui.dim.Visible = true
	ui.dim.Active = true
	TweenService:Create(ui.dim, M.Normal, { BackgroundTransparency = 0.55 }):Play()
	TweenService:Create(blur, M.Normal, { Size = 10 }):Play()
	w.frame.Visible = true
	w.frame.Position = UDim2.new(0.5, 0, 0.5, px(26))
	w.frame.GroupTransparency = 1
	TweenService:Create(w.frame, M.Normal, { GroupTransparency = 0, Position = UDim2.fromScale(0.5, 0.5) }):Play()
	if ui.nav then
		for key, item in ui.nav do
			item.active.Visible = key == name
		end
	end
end

-- Bausteine für Inhalte
local function onUpdate(w: Window, fn: () -> ())
	table.insert(w.updaters, fn)
	fn()
end

local function heading(w: Window, text: string, order: number, sub: string?)
	local h = new("Frame", { Size = UDim2.new(1, 0, 0, px(if sub then 40 else 24)), BackgroundTransparency = 1, LayoutOrder = order, ZIndex = 31, Parent = w.content })
	Kit.diamond(h, 6, w.accent, { Position = UDim2.fromOffset(px(4), px(9)), ZIndex = 32 })
	Kit.label({ Text = text, Position = UDim2.fromOffset(px(16), 0), Size = UDim2.new(1, -px(16), 0, px(18)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = w.accent, MaxText = 12, ZIndex = 32, Parent = h })
	if sub then
		Kit.text({ Text = sub, Position = UDim2.fromOffset(px(16), px(20)), Size = UDim2.new(1, -px(16), 0, px(16)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = PAL.Frost, MaxText = 13, ZIndex = 32, Parent = h })
	end
	return h
end

local function card(parent: Instance, props: { [string]: any }, accent: Color3?): Frame
	local defaults: { [string]: any } = { BackgroundColor3 = Color3.fromRGB(14, 20, 42), BackgroundTransparency = 0.1, BorderSizePixel = 0, ZIndex = 31, Parent = parent }
	for k, v in props do
		defaults[k] = v
	end
	local f = new("Frame", defaults, { Kit.corner(3) })
	Kit.stroke(accent or Color3.fromRGB(60, 80, 130), 1, if accent then 0.35 else 0.55).Parent = f
	return f
end

local function grid(w: Window, cellW: number, cellH: number, order: number): Frame
	-- Spaltenbreite an die Fensterbreite anpassen, damit nichts abgeschnitten wird
	local avail = w.content.AbsoluteSize.X - px(14)
	local cols = math.max(1, math.floor((avail + px(10)) / (px(cellW) + px(10))))
	local cw = math.floor((avail - (cols - 1) * px(10)) / cols)
	return new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = order, ZIndex = 31, Parent = w.content }, {
		new("UIGridLayout", { CellSize = UDim2.fromOffset(cw, px(cellH)), CellPadding = UDim2.fromOffset(px(10), px(10)), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
end

local function price(b: TextButton, kind: string, id: number, isOwned: () -> boolean)
	priceText(kind, id, function(text)
		if b.Parent and not isOwned() then
			b.Text = string.upper(text)
			Kit.tone(b, PAL.Gold, if id == 0 then "muted" else "filled")
		end
	end)
end

----------------------------------------------------------------------
-- Schatzkammer (Shop)
----------------------------------------------------------------------
local function renderShop(w: Window)
	if w.tab == "Angebote" then
		local starter = Shop.ProductByKey.StarterPack
		local bought = state and state.purchases and state.purchases.StarterPack
		if not bought then
			-- Das Pionier-Paket hat eine eigene Bühne: Waffe und Skin in 3D, Inhalt klar benannt
			local hero = card(w.content, { Size = UDim2.new(1, 0, 0, px(250)), LayoutOrder = 1, BackgroundColor3 = Color3.fromRGB(30, 18, 26) }, PAL.Gold)
			Kit.cornerMarks(hero, PAL.Gold, 16)
			new("Frame", { Size = UDim2.new(0.42, 0, 1, 0), BackgroundColor3 = PAL.Gold, BackgroundTransparency = 0.9, BorderSizePixel = 0, ZIndex = 31, Parent = hero }, { new("UIGradient", { Transparency = NumberSequence.new(0.3, 1) }) })
			local g = starter.grant
			local weaponVp = Kit.viewport({ Size = UDim2.new(0.42, 0, 0.86, 0), Position = UDim2.fromScale(0, 0.02), ZIndex = 32, Parent = hero })
			Preview.weapon(weaponVp, g.weapon, nil)
			local ballVp = Kit.viewport({ AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, px(10), 1, -px(10)), Size = Kit.size(90, 90), ZIndex = 33, Parent = hero })
			Preview.snowball(ballVp, g.ballSkin)
			local right = new("Frame", { Position = UDim2.fromScale(0.44, 0), Size = UDim2.new(0.56, -px(16), 1, 0), BackgroundTransparency = 1, ZIndex = 32, Parent = hero })
			Kit.label({ Text = "Einmalig · nur einmal pro Spieler", Position = UDim2.fromOffset(0, px(16)), Size = UDim2.new(1, 0, 0, px(13)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = PAL.Gold, ZIndex = 33, Parent = right })
			Kit.display({ Text = "Pionier-Paket", Position = UDim2.fromOffset(0, px(30)), Size = UDim2.new(1, 0, 0, px(38)), TextXAlignment = Enum.TextXAlignment.Left, MaxText = 34, ZIndex = 33, Parent = right })
			local items = {
				{ Weapons.ById[g.weapon].name, "exklusive Waffe, stärker als die Startwaffe" },
				{ "Schneeball „" .. Shop.BallSkinById[g.ballSkin].name .. "“", "leuchtender Skin" },
				{ "Premium-Ei", "Chance auf Legendary, Mythic, Secret" },
				{ fmt(g.coins) .. " Münzen", "für deine ersten Upgrades" },
				{ "2× Münzen", g.boost.minutes .. " Minuten" },
				{ "Titel „" .. g.title .. "“", "über deinem Kopf" },
			}
			for i, item in items do
				local y = px(74 + (i - 1) * 22)
				Kit.diamond(right, 5, PAL.Gold, { Position = UDim2.fromOffset(px(4), y + px(9)), ZIndex = 33 })
				local t = Kit.text({ Text = item[1] .. "  <font color=\"#a0bede\">" .. item[2] .. "</font>", RichText = true, Position = UDim2.fromOffset(px(14), y), Size = UDim2.new(1, -px(14), 0, px(18)), TextXAlignment = Enum.TextXAlignment.Left, MaxText = 13, ZIndex = 33, Parent = right })
				t.Font = Kit.FontStrong
			end
			local buy = Kit.button({ AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, 0, 1, -px(14)), Size = Kit.size(200, 40), ZIndex = 34, Parent = right }, PAL.Gold, function()
				buyProduct(starter)
			end)
			price(buy, "product", starter.id, function()
				return false
			end)
		end
		heading(w, "Eier & Verstärker", 2, "Verstärker stapeln ihre Zeit. Die Chancen der Premium-Eier stehen im Bestiarium.")
		local gridFrame = grid(w, 220, 214, 3)
		for i, key in { "PremiumEgg", "PremiumEgg3", "BoostCoins", "BoostSnow", "BoostLuck" } do
			local p = Shop.ProductByKey[key]
			local c = card(gridFrame, { LayoutOrder = i }, PAL.Gold)
			if p.grant.eggs then
				local vp = Kit.viewport({ Position = UDim2.fromOffset(0, px(6)), Size = UDim2.new(1, 0, 0, px(92)), ZIndex = 32, Parent = c })
				Preview.egg(vp, "premium")
			else
				local glyph = ({ coins = "coin", snow = "snow", luck = "star" })[p.grant.boost.kind] or "star"
				Kit.glyph(glyph, PAL.GoldBright, { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, px(22)), Size = Kit.size(56, 56), ZIndex = 32, Parent = c })
			end
			Kit.display({ Text = p.name, Position = UDim2.fromOffset(px(10), px(100)), Size = UDim2.new(1, -px(20), 0, px(26)), MaxText = 20, ZIndex = 32, Parent = c })
			Kit.text({ Text = p.desc, Position = UDim2.fromOffset(px(10), px(126)), Size = UDim2.new(1, -px(20), 0, px(34)), TextColor3 = PAL.Frost, MaxText = 12, ZIndex = 32, Parent = c })
			local b = Kit.button({ AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -px(10)), Size = UDim2.new(1, -px(20), 0, px(34)), ZIndex = 33, Parent = c }, PAL.Gold, function()
				buyProduct(p)
			end)
			price(b, "product", p.id, function()
				return false
			end)
		end
	elseif w.tab == "Pässe" then
		heading(w, "Dauerhafte Vorteile", 1, "Einmal kaufen, für immer behalten.")
		local gridFrame = grid(w, 220, 190, 2)
		local glyphs = { DoubleCoins = "coin", DoubleSnow = "snow", VIP = "star", ExtraStorage = "base", AutoCollect = "power", LuckyHatch = "egg" }
		for i, pass in Shop.GamePasses do
			local c = card(gridFrame, { LayoutOrder = i }, PAL.Gold)
			Kit.glyph(glyphs[pass.key] or "star", PAL.GoldBright, { Position = UDim2.fromOffset(px(14), px(14)), Size = Kit.size(36, 36), ZIndex = 32, Parent = c })
			Kit.label({ Text = "Dauerhaft", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -px(12), 0, px(16)), Size = Kit.size(90, 12), TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = PAL.Gold, ZIndex = 32, Parent = c })
			Kit.display({ Text = pass.name, Position = UDim2.fromOffset(px(14), px(56)), Size = UDim2.new(1, -px(28), 0, px(28)), TextXAlignment = Enum.TextXAlignment.Left, MaxText = 22, ZIndex = 32, Parent = c })
			Kit.text({ Text = pass.desc, Position = UDim2.fromOffset(px(14), px(86)), Size = UDim2.new(1, -px(28), 0, px(46)), TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, TextColor3 = PAL.Frost, MaxText = 13, ZIndex = 32, Parent = c })
			local b = Kit.button({ AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -px(12)), Size = UDim2.new(1, -px(28), 0, px(34)), ZIndex = 33, Parent = c }, PAL.Gold, function()
				if not (state and state.passes[pass.key]) then
					buyPass(pass)
				end
			end)
			local function owned()
				return state ~= nil and state.passes[pass.key] == true
			end
			price(b, "pass", pass.id, owned)
			onUpdate(w, function()
				if owned() then
					b.Text = "IM BESITZ"
					Kit.tone(b, Kit.Colors.Good, "muted")
				end
			end)
		end
	else
		heading(w, "Schneeball-Skins", 1, "Dein Schneeball ist dein Markenzeichen.")
		local gridFrame = grid(w, 170, 210, 2)
		for i, skin in Shop.BallSkins do
			local c = card(gridFrame, { LayoutOrder = i }, if skin.sparkle then PAL.Gold else nil)
			local vp = Kit.viewport({ Position = UDim2.fromOffset(0, px(4)), Size = UDim2.new(1, 0, 0, px(110)), ZIndex = 32, Parent = c })
			Preview.snowball(vp, skin.id)
			Kit.display({ Text = skin.name, Position = UDim2.fromOffset(px(8), px(116)), Size = UDim2.new(1, -px(16), 0, px(26)), MaxText = 20, ZIndex = 32, Parent = c })
			local note = Kit.label({ Position = UDim2.fromOffset(px(8), px(142)), Size = UDim2.new(1, -px(16), 0, px(13)), TextColor3 = PAL.Frost, MaxText = 10, ZIndex = 32, Parent = c })
			local product: any = nil
			for _, p in Shop.Products do
				if p.grant.ballSkin == skin.id and p.key ~= "StarterPack" then
					product = p
				end
			end
			local b = Kit.button({ AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -px(10)), Size = UDim2.new(1, -px(20), 0, px(32)), ZIndex = 33, Parent = c }, PAL.Cyan, function()
				if not state then
					return
				end
				if state.ballSkins[skin.id] then
					local ok, msg = R.EquipSkin:InvokeServer("ball", skin.id)
					toast(msg, if ok then PAL.Aurora else PAL.Red)
				elseif product then
					buyProduct(product)
				elseif skin.source == "vip" then
					buyPass(Shop.PassByKey.VIP)
				elseif skin.source == "starter" then
					openWindow("Shop", "Angebote")
				end
			end)
			onUpdate(w, function()
				if not state then
					return
				end
				if state.equippedBall == skin.id then
					b.Text, note.Text = "AUSGERÜSTET", "Aktiv"
					Kit.tone(b, PAL.Aurora, "muted")
				elseif state.ballSkins[skin.id] then
					b.Text, note.Text = "AUSRÜSTEN", "Im Besitz"
					Kit.tone(b, PAL.Cyan, "outline")
				elseif skin.source == "level" then
					b.Text, note.Text = "AB STUFE " .. skin.level, "Freischaltung"
					Kit.tone(b, PAL.Frost, "muted")
				elseif skin.source == "planet" then
					b.Text, note.Text = string.upper(Config.Planets[skin.planet].name), "Erreiche den Planeten"
					Kit.tone(b, PAL.Frost, "muted")
				elseif skin.source == "vip" then
					b.Text, note.Text = "VIP-PASS", "Teil des VIP-Passes"
					Kit.tone(b, PAL.Gold, "outline")
				elseif skin.source == "starter" then
					b.Text, note.Text = "PIONIER-PAKET", "Teil des Pakets"
					Kit.tone(b, PAL.Gold, "outline")
				elseif product then
					note.Text = "Exklusiv"
					price(b, "product", product.id, function()
						return state.ballSkins[skin.id] == true
					end)
				end
			end)
		end
		heading(w, "Waffen-Skins", 3, "Gilt für alle Waffen. Vorschau mit deiner aktuellen Waffe.")
		local gridFrame2 = grid(w, 170, 200, 4)
		for i, skin in Weapons.Skins do
			local c = card(gridFrame2, { LayoutOrder = i }, skin.color)
			local vp = Kit.viewport({ Position = UDim2.fromOffset(0, px(4)), Size = UDim2.new(1, 0, 0, px(104)), ZIndex = 32, Parent = c })
			Preview.weapon(vp, if state then state.equippedWeapon else Weapons.Default, skin.id)
			Kit.display({ Text = skin.name, Position = UDim2.fromOffset(px(8), px(110)), Size = UDim2.new(1, -px(16), 0, px(26)), MaxText = 20, ZIndex = 32, Parent = c })
			local product: any = nil
			for _, p in Shop.Products do
				if p.grant.weaponSkin == skin.id then
					product = p
				end
			end
			local b = Kit.button({ AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -px(10)), Size = UDim2.new(1, -px(20), 0, px(32)), ZIndex = 33, Parent = c }, PAL.Cyan, function()
				if not state then
					return
				end
				if skin.id == "none" or state.weaponSkins[skin.id] then
					local ok, msg = R.EquipSkin:InvokeServer("weapon", skin.id)
					toast(msg, if ok then PAL.Aurora else PAL.Red)
				elseif product then
					buyProduct(product)
				end
			end)
			onUpdate(w, function()
				if not state then
					return
				end
				if state.equippedWeaponSkin == skin.id then
					b.Text = "AUSGERÜSTET"
					Kit.tone(b, PAL.Aurora, "muted")
				elseif skin.id == "none" or state.weaponSkins[skin.id] then
					b.Text = "AUSRÜSTEN"
					Kit.tone(b, PAL.Cyan, "outline")
				elseif product then
					price(b, "product", product.id, function()
						return state.weaponSkins[skin.id] == true
					end)
				end
			end)
		end
	end
end

----------------------------------------------------------------------
-- Bestiarium (Sammlung) und Eier
----------------------------------------------------------------------
local function renderCollection(w: Window)
	if w.tab == "Kreaturen" then
		local summary = Kit.label({ Size = UDim2.new(1, 0, 0, px(16)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = PAL.Frost, LayoutOrder = 0, ZIndex = 31, Parent = w.content })
		local gridFrame = grid(w, 168, 236, 1)
		for i, id in monsterOrder do
			local def = Config.Enemies[id]
			local color = rarityColor(def.rarity)
			local rank = rarityRank(def.rarity)
			local count = if state then state.monsters[id] or 0 else 0
			local seen = state ~= nil and (state.discovered[id] or count > 0)
			local c = card(gridFrame, { LayoutOrder = i }, if seen then color else nil)
			if seen and rank >= Config.RarityOrder.Legendary then
				-- begehrte Kreaturen: wandernder Schimmer über der Karte
				local shine = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = color, BackgroundTransparency = 0.82, BorderSizePixel = 0, ZIndex = 31, Parent = c }, { Kit.corner(3) })
				local grad = new("UIGradient", { Rotation = 30, Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.45, 1), NumberSequenceKeypoint.new(0.5, 0.2), NumberSequenceKeypoint.new(0.55, 1), NumberSequenceKeypoint.new(1, 1) }), Offset = Vector2.new(-1, 0), Parent = shine })
				TweenService:Create(grad, TweenInfo.new(2.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1), { Offset = Vector2.new(1, 0) }):Play()
				Kit.cornerMarks(c, color, 10)
			end
			local vp = Kit.viewport({ Position = UDim2.fromOffset(0, px(4)), Size = UDim2.new(1, 0, 0, px(128)), ZIndex = 32, Parent = c })
			Preview.monster(vp, id, seen)
			local tag = new("Frame", { Position = UDim2.fromOffset(px(10), px(136)), Size = UDim2.new(1, -px(20), 0, px(14)), BackgroundTransparency = 1, ZIndex = 32, Parent = c })
			Kit.diamond(tag, 5, color, { Position = UDim2.fromOffset(px(3), px(7)), ZIndex = 32 })
			Kit.label({ Text = def.rarity .. (if def.boss then " · Wächter" elseif def.eventOnly then " · Event" else ""), Position = UDim2.fromOffset(px(12), 0), Size = UDim2.new(1, -px(12), 1, 0), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = color, MaxText = 10, ZIndex = 32, Parent = tag })
			Kit.display({ Text = if seen then def.name else "Unbekannt", Position = UDim2.fromOffset(px(10), px(152)), Size = UDim2.new(1, -px(20), 0, px(24)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = if seen then PAL.Ice else PAL.Frost, MaxText = 18, ZIndex = 32, Parent = c })
			local info = if seen
				then string.format("%s / s · Fang %d %%\n%s%s", fmt(def.income), math.floor(def.captureChance * 100 + 0.5), def.location, if count > 0 then "  ·  ×" .. count else "")
				else "Fundort: " .. def.location
			Kit.text({ Text = info, Position = UDim2.fromOffset(px(10), px(180)), Size = UDim2.new(1, -px(20), 0, px(44)), TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, TextColor3 = PAL.Frost, MaxText = 12, ZIndex = 32, Parent = c })
		end
		onUpdate(w, function()
			if not state then
				return
			end
			local discovered, owned, used = 0, 0, 0
			for _, id in monsterOrder do
				local n = state.monsters[id] or 0
				if state.discovered[id] or n > 0 then
					discovered += 1
				end
				if n > 0 then
					owned += 1
				end
				used += n
			end
			summary.Text = string.upper(string.format("Entdeckt %d / %d   ·   Arten gefangen %d   ·   Sockel %d / %d", discovered, #monsterOrder, owned, math.min(used, state.slots), state.slots))
		end)
	else
		heading(w, "Eier", 0, "Aus Truhen, Quests und der Login-Serie. Die Chancen sind exakt die des Servers.")
		for i, eggId in Config.EggOrder do
			local egg = Config.Eggs[eggId]
			local r = card(w.content, { Size = UDim2.new(1, 0, 0, px(132)), LayoutOrder = i }, egg.color)
			local vp = Kit.viewport({ Position = UDim2.fromOffset(px(4), px(6)), Size = Kit.size(120, 120), ZIndex = 32, Parent = r })
			Preview.egg(vp, eggId)
			local title = Kit.display({ Position = UDim2.fromOffset(px(132), px(10)), Size = UDim2.new(1, -px(320), 0, px(28)), TextXAlignment = Enum.TextXAlignment.Left, MaxText = 22, ZIndex = 32, Parent = r })
			local odds = Kit.text({ RichText = true, Position = UDim2.fromOffset(px(132), px(42)), Size = UDim2.new(1, -px(320), 0, px(80)), TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, TextColor3 = PAL.Frost, MaxText = 12, ZIndex = 32, Parent = r })
			local b = Kit.button({ AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -px(14), 0.5, 0), Size = Kit.size(160, 42), ZIndex = 33, Parent = r }, egg.color, function()
				if not state then
					return
				end
				if (state.eggs[eggId] or 0) > 0 then
					local ok, msg = R.HatchEgg:InvokeServer(eggId)
					if ok then
						closeWindows()
					elseif msg then
						toast(msg, PAL.Red)
					end
				elseif eggId == "premium" then
					openWindow("Shop", "Angebote")
				end
			end)
			onUpdate(w, function()
				if not state then
					return
				end
				local count = state.eggs[eggId] or 0
				title.Text = egg.name .. (if count > 0 then "  ×" .. count else "")
				local parts = {}
				for _, e in eggOdds(eggId) do
					local def = Config.Enemies[e.id]
					table.insert(parts, string.format('<font color="#%s">%s</font> %.1f %%', rarityColor(def.rarity):ToHex(), def.name, e.chance * 100))
				end
				odds.Text = table.concat(parts, "   ")
				if count > 0 then
					b.Text = "AUSBRÜTEN"
					Kit.tone(b, egg.color, "filled")
				elseif eggId == "premium" then
					b.Text = "SCHATZKAMMER"
					Kit.tone(b, PAL.Gold, "outline")
				else
					b.Text = "KEINE EIER"
					Kit.tone(b, PAL.Frost, "muted")
				end
			end)
		end
	end
end

----------------------------------------------------------------------
-- Sternenkarte (Planeten)
----------------------------------------------------------------------
local selectedPlanet = 1
local function renderPlanets(w: Window)
	-- Route: Erde → vier Planeten, als Sternbild
	local map = new("Frame", { Size = UDim2.new(1, 0, 0, px(150)), BackgroundTransparency = 1, LayoutOrder = 1, ZIndex = 31, Parent = w.content })
	local nodes = { { x = 0.07, y = 0.62 } }
	for i = 1, #Config.Planets do
		table.insert(nodes, { x = 0.07 + i * 0.215, y = if i % 2 == 1 then 0.32 else 0.66 })
	end
	-- gepunktete Verbindungslinien
	for i = 1, #nodes - 1 do
		local a, b = nodes[i], nodes[i + 1]
		for k = 1, 9 do
			local t = k / 10
			local reached = state and state.maxPlanet >= i
			new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t), Size = UDim2.fromOffset(px(3), px(3)), BackgroundColor3 = if reached then PAL.Cyan else PAL.Frost, BackgroundTransparency = if reached then 0.1 else 0.6, BorderSizePixel = 0, ZIndex = 31, Parent = map }, { Kit.round() })
		end
	end
	local detail = card(w.content, { Size = UDim2.new(1, 0, 0, px(230)), LayoutOrder = 2 }, nil)
	local function showDetail(index: number)
		selectedPlanet = index
		detail:ClearAllChildren()
		Kit.corner(3).Parent = detail
		local def = Config.Planets[index]
		local edge = Kit.stroke(def.accentColor, 1, 0.35)
		edge.Parent = detail
		local unlocked = state and state.maxPlanet >= index
		local vp = Kit.viewport({ Position = UDim2.fromOffset(px(4), px(4)), Size = UDim2.new(0.36, 0, 1, -px(8)), ZIndex = 32, Parent = detail })
		Preview.planet(vp, index)
		local right = new("Frame", { Position = UDim2.fromScale(0.38, 0), Size = UDim2.new(0.62, -px(16), 1, 0), BackgroundTransparency = 1, ZIndex = 32, Parent = detail })
		Kit.label({ Text = "Planet " .. ROMAN[index], Position = UDim2.fromOffset(0, px(16)), Size = UDim2.new(1, 0, 0, px(13)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = def.accentColor, ZIndex = 33, Parent = right })
		Kit.display({ Text = def.name, Position = UDim2.fromOffset(0, px(30)), Size = UDim2.new(1, 0, 0, px(36)), TextXAlignment = Enum.TextXAlignment.Left, MaxText = 32, ZIndex = 33, Parent = right })
		Kit.text({ Text = def.epithet, Font = Kit.FontDisplay, Position = UDim2.fromOffset(0, px(66)), Size = UDim2.new(1, 0, 0, px(20)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = PAL.Frost, MaxText = 16, ZIndex = 33, Parent = right })
		local names = {}
		for _, id in def.enemies do
			table.insert(names, Config.Enemies[id].name)
		end
		local facts = {
			{ "Startkraft", fmt(def.required) },
			{ "Kreaturen", table.concat(names, ", ") },
			{ "Wächter", if def.boss then Config.Enemies[def.boss].name else "–" },
			{ "Fundstücke", def.chestName .. " · ein versteckter Tagesschatz" },
		}
		for i, f in facts do
			local y = px(96 + (i - 1) * 22)
			Kit.label({ Text = f[1], Position = UDim2.fromOffset(0, y + px(3)), Size = Kit.size(110, 12), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 33, MaxText = 10, Parent = right })
			Kit.text({ Text = f[2], Position = UDim2.fromOffset(px(116), y), Size = UDim2.new(1, -px(116), 0, px(18)), TextXAlignment = Enum.TextXAlignment.Left, MaxText = 14, ZIndex = 33, Parent = right })
		end
		local go = Kit.button({ AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, 0, 1, -px(14)), Size = Kit.size(190, 40), ZIndex = 34, Parent = right }, def.accentColor, function()
			if state and state.maxPlanet >= index then
				R.Teleport:FireServer(index)
				closeWindows()
			end
		end)
		if unlocked then
			go.Text = if state.planet == index then "DU BIST HIER" else "REISEN"
			Kit.tone(go, def.accentColor, if state.planet == index then "muted" else "filled")
		else
			local need = math.max(0, def.required - (if state then state.power else 0))
			go.Text = "NOCH " .. fmt(need) .. " KRAFT"
			Kit.tone(go, PAL.Frost, "muted")
		end
	end
	-- Knoten
	local earthNode = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(nodes[1].x, nodes[1].y), Size = Kit.size(30, 30), BackgroundColor3 = Color3.fromRGB(40, 70, 120), ZIndex = 32, Parent = map }, { Kit.round(), Kit.stroke(PAL.Ice, 1, 0.3) })
	Kit.label({ Text = "Erde", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 1, px(4)), Size = Kit.size(80, 12), TextColor3 = PAL.Frost, ZIndex = 32, Parent = earthNode })
	for i, def in Config.Planets do
		local n = nodes[i + 1]
		local unlocked = state and state.maxPlanet >= i
		local sizeN = 34 + i * 4
		local node = new("TextButton", { Text = "", AutoButtonColor = false, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(n.x, n.y), Size = Kit.size(sizeN, sizeN), BackgroundColor3 = if unlocked then def.planetColor else Color3.fromRGB(20, 24, 40), ZIndex = 32, Parent = map }, { Kit.round() })
		local ringStroke = Kit.stroke(if unlocked then def.accentColor else PAL.Frost, if i == selectedPlanet then 2 else 1, if unlocked then 0.1 else 0.6)
		ringStroke.Parent = node
		if not unlocked then
			Kit.glyph("lock", PAL.Frost, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.45, 0.45), ZIndex = 33, Parent = node })
		end
		if state and state.planet == i then
			local pulse = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1.5, 1.5), BackgroundTransparency = 1, ZIndex = 31, Parent = node }, { Kit.round(), Kit.stroke(PAL.Cyan, 1, 0.2) })
			TweenService:Create(pulse, M.Breathe, { Size = UDim2.fromScale(1.9, 1.9) }):Play()
		end
		Kit.label({ Text = def.name, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 1, px(5)), Size = Kit.size(140, 12), TextColor3 = if unlocked then PAL.Ice else PAL.Frost, ZIndex = 32, MaxText = 10, Parent = node })
		node.Activated:Connect(function()
			Kit.click()
			showDetail(i)
		end)
	end
	local start = selectedPlanet
	if state then
		local _, nextIndex = nextPlanetInfo()
		start = if state.planet > 0 then state.planet else (nextIndex or #Config.Planets)
	end
	showDetail(start)
end

----------------------------------------------------------------------
-- Expeditionsbuch (Quests)
----------------------------------------------------------------------
local function questLine(w: Window, order: number, getQuest: () -> any?)
	local r = new("Frame", { Size = UDim2.new(1, 0, 0, px(54)), BackgroundTransparency = 1, LayoutOrder = order, ZIndex = 31, Parent = w.content })
	new("Frame", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = Color3.fromRGB(60, 80, 120), BackgroundTransparency = 0.5, BorderSizePixel = 0, ZIndex = 31, Parent = r })
	local mark = Kit.diamond(r, 10, PAL.Frost, { Position = UDim2.fromOffset(px(8), px(18)), ZIndex = 32 })
	local markStroke = Kit.stroke(w.accent, 1, 0.2)
	markStroke.Parent = mark
	local text = Kit.text({ Position = UDim2.fromOffset(px(26), px(6)), Size = UDim2.new(0.62, -px(26), 0, px(22)), TextXAlignment = Enum.TextXAlignment.Left, Font = Kit.FontStrong, MaxText = 15, ZIndex = 32, Parent = r })
	local reward = Kit.label({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -px(4), 0, px(10)), Size = UDim2.new(0.38, 0, 0, px(14)), TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = PAL.Gold, MaxText = 10, ZIndex = 32, Parent = r })
	local fill, barText = Kit.bar(r, { Position = UDim2.fromOffset(px(26), px(34)), Size = UDim2.new(1, -px(30), 0, px(8)), ZIndex = 32 }, w.accent, PAL.Ice)
	barText.Visible = false
	local count = Kit.label({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -px(4), 0, px(28)), Size = Kit.size(120, 0), ZIndex = 33, Parent = r })
	count.Visible = false
	onUpdate(w, function()
		local q = getQuest()
		if not q then
			r.Visible = false
			return
		end
		r.Visible = true
		text.Text = q.text .. (if q.done then "" else string.format("   %s / %s", fmt(q.progress), fmt(q.amount)))
		text.TextColor3 = if q.done then PAL.Frost else PAL.Ice
		reward.Text = string.upper(rewardText(q.reward))
		mark.BackgroundColor3 = if q.done then w.accent else PAL.Night
		Kit.setBar(fill, q.progress / q.amount)
	end)
end

local function renderQuests(w: Window)
	heading(w, "Auftrag", 1)
	questLine(w, 2, function()
		if not state or not state.mission then
			return nil
		end
		local m = Quests.Missions[state.mission.index]
		return m and { text = m.text, reward = m.reward, progress = state.mission.progress, amount = state.mission.amount, done = false }
	end)
	local dailyHead = heading(w, "Heute", 3, " ")
	local dailySub = dailyHead:FindFirstChildWhichIsA("TextLabel", false)
	onUpdate(w, function()
		local labels = {}
		for _, c in dailyHead:GetChildren() do
			if c:IsA("TextLabel") then
				table.insert(labels, c)
			end
		end
		if labels[2] then
			labels[2].Text = "Neue Aufgaben in " .. Kit.formatTime(86400 - os.time() % 86400)
		end
	end)
	local _ = dailySub
	for i = 1, 3 do
		questLine(w, 3 + i, function()
			return state and state.daily[i]
		end)
	end
	heading(w, "Diese Woche", 10)
	for i = 1, 3 do
		questLine(w, 10 + i, function()
			return state and state.weekly[i]
		end)
	end
	heading(w, "Kopfgeld", 20, "Endlos wiederholbar")
	questLine(w, 21, function()
		if not state then
			return nil
		end
		return { text = "Besiege " .. state.bounty.amount .. " Kreaturen (" .. state.bounty.completed .. "× erfüllt)", reward = Quests.BountyReward(state.maxPlanet), progress = state.bounty.progress, amount = state.bounty.amount, done = false }
	end)
	heading(w, "Winternächte", 30, "Komm jeden Tag zurück. Die Serie beginnt nach 7 Tagen von vorn.")
	local strip = new("Frame", { Size = UDim2.new(1, 0, 0, px(78)), BackgroundTransparency = 1, LayoutOrder = 31, ZIndex = 31, Parent = w.content })
	local marks = {}
	for i, entry in Quests.LoginRewards do
		local x = (i - 0.5) / 7
		local d = Kit.diamond(strip, 22, PAL.Night, { Position = UDim2.new(x, 0, 0, px(18)), ZIndex = 32 })
		Kit.stroke(w.accent, 1, 0.2).Parent = d
		Kit.label({ Text = "Tag " .. i, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(x, 0, 0, px(38)), Size = Kit.size(80, 11), ZIndex = 32, MaxText = 10, Parent = strip })
		Kit.text({ Text = entry.text, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(x, 0, 0, px(52)), Size = UDim2.new(1 / 7, -px(4), 0, px(24)), TextColor3 = PAL.Frost, MaxText = 11, ZIndex = 32, Parent = strip })
		marks[i] = d
	end
	onUpdate(w, function()
		if not state then
			return
		end
		local today = ((math.max(1, state.streak) - 1) % 7) + 1
		for i, d in marks do
			d.BackgroundColor3 = if i < today then w.accent:Lerp(PAL.Night, 0.5) elseif i == today then PAL.GoldBright else PAL.Night
		end
	end)
end

----------------------------------------------------------------------
-- Arsenal (Waffen)
----------------------------------------------------------------------
local selectedWeapon: string? = nil
local function renderWeapons(w: Window)
	local base = Config.SwordDamage(if state then state.upgrades.sword or 0 else 0)
	local maxDps, minCd, maxRange = 0, math.huge, 0
	for _, def in Weapons.List do
		maxDps = math.max(maxDps, Weapons.Dps(def, base))
		minCd = math.min(minCd, def.cooldown)
		maxRange = math.max(maxRange, def.range)
	end
	local holder = new("Frame", { Size = UDim2.new(1, 0, 0, px(380)), BackgroundTransparency = 1, LayoutOrder = 1, ZIndex = 31, Parent = w.content })
	local list = new("ScrollingFrame", { Size = UDim2.new(0.36, 0, 1, 0), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = px(3), ScrollBarImageColor3 = w.accent, AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), ZIndex = 31, Parent = holder }, { Kit.list(Enum.FillDirection.Vertical, 4), new("UIPadding", { PaddingRight = UDim.new(0, px(8)) }) })
	local detail = card(holder, { Position = UDim2.fromScale(0.38, 0), Size = UDim2.fromScale(0.62, 1) }, w.accent)
	local rows = {}

	local function statBar(parent: Instance, y: number, labelText: string, ratio: number, valueText: string)
		Kit.label({ Text = labelText, Position = UDim2.fromOffset(px(16), y), Size = Kit.size(90, 12), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 33, MaxText = 10, Parent = parent })
		local fill = Kit.bar(parent, { Position = UDim2.new(0, px(110), 0, y + px(2)), Size = UDim2.new(1, -px(200), 0, px(8)), ZIndex = 33 }, w.accent, PAL.GoldBright)
		Kit.setBar(fill, ratio)
		Kit.label({ Text = valueText, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -px(16), 0, y), Size = Kit.size(76, 12), TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = PAL.Ice, ZIndex = 33, MaxText = 10, Parent = parent })
	end

	local function show(id: string)
		selectedWeapon = id
		local def = Weapons.ById[id]
		detail:ClearAllChildren()
		Kit.corner(3).Parent = detail
		Kit.stroke(def.color, 1, 0.35).Parent = detail
		for rid, row in rows do
			row.mark.Visible = rid == id
		end
		local vp = Kit.viewport({ Position = UDim2.fromOffset(0, px(4)), Size = UDim2.new(1, 0, 0, px(140)), ZIndex = 32, Parent = detail })
		Preview.weapon(vp, id, if state then state.equippedWeaponSkin else nil)
		Kit.display({ Text = def.name, Position = UDim2.fromOffset(px(16), px(146)), Size = UDim2.new(1, -px(32), 0, px(30)), TextXAlignment = Enum.TextXAlignment.Left, MaxText = 26, ZIndex = 33, Parent = detail })
		Kit.text({ Text = def.desc, Position = UDim2.fromOffset(px(16), px(176)), Size = UDim2.new(1, -px(32), 0, px(18)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = PAL.Frost, MaxText = 13, ZIndex = 33, Parent = detail })
		local dps = Weapons.Dps(def, base)
		statBar(detail, px(204), "Schaden / s", dps / maxDps, fmt(dps))
		statBar(detail, px(224), "Tempo", minCd / def.cooldown, string.format("%.2f s", def.cooldown))
		statBar(detail, px(244), "Reichweite", def.range / maxRange, string.format("%d", def.range))
		Kit.label({ Text = "Spezial · " .. def.special.name, Position = UDim2.fromOffset(px(16), px(268)), Size = UDim2.new(1, -px(32), 0, px(13)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = def.color, ZIndex = 33, Parent = detail })
		Kit.text({ Text = def.special.desc .. " · " .. def.strength, Position = UDim2.fromOffset(px(16), px(284)), Size = UDim2.new(1, -px(32), 0, px(32)), TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, TextColor3 = PAL.Frost, MaxText = 13, ZIndex = 33, Parent = detail })
		local action = Kit.button({ AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -px(16), 1, -px(12)), Size = Kit.size(200, 38), ZIndex = 34, Parent = detail }, def.color, function()
			if not state then
				return
			end
			local fn = if state.weapons[id] then R.EquipWeapon else R.BuyWeapon
			local ok, msg = fn:InvokeServer(id)
			if msg then
				toast(msg, if ok then PAL.Aurora else PAL.Red)
			end
		end)
		onUpdate(w, function()
			if not state or selectedWeapon ~= id or not action.Parent then
				return
			end
			if state.equippedWeapon == id then
				action.Text = "AUSGERÜSTET"
				Kit.tone(action, PAL.Aurora, "muted")
			elseif state.weapons[id] then
				action.Text = "AUSRÜSTEN"
				Kit.tone(action, def.color, "filled")
			elseif def.source == "drop" then
				action.Text = "BEUTE DES ENDBOSSES"
				Kit.tone(action, PAL.Frost, "muted")
			elseif def.source == "starter" then
				action.Text = "PIONIER-PAKET"
				Kit.tone(action, PAL.Gold, "outline")
			elseif state.maxPlanet < def.requiresPlanet then
				action.Text = "AB " .. string.upper(Config.Planets[def.requiresPlanet].name)
				Kit.tone(action, PAL.Frost, "muted")
			else
				action.Text = fmt(def.price) .. " MÜNZEN"
				Kit.tone(action, PAL.Gold, if state.coins >= def.price then "filled" else "muted")
			end
		end)
	end

	for i, def in Weapons.List do
		local row = new("TextButton", { Text = "", AutoButtonColor = false, Size = UDim2.new(1, 0, 0, px(42)), BackgroundColor3 = PAL.Night, BackgroundTransparency = 0.3, LayoutOrder = i, ZIndex = 32, Parent = list }, { Kit.corner(3) })
		local mark = new("Frame", { Size = UDim2.new(0, px(3), 1, 0), BackgroundColor3 = def.color, BorderSizePixel = 0, Visible = false, ZIndex = 33, Parent = row })
		Kit.display({ Text = def.name, Position = UDim2.fromOffset(px(12), px(3)), Size = UDim2.new(1, -px(16), 0, px(22)), TextXAlignment = Enum.TextXAlignment.Left, MaxText = 17, ZIndex = 33, Parent = row })
		local status = Kit.label({ Position = UDim2.fromOffset(px(12), px(26)), Size = UDim2.new(1, -px(16), 0, px(11)), TextXAlignment = Enum.TextXAlignment.Left, MaxText = 9, ZIndex = 33, Parent = row })
		rows[def.id] = { mark = mark }
		row.Activated:Connect(function()
			Kit.click()
			show(def.id)
		end)
		onUpdate(w, function()
			if not state then
				return
			end
			if state.equippedWeapon == def.id then
				status.Text, status.TextColor3 = "AUSGERÜSTET", PAL.Aurora
			elseif state.weapons[def.id] then
				status.Text, status.TextColor3 = "IM BESITZ", PAL.Ice
			elseif def.source == "drop" then
				status.Text, status.TextColor3 = "LEGENDÄRE BEUTE", def.color
			elseif state.maxPlanet < def.requiresPlanet then
				status.Text, status.TextColor3 = "GESPERRT", PAL.Frost
			elseif def.source == "starter" then
				status.Text, status.TextColor3 = "PIONIER-PAKET", PAL.Gold
			else
				status.Text, status.TextColor3 = fmt(def.price) .. " MÜNZEN", PAL.Gold
			end
		end)
	end
	show(selectedWeapon or (if state then state.equippedWeapon else Weapons.Default))
end

----------------------------------------------------------------------
-- Galerie (Basis): Einnahmen, Tresor und Ausbau
----------------------------------------------------------------------
local UPGRADE_GLYPH = { growth = "snow", booster = "power", sword = "weapons", health = "star", speed = "dash", base = "base" }
local function renderBase(w: Window)
	local stats = card(w.content, { Size = UDim2.new(1, 0, 0, px(84)), LayoutOrder = 1 }, w.accent)
	local cells = {}
	for i, name in { "Einnahmen", "Sockel", "Tresor" } do
		local x = (i - 1) / 3
		Kit.label({ Text = name, Position = UDim2.new(x, px(16), 0, px(14)), Size = UDim2.new(1 / 3, -px(20), 0, px(12)), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 32, Parent = stats })
		cells[i] = Kit.value({ Position = UDim2.new(x, px(16), 0, px(32)), Size = UDim2.new(1 / 3, -px(20), 0, px(26)), TextXAlignment = Enum.TextXAlignment.Left, MaxText = 22, ZIndex = 32, Parent = stats })
	end
	local go = Kit.button({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 0), Size = Kit.size(180, 34), LayoutOrder = 2, ZIndex = 33, Text = "ZUR GALERIE" }, w.accent, function()
		R.Teleport:FireServer("base")
		closeWindows()
	end)
	local goRow = new("Frame", { Size = UDim2.new(1, 0, 0, px(34)), BackgroundTransparency = 1, LayoutOrder = 2, ZIndex = 31, Parent = w.content })
	go.Parent = goRow
	Kit.text({ Text = "Ausgestellt werden automatisch deine wertvollsten Kreaturen.", Size = UDim2.new(1, -px(200), 1, 0), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = PAL.Frost, MaxText = 13, ZIndex = 32, Parent = goRow })
	onUpdate(w, function()
		if not state then
			return
		end
		local used = 0
		for _, n in state.monsters do
			used += n
		end
		cells[1].Text = fmt(state.income) .. " / s"
		cells[1].TextColor3 = PAL.Gold
		cells[2].Text = math.min(used, state.slots) .. " / " .. state.slots
		cells[3].Text = fmt(state.vault)
		cells[3].TextColor3 = PAL.GoldBright
	end)

	heading(w, "Ausbau", 3, "Alles wirkt sofort.")
	for i, def in Config.Upgrades do
		local r = new("Frame", { Size = UDim2.new(1, 0, 0, px(66)), BackgroundTransparency = 1, LayoutOrder = 3 + i, ZIndex = 31, Parent = w.content })
		new("Frame", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = Color3.fromRGB(60, 80, 120), BackgroundTransparency = 0.5, BorderSizePixel = 0, ZIndex = 31, Parent = r })
		Kit.glyph(UPGRADE_GLYPH[def.id] or "star", w.accent, { Position = UDim2.fromOffset(px(4), px(14)), Size = Kit.size(32, 32), ZIndex = 32, Parent = r })
		Kit.display({ Text = def.name, Position = UDim2.fromOffset(px(48), px(6)), Size = UDim2.new(0.5, 0, 0, px(24)), TextXAlignment = Enum.TextXAlignment.Left, MaxText = 20, ZIndex = 32, Parent = r })
		local effect = Kit.text({ Position = UDim2.fromOffset(px(48), px(30)), Size = UDim2.new(1, -px(270), 0, px(16)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = PAL.Frost, MaxText = 13, ZIndex = 32, RichText = true, Parent = r })
		local fill = Kit.bar(r, { Position = UDim2.fromOffset(px(48), px(50)), Size = UDim2.new(1, -px(270), 0, px(5)), ZIndex = 32 }, w.accent, PAL.Ice)
		local levelLabel = Kit.label({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -px(196), 0, px(10)), Size = Kit.size(70, 12), TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 32, Parent = r })
		local buy = Kit.button({ AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = Kit.size(180, 38), ZIndex = 33, Parent = r }, PAL.Gold, function()
			local ok, msg = R.BuyUpgrade:InvokeServer(def.id)
			if msg then
				toast(msg, if ok then PAL.Aurora else PAL.Red)
			end
		end)
		onUpdate(w, function()
			if not state then
				return
			end
			local lvl = state.upgrades[def.id] or 0
			levelLabel.Text = "Stufe " .. lvl .. "/" .. def.max
			Kit.setBar(fill, lvl / def.max)
			if lvl >= def.max then
				effect.Text = Config.UpgradeEffectText(def.id, lvl)
				buy.Text = "VOLLENDET"
				Kit.tone(buy, PAL.Aurora, "muted")
			else
				effect.Text = Config.UpgradeEffectText(def.id, lvl) .. '  <font color="#60e8ff">→  ' .. Config.UpgradeEffectText(def.id, lvl + 1) .. "</font>"
				local cost = Config.UpgradeCost(def, lvl)
				buy.Text = fmt(cost) .. " MÜNZEN"
				Kit.tone(buy, PAL.Gold, if state.coins >= cost then "filled" else "muted")
			end
		end)
	end
end

----------------------------------------------------------------------
-- HUD
----------------------------------------------------------------------
local NAV = {
	{ key = "Shop", glyph = "shop", caption = "Shop" },
	{ key = "Collection", glyph = "collection", caption = "Sammlung" },
	{ key = "Planets", glyph = "planets", caption = "Planeten" },
	{ key = "Quests", glyph = "quests", caption = "Quests" },
	{ key = "Weapons", glyph = "weapons", caption = "Waffen" },
	{ key = "Base", glyph = "base", caption = "Basis" },
}

local function statBlock(parent: Instance, order: number, glyph: string, color: Color3, width: number): (TextLabel, TextLabel)
	local f = new("Frame", { Size = UDim2.new(0, px(width), 1, 0), BackgroundTransparency = 1, LayoutOrder = order, Parent = parent })
	Kit.glyph(glyph, color, { Position = UDim2.fromOffset(px(2), px(8)), Size = Kit.size(18, 18), Parent = f })
	local value = Kit.value({ Position = UDim2.fromOffset(px(26), px(6)), Size = UDim2.new(1, -px(28), 0, px(22)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = PAL.Ice, MaxText = 17, Parent = f })
	local sub = Kit.label({ Position = UDim2.fromOffset(px(26), px(29)), Size = UDim2.new(1, -px(28), 0, px(11)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = color, MaxText = 9, Parent = f })
	return value, sub
end

local function separator(parent: Instance, order: number)
	new("Frame", { Size = UDim2.new(0, 1, 0, px(30)), BackgroundColor3 = Color3.fromRGB(90, 120, 180), BackgroundTransparency = 0.6, BorderSizePixel = 0, LayoutOrder = order, Parent = parent })
end

local displayedCoins = 0
local coinValue = Instance.new("NumberValue")
coinValue.Changed:Connect(function(v)
	if ui.coins then
		ui.coins.Text = fmt(math.floor(v))
	end
end)

local function buildUI()
	if ui.root then
		ui.root:Destroy()
	end
	Kit.SetScale(computeScale())
	ui = {}
	local vp = camera.ViewportSize
	local compact = Kit.Scale < 0.68
	local root = new("Frame", { Name = "Root", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = screen })
	ui.root = root

	-- Expeditions-Anzeige (oben links): Werte und Ziel als eine zusammenhängende Einheit
	local cluster = Kit.panel({ Position = UDim2.fromOffset(px(10), px(8)), Size = Kit.size(470, 98) }, Color3.fromRGB(90, 130, 200))
	cluster.Parent = root
	ui.cluster = cluster
	-- Stufe als Raute links
	local levelDiamond = Kit.diamond(cluster, 34, PAL.Night, { Position = UDim2.fromOffset(px(30), px(25)) })
	Kit.stroke(PAL.Gold, 1, 0.1).Parent = levelDiamond
	ui.level = Kit.value({ AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(px(30), px(25)), Size = Kit.size(30, 18), TextColor3 = PAL.GoldBright, MaxText = 15, Parent = cluster })
	ui.xpFill = Kit.bar(cluster, { Position = UDim2.fromOffset(px(10), px(52)), Size = Kit.size(40, 3) }, PAL.Gold, PAL.GoldBright)
	local stats = new("Frame", { Position = UDim2.fromOffset(px(58), 0), Size = UDim2.new(1, -px(64), 0, px(46)), BackgroundTransparency = 1, Parent = cluster }, { Kit.list(Enum.FillDirection.Horizontal, 8, Enum.HorizontalAlignment.Left, Enum.VerticalAlignment.Center) })
	ui.coins, ui.income = statBlock(stats, 1, "coin", PAL.Gold, 106)
	separator(stats, 2)
	ui.snow, ui.snowSub = statBlock(stats, 3, "snow", PAL.Cyan, 84)
	separator(stats, 4)
	ui.ball, ui.ballSub = statBlock(stats, 5, "ball", PAL.Ice, 92)
	separator(stats, 6)
	ui.power, ui.powerSub = statBlock(stats, 7, "power", PAL.Cyan, 84)
	-- Weg zum nächsten Planeten: das deutlichste Element
	new("Frame", { Position = UDim2.fromOffset(px(10), px(57)), Size = UDim2.new(1, -px(20), 0, 1), BackgroundColor3 = Color3.fromRGB(90, 120, 180), BackgroundTransparency = 0.65, BorderSizePixel = 0, Parent = cluster })
	ui.goalLabel = Kit.label({ Position = UDim2.fromOffset(px(12), px(63)), Size = Kit.size(110, 11), TextXAlignment = Enum.TextXAlignment.Left, MaxText = 9, Parent = cluster })
	ui.goalName = Kit.display({ Position = UDim2.fromOffset(px(124), px(59)), Size = UDim2.new(1, -px(236), 0, px(18)), TextXAlignment = Enum.TextXAlignment.Left, MaxText = 17, Parent = cluster })
	ui.goalPct = Kit.value({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -px(12), 0, px(61)), Size = Kit.size(100, 15), TextXAlignment = Enum.TextXAlignment.Right, MaxText = 13, Parent = cluster })
	ui.goalFill, ui.goalBarText, ui.goalBar = Kit.bar(cluster, { Position = UDim2.fromOffset(px(12), px(81)), Size = UDim2.new(1, -px(24), 0, px(8)) }, PAL.CyanDeep, PAL.Cyan)
	ui.goalBarText.Visible = false

	-- Navigation: links, unter der Anzeige; auf kleinen Bildschirmen in zwei Spalten
	local cell = 54
	local navCols = if compact then 2 else 1
	local navRows = math.ceil(#NAV / navCols)
	local nav = new("Frame", { Position = UDim2.fromOffset(px(10), px(116)), Size = Kit.size(navCols * cell + (navCols - 1) * 6, navRows * cell + (navRows - 1) * 6), BackgroundTransparency = 1, Parent = root }, {
		new("UIGridLayout", { CellSize = Kit.size(cell, cell), CellPadding = Kit.size(6, 6), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	ui.nav = {}
	for i, item in ipairs(NAV) do
		local sec = SECTIONS[item.key]
		local b = new("TextButton", { Text = "", AutoButtonColor = false, BackgroundColor3 = PAL.Midnight, BackgroundTransparency = 0.15, LayoutOrder = i, Parent = nav }, { Kit.corner(4) })
		local edge = Kit.stroke(sec.accent, 1, 0.55)
		edge.Parent = b
		Kit.glyph(item.glyph, sec.accent, { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, px(8)), Size = Kit.size(24, 24), Parent = b })
		Kit.label({ Text = item.caption, AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -px(5)), Size = UDim2.new(1, -px(4), 0, px(10)), TextColor3 = PAL.Ice, MaxText = 8, Parent = b })
		local active = new("Frame", { Size = UDim2.new(0, px(2), 1, -px(12)), Position = UDim2.fromOffset(0, px(6)), BackgroundColor3 = sec.accent, BorderSizePixel = 0, Visible = false, Parent = b })
		local dot = Kit.diamond(b, 9, PAL.Red, { Position = UDim2.new(1, -px(7), 0, px(7)), Visible = false, ZIndex = 3 })
		local scale = new("UIScale", { Parent = b })
		b.MouseEnter:Connect(function()
			TweenService:Create(edge, M.Fast, { Transparency = 0.1 }):Play()
			TweenService:Create(scale, M.Fast, { Scale = 1.05 }):Play()
		end)
		b.MouseLeave:Connect(function()
			TweenService:Create(edge, M.Fast, { Transparency = 0.55 }):Play()
			TweenService:Create(scale, M.Fast, { Scale = 1 }):Play()
		end)
		b.Activated:Connect(function()
			Kit.click()
			openWindow(item.key)
		end)
		ui.nav[item.key] = { button = b, active = active, dot = dot }
	end

	-- Auftrag (oben rechts): nur was jetzt wichtig ist
	local right = new("Frame", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -px(10), 0, px(8)), Size = UDim2.new(0, px(290), 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Parent = root }, { Kit.list(Enum.FillDirection.Vertical, 6, Enum.HorizontalAlignment.Right) })
	ui.event = new("Frame", { Size = UDim2.new(1, 0, 0, px(22)), BackgroundColor3 = PAL.RedDeep, BackgroundTransparency = 0.2, BorderSizePixel = 0, LayoutOrder = 1, Visible = false, Parent = right }, { Kit.corner(3) })
	Kit.diamond(ui.event, 6, PAL.GoldBright, { Position = UDim2.fromOffset(px(11), px(11)) })
	ui.eventText = Kit.label({ Position = UDim2.fromOffset(px(22), px(4)), Size = UDim2.new(1, -px(28), 1, -px(8)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = PAL.Ice, MaxText = 10, Parent = ui.event })
	local objective = Kit.panel({ Size = UDim2.new(1, 0, 0, px(82)), LayoutOrder = 2 }, PAL.Gold)
	objective.Parent = right
	ui.objective = objective
	ui.objTitle = Kit.label({ Position = UDim2.fromOffset(px(12), px(10)), Size = UDim2.new(1, -px(100), 0, px(11)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = PAL.Gold, MaxText = 10, Parent = objective })
	ui.objText = Kit.text({ Position = UDim2.fromOffset(px(12), px(26)), Size = UDim2.new(1, -px(24), 0, px(34)), TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, Font = Kit.FontStrong, MaxText = 15, Parent = objective })
	ui.objFill = Kit.bar(objective, { Position = UDim2.fromOffset(px(12), px(66)), Size = UDim2.new(1, -px(24), 0, px(5)) }, PAL.Gold, PAL.GoldBright)
	ui.skip = new("TextButton", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -px(10), 0, px(6)), Size = Kit.size(88, 18), Text = "ÜBERSPRINGEN", Font = Kit.Font, TextScaled = true, TextColor3 = PAL.Frost, BackgroundTransparency = 1, Visible = false, Parent = objective })
	new("UITextSizeConstraint", { MaxTextSize = px(9), Parent = ui.skip })
	ui.skip.Activated:Connect(function()
		R.TutorialSkip:FireServer()
	end)
	ui.boosts = new("Frame", { Size = UDim2.new(1, 0, 0, px(20)), BackgroundTransparency = 1, LayoutOrder = 3, Parent = right }, { Kit.list(Enum.FillDirection.Horizontal, 6, Enum.HorizontalAlignment.Right) })

	-- Unten: Hinweis + Hauptaktion
	ui.hint = new("Frame", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -px(78)), Size = Kit.size(560, 26), BackgroundColor3 = PAL.Night, BackgroundTransparency = 0.35, BorderSizePixel = 0, Parent = root }, {
		new("UIGradient", { Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.15, 0.2), NumberSequenceKeypoint.new(0.85, 0.2), NumberSequenceKeypoint.new(1, 1) }) }),
	})
	ui.hintText = Kit.text({ Position = UDim2.fromOffset(px(40), px(3)), Size = UDim2.new(1, -px(80), 1, -px(6)), TextColor3 = PAL.Ice, Font = Kit.FontStrong, MaxText = 15, Parent = ui.hint })
	ui.actions = new("Frame", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -px(16)), Size = UDim2.new(0, 0, 0, px(50)), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 1, Parent = root }, { Kit.list(Enum.FillDirection.Horizontal, 8, Enum.HorizontalAlignment.Center, Enum.VerticalAlignment.Center) })
	ui.actionKey = ""

	-- Kampf (nur auf Planeten), neben dem Sprung-Knopf von Roblox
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
	local function roundButton(size: number, pos: UDim2, color: Color3, glyph: string): TextButton
		local b = new("TextButton", { Text = "", AutoButtonColor = false, AnchorPoint = Vector2.new(1, 1), Position = pos, Size = Kit.size(size, size), BackgroundColor3 = PAL.Night, BackgroundTransparency = 0.25, Parent = pad }, { Kit.round() })
		Kit.stroke(color, 2, 0.1).Parent = b
		new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.82, 0.82), BackgroundTransparency = 1, Parent = b }, { Kit.round(), Kit.stroke(color, 1, 0.65) })
		Kit.glyph(glyph, color, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.42, 0.42), ZIndex = 2, Parent = b })
		local scale = new("UIScale", { Parent = b })
		b.MouseButton1Down:Connect(function()
			TweenService:Create(scale, TweenInfo.new(0.05), { Scale = 0.92 }):Play()
		end)
		b.MouseButton1Up:Connect(function()
			TweenService:Create(scale, M.Normal, { Scale = 1 }):Play()
		end)
		return b
	end
	local attackButton = roundButton(100, UDim2.fromScale(1, 1), PAL.Red, "sword")
	ui.combo = Kit.label({ AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, -px(16)), Size = Kit.size(110, 12), TextColor3 = PAL.Ice, MaxText = 11, Parent = attackButton })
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
	local abilityButton = roundButton(72, UDim2.new(1, -px(110), 1, -px(30)), PAL.Cyan, "bolt")
	abilityButton.Activated:Connect(useAbility)
	ui.abilityName = Kit.label({ AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 1, px(3)), Size = Kit.size(110, 11), TextColor3 = PAL.Cyan, MaxText = 9, Parent = abilityButton })
	ui.abilityShade = new("Frame", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.fromScale(0.5, 1), Size = UDim2.fromScale(1, 0), BackgroundColor3 = PAL.Void, BackgroundTransparency = 0.3, ZIndex = 5, Parent = abilityButton }, { Kit.round() })
	ui.abilityTime = Kit.value({ Size = UDim2.fromScale(1, 1), ZIndex = 6, MaxText = 22, Text = "", Parent = abilityButton })
	local dodgeButton = roundButton(56, UDim2.new(1, -px(16), 1, -px(112)), PAL.Ice, "dash")
	dodgeButton.Activated:Connect(dodge)

	-- Meldungen, Fenster, Overlays
	ui.toasts = new("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, px(10)), Size = Kit.size(400, 120), BackgroundTransparency = 1, ZIndex = 40, Parent = root }, { Kit.list(Enum.FillDirection.Vertical, 4, Enum.HorizontalAlignment.Center) })
	-- auf schmalen Bildschirmen liegen Meldungen unter der Anzeige statt dazwischen
	if vp.X / 2 - px(200) < px(490) then
		ui.toasts.Position = UDim2.new(0.5, 0, 0, px(112))
	end
	ui.dim = new("TextButton", { Text = "", AutoButtonColor = false, Size = UDim2.fromScale(1, 1), BackgroundColor3 = PAL.Void, BackgroundTransparency = 1, Visible = false, ZIndex = 29, Parent = root })
	ui.dim.Activated:Connect(function()
		closeWindows()
	end)
	ui.windows = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 30, Parent = root })
	ui.overlay = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 50, Parent = root })
	ui.bars = {}
	for i = 1, 2 do
		ui.bars[i] = new("Frame", { AnchorPoint = Vector2.new(0, if i == 1 then 0 else 1), Position = UDim2.fromScale(0, if i == 1 then -0.12 else 1.12), Size = UDim2.new(1, 0, 0.11, 0), BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0, ZIndex = 52, Parent = ui.overlay })
	end

	windows = {}
	makeWindow("Shop", { "Angebote", "Pässe", "Skins" }, renderShop)
	makeWindow("Collection", { "Kreaturen", "Eier" }, renderCollection)
	makeWindow("Planets", nil, renderPlanets)
	makeWindow("Quests", nil, renderQuests)
	makeWindow("Weapons", nil, renderWeapons)
	makeWindow("Base", nil, renderBase)
	currentWindow = nil
	-- Hinweisleiste weicht dem Kampf-Pad aus
	local hintHalf = px(560) / 2
	local padLeft = vp.X - padRight - px(220)
	ui.hintNormal = ui.hint.Position
	ui.hintCombat = if vp.X / 2 + hintHalf > padLeft - px(8) then UDim2.new(0.5, 0, 1, -(padBottom + px(170) + px(8))) else ui.hint.Position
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

local function actionButton(order: number, text: string, color: Color3, width: number, style: string?, onClick: () -> ()): TextButton
	return Kit.button({ Size = Kit.size(width, if style == "filled" then 50 else 40), Text = text, LayoutOrder = order, MaxText = if style == "filled" then 16 else 12, Style = style, Parent = ui.actions }, color, onClick)
end

local function buildActions(ctxName: string)
	for _, c in ui.actions:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
	ui.launchButton, ui.vaultButton = nil, nil
	local function tp(target: any)
		return function()
			R.Teleport:FireServer(target)
		end
	end
	if ctxName == "planet" then
		actionButton(1, "HEIMKEHR", PAL.Cyan, 150, "outline", tp("base"))
	elseif ctxName == "ramp" then
		actionButton(1, "SCHNEEFELD", PAL.Frost, 140, "outline", tp("snowfield"))
		local b = actionButton(2, "STARTEN", PAL.Cyan, 230, "filled", function()
			R.Launch:FireServer()
		end)
		ui.launchButton = b
		local edge = b:FindFirstChild("Edge") :: UIStroke
		TweenService:Create(edge, M.Breathe, { Thickness = px(4), Transparency = 0.6 }):Play()
	elseif ctxName == "base" then
		actionButton(1, "SCHNEEFELD", PAL.Frost, 140, "outline", tp("snowfield"))
		ui.vaultButton = actionButton(2, "TRESOR LEEREN", PAL.Gold, 230, "filled", function()
			R.CollectVault:FireServer()
		end)
		actionButton(3, "STERNENPORT", PAL.Cyan, 140, "outline", tp("ramp"))
	else
		actionButton(1, "SCHNEEFELD", PAL.Frost, 140, "outline", tp("snowfield"))
		actionButton(2, "STERNENPORT", PAL.Cyan, 150, "outline", tp("ramp"))
		actionButton(3, "GALERIE", PAL.Gold, 130, "outline", tp("base"))
	end
end

local function contextHint(ctxName: string): string
	if state.tutorial then
		return clean(state.tutorial.hint)
	end
	local reach, nextIndex = nextPlanetInfo()
	local boosterMult = 1 + 0.2 * (state.upgrades.booster or 0)
	if ctxName == "planet" then
		return "Besiege Kreaturen, fange ihre Seelen und öffne Truhen. Weiche roten Kreisen aus."
	end
	if ctxName == "base" and state.vault >= 1 then
		return "Dein Tresor hält " .. fmt(state.vault) .. " Münzen bereit."
	end
	local eggs = 0
	for _, n in state.eggs do
		eggs += n
	end
	if eggs > 0 and ctxName == "base" then
		return eggs .. (if eggs == 1 then " Ei wartet" else " Eier warten") .. " im Bestiarium darauf, ausgebrütet zu werden."
	end
	if ctxName == "ramp" then
		if reach then
			return "Kurs gesetzt: " .. Config.Planets[reach].name .. ". Bereit zum Start."
		end
		return "Zu wenig Startkraft. Sammle zuerst Schnee im Schneefeld."
	end
	if nextIndex and state.maxPlanet < nextIndex then
		local def = Config.Planets[nextIndex]
		local snowNeeded = math.ceil(def.required / boosterMult) - state.snow
		if snowNeeded > 0 then
			return string.format("Noch %s Schnee bis zum %s!", fmt(snowNeeded), def.name)
		end
	end
	if reach and state.snow > 0 then
		return "Genug Schnee für " .. Config.Planets[reach].name .. ". Ab zum Sternenport!"
	end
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
			return bestDef.name .. " ist bezahlbar. Ausbau in der Galerie."
		end
		return string.format("Noch %s Münzen bis %s.", fmt(bestCost - state.coins), bestDef.name)
	end
	return "Sammle Schnee, fliege zu den Planeten, fange Kreaturen."
end

----------------------------------------------------------------------
-- Tutorial-Leitstrahl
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
		local bb = new("BillboardGui", { Size = UDim2.fromOffset(px(120), px(60)), AlwaysOnTop = true, LightInfluence = 0, StudsOffset = Vector3.new(0, 6, 0), Parent = p })
		Kit.diamond(bb, 16, PAL.GoldBright, { Position = UDim2.new(0.5, 0, 0, px(10)) })
		guide.marker = Kit.value({ Position = UDim2.fromOffset(0, px(24)), Size = UDim2.new(1, 0, 0, px(20)), TextColor3 = PAL.GoldBright, TextStrokeColor3 = PAL.Night, TextStrokeTransparency = 0.3, MaxText = 16, Parent = bb })
		guide.part = p
		guide.beam = new("Beam", {
			Attachment1 = a1,
			Color = ColorSequence.new(PAL.GoldBright, PAL.Cyan),
			Texture = "rbxasset://textures/particles/sparkles_main.dds",
			TextureMode = Enum.TextureMode.Wrap,
			TextureLength = 3,
			TextureSpeed = 2,
			LightEmission = 1,
			Width0 = 1.2,
			Width1 = 1.2,
			FaceCamera = true,
			Transparency = NumberSequence.new(0.15, 0.45),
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
	guide.marker.Text = string.format("%d m", math.floor(dist))
	guide.beam.Enabled = dist < 700
end

----------------------------------------------------------------------
-- Anzeige aktualisieren
----------------------------------------------------------------------
local function chip(parent: Instance, text: string, color: Color3)
	local f = new("Frame", { Size = UDim2.new(0, px(20 + #text * 7), 1, 0), BackgroundColor3 = PAL.Night, BackgroundTransparency = 0.2, BorderSizePixel = 0, Parent = parent }, { Kit.corner(3) })
	Kit.stroke(color, 1, 0.3).Parent = f
	Kit.label({ Text = text, Size = UDim2.fromScale(1, 1), TextColor3 = color, MaxText = 9, Parent = f })
end

local lastBoostKey = ""
refresh = function()
	if not state or not ui.coins then
		return
	end
	-- Werte
	if displayedCoins ~= state.coins then
		if state.coins > displayedCoins and displayedCoins > 0 then
			TweenService:Create(coinValue, TweenInfo.new(0.6, Enum.EasingStyle.Quad), { Value = state.coins }):Play()
			Kit.pop(ui.coins)
		else
			coinValue.Value = state.coins
		end
		displayedCoins = state.coins
	end
	ui.coins.Text = fmt(math.floor(coinValue.Value))
	ui.income.Text = "+" .. fmt(state.income) .. " / s"
	ui.snow.Text = fmt(state.snow)
	ui.snowSub.Text = "+" .. fmt(Config.SnowPerFlake(state.upgrades.growth or 0)) .. " / Flocke"
	local tier = Config.BallTier(state.snow)
	ui.ball.Text = string.format("%.1f", Config.BallDiameter(state.snow))
	ui.ballSub.Text = Config.BallTiers[tier].name
	ui.power.Text = fmt(state.power)
	ui.powerSub.Text = "Startkraft"
	ui.level.Text = tostring(state.level)
	Kit.setBar(ui.xpFill, state.xp / math.max(1, state.xpNeed))

	-- Weg zum nächsten Planeten
	local reach, nextIndex = nextPlanetInfo()
	if nextIndex then
		local def = Config.Planets[nextIndex]
		local ratio = state.power / def.required
		ui.goalLabel.Text = "Nächstes Ziel"
		ui.goalName.Text = def.name
		ui.goalName.TextColor3 = def.accentColor
		ui.goalPct.Text = math.floor(math.clamp(ratio, 0, 1) * 100) .. " %"
		Kit.setBar(ui.goalFill, ratio)
		local grad = ui.goalFill:FindFirstChildOfClass("UIGradient")
		if grad then
			grad.Color = ColorSequence.new(def.accentColor:Lerp(PAL.Night, 0.35), def.accentColor)
		end
	else
		ui.goalLabel.Text = "Alle Ziele"
		ui.goalName.Text = "in Reichweite"
		ui.goalName.TextColor3 = PAL.GoldBright
		ui.goalPct.Text = "100 %"
		Kit.setBar(ui.goalFill, 1)
	end

	-- Hinweise auf der Navigation
	local eggs = 0
	for _, n in state.eggs do
		eggs += n
	end
	local openDaily = false
	for _, q in state.daily do
		if not q.done then
			openDaily = true
		end
	end
	ui.nav.Collection.dot.Visible = eggs > 0
	ui.nav.Quests.dot.Visible = openDaily
	ui.nav.Shop.dot.Visible = state.purchases ~= nil and not state.purchases.StarterPack and Shop.ProductByKey.StarterPack.id ~= 0 and state.tutorial == nil
	local cheapest = math.huge
	for _, def in Config.Upgrades do
		local lvl = state.upgrades[def.id] or 0
		if lvl < def.max then
			cheapest = math.min(cheapest, Config.UpgradeCost(def, lvl))
		end
	end
	ui.nav.Base.dot.Visible = state.coins >= cheapest

	-- Event
	if state.event then
		ui.event.Visible = true
		ui.eventText.Text = state.event.name .. " · noch " .. Kit.formatTime(state.event.endsIn)
	else
		ui.event.Visible = false
	end
	-- Auftrag
	if state.tutorial then
		ui.objTitle.Text = string.format("Erste Schritte %d / %d", state.tutorial.step, state.tutorial.total)
		ui.objText.Text = clean(state.tutorial.text)
		Kit.setBar(ui.objFill, (state.tutorial.step - 1) / state.tutorial.total)
		ui.skip.Visible = true
	elseif state.mission then
		ui.objTitle.Text = string.format("Auftrag %d / %d", state.mission.index, state.mission.total)
		ui.objText.Text = Quests.Missions[state.mission.index].text .. string.format("  ·  %s / %s", fmt(state.mission.progress), fmt(state.mission.amount))
		Kit.setBar(ui.objFill, state.mission.progress / state.mission.amount)
		ui.skip.Visible = false
	else
		ui.objTitle.Text = "Alle Aufträge erfüllt"
		ui.objText.Text = "Jage Secret-Kreaturen und erfülle Wochenaufgaben."
		Kit.setBar(ui.objFill, 1)
		ui.skip.Visible = false
	end
	-- Verstärker als kleine Marken
	local parts = {}
	for kind, seconds in state.boosts do
		local b = Shop.Boosts[kind]
		if b then
			table.insert(parts, { kind = kind, text = b.name .. " " .. Kit.formatTime(seconds) })
		end
	end
	table.sort(parts, function(a, b)
		return a.kind < b.kind
	end)
	local boostKey = ""
	for _, p in parts do
		boostKey ..= p.text
	end
	if boostKey ~= lastBoostKey then
		lastBoostKey = boostKey
		for _, c in ui.boosts:GetChildren() do
			if c:IsA("Frame") then
				c:Destroy()
			end
		end
		for _, p in parts do
			chip(ui.boosts, p.text, if p.kind == "coins" then PAL.Gold elseif p.kind == "snow" then PAL.Cyan else PAL.Aurora)
		end
	end
	ui.boosts.Visible = #parts > 0

	-- Unten
	local ctxName = context()
	if ctxName ~= ui.actionKey then
		ui.actionKey = ctxName
		buildActions(ctxName)
	end
	if ui.vaultButton and ui.vaultButton.Parent then
		ui.vaultButton.Text = "TRESOR LEEREN · " .. fmt(state.vault)
		Kit.tone(ui.vaultButton, PAL.Gold, if state.vault >= 1 then "filled" else "muted")
	end
	if ui.launchButton and ui.launchButton.Parent then
		ui.launchButton.Text = if reach then "STARTEN" else "MEHR SCHNEE NÖTIG"
		Kit.tone(ui.launchButton, PAL.Cyan, if reach then "filled" else "muted")
	end
	ui.hintText.Text = contextHint(ctxName)
	ui.pad.Visible = ctxName == "planet"
	ui.hint.Position = if ui.pad.Visible then ui.hintCombat else ui.hintNormal
	local weapon = Weapons.ById[state.equippedWeapon] or Weapons.ById[Weapons.Default]
	ui.abilityName.Text = string.upper(weapon.special.name)

	if currentWindow then
		for _, fn in windows[currentWindow].updaters do
			fn()
		end
	end
end

----------------------------------------------------------------------
-- Inszenierung: Start, Flug, Ankunft
----------------------------------------------------------------------
local streakConn: RBXScriptConnection? = nil
local function speedStreaks(duration: number)
	if not ui.overlay then
		return
	end
	local holder = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 51, Parent = ui.overlay })
	local lines = {}
	for i = 1, 26 do
		local l = new("Frame", { AnchorPoint = Vector2.new(0, 0.5), BackgroundColor3 = if i % 4 == 0 then PAL.Cyan else PAL.Ice, BorderSizePixel = 0, ZIndex = 51, Parent = holder }, { new("UIGradient", { Transparency = NumberSequence.new(1, 0.2) }) })
		lines[i] = { frame = l, angle = math.random() * math.pi * 2, t = math.random(), speed = 0.8 + math.random() * 0.9 }
	end
	local untilT = os.clock() + duration
	if streakConn then
		streakConn:Disconnect()
	end
	streakConn = RunService.RenderStepped:Connect(function(dt)
		if os.clock() > untilT then
			if streakConn then
				streakConn:Disconnect()
				streakConn = nil
			end
			holder:Destroy()
			return
		end
		for _, s in lines do
			s.t += dt * s.speed
			if s.t > 1 then
				s.t = 0
				s.angle = math.random() * math.pi * 2
			end
			local r = 0.12 + s.t * 0.7
			s.frame.Position = UDim2.fromScale(0.5 + math.cos(s.angle) * r * 0.6, 0.5 + math.sin(s.angle) * r)
			s.frame.Size = UDim2.new(0, px(40 + s.t * 160), 0, 1 + math.floor(s.t * 2))
			s.frame.Rotation = math.deg(s.angle)
			s.frame.BackgroundTransparency = 1 - s.t * 0.8
		end
	end)
end

local function arrivalTitle(index: number, discovered: boolean)
	local def = Config.Planets[index]
	letterbox(true)
	banner(def.name, def.accentColor, (if discovered then "Neuer Planet entdeckt · " else "") .. def.epithet, 3)
	if discovered then
		sparkleBurst({ def.accentColor, PAL.Ice, PAL.GoldBright }, 36)
		playSound("levelup")
	end
	task.delay(3.1, function()
		letterbox(false)
	end)
end

----------------------------------------------------------------------
-- Ereignisse vom Server
----------------------------------------------------------------------
local lastPlanet = -1
local lastTier: number? = nil
local pendingDiscover: number? = nil

local function myBall(): BasePart?
	local folder = workspace:FindFirstChild("Snowballs")
	local root = getRoot()
	if not folder or not root then
		return nil
	end
	local best, bestD = nil, 40
	for _, b in folder:GetChildren() do
		if b:IsA("BasePart") then
			local d = (b.Position - root.Position).Magnitude - b.Size.X / 2
			if d < bestD then
				best, bestD = b, d
			end
		end
	end
	return best
end

R.State.OnClientEvent:Connect(function(newState)
	local prev = state
	state = newState
	if lastPlanet ~= -1 and state.planet ~= lastPlanet and state.planet > 0 then
		arrivalTitle(state.planet, pendingDiscover == state.planet)
		pendingDiscover = nil
	end
	lastPlanet = state.planet
	-- Wachstumsstufe des Schneeballs: sichtbare Verwandlung
	local tier = Config.BallTier(state.snow)
	if lastTier and prev and tier > lastTier and state.planet == 0 then
		local ball = myBall()
		local def = Config.BallTiers[tier]
		if ball then
			Effects.Tier(ball.Position, ball.Size.X)
		end
		banner(def.name, PAL.Cyan, "Wachstumsstufe " .. ROMAN[tier], 2)
		playSound("tier")
		shake(0.25, 0.4)
	end
	lastTier = tier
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
	if name == "golden" then
		vignette(PAL.GoldBright, 0.45, 0.7)
		banner("Goldene Flocke", PAL.GoldBright, "×" .. Config.GoldenFlakeMult .. " Schnee", 1.4)
	elseif name == "upgrade" then
		vignette(PAL.Aurora, 0.2, 0.5)
	end
end)

R.FX.OnClientEvent:Connect(function(fx: any)
	if fx.kind == "upgrade" then
		local root = getRoot()
		if root then
			Effects.Ring(root.Position - Vector3.new(0, 2.5, 0), 9, PAL.Aurora, 0.5)
			Effects.Ring(root.Position - Vector3.new(0, 2.4, 0), 5, PAL.Ice, 0.4)
			Effects.Burst("magic", root.Position, 25)
		end
		return
	end
	Effects.Play(fx, worldPopup)
	if fx.kind == "shock" or fx.kind == "quake" or fx.kind == "bossSpawn" then
		shake(0.35, 0.8)
	end
end)

R.Hit.OnClientEvent:Connect(function(_amount: number, knock: Vector3?)
	vignette(PAL.Red, 0.5, 0.45)
	shake(0.2, 0.45)
	playSound("hit")
	if knock and knock.Magnitude > 1 then
		push(knock, 0.15)
	end
end)

R.Capture.OnClientEvent:Connect(function(monsterId: string, isNew: boolean)
	revealCreature(monsterId, "Gefangen", isNew)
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
			banner(def.name, def.color, if def.source == "drop" then "Legendäre Beute" else "Neue Waffe", 2.6)
			flash(def.color, 0.35)
			if def.source == "drop" then
				sparkleBurst({ def.color, PAL.GoldBright, PAL.Ice }, 40)
			end
		end
	end
end)

R.Banner.OnClientEvent:Connect(function(text: string, color: Color3)
	banner(text, color)
end)

R.LevelUp.OnClientEvent:Connect(function(level: number, coins: number)
	banner("Stufe " .. level, PAL.GoldBright, "Belohnung · " .. fmt(coins) .. " Münzen", 2)
	playSound("levelup")
	local root = getRoot()
	if root then
		Effects.Ring(root.Position - Vector3.new(0, 2.5, 0), 14, PAL.GoldBright, 0.7)
		Effects.Burst("magic", root.Position, 50)
	end
end)

R.Discover.OnClientEvent:Connect(function(index: number)
	-- Die Ankunft zeigt den Titel; hier merken, dass es eine Entdeckung war
	pendingDiscover = index
	if state and state.planet == index then
		arrivalTitle(index, true)
		pendingDiscover = nil
	end
end)

R.Combo.OnClientEvent:Connect(function(index: number, length: number, finisher: boolean)
	if not ui.combo then
		return
	end
	if finisher then
		ui.combo.Text = "FINISHER"
		ui.combo.TextColor3 = PAL.GoldBright
	else
		ui.combo.Text = string.rep("◆ ", index) .. string.rep("◇ ", length - index)
		ui.combo.TextColor3 = PAL.Ice
	end
end)

R.AbilityState.OnClientEvent:Connect(function(cooldown: number)
	abilityCooldown = cooldown
	abilityReadyAt = os.clock() + cooldown
end)

R.Login.OnClientEvent:Connect(function(streak: number, _index: number)
	banner("Winternacht " .. streak, PAL.GoldBright, "Deine Login-Serie wächst", 2)
end)

R.Offer.OnClientEvent:Connect(function(_key: string)
	task.delay(1, function()
		if not revealing then
			openWindow("Shop", "Angebote")
		end
	end)
end)

R.LaunchFX.OnClientEvent:Connect(function(planetName: string, duration: number, _index: number?)
	closeWindows()
	flash(PAL.Ice, 0.9)
	letterbox(true)
	speedStreaks(duration)
	banner("Kurs: " .. planetName, PAL.Ice, "Start bestätigt", duration * 0.5)
	shake(duration, 0.55)
	TweenService:Create(camera, TweenInfo.new(0.8, Enum.EasingStyle.Quad), { FieldOfView = 98 }):Play()
	task.delay(duration, function()
		TweenService:Create(camera, TweenInfo.new(0.9, Enum.EasingStyle.Quint), { FieldOfView = 70 }):Play()
		flash(PAL.Ice, 0.6)
		task.delay(0.4, function()
			if not state or state.planet == 0 then
				letterbox(false)
			end
		end)
	end)
end)

----------------------------------------------------------------------
-- Umgebung: Licht je Ort, Polarlicht, Schneefall, lebendige Welt
----------------------------------------------------------------------
local currentEnv = ""
local function setEnvironment(planetIndex: number)
	local key = tostring(planetIndex)
	if key == currentEnv then
		return
	end
	currentEnv = key
	local look = if planetIndex > 0 then Config.Planets[planetIndex].look elseif planetIndex < 0 then nil else Config.EarthLook
	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
	local cc = Lighting:FindFirstChildOfClass("ColorCorrectionEffect")
	local info = TweenInfo.new(1.6, Enum.EasingStyle.Sine)
	if look then
		TweenService:Create(Lighting, info, { ClockTime = look.clock, Brightness = look.brightness, Ambient = look.ambient, OutdoorAmbient = look.outdoor }):Play()
		if atmosphere then
			TweenService:Create(atmosphere, info, { Density = look.density, Color = look.atmos, Decay = look.decay, Haze = look.haze, Glare = look.glare }):Play()
		end
		if cc then
			TweenService:Create(cc, info, { TintColor = look.tint }):Play()
		end
	else
		-- im All: klare, dunkle Sicht auf die Sterne
		TweenService:Create(Lighting, info, { ClockTime = 0, Brightness = 1.5, Ambient = Color3.fromRGB(60, 70, 110), OutdoorAmbient = Color3.fromRGB(80, 90, 140) }):Play()
		if atmosphere then
			TweenService:Create(atmosphere, info, { Density = 0, Haze = 0, Glare = 0 }):Play()
		end
	end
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

local snowAnchor = new("Part", { Name = "SnowfallAnchor", Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, Transparency = 1, Size = Vector3.new(160, 1, 160), Parent = workspace })
local snowfall = new("ParticleEmitter", {
	Texture = "rbxasset://textures/particles/sparkles_main.dds",
	Color = ColorSequence.new(PAL.Ice, Color3.fromRGB(190, 225, 255)),
	LightEmission = 0.5,
	Size = NumberSequence.new(0.3),
	Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.15, 0.15), NumberSequenceKeypoint.new(1, 0.3) }),
	Rate = if isTouch then 110 else 200,
	Lifetime = NumberRange.new(6, 9),
	Speed = NumberRange.new(5, 9),
	SpreadAngle = Vector2.new(15, 15),
	EmissionDirection = Enum.NormalId.Bottom,
	Acceleration = Vector3.new(2, -1, 1),
	Rotation = NumberRange.new(0, 360),
	RotSpeed = NumberRange.new(-60, 60),
	Parent = snowAnchor,
})

-- Lebendige Welt: Polarlicht wogt, Beschleuniger-Ringe pulsieren, Eissplitter schweben, Galerie-Kreaturen atmen
local living = { aurora = {} :: { BasePart }, rings = {} :: { BasePart }, floaters = {} :: { { part: BasePart, base: CFrame, phase: number } } }
task.spawn(function()
	local map = workspace:WaitForChild("Map", 30)
	if not map then
		return
	end
	local earth = map:WaitForChild("Earth", 30)
	if earth then
		for _, name in { "Aurora", "Aurora2" } do
			local f = earth:WaitForChild(name, 10)
			if f then
				for _, p in f:GetChildren() do
					if p:IsA("BasePart") then
						table.insert(living.aurora, p)
					end
				end
			end
		end
		local rings = earth:WaitForChild("LaunchRings", 10)
		if rings then
			for _, p in rings:GetChildren() do
				if p:IsA("BasePart") then
					table.insert(living.rings, p)
				end
			end
		end
	end
	local planet1 = map:WaitForChild("Planet_1", 30)
	local floaters = planet1 and planet1:WaitForChild("Floaters", 10)
	if floaters then
		for _, p in floaters:GetChildren() do
			if p:IsA("BasePart") then
				table.insert(living.floaters, { part = p, base = p.CFrame, phase = math.random() * 6 })
			end
		end
	end
end)

local envAcc, livingAcc = 0, 0
RunService.RenderStepped:Connect(function(dt)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = getRoot()
	local now = os.clock()

	snowAnchor.CFrame = CFrame.new(camera.CFrame.Position + Vector3.new(0, 40, 0))

	if humanoid then
		if now < shakeUntil then
			humanoid.CameraOffset = Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * shakeStrength
		elseif humanoid.CameraOffset ~= Vector3.zero then
			humanoid.CameraOffset = Vector3.zero
			shakeStrength = 0
		end
	end

	if ui.abilityShade then
		local left = abilityReadyAt - now
		if left > 0 then
			ui.abilityShade.Size = UDim2.fromScale(1, math.clamp(left / abilityCooldown, 0, 1))
			ui.abilityTime.Text = tostring(math.ceil(left))
		else
			ui.abilityShade.Size = UDim2.fromScale(1, 0)
			ui.abilityTime.Text = ""
		end
	end

	-- lebendige Welt (10 × pro Sekunde reicht für ruhige Bewegungen)
	livingAcc += dt
	if livingAcc >= 0.1 then
		livingAcc = 0
		local camPos = camera.CFrame.Position
		if camPos.Y < 600 then
			for i, p in living.aurora do
				p.Transparency = 0.8 + 0.1 * math.sin(now * 0.5 + (p:GetAttribute("Phase") or i))
			end
			for i, p in living.rings do
				p.Transparency = 0.2 + 0.35 * (0.5 + 0.5 * math.sin(now * 3 - i * 0.04))
			end
		end
		if #living.floaters > 0 and (camPos - living.floaters[1].base.Position).Magnitude < 500 then
			for _, f in living.floaters do
				f.part.CFrame = f.base * CFrame.new(0, math.sin(now * 0.8 + f.phase) * 1.5, 0) * CFrame.Angles(0, now * 0.4 + f.phase, 0)
			end
		end
		for _, model in CollectionService:GetTagged("GalleryDisplay") do
			local base = model:GetAttribute("BaseCF")
			if model:IsA("Model") and typeof(base) == "CFrame" and (base.Position - camPos).Magnitude < 150 then
				local style = model:GetAttribute("Style")
				local phase = base.Position.X * 0.13
				local floaty = style == "wraith" or style == "witch"
				local lift = if floaty then 0.8 + math.sin(now * 1.6 + phase) * 0.5 else math.max(0, math.sin(now * 1.8 + phase)) * 0.12
				local sway = math.sin(now * 0.7 + phase) * 0.12
				model:PivotTo(base * CFrame.new(0, lift, 0) * CFrame.Angles(0, sway, 0))
			end
		end
	end

	envAcc += dt
	if envAcc < 0.25 or not root or not humanoid then
		return
	end
	envAcc = 0
	local onPlanet = state ~= nil and state.planet > 0
	local inSpace = root.Position.Y > 500 and not onPlanet
	snowfall.Enabled = not inSpace and (not onPlanet or state.planet == 1)
	setEnvironment(if onPlanet then state.planet elseif inSpace then -1 else 0)

	-- Kamera weiter weg, wenn der Schneeball groß ist
	local minZoom = 0.5
	if state and state.snow > 0 and root.Position.Y < 300 then
		minZoom = math.clamp(Config.BallDiameter(state.snow) * 2.4 + 8, 0.5, 70)
	end
	if player.CameraMinZoomDistance ~= minZoom then
		player.CameraMinZoomDistance = minZoom
	end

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

	-- Waffe automatisch in die Hand auf Planeten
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

	if state then
		if context() ~= ui.actionKey then
			refresh()
		end
		updateGuide(if state.tutorial then state.tutorial.target else nil)
	end
end)

-- Tastatur am PC
local KEYS = { [Enum.KeyCode.B] = "Base", [Enum.KeyCode.P] = "Planets", [Enum.KeyCode.C] = "Collection", [Enum.KeyCode.G] = "Collection", [Enum.KeyCode.J] = "Quests", [Enum.KeyCode.V] = "Weapons", [Enum.KeyCode.N] = "Shop" }
UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	local key = input.KeyCode
	if key == Enum.KeyCode.F then
		useAbility()
	elseif key == Enum.KeyCode.Q then
		dodge()
	elseif KEYS[key] then
		openWindow(KEYS[key], if key == Enum.KeyCode.G then "Eier" else nil)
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
