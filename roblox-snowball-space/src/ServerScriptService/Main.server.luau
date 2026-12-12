-- Snowball to Space: Krampus Planets – Server-Hauptskript
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MarketplaceService = game:GetService("MarketplaceService")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Util = require(ReplicatedStorage.Shared.Util)

local Modules = script.Parent:WaitForChild("Modules")
local DataService = require(Modules.DataService)
local WorldBuilder = require(Modules.WorldBuilder)
local BaseService = require(Modules.BaseService)
local EnemyService = require(Modules.EnemyService)
local SnowService = require(Modules.SnowService)
local LootService = require(Modules.LootService)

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

local Remotes = {
	State = remote("RemoteEvent", "State") :: RemoteEvent,
	Notify = remote("RemoteEvent", "Notify") :: RemoteEvent,
	Popup = remote("RemoteEvent", "Popup") :: RemoteEvent,
	Sound = remote("RemoteEvent", "Sound") :: RemoteEvent,
	Hit = remote("RemoteEvent", "Hit") :: RemoteEvent,
	LaunchFX = remote("RemoteEvent", "LaunchFX") :: RemoteEvent,
	Teleport = remote("RemoteEvent", "Teleport") :: RemoteEvent,
	BuyUpgrade = remote("RemoteFunction", "BuyUpgrade") :: RemoteFunction,
}

----------------------------------------------------------------------
-- Gemeinsamer Kontext für alle Module
----------------------------------------------------------------------
local world = WorldBuilder.Build()
local dirty: { [Player]: boolean } = {}
local passes: { [Player]: { [string]: boolean } } = {}

local ctx: any = {
	World = world,
	Data = DataService,
	Remotes = Remotes,
	Bases = BaseService,
	Enemies = EnemyService,
	Flying = {} :: { [Player]: boolean },
	LastPlanet = {} :: { [Player]: any },
}

function ctx.MarkDirty(player: Player)
	dirty[player] = true
end

function ctx.Notify(player: Player, text: string, color: Color3?)
	Remotes.Notify:FireClient(player, text, color or Color3.new(1, 1, 1))
end

function ctx.Popup(player: Player, position: Vector3, text: string, color: Color3)
	Remotes.Popup:FireClient(player, position, text, color)
end

function ctx.Sound(player: Player, name: string)
	Remotes.Sound:FireClient(player, name)
end

function ctx.CoinMult(player: Player): number
	local p = passes[player]
	return if p and p.DoubleCoins then 2 else 1
end

function ctx.SnowMult(player: Player): number
	local p = passes[player]
	return if p and p.DoubleSnow then 2 else 1
end

function ctx.UpdateLeaderstats(player: Player)
	local data = DataService.Get(player)
	local stats = player:FindFirstChild("leaderstats")
	if not data or not stats then
		return
	end
	local coins = stats:FindFirstChild("Münzen") :: StringValue?
	local planet = stats:FindFirstChild("Planet") :: IntValue?
	if coins then
		coins.Value = Util.Format(data.coins)
	end
	if planet then
		planet.Value = data.maxPlanet
	end
end

function ctx.AddCoins(player: Player, amount: number, applyMult: boolean)
	local data = DataService.Get(player)
	if not data then
		return
	end
	if applyMult then
		amount *= ctx.CoinMult(player)
	end
	data.coins += amount
	ctx.UpdateLeaderstats(player)
	ctx.MarkDirty(player)
end

remoteFolder.Parent = ReplicatedStorage

BaseService.Init(ctx)
EnemyService.Init(ctx)
SnowService.Init(ctx)
LootService.Init(ctx)

----------------------------------------------------------------------
-- Zuckerstangen-Schwert
----------------------------------------------------------------------
local function createSword(player: Player): Tool
	local tool = Instance.new("Tool")
	tool.Name = "Zuckerstange"
	tool.ToolTip = "Klicken/Tippen zum Zuschlagen"
	tool.CanBeDropped = false
	tool.RequiresHandle = true

	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.5, 0.5, 4.5)
	handle.Color = Color3.fromRGB(230, 30, 40)
	handle.Material = Enum.Material.SmoothPlastic
	handle.CanCollide = false
	handle.Massless = true
	handle.Parent = tool

	local function attach(size: Vector3, offset: CFrame, color: Color3, shape: Enum.PartType?)
		local p = Instance.new("Part")
		p.Size = size
		p.Color = color
		p.Material = Enum.Material.SmoothPlastic
		p.CanCollide = false
		p.Massless = true
		if shape then
			p.Shape = shape
		end
		p.CFrame = handle.CFrame * offset
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = handle
		weld.Part1 = p
		weld.Parent = p
		p.Parent = tool
	end
	for i = -3, 3 do
		attach(Vector3.new(0.18, 0.56, 0.56), CFrame.new(0, 0, i * 0.6) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(250, 250, 250), Enum.PartType.Cylinder)
	end
	attach(Vector3.new(0.5, 1.4, 0.5), CFrame.new(0, 0.45, -2.25), Color3.fromRGB(230, 30, 40))
	attach(Vector3.new(0.5, 0.5, 1.0), CFrame.new(0, 1.15, -1.9), Color3.fromRGB(250, 250, 250))

	local slash = Instance.new("Sound")
	slash.SoundId = "rbxasset://sounds/swordslash.wav"
	slash.Volume = 0.6
	slash.Parent = handle

	tool.Activated:Connect(function()
		local data = DataService.Get(player)
		if not data then
			return
		end
		local anim = Instance.new("StringValue")
		anim.Name = "toolanim"
		anim.Value = "Slash"
		anim.Parent = tool
		slash:Play()
		EnemyService.PlayerAttack(player, Config.SwordDamage(data.upgrades.sword or 0), 9)
	end)
	return tool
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
	local backpack = player:FindFirstChildOfClass("Backpack")
	if backpack and not backpack:FindFirstChild("Zuckerstange") then
		createSword(player).Parent = backpack
	end
	task.defer(function()
		if character.Parent then
			character:PivotTo(BaseService.GetSpawn(player))
		end
	end)
	humanoid.Died:Connect(function()
		ctx.Flying[player] = false
		ctx.LastPlanet[player] = nil
		ctx.Notify(player, "💀 Besiegt! Du startest in deiner Basis neu. Tipp: Rüstung & Schwert verbessern.", Color3.fromRGB(255, 120, 120))
	end)
end

local function buildState(player: Player): any
	local data = DataService.Get(player)
	if not data then
		return nil
	end
	return {
		coins = data.coins,
		snow = data.snow,
		power = Config.LaunchPower(data.snow, data.upgrades.booster or 0),
		vault = data.vault,
		income = BaseService.GetIncome(player),
		upgrades = data.upgrades,
		monsters = data.monsters,
		maxPlanet = data.maxPlanet,
		totalKills = data.totalKills,
		totalCaptured = data.totalCaptured,
		passes = passes[player] or {},
	}
end

local function onPlayerAdded(player: Player)
	local leaderstats = Instance.new("Folder")
	leaderstats.Name = "leaderstats"
	local coins = Instance.new("StringValue")
	coins.Name = "Münzen"
	coins.Value = "..."
	coins.Parent = leaderstats
	local planet = Instance.new("IntValue")
	planet.Name = "Planet"
	planet.Parent = leaderstats
	leaderstats.Parent = player

	local data = DataService.Load(player)
	if not player.Parent then
		DataService.Release(player)
		return
	end

	-- Game Passes
	passes[player] = {}
	for name, id in Config.GamePasses do
		if id ~= 0 then
			local ok, owns = pcall(function()
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, id)
			end)
			passes[player][name] = ok and owns == true
		end
	end

	-- Offline-Einnahmen
	local away = math.clamp(os.time() - (data.lastOnline or os.time()), 0, Config.OfflineEarningsCapSeconds)
	local offline = math.floor(away * (data.lastIncome or 0) * Config.OfflineEarningsRate)

	if not BaseService.Assign(player) then
		ctx.Notify(player, "Server voll – keine freie Basis. Bitte einen anderen Server wählen.", Color3.fromRGB(255, 120, 120))
	end
	if offline > 0 then
		data.vault += offline
	end
	ctx.UpdateLeaderstats(player)

	player.CharacterAdded:Connect(function(character)
		onCharacter(player, character)
	end)
	if player.Character then
		task.spawn(onCharacter, player, player.Character)
	end

	task.delay(2, function()
		if not player.Parent then
			return
		end
		ctx.Notify(player, "❄️ Willkommen bei " .. Config.GameName .. "!", Color3.fromRGB(150, 220, 255))
		ctx.Notify(player, "Sammle Schneeflocken, starte an der Rampe 🚀 und fange Horror-Monster 👻!", Color3.fromRGB(255, 255, 255))
		if offline > 0 then
			ctx.Notify(player, "💰 Während du weg warst: +" .. Util.Format(offline) .. " im Tresor!", Color3.fromRGB(255, 220, 60))
		end
	end)
	ctx.MarkDirty(player)
end

local function onPlayerRemoving(player: Player)
	BaseService.Release(player)
	SnowService.CleanupPlayer(player)
	EnemyService.CleanupPlayer(player)
	DataService.Release(player)
	passes[player] = nil
	dirty[player] = nil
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

MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, purchased)
	if not purchased then
		return
	end
	for name, id in Config.GamePasses do
		if id == passId then
			passes[player] = passes[player] or {}
			passes[player][name] = true
			ctx.Notify(player, "⭐ Danke! Game Pass aktiviert.", Color3.fromRGB(255, 220, 60))
			BaseService.Refresh(player)
		end
	end
end)

----------------------------------------------------------------------
-- Remotes vom Client
----------------------------------------------------------------------
Remotes.BuyUpgrade.OnServerInvoke = function(player: Player, id: any): (boolean, string)
	if type(id) ~= "string" then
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
	end
	ctx.UpdateLeaderstats(player)
	ctx.MarkDirty(player)
	ctx.Sound(player, "upgrade")
	return true, def.name .. " → Level " .. (level + 1)
end

local teleportCooldown: { [Player]: number } = {}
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
		teleportCooldown[player] = now + 3
		ctx.LastPlanet[player] = nil
		character:PivotTo(BaseService.GetSpawn(player))
	elseif type(target) == "number" then
		local planet = world.planets[target]
		if not planet then
			return
		end
		if target > data.maxPlanet then
			ctx.Notify(player, "🔒 Erst mit dem Schneeball dorthin fliegen, um den Planeten freizuschalten!", Color3.fromRGB(255, 140, 140))
			return
		end
		teleportCooldown[player] = now + 3
		ctx.LastPlanet[player] = planet
		character:PivotTo(planet.landing)
		ctx.Notify(player, "🌍 Willkommen auf " .. planet.def.name .. "!", planet.def.accentColor)
	end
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

-- Status an Clients senden (gebündelt)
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

-- Rettung bei Absturz von Planeten oder der Erde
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
			-- Planeten erkennen
			for _, planet in world.planets do
				local offset = root.Position - planet.center
				if Vector3.new(offset.X, 0, offset.Z).Magnitude <= planet.radius + 10 and offset.Y > -5 and offset.Y < 150 then
					ctx.LastPlanet[player] = planet
				end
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
