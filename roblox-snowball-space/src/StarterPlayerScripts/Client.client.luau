-- Client: HUD, Shop, Planeten-Menü, Sammlung, Effekte. Funktioniert auf PC, Tablet und Handy.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")
local SoundService = game:GetService("SoundService")
local MarketplaceService = game:GetService("MarketplaceService")
local Debris = game:GetService("Debris")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local Util = require(ReplicatedStorage.Shared:WaitForChild("Util"))
local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local state: any = nil

local FONT = Enum.Font.FredokaOne
local PANEL = Color3.fromRGB(18, 22, 40)

----------------------------------------------------------------------
-- UI-Helfer
----------------------------------------------------------------------
local function new(className: string, props: { [string]: any }, children: { Instance }?): any
	local inst = Instance.new(className)
	for k, v in props do
		if k ~= "Parent" then
			(inst :: any)[k] = v
		end
	end
	if children then
		for _, child in children do
			child.Parent = inst
		end
	end
	if props.Parent then
		inst.Parent = props.Parent
	end
	return inst
end

local function corner(r: number): UICorner
	return new("UICorner", { CornerRadius = UDim.new(0, r) })
end

local function stroke(color: Color3, thickness: number, transparency: number): UIStroke
	return new("UIStroke", { Color = color, Thickness = thickness, Transparency = transparency, ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
end

local function label(props: { [string]: any }): TextLabel
	local defaults = {
		BackgroundTransparency = 1,
		Font = FONT,
		TextColor3 = Color3.new(1, 1, 1),
		TextScaled = true,
		TextStrokeTransparency = 0.6,
	}
	for k, v in props do
		defaults[k] = v
	end
	return new("TextLabel", defaults)
end

local function button(props: { [string]: any }, color: Color3): TextButton
	local defaults = {
		BackgroundColor3 = color,
		Font = FONT,
		TextColor3 = Color3.new(1, 1, 1),
		TextScaled = true,
		AutoButtonColor = true,
		TextStrokeTransparency = 0.5,
	}
	for k, v in props do
		defaults[k] = v
	end
	local b = new("TextButton", defaults, {
		corner(12),
		stroke(Color3.new(1, 1, 1), 2, 0.6),
		new("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6), PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 4) }),
	})
	return b
end

----------------------------------------------------------------------
-- Sounds
----------------------------------------------------------------------
local SOUNDS = {
	flake = { "rbxasset://sounds/electronicpingshort.wav", 1.2, 0.35 },
	golden = { "rbxasset://sounds/electronicpingshort.wav", 1.8, 0.6 },
	collect = { "rbxasset://sounds/electronicpingshort.wav", 0.8, 0.7 },
	capture = { "rbxasset://sounds/victory.wav", 1, 0.6 },
	chest = { "rbxasset://sounds/electronicpingshort.wav", 0.6, 0.7 },
	upgrade = { "rbxasset://sounds/button.wav", 1, 0.7 },
	launch = { "rbxasset://sounds/Rocket whoosh 01.wav", 0.8, 0.9 },
	boss = { "rbxasset://sounds/HalloweenGhost.wav", 0.8, 0.8 },
	hit = { "rbxasset://sounds/hit.wav", 1, 0.5 },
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

----------------------------------------------------------------------
-- Grund-GUI
----------------------------------------------------------------------
local gui = new("ScreenGui", {
	Name = "HUD",
	ResetOnSpawn = false,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	Parent = player:WaitForChild("PlayerGui"),
})
local uiScale = new("UIScale", { Parent = gui })
local function rescale()
	local vp = camera.ViewportSize
	uiScale.Scale = math.clamp(math.min(vp.X / 1280, vp.Y / 760), 0.55, 1.25)
end
rescale()
camera:GetPropertyChangedSignal("ViewportSize"):Connect(rescale)

-- Oben links: Münzen & Schnee
local stats = new("Frame", {
	Position = UDim2.fromOffset(12, 12),
	Size = UDim2.fromOffset(290, 148),
	BackgroundColor3 = PANEL,
	BackgroundTransparency = 0.2,
	Parent = gui,
}, { corner(16), stroke(Color3.new(1, 1, 1), 2, 0.75) })
local coinsLabel = label({ Text = "💰 0", Position = UDim2.fromOffset(14, 8), Size = UDim2.new(1, -28, 0, 40), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Color3.fromRGB(255, 220, 70), Parent = stats })
local incomeLabel = label({ Text = "+0/s", Position = UDim2.fromOffset(14, 48), Size = UDim2.new(1, -28, 0, 24), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Color3.fromRGB(120, 255, 140), Parent = stats })
local snowLabel = label({ Text = "❄️ 0 Schnee", Position = UDim2.fromOffset(14, 78), Size = UDim2.new(1, -28, 0, 28), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Color3.fromRGB(170, 225, 255), Parent = stats })
local powerLabel = label({ Text = "🚀 Kraft 0", Position = UDim2.fromOffset(14, 110), Size = UDim2.new(1, -28, 0, 26), TextXAlignment = Enum.TextXAlignment.Left, Parent = stats })

-- Oben Mitte: Fortschritt zum nächsten Planeten
local progress = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 12),
	Size = UDim2.fromOffset(440, 74),
	BackgroundColor3 = PANEL,
	BackgroundTransparency = 0.2,
	Parent = gui,
}, { corner(16), stroke(Color3.new(1, 1, 1), 2, 0.75) })
local progressTitle = label({ Text = "Nächster Planet", Position = UDim2.fromOffset(12, 6), Size = UDim2.new(1, -24, 0, 24), Parent = progress })
local barBg = new("Frame", { Position = UDim2.fromOffset(12, 36), Size = UDim2.new(1, -24, 0, 26), BackgroundColor3 = Color3.fromRGB(8, 10, 20), Parent = progress }, { corner(13) })
local barFill = new("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = Color3.fromRGB(90, 190, 255), Parent = barBg }, {
	corner(13),
	new("UIGradient", { Color = ColorSequence.new(Color3.fromRGB(80, 200, 255), Color3.fromRGB(170, 110, 255)) }),
})
local barText = label({ Text = "0 / 30", Size = UDim2.fromScale(1, 1), ZIndex = 3, Parent = barBg })

-- Links: Menü-Knöpfe
local menu = new("Frame", {
	Position = UDim2.fromOffset(12, 172),
	Size = UDim2.fromOffset(150, 290),
	BackgroundTransparency = 1,
	Parent = gui,
}, { new("UIListLayout", { Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder }) })
local shopButton = button({ Text = "🛒 Shop", Size = UDim2.fromOffset(150, 62), LayoutOrder = 1, Parent = menu }, Color3.fromRGB(40, 170, 80))
local planetsButton = button({ Text = "🌍 Planeten", Size = UDim2.fromOffset(150, 62), LayoutOrder = 2, Parent = menu }, Color3.fromRGB(40, 130, 230))
local collectionButton = button({ Text = "👻 Sammlung", Size = UDim2.fromOffset(150, 62), LayoutOrder = 3, Parent = menu }, Color3.fromRGB(140, 70, 220))
local baseButton = button({ Text = "🏠 Basis", Size = UDim2.fromOffset(150, 62), LayoutOrder = 4, Parent = menu }, Color3.fromRGB(230, 140, 30))

----------------------------------------------------------------------
-- Fenster
----------------------------------------------------------------------
local showToast: (string, Color3?) -> () -- wird weiter unten gesetzt
local windows: { [string]: Frame } = {}

local function makeWindow(name: string, title: string, color: Color3): ScrollingFrame
	local frame = new("Frame", {
		Name = name,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.52),
		Size = UDim2.fromOffset(600, 470),
		BackgroundColor3 = PANEL,
		BackgroundTransparency = 0.05,
		Visible = false,
		ZIndex = 10,
		Parent = gui,
	}, { corner(20), stroke(color, 3, 0.1) })
	local header = new("Frame", { Size = UDim2.new(1, 0, 0, 58), BackgroundColor3 = color, ZIndex = 10, Parent = frame }, { corner(20) })
	label({ Text = title, Position = UDim2.fromOffset(18, 8), Size = UDim2.new(1, -90, 0, 42), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 11, Parent = header })
	local close = button({ Text = "✕", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 8), Size = UDim2.fromOffset(44, 42), ZIndex = 11, Parent = header }, Color3.fromRGB(210, 50, 60))
	close.MouseButton1Click:Connect(function()
		frame.Visible = false
	end)
	local list = new("ScrollingFrame", {
		Position = UDim2.fromOffset(14, 70),
		Size = UDim2.new(1, -28, 1, -84),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 8,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ZIndex = 10,
		Parent = frame,
	})
	windows[name] = frame
	return list
end

local function toggleWindow(name: string)
	for n, w in windows do
		w.Visible = (n == name) and not w.Visible
	end
end

-- Shop
local shopList = makeWindow("Shop", "🛒 Shop – Upgrades", Color3.fromRGB(40, 170, 80))
new("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder, Parent = shopList })
local shopRows: { [string]: { level: TextLabel, effect: TextLabel, buy: TextButton } } = {}
for i, def in Config.Upgrades do
	local row = new("Frame", { Size = UDim2.new(1, -10, 0, 78), BackgroundColor3 = Color3.fromRGB(35, 42, 70), LayoutOrder = i, ZIndex = 10, Parent = shopList }, { corner(14) })
	label({ Text = def.icon .. " " .. def.name, Position = UDim2.fromOffset(12, 6), Size = UDim2.new(0.62, -12, 0, 30), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 11, Parent = row })
	local level = label({ Text = "Lvl 0", Position = UDim2.fromOffset(12, 38), Size = UDim2.new(0.62, -12, 0, 16), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Color3.fromRGB(180, 190, 220), ZIndex = 11, Parent = row })
	local effect = label({ Text = "", Position = UDim2.fromOffset(12, 56), Size = UDim2.new(0.62, -12, 0, 16), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Color3.fromRGB(130, 255, 150), ZIndex = 11, Parent = row })
	local buy = button({ Text = "Kaufen", AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0), Size = UDim2.new(0.36, -10, 0, 56), ZIndex = 11, Parent = row }, Color3.fromRGB(255, 180, 30))
	buy.MouseButton1Click:Connect(function()
		local ok, msg = Remotes.BuyUpgrade:InvokeServer(def.id)
		if not ok then
			playSound("hit")
		end
		if msg then
			showToast(msg, if ok then Color3.fromRGB(130, 255, 150) else Color3.fromRGB(255, 140, 140))
		end
		buy.Text = if ok then "✔" else "✖"
		task.delay(0.4, function()
			if state then
				local lvl = state.upgrades[def.id] or 0
				buy.Text = if lvl >= def.max then "MAX" else "💰 " .. Util.Format(Config.UpgradeCost(def, lvl))
			end
		end)
	end)
	shopRows[def.id] = { level = level, effect = effect, buy = buy }
end
-- Game Passes (nur wenn IDs eingetragen sind)
local passOrder = 100
for passName, passId in Config.GamePasses do
	if passId ~= 0 then
		passOrder += 1
		local text = if passName == "DoubleCoins" then "⭐ 2× Münzen (Game Pass)" else "⭐ 2× Schnee (Game Pass)"
		local b = button({ Text = text, Size = UDim2.new(1, -10, 0, 56), LayoutOrder = passOrder, ZIndex = 11, Parent = shopList }, Color3.fromRGB(230, 160, 20))
		b.MouseButton1Click:Connect(function()
			MarketplaceService:PromptGamePassPurchase(player, passId)
		end)
	end
end

-- Planeten
local planetList = makeWindow("Planets", "🌍 Planeten", Color3.fromRGB(40, 130, 230))
new("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder, Parent = planetList })
label({
	Text = "Sammle Schnee im Schneefeld und starte an der Rampe. Je mehr Startkraft, desto weiter fliegst du! Erreichte Planeten kannst du hier jederzeit besuchen.",
	Size = UDim2.new(1, -10, 0, 54),
	TextColor3 = Color3.fromRGB(190, 210, 240),
	TextWrapped = true,
	LayoutOrder = 0,
	ZIndex = 11,
	Parent = planetList,
})
local planetRows: { { status: TextLabel, go: TextButton } } = {}
for i, def in Config.Planets do
	local row = new("Frame", { Size = UDim2.new(1, -10, 0, 78), BackgroundColor3 = Color3.fromRGB(35, 42, 70), LayoutOrder = i, ZIndex = 10, Parent = planetList }, { corner(14), stroke(def.accentColor, 2, 0.3) })
	label({ Text = "🪐 " .. def.name, Position = UDim2.fromOffset(12, 6), Size = UDim2.new(0.62, -12, 0, 32), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = def.accentColor, ZIndex = 11, Parent = row })
	local names = {}
	for _, id in def.enemies do
		table.insert(names, Config.Enemies[id].name)
	end
	if def.boss then
		table.insert(names, "Boss: " .. Config.Enemies[def.boss].name)
	end
	local status = label({ Text = table.concat(names, ", "), Position = UDim2.fromOffset(12, 42), Size = UDim2.new(0.62, -12, 0, 28), TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true, TextColor3 = Color3.fromRGB(190, 200, 225), ZIndex = 11, Parent = row })
	local go = button({ Text = "🔒", AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0), Size = UDim2.new(0.36, -10, 0, 56), ZIndex = 11, Parent = row }, Color3.fromRGB(80, 85, 100))
	go.MouseButton1Click:Connect(function()
		if state and state.maxPlanet >= i then
			Remotes.Teleport:FireServer(i)
			toggleWindow("Planets")
		end
	end)
	planetRows[i] = { status = status, go = go }
end

-- Sammlung
local collectionList = makeWindow("Collection", "👻 Monster-Sammlung", Color3.fromRGB(140, 70, 220))
local statsLine = label({ Text = "", Size = UDim2.new(1, -10, 0, 28), LayoutOrder = 0, ZIndex = 11, TextColor3 = Color3.fromRGB(200, 210, 240), Parent = collectionList })
local grid = new("Frame", { Size = UDim2.new(1, -10, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = 1, ZIndex = 10, Parent = collectionList }, {
	new("UIGridLayout", { CellSize = UDim2.fromOffset(172, 96), CellPadding = UDim2.fromOffset(8, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
})
new("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder, Parent = collectionList })
local enemyOrder = {}
for id in Config.Enemies do
	table.insert(enemyOrder, id)
end
table.sort(enemyOrder, function(a, b)
	return Config.Enemies[a].income < Config.Enemies[b].income
end)
local collectionCells: { [string]: { name: TextLabel, info: TextLabel, card: Frame } } = {}
for i, id in enemyOrder do
	local def = Config.Enemies[id]
	local card = new("Frame", { BackgroundColor3 = Color3.fromRGB(35, 42, 70), LayoutOrder = i, ZIndex = 10, Parent = grid }, { corner(12), stroke(Config.RarityColors[def.rarity], 2, 0.2) })
	local name = label({ Text = "???", Position = UDim2.fromOffset(8, 6), Size = UDim2.new(1, -16, 0, 40), TextWrapped = true, ZIndex = 11, Parent = card })
	local info = label({ Text = def.rarity, Position = UDim2.fromOffset(8, 50), Size = UDim2.new(1, -16, 0, 38), TextWrapped = true, TextColor3 = Config.RarityColors[def.rarity], ZIndex = 11, Parent = card })
	collectionCells[id] = { name = name, info = info, card = card }
end

shopButton.MouseButton1Click:Connect(function()
	toggleWindow("Shop")
end)
planetsButton.MouseButton1Click:Connect(function()
	toggleWindow("Planets")
end)
collectionButton.MouseButton1Click:Connect(function()
	toggleWindow("Collection")
end)
baseButton.MouseButton1Click:Connect(function()
	Remotes.Teleport:FireServer("base")
end)

----------------------------------------------------------------------
-- Meldungen (Toasts), Banner, Effekte
----------------------------------------------------------------------
local toasts = new("Frame", {
	Name = "Toasts",
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -100),
	Size = UDim2.fromOffset(640, 260),
	BackgroundTransparency = 1,
	ZIndex = 20,
	Parent = gui,
}, { new("UIListLayout", { Padding = UDim.new(0, 6), VerticalAlignment = Enum.VerticalAlignment.Bottom, HorizontalAlignment = Enum.HorizontalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder }) })
local toastCounter = 0

local function toast(text: string, color: Color3?)
	toastCounter += 1
	local items = {}
	for _, c in toasts:GetChildren() do
		if c:IsA("Frame") then
			table.insert(items, c)
		end
	end
	if #items >= 5 then
		items[1]:Destroy()
	end
	local frame = new("Frame", {
		Size = UDim2.fromOffset(620, 40),
		BackgroundColor3 = PANEL,
		BackgroundTransparency = 0.15,
		LayoutOrder = toastCounter,
		ZIndex = 20,
		Parent = toasts,
	}, { corner(12), stroke(color or Color3.new(1, 1, 1), 2, 0.3) })
	local text_ = label({ Text = text, Size = UDim2.new(1, -20, 1, -8), Position = UDim2.fromOffset(10, 4), TextColor3 = color or Color3.new(1, 1, 1), ZIndex = 21, Parent = frame })
	task.delay(4, function()
		if frame.Parent then
			TweenService:Create(frame, TweenInfo.new(0.4), { BackgroundTransparency = 1 }):Play()
			TweenService:Create(text_, TweenInfo.new(0.4), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
			Debris:AddItem(frame, 0.45)
		end
	end)
end

showToast = toast

local flash = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(1, 1, 1), BackgroundTransparency = 1, ZIndex = 30, Parent = gui })
local hurt = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(255, 0, 0), BackgroundTransparency = 1, ZIndex = 29, Parent = gui })
local banner = label({
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.3),
	Size = UDim2.fromOffset(800, 90),
	Text = "",
	TextColor3 = Color3.fromRGB(255, 230, 90),
	TextStrokeTransparency = 0,
	TextTransparency = 1,
	ZIndex = 31,
	Parent = gui,
})

local function showBanner(text: string, seconds: number)
	banner.Text = text
	banner.TextTransparency = 0
	banner.TextStrokeTransparency = 0
	banner.Size = UDim2.fromOffset(500, 60)
	TweenService:Create(banner, TweenInfo.new(0.35, Enum.EasingStyle.Back), { Size = UDim2.fromOffset(800, 90) }):Play()
	task.delay(seconds, function()
		TweenService:Create(banner, TweenInfo.new(0.5), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
	end)
end

local shakeUntil = 0
local shakeStrength = 0
local function shake(seconds: number, strength: number)
	shakeUntil = math.max(shakeUntil, os.clock() + seconds)
	shakeStrength = math.max(shakeStrength, strength)
end

-- Schwebende Texte in der Welt (+10 💰, Schaden ...)
local function worldPopup(position: Vector3, text: string, color: Color3)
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
	local bb = new("BillboardGui", { Size = UDim2.fromOffset(160, 44), AlwaysOnTop = true, LightInfluence = 0, MaxDistance = 150, Parent = anchor })
	local t = label({ Text = text, Size = UDim2.fromScale(1, 1), TextColor3 = color, TextStrokeTransparency = 0, Parent = bb })
	TweenService:Create(bb, TweenInfo.new(1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { StudsOffset = Vector3.new(0, 4, 0) }):Play()
	TweenService:Create(t, TweenInfo.new(1, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
	Debris:AddItem(anchor, 1.1)
end

----------------------------------------------------------------------
-- Status aktualisieren
----------------------------------------------------------------------
local function targetPlanet(power: number): (number?, number?)
	local reach, nextIndex = nil, nil
	for i, def in Config.Planets do
		if power >= def.required then
			reach = i
		elseif not nextIndex then
			nextIndex = i
		end
	end
	return reach, nextIndex
end

local function refresh()
	if not state then
		return
	end
	coinsLabel.Text = "💰 " .. Util.Format(state.coins)
	incomeLabel.Text = string.format("+%s/s · Tresor %s", Util.Format(state.income), Util.Format(state.vault))
	snowLabel.Text = string.format("❄️ %s Schnee (+%s/Flocke)", Util.Format(state.snow), Util.Format(Config.SnowPerFlake(state.upgrades.growth or 0)))
	local reach, nextIndex = targetPlanet(state.power)
	powerLabel.Text = "🚀 Kraft " .. Util.Format(state.power) .. (if reach then " → " .. Config.Planets[reach].name else "")

	if nextIndex then
		local def = Config.Planets[nextIndex]
		progressTitle.Text = "Nächstes Ziel: " .. def.name
		progressTitle.TextColor3 = def.accentColor
		barFill.Size = UDim2.fromScale(math.clamp(state.power / def.required, 0, 1), 1)
		barText.Text = Util.Format(state.power) .. " / " .. Util.Format(def.required) .. " Startkraft"
	else
		progressTitle.Text = "Du erreichst alle Planeten! 🚀"
		progressTitle.TextColor3 = Color3.fromRGB(255, 220, 90)
		barFill.Size = UDim2.fromScale(1, 1)
		barText.Text = Util.Format(state.power) .. " Startkraft"
	end

	for _, def in Config.Upgrades do
		local row = shopRows[def.id]
		local lvl = state.upgrades[def.id] or 0
		row.level.Text = string.format("Lvl %d / %d · %s", lvl, def.max, def.desc)
		if lvl >= def.max then
			row.effect.Text = Config.UpgradeEffectText(def.id, lvl)
			row.buy.Text = "MAX"
			row.buy.BackgroundColor3 = Color3.fromRGB(90, 90, 110)
		else
			row.effect.Text = Config.UpgradeEffectText(def.id, lvl) .. "  →  " .. Config.UpgradeEffectText(def.id, lvl + 1)
			local cost = Config.UpgradeCost(def, lvl)
			if row.buy.Text ~= "✔" and row.buy.Text ~= "✖" then
				row.buy.Text = "💰 " .. Util.Format(cost)
			end
			row.buy.BackgroundColor3 = if state.coins >= cost then Color3.fromRGB(255, 180, 30) else Color3.fromRGB(110, 100, 80)
		end
	end

	for i, row in planetRows do
		if state.maxPlanet >= i then
			row.go.Text = "Reisen ✈️"
			row.go.BackgroundColor3 = Color3.fromRGB(40, 170, 80)
		else
			row.go.Text = "🔒 " .. Util.Format(Config.Planets[i].required) .. " Kraft"
			row.go.BackgroundColor3 = Color3.fromRGB(80, 85, 100)
		end
	end

	local slots = Config.BaseSlots(state.upgrades.base or 0)
	statsLine.Text = string.format("Besiegt: %s · Gefangen: %s · Sockel: %d", Util.Format(state.totalKills), Util.Format(state.totalCaptured), slots)
	for id, cell in collectionCells do
		local def = Config.Enemies[id]
		local count = state.monsters[id] or 0
		if count > 0 then
			cell.name.Text = def.name .. "  ×" .. count
			cell.name.TextColor3 = Color3.new(1, 1, 1)
			cell.info.Text = def.rarity .. " · +" .. Util.Format(def.income) .. "/s"
			cell.card.BackgroundColor3 = Color3.fromRGB(45, 55, 90)
		else
			cell.name.Text = "???"
			cell.name.TextColor3 = Color3.fromRGB(130, 130, 150)
			cell.info.Text = def.rarity
			cell.card.BackgroundColor3 = Color3.fromRGB(28, 32, 50)
		end
	end
end

Remotes.State.OnClientEvent:Connect(function(newState)
	state = newState
	refresh()
end)

Remotes.Notify.OnClientEvent:Connect(function(text: string, color: Color3?)
	toast(text, color)
end)

Remotes.Popup.OnClientEvent:Connect(function(position: Vector3, text: string, color: Color3)
	worldPopup(position, text, color)
end)

Remotes.Sound.OnClientEvent:Connect(function(name: string)
	playSound(name)
end)

Remotes.Hit.OnClientEvent:Connect(function(_amount: number)
	hurt.BackgroundTransparency = 0.6
	TweenService:Create(hurt, TweenInfo.new(0.35), { BackgroundTransparency = 1 }):Play()
	shake(0.2, 0.4)
	playSound("hit")
end)

Remotes.LaunchFX.OnClientEvent:Connect(function(planetName: string, duration: number)
	flash.BackgroundTransparency = 0
	TweenService:Create(flash, TweenInfo.new(0.6), { BackgroundTransparency = 1 }):Play()
	showBanner("🚀 ZIEL: " .. string.upper(planetName) .. "!", duration - 0.5)
	shake(duration, 0.6)
	TweenService:Create(camera, TweenInfo.new(0.8, Enum.EasingStyle.Quad), { FieldOfView = 100 }):Play()
	task.delay(duration, function()
		TweenService:Create(camera, TweenInfo.new(0.8, Enum.EasingStyle.Quad), { FieldOfView = 70 }):Play()
		flash.BackgroundTransparency = 0.3
		TweenService:Create(flash, TweenInfo.new(0.5), { BackgroundTransparency = 1 }):Play()
	end)
end)

----------------------------------------------------------------------
-- Umgebung: Weltraum-Licht, geringe Schwerkraft, Kamerawackeln
----------------------------------------------------------------------
local inSpace = false
local function setSpace(space: boolean)
	if space == inSpace then
		return
	end
	inSpace = space
	local goal = if space
		then { ClockTime = 0, Brightness = 2.6, Ambient = Color3.fromRGB(150, 145, 180), OutdoorAmbient = Color3.fromRGB(165, 160, 195) }
		else { ClockTime = 14, Brightness = 2.2, Ambient = Color3.fromRGB(110, 120, 140), OutdoorAmbient = Color3.fromRGB(150, 160, 180) }
	TweenService:Create(Lighting, TweenInfo.new(1.5), goal):Play()
	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
	if atmosphere then
		TweenService:Create(atmosphere, TweenInfo.new(1.5), { Density = if space then 0 else 0.18 }):Play()
	end
end

-- Fallender Schnee (nur auf der Erde, nur lokal)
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
	Rate = 220,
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
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?

	snowAnchor.CFrame = CFrame.new(camera.CFrame.Position + Vector3.new(0, 40, 0))
	snowfall.Enabled = not inSpace

	if humanoid then
		if os.clock() < shakeUntil then
			humanoid.CameraOffset = Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * shakeStrength
		elseif humanoid.CameraOffset ~= Vector3.zero then
			humanoid.CameraOffset = Vector3.zero
			shakeStrength = 0
		end
	end

	envAcc += dt
	if envAcc < 0.25 or not root or not humanoid then
		return
	end
	envAcc = 0
	setSpace(root.Position.Y > 500)
	-- Kamera weiter weg, wenn der Schneeball groß ist (sonst verdeckt er die Sicht)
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
end)

-- Tastenkürzel am PC
game:GetService("UserInputService").InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	if input.KeyCode == Enum.KeyCode.B then
		toggleWindow("Shop")
	elseif input.KeyCode == Enum.KeyCode.P then
		toggleWindow("Planets")
	elseif input.KeyCode == Enum.KeyCode.C then
		toggleWindow("Collection")
	elseif input.KeyCode == Enum.KeyCode.H then
		Remotes.Teleport:FireServer("base")
	end
end)
