-- Snowball to Space: Krampus Planets – Server-Hauptskript
-- Verbindet alle Systeme. Jede Anfrage vom Client wird hier geprüft (Typ, Abklingzeit, Berechtigung).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Util = require(ReplicatedStorage.Shared.Util)
local Quests = require(ReplicatedStorage.Shared.Quests)
local Events = require(ReplicatedStorage.Shared.Events)
local Shop = require(ReplicatedStorage.Shared.Shop)

local Modules = script.Parent:WaitForChild("Modules")
local DataService = require(Modules.DataService)
local WorldBuilder = require(Modules.WorldBuilder)
local BaseService = require(Modules.BaseService)
local EnemyService = require(Modules.EnemyService)
local SnowService = require(Modules.SnowService)
local LootService = require(Modules.LootService)
local CombatService = require(Modules.CombatService)
local ProgressService = require(Modules.ProgressService)
local EggService = require(Modules.EggService)
local MonetizationService = require(Modules.MonetizationService)

----------------------------------------------------------------------
-- Remotes
----------------------------------------------------------------------
local remoteFolder = Instance.new("Folder")
remoteFolder.Name = "Remotes"

local function remote(className: string, name: string): any
	local r = Instance.new(className)
	r.Name = name
	r.Parent = remoteFolder
	return r
end

local EVENTS = {
	-- Server -> Client
	"State", "Notify", "Popup", "Sound", "Hit", "LaunchFX", "FX", "Capture", "Reward", "Banner", "Combo",
	"AbilityState", "Login", "Offer", "LevelUp", "Hatch", "Discover",
	-- Client -> Server
	"Teleport", "Attack", "Ability", "Dodge", "Launch", "CollectVault", "TutorialSkip",
}
local FUNCTIONS = { "BuyUpgrade", "BuyWeapon", "EquipWeapon", "EquipSkin", "HatchEgg" }

local Remotes: { [string]: any } = {}
for _, name in EVENTS do
	Remotes[name] = remote("RemoteEvent", name)
end
for _, name in FUNCTIONS do
	Remotes[name] = remote("RemoteFunction", name)
end

----------------------------------------------------------------------
-- Gemeinsamer Kontext für alle Module
----------------------------------------------------------------------
local world = WorldBuilder.Build()
local dirty: { [Player]: boolean } = {}

local ctx: any = {
	World = world,
	Data = DataService,
	Remotes = Remotes,
	Bases = BaseService,
	Enemies = EnemyService,
	Snow = SnowService,
	Combat = CombatService,
	Progress = ProgressService,
	Tutorial = ProgressService.Tutorial,
	Eggs = EggService,
	Monetization = MonetizationService,
	Flying = {} :: { [Player]: boolean },
	LastPlanet = {} :: { [Player]: any },
}

ctx.Events = {
	Current = function()
		return Events.Active(os.time())
	end,
}

function ctx.MarkDirty(player: Player)
	dirty[player] = true
end

function ctx.Notify(player: Player, text: string, color: Color3?)
	Remotes.Notify:FireClient(player, text, color or Color3.new(1, 1, 1))
end

function ctx.Popup(player: Player, position: Vector3, text: string, color: Color3, big: boolean?)
	Remotes.Popup:FireClient(player, position, text, color, big == true)
end

function ctx.Sound(player: Player, name: string)
	Remotes.Sound:FireClient(player, name)
end

-- Optische Effekte an Spieler in der Nähe (oder nur an einen Spieler)
function ctx.FX(position: Vector3, payload: any, only: Player?, range: number?)
	if only then
		Remotes.FX:FireClient(only, payload)
		return
	end
	local maxDist = range or 350
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root and (root.Position - position).Magnitude <= maxDist then
			Remotes.FX:FireClient(player, payload)
		end
	end
end

function ctx.CoinMult(player: Player, includeTemporary: boolean?): number
	return MonetizationService.CoinMult(player, includeTemporary ~= false)
end

function ctx.SnowMult(player: Player): number
	return MonetizationService.SnowMult(player)
end

function ctx.HasBoost(player: Player, kind: string): boolean
	return MonetizationService.HasBoost(player, kind)
end

function ctx.AddBoost(player: Player, kind: string, minutes: number)
	MonetizationService.AddBoost(player, kind, minutes)
end

function ctx.UpdateLeaderstats(player: Player)
	local data = DataService.Get(player)
	local stats = player:FindFirstChild("leaderstats")
	if not data or not stats then
		return
	end
	local coins = stats:FindFirstChild("Münzen") :: StringValue?
	local level = stats:FindFirstChild("Level") :: IntValue?
	if coins then
		coins.Value = Util.Format(data.coins)
	end
	if level then
		level.Value = data.level
	end
end

-- gibt die tatsächlich gutgeschriebene Menge zurück
function ctx.AddCoins(player: Player, amount: number, applyMult: boolean): number
	local data = DataService.Get(player)
	if not data then
		return 0
	end
	if applyMult then
		amount = math.floor(amount * ctx.CoinMult(player, true))
	end
	data.coins += amount
	ctx.UpdateLeaderstats(player)
	ctx.MarkDirty(player)
	return amount
end

-- Name-Schild über dem Kopf: Level + Titel (VIP / Pionier)
function ctx.UpdateTitle(player: Player)
	local data = DataService.Get(player)
	local character = player.Character
	local head = character and character:FindFirstChild("Head") :: BasePart?
	if not data or not head then
		return
	end
	local gui = head:FindFirstChild("TitleTag") :: BillboardGui?
	if not gui then
		local g = Instance.new("BillboardGui")
		g.Name = "TitleTag"
		g.Size = UDim2.fromScale(6, 1.4)
		g.StudsOffset = Vector3.new(0, 2.6, 0)
		g.MaxDistance = 90
		g.LightInfluence = 0
		local label = Instance.new("TextLabel")
		label.Name = "Text"
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.Font = Enum.Font.FredokaOne
		label.TextScaled = true
		label.TextStrokeTransparency = 0.3
		label.Parent = g
		g.Parent = head
		gui = g
	end
	local label = (gui :: BillboardGui):FindFirstChild("Text") :: TextLabel
	local parts = { "Lv " .. data.level }
	local color = Color3.fromRGB(200, 225, 255)
	if MonetizationService.HasPass(player, "VIP") then
		table.insert(parts, "👑 VIP")
		color = Color3.fromRGB(255, 210, 60)
	end
	if data.title ~= "" then
		table.insert(parts, "⭐ " .. data.title)
		if not MonetizationService.HasPass(player, "VIP") then
			color = Color3.fromRGB(150, 255, 210)
		end
	end
	label.Text = table.concat(parts, " · ")
	label.TextColor3 = color
end

remoteFolder.Parent = ReplicatedStorage

MonetizationService.Init(ctx)
ProgressService.Init(ctx)
BaseService.Init(ctx)
CombatService.Init(ctx)
EnemyService.Init(ctx)
SnowService.Init(ctx)
LootService.Init(ctx)
EggService.Init(ctx)

----------------------------------------------------------------------
-- Schutz gegen Spam: jede Anfrage hat eine Mindestpause
----------------------------------------------------------------------
local lastCall: { [Player]: { [string]: number } } = {}
local function allow(player: Player, name: string, interval: number): boolean
	local now = os.clock()
	local t = lastCall[player]
	if not t then
		t = {}
		lastCall[player] = t
	end
	if (t[name] or 0) > now then
		return false
	end
	t[name] = now + interval
	return true
end

----------------------------------------------------------------------
-- Spieler
----------------------------------------------------------------------
local function applyStats(player: Player)
	local data = DataService.Get(player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not data or not humanoid then
		return
	end
	local ratio = if humanoid.MaxHealth > 0 then humanoid.Health / humanoid.MaxHealth else 1
	humanoid.MaxHealth = Config.MaxHealth(data.upgrades.health or 0)
	humanoid.Health = humanoid.MaxHealth * math.clamp(ratio, 0.05, 1)
	humanoid.WalkSpeed = Config.WalkSpeed(data.upgrades.speed or 0)
end

local function onCharacter(player: Player, character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
	local root = character:WaitForChild("HumanoidRootPart", 10) :: BasePart?
	if not humanoid or not root or not DataService.Get(player) then
		return
	end
	ctx.Flying[player] = false
	humanoid.MaxHealth = 100
	humanoid.Health = 100
	applyStats(player)
	humanoid.Health = humanoid.MaxHealth
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.Subject
	CombatService.GiveWeapon(player)
	character:WaitForChild("Head", 5)
	ctx.UpdateTitle(player)
	task.defer(function()
		if character.Parent then
			character:PivotTo(BaseService.GetSpawn(player))
		end
	end)
	humanoid.Died:Connect(function()
		ctx.Flying[player] = false
		ctx.LastPlanet[player] = nil
		ctx.Notify(player, "💀 Besiegt! Tipp: Rüstung & Waffenschmiede verbessern und roten Kreisen ausweichen.", Color3.fromRGB(255, 120, 120))
	end)
end

local function currentPlanetIndex(player: Player): number
	local planet = ctx.LastPlanet[player]
	return if planet then planet.index else 0
end

local function buildState(player: Player): any
	local data = DataService.Get(player)
	if not data then
		return nil
	end
	local now = os.time()
	local boosts = {}
	for kind, untilTime in data.boosts do
		if untilTime > now then
			boosts[kind] = untilTime - now
		end
	end
	local ballSkins = {}
	for _, skin in Shop.BallSkins do
		if MonetizationService.OwnsBallSkin(player, skin.id) then
			ballSkins[skin.id] = true
		end
	end
	local mission = Quests.Missions[data.mission]
	local event = ctx.Events.Current()
	return {
		coins = data.coins,
		snow = data.snow,
		power = Config.LaunchPower(data.snow, data.upgrades.booster or 0),
		vault = data.vault,
		income = BaseService.GetIncome(player),
		upgrades = data.upgrades,
		monsters = data.monsters,
		discovered = data.discovered,
		maxPlanet = data.maxPlanet,
		planet = currentPlanetIndex(player),
		totalKills = data.totalKills,
		totalCaptured = data.totalCaptured,
		passes = MonetizationService.Passes(player),
		purchases = data.purchases,
		level = data.level,
		xp = data.xp,
		xpNeed = Config.XpForLevel(data.level),
		weapons = data.weapons,
		equippedWeapon = data.equippedWeapon,
		ballSkins = ballSkins,
		equippedBall = data.equippedBall,
		weaponSkins = data.weaponSkins,
		equippedWeaponSkin = data.equippedWeaponSkin,
		eggs = data.eggs,
		boosts = boosts,
		slots = MonetizationService.Slots(player),
		tutorial = ProgressService.Tutorial.State(player),
		mission = mission and { text = mission.text, progress = data.missionProgress, amount = mission.amount, index = data.mission, total = #Quests.Missions } or nil,
		daily = data.daily.list,
		weekly = data.weekly.list,
		bounty = { progress = data.bounty.progress, amount = Quests.BountyAmount, completed = data.bounty.completed },
		streak = data.login.streak,
		event = event and { name = event.name, icon = event.icon, desc = event.desc, endsIn = event.endsAt - now, color = event.color } or nil,
		title = data.title,
		base = BaseService.GetSpawn(player).Position,
	}
end

local function onPlayerAdded(player: Player)
	local leaderstats = Instance.new("Folder")
	leaderstats.Name = "leaderstats"
	local coins = Instance.new("StringValue")
	coins.Name = "Münzen"
	coins.Value = "..."
	coins.Parent = leaderstats
	local level = Instance.new("IntValue")
	level.Name = "Level"
	level.Parent = leaderstats
	leaderstats.Parent = player

	local data = DataService.Load(player)
	if not player.Parent then
		DataService.Release(player)
		return
	end
	if not DataService.CanSave(player) then
		ctx.Notify(player, "⚠️ Spielstand konnte nicht geladen werden – Fortschritt wird in dieser Sitzung NICHT gespeichert. Bitte später neu beitreten.", Color3.fromRGB(255, 120, 120))
	end

	MonetizationService.LoadPasses(player)

	-- Offline-Einnahmen: serverseitig aus dem gespeicherten Zeitstempel
	local away = math.clamp(os.time() - (data.lastOnline or os.time()), 0, Config.OfflineEarningsCapSeconds)
	local offline = math.floor(away * (data.lastIncome or 0) * Config.OfflineEarningsRate)

	if not BaseService.Assign(player) then
		ctx.Notify(player, "Server voll – keine freie Basis. Bitte einen anderen Server wählen.", Color3.fromRGB(255, 120, 120))
	end
	if offline > 0 then
		data.vault += offline
	end
	ProgressService.EnsureQuests(player)
	ctx.UpdateLeaderstats(player)

	player.CharacterAdded:Connect(function(character)
		onCharacter(player, character)
	end)
	if player.Character then
		task.spawn(onCharacter, player, player.Character)
	end

	task.delay(3, function()
		if not player.Parent then
			return
		end
		if data.tutorial == 1 then
			Remotes.Banner:FireClient(player, "❄️ WILLKOMMEN!", Color3.fromRGB(150, 220, 255))
		end
		if offline > 0 then
			ctx.Notify(player, "💰 Während du weg warst: +" .. Util.Format(offline) .. " im Tresor!", Color3.fromRGB(255, 220, 60))
		end
		local event = ctx.Events.Current()
		if event then
			ctx.Notify(player, event.icon .. " Event aktiv: " .. event.name .. " – " .. event.desc, event.color)
		end
		ProgressService.Login(player)
	end)
	ctx.MarkDirty(player)
end

local function onPlayerRemoving(player: Player)
	BaseService.Release(player)
	SnowService.CleanupPlayer(player)
	EnemyService.CleanupPlayer(player)
	CombatService.Cleanup(player)
	ProgressService.Cleanup(player)
	EggService.Cleanup(player)
	DataService.Release(player)
	MonetizationService.Cleanup(player)
	dirty[player] = nil
	lastCall[player] = nil
	ctx.Flying[player] = nil
	ctx.LastPlanet[player] = nil
end

Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(onPlayerRemoving)
for _, player in Players:GetPlayers() do
	task.spawn(onPlayerAdded, player)
end

game:BindToClose(function()
	if RunService:IsStudio() then
		task.wait(1)
	end
	local pending = 0
	for player in DataService.All() do
		pending += 1
		task.spawn(function()
			DataService.Save(player)
			pending -= 1
		end)
	end
	local deadline = os.clock() + 25
	while pending > 0 and os.clock() < deadline do
		task.wait(0.2)
	end
end)

----------------------------------------------------------------------
-- Anfragen vom Client
----------------------------------------------------------------------
Remotes.BuyUpgrade.OnServerInvoke = function(player: Player, id: any): (boolean, string)
	if type(id) ~= "string" or not allow(player, "upgrade", 0.15) then
		return false, "Ungültig"
	end
	local data = DataService.Get(player)
	local def = Config.GetUpgrade(id)
	if not data or not def then
		return false, "Ungültig"
	end
	local level = data.upgrades[id] or 0
	if level >= def.max then
		return false, "Maximum erreicht!"
	end
	local cost = Config.UpgradeCost(def, level)
	if data.coins < cost then
		return false, "Nicht genug Münzen!"
	end
	data.coins -= cost
	data.upgrades[id] = level + 1
	if id == "health" or id == "speed" then
		applyStats(player)
	elseif id == "base" then
		BaseService.Refresh(player)
		local text = Config.BaseDecorText[level + 1]
		if text then
			ctx.Notify(player, "🏰 Basis-Stufe " .. (level + 1) .. ": " .. text .. " freigeschaltet!", Color3.fromRGB(255, 220, 90))
		end
	end
	ctx.UpdateLeaderstats(player)
	ctx.MarkDirty(player)
	ctx.Sound(player, "upgrade")
	ProgressService.Track(player, "upgrade", id, 1)
	Remotes.FX:FireClient(player, { kind = "upgrade" })
	return true, def.name .. " → Level " .. (level + 1)
end

Remotes.BuyWeapon.OnServerInvoke = function(player: Player, id: any): (boolean, string)
	if not allow(player, "weapon", 0.3) then
		return false, "Moment..."
	end
	return CombatService.Buy(player, id)
end

Remotes.EquipWeapon.OnServerInvoke = function(player: Player, id: any): (boolean, string)
	if not allow(player, "weapon", 0.3) then
		return false, "Moment..."
	end
	return CombatService.Equip(player, id)
end

Remotes.EquipSkin.OnServerInvoke = function(player: Player, kind: any, id: any): (boolean, string)
	if not allow(player, "skin", 0.3) then
		return false, "Moment..."
	end
	return MonetizationService.EquipSkin(player, kind, id)
end

Remotes.HatchEgg.OnServerInvoke = function(player: Player, id: any): (boolean, string?)
	return EggService.Hatch(player, id)
end

Remotes.Attack.OnServerEvent:Connect(function(player: Player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not character or not humanoid then
		return
	end
	-- Angriffs-Knopf auf dem Handy: Waffe automatisch in die Hand nehmen
	local tool = character:FindFirstChildOfClass("Tool")
	if not tool then
		local backpack = player:FindFirstChildOfClass("Backpack")
		local item = backpack and backpack:FindFirstChildOfClass("Tool")
		if item then
			humanoid:EquipTool(item)
			tool = item
		end
	end
	CombatService.Attack(player, tool)
end)

Remotes.Ability.OnServerEvent:Connect(function(player: Player)
	if allow(player, "ability", 0.2) then
		CombatService.Ability(player)
	end
end)

Remotes.Dodge.OnServerEvent:Connect(function(player: Player)
	CombatService.Dodge(player)
end)

Remotes.Launch.OnServerEvent:Connect(function(player: Player)
	if not allow(player, "launch", 1) then
		return
	end
	if not SnowService.IsNearRamp(player) then
		ctx.Notify(player, "Geh zuerst zur Startrampe 🚀", Color3.fromRGB(255, 160, 140))
		return
	end
	SnowService.Launch(player)
end)

Remotes.CollectVault.OnServerEvent:Connect(function(player: Player)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root and BaseService.IsInPlot(player, root.Position) then
		BaseService.CollectVault(player)
	end
end)

Remotes.TutorialSkip.OnServerEvent:Connect(function(player: Player)
	ProgressService.Tutorial.Skip(player)
end)

local teleportCooldown: { [Player]: number } = {}
Players.PlayerRemoving:Connect(function(player)
	teleportCooldown[player] = nil
end)
Remotes.Teleport.OnServerEvent:Connect(function(player: Player, target: any)
	local now = os.clock()
	if (teleportCooldown[player] or 0) > now or ctx.Flying[player] then
		return
	end
	local data = DataService.Get(player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not data or not character or not humanoid or humanoid.Health <= 0 then
		return
	end
	if target == "base" then
		teleportCooldown[player] = now + 2
		ctx.LastPlanet[player] = nil
		character:PivotTo(BaseService.GetSpawn(player))
	elseif target == "snowfield" or target == "ramp" then
		teleportCooldown[player] = now + 2
		ctx.LastPlanet[player] = nil
		local pos = if target == "ramp" then Config.RampPosition + Vector3.new(0, 4, 14) else (Config.SnowfieldMin + Config.SnowfieldMax) / 2 + Vector3.new(0, 4, 120)
		character:PivotTo(CFrame.lookAt(pos, pos + Vector3.new(0, 0, -1)))
	elseif type(target) == "number" then
		local planet = world.planets[target]
		if not planet then
			return
		end
		if target > data.maxPlanet then
			ctx.Notify(player, "🔒 Erst mit dem Schneeball dorthin fliegen, um den Planeten freizuschalten!", Color3.fromRGB(255, 140, 140))
			return
		end
		teleportCooldown[player] = now + 2
		ctx.LastPlanet[player] = planet
		character:PivotTo(planet.landing)
		ctx.Notify(player, "🌍 Willkommen auf " .. planet.def.name .. "!", planet.def.accentColor)
	end
	ctx.MarkDirty(player)
end)

----------------------------------------------------------------------
-- Schleifen
----------------------------------------------------------------------
-- Einkommen jede Sekunde
task.spawn(function()
	while true do
		task.wait(1)
		BaseService.Tick()
	end
end)

-- Status an Clients senden (gebündelt, max. 5× pro Sekunde)
task.spawn(function()
	while true do
		task.wait(0.2)
		for player in dirty do
			dirty[player] = nil
			local state = buildState(player)
			if state and player.Parent then
				Remotes.State:FireClient(player, state)
			end
		end
	end
end)

-- Planet erkennen + Rettung bei Absturz
task.spawn(function()
	while true do
		task.wait(0.5)
		for _, player in Players:GetPlayers() do
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if not character or not root or ctx.Flying[player] then
				continue
			end
			local y = root.Position.Y
			local before = ctx.LastPlanet[player]
			for _, planet in world.planets do
				local offset = root.Position - planet.center
				if Vector3.new(offset.X, 0, offset.Z).Magnitude <= planet.radius + 10 and offset.Y > -5 and offset.Y < 150 then
					ctx.LastPlanet[player] = planet
				end
			end
			if y < 300 and y > -40 and ctx.LastPlanet[player] then
				ctx.LastPlanet[player] = nil -- zurück auf der Erde
			end
			if before ~= ctx.LastPlanet[player] then
				ctx.MarkDirty(player)
			end
			local last = ctx.LastPlanet[player]
			if last and y < last.center.Y - 60 then
				character:PivotTo(last.landing)
				root.AssemblyLinearVelocity = Vector3.zero
				ctx.Notify(player, "Uff! Zurück zum Landeplatz.", Color3.fromRGB(200, 220, 255))
			elseif not last and y < -40 then
				character:PivotTo(BaseService.GetSpawn(player))
				root.AssemblyLinearVelocity = Vector3.zero
			end
		end
	end
end)

-- Planeten-Portale
for _, planet in world.planets do
	planet.portalPrompt.Triggered:Connect(function(player)
		local character = player.Character
		if character then
			ctx.LastPlanet[player] = nil
			character:PivotTo(BaseService.GetSpawn(player))
			ctx.MarkDirty(player)
		end
	end)
end

-- Automatisch speichern
task.spawn(function()
	while true do
		task.wait(90)
		for player in DataService.All() do
			task.spawn(DataService.Save, player)
		end
	end
end)

print("[" .. Config.GameName .. "] Server gestartet ✔")
