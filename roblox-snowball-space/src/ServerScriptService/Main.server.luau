-- Snowball to Space: Die Nacht der Risse – Server-Hauptskript
-- Verbindet alle Systeme. Jede Anfrage vom Client wird hier geprüft (Typ, Abklingzeit, Berechtigung).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Util = require(ReplicatedStorage.Shared.Util)
local Quests = require(ReplicatedStorage.Shared.Quests)
local Events = require(ReplicatedStorage.Shared.Events)

local Modules = script.Parent:WaitForChild("Modules")
local DataService = require(Modules.DataService)
local WorldBuilder = require(Modules.WorldBuilder)
local BaseService = require(Modules.BaseService)
local EnemyService = require(Modules.EnemyService)
local MineService = require(Modules.MineService)
local LootService = require(Modules.LootService)
local BlackHoleService = require(Modules.BlackHoleService)
local ProgressService = require(Modules.ProgressService)
local EggService = require(Modules.EggService)
local MonetizationService = require(Modules.MonetizationService)
local BoxService = require(Modules.BoxService)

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
	"State", "Notify", "Popup", "Sound", "LaunchFX", "FX", "Capture", "Reward", "Banner",
	"AbilityState", "Login", "Offer", "LevelUp", "Hatch", "Discover", "OpenForge",
	-- Client -> Server
	"Teleport", "Aim", "Focus", "Photo", "Emergency", "Launch", "CollectVault", "TutorialSkip", "Dig", "Attack",
}
local FUNCTIONS = { "BuyUpgrade", "BuyCamera", "EquipCamera", "HatchEgg", "Craft", "Equip", "OpenBox" }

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
	Mine = MineService,
	Photo = EnemyService,
	BlackHole = BlackHoleService,
	Progress = ProgressService,
	Tutorial = ProgressService.Tutorial,
	Eggs = EggService,
	Monetization = MonetizationService,
	Boxes = BoxService,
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

function ctx.OreMult(player: Player): number
	return MineService.OreMult(player)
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
		label.Font = Enum.Font.Fantasy
		label.TextScaled = true
		label.TextStrokeTransparency = 0.3
		label.Parent = g
		g.Parent = head
		gui = g
	end
	local label = (gui :: BillboardGui):FindFirstChild("Text") :: TextLabel
	local parts = { "Lv " .. data.level }
	local color = Color3.fromRGB(190, 190, 200)
	if MonetizationService.HasPass(player, "VIP") then
		table.insert(parts, "VIP")
		color = Color3.fromRGB(230, 180, 90)
	end
	if data.title ~= "" then
		table.insert(parts, data.title)
		if not MonetizationService.HasPass(player, "VIP") then
			color = Color3.fromRGB(150, 220, 190)
		end
	end
	label.Text = table.concat(parts, " · ")
	label.TextColor3 = color
end

remoteFolder.Parent = ReplicatedStorage

MonetizationService.Init(ctx)
ProgressService.Init(ctx)
BaseService.Init(ctx)
EnemyService.Init(ctx)
BlackHoleService.Init(ctx)
MineService.Init(ctx)
LootService.Init(ctx)
EggService.Init(ctx)
BoxService.Init(ctx)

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
	humanoid.WalkSpeed = Config.WalkSpeed(data.upgrades.speed or 0)
end

local function onCharacter(player: Player, character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
	local root = character:WaitForChild("HumanoidRootPart", 10) :: BasePart?
	if not humanoid or not root or not DataService.Get(player) then
		return
	end
	ctx.Flying[player] = false
	humanoid.MaxHealth = Config.Combat.playerHp
	humanoid.Health = Config.Combat.playerHp
	humanoid.BreakJointsOnDeath = false
	applyStats(player)
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.Subject
	MineService.GiveTools(player)
	EnemyService.GiveCamera(player)
	character:WaitForChild("Head", 5)
	character:WaitForChild("UpperTorso", 3)
	MineService.ApplyArmor(player)
	ctx.UpdateTitle(player)
	task.defer(function()
		if character.Parent then
			character:PivotTo(BaseService.GetSpawn(player))
		end
	end)
	humanoid.Died:Connect(function()
		ctx.Flying[player] = false
		EnemyService.LeftDimension(player)
		ctx.LastPlanet[player] = nil
	end)
end

local function currentPlanetIndex(player: Player): number
	local planet = ctx.LastPlanet[player]
	return if planet then planet.index else 0
end

-- Wohin der goldene Pfeil zeigt: das nächste Story-Ziel (nil = kein sinnvoller Ort)
local function missionTarget(player: Player, data: any, mission: any): Vector3?
	local here = currentPlanetIndex(player)
	local kind = mission.kind
	local mine = world.mine
	if kind == "page" then
		local page = Quests.Pages[1]
		for _, pg in Quests.Pages do
			if pg.id == mission.target then
				page = pg
			end
		end
		if page.where == 0 then
			return if here == 0 then world.hubPage + Vector3.new(0, 3, 0) else nil
		end
		local planet = world.planets[page.where]
		if here == page.where and planet then
			return planet.page + Vector3.new(0, 3, 0)
		end
		return if here == 0 then Config.PortalPosition + Vector3.new(0, 4, 0) else nil
	elseif kind == "dig" or kind == "kill" or kind == "depth" or kind == "ore" or kind == "elite" then
		if here ~= 0 or (player:GetAttribute("MineLevel") or 0) > 0 then
			return nil
		end
		if data.mineDepth >= 1 then
			return mine.surfaceLift.Position
		end
		return Vector3.new(0, 3, (Config.Mine.min.Z + Config.Mine.max.Z) / 2)
	elseif kind == "craft" then
		return if here == 0 then mine.forgePos + Vector3.new(0, 3, 0) else nil
	elseif kind == "boss" and mission.target == "deep_worm" then
		return if here == 0 and (player:GetAttribute("MineLevel") or 0) == 0 then mine.surfaceLift.Position else nil
	elseif kind == "reach" or kind == "photo" or kind == "boss" then
		return if here == 0 then Config.PortalPosition + Vector3.new(0, 4, 0) else nil
	elseif kind == "baselevel" then
		return if here == 0 then BaseService.GetSpawn(player).Position else nil
	end
	return nil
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
	local mission = Quests.Missions[data.mission]
	local event = ctx.Events.Current()
	return {
		coins = data.coins,
		ores = data.ores,
		trophies = data.trophies,
		weapons = data.weapons,
		equippedWeapon = data.equippedWeapon,
		armors = data.armors,
		equippedArmor = data.equippedArmor,
		mineDepth = data.mineDepth,
		bag = data.bag,
		bagCap = MineService.BagCapacity(player),
		picks = data.picks,
		equippedPick = MineService.CurrentPick(data).id,
		defeated = data.defeated,
		mineLevel = player:GetAttribute("MineLevel") or 0,
		gateMissing = MineService.GateMissing(data),
		vault = data.vault,
		income = BaseService.GetIncome(player),
		upgrades = data.upgrades,
		monsters = data.monsters,
		mutants = data.mutants,
		boxes = data.boxes,
		giftIn = BoxService.GiftIn(player),
		discovered = data.discovered,
		maxPlanet = data.maxPlanet,
		planet = currentPlanetIndex(player),
		totalPhotos = data.totalPhotos,
		totalCaptured = data.totalCaptured,
		carry = EnemyService.CarryState(player),
		pages = data.pages,
		chapter = data.chapter,
		stats = data.stats,
		passes = MonetizationService.Passes(player),
		purchases = data.purchases,
		level = data.level,
		xp = data.xp,
		xpNeed = Config.XpForLevel(data.level),
		cameras = data.cameras,
		equippedCamera = data.equippedCamera,
		eggs = data.eggs,
		boosts = boosts,
		slots = MonetizationService.Slots(player),
		tutorial = ProgressService.Tutorial.State(player),
		mission = mission and { text = mission.text, progress = data.missionProgress, amount = mission.amount, index = data.mission, total = #Quests.Missions, target = missionTarget(player, data, mission) } or nil,
		daily = data.daily.list,
		weekly = data.weekly.list,
		bounty = { progress = data.bounty.progress, amount = Quests.BountyAmount, completed = data.bounty.completed },
		streak = data.login.streak,
		event = event and { name = event.name, desc = event.desc, endsIn = event.endsAt - now, color = event.color } or nil,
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
		ctx.Notify(player, "Spielstand konnte nicht geladen werden – Fortschritt wird in dieser Sitzung NICHT gespeichert. Bitte später neu beitreten.", Color3.fromRGB(255, 120, 120))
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
	BoxService.Join(player)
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
		ProgressService.CheckState(player) -- zeigt den Prolog beim ersten Besuch
		ProgressService.Radio(player, if data.chapter <= 0 then 9 else 3)
		if offline > 0 then
			ctx.Notify(player, "Während du weg warst: +" .. Util.Format(offline) .. " in deiner Kasse.", Color3.fromRGB(230, 190, 110))
		end
		local event = ctx.Events.Current()
		if event then
			ctx.Notify(player, "Event: " .. event.name .. " – " .. event.desc, event.color)
		end
		ProgressService.Login(player)
	end)
	ctx.MarkDirty(player)
end

local function onPlayerRemoving(player: Player)
	BaseService.Release(player)
	MineService.CleanupPlayer(player)
	EnemyService.CleanupPlayer(player)
	ProgressService.Cleanup(player)
	EggService.Cleanup(player)
	BoxService.Cleanup(player)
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
	if id == "speed" then
		applyStats(player)
	elseif id == "base" then
		BaseService.Refresh(player)
		local text = Config.BaseDecorText[level + 1]
		if text then
			ctx.Notify(player, "Scheune Stufe " .. (level + 1) .. ": " .. text .. ".", Color3.fromRGB(230, 180, 100))
		end
	end
	ctx.UpdateLeaderstats(player)
	ctx.MarkDirty(player)
	ctx.Sound(player, "upgrade")
	ProgressService.Track(player, "upgrade", id, 1)
	Remotes.FX:FireClient(player, { kind = "upgrade" })
	return true, def.name .. " → Level " .. (level + 1)
end

Remotes.BuyCamera.OnServerInvoke = function(player: Player, id: any): (boolean, string)
	if not allow(player, "camera", 0.3) then
		return false, "Moment..."
	end
	return EnemyService.BuyCamera(player, id)
end

Remotes.EquipCamera.OnServerInvoke = function(player: Player, id: any): (boolean, string)
	if not allow(player, "camera", 0.3) then
		return false, "Moment..."
	end
	return EnemyService.EquipCamera(player, id)
end

Remotes.HatchEgg.OnServerInvoke = function(player: Player, id: any): (boolean, string?)
	return EggService.Hatch(player, id)
end

Remotes.OpenBox.OnServerInvoke = function(player: Player, id: any): (boolean, string?)
	if not allow(player, "OpenBox", 0.5) then
		return false, nil
	end
	return BoxService.Open(player, id)
end

local function validDir(v: any): boolean
	return typeof(v) == "Vector3" and v.Magnitude > 0.5 and v.Magnitude < 2 and v.X == v.X and v.Y == v.Y and v.Z == v.Z
end

Remotes.Aim.OnServerEvent:Connect(function(player: Player, dir: any)
	if validDir(dir) and allow(player, "aim", 0.08) then
		EnemyService.Aim(player, dir)
	end
end)

Remotes.Focus.OnServerEvent:Connect(function(player: Player, on: any)
	if type(on) == "boolean" and allow(player, "focus", 0.05) then
		EnemyService.Focus(player, on)
	end
end)

Remotes.Photo.OnServerEvent:Connect(function(player: Player, dir: any, uid: any)
	if validDir(dir) then
		EnemyService.Photo(player, dir, if type(uid) == "number" then uid else nil)
	end
end)

Remotes.Emergency.OnServerEvent:Connect(function(player: Player)
	if allow(player, "emergency", 0.5) then
		EnemyService.Emergency(player)
	end
end)

Remotes.Launch.OnServerEvent:Connect(function(player: Player)
	if not allow(player, "launch", 1) then
		return
	end
	if not MineService.IsNearRamp(player) then
		ctx.Notify(player, "Geh zuerst zum Tor hinter dem Schneefeld.", Color3.fromRGB(220, 160, 140))
		return
	end
	MineService.Launch(player)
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

Remotes.Dig.OnServerEvent:Connect(function(player: Player, hitPos: any, normal: any, target: any)
	if typeof(hitPos) == "Vector3" and hitPos.X == hitPos.X and hitPos.Magnitude < 5000 then
		MineService.Dig(player, hitPos, normal, if typeof(target) == "Instance" then target else nil)
	end
end)

Remotes.Attack.OnServerEvent:Connect(function(player: Player, dir: any)
	if validDir(dir) then
		MineService.Attack(player, dir)
	end
end)

Remotes.Craft.OnServerInvoke = function(player: Player, kind: any, id: any): (boolean, string)
	if not allow(player, "craft", 0.4) then
		return false, "Moment..."
	end
	return MineService.Craft(player, kind, id)
end

Remotes.Equip.OnServerInvoke = function(player: Player, kind: any, id: any): (boolean, string)
	if not allow(player, "equip", 0.3) then
		return false, "Moment..."
	end
	return MineService.Equip(player, kind, id)
end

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
	if EnemyService.IsCarrying(player) and ctx.LastPlanet[player] then
		ctx.Notify(player, "Erst die Fotos retten! Lauf in den Lichtkreis.", Color3.fromRGB(230, 150, 120))
		return
	end
	if target == "surface" or target == "deep" then
		teleportCooldown[player] = now + 2
		if target == "surface" then
			MineService.GoUp(player)
		else
			MineService.GoDown(player)
		end
	elseif target == "base" or target == "snowfield" or target == "ramp" or target == "forge" then
		teleportCooldown[player] = now + 2
		if ctx.LastPlanet[player] then
			EnemyService.LeftDimension(player)
		end
		ctx.LastPlanet[player] = nil
		if target == "base" then
			character:PivotTo(BaseService.GetSpawn(player))
		else
			local pos = if target == "ramp" then Config.PortalPosition + Vector3.new(0, 4, 22)
				elseif target == "forge" then Config.ForgePosition + Vector3.new(0, 4, -12)
				else Vector3.new(0, 4, Config.SnowfieldMax.Z + 8)
			if target == "ramp" then
				-- um die Mine herum, damit niemand in ein Loch teleportiert wird
				pos = Config.PortalPosition + Vector3.new(-30, 4, 10)
			end
			character:PivotTo(CFrame.lookAt(pos, pos + Vector3.new(0, 0, -1)))
		end
	elseif type(target) == "number" then
		local planet = world.planets[target]
		if not planet then
			return
		end
		if target > data.maxPlanet then
			ctx.Notify(player, "Dieser Riss ist noch verschlossen. Öffne ihn am Tor mit Rissscherben.", Color3.fromRGB(220, 140, 140))
			return
		end
		teleportCooldown[player] = now + 5
		task.spawn(MineService.Travel, player, planet, false)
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

-- Dimension erkennen (sie liegen weit draußen auf der X-Achse) + Rettung bei Absturz
task.spawn(function()
	while true do
		task.wait(0.5)
		for _, player in Players:GetPlayers() do
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if not character or not root or ctx.Flying[player] then
				continue
			end
			local ok, err = pcall(function()
			local before = ctx.LastPlanet[player]
			local found = nil
			for _, planet in world.planets do
				local o = root.Position - planet.center
				if math.abs(o.X) <= planet.radius + 40 and math.abs(o.Z) <= planet.radius + 40 then
					found = planet
				end
			end
			ctx.LastPlanet[player] = found
			if before ~= found then
				ctx.MarkDirty(player)
			end
			local inMine = not found and Config.InMineArea(root.Position)
			if inMine and root.Position.Y < Config.Mine.bedrock - 10 then
				character:PivotTo(world.mine.surfaceLift)
				root.AssemblyLinearVelocity = Vector3.zero
			elseif root.Position.Y < -6 and not inMine then
				character:PivotTo(if found then found.landing else BaseService.GetSpawn(player))
				root.AssemblyLinearVelocity = Vector3.zero
			end
			end)
			if not ok then
				warn("[Main] Ortserkennung: " .. tostring(err))
			end
		end
	end
end)

-- Planeten-Portale
for _, planet in world.planets do
	planet.portalPrompt.Triggered:Connect(function(player)
		local character = player.Character
		if character and not ctx.Flying[player] then
			EnemyService.LeftDimension(player)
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

print("[" .. Config.GameName .. "] Server gestartet")
