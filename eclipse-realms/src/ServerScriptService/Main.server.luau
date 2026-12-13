--!strict
-- ECLIPSE: REALMS OF CHAOS – Server-Einstieg.
-- Baut den gemeinsamen Kontext (ctx), startet alle Dienste in fester Reihenfolge und verteilt Client-Anfragen.
-- Grundsatz: der Client schickt nur Wünsche. Jede Anfrage wird typgeprüft, gedrosselt und vom Dienst selbst geprüft.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Config = require(ReplicatedStorage.Shared.Config)
local Quests = require(ReplicatedStorage.Shared.Quests)

local SSS = ServerScriptService
local DataService = require(SSS.Data.DataService)
local Guard = require(SSS.Security.Guard)
local WorldService = require(SSS.Services.WorldService)
local InventoryService = require(SSS.Services.InventoryService)
local PlayerService = require(SSS.Services.PlayerService)
local ResourceService = require(SSS.Services.ResourceService)
local CraftingService = require(SSS.Services.CraftingService)
local CombatService = require(SSS.Services.CombatService)
local BuildService = require(SSS.Services.BuildService)
local CreatureService = require(SSS.Services.CreatureService)
local QuestService = require(SSS.Services.QuestService)
local MonetizationService = require(SSS.Services.MonetizationService)
local RealmService = require(SSS.Services.RealmService)

----------------------------------------------------------------------
-- Remotes
----------------------------------------------------------------------
local remoteFolder = Instance.new("Folder")
remoteFolder.Name = "Remotes"
local remotes: { [string]: RemoteEvent } = {}
for _, name in { "Act", "Vitals", "State", "Slow", "FX", "Notify", "Chest" } do
	local r = Instance.new("RemoteEvent")
	r.Name = name
	r.Parent = remoteFolder
	remotes[name] = r
end
remoteFolder.Parent = ReplicatedStorage

----------------------------------------------------------------------
-- Kontext
----------------------------------------------------------------------
local dirty: { [Player]: boolean } = {}
local ready: { [Player]: boolean } = {}

local ctx: any = {
	Data = DataService,
	Guard = Guard,
	World = WorldService,
	Inventory = InventoryService,
	Player = PlayerService,
	Resources = ResourceService,
	Crafting = CraftingService,
	Combat = CombatService,
	Build = BuildService,
	Creatures = CreatureService,
	Quest = QuestService,
	Monetization = MonetizationService,
	Realm = RealmService,
	Remotes = remotes,
}

function ctx.Notify(player: Player, text: string, color: Color3?)
	if player.Parent then
		remotes.Notify:FireClient(player, text, color)
	end
end

function ctx.FX(player: Player, fx: any)
	if player.Parent then
		remotes.FX:FireClient(player, fx)
	end
end

-- Effekt an alle Spieler in der Nähe (Standard 220 Studs)
function ctx.FXAll(pos: Vector3, fx: any, except: Player?, radius: number?)
	local r = radius or 220
	for _, p in Players:GetPlayers() do
		if p ~= except then
			local _, root = PlayerService.Humanoid(p)
			if not root or (root.Position - pos).Magnitude <= r then
				remotes.FX:FireClient(p, fx)
			end
		end
	end
end

function ctx.MarkDirty(player: Player)
	dirty[player] = true
end

----------------------------------------------------------------------
-- Zustand an den Client
----------------------------------------------------------------------
local function pushState(player: Player)
	local data = DataService.Get(player)
	if not data then
		return
	end
	local q = Quests.List[data.quest]
	remotes.State:FireClient(player, {
		inv = InventoryService.Snapshot(player),
		sel = InventoryService.Selected(player),
		armor = data.armor or false,
		level = data.level,
		xp = data.xp,
		xpNext = Config.XpForLevel(data.level),
		tp = data.talentPoints,
		talents = data.talents,
		quest = if q
			then { id = q.id, title = q.title, text = q.text, chapter = q.chapter, progress = data.questProgress, amount = q.amount, index = data.quest, total = #Quests.List }
			else false,
		pieces = BuildService.PieceCount(player),
		maxPieces = Config.Build.maxPieces,
		hasBed = data.bed ~= nil,
		canSave = DataService.CanSave(player),
		shop = MonetizationService.Enabled(),
	})
end

task.spawn(function()
	while true do
		task.wait(0.25)
		for player in dirty do
			dirty[player] = nil
			if ready[player] then
				pushState(player)
			end
		end
	end
end)

task.spawn(function()
	while true do
		task.wait(1)
		for player in ready do
			remotes.Slow:FireClient(player, {
				guide = QuestService.GuidePoint(player) or false,
				pets = CreatureService.PetList(player),
				night = workspace:GetAttribute("Night") == true,
			})
		end
	end
end)

----------------------------------------------------------------------
-- Anfragen
----------------------------------------------------------------------
local function reply(player: Player, ok: boolean, msg: string?)
	if msg then
		ctx.Notify(player, msg, if ok then Color3.fromRGB(170, 230, 170) else Color3.fromRGB(255, 170, 120))
	end
	ctx.MarkDirty(player)
end

local handlers: { [string]: (Player, any, any, any) -> () } = {
	attack = function(p, kind, aim)
		CombatService.Attack(p, kind, aim)
	end,
	block = function(p, on)
		PlayerService.Block(p, on == true)
	end,
	dodge = function(p)
		PlayerService.Dodge(p)
	end,
	sprint = function(p, on)
		PlayerService.Sprint(p, on == true)
	end,
	drink = function(p)
		if Guard.Rate(p, "drink", 0.8) and not PlayerService.Drink(p) then
			ctx.Notify(p, "Hier ist kein Wasser. Geh an den Fluss.", Color3.fromRGB(255, 200, 140))
		end
	end,
	select = function(p, slot)
		local s = Guard.Int(slot, 1, Config.Inventory.hotbar)
		if s and Guard.Rate(p, "select", 0.05) then
			InventoryService.Select(p, s)
			ctx.MarkDirty(p)
		end
	end,
	move = function(p, a, b)
		local from, to = Guard.Int(a, 1, Config.Inventory.slots), Guard.Int(b, 1, Config.Inventory.slots)
		if from and to and Guard.Rate(p, "move", 0.05) then
			InventoryService.Move(p, from, to)
			ctx.MarkDirty(p)
		end
	end,
	use = function(p, slot)
		local s = Guard.Int(slot, 1, Config.Inventory.slots)
		if s and Guard.Rate(p, "use", 0.25) then
			local ok, msg = InventoryService.Use(p, s)
			reply(p, ok, msg)
		end
	end,
	unequipArmor = function(p)
		if Guard.Rate(p, "armor", 0.5) then
			InventoryService.UnequipArmor(p)
			ctx.MarkDirty(p)
		end
	end,
	craft = function(p, recipeId)
		local ok, msg = CraftingService.Craft(p, recipeId)
		reply(p, ok, msg)
	end,
	place = function(p, pieceId, tier, spec)
		local ok, msg = BuildService.Place(p, pieceId, tier, spec)
		reply(p, ok, msg)
	end,
	upgrade = function(p, key)
		local ok, msg = BuildService.Upgrade(p, key)
		reply(p, ok, msg)
	end,
	demolish = function(p, key)
		local ok, msg = BuildService.Demolish(p, key)
		reply(p, ok, msg)
	end,
	talent = function(p, id)
		if type(id) == "string" and Guard.Rate(p, "talent", 0.3) then
			local ok, msg = PlayerService.SpendTalent(p, id)
			reply(p, ok, msg)
		end
	end,
	pet = function(p, uid, cmd)
		if Guard.Rate(p, "pet", 0.3) then
			local ok, msg = CreatureService.Command(p, uid, cmd)
			reply(p, ok, msg)
		end
	end,
	ride = function(p, move, sprint)
		CreatureService.RideInput(p, move, sprint)
	end,
	dismount = function(p)
		CreatureService.Dismount(p)
	end,
	respawn = function(p)
		PlayerService.Respawn(p)
	end,
	travel = function(p, worldId)
		local ok, msg = RealmService.Travel(p, worldId)
		reply(p, ok, msg)
	end,
}

-- grobe Drossel gegen Flut: höchstens 45 Anfragen pro Sekunde je Spieler
local budget: { [Player]: { n: number, t: number } } = {}

remotes.Act.OnServerEvent:Connect(function(player: Player, name: any, a: any, b: any, c: any)
	if not ready[player] or type(name) ~= "string" then
		return
	end
	local now = os.clock()
	local old = budget[player]
	local bucket = if old and now - old.t <= 1 then old else { n = 0, t = now }
	budget[player] = bucket
	bucket.n += 1
	if bucket.n > 45 then
		Guard.Strike(player, "flood")
		return
	end
	local h = handlers[name]
	if not h then
		Guard.Strike(player, "unknown:" .. name:sub(1, 20))
		return
	end
	local ok, err = pcall(function()
		h(player, a, b, c)
	end)
	if not ok then
		warn("[Act]", name, err)
	end
end)

remotes.Chest.OnServerEvent:Connect(function(player: Player, msg: any)
	if ready[player] then
		BuildService.ChestCmd(player, msg)
	end
end)

----------------------------------------------------------------------
-- Start
----------------------------------------------------------------------
DataService.Init()
Guard.Init(ctx)
WorldService.Init(ctx)
InventoryService.Init(ctx)
PlayerService.Init(ctx)
ResourceService.Init(ctx)
CraftingService.Init(ctx)
CombatService.Init(ctx)
BuildService.Init(ctx)
CreatureService.Init(ctx)
QuestService.Init(ctx)
MonetizationService.Init(ctx)
RealmService.Init(ctx)

local function onJoin(player: Player)
	DataService.Load(player)
	if not player.Parent then
		DataService.Release(player)
		return
	end
	BuildService.LoadBase(player)
	local petsLoaded = false
	player.CharacterAdded:Connect(function()
		if not petsLoaded then
			petsLoaded = true
			task.delay(1.5, function()
				if player.Parent then
					CreatureService.LoadPets(player)
				end
			end)
		end
	end)
	PlayerService.Join(player)
	ready[player] = true
	ctx.MarkDirty(player)
	if not DataService.CanSave(player) then
		ctx.Notify(player, "Achtung: Speichern ist gerade nicht möglich. Dein Fortschritt in dieser Sitzung wird evtl. nicht gesichert.", Color3.fromRGB(255, 140, 120))
	end
end

local function onLeave(player: Player)
	ready[player] = nil
	dirty[player] = nil
	budget[player] = nil
	if not DataService.Get(player) then
		return
	end
	CreatureService.UnloadPets(player)
	BuildService.UnloadBase(player)
	PlayerService.Leave(player)
	InventoryService.Cleanup(player)
	Guard.Cleanup(player)
	DataService.Release(player)
end

Players.PlayerAdded:Connect(onJoin)
Players.PlayerRemoving:Connect(onLeave)
for _, p in Players:GetPlayers() do
	task.spawn(onJoin, p)
end
