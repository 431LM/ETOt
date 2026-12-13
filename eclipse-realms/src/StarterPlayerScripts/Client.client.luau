--!strict
-- ECLIPSE: REALMS OF CHAOS – Client.
-- Zeigt an, was der Server sagt, und schickt Wünsche. Rechnet nichts Spielentscheidendes selbst.
-- Bedienung: Tablet zuerst (große Knöpfe), dazu Maus/Tastatur.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local Items = require(ReplicatedStorage.Shared.Items)
local Theme = require(script.Parent:WaitForChild("Controllers"):WaitForChild("Theme"))
local Windows = require(script.Parent.Controllers:WaitForChild("Windows"))
local BuildMode = require(script.Parent.Controllers:WaitForChild("BuildMode"))
local Effects = require(script.Parent.Controllers:WaitForChild("Effects"))

local player = Players.LocalPlayer
local C = Theme.C
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local touch = UserInputService.TouchEnabled

----------------------------------------------------------------------
-- App: gemeinsamer Zustand für alle Client-Module
----------------------------------------------------------------------
local listeners: { [string]: { (any) -> () } } = {}
local App: any = {
	player = player,
	remotes = remotes,
	State = nil,
	Vitals = nil,
	Slow = nil,
	mode = "play",
	riding = false,
	dead = false,
	touch = touch,
}

function App.Act(name: string, ...: any)
	(remotes:WaitForChild("Act") :: RemoteEvent):FireServer(name, ...)
end

function App.On(event: string, fn: (any) -> ())
	listeners[event] = listeners[event] or {}
	table.insert(listeners[event], fn)
end

local function emit(event: string, payload: any)
	local list: { (any) -> () } = listeners[event] or {}
	for _, fn in list do
		local ok, err = pcall(function()
			fn(payload)
		end)
		if not ok then
			warn("[Client]", event, err)
		end
	end
end
App.Emit = emit

function App.Character(): (Humanoid?, BasePart?)
	local ch = player.Character
	if not ch then
		return nil, nil
	end
	return ch:FindFirstChildOfClass("Humanoid"), ch:FindFirstChild("HumanoidRootPart") :: BasePart?
end

----------------------------------------------------------------------
-- Oberfläche
----------------------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "EclipseUI"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = player:WaitForChild("PlayerGui")
App.gui = gui

local scale = Instance.new("UIScale")
scale.Parent = gui
local function rescale()
	local cam = workspace.CurrentCamera
	local vp = if cam then cam.ViewportSize else Vector2.new(1600, 1000)
	scale.Scale = math.clamp(math.min(vp.X / 1500, vp.Y / 950), 0.62, 1.15)
end
rescale()
if workspace.CurrentCamera then
	workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(rescale)
end

-- Hinweise (Toasts)
local toastHolder = Theme.Frame(gui, UDim2.new(0, 460, 0, 300), UDim2.new(0.5, 0, 0, 150), C.bg, 1)
toastHolder.AnchorPoint = Vector2.new(0.5, 0)
Theme.List(toastHolder, 6)
function App.Notify(text: string, color: Color3?)
	local t = Theme.Frame(toastHolder, UDim2.new(1, 0, 0, 0), nil, C.panel, 0.1)
	t.AutomaticSize = Enum.AutomaticSize.Y
	Theme.Corner(t, 8)
	Theme.Stroke(t, color or C.border, 1.5)
	Theme.Pad(t, 8)
	local l = Theme.Label(t, text, UDim2.new(1, 0, 0, 0), 17, color or C.text)
	l.AutomaticSize = Enum.AutomaticSize.Y
	l.TextXAlignment = Enum.TextXAlignment.Center
	local kids = toastHolder:GetChildren()
	if #kids > 6 then
		for _, k in kids do
			if k:IsA("Frame") and k ~= t then
				k:Destroy()
				break
			end
		end
	end
	task.delay(4.5, function()
		t:Destroy()
	end)
end

-- Lebenswerte (oben links)
local vit = Theme.Frame(gui, UDim2.new(0, 300, 0, 196), UDim2.new(0, 14, 0, 14), C.panel, 0.25)
Theme.Corner(vit, 10)
Theme.Stroke(vit, C.borderDim, 1.5)
Theme.Pad(vit, 8)
Theme.List(vit, 5)
local lvlRow = Theme.Frame(vit, UDim2.new(1, 0, 0, 22), nil, C.bg, 1)
local lvlLabel = Theme.Label(lvlRow, "Stufe 1", UDim2.new(0, 90, 1, 0), 18, C.gold, Theme.Title)
local xpBack, setXp = Theme.Bar(lvlRow, UDim2.new(1, -96, 0, 14), C.xp, "EP")
xpBack.Position = UDim2.new(0, 96, 0, 4)
local _, setHp = Theme.Bar(vit, UDim2.new(1, 0, 0, 24), C.hp, "Leben")
local _, setSt = Theme.Bar(vit, UDim2.new(1, 0, 0, 20), C.stamina, "Ausdauer")
local _, setHu = Theme.Bar(vit, UDim2.new(1, 0, 0, 20), C.hunger, "Hunger")
local _, setTh = Theme.Bar(vit, UDim2.new(1, 0, 0, 20), C.thirst, "Durst")
local _, setMn = Theme.Bar(vit, UDim2.new(1, 0, 0, 20), C.mana, "Mana")
local status = Theme.Label(vit, "", UDim2.new(1, 0, 0, 20), 14, C.dim)

-- Aufgabe (oben Mitte)
local questBox = Theme.Frame(gui, UDim2.new(0, 440, 0, 0), UDim2.new(0.5, 0, 0, 14), C.panel, 0.25)
questBox.AnchorPoint = Vector2.new(0.5, 0)
questBox.AutomaticSize = Enum.AutomaticSize.Y
Theme.Corner(questBox, 10)
Theme.Stroke(questBox, C.border, 1.5)
Theme.Pad(questBox, 10)
Theme.List(questBox, 3)
local qChapter = Theme.Label(questBox, "", UDim2.new(1, 0, 0, 16), 13, C.dim, Theme.Bold)
local qTitle = Theme.Label(questBox, "", UDim2.new(1, 0, 0, 24), 22, C.gold, Theme.Title)
local qText = Theme.Label(questBox, "", UDim2.new(1, 0, 0, 0), 15, C.text)
qText.AutomaticSize = Enum.AutomaticSize.Y
local qProg = Theme.Label(questBox, "", UDim2.new(1, 0, 0, 18), 15, C.good, Theme.Bold)

-- Schnellleiste (unten Mitte)
local HOTBAR = Config.Inventory.hotbar
local hotbar = Theme.Frame(gui, UDim2.new(0, HOTBAR * 74 + 10, 0, 84), UDim2.new(0.5, 0, 1, -14), C.panel, 0.3)
hotbar.AnchorPoint = Vector2.new(0.5, 1)
Theme.Corner(hotbar, 12)
Theme.Pad(hotbar, 5)
Theme.List(hotbar, 4, true)
local hotSlots: { { btn: TextButton, icon: TextLabel, count: TextLabel, key: TextLabel, stroke: UIStroke } } = {}
for i = 1, HOTBAR do
	local b = Instance.new("TextButton")
	b.Size = UDim2.new(0, 70, 0, 74)
	b.BackgroundColor3 = C.slot
	b.Text = ""
	b.AutoButtonColor = true
	b.Parent = hotbar
	Theme.Corner(b, 8)
	local stroke = Theme.Stroke(b, C.borderDim, 2)
	local icon = Theme.Label(b, "", UDim2.new(1, 0, 1, -16), 34, C.text)
	icon.TextXAlignment = Enum.TextXAlignment.Center
	local count = Theme.Label(b, "", UDim2.new(1, -6, 0, 18), 14, C.text, Theme.Bold)
	count.Position = UDim2.new(0, 0, 1, -18)
	count.TextXAlignment = Enum.TextXAlignment.Right
	local key = Theme.Label(b, tostring(i), UDim2.new(0, 16, 0, 16), 12, C.dim, Theme.Bold)
	key.Position = UDim2.new(0, 4, 0, 2)
	b.Activated:Connect(function()
		App.Act("select", i)
	end)
	hotSlots[i] = { btn = b, icon = icon, count = count, key = key, stroke = stroke }
end
local heldName = Theme.Label(gui, "", UDim2.new(0, 400, 0, 22), 16, C.gold, Theme.Bold)
heldName.AnchorPoint = Vector2.new(0.5, 1)
heldName.Position = UDim2.new(0.5, 0, 1, -102)
heldName.TextXAlignment = Enum.TextXAlignment.Center
heldName.TextStrokeTransparency = 0.5

-- Menüleiste (rechts oben)
local menu = Theme.Frame(gui, UDim2.new(0, 120, 0, 0), UDim2.new(1, -14, 0, 14), C.bg, 1)
menu.AnchorPoint = Vector2.new(1, 0)
menu.AutomaticSize = Enum.AutomaticSize.Y
Theme.List(menu, 6)
local menuButtons: { [string]: TextButton } = {}
for _, m in {
	{ "inventory", "🎒 Inventar", "Tab" },
	{ "craft", "🔨 Herstellen", "C" },
	{ "build", "🏰 Bauen", "B" },
	{ "creatures", "🐺 Gefährten", "G" },
	{ "character", "⚔ Charakter", "K" },
} do
	local b = Theme.Button(menu, m[2] .. (if touch then "" else "  [" .. m[3] .. "]"), UDim2.new(1, 0, 0, 46), function()
		Windows.Toggle(m[1])
	end, C.panel, 15)
	menuButtons[m[1]] = b
end
local tpBadge = Theme.Label(menuButtons.character, "", UDim2.new(0, 26, 0, 26), 14, C.bg, Theme.Bold)
tpBadge.Position = UDim2.new(1, -16, 0, -8)
tpBadge.BackgroundColor3 = C.gold
tpBadge.BackgroundTransparency = 0
tpBadge.TextXAlignment = Enum.TextXAlignment.Center
tpBadge.Visible = false
Theme.Corner(tpBadge, 13)

-- Fadenkreuz (Bauen, Fernkampf)
local cross = Theme.Frame(gui, UDim2.new(0, 8, 0, 8), UDim2.new(0.5, 0, 0.5, 0), C.text, 0.1)
cross.AnchorPoint = Vector2.new(0.5, 0.5)
Theme.Corner(cross, 4)
cross.Visible = false
App.Crosshair = cross

----------------------------------------------------------------------
-- Aktionsknöpfe (Tablet)
----------------------------------------------------------------------
local actions = Theme.Frame(gui, UDim2.new(0, 300, 0, 300), UDim2.new(1, -20, 1, -20), C.bg, 1)
actions.AnchorPoint = Vector2.new(1, 1)
actions.Visible = touch
App.ActionPad = actions

local function roundButton(text: string, size: number, pos: UDim2, color: Color3): TextButton
	local b = Instance.new("TextButton")
	b.Size = UDim2.new(0, size, 0, size)
	b.Position = pos
	b.AnchorPoint = Vector2.new(0.5, 0.5)
	b.BackgroundColor3 = color
	b.BackgroundTransparency = 0.15
	b.Text = text
	b.TextColor3 = C.text
	b.TextSize = if size > 100 then 20 else 15
	b.Font = Theme.Bold
	b.TextWrapped = true
	b.AutoButtonColor = true
	b.Parent = actions
	Theme.Corner(b, size // 2)
	Theme.Stroke(b, C.border, 2)
	return b
end

local attackBtn = roundButton("⚔\nANGRIFF", 120, UDim2.new(1, -70, 1, -70), Color3.fromRGB(120, 40, 36))
local blockBtn = roundButton("🛡\nBLOCK", 78, UDim2.new(1, -190, 1, -50), Color3.fromRGB(50, 60, 90))
local dodgeBtn = roundButton("💨\nRolle", 70, UDim2.new(1, -60, 1, -180), Color3.fromRGB(60, 70, 60))
local sprintBtn = roundButton("🏃\nSprint", 70, UDim2.new(1, -165, 1, -150), Color3.fromRGB(80, 70, 40))
local drinkBtn = roundButton("💧\nTrinken", 70, UDim2.new(1, -240, 1, -130), Color3.fromRGB(40, 80, 120))
local dismountBtn = roundButton("⤴\nAbsteigen", 70, UDim2.new(1, -255, 1, -220), Color3.fromRGB(90, 70, 50))
drinkBtn.Visible = false
dismountBtn.Visible = false

-- Angriff: tippen = leicht, gedrückt halten (≥ 0,4 s) = schwer
local attackDownAt = 0
local function aimDirection(): Vector3
	local cam = workspace.CurrentCamera
	if not cam then
		return Vector3.new(0, 0, -1)
	end
	if not touch and UserInputService.MouseBehavior ~= Enum.MouseBehavior.LockCenter then
		local m = UserInputService:GetMouseLocation()
		local ray = cam:ViewportPointToRay(m.X, m.Y)
		return ray.Direction.Unit
	end
	return cam.CFrame.LookVector
end
App.AimDirection = aimDirection

local function faceAim()
	local hum, root = App.Character()
	if not hum or not root or App.riding or hum.Sit then
		return
	end
	local d = aimDirection() * Vector3.new(1, 0, 1)
	if d.Magnitude > 0.1 then
		local p = root.Position
		root.CFrame = CFrame.lookAt(p, p + d.Unit)
	end
end

local function doAttack(heavy: boolean)
	if App.mode ~= "play" or App.dead then
		return
	end
	faceAim()
	App.Act("attack", if heavy then "heavy" else "light", aimDirection())
end

local function attackBegin()
	attackDownAt = os.clock()
end
local function attackEnd()
	if attackDownAt > 0 then
		doAttack(os.clock() - attackDownAt >= 0.4)
		attackDownAt = 0
	end
end
attackBtn.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
		attackBegin()
	end
end)
attackBtn.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
		attackEnd()
	end
end)

local blocking = false
local function setBlock(on: boolean)
	if blocking == on then
		return
	end
	blocking = on
	if on then
		faceAim()
	end
	App.Act("block", on)
	blockBtn.BackgroundColor3 = if on then Color3.fromRGB(90, 110, 170) else Color3.fromRGB(50, 60, 90)
end
blockBtn.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
		setBlock(true)
	end
end)
blockBtn.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
		setBlock(false)
	end
end)

local function doDodge()
	local hum, root = App.Character()
	if not hum or not root or App.dead or App.riding then
		return
	end
	local dir = hum.MoveDirection
	if dir.Magnitude < 0.1 then
		dir = -root.CFrame.LookVector -- im Stand: nach hinten rollen
	end
	dir = (dir * Vector3.new(1, 0, 1)).Unit
	App.Act("dodge")
	-- Sofortiges Bewegungsgefühl lokal (der Server entscheidet über Unverwundbarkeit und Ausdauer)
	local v = root.AssemblyLinearVelocity
	root.AssemblyLinearVelocity = Vector3.new(dir.X * 58, math.max(v.Y, 6), dir.Z * 58)
end
dodgeBtn.Activated:Connect(doDodge)

local sprinting = false
local function setSprint(on: boolean)
	if sprinting == on then
		return
	end
	sprinting = on
	App.Act("sprint", on)
	sprintBtn.BackgroundColor3 = if on then Color3.fromRGB(150, 120, 50) else Color3.fromRGB(80, 70, 40)
end
sprintBtn.Activated:Connect(function()
	setSprint(not sprinting)
end)
drinkBtn.Activated:Connect(function()
	App.Act("drink")
end)
dismountBtn.Activated:Connect(function()
	App.Act("dismount")
end)

----------------------------------------------------------------------
-- Tastatur und Maus
----------------------------------------------------------------------
local KEY_WINDOWS = {
	[Enum.KeyCode.Tab] = "inventory",
	[Enum.KeyCode.I] = "inventory",
	[Enum.KeyCode.C] = "craft",
	[Enum.KeyCode.B] = "build",
	[Enum.KeyCode.G] = "creatures",
	[Enum.KeyCode.K] = "character",
}
local NUMBERS = { Enum.KeyCode.One, Enum.KeyCode.Two, Enum.KeyCode.Three, Enum.KeyCode.Four, Enum.KeyCode.Five, Enum.KeyCode.Six }

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	if App.mode ~= "play" then
		BuildMode.Input(input, true)
		return
	end
	local kc = input.KeyCode
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		attackBegin()
	elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
		setBlock(true)
	elseif kc == Enum.KeyCode.Q then
		doDodge()
	elseif kc == Enum.KeyCode.LeftShift then
		setSprint(true)
	elseif kc == Enum.KeyCode.F then
		App.Act("drink")
	elseif kc == Enum.KeyCode.X and App.riding then
		App.Act("dismount")
	elseif KEY_WINDOWS[kc] then
		Windows.Toggle(KEY_WINDOWS[kc])
	else
		local n = table.find(NUMBERS, kc)
		if n then
			App.Act("select", n)
		end
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		if App.mode == "play" then
			attackEnd()
		end
	elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
		setBlock(false)
	elseif input.KeyCode == Enum.KeyCode.LeftShift then
		setSprint(false)
	end
end)

----------------------------------------------------------------------
-- Leitpfeil: Markierung über dem Ziel der aktuellen Aufgabe
----------------------------------------------------------------------
local guidePart = Instance.new("Part")
guidePart.Name = "GuideMarker"
guidePart.Anchored = true
guidePart.CanCollide = false
guidePart.CanQuery = false
guidePart.CanTouch = false
guidePart.Transparency = 1
guidePart.Size = Vector3.new(1, 1, 1)
local guideGui = Instance.new("BillboardGui")
guideGui.Size = UDim2.new(0, 120, 0, 60)
guideGui.AlwaysOnTop = true
guideGui.LightInfluence = 0
guideGui.StudsOffset = Vector3.new(0, 7, 0)
guideGui.Parent = guidePart
local guideIcon = Theme.Label(guideGui, "▼", UDim2.new(1, 0, 0, 36), 34, C.gold, Theme.Bold)
guideIcon.TextXAlignment = Enum.TextXAlignment.Center
guideIcon.TextStrokeTransparency = 0.3
local guideDist = Theme.Label(guideGui, "", UDim2.new(1, 0, 0, 20), 15, C.text, Theme.Bold)
guideDist.Position = UDim2.new(0, 0, 0, 36)
guideDist.TextXAlignment = Enum.TextXAlignment.Center
guideDist.TextStrokeTransparency = 0.3
guidePart.Parent = workspace

----------------------------------------------------------------------
-- Todesbildschirm
----------------------------------------------------------------------
local deathFrame = Theme.Frame(gui, UDim2.new(1, 0, 1, 0), nil, Color3.fromRGB(10, 4, 6), 0.35)
deathFrame.Visible = false
deathFrame.ZIndex = 50
local deathTitle = Theme.Label(deathFrame, "Du bist gefallen", UDim2.new(1, 0, 0, 70), 54, C.bad, Theme.Title)
deathTitle.Position = UDim2.new(0, 0, 0.32, 0)
deathTitle.TextXAlignment = Enum.TextXAlignment.Center
deathTitle.ZIndex = 51
local deathText = Theme.Label(deathFrame, "Deine Sachen liegen in einem Beutel am Ort des Kampfes.", UDim2.new(1, 0, 0, 30), 20, C.text)
deathText.Position = UDim2.new(0, 0, 0.32, 76)
deathText.TextXAlignment = Enum.TextXAlignment.Center
deathText.ZIndex = 51
local respawnAt = 0
local respawnBtn = Theme.Button(deathFrame, "Wiederbeleben", UDim2.new(0, 260, 0, 60), function()
	if os.clock() >= respawnAt then
		App.Act("respawn")
	end
end, Color3.fromRGB(70, 50, 30), 22)
respawnBtn.AnchorPoint = Vector2.new(0.5, 0)
respawnBtn.Position = UDim2.new(0.5, 0, 0.32, 130)
respawnBtn.ZIndex = 51

App.On("fx:death", function(fx)
	App.dead = true
	respawnAt = os.clock() + (fx.respawnIn or 4)
	deathFrame.Visible = true
	Windows.CloseAll()
	BuildMode.Stop()
end)
player.CharacterAdded:Connect(function()
	App.dead = false
	App.riding = false
	deathFrame.Visible = false
	blocking = false
	sprinting = false
end)

----------------------------------------------------------------------
-- Zustand vom Server
----------------------------------------------------------------------
local function renderState(s: any)
	lvlLabel.Text = "Stufe " .. s.level
	setXp(s.xp, s.xpNext)
	tpBadge.Visible = s.tp > 0
	tpBadge.Text = tostring(s.tp)
	for i = 1, HOTBAR do
		local slot = s.inv[i]
		local hs = hotSlots[i]
		if slot then
			local def = Items.ById[slot.id]
			hs.icon.Text = if def then def.icon else "?"
			hs.count.Text = if slot.n > 1 then tostring(slot.n) else ""
		else
			hs.icon.Text = ""
			hs.count.Text = ""
		end
		local sel = i == s.sel
		hs.btn.BackgroundColor3 = if sel then C.slotSel else C.slot
		hs.stroke.Color = if sel then C.gold else C.borderDim
	end
	local selSlot = s.inv[s.sel]
	local def = selSlot and Items.ById[selSlot.id]
	heldName.Text = if def then def.name else "Fäuste"
	App.HeldItem = if def and (def.weapon or def.tool) then def else nil
	if s.quest then
		local q = s.quest
		qChapter.Text = string.upper(q.chapter) .. "  ·  AUFGABE " .. q.index .. " / " .. q.total
		qTitle.Text = q.title
		qText.Text = q.text
		qProg.Text = q.progress .. " / " .. q.amount
		questBox.Visible = true
	else
		questBox.Visible = false
	end
end

App.On("state", renderState)

local lastWater = false
App.On("vitals", function(v)
	setHp(v.hp, v.maxHp)
	setSt(v.st, v.maxSt)
	setHu(v.hu, 100)
	setTh(v.th, 100)
	setMn(v.mn, v.maxMn)
	local tags = {}
	if v.prot > 0 then
		table.insert(tags, "🛡 Schutz " .. math.ceil(v.prot) .. " s")
	end
	if v.safe then
		table.insert(tags, "⛺ Lager (sicher)")
	end
	if v.poison then
		table.insert(tags, "☠ Vergiftet")
	end
	if v.combat then
		table.insert(tags, "⚔ Im Kampf")
	end
	if v.hu < 15 then
		table.insert(tags, "🍖 Hungrig")
	end
	if v.th < 15 then
		table.insert(tags, "💧 Durstig")
	end
	status.Text = table.concat(tags, "   ")
	status.TextColor3 = if v.poison or v.hu < 15 or v.th < 15 then C.bad else C.dim
	if v.water ~= lastWater then
		lastWater = v.water
		drinkBtn.Visible = touch and v.water
		if v.water and not touch then
			App.Notify("Drücke F zum Trinken.", C.thirst)
		end
	end
end)

App.On("slow", function(s)
	local _, root = App.Character()
	if s.guide and root then
		guidePart.Position = s.guide
		guideGui.Enabled = true
		local d = (s.guide - root.Position).Magnitude
		guideDist.Text = math.floor(d) .. " m"
		guideGui.Enabled = d > 8
	else
		guideGui.Enabled = false
	end
end)

App.On("fx:mounted", function(fx)
	App.riding = true
	dismountBtn.Visible = touch
	App.Notify("Du reitest " .. tostring(fx.name) .. ". " .. (if touch then "„Absteigen“ zum Verlassen." else "Springen oder X zum Absteigen."), C.good)
end)
App.On("fx:dismounted", function()
	App.riding = false
	dismountBtn.Visible = false
end)

;(remotes:WaitForChild("State") :: RemoteEvent).OnClientEvent:Connect(function(s)
	App.State = s
	emit("state", s)
end);
(remotes:WaitForChild("Vitals") :: RemoteEvent).OnClientEvent:Connect(function(v)
	App.Vitals = v
	emit("vitals", v)
end);
(remotes:WaitForChild("Slow") :: RemoteEvent).OnClientEvent:Connect(function(s)
	App.Slow = s
	emit("slow", s)
end);
(remotes:WaitForChild("Notify") :: RemoteEvent).OnClientEvent:Connect(function(text, color)
	if type(text) == "string" then
		App.Notify(text, color)
	end
end);
(remotes:WaitForChild("FX") :: RemoteEvent).OnClientEvent:Connect(function(fx)
	if type(fx) == "table" and type(fx.kind) == "string" then
		Effects.Handle(fx)
		emit("fx:" .. fx.kind, fx)
	end
end);
(remotes:WaitForChild("Chest") :: RemoteEvent).OnClientEvent:Connect(function(msg)
	emit("chest", msg)
end)

----------------------------------------------------------------------
-- Reiten: Bewegungswunsch an den Server (10× pro Sekunde)
----------------------------------------------------------------------
local controls: any = nil
task.spawn(function()
	local ps = player:FindFirstChild("PlayerScripts")
	local pm = ps and ps:FindFirstChild("PlayerModule")
	if pm then
		local ok, mod = pcall(require, pm :: any)
		if ok and mod and mod.GetControls then
			controls = mod:GetControls()
		end
	end
end)

local rideAcc = 0
local lastSent = Vector3.zero
RunService.Heartbeat:Connect(function(dt)
	if not App.riding then
		return
	end
	rideAcc += dt
	if rideAcc < 0.1 then
		return
	end
	rideAcc = 0
	local cam = workspace.CurrentCamera
	local move = Vector3.zero
	if controls and cam then
		local mv: Vector3 = controls:GetMoveVector()
		if mv.Magnitude > 0.05 then
			local look = cam.CFrame.LookVector * Vector3.new(1, 0, 1)
			local right = cam.CFrame.RightVector * Vector3.new(1, 0, 1)
			if look.Magnitude > 0.01 and right.Magnitude > 0.01 then
				move = right.Unit * mv.X + look.Unit * -mv.Z
			end
		end
	else
		local hum = App.Character()
		if hum then
			move = hum.MoveDirection
		end
	end
	if (move - lastSent).Magnitude > 0.05 or move.Magnitude > 0.05 then
		lastSent = move
		App.Act("ride", move, sprinting)
	end
end)

----------------------------------------------------------------------
-- Start der Module
----------------------------------------------------------------------
Effects.Init(App)
Windows.Init(App)
BuildMode.Init(App)

App.Notify("Willkommen in Verdantia. Folge der Aufgabe oben – der goldene Pfeil zeigt dir den Weg.", C.gold)
