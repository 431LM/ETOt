--!strict
-- PlayerService: Lebenswerte (Gesundheit, Ausdauer, Hunger, Durst, Mana), Stufen, Talente, Spawn, Tod.
--   Alle Werte rechnet der Server. Der Client bekommt sie 5× pro Sekunde zur Anzeige.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Items = require(ReplicatedStorage.Shared.Items)

local PlayerService = {}

export type State = {
	stamina: number,
	mana: number,
	sprint: boolean,
	blocking: boolean,
	blockSince: number,
	lastSpend: number,
	invulnUntil: number,
	protectedUntil: number,
	staggerUntil: number,
	combatUntil: number,
	poisonUntil: number,
	poisonDps: number,
	dead: boolean,
	firstSpawn: boolean,
	diedAt: number,
	riding: any?,
}

local ctx: any
local S = Config.Stats
local states: { [Player]: State } = {}

local function talent(player: Player, id: string): number
	local data = ctx.Data.Get(player)
	return if data then data.talents[id] or 0 else 0
end

function PlayerService.MaxHealth(player: Player): number
	local data = ctx.Data.Get(player)
	return S.health + talent(player, "vitality") * S.healthPerVitality + ((if data then data.level else 1) - 1) * 2
end

function PlayerService.MaxStamina(player: Player): number
	return S.stamina + talent(player, "endurance") * S.staminaPerEndurance
end

function PlayerService.MaxMana(player: Player): number
	local data = ctx.Data.Get(player)
	return S.mana + talent(player, "arcane") * S.manaPerArcane + ((if data then data.level else 1) - 1)
end

function PlayerService.State(player: Player): State?
	return states[player]
end

function PlayerService.Humanoid(player: Player): (Humanoid?, BasePart?)
	local character = player.Character
	if not character then
		return nil, nil
	end
	local hum = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if hum and hum.Health > 0 then
		return hum, root
	end
	return nil, root
end

-- Ausdauer verbrauchen (false = zu erschöpft)
function PlayerService.Spend(player: Player, amount: number): boolean
	local st = states[player]
	if not st or st.dead or st.stamina < amount * 0.6 then
		return false
	end
	st.stamina = math.max(0, st.stamina - amount)
	st.lastSpend = os.clock()
	return true
end

function PlayerService.SpendMana(player: Player, amount: number): boolean
	local st = states[player]
	if not st or st.mana < amount then
		return false
	end
	st.mana -= amount
	return true
end

-- Essen/Trinken: false, wenn es nichts bringen würde
function PlayerService.Consume(player: Player, food: Items.FoodStats): boolean
	local data = ctx.Data.Get(player)
	local st = states[player]
	local hum = PlayerService.Humanoid(player)
	if not data or not st or not hum then
		return false
	end
	local v = data.vitals
	local useful = (food.hunger and v.hunger < 99) or (food.thirst and v.thirst < 99) or (food.health and food.health > 0 and hum.Health < hum.MaxHealth - 1) or (food.mana and st.mana < PlayerService.MaxMana(player) - 1)
	if not useful then
		return false
	end
	v.hunger = math.clamp(v.hunger + (food.hunger or 0), 0, 100)
	v.thirst = math.clamp(v.thirst + (food.thirst or 0), 0, 100)
	if food.health then
		hum.Health = math.clamp(hum.Health + food.health, 1, hum.MaxHealth)
	end
	if food.mana then
		st.mana = math.clamp(st.mana + food.mana, 0, PlayerService.MaxMana(player))
	end
	return true
end

function PlayerService.Drink(player: Player): boolean
	local data = ctx.Data.Get(player)
	local hum, root = PlayerService.Humanoid(player)
	if not data or not hum or not root then
		return false
	end
	if not ctx.World.InWater(root.Position) then
		return false
	end
	-- leere Flaschen füllen, sonst direkt trinken
	if ctx.Inventory.Count(player, "flask_empty") > 0 and ctx.Inventory.Remove(player, "flask_empty", 1) then
		ctx.Inventory.Give(player, "flask_water", 1)
		ctx.Notify(player, "Flasche gefüllt.", Color3.fromRGB(120, 190, 255))
	end
	data.vitals.thirst = math.min(100, data.vitals.thirst + 30)
	ctx.Quest.Track(player, "drink", "any", 1)
	ctx.FX(player, { kind = "consume", id = "flask_water" })
	return true
end

----------------------------------------------------------------------
-- Stufen und Talente
----------------------------------------------------------------------
function PlayerService.AddXp(player: Player, amount: number)
	local data = ctx.Data.Get(player)
	if not data or amount <= 0 or data.level >= Config.MaxLevel then
		return
	end
	data.xp += math.floor(amount)
	while data.level < Config.MaxLevel and data.xp >= Config.XpForLevel(data.level) do
		data.xp -= Config.XpForLevel(data.level)
		data.level += 1
		data.talentPoints += Config.TalentPointsPerLevel
		local hum = PlayerService.Humanoid(player)
		if hum then
			hum.MaxHealth = PlayerService.MaxHealth(player)
			hum.Health = hum.MaxHealth
		end
		ctx.FX(player, { kind = "levelup", level = data.level })
		ctx.Notify(player, "Stufe " .. data.level .. " erreicht! Du hast einen Talentpunkt (Charakter-Menü).", Color3.fromRGB(255, 210, 110))
		ctx.Quest.Track(player, "level", "any", 1)
	end
	ctx.MarkDirty(player)
end

function PlayerService.SpendTalent(player: Player, id: string): (boolean, string?)
	local data = ctx.Data.Get(player)
	local def = Config.TalentById[id]
	if not data or not def then
		return false, nil
	end
	local rank = data.talents[id] or 0
	if data.talentPoints < 1 then
		return false, "Keine Talentpunkte. Steige eine Stufe auf."
	elseif rank >= def.maxRank then
		return false, "Schon auf dem höchsten Rang."
	elseif data.level < def.minLevel then
		return false, "Ab Stufe " .. def.minLevel .. " verfügbar."
	end
	data.talentPoints -= 1
	data.talents[id] = rank + 1
	local hum = PlayerService.Humanoid(player)
	if hum then
		hum.MaxHealth = PlayerService.MaxHealth(player)
	end
	ctx.Guard.Log(player, "talent", id .. "=" .. (rank + 1))
	ctx.MarkDirty(player)
	return true, def.name .. " Rang " .. (rank + 1)
end

----------------------------------------------------------------------
-- Rüstung (sichtbar am Körper)
----------------------------------------------------------------------
function PlayerService.ApplyArmor(player: Player)
	local data = ctx.Data.Get(player)
	local character = player.Character
	if not data or not character then
		return
	end
	local old = character:FindFirstChild("ArmorVisual")
	if old then
		old:Destroy()
	end
	local def = data.armor and Items.ById[data.armor]
	local torso = (character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")) :: BasePart?
	if not def or not torso then
		return
	end
	local folder = Instance.new("Model")
	folder.Name = "ArmorVisual"
	local function plate(size: Vector3, offset: CFrame)
		local p = Instance.new("Part")
		p.Size = size
		p.Color = def.color
		p.Material = if def.id == "iron_armor" then Enum.Material.Metal else Enum.Material.Fabric
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Massless = true
		p.CFrame = torso.CFrame * offset
		local w = Instance.new("WeldConstraint")
		w.Part0 = torso
		w.Part1 = p
		w.Parent = p
		p.Parent = folder
	end
	plate(Vector3.new(torso.Size.X + 0.25, torso.Size.Y * 0.9, torso.Size.Z + 0.25), CFrame.new(0, 0.05, 0))
	for _, s in { -1, 1 } do
		plate(Vector3.new(1.0, 0.45, 1.3), CFrame.new(s * (torso.Size.X / 2 + 0.25), torso.Size.Y / 2 - 0.1, 0))
	end
	folder.Parent = character
end

----------------------------------------------------------------------
-- Spawn und Tod
----------------------------------------------------------------------
local function spawnCFrame(player: Player): CFrame
	local bed = ctx.Build.BedSpawn(player)
	return bed or ctx.World.CampSpawn()
end

local function onCharacter(player: Player, character: Model)
	local st = states[player]
	local data = ctx.Data.Get(player)
	if not st or not data then
		return
	end
	local hum = character:WaitForChild("Humanoid", 10) :: Humanoid?
	local root = character:WaitForChild("HumanoidRootPart", 10) :: BasePart?
	if not hum or not root then
		return
	end
	st.dead = false
	st.stamina = PlayerService.MaxStamina(player)
	st.sprint = false
	st.blocking = false
	st.riding = nil
	hum.MaxHealth = PlayerService.MaxHealth(player)
	hum.Health = if st.firstSpawn then math.clamp(data.vitals.hp, 1, hum.MaxHealth) else hum.MaxHealth * 0.7
	hum.WalkSpeed = S.walkSpeed
	hum.BreakJointsOnDeath = false
	st.firstSpawn = false
	st.protectedUntil = os.clock() + S.spawnProtection
	task.defer(function()
		if character.Parent then
			character:PivotTo(spawnCFrame(player))
		end
	end)
	PlayerService.ApplyArmor(player)
	ctx.Inventory.RefreshHeld(player)
	hum.Died:Connect(function()
		if st.dead then
			return
		end
		st.dead = true
		st.diedAt = os.clock()
		data.stats.deaths = (data.stats.deaths or 0) + 1
		local at = root.CFrame
		ctx.Combat.OnPlayerDied(player, at)
		ctx.FX(player, { kind = "death", respawnIn = 4 })
		ctx.MarkDirty(player)
		-- automatisch wieder aufstehen, falls der Spieler nichts drückt
		task.delay(30, function()
			if player.Parent and st.dead and player.Character == character then
				player:LoadCharacter()
			end
		end)
	end)
	ctx.MarkDirty(player)
end

function PlayerService.Respawn(player: Player)
	local st = states[player]
	if st and st.dead and os.clock() - st.diedAt >= 4 then
		player:LoadCharacter()
	end
end

function PlayerService.Sprint(player: Player, on: boolean)
	local st = states[player]
	if st then
		st.sprint = on and st.stamina > 5
	end
end

function PlayerService.Block(player: Player, on: boolean)
	local st = states[player]
	if not st or st.dead then
		return
	end
	if on and not st.blocking then
		st.blockSince = os.clock()
	end
	st.blocking = on
end

function PlayerService.Dodge(player: Player): boolean
	local st = states[player]
	if not st or st.dead or st.staggerUntil > os.clock() then
		return false
	end
	if not PlayerService.Spend(player, S.dodgeCost) then
		return false
	end
	st.invulnUntil = os.clock() + S.dodgeIFrames
	st.blocking = false
	return true
end

-- Spawnschutz endet, sobald man selbst angreift
function PlayerService.EndProtection(player: Player)
	local st = states[player]
	if st then
		st.protectedUntil = 0
	end
end

function PlayerService.Tag(player: Player)
	local st = states[player]
	if st then
		st.combatUntil = os.clock() + Config.Combat.combatTagSeconds
	end
end

----------------------------------------------------------------------
-- Takt: Hunger, Durst, Regeneration, Ausdauer, Gift
----------------------------------------------------------------------
local function tick(dt: number)
	local now = os.clock()
	for player, st in states do
		local data = ctx.Data.Get(player)
		local hum, root = PlayerService.Humanoid(player)
		if not data or not hum or st.dead then
			continue
		end
		local v = data.vitals
		local moving = hum.MoveDirection.Magnitude > 0.1
		local sprinting = st.sprint and moving and not st.blocking and st.riding == nil
		local mult = if sprinting then 1.6 else 1
		local safe = root ~= nil and ctx.World.InSafe(root.Position)
		if safe then
			mult *= 0.5 -- im Lager vergeht der Hunger langsamer
		end
		v.hunger = math.max(0, v.hunger - S.hungerDecay * dt * mult)
		v.thirst = math.max(0, v.thirst - S.thirstDecay * dt * mult)
		if v.hunger <= 0 or v.thirst <= 0 then
			hum.Health -= S.starveDamage * dt
		elseif v.hunger > S.regenThreshold and v.thirst > S.regenThreshold and now > st.combatUntil and hum.Health < hum.MaxHealth then
			hum.Health = math.min(hum.MaxHealth, hum.Health + S.healthRegen * dt * (if safe then 3 else 1))
		end
		if st.poisonUntil > now then
			hum.Health -= st.poisonDps * dt
		end
		local maxSt = PlayerService.MaxStamina(player)
		if sprinting then
			st.stamina = math.max(0, st.stamina - S.sprintCost * dt)
			st.lastSpend = now
			if st.stamina <= 0 then
				st.sprint = false
			end
		elseif st.blocking then
			st.stamina = math.max(0, st.stamina - Config.Combat.blockDrain * dt)
			st.lastSpend = now
			if st.stamina <= 0 then
				st.blocking = false
			end
		elseif now - st.lastSpend > S.staminaRegenDelay then
			st.stamina = math.min(maxSt, st.stamina + S.staminaRegen * dt)
		end
		st.mana = math.min(PlayerService.MaxMana(player), st.mana + S.manaRegen * dt)
		local speed = if sprinting then S.sprintSpeed else S.walkSpeed
		if st.blocking then
			speed *= 0.55
		end
		if st.staggerUntil > now then
			speed = 5
		end
		if hum.WalkSpeed ~= speed then
			hum.WalkSpeed = speed
		end
		v.hp = hum.Health
	end
end

local function pushVitals()
	local now = os.clock()
	for player, st in states do
		local data = ctx.Data.Get(player)
		local hum, root = PlayerService.Humanoid(player)
		if not data then
			continue
		end
		ctx.Remotes.Vitals:FireClient(player, {
			hp = if hum then hum.Health else 0,
			maxHp = if hum then hum.MaxHealth else PlayerService.MaxHealth(player),
			st = st.stamina,
			maxSt = PlayerService.MaxStamina(player),
			hu = data.vitals.hunger,
			th = data.vitals.thirst,
			mn = st.mana,
			maxMn = PlayerService.MaxMana(player),
			prot = math.max(0, st.protectedUntil - now),
			safe = root ~= nil and ctx.World.InSafe(root.Position),
			block = st.blocking,
			poison = st.poisonUntil > now,
			combat = st.combatUntil > now,
			water = root ~= nil and ctx.World.InWater(root.Position),
		})
	end
end

function PlayerService.Join(player: Player)
	local data = ctx.Data.Get(player)
	states[player] = {
		stamina = S.stamina,
		mana = if data then data.vitals.mana else S.mana,
		sprint = false,
		blocking = false,
		blockSince = 0,
		lastSpend = 0,
		invulnUntil = 0,
		protectedUntil = 0,
		staggerUntil = 0,
		combatUntil = 0,
		poisonUntil = 0,
		poisonDps = 0,
		dead = false,
		firstSpawn = true,
		diedAt = 0,
		riding = nil,
	}
	player.CharacterAdded:Connect(function(character)
		onCharacter(player, character)
	end)
	player:LoadCharacter()
end

function PlayerService.Leave(player: Player)
	local st = states[player]
	local data = ctx.Data.Get(player)
	if st and data then
		data.vitals.mana = st.mana
	end
	states[player] = nil
end

function PlayerService.Init(c: any)
	ctx = c
	Players.CharacterAutoLoads = false
	task.spawn(function()
		local acc = 0
		while true do
			local dt = task.wait(0.2)
			tick(dt)
			acc += dt
			if acc >= 0.2 then
				acc = 0
				pushVitals()
			end
		end
	end)
end

return PlayerService
