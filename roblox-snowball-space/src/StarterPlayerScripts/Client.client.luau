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
local Cameras = require(Shared:WaitForChild("Cameras"))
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
	focus = { "rbxasset://sounds/clickfast.wav", 0.6, 0.5 },
	shutter = { "rbxasset://sounds/snap.wav", 0.9, 0.9 },
	flash = { "rbxasset://sounds/electronicpingshort.wav", 2.2, 0.8 },
	scream = { "rbxasset://sounds/HalloweenGhost.wav", 1.4, 1 },
	growl = { "rbxasset://sounds/HalloweenGhost.wav", 0.55, 0.7 },
	bank = { "rbxasset://sounds/victory.wav", 0.8, 0.6 },
	page = { "rbxasset://sounds/swoosh.wav", 0.6, 0.6 },
	dig = { "rbxasset://sounds/hit.wav", 0.7, 0.35 },
	ore = { "rbxasset://sounds/electronicpingshort.wav", 1.1, 0.5 },
	hurt = { "rbxasset://sounds/hit.wav", 0.55, 0.7 },
	kill = { "rbxasset://sounds/swoosh.wav", 0.8, 0.7 },
	slash = { "rbxasset://sounds/swordlunge.wav", 1.15, 0.45 },
	forge = { "rbxasset://sounds/hit.wav", 1.5, 0.8 },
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

-- reach = der nächste Riss, falls Scherben und Level reichen; nextIndex = der nächste verschlossene Riss
local function nextPlanetInfo(): (number?, number?)
	local nextIndex = if state.maxPlanet < #Config.Planets then state.maxPlanet + 1 else nil
	local reach = if nextIndex and not state.gateMissing then nextIndex else nil
	return reach, nextIndex
end

local function shards(): number
	return if state and state.ores then state.ores.shard or 0 else 0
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
local function revealCreature(monsterId: string, headline: string, isNew: boolean, mut: string?)
	if not ui.overlay then
		return
	end
	local def = Config.Enemies[monsterId]
	local mdef = mut and Config.MutationById[mut]
	local color = if mdef then mdef.color else rarityColor(def.rarity)
	local rank = rarityRank(def.rarity)
	local grand = rank >= Config.RarityOrder.Legendary or (mdef ~= nil and mdef.mult >= 5)
	revealing = true
	local layer = new("TextButton", { Text = "", AutoButtonColor = false, Size = UDim2.fromScale(1, 1), BackgroundColor3 = PAL.Void, BackgroundTransparency = 1, ZIndex = 70, Parent = ui.overlay })
	TweenService:Create(layer, M.Normal, { BackgroundTransparency = if grand then 0.25 else 0.45 }):Play()
	if rank >= Config.RarityOrder.Rare or mdef then
		rays(layer, color, 70)
	end
	local card = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.48), Size = Kit.size(420, 420), BackgroundTransparency = 1, ZIndex = 71, Parent = layer })
	Kit.label({ Text = headline, Size = UDim2.new(1, 0, 0, px(18)), TextColor3 = PAL.Frost, MaxText = 14, ZIndex = 72, Parent = card })
	local vp = Kit.viewport({ Position = UDim2.fromOffset(px(60), px(24)), Size = Kit.size(300, 250), ZIndex = 72, Parent = card })
	Preview.monster(vp, monsterId, true, mut)
	local name = Kit.display({ Text = Config.MutatedName(monsterId, mut), Position = UDim2.fromOffset(0, px(276)), Size = UDim2.new(1, 0, 0, px(50)), TextColor3 = if grand then color else PAL.Ice, MaxText = 44, ZIndex = 72, Parent = card })
	local tagRow = new("Frame", { Position = UDim2.fromOffset(0, px(330)), Size = UDim2.new(1, 0, 0, px(18)), BackgroundTransparency = 1, ZIndex = 72, Parent = card })
	Kit.label({ Text = def.rarity .. (if def.boss then " · Wächter" else "") .. (if mdef then " · MUTATION ×" .. tostring(mdef.mult) else ""), Size = UDim2.fromScale(1, 1), TextColor3 = color, MaxText = 14, ZIndex = 72, Parent = tagRow })
	Kit.diamond(tagRow, 6, color, { Position = UDim2.new(0.5, -px(90), 0.5, 0), ZIndex = 72 })
	Kit.diamond(tagRow, 6, color, { Position = UDim2.new(0.5, px(90), 0.5, 0), ZIndex = 72 })
	Kit.text({ Text = "+" .. fmt(def.income * Config.MutationMult(mut)) .. " Münzen pro Sekunde in deiner Scheune", Position = UDim2.fromOffset(0, px(356)), Size = UDim2.new(1, 0, 0, px(20)), TextColor3 = PAL.Gold, MaxText = 15, ZIndex = 72, Parent = card })
	if isNew then
		Kit.label({ Text = "Neu im Fotoalbum", Position = UDim2.fromOffset(0, px(384)), Size = UDim2.new(1, 0, 0, px(16)), TextColor3 = PAL.Aurora, MaxText = 12, ZIndex = 72, Parent = card })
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
local function hatchAnimation(eggId: string, monsterId: string, isNew: boolean, mut: string?)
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
		revealCreature(monsterId, egg.name, isNew, mut)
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
-- Kamera: scharfstellen und blitzen (der Server prüft alles noch einmal)
----------------------------------------------------------------------
local abilityReadyAt = 0
local abilityCooldown = Config.Photo.emergencyCooldown
local focusing = false
local holdAttack, holdDig = false, false
local nextAttackAt, nextDigAt = 0, 0
local focusTarget: Model? = nil
local focusProgress = 0
local monstersFolder: Instance? = nil

local function myCamera(): any
	return Cameras.ById[if state then state.equippedCamera else Cameras.Default] or Cameras.ById[Cameras.Default]
end

local function photoRange(): number
	return Config.PhotoRange(if state then state.upgrades.flash or 0 else 0, myCamera().range)
end

local function inMine(): boolean
	return state ~= nil and (state.mineLevel or 0) > 0
end

-- überall, wo Monster leben: Dimensionen und die Höhlen der Mine
local function inDimension(): boolean
	return state ~= nil and (state.planet > 0 or inMine())
end

-- Werkzeug in die Hand nehmen: "camera" | "weapon" | "pick"
local manualToolUntil = 0
local function equipKind(kind: string)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not character or not humanoid then
		return
	end
	local attr = if kind == "camera" then "CameraId" elseif kind == "weapon" then "WeaponId" else "Pickaxe"
	local held = character:FindFirstChildOfClass("Tool")
	if held and held:GetAttribute(attr) then
		return
	end
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not backpack then
		return
	end
	for _, tool in backpack:GetChildren() do
		if tool:IsA("Tool") and tool:GetAttribute(attr) then
			humanoid:EquipTool(tool)
			return
		end
	end
end

local function blackHoleActive(): boolean
	return workspace:GetAttribute("BlackHoleActive") == true
end

-- gleiche Regel wie auf dem Server: im Blickkegel, in Reichweite, freie Sicht, noch nicht fotografiert
local function findPhotoTarget(): Model?
	local root = getRoot()
	monstersFolder = monstersFolder or workspace:FindFirstChild("Monsters")
	if not root or not monstersFolder then
		return nil
	end
	local head = root.Position + Vector3.new(0, 1.5, 0)
	local dir = camera.CFrame.LookVector
	local range = photoRange()
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local exclude: { Instance } = { monstersFolder :: Instance }
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(exclude, p.Character)
		end
	end
	params.FilterDescendantsInstances = exclude
	local best, bestScore = nil, -1
	for _, model in (monstersFolder :: Instance):GetChildren() do
		if not model:IsA("Model") or model:GetAttribute("State") ~= "idle" or not model.PrimaryPart then
			continue
		end
		local height = model:GetAttribute("Height") or 6
		local center = model:GetPivot().Position + Vector3.new(0, height * 0.55, 0)
		local to = center - head
		local dist = to.Magnitude
		if dist > range + height * 0.3 then
			continue
		end
		local dot = dir:Dot(to.Unit)
		if dot < Config.Photo.coneDot then
			continue
		end
		local hit = workspace:Raycast(head, to, params)
		if hit and (hit.Position - head).Magnitude < dist - height * 0.4 - 1 then
			continue
		end
		local score = dot - dist / (range * 4)
		if score > bestScore then
			best, bestScore = model, score
		end
	end
	return best
end

local function startFocus()
	if focusing then
		return
	end
	if not (inDimension() or blackHoleActive()) then
		return
	end
	manualToolUntil = os.clock() + 4
	equipKind("camera")
	focusing = true
	focusTarget = nil
	focusProgress = 0
	R.Focus:FireServer(true)
	playSound("focus")
end

local function stopFocus()
	if not focusing then
		return
	end
	focusing = false
	focusTarget = nil
	focusProgress = 0
	R.Focus:FireServer(false)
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
			-- Das Pionier-Paket hat eine eigene Bühne: Kamera und Skin in 3D, Inhalt klar benannt
			local hero = card(w.content, { Size = UDim2.new(1, 0, 0, px(250)), LayoutOrder = 1, BackgroundColor3 = Color3.fromRGB(30, 18, 26) }, PAL.Gold)
			Kit.cornerMarks(hero, PAL.Gold, 16)
			new("Frame", { Size = UDim2.new(0.42, 0, 1, 0), BackgroundColor3 = PAL.Gold, BackgroundTransparency = 0.9, BorderSizePixel = 0, ZIndex = 31, Parent = hero }, { new("UIGradient", { Transparency = NumberSequence.new(0.3, 1) }) })
			local g = starter.grant
			local weaponVp = Kit.viewport({ Size = UDim2.new(0.42, 0, 0.86, 0), Position = UDim2.fromScale(0, 0.02), ZIndex = 32, Parent = hero })
			Preview.camera(weaponVp, g.camera)
			local spearVp = Kit.viewport({ AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, px(10), 1, -px(10)), Size = Kit.size(90, 90), ZIndex = 33, Parent = hero })
			Preview.pick(spearVp, g.pick)
			local right = new("Frame", { Position = UDim2.fromScale(0.44, 0), Size = UDim2.new(0.56, -px(16), 1, 0), BackgroundTransparency = 1, ZIndex = 32, Parent = hero })
			Kit.label({ Text = "Einmalig · nur einmal pro Spieler", Position = UDim2.fromOffset(0, px(16)), Size = UDim2.new(1, 0, 0, px(13)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = PAL.Gold, ZIndex = 33, Parent = right })
			Kit.display({ Text = "Pionier-Paket", Position = UDim2.fromOffset(0, px(30)), Size = UDim2.new(1, 0, 0, px(38)), TextXAlignment = Enum.TextXAlignment.Left, MaxText = 34, ZIndex = 33, Parent = right })
			local items = {
				{ Cameras.ById[g.camera].name, "schneller scharf, längerer Blitz" },
				{ Config.PickById[g.pick].name, "gräbt sofort durch den Schiefer" },
				{ Config.WeaponById[g.weapon].name, "sofort kampfbereit" },
				{ "Premium-Ei", "Chance auf Legendary, Mythic, Secret" },
				{ fmt(g.coins) .. " Münzen", "für deine ersten Upgrades" },
				{ "2× Münzen", g.boost.minutes .. " Minuten" },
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
		for i, key in { "ShardPack", "OreCrate", "CoinSack", "PremiumEgg", "PremiumEgg3", "BoostSnow", "BoostCoins", "BoostLuck" } do
			local p = Shop.ProductByKey[key]
			local c = card(gridFrame, { LayoutOrder = i }, PAL.Gold)
			if p.grant.eggs then
				local vp = Kit.viewport({ Position = UDim2.fromOffset(0, px(6)), Size = UDim2.new(1, 0, 0, px(92)), ZIndex = 32, Parent = c })
				Preview.egg(vp, "premium")
			else
				local glyph = if p.grant.boost then (({ coins = "coin", snow = "hammer", luck = "star" })[p.grant.boost.kind] or "star")
					elseif p.grant.ores then "star" elseif p.grant.oreCrate then "hammer" else "coin"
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
		local glyphs = { FastDig = "hammer", BigBag = "base", DoubleCoins = "coin", DoubleSnow = "power", ExtraFilm = "bolt", VIP = "star", ExtraStorage = "base", AutoCollect = "power", LuckyHatch = "egg" }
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
	end
end

----------------------------------------------------------------------
-- Bestiarium (Sammlung) und Eier
----------------------------------------------------------------------
local function renderCollection(w: Window)
	if w.tab == "Monster" then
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
			local mutLine = ""
			local muts = state and state.mutants and state.mutants[id]
			if muts then
				local ml = {}
				for _, m in Config.Mutations do
					if (muts[m.id] or 0) > 0 then
						table.insert(ml, m.name .. " ×" .. muts[m.id])
					end
				end
				if #ml > 0 then
					mutLine = "  ·  " .. table.concat(ml, ", ")
				end
			end
			local info = if seen
				then string.format("%s / s%s%s\n%s", fmt(def.income), if count > 0 then "  ·  ×" .. count else "", mutLine, def.lore)
				else "Gesichtet: " .. def.location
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
			summary.Text = string.upper(string.format("Im Album %d / %d   ·   Arten %d   ·   Podeste %d / %d", discovered, #monsterOrder, owned, math.min(used, state.slots), state.slots))
		end)
	elseif w.tab == "Glück" then
		local giftHead = heading(w, "Glücksboxen", 0, "Gratis: Spielzeit-Geschenk, Erzbrocken, besiegte Monster und Wächter. Oder im Shop kaufen.")
		local giftLabel = Kit.label({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -px(4), 0, 0), Size = Kit.size(260, 18), TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = PAL.GoldBright, MaxText = 12, ZIndex = 33, Parent = giftHead })
		local shopKey = { wood = "SilverBox3", silver = "SilverBox3", gold = "GoldBox", mythic = "MythicBox" }
		for i, boxId in Config.BoxOrder do
			local box = Config.Boxes[boxId]
			local r = card(w.content, { Size = UDim2.new(1, 0, 0, px(96)), LayoutOrder = i }, box.color)
			Kit.display({ Text = box.icon, Position = UDim2.fromOffset(px(12), px(14)), Size = Kit.size(64, 64), MaxText = 48, ZIndex = 32, Parent = r })
			local title = Kit.display({ Position = UDim2.fromOffset(px(88), px(10)), Size = UDim2.new(1, -px(330), 0, px(26)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = box.color, MaxText = 20, ZIndex = 32, Parent = r })
			local total = 0
			for _, l in box.loot do
				total += l.weight
			end
			local parts = {}
			for _, l in box.loot do
				local what = if l.jackpot then "JACKPOT"
					elseif l.box then Config.Boxes[l.box].name
					elseif l.egg then Config.Eggs[l.egg].name
					elseif l.planetEgg then l.planetEgg .. "× Dimensions-Ei"
					elseif l.boost then "Boost " .. l.boost.minutes .. " Min"
					elseif l.ores then "Erz"
					else "Münzen"
				table.insert(parts, string.format("%s %d %%", what, math.floor(l.weight / total * 100 + 0.5)))
			end
			Kit.text({ Text = table.concat(parts, " · "), Position = UDim2.fromOffset(px(88), px(40)), Size = UDim2.new(1, -px(330), 0, px(48)), TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, TextColor3 = PAL.Frost, MaxText = 12, ZIndex = 32, Parent = r }).TextWrapped = true
			local open = Kit.button({ AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -px(14), 0.5, -px(20)), Size = Kit.size(150, 36), ZIndex = 33, Parent = r }, box.color, function()
				if state and (state.boxes[boxId] or 0) > 0 then
					local ok, msg = R.OpenBox:InvokeServer(boxId)
					if not ok and msg then
						toast(msg, PAL.Red)
					end
				end
			end)
			local product = Shop.ProductByKey[shopKey[boxId]]
			local buy = Kit.button({ AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -px(14), 0.5, px(22)), Size = Kit.size(150, 30), ZIndex = 33, Parent = r }, PAL.Gold, function()
				if product and product.id ~= 0 then
					buyProduct(product)
				else
					openWindow("Shop", "Angebote")
				end
			end)
			buy.Text = if product then "KAUFEN · " .. product.name else "SHOP"
			Kit.tone(buy, PAL.Gold, "outline")
			onUpdate(w, function()
				if not state then
					return
				end
				local n = (state.boxes and state.boxes[boxId]) or 0
				title.Text = box.name .. (if n > 0 then "  ×" .. n else "")
				if n > 0 then
					open.Text = "ÖFFNEN"
					Kit.tone(open, box.color, "filled")
				else
					open.Text = "KEINE"
					Kit.tone(open, PAL.Frost, "muted")
				end
			end)
		end
		onUpdate(w, function()
			if state and state.giftIn then
				local m = math.max(1, math.ceil(state.giftIn / 60))
				giftLabel.Text = "Nächstes Gratis-Geschenk in " .. m .. " Min"
			end
		end)
		heading(w, "Mutationen", 10, "Jedes Monster kann mutiert erscheinen (auch aus Eiern). Mutierte Monster bringen in der Scheune mehr Münzen.")
		for i, m in Config.Mutations do
			local row = card(w.content, { Size = UDim2.new(1, 0, 0, px(34)), LayoutOrder = 10 + i }, m.color)
			Kit.display({ Text = m.name, Position = UDim2.fromOffset(px(14), px(4)), Size = UDim2.new(0.4, 0, 1, -px(8)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = m.color, MaxText = 18, ZIndex = 32, Parent = row })
			Kit.label({ Text = string.format("Chance 1 : %d", math.floor(1 / m.chance + 0.5)), Position = UDim2.fromScale(0.4, 0), Size = UDim2.new(0.3, 0, 1, 0), TextColor3 = PAL.Frost, MaxText = 12, ZIndex = 32, Parent = row })
			Kit.label({ Text = "×" .. tostring(m.mult) .. " Einkommen", Position = UDim2.fromScale(0.7, 0), Size = UDim2.new(0.3, -px(10), 1, 0), TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = PAL.GoldBright, MaxText = 12, ZIndex = 32, Parent = row })
		end
	else
		heading(w, "Eier", 0, "Aus Truhen, Quests, Glücksboxen und dem Spielzeit-Geschenk. Die Chancen sind exakt die des Servers.")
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
-- Die Risse (Dimensionen)
----------------------------------------------------------------------
local selectedPlanet = 1
local function renderPlanets(w: Window)
	-- Route: Frosthain → vier Dimensionen, als Kette von Rissen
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
		Kit.label({ Text = "Riss " .. ROMAN[index], Position = UDim2.fromOffset(0, px(16)), Size = UDim2.new(1, 0, 0, px(13)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = def.accentColor, ZIndex = 33, Parent = right })
		Kit.display({ Text = def.name, Position = UDim2.fromOffset(0, px(30)), Size = UDim2.new(1, 0, 0, px(36)), TextXAlignment = Enum.TextXAlignment.Left, MaxText = 32, ZIndex = 33, Parent = right })
		Kit.text({ Text = def.epithet, Font = Kit.FontDisplay, Position = UDim2.fromOffset(0, px(66)), Size = UDim2.new(1, 0, 0, px(20)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = PAL.Frost, MaxText = 16, ZIndex = 33, Parent = right })
		local names = {}
		for _, id in def.enemies do
			table.insert(names, Config.Enemies[id].name)
		end
		local facts = {
			{ "Öffnen", def.required .. " Rissscherben · ab Level " .. def.minLevel },
			{ "Monster", table.concat(names, ", ") },
			{ "Wächter", if def.boss then Config.Enemies[def.boss].name else "–" },
			{ "Fundstücke", def.chestName .. " · Tagesschatz · eine Tagebuchseite" },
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
			go.Text = if state.planet == index then "DU BIST HIER" else "DURCH DEN RISS"
			Kit.tone(go, def.accentColor, if state.planet == index then "muted" else "filled")
		else
			go.Text = string.format("%d/%d SCHERBEN · LV %d", math.min(shards(), def.required), def.required, def.minLevel)
			Kit.tone(go, PAL.Frost, "muted")
		end
	end
	-- Knoten
	local earthNode = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(nodes[1].x, nodes[1].y), Size = Kit.size(30, 30), BackgroundColor3 = Color3.fromRGB(60, 40, 26), ZIndex = 32, Parent = map }, { Kit.round(), Kit.stroke(PAL.Ice, 1, 0.3) })
	Kit.label({ Text = "Frosthain", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 1, px(4)), Size = Kit.size(80, 12), TextColor3 = PAL.Frost, ZIndex = 32, Parent = earthNode })
	for i, def in Config.Planets do
		local n = nodes[i + 1]
		local unlocked = state and state.maxPlanet >= i
		local sizeN = 34 + i * 4
		local node = new("TextButton", { Text = "", AutoButtonColor = false, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(n.x, n.y), Size = Kit.size(sizeN, sizeN), BackgroundColor3 = if unlocked then def.planetColor:Lerp(Color3.new(0, 0, 0), 0.4) else Color3.fromRGB(12, 12, 16), ZIndex = 32, Parent = map }, { Kit.round() })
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
-- Opas Tagebuch (Story & Aufträge)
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
	if w.tab == "Geschichte" then
		heading(w, "Die Nacht der Risse", 1, "Jedes Kapitel öffnet sich mit einem neuen Riss.")
		for i = 0, 5 do
			local story = Quests.Story[i]
			local unlocked = state ~= nil and (state.chapter or -1) >= i
			local c = card(w.content, { Size = UDim2.new(1, 0, 0, px(86)), LayoutOrder = 2 + i }, if unlocked then w.accent else nil)
			Kit.label({ Text = if i == 0 then "PROLOG" elseif i == 5 then "EPILOG" else "KAPITEL " .. ROMAN[i], Position = UDim2.fromOffset(px(16), px(10)), Size = UDim2.new(1, -px(32), 0, px(12)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = if unlocked then w.accent else PAL.Frost, ZIndex = 32, Parent = c })
			Kit.display({ Text = if unlocked then story.title else "???", Position = UDim2.fromOffset(px(16), px(24)), Size = UDim2.new(1, -px(32), 0, px(24)), TextXAlignment = Enum.TextXAlignment.Left, MaxText = 20, ZIndex = 32, Parent = c })
			Kit.text({ Text = if unlocked then story.text else "Noch nicht erlebt.", Position = UDim2.fromOffset(px(16), px(50)), Size = UDim2.new(1, -px(32), 0, px(32)), TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, TextColor3 = PAL.Frost, MaxText = 12, ZIndex = 32, Parent = c })
		end
		heading(w, "Tagebuchseiten", 10, "Opa hat sie in Frosthain und in jedem Riss versteckt. Sie leuchten schwach.")
		for i, page in Quests.Pages do
			local found = state ~= nil and state.pages ~= nil and state.pages[page.id] == true
			local c = card(w.content, { Size = UDim2.new(1, 0, 0, px(76)), LayoutOrder = 10 + i }, if found then PAL.Gold else nil)
			Kit.display({ Text = if found then page.title else "Seite " .. i .. " · verschollen", Position = UDim2.fromOffset(px(16), px(10)), Size = UDim2.new(1, -px(32), 0, px(22)), TextXAlignment = Enum.TextXAlignment.Left, MaxText = 18, ZIndex = 32, TextColor3 = if found then PAL.Ice else PAL.Frost, Parent = c })
			Kit.text({ Text = if found then page.text else (if page.where == 0 then "Irgendwo in Frosthain." else "Irgendwo in: " .. Config.Planets[page.where].name), Position = UDim2.fromOffset(px(16), px(34)), Size = UDim2.new(1, -px(32), 0, px(38)), TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, TextColor3 = PAL.Frost, MaxText = 12, ZIndex = 32, Parent = c })
		end
		return
	end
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
	heading(w, "Fotojagd", 20, "Endlos wiederholbar")
	questLine(w, 21, function()
		if not state then
			return nil
		end
		return { text = "Rette " .. state.bounty.amount .. " Fotos (" .. state.bounty.completed .. "× erfüllt)", reward = Quests.BountyReward(state.maxPlanet), progress = state.bounty.progress, amount = state.bounty.amount, done = false }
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
-- Kameras (Ausrüstung)
----------------------------------------------------------------------
local selectedCamera: string? = nil
local function renderCameras(w: Window)
	local holder = new("Frame", { Size = UDim2.new(1, 0, 0, px(380)), BackgroundTransparency = 1, LayoutOrder = 1, ZIndex = 31, Parent = w.content })
	local list = new("ScrollingFrame", { Size = UDim2.new(0.36, 0, 1, 0), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = px(3), ScrollBarImageColor3 = w.accent, AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), ZIndex = 31, Parent = holder }, { Kit.list(Enum.FillDirection.Vertical, 4), new("UIPadding", { PaddingRight = UDim.new(0, px(8)) }) })
	local detail = card(holder, { Position = UDim2.fromScale(0.38, 0), Size = UDim2.fromScale(0.62, 1) }, w.accent)
	local rows = {}
	local maxFocus, maxRange, maxFlash = 0, 0, 0
	for _, def in Cameras.List do
		maxFocus, maxRange, maxFlash = math.max(maxFocus, def.focus), math.max(maxRange, def.range), math.max(maxFlash, def.flash)
	end

	local function statBar(parent: Instance, y: number, labelText: string, ratio: number, valueText: string)
		Kit.label({ Text = labelText, Position = UDim2.fromOffset(px(16), y), Size = Kit.size(90, 12), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 33, MaxText = 10, Parent = parent })
		local fill = Kit.bar(parent, { Position = UDim2.new(0, px(110), 0, y + px(2)), Size = UDim2.new(1, -px(200), 0, px(8)), ZIndex = 33 }, w.accent, PAL.GoldBright)
		Kit.setBar(fill, ratio)
		Kit.label({ Text = valueText, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -px(16), 0, y), Size = Kit.size(76, 12), TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = PAL.Ice, ZIndex = 33, MaxText = 10, Parent = parent })
	end

	local function show(id: string)
		selectedCamera = id
		local def = Cameras.ById[id]
		detail:ClearAllChildren()
		Kit.corner(3).Parent = detail
		Kit.stroke(def.trim, 1, 0.35).Parent = detail
		for rid, row in rows do
			row.mark.Visible = rid == id
		end
		local vp = Kit.viewport({ Position = UDim2.fromOffset(0, px(4)), Size = UDim2.new(1, 0, 0, px(140)), ZIndex = 32, Parent = detail })
		Preview.camera(vp, id)
		Kit.display({ Text = def.name, Position = UDim2.fromOffset(px(16), px(146)), Size = UDim2.new(1, -px(32), 0, px(30)), TextXAlignment = Enum.TextXAlignment.Left, MaxText = 26, ZIndex = 33, Parent = detail })
		Kit.text({ Text = def.desc, Position = UDim2.fromOffset(px(16), px(176)), Size = UDim2.new(1, -px(32), 0, px(18)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = PAL.Frost, MaxText = 13, ZIndex = 33, Parent = detail })
		statBar(detail, px(204), "Fokus", def.focus / maxFocus, string.format("×%.2f", def.focus))
		statBar(detail, px(224), "Reichweite", def.range / maxRange, string.format("×%.2f", def.range))
		statBar(detail, px(244), "Blendzeit", def.flash / maxFlash, string.format("×%.2f", def.flash))
		Kit.text({ Text = def.strength, Position = UDim2.fromOffset(px(16), px(272)), Size = UDim2.new(1, -px(32), 0, px(32)), TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, TextColor3 = def.color, MaxText = 13, ZIndex = 33, Parent = detail })
		local action = Kit.button({ AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -px(16), 1, -px(12)), Size = Kit.size(200, 38), ZIndex = 34, Parent = detail }, def.trim, function()
			if not state then
				return
			end
			local fn = if state.cameras[id] then R.EquipCamera else R.BuyCamera
			local ok, msg = fn:InvokeServer(id)
			if msg then
				toast(msg, if ok then PAL.Aurora else PAL.Red)
			end
		end)
		onUpdate(w, function()
			if not state or selectedCamera ~= id or not action.Parent then
				return
			end
			if state.equippedCamera == id then
				action.Text = "IN DER HAND"
				Kit.tone(action, PAL.Aurora, "muted")
			elseif state.cameras[id] then
				action.Text = "NEHMEN"
				Kit.tone(action, def.trim, "filled")
			elseif def.source == "drop" then
				action.Text = "BEUTE DES LETZTEN WÄCHTERS"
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

	for i, def in Cameras.List do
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
			if state.equippedCamera == def.id then
				status.Text, status.TextColor3 = "IN DER HAND", PAL.Aurora
			elseif state.cameras[def.id] then
				status.Text, status.TextColor3 = "IM BESITZ", PAL.Ice
			elseif def.source == "drop" then
				status.Text, status.TextColor3 = "BEUTE", def.color
			elseif state.maxPlanet < def.requiresPlanet then
				status.Text, status.TextColor3 = "GESPERRT", PAL.Frost
			elseif def.source == "starter" then
				status.Text, status.TextColor3 = "PIONIER-PAKET", PAL.Gold
			else
				status.Text, status.TextColor3 = fmt(def.price) .. " MÜNZEN", PAL.Gold
			end
		end)
	end
	show(selectedCamera or (if state then state.equippedCamera else Cameras.Default))
end

----------------------------------------------------------------------
-- Ausrüstung: Schmiede (Waffen, Rüstung), Trophäen und Kameras
----------------------------------------------------------------------
local function nearForge(): boolean
	local root = getRoot()
	return root ~= nil and (root.Position - Config.ForgePosition).Magnitude <= 30
end

local function hexOf(c: Color3): string
	return string.format("#%02x%02x%02x", math.floor(c.R * 255), math.floor(c.G * 255), math.floor(c.B * 255))
end

-- Rezept als farbiger Text: grün = genug, rot = fehlt
local function recipeText(recipe: any): string
	local parts = {}
	for _, id in Config.OreOrder do
		local n = recipe.ores and recipe.ores[id]
		if n then
			local have = if state then state.ores[id] or 0 else 0
			table.insert(parts, string.format('<font color="%s">%d/%d %s</font>', if have >= n then "#8ff0b0" else "#ff8a8a", math.min(have, n), n, Config.Ores[id].name))
		end
	end
	for id, n in recipe.trophies or {} do
		local have = if state then state.trophies[id] or 0 else 0
		local t = Config.Trophies[id]
		table.insert(parts, string.format('<font color="%s">%d/%d %s</font>', if have >= n then "#8ff0b0" else "#ff8a8a", math.min(have, n), n, if t then t.name else id))
	end
	return if #parts > 0 then table.concat(parts, " · ") else "kostenlos"
end

local function recipeReady(recipe: any): boolean
	if not state then
		return false
	end
	for id, n in recipe.ores or {} do
		if (state.ores[id] or 0) < n then
			return false
		end
	end
	for id, n in recipe.trophies or {} do
		if (state.trophies[id] or 0) < n then
			return false
		end
	end
	return true
end

local function oreSummary(w: Window, order: number)
	local bar = card(w.content, { Size = UDim2.new(1, 0, 0, px(44)), LayoutOrder = order }, w.accent)
	local text = Kit.text({ Position = UDim2.fromOffset(px(14), px(6)), Size = UDim2.new(1, -px(28), 1, -px(12)), TextXAlignment = Enum.TextXAlignment.Left, RichText = true, MaxText = 14, ZIndex = 32, Parent = bar })
	text.Font = Kit.FontStrong
	onUpdate(w, function()
		if not state then
			return
		end
		local parts = {}
		for _, id in Config.OreOrder do
			local def = Config.Ores[id]
			table.insert(parts, string.format('<font color="%s">%s %s</font>', hexOf(def.color), fmt(state.ores[id] or 0), def.name))
		end
		local bagN = 0
		for _, v in (state.bag or {}) :: { [string]: number } do
			bagN += v
		end
		text.Text = table.concat(parts, "   ") .. (if bagN > 0 then string.format('   <font color="#ffd27a">· %d im Beutel (erst oben im Lager)</font>', bagN) else "") .. (if nearForge() then "" else '   <font color="#a0bede">· Schmieden nur am Amboss im Dorf</font>')
	end)
end

local function gearRow(w: Window, order: number, def: any, kind: string)
	local accent = if kind == "pick" then def.head else def.color
	local r = card(w.content, { Size = UDim2.new(1, 0, 0, px(96)), LayoutOrder = order }, accent)
	local vp = Kit.viewport({ Position = UDim2.fromOffset(px(4), px(4)), Size = Kit.size(88, 88), ZIndex = 32, Parent = r })
	if kind == "weapon" then
		Preview.weapon(vp, def.id)
	elseif kind == "pick" then
		Preview.pick(vp, def.id)
	else
		Kit.glyph("base", def.color, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = Kit.size(46, 46), ZIndex = 33, Parent = vp })
	end
	Kit.display({ Text = def.name, Position = UDim2.fromOffset(px(100), px(6)), Size = UDim2.new(1, -px(320), 0, px(24)), TextXAlignment = Enum.TextXAlignment.Left, MaxText = 20, ZIndex = 32, Parent = r })
	local function deepest(tier: number): string
		local name = Config.Mine.layers[1].name
		for _, layer in Config.Mine.layers do
			if layer.tier <= tier then
				name = layer.name
			end
		end
		return name
	end
	local stats = if kind == "weapon"
		then string.format("Schaden %d · Reichweite %d · %s", def.damage, def.range, if def.kind == "ranged" then (if def.splash then "Fernkampf, Fläche" else "Fernkampf") else (if def.arc < 0.25 then "Nahkampf, breit" else "Nahkampf"))
		elseif kind == "pick" then string.format("Stufe %d · Grabkraft %d · bis %s", def.tier, math.floor(def.power * 100 + 0.5), deepest(def.tier))
		else string.format("Schutz %d %% · +%d Leben", math.floor(def.defense * 100 + 0.5), def.hp)
	Kit.text({ Text = def.desc .. '  <font color="#ffd27a">' .. stats .. "</font>", RichText = true, Position = UDim2.fromOffset(px(100), px(32)), Size = UDim2.new(1, -px(320), 0, px(18)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = PAL.Frost, MaxText = 12, ZIndex = 32, Parent = r })
	local recipe = Kit.text({ RichText = true, Position = UDim2.fromOffset(px(100), px(56)), Size = UDim2.new(1, -px(320), 0, px(32)), TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, MaxText = 12, ZIndex = 32, Parent = r })
	local function ownedOf(): boolean
		if not state then
			return false
		end
		return (if kind == "weapon" then state.weapons[def.id] elseif kind == "pick" then (state.picks or {})[def.id] else state.armors[def.id]) == true
	end
	local function equippedOf(): boolean
		if not state then
			return false
		end
		return if kind == "weapon" then state.equippedWeapon == def.id elseif kind == "pick" then state.equippedPick == def.id else state.equippedArmor == def.id
	end
	local b = Kit.button({ AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -px(12), 0.5, 0), Size = Kit.size(200, 40), ZIndex = 33, Parent = r }, accent, function()
		if not state then
			return
		end
		local owned = ownedOf()
		local equipped = equippedOf()
		if equipped then
			if kind == "armor" then
				local ok, msg = R.Equip:InvokeServer("armor", "")
				toast(msg, if ok then PAL.Aurora else PAL.Red)
			end
			return
		end
		if owned then
			local ok, msg = R.Equip:InvokeServer(kind, def.id)
			toast(msg, if ok then PAL.Aurora else PAL.Red)
		elseif state.level < def.level then
			toast("Dafür brauchst du Level " .. def.level .. ". Besiege Monster und grabe Erz für XP.", PAL.Red)
		elseif not nearForge() then
			R.Teleport:FireServer("forge")
			toast("Ab zur Schmiede! Tippe dort noch einmal auf SCHMIEDEN.", PAL.Gold)
		else
			local ok, msg = R.Craft:InvokeServer(kind, def.id)
			toast(msg, if ok then PAL.Aurora else PAL.Red)
		end
	end)
	onUpdate(w, function()
		if not state then
			return
		end
		local owned = ownedOf()
		local equipped = equippedOf()
		recipe.Text = if owned then '<font color="#8ff0b0">Im Besitz</font>' else "Rezept: " .. recipeText(def.recipe) .. (if def.level > 1 then string.format('  <font color="%s">· ab Level %d</font>', if state.level >= def.level then "#8ff0b0" else "#ff8a8a", def.level) else "")
		if equipped then
			b.Text = if kind == "armor" then "ABLEGEN" else "IN DER HAND"
			Kit.tone(b, PAL.Aurora, "muted")
		elseif owned then
			b.Text = if kind == "armor" then "ANLEGEN" else "AUSRÜSTEN"
			Kit.tone(b, accent, "outline")
		elseif state.level < def.level then
			b.Text = "AB LEVEL " .. def.level
			Kit.tone(b, PAL.Frost, "muted")
		elseif recipeReady(def.recipe) then
			b.Text = if nearForge() then "SCHMIEDEN" else "ZUR SCHMIEDE"
			Kit.tone(b, PAL.Gold, "filled")
		else
			b.Text = "MATERIAL FEHLT"
			Kit.tone(b, PAL.Frost, "muted")
		end
	end)
end

local function renderGear(w: Window)
	if w.tab == "Kamera" then
		renderCameras(w)
		return
	end
	if w.tab == "Trophäen" then
		heading(w, "Trophäen", 1, "Jedes besiegte Monster kann seine Trophäe fallen lassen. Elite-Monster und Wächter immer – doppelt.")
		local gridFrame = grid(w, 170, 96, 2)
		local fromMonster: { [string]: string } = {}
		for id, def in Config.Enemies do
			if def.trophy then
				fromMonster[def.trophy] = def.name
			end
		end
		local ids = {}
		for id in Config.Trophies do
			table.insert(ids, id)
		end
		table.sort(ids)
		for i, id in ids do
			local t = Config.Trophies[id]
			local c = card(gridFrame, { LayoutOrder = i }, t.color)
			Kit.diamond(c, 16, t.color, { Position = UDim2.fromOffset(px(20), px(22)), ZIndex = 33 })
			Kit.display({ Text = t.name, Position = UDim2.fromOffset(px(38), px(8)), Size = UDim2.new(1, -px(44), 0, px(24)), TextXAlignment = Enum.TextXAlignment.Left, MaxText = 16, ZIndex = 32, Parent = c })
			Kit.label({ Text = "von " .. (fromMonster[id] or "?"), Position = UDim2.fromOffset(px(10), px(40)), Size = UDim2.new(1, -px(20), 0, px(12)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = PAL.Frost, MaxText = 9, ZIndex = 32, Parent = c })
			local count = Kit.value({ Position = UDim2.fromOffset(px(10), px(58)), Size = UDim2.new(1, -px(20), 0, px(26)), TextXAlignment = Enum.TextXAlignment.Left, MaxText = 20, ZIndex = 32, Parent = c })
			onUpdate(w, function()
				local n = if state then state.trophies[id] or 0 else 0
				count.Text = "× " .. n
				count.TextColor3 = if n > 0 then PAL.GoldBright else PAL.Frost
			end)
		end
		return
	end
	oreSummary(w, 1)
	if w.tab == "Spitzhacke" then
		heading(w, "Spitzhacken", 2, "Jede Schicht braucht eine bessere Spitzhacke. Die Zutaten findest du immer eine Schicht weiter oben.")
		for i, def in Config.Picks do
			gearRow(w, 2 + i, def, "pick")
		end
	elseif w.tab == "Rüstung" then
		heading(w, "Rüstungen", 2, "Rüstung fängt Treffer ab und gibt mehr Leben. Gebaut aus Erz und Trophäen.")
		for i, def in Config.Armors do
			gearRow(w, 2 + i, def, "armor")
		end
	else
		heading(w, "Waffen", 2, "Keine Schwerter – Speere, Keulen, Hämmer, Armbrust und Zauberstab. Gebaut aus Erz und Trophäen.")
		for i, def in Config.Weapons do
			gearRow(w, 2 + i, def, "weapon")
		end
	end
end

----------------------------------------------------------------------
-- Spukscheune (Basis): Einnahmen, Kasse und Ausbau
----------------------------------------------------------------------
local UPGRADE_GLYPH = { pick = "hammer", bag = "base", orelamp = "star", lens = "star", flash = "bolt", speed = "dash", film = "quests", base = "base" }
local function renderBase(w: Window)
	local stats = card(w.content, { Size = UDim2.new(1, 0, 0, px(84)), LayoutOrder = 1 }, w.accent)
	local cells = {}
	for i, name in { "Einnahmen", "Podeste", "Kasse" } do
		local x = (i - 1) / 3
		Kit.label({ Text = name, Position = UDim2.new(x, px(16), 0, px(14)), Size = UDim2.new(1 / 3, -px(20), 0, px(12)), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 32, Parent = stats })
		cells[i] = Kit.value({ Position = UDim2.new(x, px(16), 0, px(32)), Size = UDim2.new(1 / 3, -px(20), 0, px(26)), TextXAlignment = Enum.TextXAlignment.Left, MaxText = 22, ZIndex = 32, Parent = stats })
	end
	local go = Kit.button({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 0), Size = Kit.size(180, 34), LayoutOrder = 2, ZIndex = 33, Text = "ZUR SCHEUNE" }, w.accent, function()
		R.Teleport:FireServer("base")
		closeWindows()
	end)
	local goRow = new("Frame", { Size = UDim2.new(1, 0, 0, px(34)), BackgroundTransparency = 1, LayoutOrder = 2, ZIndex = 31, Parent = w.content })
	go.Parent = goRow
	Kit.text({ Text = "Die wertvollsten Monster stehen in der Scheune, die übrigen im Vorgarten.", Size = UDim2.new(1, -px(200), 1, 0), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = PAL.Frost, MaxText = 13, ZIndex = 32, Parent = goRow })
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
	{ key = "Collection", glyph = "collection", caption = "Album" },
	{ key = "Planets", glyph = "planets", caption = "Risse" },
	{ key = "Quests", glyph = "quests", caption = "Tagebuch" },
	{ key = "Weapons", glyph = "hammer", caption = "Ausrüstung" },
	{ key = "Base", glyph = "base", caption = "Scheune" },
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
	ui.hp, ui.hpSub = statBlock(stats, 3, "star", PAL.Red, 74)
	separator(stats, 4)
	ui.ore, ui.oreSub = statBlock(stats, 5, "power", PAL.Gold, 124)
	ui.ore.RichText = true
	separator(stats, 6)
	ui.shard, ui.shardSub = statBlock(stats, 7, "planets", Config.Ores.shard.color, 70)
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

	-- Kamera (in den Rissen und während des Schwarzen Lochs), neben dem Sprung-Knopf von Roblox
	local padRight, padBottom = 16, 16
	if isTouch then
		if math.min(vp.X, vp.Y) > 500 then
			padRight, padBottom = 190, 24
		else
			padRight, padBottom = 108, 12
		end
	end
	local pad = new("Frame", { AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -padRight, 1, -padBottom), Size = Kit.size(230, 200), BackgroundTransparency = 1, Visible = false, Parent = root })
	ui.pad = pad
	local function roundButton(size: number, pos: UDim2, color: Color3, glyph: string): TextButton
		local b = new("TextButton", { Text = "", AutoButtonColor = false, AnchorPoint = Vector2.new(1, 1), Position = pos, Size = Kit.size(size, size), BackgroundColor3 = PAL.Void, BackgroundTransparency = 0.2, Parent = pad }, { Kit.round() })
		Kit.stroke(color, 2, 0.2).Parent = b
		new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.82, 0.82), BackgroundTransparency = 1, Parent = b }, { Kit.round(), Kit.stroke(color, 1, 0.7) })
		Kit.glyph(glyph, color, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.46, 0.46), ZIndex = 2, Parent = b })
		local scale = new("UIScale", { Parent = b })
		b.MouseButton1Down:Connect(function()
			TweenService:Create(scale, TweenInfo.new(0.05), { Scale = 0.92 }):Play()
		end)
		b.MouseButton1Up:Connect(function()
			TweenService:Create(scale, M.Normal, { Scale = 1 }):Play()
		end)
		return b
	end
	local photoButton = roundButton(104, UDim2.fromScale(1, 1), PAL.Ice, "camera")
	ui.photoButton = photoButton
	-- Fokus-Ring um den Knopf: füllt sich beim Scharfstellen
	ui.photoRing = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1.14, 1.14), BackgroundTransparency = 1, ZIndex = 3, Parent = photoButton }, { Kit.round() })
	ui.photoRingStroke = Kit.stroke(PAL.GoldBright, 3, 1)
	ui.photoRingStroke.Parent = ui.photoRing
	Kit.label({ Text = "FOTO", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 1, px(3)), Size = Kit.size(110, 12), TextColor3 = PAL.Ice, MaxText = 10, Parent = photoButton })
	ui.film = Kit.label({ AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 0, -px(6)), Size = Kit.size(140, 13), TextColor3 = PAL.Frost, MaxText = 11, Parent = photoButton })
	photoButton.MouseButton1Down:Connect(function()
		startFocus()
	end)
	photoButton.MouseButton1Up:Connect(function()
		stopFocus()
	end)
	photoButton.MouseLeave:Connect(function()
		stopFocus()
	end)
	-- Angriff (unten links im Pad) und Graben (darüber): gedrückt halten wiederholt
	local attackButton = roundButton(90, UDim2.new(1, -px(116), 1, -px(4)), PAL.Red, "hammer")
	ui.attackButton = attackButton
	Kit.label({ Text = "ANGRIFF", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 1, px(3)), Size = Kit.size(110, 11), TextColor3 = PAL.Red, MaxText = 9, Parent = attackButton })
	attackButton.MouseButton1Down:Connect(function()
		holdAttack = true
	end)
	attackButton.MouseButton1Up:Connect(function()
		holdAttack = false
	end)
	attackButton.MouseLeave:Connect(function()
		holdAttack = false
	end)
	local digButton = roundButton(70, UDim2.new(1, -px(126), 1, -px(116)), Config.Ores.copper.color, "power")
	ui.digButton = digButton
	Kit.label({ Text = "GRABEN", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 1, px(3)), Size = Kit.size(110, 11), TextColor3 = Config.Ores.copper.color, MaxText = 9, Parent = digButton })
	digButton.MouseButton1Down:Connect(function()
		holdDig = true
	end)
	digButton.MouseButton1Up:Connect(function()
		holdDig = false
	end)
	digButton.MouseLeave:Connect(function()
		holdDig = false
	end)
	local abilityButton = roundButton(62, UDim2.new(1, -px(20), 1, -px(124)), PAL.GoldBright, "bolt")
	ui.abilityButton = abilityButton
	abilityButton.Activated:Connect(function()
		if os.clock() >= abilityReadyAt then
			R.Emergency:FireServer()
		end
	end)
	ui.abilityName = Kit.label({ Text = "NOTBLITZ", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 1, px(3)), Size = Kit.size(110, 11), TextColor3 = PAL.GoldBright, MaxText = 9, Parent = abilityButton })
	ui.abilityShade = new("Frame", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.fromScale(0.5, 1), Size = UDim2.fromScale(1, 0), BackgroundColor3 = PAL.Void, BackgroundTransparency = 0.3, ZIndex = 5, Parent = abilityButton }, { Kit.round() })
	ui.abilityTime = Kit.value({ Size = UDim2.fromScale(1, 1), ZIndex = 6, MaxText = 22, Text = "", Parent = abilityButton })

	-- Sucher: Klammern in der Bildmitte + Fokus-Ring am Ziel
	ui.finder = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false, ZIndex = 20, Parent = root })
	for _, corner in { { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } } do
		local holder = new("Frame", { AnchorPoint = Vector2.new(corner[1], corner[2]), Position = UDim2.fromScale(0.3 + corner[1] * 0.4, 0.26 + corner[2] * 0.48), Size = Kit.size(46, 46), BackgroundTransparency = 1, ZIndex = 20, Parent = ui.finder })
		new("Frame", { AnchorPoint = Vector2.new(corner[1], corner[2]), Position = UDim2.fromScale(corner[1], corner[2]), Size = UDim2.new(1, 0, 0, px(2)), BackgroundColor3 = PAL.Ice, BorderSizePixel = 0, ZIndex = 20, Parent = holder })
		new("Frame", { AnchorPoint = Vector2.new(corner[1], corner[2]), Position = UDim2.fromScale(corner[1], corner[2]), Size = UDim2.new(0, px(2), 1, 0), BackgroundColor3 = PAL.Ice, BorderSizePixel = 0, ZIndex = 20, Parent = holder })
	end
	ui.finderTarget = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Size = Kit.size(90, 90), BackgroundTransparency = 1, Visible = false, ZIndex = 21, Parent = ui.finder }, { Kit.round() })
	ui.finderStroke = Kit.stroke(PAL.Ice, 2, 0.1)
	ui.finderStroke.Parent = ui.finderTarget
	ui.finderName = Kit.label({ AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 1, px(6)), Size = Kit.size(220, 14), TextColor3 = PAL.Ice, MaxText = 12, ZIndex = 21, Parent = ui.finderTarget })
	ui.finderInfo = Kit.label({ AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.fromScale(0.5, 0.76), Size = Kit.size(420, 14), TextColor3 = PAL.Frost, MaxText = 12, ZIndex = 21, Parent = ui.finder })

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
	makeWindow("Shop", { "Angebote", "Pässe" }, renderShop)
	makeWindow("Collection", { "Monster", "Eier", "Glück" }, renderCollection)
	makeWindow("Planets", nil, renderPlanets)
	makeWindow("Quests", { "Aufträge", "Geschichte" }, renderQuests)
	makeWindow("Weapons", { "Spitzhacke", "Waffen", "Rüstung", "Trophäen", "Kamera" }, renderGear)
	makeWindow("Base", nil, renderBase)
	currentWindow = nil
	-- Hinweisleiste weicht dem Kampf-Pad aus
	local hintHalf = px(560) / 2
	local padLeft = vp.X - padRight - px(230)
	ui.hintNormal = ui.hint.Position
	ui.hintCombat = if vp.X / 2 + hintHalf > padLeft - px(8) then UDim2.new(0.5, 0, 1, -(padBottom + px(200) + px(8))) else ui.hint.Position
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
	if inMine() then
		return "mine"
	end
	local root = getRoot()
	if root and root.Position.Y < -5 and Config.InMineArea(root.Position) then
		return "shaft"
	end
	if root then
		if (root.Position - Config.PortalPosition).Magnitude < 40 then
			return "ramp"
		end
		if state.base and (root.Position - state.base).Magnitude < 45 then
			return "base"
		end
		if (root.Position - Config.ForgePosition).Magnitude < 30 then
			return "forge"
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
		actionButton(1, "HEIMWEG", PAL.Frost, 150, "outline", tp("base"))
	elseif ctxName == "mine" then
		actionButton(1, "NACH OBEN", PAL.Frost, 150, "outline", tp("surface"))
		actionButton(2, "AUSRÜSTUNG", PAL.Gold, 150, "outline", function()
			openWindow("Weapons")
		end)
	elseif ctxName == "shaft" then
		actionButton(1, "NACH OBEN", PAL.Frost, 150, "outline", tp("surface"))
		actionButton(2, "SPITZHACKE", PAL.Gold, 150, "outline", function()
			openWindow("Weapons", "Spitzhacke")
		end)
	elseif ctxName == "forge" then
		actionButton(1, "MINE", PAL.Frost, 120, "outline", tp("snowfield"))
		actionButton(2, "SCHMIEDEN", PAL.Gold, 200, "filled", function()
			openWindow("Weapons", "Spitzhacke")
		end)
		actionButton(3, "RÜSTUNG", PAL.Gold, 130, "outline", function()
			openWindow("Weapons", "Rüstung")
		end)
	elseif ctxName == "ramp" then
		actionButton(1, "MINE", PAL.Frost, 120, "outline", tp("snowfield"))
		local b = actionButton(2, "RISS ÖFFNEN", PAL.Nebula, 230, "filled", function()
			R.Launch:FireServer()
		end)
		ui.launchButton = b
		local edge = b:FindFirstChild("Edge") :: UIStroke
		TweenService:Create(edge, M.Breathe, { Thickness = px(4), Transparency = 0.6 }):Play()
	elseif ctxName == "base" then
		actionButton(1, "MINE", PAL.Frost, 120, "outline", tp("snowfield"))
		ui.vaultButton = actionButton(2, "KASSE LEEREN", PAL.Gold, 230, "filled", function()
			R.CollectVault:FireServer()
		end)
		actionButton(3, "DAS TOR", PAL.Nebula, 140, "outline", tp("ramp"))
	else
		actionButton(1, "MINE", PAL.Frost, 110, "outline", tp("snowfield"))
		if state and state.mineDepth > 0 then
			actionButton(2, "FÖRDERKORB", PAL.Frost, 150, "outline", tp("deep"))
		end
		actionButton(3, "SCHMIEDE", PAL.Gold, 130, "outline", tp("forge"))
		actionButton(4, "DAS TOR", PAL.Nebula, 130, "outline", tp("ramp"))
		actionButton(5, "SCHEUNE", PAL.Red, 120, "outline", tp("base"))
	end
end

local function contextHint(ctxName: string): string
	if state.tutorial then
		return clean(state.tutorial.hint)
	end
	local reach, nextIndex = nextPlanetInfo()
	local carry = state.carry
	if carry and #carry.list > 0 then
		return string.format("Du trägst %d Foto%s. Lauf in den Lichtkreis, bevor es dich erwischt!", #carry.list, if #carry.list == 1 then "" else "s")
	end
	if ctxName == "mine" then
		local layer = Config.Mine.layers[state.mineLevel]
		return (if layer then layer.cavern .. ": " else "") .. "ANGRIFF halten gegen Monster, GRABEN halten für tiefere Schichten. Der Lichtkreis am Förderkorb ist sicher – und dort fährst du mit vollem Beutel hoch."
	end
	if ctxName == "shaft" then
		local root = getRoot()
		local k = if root then Config.CrustAt(root.Position.Y - 3) else nil
		local layer = if k then Config.Mine.layers[k] else nil
		if layer then
			local pick = Config.PickById[state.equippedPick or "old_pick"] or Config.Picks[1]
			if pick.tier < layer.tier then
				return layer.name .. " ist zu hart für deine " .. pick.name .. ". Schmiede die " .. Config.Picks[layer.tier + 1].name .. "."
			end
			return layer.name .. ": Grab weiter nach unten – darunter liegt " .. layer.cavern .. ". Glitzernde Kristallbrocken sind Erz."
		end
	end
	if ctxName == "planet" then
		return "Besiegen geht immer. Einfangen: FOTO halten bis scharf – dann flieh mit dem Foto in den Lichtkreis."
	end
	if ctxName == "forge" then
		return "Am Amboss baust du Spitzhacken, Waffen und Rüstungen aus Erz und Trophäen."
	end
	if blackHoleActive() then
		return "Der Schlund ist offen. Doppeltes Erz in der Mine – und der Schlundwandler streift durchs Dorf."
	end
	if ctxName == "base" and state.vault >= 1 then
		return "Deine Kasse hält " .. fmt(state.vault) .. " Münzen bereit."
	end
	if ctxName == "ramp" then
		if reach then
			return "Das Tor spürt deine Rissscherben. Der Riss nach " .. Config.Planets[reach].name .. " kann geöffnet werden."
		end
		if state.gateMissing then
			return "Das Tor braucht noch " .. state.gateMissing .. "."
		end
	end
	if reach then
		return "Genug Rissscherben für " .. Config.Planets[reach].name .. ". Ab zum Tor!"
	end
	-- nächste bezahlbare Waffe?
	for _, def in Config.Weapons do
		if not state.weapons[def.id] and state.level >= def.level and recipeReady(def.recipe) then
			return "Du hast genug Material für " .. def.name .. ". Ab zur Schmiede!"
		end
	end
	if nextIndex and state.gateMissing then
		return "Für " .. Config.Planets[nextIndex].name .. " fehlen noch " .. state.gateMissing .. "."
	end
	return "Grab tief, schmiede gut, besiege Monster – oder fang sie mit der Kamera ein."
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
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		ui.hp.Text = tostring(math.ceil(humanoid.Health))
		ui.hpSub.Text = "Leben / " .. math.floor(humanoid.MaxHealth)
	end
	local o = state.ores
	local bag = state.bag or {}
	local bagN = 0
	for _, v in bag :: { [string]: number } do
		bagN += v
	end
	local showBag = bagN > 0 or inMine()
	local src = if showBag then bag else o
	ui.ore.Text = string.format('<font color="%s">%s</font> <font color="%s">%s</font> <font color="%s">%s</font> <font color="%s">%s</font>',
		hexOf(Config.Ores.copper.color), fmt(src.copper or 0), hexOf(Config.Ores.iron.color), fmt(src.iron or 0), hexOf(Config.Ores.gold.color), fmt(src.gold or 0), hexOf(Config.Ores.frost.color), fmt(src.frost or 0))
	if showBag then
		local cap = state.bagCap or 30
		ui.oreSub.Text = string.format("Beutel %d / %d%s", bagN, cap, if bagN >= cap then " · VOLL – nach oben!" else "")
		ui.oreSub.TextColor3 = if bagN >= cap then PAL.Red else PAL.Gold
	else
		ui.oreSub.Text = "Lager · Kupfer · Eisen · Gold · Frost"
		ui.oreSub.TextColor3 = PAL.Frost
	end
	ui.shard.Text = fmt(o.shard or 0)
	ui.shardSub.Text = "Scherben"
	ui.level.Text = tostring(state.level)
	Kit.setBar(ui.xpFill, state.xp / math.max(1, state.xpNeed))

	-- Weg zum nächsten Planeten
	local reach, nextIndex = nextPlanetInfo()
	if nextIndex then
		local def = Config.Planets[nextIndex]
		local ratio = math.min(shards() / def.required, state.level / def.minLevel)
		ui.goalLabel.Text = string.format("%d/%d Scherben · Lv %d", math.min(shards(), def.required), def.required, def.minLevel)
		ui.goalName.Text = def.name
		ui.goalName.TextColor3 = def.accentColor
		ui.goalPct.Text = math.floor(math.clamp(ratio, 0, 1) * 100) .. " %"
		Kit.setBar(ui.goalFill, ratio)
		local grad = ui.goalFill:FindFirstChildOfClass("UIGradient")
		if grad then
			grad.Color = ColorSequence.new(def.accentColor:Lerp(PAL.Night, 0.35), def.accentColor)
		end
	else
		ui.goalLabel.Text = "Alle Risse"
		ui.goalName.Text = "geöffnet"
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
		ui.objTitle.Text = string.format("Die erste Nacht %d / %d", state.tutorial.step, state.tutorial.total)
		ui.objText.Text = clean(state.tutorial.text)
		Kit.setBar(ui.objFill, (state.tutorial.step - 1) / state.tutorial.total)
		ui.skip.Visible = true
	elseif state.mission then
		local m = Quests.Missions[state.mission.index]
		ui.objTitle.Text = (Quests.ChapterNames[m and m.chapter or 5] or "AUFTRAG") .. string.format("  ·  %d/%d", state.mission.index, state.mission.total)
		ui.objText.Text = Quests.Missions[state.mission.index].text .. string.format("  ·  %s / %s", fmt(state.mission.progress), fmt(state.mission.amount))
		Kit.setBar(ui.objFill, state.mission.progress / state.mission.amount)
		ui.skip.Visible = false
	else
		ui.objTitle.Text = "Alle Aufträge erfüllt"
		ui.objText.Text = "Jage Secret-Monster und warte auf den Schlund."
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
		ui.vaultButton.Text = "KASSE LEEREN · " .. fmt(state.vault)
		Kit.tone(ui.vaultButton, PAL.Gold, if state.vault >= 1 then "filled" else "muted")
	end
	if ui.launchButton and ui.launchButton.Parent then
		ui.launchButton.Text = if reach then "RISS ÖFFNEN" elseif state.maxPlanet > 0 then "DURCH DAS TOR" else "SCHERBEN NÖTIG"
		Kit.tone(ui.launchButton, PAL.Nebula, if reach then "filled" else "muted")
	end
	ui.hintText.Text = contextHint(ctxName)
	local fight = ctxName == "planet" or ctxName == "mine" or blackHoleActive()
	local root = getRoot()
	local canDig = root ~= nil and Config.InMineArea(root.Position) and state.planet == 0
	ui.photoButton.Visible = fight
	ui.abilityButton.Visible = fight
	ui.attackButton.Visible = fight
	ui.digButton.Visible = canDig
	ui.pad.Visible = fight or canDig
	ui.hint.Position = if ui.pad.Visible then ui.hintCombat else ui.hintNormal
	local carry = state.carry
	if carry then
		ui.film.Text = string.format("FILM %d / %d", #carry.list, carry.max)
		ui.film.TextColor3 = if #carry.list >= carry.max then PAL.Red elseif #carry.list > 0 then PAL.GoldBright else PAL.Frost
	end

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
	banner(def.name, def.accentColor, (if discovered then "Ein neuer Riss · " else "") .. def.epithet, 3)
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
local pendingDiscover: number? = nil


-- Schreck-Moment, wenn ein Monster dich erwischt: kurz, laut, dunkel – aber ohne Blut
-- Schreckmoment: das Monster rast ins Bild, der Bildschirm flackert rot und bebt
local lastScare = 0
local function faceScare(monsterId: string, hold: number, strength: number): Frame?
	if not ui.overlay then
		return nil
	end
	local layer = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = if strength >= 1 then 0 else 0.35, ZIndex = 90, Parent = ui.overlay })
	local vp = Kit.viewport({ AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1.25, 1.25), ZIndex = 91, Parent = layer })
	vp.Ambient = Color3.fromRGB(150, 40, 40)
	vp.LightColor = Color3.fromRGB(255, 150, 120)
	vp.LightDirection = Vector3.new(0.3, -0.4, 1)
	local cam, face, dist = Preview.face(vp, monsterId)
	local red = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = PAL.Red, BackgroundTransparency = 0.45, ZIndex = 92, Parent = layer })
	local t0 = os.clock()
	local rush = 0.22
	local conn: RBXScriptConnection? = nil
	conn = RunService.RenderStepped:Connect(function()
		local t = os.clock() - t0
		if not layer.Parent then
			if conn then
				conn:Disconnect()
			end
			return
		end
		-- heranrasen, dann zitternd ganz nah bleiben
		local k = math.clamp(t / rush, 0, 1)
		local d = dist * (4 - 3.35 * (k * k * k))
		local jitter = Vector3.new(math.random() - 0.5, math.random() - 0.5, 0) * (0.25 * strength) * (if k >= 1 then 1 else 0.3)
		cam.CFrame = CFrame.lookAt(face + Vector3.new(0, 0, -d) + jitter, face + jitter * 0.4) * CFrame.Angles(0, 0, (math.random() - 0.5) * 0.08 * strength)
		vp.Position = UDim2.new(0.5, (math.random() - 0.5) * 24 * strength, 0.5, (math.random() - 0.5) * 24 * strength)
		-- rotes Stroboskop
		red.BackgroundTransparency = if math.floor(t * 14) % 2 == 0 then 0.35 else 0.75
		if t > hold then
			if conn then
				conn:Disconnect()
			end
		end
	end)
	shake(hold, 2.4 * strength)
	playSound("scream")
	TweenService:Create(camera, TweenInfo.new(0.12), { FieldOfView = 62 }):Play()
	task.delay(0.25, function()
		TweenService:Create(camera, TweenInfo.new(0.5), { FieldOfView = 70 }):Play()
	end)
	task.delay(hold, function()
		TweenService:Create(red, TweenInfo.new(0.4), { BackgroundTransparency = 1 }):Play()
		TweenService:Create(vp, TweenInfo.new(0.35), { ImageTransparency = 1 }):Play()
	end)
	return layer
end

local function jumpscare(monsterId: string, lost: number)
	if not ui.overlay then
		return
	end
	stopFocus()
	closeWindows()
	lastScare = os.clock()
	local layer = faceScare(monsterId, 1.3, 1)
	if not layer then
		return
	end
	local def = Config.Enemies[monsterId]
	task.delay(1.1, function()
		Kit.display({ Text = "UMGEHAUEN", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.78), Size = Kit.size(600, 60), TextColor3 = PAL.Ice, MaxText = 52, ZIndex = 93, Parent = layer })
		Kit.text({ Text = (if def then def.name else "Etwas") .. (if lost > 0 then string.format(" hat dich umgehauen. %d Foto%s verloren.", lost, if lost == 1 then "" else "s") else " hat dich umgehauen. Du wachst in Sicherheit auf."), AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.fromScale(0.5, 0.85), Size = Kit.size(600, 22), TextColor3 = PAL.Frost, MaxText = 16, ZIndex = 93, Parent = layer })
	end)
	task.delay(2.3, function()
		for _, d in layer:GetDescendants() do
			if d:IsA("TextLabel") then
				TweenService:Create(d, M.Slow, { TextTransparency = 1 }):Play()
			end
		end
		TweenService:Create(layer, TweenInfo.new(1.2), { BackgroundTransparency = 1 }):Play()
		Debris:AddItem(layer, 1.4)
	end)
end

-- Treffer: kurzer Schreck (höchstens alle paar Sekunden, sonst wird es nervig)
local function hitScare(monsterId: string)
	if os.clock() - lastScare < 6 then
		return
	end
	lastScare = os.clock()
	local layer = faceScare(monsterId, 0.42, 0.6)
	if layer then
		task.delay(0.5, function()
			TweenService:Create(layer, TweenInfo.new(0.3), { BackgroundTransparency = 1 }):Play()
			Debris:AddItem(layer, 0.4)
		end)
	end
end

local function monsterByUid(uid: number?): Model?
	monstersFolder = monstersFolder or workspace:FindFirstChild("Monsters")
	if not uid or not monstersFolder then
		return nil
	end
	for _, m in (monstersFolder :: Instance):GetChildren() do
		if m:GetAttribute("Uid") == uid then
			return m :: Model
		end
	end
	return nil
end

-- Warnzeichen über einem Monster, das gleich zuschlägt
local function attackWarning(uid: number?, color: Color3, text: string, seconds: number)
	local m = monsterByUid(uid)
	if not m or not m.PrimaryPart then
		return
	end
	local h = m:GetAttribute("Height") or 6
	local bb = new("BillboardGui", { Size = UDim2.fromOffset(px(70), px(70)), AlwaysOnTop = true, LightInfluence = 0, StudsOffsetWorldSpace = Vector3.new(0, h * 0.55 + 2, 0), Adornee = m.PrimaryPart, Parent = m.PrimaryPart })
	local lbl = Kit.display({ Text = text, Size = UDim2.fromScale(1, 1), TextColor3 = color, TextStrokeColor3 = Color3.new(0, 0, 0), TextStrokeTransparency = 0, MaxText = 60, Parent = bb })
	local sc = new("UIScale", { Scale = 0.4, Parent = lbl })
	TweenService:Create(sc, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	Debris:AddItem(bb, seconds)
end

-- Blitzlicht in der Welt: ein grelles Licht am Fotografen, kurz am Ziel
local function worldFlash(at: Vector3, target: Vector3?, color: Color3, strength: number)
	local p = new("Part", { Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, Transparency = 1, Size = Vector3.one, Position = at, Parent = workspace })
	local l = new("PointLight", { Color = color, Range = 60, Brightness = 12 * strength, Shadows = true, Parent = p })
	TweenService:Create(l, TweenInfo.new(0.35, Enum.EasingStyle.Quad), { Brightness = 0 }):Play()
	if target then
		local t = new("Part", { Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, Transparency = 1, Size = Vector3.one, Position = target, Parent = workspace })
		local tl = new("PointLight", { Color = color, Range = 22, Brightness = 8 * strength, Parent = t })
		TweenService:Create(tl, TweenInfo.new(0.5), { Brightness = 0 }):Play()
		Effects.Burst("magic", target, 18, color)
		Debris:AddItem(t, 0.6)
	end
	Debris:AddItem(p, 0.5)
end

local bankQueue: { any } = {}
local function showBankQueue()
	if revealing or #bankQueue == 0 then
		return
	end
	local item = table.remove(bankQueue, 1)
	revealCreature(item.id, "Foto gerettet", item.new, item.mut)
	task.spawn(function()
		while revealing do
			task.wait(0.2)
		end
		task.wait(0.2)
		showBankQueue()
	end)
end

R.State.OnClientEvent:Connect(function(newState)
	local prev = state
	state = newState
	if lastPlanet ~= -1 and state.planet ~= lastPlanet and state.planet > 0 then
		arrivalTitle(state.planet, pendingDiscover == state.planet)
		pendingDiscover = nil
	end
	if lastPlanet ~= state.planet then
		stopFocus()
	end
	lastPlanet = state.planet
	if prev and prev.ores and state.ores and (state.ores.shard or 0) > (prev.ores.shard or 0) then
		vignette(Config.Ores.shard.color, 0.3, 0.6)
	end
	refresh()
end)

R.Notify.OnClientEvent:Connect(function(text: string, color: Color3?)
	toast(clean(text), color)
end)

R.Popup.OnClientEvent:Connect(function(position: Vector3, text: string, color: Color3, big: boolean?)
	worldPopup(position, text, color, big)
end)

R.Sound.OnClientEvent:Connect(function(name: string)
	playSound(name)
	if name == "golden" then
		vignette(PAL.GoldBright, 0.35, 0.7)
		banner("Rissscherbe", Config.Ores.shard.color, "Damit öffnest du das Tor", 1.4)
	elseif name == "upgrade" then
		vignette(PAL.Aurora, 0.15, 0.5)
	end
end)

-- Hieb (Bogen aus Licht vor dem Spieler) oder Geschoss (Armbrust, Zauberstab)
local function swingFx(fx: any)
	local color = fx.color or PAL.Ice
	if fx.owner == player.UserId then
		playSound("slash")
	end
	if fx.ranged then
		local from = fx.at + Vector3.new(0, 1.5, 0)
		local to = fx.target or (from + (fx.dir or Vector3.zAxis) * 40)
		local bolt = new("Part", { Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, Material = Enum.Material.Neon, Color = color, Size = Vector3.new(0.5, 0.5, 3), CFrame = CFrame.lookAt(from, to), Parent = workspace })
		local l = new("PointLight", { Color = color, Range = 10, Brightness = 1.5, Parent = bolt })
		local t = math.clamp((to - from).Magnitude / 120, 0.08, 0.5)
		TweenService:Create(bolt, TweenInfo.new(t, Enum.EasingStyle.Linear), { CFrame = CFrame.lookAt(to, to + (to - from).Unit) }):Play()
		task.delay(t, function()
			Effects.Burst("magic", to, 14, color)
			bolt:Destroy()
			l:Destroy()
		end)
		return
	end
	local dir = fx.dir or Vector3.zAxis
	local base = CFrame.lookAt(fx.at, fx.at + dir)
	for i = -2, 2 do
		local a = i * 0.32
		local piece = new("Part", { Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, Material = Enum.Material.Neon, Color = color, Transparency = 0.25, Size = Vector3.new(1.6, 0.15, 0.4), CFrame = base * CFrame.Angles(0, a, 0) * CFrame.new(0, 0.5, -5), Parent = workspace })
		TweenService:Create(piece, TweenInfo.new(0.25), { Transparency = 1, Size = Vector3.new(2.4, 0.1, 0.2) }):Play()
		Debris:AddItem(piece, 0.3)
	end
end

-- Schwung-Animation: der Arm holt aus und schlägt zu (rein optisch, auch bei anderen Spielern)
local shoulderBase: { [Motor6D]: CFrame } = {}
local function swingArm(character: Model?, strong: boolean)
	if not character then
		return
	end
	local upper = character:FindFirstChild("RightUpperArm")
	local torso = character:FindFirstChild("Torso")
	local joint = (upper and upper:FindFirstChild("RightShoulder")) or (torso and torso:FindFirstChild("Right Shoulder"))
	if not joint or not joint:IsA("Motor6D") then
		return
	end
	local base = shoulderBase[joint]
	if not base then
		base = joint.C0
		shoulderBase[joint] = base
	end
	local r6 = torso ~= nil and upper == nil
	local function pose(a: number): CFrame
		return if r6 then base * CFrame.Angles(0, 0, math.rad(a)) else base * CFrame.Angles(math.rad(a), 0, 0)
	end
	local up = if strong then 150 else 120
	local t1 = TweenService:Create(joint, TweenInfo.new(0.09, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { C0 = pose(up) })
	local t2 = TweenService:Create(joint, TweenInfo.new(0.11, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { C0 = pose(25) })
	local t3 = TweenService:Create(joint, TweenInfo.new(0.22, Enum.EasingStyle.Sine), { C0 = base })
	t1.Completed:Connect(function()
		t2:Play()
	end)
	t2.Completed:Connect(function()
		t3:Play()
	end)
	t1:Play()
end

local function characterOf(userId: number?): Model?
	if not userId then
		return nil
	end
	local p = Players:GetPlayerByUserId(userId)
	return p and p.Character
end

R.FX.OnClientEvent:Connect(function(fx: any)
	local kind = fx.kind
	if kind == "upgrade" then
		local root = getRoot()
		if root then
			Effects.Ring(root.Position - Vector3.new(0, 2.5, 0), 9, PAL.Aurora, 0.5)
			Effects.Burst("magic", root.Position, 25)
		end
	elseif kind == "jumpscare" then
		jumpscare(fx.id, fx.lost or 0)
	elseif kind == "hunt" then
		local def = Config.Enemies[fx.id]
		banner("LAUF!", PAL.Red, (if def then def.name else "Es") .. " jagt dich – zurück in den Lichtkreis!", 2)
		vignette(PAL.Red, 0.5, 0.8)
		playSound("growl")
		shake(0.3, 0.6)
	elseif kind == "lunge" then
		vignette(PAL.Red, 0.6, 0.4)
		shake(0.25, 0.9)
		playSound("growl")
	elseif kind == "windup" then
		-- es holt aus: jetzt noch ausweichen!
		attackWarning(fx.uid, PAL.Red, "!", Config.Combat.windup + 0.3)
		vignette(PAL.Red, 0.4, 0.5)
		playSound("growl")
		shake(0.2, 0.4)
	elseif kind == "strike" then
		vignette(PAL.Red, 0.65, 0.35)
		shake(0.3, 1.2)
	elseif kind == "dodge" then
		local root = getRoot()
		if root then
			worldPopup(root.Position + Vector3.new(0, 3, 0), "AUSGEWICHEN", PAL.Ice, false)
		end
	elseif kind == "noticed" then
		local def = Config.Enemies[fx.id]
		attackWarning(fx.uid, PAL.Red, "!!", 1.5)
		banner("ES HAT DICH BEMERKT", PAL.Red, (if def then def.name else "Es") .. " sieht deinen Sucher – blitz schnell oder lauf!", 1.6)
		vignette(PAL.Red, 0.55, 0.7)
		playSound("growl")
		shake(0.35, 0.8)
	elseif kind == "flash" then
		local mine = fx.owner == player.UserId
		worldFlash(fx.at, fx.target, fx.color or PAL.Ice, if mine then 1 else 0.6)
		if mine then
			flash(Color3.new(1, 1, 1), 0.85)
		end
	elseif kind == "emergency" then
		worldFlash(fx.at, nil, fx.color or PAL.Ice, 1.6)
		Effects.Ring(fx.at - Vector3.new(0, 2, 0), Config.Photo.emergencyRange, fx.color or PAL.Ice, 0.6)
		local root = getRoot()
		if root and (root.Position - fx.at).Magnitude < 60 then
			flash(Color3.new(1, 1, 1), 0.9)
		end
	elseif kind == "vanish" then
		Effects.Burst("magic", fx.at, 40, PAL.Nebula)
		Effects.Ring(fx.at - Vector3.new(0, (fx.size or 6) * 0.5, 0), 6, PAL.Nebula, 0.6)
	elseif kind == "dig" then
		if fx.owner and fx.owner ~= player.UserId then
			swingArm(characterOf(fx.owner), false)
		end
		-- Brocken und Staub fliegen aus dem Gestein
		Effects.Burst("magic", fx.at, if fx.blocked then 3 elseif fx.broke then 14 else 6, fx.color)
		local n = if fx.blocked then 2 elseif fx.broke then 6 else 3
		for _ = 1, n do
			local s = math.random() * 0.5 + 0.3
			local chunk = new("Part", { Anchored = false, CanCollide = false, CanQuery = false, CanTouch = false, Material = Enum.Material.Slate, Color = fx.color or PAL.Frost, Size = Vector3.new(s, s, s), CFrame = CFrame.new(fx.at) * CFrame.Angles(math.random() * 6, math.random() * 6, 0), Parent = workspace })
			chunk.AssemblyLinearVelocity = Vector3.new(math.random(-8, 8), math.random(10, 18), math.random(-8, 8))
			TweenService:Create(chunk, TweenInfo.new(0.9), { Transparency = 1 }):Play()
			Debris:AddItem(chunk, 0.9)
		end
		local root = getRoot()
		if root and (root.Position - fx.at).Magnitude < 40 then
			playSound("dig")
			if fx.blocked then
				shake(0.12, 0.3)
			end
		end
	elseif kind == "sense" then
		Effects.Burst("magic", fx.at, 10, fx.color)
		Effects.Ring(fx.at, 3, fx.color or PAL.Gold, 0.5)
	elseif kind == "swing" then
		if fx.owner and fx.owner ~= player.UserId then
			swingArm(characterOf(fx.owner), true)
		end
		swingFx(fx)
	elseif kind == "kill" then
		Effects.Burst("magic", fx.at, 50, fx.color)
		Effects.Ring(fx.at - Vector3.new(0, (fx.size or 6) * 0.5, 0), (fx.size or 6) + 4, fx.color or PAL.Ice, 0.6)
	elseif kind == "hurt" then
		vignette(PAL.Red, 0.6, 0.6)
		shake(0.35, 1.4)
		if fx.id then
			hitScare(fx.id)
		end
		local root = getRoot()
		if root then
			worldPopup(root.Position + Vector3.new(0, 3, 0), "-" .. tostring(fx.amount or 0), PAL.Red, false)
		end
		refresh()
	elseif kind == "aggro" then
		local def = Config.Enemies[fx.id]
		vignette(PAL.Red, 0.35, 0.6)
		playSound("growl")
		if fx.boss or fx.elite then
			banner(if fx.boss then "BOSS" else "ELITE", if fx.boss then PAL.Red else PAL.Nebula, (if def then def.name else "Es") .. " greift an!", 1.6)
		end
	elseif kind == "torn" then
		banner("FOTO ENTRISSEN", PAL.Red, "Zu langsam – das Monster hat dich erwischt.", 1.8)
		shake(0.3, 0.8)
	elseif kind == "forge" then
		Effects.Burst("magic", fx.at, 40, fx.color)
		Effects.Ring(fx.at - Vector3.new(0, 4, 0), 8, fx.color or PAL.Gold, 0.5)
	else
		Effects.Play(fx, worldPopup)
		if kind == "bossSpawn" then
			shake(0.5, 0.8)
		end
	end
end)

R.Capture.OnClientEvent:Connect(function(info: any)
	if info.kind == "snap" then
		local def = Config.Enemies[info.id]
		banner("KLICK", PAL.Ice, string.format("%s geblendet · %.1f s – dann lauf! (Film %d/%d)", if def then Config.MutatedName(info.id, info.mut) else "?", info.stun or 0, info.carried, info.max), 1.6)
		stopFocus()
		refresh()
	elseif info.kind == "bank" then
		flash(PAL.GoldBright, 0.4)
		playSound("bank")
		for _, item in info.list do
			table.insert(bankQueue, item)
		end
		toast(string.format("Fotos gerettet! +%s Münzen", fmt(info.coins or 0)), PAL.GoldBright)
		showBankQueue()
	end
end)

R.Hatch.OnClientEvent:Connect(function(eggId: string, monsterId: string, isNew: boolean, mut: string?)
	hatchAnimation(eggId, monsterId, isNew, mut)
end)

-- Story-Karte: Kapitel oder Tagebuchseite als dunkles Pergament
local function storyCard(label: string, title: string, text: string, color: Color3)
	if not ui.overlay then
		return
	end
	closeWindows()
	local layer = new("TextButton", { Text = "", AutoButtonColor = false, Size = UDim2.fromScale(1, 1), BackgroundColor3 = PAL.Void, BackgroundTransparency = 1, ZIndex = 75, Parent = ui.overlay })
	TweenService:Create(layer, M.Slow, { BackgroundTransparency = 0.2 }):Play()
	local cardFrame = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = Kit.size(520, 240), BackgroundColor3 = Color3.fromRGB(16, 14, 14), ZIndex = 76, Parent = layer }, { Kit.corner(4) })
	Kit.stroke(color, 1, 0.3).Parent = cardFrame
	Kit.cornerMarks(cardFrame, color, 14)
	Kit.label({ Text = label, Position = UDim2.fromOffset(px(24), px(22)), Size = UDim2.new(1, -px(48), 0, px(14)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = color, ZIndex = 77, Parent = cardFrame })
	Kit.display({ Text = title, Position = UDim2.fromOffset(px(24), px(40)), Size = UDim2.new(1, -px(48), 0, px(36)), TextXAlignment = Enum.TextXAlignment.Left, MaxText = 30, ZIndex = 77, Parent = cardFrame })
	Kit.divider(cardFrame, color, { Position = UDim2.fromOffset(px(24), px(84)), Size = UDim2.new(1, -px(48), 0, 1), ZIndex = 77 })
	local body = Kit.text({ Text = text, Position = UDim2.fromOffset(px(24), px(96)), Size = UDim2.new(1, -px(48), 0, px(110)), TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, TextColor3 = PAL.Ice, MaxText = 16, ZIndex = 77, Parent = cardFrame })
	body.TextWrapped = true
	Kit.label({ Text = "Tippen zum Schließen", AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -px(20), 1, -px(12)), Size = Kit.size(180, 11), TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = PAL.Frost, ZIndex = 77, Parent = cardFrame })
	local scale = new("UIScale", { Scale = 0.94, Parent = cardFrame })
	TweenService:Create(scale, M.Slow, { Scale = 1 }):Play()
	playSound("page")
	local closed = false
	local function close()
		if closed then
			return
		end
		closed = true
		TweenService:Create(layer, M.Normal, { BackgroundTransparency = 1 }):Play()
		Debris:AddItem(layer, 0.25)
	end
	layer.Activated:Connect(close)
	task.delay(14, close)
end

-- Opas Funkgerät: knisternde Nachricht unten in der Mitte, Text tippt sich ein (rein erzählerisch, blockiert nichts)
local radioQueue: { any } = {}
local radioBusy = false
local function showRadio()
	if radioBusy or #radioQueue == 0 or not ui.overlay then
		return
	end
	radioBusy = true
	local item = table.remove(radioQueue, 1)
	local box = new("TextButton", { Text = "", AutoButtonColor = false, AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -px(150)), Size = Kit.size(470, 92), BackgroundColor3 = Color3.fromRGB(14, 12, 12), BackgroundTransparency = 0.08, ZIndex = 70, Parent = ui.overlay }, { Kit.corner(6) })
	Kit.stroke(PAL.Gold, 1, 0.35).Parent = box
	local icon = new("Frame", { Position = UDim2.fromOffset(px(12), px(12)), Size = Kit.size(54, 68), BackgroundColor3 = Color3.fromRGB(40, 32, 24), ZIndex = 71, Parent = box }, { Kit.corner(4) })
	Kit.label({ Text = "📻", Size = UDim2.fromScale(1, 0.7), TextColor3 = PAL.Gold, MaxText = 30, ZIndex = 72, Parent = icon })
	local led = new("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0.74, 0), Size = Kit.size(10, 10), BackgroundColor3 = PAL.Red, ZIndex = 72, Parent = icon }, { Kit.corner(5) })
	Kit.label({ Text = "OPA · FUNKGERÄT" .. (if item.chapter ~= "" then "   ·   " .. item.chapter else ""), Position = UDim2.fromOffset(px(78), px(10)), Size = UDim2.new(1, -px(90), 0, px(13)), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = PAL.Gold, ZIndex = 71, Parent = box })
	local body = Kit.text({ Text = "", Position = UDim2.fromOffset(px(78), px(28)), Size = UDim2.new(1, -px(92), 1, -px(36)), TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, TextColor3 = PAL.Ice, MaxText = 15, ZIndex = 71, Parent = box })
	body.TextWrapped = true
	local full = clean(item.text)
	playSound("page")
	local closed = false
	local function close()
		if closed then
			return
		end
		closed = true
		TweenService:Create(box, M.Normal, { BackgroundTransparency = 1 }):Play()
		for _, d in box:GetDescendants() do
			if d:IsA("TextLabel") then
				TweenService:Create(d, M.Normal, { TextTransparency = 1 }):Play()
			elseif d:IsA("Frame") then
				TweenService:Create(d, M.Normal, { BackgroundTransparency = 1 }):Play()
			end
		end
		Debris:AddItem(box, 0.3)
		task.delay(0.4, function()
			radioBusy = false
			showRadio()
		end)
	end
	box.Activated:Connect(close)
	task.spawn(function()
		local chars = {}
		for _, code in utf8.codes(full) do
			table.insert(chars, utf8.char(code))
		end
		local n = #chars
		for i = 3, n + 2, 3 do
			if closed then
				return
			end
			body.Text = table.concat(chars, "", 1, math.min(i, n))
			led.BackgroundTransparency = if i % 6 < 3 then 0 else 0.7
			task.wait(0.03)
		end
		body.Text = full
		led.BackgroundTransparency = 0.6
		task.wait(3.5 + n * 0.035)
		close()
	end)
end
local function radio(text: string, chapter: string?)
	table.insert(radioQueue, { text = text, chapter = chapter or "" })
	showRadio()
end

R.Reward.OnClientEvent:Connect(function(info: any)
	if info.kind == "grant" then
		rewardCard(clean(info.title), info.lines)
	elseif info.kind == "camera" then
		local def = Cameras.ById[info.id]
		if def then
			banner(def.name, def.color, if def.source == "drop" then "Beute des letzten Wächters" else "Neue Kamera", 2.6)
			flash(def.color, 0.35)
		end
	elseif info.kind == "page" then
		storyCard(if info.first then "TAGEBUCHSEITE GEFUNDEN" else "TAGEBUCHSEITE", info.title, info.text, PAL.Gold)
	elseif info.kind == "kill" then
		local def = Config.Enemies[info.id]
		local parts = { "+" .. fmt(info.xp or 0) .. " XP", "+" .. fmt(info.coins or 0) .. " Münzen" }
		if info.trophy and (info.trophyN or 0) > 0 then
			local t = Config.Trophies[info.trophy]
			table.insert(parts, (t and t.name or "Trophäe") .. " ×" .. info.trophyN)
		end
		if (info.shards or 0) > 0 then
			table.insert(parts, "+" .. info.shards .. " Rissscherbe" .. (if info.shards > 1 then "n" else ""))
		end
		if info.boss or info.elite then
			banner(if info.boss then "WÄCHTER BESIEGT" else "ELITE BESIEGT", if info.boss then PAL.GoldBright else PAL.Nebula, table.concat(parts, " · "), 2.4)
		else
			toast((if def then Config.MutatedName(info.id, info.mut) .. " besiegt: " else "Besiegt: ") .. table.concat(parts, " · "), PAL.GoldBright)
		end
	elseif info.kind == "box" then
		local box = Config.Boxes[info.id]
		if box then
			banner(string.upper(box.name) .. (if (info.n or 1) > 1 then " ×" .. info.n else ""), box.color, (if info.reason then clean(info.reason) .. " · " else "") .. "Öffnen unter Sammlung → Glück", 2.2)
			playSound("reveal")
		end
	elseif info.kind == "boxOpen" then
		local box = Config.Boxes[info.id]
		if box then
			flash(box.color, if info.jackpot then 0.7 else 0.35)
			sparkleBurst({ box.color, PAL.GoldBright, PAL.Ice }, if info.jackpot then 60 else 24)
			if info.jackpot then
				shake(0.6, 0.5)
			end
		end
	elseif info.kind == "radio" then
		radio(info.text, info.chapter)
	elseif info.kind == "chapter" then
		storyCard(if info.index == 0 then "PROLOG" elseif info.index == 5 then "EPILOG" else "KAPITEL " .. ROMAN[info.index], info.title, info.text, PAL.Red)
	end
end)

R.OpenForge.OnClientEvent:Connect(function()
	openWindow("Weapons", "Waffen")
end)

R.Banner.OnClientEvent:Connect(function(text: string, color: Color3)
	banner(clean(text), color)
end)

R.LevelUp.OnClientEvent:Connect(function(level: number, coins: number)
	banner("Stufe " .. level, PAL.GoldBright, "Belohnung · " .. fmt(coins) .. " Münzen", 2)
	playSound("levelup")
	local root = getRoot()
	if root then
		Effects.Ring(root.Position - Vector3.new(0, 2.5, 0), 14, PAL.GoldBright, 0.7)
	end
end)

R.Discover.OnClientEvent:Connect(function(index: number)
	pendingDiscover = index
	if state and state.planet == index then
		arrivalTitle(index, true)
		pendingDiscover = nil
	end
end)

R.AbilityState.OnClientEvent:Connect(function(cooldown: number)
	abilityCooldown = cooldown
	abilityReadyAt = os.clock() + cooldown
end)

R.Login.OnClientEvent:Connect(function(streak: number, _index: number)
	banner("Nacht " .. streak, PAL.GoldBright, "Deine Login-Serie wächst", 2)
end)

-- Rettung nach dem Umhauen: verlorenes Erz zurückholen (15 Sekunden, ehrlich und ohne Fake-Countdown-Tricks)
local reviveFrame: Frame? = nil
local function showRevive(lost: { [string]: number })
	local product = Shop.ProductByKey.Revive
	if not product or product.id == 0 then
		return
	end
	if reviveFrame then
		reviveFrame:Destroy()
	end
	local f = new("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0.16, 0), Size = Kit.size(430, 150), BackgroundColor3 = Color3.fromRGB(28, 16, 26), BackgroundTransparency = 0.05, ZIndex = 60, Parent = ui.overlay }, { Kit.corner(10), new("UIStroke", { Color = PAL.Red, Thickness = 2 }) })
	reviveFrame = f
	local parts = {}
	for _, id in Config.OreOrder do
		if (lost[id] or 0) > 0 then
			table.insert(parts, string.format('<font color="%s">%d %s</font>', hexOf(Config.Ores[id].color), lost[id], Config.Ores[id].name))
		end
	end
	Kit.display({ Text = "Erz verloren!", Position = UDim2.fromOffset(px(16), px(10)), Size = UDim2.new(1, -px(32), 0, px(28)), TextXAlignment = Enum.TextXAlignment.Left, MaxText = 26, ZIndex = 61, Parent = f })
	Kit.text({ Text = table.concat(parts, " · ") .. " ist aus deinem Beutel gefallen.", RichText = true, Position = UDim2.fromOffset(px(16), px(42)), Size = UDim2.new(1, -px(32), 0, px(36)), TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, TextColor3 = PAL.Frost, MaxText = 14, ZIndex = 61, Parent = f })
	local buy = Kit.button({ Position = UDim2.new(0, px(16), 1, -px(54)), Size = Kit.size(230, 40), ZIndex = 62, Parent = f }, PAL.Gold, function()
		buyProduct(product)
	end)
	priceText("product", product.id, function(text)
		if buy.Parent then
			buy.Text = "RETTEN · " .. string.upper(text)
		end
	end)
	Kit.button({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -px(16), 1, -px(54)), Size = Kit.size(140, 40), ZIndex = 62, Parent = f }, PAL.Frost, function()
		f:Destroy()
	end).Text = "NEIN DANKE"
	task.delay(15, function()
		if f.Parent then
			f:Destroy()
		end
	end)
end

R.Offer.OnClientEvent:Connect(function(key: string, extra: any)
	if key == "Revive" then
		showRevive(extra or {})
		return
	end
	local pass = Shop.PassByKey[key]
	if pass then
		if pass.id ~= 0 and not (state and state.passes[key]) then
			toast(pass.name .. ": " .. pass.desc, PAL.Gold)
		end
		return
	end
	task.delay(1, function()
		if not revealing then
			openWindow("Shop", "Angebote")
		end
	end)
end)

-- Durch den Riss: alles wird schwarz, ein violetter Spalt reißt auf, Stille, dann die neue Welt
R.LaunchFX.OnClientEvent:Connect(function(planetName: string, duration: number, _index: number?, viaGate: boolean?)
	closeWindows()
	stopFocus()
	if viaGate then
		flash(PAL.Nebula, 0.9)
	end
	letterbox(true)
	speedStreaks(duration * 0.5)
	shake(duration * 0.5, 0.6)
	TweenService:Create(camera, TweenInfo.new(0.8, Enum.EasingStyle.Quad), { FieldOfView = 100 }):Play()
	local black = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 1, ZIndex = 53, Parent = ui.overlay })
	local slit = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(0, px(4), 0, 0), BackgroundColor3 = PAL.Nebula, BorderSizePixel = 0, ZIndex = 54, Parent = black })
	TweenService:Create(black, TweenInfo.new(duration * 0.45), { BackgroundTransparency = 0 }):Play()
	task.delay(duration * 0.3, function()
		TweenService:Create(slit, TweenInfo.new(duration * 0.3, Enum.EasingStyle.Quint), { Size = UDim2.new(0, px(10), 1, 0) }):Play()
		banner(planetName, PAL.Nebula, "Der Riss öffnet sich", duration * 0.5)
	end)
	task.delay(duration * 0.75, function()
		TweenService:Create(slit, TweenInfo.new(0.3), { Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1 }):Play()
		TweenService:Create(black, TweenInfo.new(0.9), { BackgroundTransparency = 1 }):Play()
		TweenService:Create(camera, TweenInfo.new(0.9, Enum.EasingStyle.Quint), { FieldOfView = 70 }):Play()
		Debris:AddItem(black, 1.2)
		task.delay(0.6, function()
			if not state or state.planet == 0 then
				letterbox(false)
			end
		end)
	end)
end)

----------------------------------------------------------------------
-- Umgebung: Licht je Ort, Schneefall, Galaxie-Himmel, Schwarzes Loch, lebendige Welt
----------------------------------------------------------------------
local currentEnv = ""
local function setEnvironment(planetIndex: number)
	local key = tostring(planetIndex) .. (if blackHoleActive() then "bh" else "")
	if key == currentEnv then
		return
	end
	currentEnv = key
	local look = if planetIndex > 0 then Config.Planets[planetIndex].look elseif planetIndex < 0 then Config.MineLook else Config.EarthLook
	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
	local cc = Lighting:FindFirstChildOfClass("ColorCorrectionEffect")
	local info = TweenInfo.new(1.6, Enum.EasingStyle.Sine)
	local tint = look.tint
	local ambient = look.ambient
	if planetIndex == 0 and blackHoleActive() then
		tint = Color3.fromRGB(205, 180, 255)
		ambient = Color3.fromRGB(34, 22, 52)
	end
	TweenService:Create(Lighting, info, { ClockTime = look.clock, Brightness = look.brightness, Ambient = ambient, OutdoorAmbient = look.outdoor }):Play()
	if atmosphere then
		TweenService:Create(atmosphere, info, { Density = look.density, Color = look.atmos, Decay = look.decay, Haze = look.haze, Glare = look.glare }):Play()
	end
	if cc then
		TweenService:Create(cc, info, { TintColor = tint }):Play()
	end
	local musicId = if planetIndex > 0 then Config.Planets[planetIndex].music elseif planetIndex < 0 then 0 else Config.EarthMusic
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
	Color = ColorSequence.new(Color3.fromRGB(190, 196, 210)),
	LightEmission = 0.1,
	Size = NumberSequence.new(0.22),
	Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.15, 0.35), NumberSequenceKeypoint.new(1, 0.5) }),
	Rate = if isTouch then 70 else 140,
	Lifetime = NumberRange.new(8, 11),
	Speed = NumberRange.new(3, 6),
	SpreadAngle = Vector2.new(20, 20),
	EmissionDirection = Enum.NormalId.Bottom,
	Acceleration = Vector3.new(1.5, -0.5, 0.8),
	Rotation = NumberRange.new(0, 360),
	RotSpeed = NumberRange.new(-40, 40),
	Parent = snowAnchor,
})

-- Galaxie-Himmel: Milchstraßen-Band und Nebel als ferne Billboards, die mit der Kamera wandern
local skyAnchor = new("Part", { Name = "GalaxySky", Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, Transparency = 1, Size = Vector3.one, Parent = workspace })
local SKY_DIST = 2600
local function softBlob(parent: Instance, color: Color3, strength: number, rotation: number)
	for k = 0, 1 do
		local f = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 1), BackgroundColor3 = color, BorderSizePixel = 0, Rotation = rotation, Parent = parent }, { Kit.round() })
		new("UIGradient", { Rotation = k * 90, Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.5, 1 - strength), NumberSequenceKeypoint.new(1, 1) }), Parent = f })
	end
end
local skyBoards = {}
do
	local rng = Random.new(1225)
	-- das Band verläuft schräg über den Himmel
	local bandAxis = CFrame.Angles(math.rad(62), math.rad(30), math.rad(18))
	local palette = { Color3.fromRGB(110, 90, 200), Color3.fromRGB(60, 120, 170), Color3.fromRGB(170, 120, 200), Color3.fromRGB(90, 70, 140), Color3.fromRGB(200, 150, 130) }
	for i = 1, 26 do
		local a = (i / 26) * math.pi * 2
		local dir = (bandAxis * CFrame.Angles(0, a, 0)).LookVector + Vector3.new(0, rng:NextNumber(-0.08, 0.08), 0)
		if dir.Y < -0.05 then
			continue
		end
		local att = new("Attachment", { Position = dir.Unit * SKY_DIST, Parent = skyAnchor })
		local w = rng:NextNumber(700, 1300)
		local bb = new("BillboardGui", { Size = UDim2.fromScale(w, w * rng:NextNumber(0.35, 0.6)), LightInfluence = 0, Brightness = 1, MaxDistance = 1e6, Adornee = skyAnchor, Parent = att })
		bb.Adornee = nil
		softBlob(bb, palette[rng:NextInteger(1, #palette)], rng:NextNumber(0.1, 0.22), rng:NextNumber(-25, 25))
		-- dichte Sternwolke im Band
		for _ = 1, 14 do
			local sz = rng:NextNumber(0.004, 0.012)
			new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(rng:NextNumber(0.1, 0.9), rng:NextNumber(0.2, 0.8)), Size = UDim2.fromScale(sz, sz * 2), BackgroundColor3 = Color3.fromRGB(230, 230, 255), BackgroundTransparency = rng:NextNumber(0.1, 0.5), BorderSizePixel = 0, Parent = bb }, { Kit.round() })
		end
		table.insert(skyBoards, bb)
	end
	-- zwei große, ferne Nebel
	for _, n in { { dir = Vector3.new(-0.6, 0.45, -0.5), color = Color3.fromRGB(150, 60, 140), size = 1800 }, { dir = Vector3.new(0.7, 0.35, 0.4), color = Color3.fromRGB(40, 110, 150), size = 1500 } } do
		local att = new("Attachment", { Position = n.dir.Unit * SKY_DIST, Parent = skyAnchor })
		local bb = new("BillboardGui", { Size = UDim2.fromScale(n.size, n.size * 0.6), LightInfluence = 0, MaxDistance = 1e6, Parent = att })
		softBlob(bb, n.color, 0.16, 12)
		softBlob(bb, n.color:Lerp(Color3.new(1, 1, 1), 0.3), 0.08, -30)
		table.insert(skyBoards, bb)
	end
end

-- Schwarzes Loch: Schatten, Photonenring, gekrümmte Akkretionsscheibe (vorn und hinten), Doppler-Helligkeit
local blackHole = { gui = nil :: BillboardGui?, scale = nil :: UIScale?, disks = {} :: { UIGradient }, motes = {} :: { any }, shown = 0 }
local function buildBlackHole()
	local bh = Config.BlackHole
	local anchor = new("Part", { Name = "BlackHoleVisual", Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, Transparency = 1, Size = Vector3.one, Position = bh.position, Parent = workspace })
	local gui = new("BillboardGui", { Size = UDim2.fromScale(bh.size, bh.size), LightInfluence = 0, MaxDistance = 1e6, Enabled = false, Parent = anchor })
	local holder = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = gui })
	local scale = new("UIScale", { Scale = 0.2, Parent = holder })
	local function ellipse(parent: Instance, w: number, h: number, thick: number, z: number, colors: ColorSequence): UIGradient
		local f = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(w, h), BackgroundTransparency = 1, ZIndex = z, Parent = parent }, { Kit.round() })
		local st = new("UIStroke", { Thickness = thick, Color = Color3.new(1, 1, 1), Parent = f })
		local g = new("UIGradient", { Color = colors, Parent = st })
		return g
	end
	local hot = ColorSequence.new({ ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 250, 235)), ColorSequenceKeypoint.new(0.35, Color3.fromRGB(255, 190, 110)), ColorSequenceKeypoint.new(0.7, Color3.fromRGB(200, 80, 30)), ColorSequenceKeypoint.new(1, Color3.fromRGB(90, 20, 10)) })
	-- weiches Leuchten ganz außen
	softBlob(holder, Color3.fromRGB(255, 140, 70), 0.12, 0)
	-- gelinste Rückseite der Scheibe: Ring über und unter dem Schatten
	table.insert(blackHole.disks, ellipse(holder, 0.5, 0.5, 14, 2, hot))
	-- Rückseite der Scheibe (hinter dem Loch)
	table.insert(blackHole.disks, ellipse(holder, 0.96, 0.2, 22, 1, hot))
	-- Schatten
	new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.4, 0.4), BackgroundColor3 = Color3.new(0, 0, 0), ZIndex = 3, Parent = holder }, { Kit.round() })
	-- Photonenring: dünn und grell
	local photon = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.42, 0.42), BackgroundTransparency = 1, ZIndex = 4, Parent = holder }, { Kit.round() })
	new("UIStroke", { Thickness = 3, Color = Color3.fromRGB(255, 240, 220), Transparency = 0.1, Parent = photon })
	-- Vorderseite der Scheibe: nur die untere Hälfte liegt vor dem Schatten
	local front = new("Frame", { Position = UDim2.fromScale(0, 0.5), Size = UDim2.fromScale(1, 0.5), BackgroundTransparency = 1, ClipsDescendants = true, ZIndex = 5, Parent = holder })
	local inner = new("Frame", { Position = UDim2.fromScale(0, -1), Size = UDim2.fromScale(1, 2), BackgroundTransparency = 1, ZIndex = 5, Parent = front })
	table.insert(blackHole.disks, ellipse(inner, 0.96, 0.2, 22, 5, hot))
	table.insert(blackHole.disks, ellipse(inner, 0.7, 0.13, 10, 6, hot))
	blackHole.gui = gui
	blackHole.scale = scale
	-- Funken, die spiralförmig hineingezogen werden
	local folder = new("Folder", { Name = "BlackHoleMotes", Parent = workspace })
	local rng = Random.new(9)
	for i = 1, 36 do
		local mote = new("Part", { Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false, Shape = Enum.PartType.Ball, Size = Vector3.one * rng:NextNumber(3, 7), Material = Enum.Material.Neon, Color = if i % 3 == 0 then Color3.fromRGB(255, 220, 160) else Color3.fromRGB(255, 140, 70), Transparency = 1, Parent = folder })
		table.insert(blackHole.motes, { part = mote, t = rng:NextNumber(), speed = rng:NextNumber(0.05, 0.12), angle = rng:NextNumber(0, math.pi * 2), tilt = rng:NextNumber(-0.15, 0.15) })
	end
end
buildBlackHole()

local function updateBlackHole(now: number, dt: number, inHub: boolean)
	local warning = workspace:GetAttribute("BlackHoleWarning")
	local active = blackHoleActive()
	local target = if active then 1 elseif warning then 0.35 else 0
	if not inHub then
		target = 0
	end
	blackHole.shown += (target - blackHole.shown) * math.clamp(dt * 0.8, 0, 1)
	local gui = blackHole.gui :: BillboardGui
	gui.Enabled = blackHole.shown > 0.02
	if not gui.Enabled then
		for _, m in blackHole.motes do
			m.part.Transparency = 1
		end
		return
	end
	local scale = blackHole.scale :: UIScale
	scale.Scale = 0.2 + blackHole.shown * 0.8 + math.sin(now * 0.7) * 0.01
	for i, g in blackHole.disks do
		-- Doppler: die auf uns zukommende Seite (links) ist heller
		g.Rotation = 180 + math.sin(now * 0.3 + i) * 6
		g.Offset = Vector2.new(math.sin(now * 0.9 + i) * 0.05, 0)
	end
	local center = Config.BlackHole.position
	local radius = Config.BlackHole.size * 0.48
	for _, m in blackHole.motes do
		m.t += dt * m.speed
		if m.t > 1 then
			m.t = 0
		end
		local r = radius * (1 - m.t) + 12
		m.angle += dt * (0.6 + 2.4 * m.t)
		local pos = center + Vector3.new(math.cos(m.angle) * r, math.sin(m.angle) * r * m.tilt, math.sin(m.angle) * r * 0.25)
		m.part.Position = pos
		m.part.Transparency = 1 - blackHole.shown * (0.2 + 0.8 * math.sin(m.t * math.pi))
	end
end

-- Lebendiges Licht: flackernde Kerzen, blinzelnde Augen, treibende Irrlichter
local flickers: { [BasePart]: { light: Light?, base: number, transp: number, phase: number } } = {}
local blinkers: { BasePart } = {}
local floats: { [BasePart]: { base: CFrame, phase: number } } = {}
local function track(d: Instance)
	if not d:IsA("BasePart") then
		return
	end
	if d:GetAttribute("Flicker") then
		local l = d:FindFirstChildWhichIsA("Light")
		flickers[d] = { light = l, base = if l then l.Brightness else 0, transp = d.Transparency, phase = math.random() * 10 }
	elseif d:GetAttribute("Blink") then
		table.insert(blinkers, d)
	elseif d:GetAttribute("Float") then
		floats[d] = { base = d.CFrame, phase = math.random() * 6 }
	end
end
task.spawn(function()
	local map = workspace:WaitForChild("Map", 30)
	if not map then
		return
	end
	for _, d in map:GetDescendants() do
		track(d)
	end
	map.DescendantAdded:Connect(track)
	map.DescendantRemoving:Connect(function(d)
		if d:IsA("BasePart") then
			flickers[d] = nil
			floats[d] = nil
		end
	end)
end)

-- Angreifen und Graben (der Server prüft Reichweite, Abklingzeit, Stufe und Ziel)
local function doAttack()
	local data = state and Config.WeaponById[state.equippedWeapon] or Config.WeaponById.stick
	local now = os.clock()
	if now < nextAttackAt then
		return
	end
	nextAttackAt = now + data.cooldown
	manualToolUntil = now + 4
	stopFocus()
	equipKind("weapon")
	swingArm(player.Character, true)
	R.Attack:FireServer(camera.CFrame.LookVector)
end

local terrainParams = RaycastParams.new()
terrainParams.FilterType = Enum.RaycastFilterType.Include
terrainParams.FilterDescendantsInstances = { workspace.Terrain }

-- Wohin trifft die Spitzhacke? 1. getippte Stelle  2. Bildschirmmitte  3. vor die Füße  4. direkt darunter
local lastFarHint = 0
local function oreNodes(): Instance?
	local map = workspace:FindFirstChild("Map")
	local mine = map and map:FindFirstChild("Mine")
	return mine and mine:FindFirstChild("OreNodes")
end

-- Ziel zum Graben: angetippter Punkt, sonst ein Erzbrocken vor dir, sonst Bildmitte, sonst vor/unter dir
local function digTarget(tapRay: Ray?): (Vector3?, Vector3?, Instance?)
	local root = getRoot()
	if not root then
		return nil, nil, nil
	end
	local reach = Config.Mine.reach
	local head = root.Position + Vector3.new(0, 1.5, 0)
	local nodesFolder = oreNodes()
	terrainParams.FilterDescendantsInstances = if nodesFolder then { workspace.Terrain, nodesFolder } else { workspace.Terrain }
	local function usable(hit: RaycastResult?): boolean
		return hit ~= nil and hit.Material ~= Enum.Material.Air and hit.Material ~= Enum.Material.Water and (hit.Position - head).Magnitude <= reach + 1
	end
	local function result(hit: RaycastResult): (Vector3, Vector3, Instance?)
		return hit.Position, hit.Normal, if hit.Instance ~= workspace.Terrain then hit.Instance else nil
	end
	if tapRay then
		local hit = workspace:Raycast(tapRay.Origin, tapRay.Direction.Unit * 250, terrainParams)
		if hit and usable(hit) then
			return result(hit)
		elseif hit and hit.Material ~= Enum.Material.Air then
			-- zu weit weg: lieber Bescheid sagen als irgendwo anders zu graben
			if os.clock() - lastFarHint > 3 then
				lastFarHint = os.clock()
				toast("Zu weit weg – geh näher heran oder halte GRABEN gedrückt.", PAL.Frost)
			end
			return nil, nil, nil
		end
	end
	-- Erzbrocken in Reichweite und ungefähr vor dir haben Vorrang
	if nodesFolder then
		local best, bestScore = nil, math.huge
		local look = (camera.CFrame.LookVector * Vector3.new(1, 0, 1)).Unit
		for _, m in nodesFolder:GetChildren() do
			local pp = m:IsA("Model") and m.PrimaryPart
			if pp then
				local d = pp.Position - head
				local dist = d.Magnitude
				if dist <= reach + 1 then
					local flat = d * Vector3.new(1, 0, 1)
					local facing = if flat.Magnitude > 0.5 then flat.Unit:Dot(look) else 1
					if facing > 0.2 or dist < 5 then
						local score = dist - facing * 4
						if score < bestScore then
							best, bestScore = pp, score
						end
					end
				end
			end
		end
		if best then
			local hit = workspace:Raycast(head, (best.Position - head), terrainParams)
			if hit and hit.Instance:IsDescendantOf(best.Parent :: Instance) then
				return result(hit)
			end
		end
	end
	-- GRABEN-Knopf: direkt vor den Füßen, dann unter dir, dann geradeaus (Wand), zuletzt Bildmitte
	local flat = root.CFrame.LookVector * Vector3.new(1, 0, 1)
	for _, dir in { flat * 3 + Vector3.new(0, -8, 0), Vector3.new(0, -10, 0), flat * 7, flat * 5 + Vector3.new(0, 4, 0) } do
		local h = workspace:Raycast(head, dir, terrainParams)
		if h and usable(h) then
			return result(h)
		end
	end
	local camPos = camera.CFrame.Position
	local hit = workspace:Raycast(camPos, camera.CFrame.LookVector * ((camPos - head).Magnitude + reach), terrainParams)
	if hit and usable(hit) then
		return result(hit)
	end
	return nil, nil, nil
end

local function doDig(tapRay: Ray?)
	local now = os.clock()
	if now < nextDigAt then
		return
	end
	nextDigAt = now + Config.Mine.digCooldown + 0.02
	manualToolUntil = now + 4
	stopFocus()
	equipKind("pick")
	local pos, normal, target = digTarget(tapRay)
	if pos then
		swingArm(player.Character, false)
		R.Dig:FireServer(pos, normal, target)
	end
end

-- Tippen auf die Welt mit Waffe oder Spitzhacke in der Hand
local mouse = player:GetMouse()
local function hookTool(tool: Instance)
	if not tool:IsA("Tool") or tool:GetAttribute("Hooked") then
		return
	end
	tool:SetAttribute("Hooked", true)
	tool.Activated:Connect(function()
		if tool:GetAttribute("WeaponId") then
			doAttack()
		elseif tool:GetAttribute("Pickaxe") then
			local ray = mouse.UnitRay
			doDig(Ray.new(ray.Origin, ray.Direction))
		end
	end)
end
local function hookContainer(container: Instance)
	for _, c in container:GetChildren() do
		hookTool(c)
	end
	container.ChildAdded:Connect(hookTool)
end
player.CharacterAdded:Connect(function(character)
	hookContainer(character)
	hookContainer(player:WaitForChild("Backpack"))
end)
if player.Character then
	hookContainer(player.Character)
	local bp = player:FindFirstChildOfClass("Backpack")
	if bp then
		hookContainer(bp)
	end
end

-- Stirnlampe in der Mine
local headlamp: PointLight? = nil
local function updateHeadlamp(on: boolean)
	local character = player.Character
	local head = character and character:FindFirstChild("Head")
	if on and head then
		if not headlamp or headlamp.Parent ~= head then
			headlamp = new("PointLight", { Name = "Headlamp", Color = Color3.fromRGB(255, 226, 180), Range = 30, Brightness = 1.3, Shadows = true, Parent = head })
		end
	elseif headlamp then
		headlamp:Destroy()
		headlamp = nil
	end
end

-- Jagd: Herzschlag, rote Ränder und ein Leitstrahl zum Lichtkreis
local heartbeat = new("Sound", { SoundId = "rbxasset://sounds/heartbeat.wav", Looped = true, Volume = 0, Parent = SoundService })
local huntVignette: Frame? = nil
local function safePoint(): Vector3?
	if not state then
		return nil
	end
	if state.planet > 0 then
		local def = Config.Planets[state.planet]
		return def.position + Vector3.new(0, 3, def.radius * 0.78)
	end
	return Vector3.new(0, 3, 0)
end

local function huntDanger(root: BasePart): number
	local folder = monstersFolder or workspace:FindFirstChild("Monsters")
	monstersFolder = folder
	if not folder then
		return 0
	end
	local danger = 0
	for _, m in folder:GetChildren() do
		if m:GetAttribute("Hunter") == player.UserId and m:IsA("Model") then
			local d = (m:GetPivot().Position - root.Position).Magnitude
			danger = math.max(danger, math.clamp(1 - (d - 4) / 50, 0.15, 1))
		end
	end
	return danger
end

local envAcc, livingAcc, aimAcc, photoLock = 0, 0, 0, 0
local danger = 0
RunService.RenderStepped:Connect(function(dt)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = getRoot()
	local now = os.clock()
	local camPos = camera.CFrame.Position

	snowAnchor.CFrame = CFrame.new(camPos + Vector3.new(0, 40, 0))
	skyAnchor.CFrame = CFrame.new(camPos)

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

	-- Sucher: scharfstellen, solange FOTO gehalten wird
	if focusing and ui.finder then
		ui.finder.Visible = true
		local target = findPhotoTarget()
		if target ~= focusTarget then
			focusTarget = target
			focusProgress = 0
			if target then
				R.Focus:FireServer(true)
			end
		end
		local tooWeak = target ~= nil and state ~= nil and state.level < Config.CaptureLevel(target:GetAttribute("EnemyId") :: string)
		if target and tooWeak then
			focusProgress = 0
			ui.finderTarget.Visible = false
			ui.finderInfo.Text = string.format("%s EINFANGEN AB LEVEL %d – BESIEGEN GEHT IMMER", string.upper(Config.Enemies[target:GetAttribute("EnemyId") :: string].name), Config.CaptureLevel(target:GetAttribute("EnemyId") :: string))
		elseif target and now >= photoLock then
			local id = target:GetAttribute("EnemyId") :: string
			local def = Config.Enemies[id]
			local need = Config.FocusTime(id, if state then state.upgrades.lens or 0 else 0, myCamera().focus)
			focusProgress = math.min(1, focusProgress + dt / need)
			local height = target:GetAttribute("Height") or 6
			local sp, onScreen = camera:WorldToScreenPoint(target:GetPivot().Position + Vector3.new(0, height * 0.55, 0))
			ui.finderTarget.Visible = onScreen
			ui.finderTarget.Position = UDim2.fromOffset(sp.X, sp.Y)
			local ring = 70 + (1 - focusProgress) * 110
			ui.finderTarget.Size = UDim2.fromOffset(px(ring), px(ring))
			ui.finderStroke.Color = if focusProgress >= 0.98 then PAL.GoldBright else PAL.Ice
			ui.finderName.Text = (if def then def.name .. " · " .. def.rarity else "?")
			ui.finderInfo.Text = string.format("SCHARFSTELLEN  %d %%", math.floor(focusProgress * 100))
			if focusProgress >= 1 then
				photoLock = now + 0.8
				focusProgress = 0
				R.Photo:FireServer(camera.CFrame.LookVector, target:GetAttribute("Uid"))
			end
		else
			focusProgress = math.max(0, focusProgress - dt * Config.Photo.decay)
			ui.finderTarget.Visible = false
			ui.finderInfo.Text = if target then "BLITZ LÄDT …" else "KEIN MONSTER IM SUCHER – NÄHER RAN, DIREKT ANSEHEN"
		end
		ui.photoRingStroke.Transparency = 1 - focusProgress
	elseif ui.finder and ui.finder.Visible then
		ui.finder.Visible = false
		ui.photoRingStroke.Transparency = 1
	end

	-- Blickrichtung an den Server (Monster schleichen nur, wenn du wegsiehst)
	aimAcc += dt
	if aimAcc >= 0.2 and (inDimension() or blackHoleActive()) then
		aimAcc = 0
		R.Aim:FireServer(camera.CFrame.LookVector)
	end

	-- Jagd-Anzeige
	if root then
		local target = huntDanger(root)
		danger += (target - danger) * math.clamp(dt * 4, 0, 1)
		heartbeat.Volume = danger * 0.9
		heartbeat.PlaybackSpeed = 0.9 + danger * 0.7
		if danger > 0.02 and not heartbeat.IsPlaying then
			heartbeat:Play()
		elseif danger <= 0.02 and heartbeat.IsPlaying then
			heartbeat:Stop()
		end
		if ui.overlay then
			if not huntVignette or huntVignette.Parent ~= ui.overlay then
				huntVignette = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 49, Parent = ui.overlay })
				for k = 0, 3 do
					new("Frame", { AnchorPoint = Vector2.new(if k == 1 then 1 else 0, if k == 3 then 1 else 0), Position = UDim2.fromScale(if k == 1 then 1 else 0, if k == 3 then 1 else 0), Size = if k % 2 == 0 then UDim2.fromScale(1, 0.25) else UDim2.fromScale(0.2, 1), BackgroundColor3 = PAL.Red, BorderSizePixel = 0, ZIndex = 49, Parent = huntVignette }, {
						new("UIGradient", { Rotation = ({ 90, 180, 270, 0 })[k + 1], Transparency = NumberSequence.new(0, 1) }),
					})
				end
			end
			local pulse = danger * (0.55 + 0.45 * math.abs(math.sin(now * (3 + danger * 5))))
			for _, f in (huntVignette :: Frame):GetChildren() do
				if f:IsA("Frame") then
					f.BackgroundTransparency = 1 - pulse * 0.6
				end
			end
		end
	end

	-- lebendige Welt (10 × pro Sekunde reicht)
	livingAcc += dt
	if livingAcc >= 0.1 then
		local step = livingAcc
		livingAcc = 0
		for p, f in flickers do
			if (p.Position - camPos).Magnitude < 75 then
				local n = 0.75 + 0.25 * math.sin(now * 9 + f.phase) * math.sin(now * 3.3 + f.phase * 2)
				if math.random() < 0.015 then
					n = 0.1
				end
				if f.light then
					(f.light :: Light).Brightness = f.base * n
				end
				p.Transparency = math.clamp(f.transp + (1 - n) * 0.5, 0, 1)
			end
		end
		for _, p in blinkers do
			if p.Parent then
				p.Transparency = if math.sin(now * 0.9 + p.Position.X) > 0.93 then 1 else 0
			end
		end
		for p, f in floats do
			p.CFrame = f.base * CFrame.new(math.sin(now * 0.5 + f.phase) * 2, math.sin(now * 0.9 + f.phase) * 1.2, math.cos(now * 0.4 + f.phase) * 2)
		end
		for _, model in CollectionService:GetTagged("GalleryDisplay") do
			local base = model:GetAttribute("BaseCF")
			if model:IsA("Model") and typeof(base) == "CFrame" and (base.Position - camPos).Magnitude < 120 then
				local style = model:GetAttribute("Style")
				local phase = base.Position.X * 0.13 + base.Position.Z * 0.07
				local floaty = style == "wraith" or style == "witch"
				local lift = if floaty then 0.6 + math.sin(now * 1.2 + phase) * 0.4 else 0
				-- sie stehen still – und drehen manchmal ganz langsam den Kopf zu dir
				local toCam = (camPos - base.Position) * Vector3.new(1, 0, 1)
				local turn = 0
				if toCam.Magnitude < 30 and toCam.Magnitude > 0.1 then
					local localDir = base:VectorToObjectSpace(toCam.Unit)
					turn = math.clamp(math.atan2(-localDir.X, -localDir.Z), -0.7, 0.7)
				end
				model:PivotTo(base * CFrame.new(0, lift, 0) * CFrame.Angles(0, turn + math.sin(now * 0.3 + phase) * 0.04, 0))
			end
		end
		updateBlackHole(now, step, state == nil or state.planet == 0)
	end
	if holdAttack then
		doAttack()
	end
	if holdDig then
		doDig(nil)
	end

	envAcc += dt
	if envAcc < 0.25 or not root or not humanoid then
		return
	end
	envAcc = 0
	local onPlanet = state ~= nil and state.planet > 0
	local underground = not onPlanet and root.Position.Y < -5 and Config.InMineArea(root.Position)
	snowfall.Enabled = (not onPlanet or state.planet == 1) and not underground
	setEnvironment(if onPlanet then state.planet elseif underground then -1 else 0)

	updateHeadlamp(inMine() or root.Position.Y < -6)
	-- in engen Schächten und Höhlen näher heran: sonst springt die Kamera ständig an der Felswand hin und her
	local wantZoom = if underground or inMine() then 16 else 60
	if player.CameraMaxZoomDistance ~= wantZoom then
		player.CameraMaxZoomDistance = wantZoom
	end
	if ui.hp then
		ui.hp.Text = tostring(math.ceil(humanoid.Health))
	end

	-- passendes Werkzeug in die Hand: Mine = Waffe, Schneefeld = Spitzhacke, Dimension = Kamera
	if os.clock() > manualToolUntil then
		local tool = character:FindFirstChildOfClass("Tool")
		local want: string? = nil
		if inMine() then
			want = "weapon"
		elseif onPlanet or blackHoleActive() then
			want = "camera"
		elseif Config.InMineArea(root.Position) then
			want = "pick"
		end
		if want then
			if not tool then
				equipKind(want)
			end
		elseif tool then
			humanoid:UnequipTools()
		end
	end

	if state then
		if context() ~= ui.actionKey then
			refresh()
		end
		local hunted = danger > 0.05 or (state.carry and #state.carry.list > 0)
		local goal: Vector3? = nil
		if hunted then
			goal = safePoint()
		elseif state.tutorial then
			goal = state.tutorial.target
		elseif state.mission and state.mission.target and (state.mission.target - root.Position).Magnitude > 22 then
			goal = state.mission.target
		end
		updateGuide(goal)
	end
end)

-- Tastatur am PC: E halten = Foto, F = Notblitz, Q = Angriff, R = Graben
local KEYS = { [Enum.KeyCode.B] = "Base", [Enum.KeyCode.P] = "Planets", [Enum.KeyCode.C] = "Collection", [Enum.KeyCode.G] = "Collection", [Enum.KeyCode.J] = "Quests", [Enum.KeyCode.V] = "Weapons", [Enum.KeyCode.N] = "Shop" }
-- Q halten = Angriff, R halten = Graben
UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	local key = input.KeyCode
	if key == Enum.KeyCode.E then
		startFocus()
	elseif key == Enum.KeyCode.Q then
		holdAttack = true
	elseif key == Enum.KeyCode.R then
		holdDig = true
	elseif key == Enum.KeyCode.F then
		if os.clock() >= abilityReadyAt then
			R.Emergency:FireServer()
		end
	elseif KEYS[key] then
		openWindow(KEYS[key], if key == Enum.KeyCode.G then "Eier" else nil)
	elseif key == Enum.KeyCode.H then
		R.Teleport:FireServer("base")
	elseif key == Enum.KeyCode.Escape then
		closeWindows()
	end
end)
UserInputService.InputEnded:Connect(function(input)
	if input.KeyCode == Enum.KeyCode.E then
		stopFocus()
	elseif input.KeyCode == Enum.KeyCode.Q then
		holdAttack = false
	elseif input.KeyCode == Enum.KeyCode.R then
		holdDig = false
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
