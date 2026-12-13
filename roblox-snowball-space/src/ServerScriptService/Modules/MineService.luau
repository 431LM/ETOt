-- MineService: Opas Mine unter dem Schneefeld, die Schmiede und das Tor.
--   Graben:   Blöcke haben Härte; die Spitzhacke macht Schaden. Erzblöcke geben Erz (Grubenlampe: Chance auf doppelt).
--   Tiefe:    Unter jeder Gesteinsschicht liegt eine Höhle mit Monstern. Der Förderkorb bringt dich hoch und runter.
--   Schmiede: Aus Erz und Trophäen werden Waffen und Rüstungen (nur am Amboss im Dorf).
--   Tor:      Rissscherben + Mindestlevel öffnen die nächste Dimension.
-- Alles wird auf dem Server geprüft (Reichweite, Abklingzeit, Rezept, Level).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Models = require(ReplicatedStorage.Shared.Models)

local MineService = {}

local ctx: any
local rng = Random.new()
local M = Config.Mine
local TRAVEL_SECONDS = 3.6
local FORGE_RANGE = 32

local blockHp: { [BasePart]: number } = {}
local broken: { [BasePart]: number } = {}
local lastDig: { [Player]: number } = {}
local lastAttack: { [Player]: number } = {}

local function rootOf(player: Player): (BasePart?, Humanoid?)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if root and humanoid and humanoid.Health > 0 then
		return root, humanoid
	end
	return nil, nil
end

----------------------------------------------------------------------
-- Blöcke
----------------------------------------------------------------------
local function setVisible(block: BasePart, visible: boolean)
	block.Transparency = if visible then 0 else 1
	block.CanCollide = visible
	block.CanQuery = visible
	for _, d in block:GetChildren() do
		if d:IsA("BasePart") then
			d.Transparency = if visible then 0 else 1
		elseif d:IsA("Light") then
			d.Enabled = visible
		end
	end
end

local function hardness(block: BasePart): number
	local layer = M.layers[block:GetAttribute("Layer") or 1]
	return (if layer then layer.hardness else 2) + (if block:GetAttribute("Ore") then 1 else 0)
end

function MineService.OreMult(player: Player): number
	local m = ctx.Monetization.SnowMult(player) -- Boost-Schlüssel "snow" = Erz
	if workspace:GetAttribute("BlackHoleActive") then
		m *= Config.BlackHole.oreMult
	end
	return m
end

function MineService.Dig(player: Player, block: any)
	local data = ctx.Data.Get(player)
	local root = rootOf(player)
	local now = os.clock()
	if not data or not root or ctx.Flying[player] then
		return
	end
	if typeof(block) ~= "Instance" or not block:IsA("BasePart") or block.Parent ~= ctx.World.mine.blocks or broken[block] then
		return
	end
	if (lastDig[player] or 0) > now then
		return
	end
	lastDig[player] = now + M.digCooldown
	local reach = M.reach + (if ctx.Monetization.HasPass(player, "AutoCollect") then 8 else 0)
	if (block.Position - root.Position).Magnitude > reach then
		return
	end
	local ore = block:GetAttribute("Ore") :: string?
	local hp = (blockHp[block] or hardness(block)) - Config.DigPower(data.upgrades.pick or 0)
	ctx.FX(block.Position, { kind = "dig", at = block.Position, color = if ore then Config.Ores[ore].color else block.Color, size = M.block, broke = hp <= 0 }, nil, 120)
	if hp > 0 then
		blockHp[block] = hp
		return
	end
	blockHp[block] = nil
	broken[block] = now
	setVisible(block, false)
	data.stats.dug = (data.stats.dug or 0) + 1
	ctx.Progress.Track(player, "dig", "any", 1)
	if ore and Config.Ores[ore] then
		local amount = 1
		if rng:NextNumber() < Config.DoubleOreChance(data.upgrades.orelamp or 0) then
			amount = 2
		end
		amount = math.max(1, math.floor(amount * MineService.OreMult(player)))
		data.ores[ore] = (data.ores[ore] or 0) + amount
		local def = Config.Ores[ore]
		ctx.Popup(player, block.Position + Vector3.new(0, 4, 0), "+" .. amount .. " " .. def.name, def.color, ore == "shard" or amount > 1)
		ctx.Sound(player, if ore == "shard" then "golden" else "ore")
		ctx.Progress.Track(player, "ore", ore, amount)
		ctx.Progress.AddXp(player, Config.Xp.ore * (block:GetAttribute("Layer") or 1))
		if ore == "shard" then
			ctx.Progress.CheckState(player)
		end
	end
	ctx.MarkDirty(player)
end

-- abgebaute Blöcke wachsen nach, wenn niemand in der Nähe ist
local function regenLoop()
	while true do
		task.wait(4)
		local now = os.clock()
		local roots = {}
		for _, p in Players:GetPlayers() do
			local character = p.Character
			local r = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if r then
				table.insert(roots, r.Position)
			end
		end
		for block, t in broken do
			if now - t >= M.regenSeconds then
				local near = false
				for _, pos in roots do
					if (pos - block.Position).Magnitude < 16 then
						near = true
						break
					end
				end
				if not near then
					broken[block] = nil
					setVisible(block, true)
				end
			end
		end
	end
end

----------------------------------------------------------------------
-- Förderkorb und Tiefe
----------------------------------------------------------------------
local function goUp(player: Player)
	local character = player.Character
	if character and not ctx.Flying[player] then
		ctx.Enemies.LeftDimension(player)
		character:PivotTo(ctx.World.mine.surfaceLift)
		ctx.MarkDirty(player)
	end
end
MineService.GoUp = goUp

function MineService.GoDown(player: Player)
	local data = ctx.Data.Get(player)
	local character = player.Character
	if not data or not character or ctx.Flying[player] then
		return
	end
	local level = ctx.World.mine.levels[math.clamp(data.mineDepth, 1, #ctx.World.mine.levels)]
	if data.mineDepth < 1 then
		ctx.Notify(player, "Der Förderkorb fährt nur in Höhlen, die du schon erreicht hast. Grab dich durch die Frostkruste!", Color3.fromRGB(220, 190, 150))
		return
	end
	character:PivotTo(level.liftLanding)
	ctx.MarkDirty(player)
end

local function depthLoop()
	while true do
		task.wait(0.5)
		for _, player in Players:GetPlayers() do
			local data = ctx.Data.Get(player)
			local root = rootOf(player)
			if not data or not root then
				continue
			end
			local level = Config.MineLevelAt(root.Position)
			if player:GetAttribute("MineLevel") ~= level then
				player:SetAttribute("MineLevel", level)
				ctx.MarkDirty(player)
			end
			if level > data.mineDepth then
				data.mineDepth = level
				local layer = M.layers[level]
				ctx.Remotes.Banner:FireClient(player, string.upper(layer.cavern), layer.light)
				ctx.Notify(player, "Neue Tiefe erreicht: " .. layer.cavern .. ". Der Förderkorb bringt dich ab jetzt direkt hierher.", layer.light)
				ctx.Progress.Track(player, "depth", tostring(level), 1)
				ctx.MarkDirty(player)
			end
		end
	end
end

----------------------------------------------------------------------
-- Reisen und das Tor
----------------------------------------------------------------------
function MineService.IsNearRamp(player: Player): boolean
	local root = rootOf(player)
	return root ~= nil and (root.Position - Config.PortalPosition).Magnitude <= 40
end

function MineService.Travel(player: Player, target: any, viaGate: boolean)
	local root = rootOf(player)
	if not root or ctx.Flying[player] then
		return
	end
	ctx.Flying[player] = true
	ctx.Remotes.LaunchFX:FireClient(player, target.def.name, TRAVEL_SECONDS, target.index, viaGate)
	ctx.Sound(player, "launch")
	root.Anchored = true
	task.spawn(function()
		pcall(function()
			player:RequestStreamAroundAsync(target.landing.Position, 3)
		end)
	end)
	task.wait(TRAVEL_SECONDS * 0.55)
	if root.Parent then
		root.CFrame = target.landing
	end
	task.wait(0.3)
	if root.Parent then
		root.Anchored = false
		root.AssemblyLinearVelocity = Vector3.zero
	end
	ctx.Flying[player] = false
	ctx.LastPlanet[player] = target
	ctx.MarkDirty(player)
end

-- Was fehlt noch für den nächsten Riss? (nil = alles da)
function MineService.GateMissing(data: any): string?
	local def = Config.Planets[data.maxPlanet + 1]
	if not def then
		return nil
	end
	local parts = {}
	local have = data.ores.shard or 0
	if have < def.required then
		table.insert(parts, string.format("%d Rissscherben (du hast %d)", def.required, have))
	end
	if data.level < def.minLevel then
		table.insert(parts, string.format("Level %d (du bist %d)", def.minLevel, data.level))
	end
	return if #parts > 0 then table.concat(parts, " und ") else nil
end

function MineService.Launch(player: Player)
	local data = ctx.Data.Get(player)
	local root, humanoid = rootOf(player)
	if not data or not root or not humanoid or ctx.Flying[player] then
		return
	end
	local planets = ctx.World.planets
	local target = planets[data.maxPlanet + 1]
	if not target then
		ctx.Notify(player, "Alle Risse sind offen. Wähle dein Ziel unter „Die Risse“.", Color3.fromRGB(200, 180, 255))
		MineService.Travel(player, planets[#planets], true)
		return
	end
	local missing = MineService.GateMissing(data)
	if missing then
		if data.maxPlanet >= 1 then
			ctx.Notify(player, "Für " .. target.def.name .. " brauchst du noch " .. missing .. ". Das Tor bringt dich solange nach " .. planets[data.maxPlanet].def.name .. ".", Color3.fromRGB(200, 180, 255))
			MineService.Travel(player, planets[data.maxPlanet], true)
		else
			ctx.Notify(player, "Das Tor bleibt stumm. Es braucht " .. missing .. ". Rissscherben findest du lila leuchtend in der Mine.", Color3.fromRGB(220, 140, 140))
		end
		return
	end
	data.ores.shard -= target.def.required
	data.maxPlanet = target.index
	ctx.UpdateLeaderstats(player)
	data.stats.launches = (data.stats.launches or 0) + 1
	ctx.MarkDirty(player)
	ctx.Progress.Track(player, "launch", tostring(target.index), 1)
	ctx.Progress.AddXp(player, Config.Xp.launch)
	ctx.FX(Config.PortalPosition, { kind = "launch", at = ctx.World.rampTop }, nil, 300)
	MineService.Travel(player, target, true)
	ctx.Remotes.Discover:FireClient(player, target.index)
	ctx.Notify(player, "Ein neuer Riss. Ab jetzt kannst du über „Die Risse“ jederzeit hierher.", Color3.fromRGB(180, 160, 255))
	ctx.Progress.CheckState(player)
end

----------------------------------------------------------------------
-- Werkzeuge, Rüstung, Schmiede
----------------------------------------------------------------------
function MineService.GiveTools(player: Player)
	local data = ctx.Data.Get(player)
	local character = player.Character
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not data or not character or not backpack then
		return
	end
	if not data.weapons[data.equippedWeapon] or not Config.WeaponById[data.equippedWeapon] then
		data.equippedWeapon = "stick"
		data.weapons.stick = true
	end
	local held: string? = nil
	for _, container in { character, backpack } do
		for _, tool in container:GetChildren() do
			if tool:IsA("Tool") and (tool:GetAttribute("WeaponId") or tool:GetAttribute("Pickaxe")) then
				if container == character then
					held = if tool:GetAttribute("Pickaxe") then "pick" else "weapon"
				end
				tool:Destroy()
			end
		end
	end
	local weapon = Models.Weapon(data.equippedWeapon)
	weapon.Parent = backpack
	local pick = Models.Pickaxe()
	pick.Parent = backpack
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid and held then
		humanoid:EquipTool(if held == "pick" then pick else weapon)
	end
end

function MineService.ApplyArmor(player: Player)
	local data = ctx.Data.Get(player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not data or not character or not humanoid then
		return
	end
	local old = character:FindFirstChild("ArmorSet")
	if old then
		old:Destroy()
	end
	local def = Config.ArmorById[data.equippedArmor]
	if def and not data.armors[def.id] then
		def = nil
		data.equippedArmor = ""
	end
	local ratio = if humanoid.MaxHealth > 0 then humanoid.Health / humanoid.MaxHealth else 1
	humanoid.MaxHealth = Config.Combat.playerHp + (if def then def.hp else 0)
	humanoid.Health = math.max(1, humanoid.MaxHealth * ratio)
	if not def then
		return
	end
	local torso = (character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")) :: BasePart?
	local model = Models.Armor(def.id)
	if not torso or not model then
		return
	end
	model.Name = "ArmorSet"
	for _, p in model:GetChildren() do
		if p:IsA("BasePart") then
			local offset = p.CFrame
			p.CFrame = torso.CFrame * offset
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = torso
			weld.Part1 = p
			weld.Parent = p
		end
	end
	model.Parent = character
end

local function nearForge(player: Player): boolean
	local root = rootOf(player)
	return root ~= nil and (root.Position - ctx.World.mine.forgePos).Magnitude <= FORGE_RANGE
end

local function hasRecipe(data: any, recipe: Config.Recipe): boolean
	for id, n in (recipe.ores or {}) :: { [string]: number } do
		if (data.ores[id] or 0) < n then
			return false
		end
	end
	for id, n in (recipe.trophies or {}) :: { [string]: number } do
		if (data.trophies[id] or 0) < n then
			return false
		end
	end
	return data.coins >= (recipe.coins or 0)
end

local function pay(data: any, recipe: Config.Recipe)
	for id, n in (recipe.ores or {}) :: { [string]: number } do
		data.ores[id] -= n
	end
	for id, n in (recipe.trophies or {}) :: { [string]: number } do
		data.trophies[id] -= n
	end
	data.coins -= recipe.coins or 0
end

function MineService.Equip(player: Player, kind: any, id: any): (boolean, string)
	local data = ctx.Data.Get(player)
	if not data or type(id) ~= "string" then
		return false, "Ungültig"
	end
	if kind == "weapon" then
		local def = Config.WeaponById[id]
		if not def or not data.weapons[id] then
			return false, "Diese Waffe besitzt du nicht."
		end
		data.equippedWeapon = id
		MineService.GiveTools(player)
		ctx.MarkDirty(player)
		return true, def.name .. " ausgerüstet."
	elseif kind == "armor" then
		if id == "" then
			data.equippedArmor = ""
			MineService.ApplyArmor(player)
			ctx.MarkDirty(player)
			return true, "Rüstung abgelegt."
		end
		local def = Config.ArmorById[id]
		if not def or not data.armors[id] then
			return false, "Diese Rüstung besitzt du nicht."
		end
		data.equippedArmor = id
		MineService.ApplyArmor(player)
		ctx.MarkDirty(player)
		return true, def.name .. " angelegt."
	end
	return false, "Ungültig"
end

function MineService.Craft(player: Player, kind: any, id: any): (boolean, string)
	local data = ctx.Data.Get(player)
	if not data or type(id) ~= "string" then
		return false, "Ungültig"
	end
	local def: any = if kind == "weapon" then Config.WeaponById[id] elseif kind == "armor" then Config.ArmorById[id] else nil
	if not def then
		return false, "Ungültig"
	end
	local owned = if kind == "weapon" then data.weapons[id] else data.armors[id]
	if owned then
		return MineService.Equip(player, kind, id)
	end
	if not nearForge(player) then
		return false, "Geschmiedet wird nur am Amboss der Schmiede im Dorf."
	end
	if data.level < def.level then
		return false, "Dafür brauchst du Level " .. def.level .. "."
	end
	if not hasRecipe(data, def.recipe) then
		return false, "Dir fehlen noch Erze oder Trophäen."
	end
	pay(data, def.recipe)
	if kind == "weapon" then
		data.weapons[id] = true
		data.equippedWeapon = id
		MineService.GiveTools(player)
	else
		data.armors[id] = true
		data.equippedArmor = id
		MineService.ApplyArmor(player)
	end
	data.stats.crafted = (data.stats.crafted or 0) + 1
	ctx.Progress.AddXp(player, Config.Xp.craft)
	ctx.Progress.Track(player, "craft", id, 1)
	ctx.Progress.CheckState(player)
	ctx.Remotes.Banner:FireClient(player, string.upper(def.name), def.color)
	ctx.Sound(player, "forge")
	ctx.FX(ctx.World.mine.forgePos, { kind = "forge", at = ctx.World.mine.forgePos + Vector3.new(3, 5, 0), color = def.color }, nil, 120)
	ctx.UpdateLeaderstats(player)
	ctx.MarkDirty(player)
	return true, def.name .. " geschmiedet!"
end

function MineService.Attack(player: Player, dir: Vector3)
	local data = ctx.Data.Get(player)
	if not data then
		return
	end
	local weapon = Config.WeaponById[data.equippedWeapon] or Config.WeaponById.stick
	local now = os.clock()
	if (lastAttack[player] or 0) > now then
		return
	end
	lastAttack[player] = now + weapon.cooldown * 0.85
	ctx.Enemies.Attack(player, weapon, dir)
end

function MineService.CleanupPlayer(player: Player)
	lastDig[player] = nil
	lastAttack[player] = nil
end

function MineService.Init(c: any)
	ctx = c
	local mine = ctx.World.mine
	ctx.World.rampPrompt.Triggered:Connect(function(player)
		MineService.Launch(player)
	end)
	mine.surfacePrompt.Triggered:Connect(MineService.GoDown)
	for _, level in mine.levels do
		level.prompt.Triggered:Connect(goUp)
	end
	mine.forgePrompt.Triggered:Connect(function(player)
		ctx.Remotes.OpenForge:FireClient(player)
	end)
	task.spawn(regenLoop)
	task.spawn(depthLoop)
end

return MineService
