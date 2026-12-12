-- CombatService: Waffen ausrüsten/kaufen, Kombo-Angriffe, kritische Treffer, Spezialfähigkeiten, Ausweichen.
-- Alles wird auf dem Server geprüft (Abklingzeiten, Besitz, Schaden). Der Client schickt nur "ich will".
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Weapons = require(ReplicatedStorage.Shared.Weapons)
local Models = require(ReplicatedStorage.Shared.Models)

local CombatService = {}

local ctx: any
local nextAttack: { [Player]: number } = {}
local lastAttack: { [Player]: number } = {}
local comboIndex: { [Player]: number } = {}
local abilityReady: { [Player]: number } = {}
local dodgeReady: { [Player]: number } = {}
local invulnUntil: { [Player]: number } = {}

local DODGE_COOLDOWN = 1.2
local DODGE_IFRAMES = 0.45
local FLAT = Vector3.new(1, 0, 1)

local function getRoot(player: Player): (BasePart?, Humanoid?)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid or humanoid.Health <= 0 then
		return nil, nil
	end
	return root, humanoid
end

local function lookDir(root: BasePart): Vector3
	local look = root.CFrame.LookVector * FLAT
	return if look.Magnitude > 0.01 then look.Unit else Vector3.new(0, 0, -1)
end

local function currentWeapon(player: Player): Weapons.WeaponDef?
	local data = ctx.Data.Get(player)
	if not data then
		return nil
	end
	return Weapons.ById[data.equippedWeapon] or Weapons.ById[Weapons.Default]
end

local function baseDamage(player: Player): number
	local data = ctx.Data.Get(player)
	return Config.SwordDamage(if data then data.upgrades.sword or 0 else 0)
end

function CombatService.IsInvulnerable(player: Player): boolean
	return (invulnUntil[player] or 0) > os.clock()
end

local function flashTrail(tool: Tool)
	local handle = tool:FindFirstChild("Handle")
	local trail = handle and handle:FindFirstChild("SwingTrail") :: Trail?
	if trail then
		trail.Enabled = true
		task.delay(0.25, function()
			trail.Enabled = false
		end)
	end
	local swing = handle and handle:FindFirstChild("Swing") :: Sound?
	if swing then
		swing:Play()
	end
end

local function playAnim(tool: Tool, name: string)
	local anim = Instance.new("StringValue")
	anim.Name = "toolanim"
	anim.Value = name
	anim.Parent = tool
end

----------------------------------------------------------------------
-- Normaler Angriff mit Kombo
----------------------------------------------------------------------
function CombatService.Attack(player: Player, tool: Tool?)
	local def = currentWeapon(player)
	local root = getRoot(player)
	if not def or not root then
		return
	end
	local now = os.clock()
	if (nextAttack[player] or 0) > now then
		return
	end
	nextAttack[player] = now + def.cooldown - 0.02

	-- Kombo: wer im Rhythmus bleibt, landet den Finisher
	local index = comboIndex[player] or 0
	if now - (lastAttack[player] or 0) > def.cooldown + 0.75 then
		index = 0
	end
	index += 1
	local finisher = index >= def.combo
	comboIndex[player] = if finisher then 0 else index
	lastAttack[player] = now

	if tool then
		playAnim(tool, if finisher then "Lunge" else def.anim)
		flashTrail(tool)
	end

	local dir = lookDir(root)
	local damage = baseDamage(player) * def.mult * (if finisher then def.finisherMult else 1)
	local shape = if finisher and def.finisherRadius
		then { kind = "circle", origin = root.Position, range = def.finisherRadius }
		else { kind = "cone", origin = root.Position, dir = dir, range = def.range, arc = def.arc }
	local opts = {
		damage = damage,
		critChance = def.critChance,
		critMult = def.critMult,
		knockback = def.knockback * (if finisher then 1.6 else 1),
		stun = def.stun,
		slow = def.slow,
		execute = def.execute,
	}
	ctx.Enemies.HitEnemies(player, shape, opts)
	if def.hits > 1 then
		task.delay(0.1, function()
			local r = getRoot(player)
			if r then
				ctx.Enemies.HitEnemies(player, { kind = "cone", origin = r.Position, dir = lookDir(r), range = def.range, arc = def.arc }, opts)
			end
		end)
	end
	if finisher then
		ctx.FX(root.Position, { kind = "finisher", at = root.Position + dir * 3, radius = def.finisherRadius or def.range * 0.7, color = def.color })
	end
	ctx.Remotes.Combo:FireClient(player, comboIndex[player], def.combo, finisher)
end

----------------------------------------------------------------------
-- Spezialfähigkeit der ausgerüsteten Waffe
----------------------------------------------------------------------
function CombatService.Ability(player: Player)
	local def = currentWeapon(player)
	local root, humanoid = getRoot(player)
	if not def or not root or not humanoid then
		return
	end
	local now = os.clock()
	if (abilityReady[player] or 0) > now + 0.05 then
		return
	end
	local special = def.special
	abilityReady[player] = now + special.cooldown
	ctx.Remotes.AbilityState:FireClient(player, special.cooldown)

	local character = player.Character
	local tool = character and character:FindFirstChildOfClass("Tool")
	if tool then
		playAnim(tool, "Lunge")
		flashTrail(tool)
	end

	local dmg = baseDamage(player) * def.mult * special.mult
	local dir = lookDir(root)
	local base = { damage = dmg, critChance = def.critChance, critMult = def.critMult, knockback = def.knockback * 1.5 }
	local kind = special.kind
	if kind == "spin" or kind == "aurora" then
		ctx.Enemies.HitEnemies(player, { kind = "circle", origin = root.Position, range = special.radius }, base)
		ctx.FX(root.Position, { kind = kind, at = root.Position, radius = special.radius, color = def.color })
	elseif kind == "nova" then
		ctx.Enemies.HitEnemies(player, { kind = "circle", origin = root.Position, range = special.radius }, {
			damage = dmg, critChance = def.critChance, critMult = def.critMult, knockback = 0, stun = 2.5, slow = 5,
		})
		ctx.FX(root.Position, { kind = "nova", at = root.Position, radius = special.radius, color = def.color })
	elseif kind == "quake" then
		ctx.Enemies.HitEnemies(player, { kind = "circle", origin = root.Position, range = special.radius }, {
			damage = dmg, critChance = def.critChance, critMult = def.critMult, knockback = 9, stun = 1.5,
		})
		ctx.FX(root.Position, { kind = "quake", at = root.Position, radius = special.radius, color = def.color })
	elseif kind == "storm" then
		for i = 0, 5 do
			task.delay(i * 0.13, function()
				local r = getRoot(player)
				if r then
					ctx.Enemies.HitEnemies(player, { kind = "cone", origin = r.Position, dir = lookDir(r), range = special.radius, arc = 0 }, base)
					ctx.FX(r.Position, { kind = "slash", at = r.Position + lookDir(r) * 4, color = def.color })
				end
			end)
		end
	elseif kind == "chain" then
		ctx.Enemies.HitEnemies(player, { kind = "line", origin = root.Position, dir = dir, range = special.radius, width = 4 }, base)
		ctx.FX(root.Position, { kind = "line", from = root.Position, to = root.Position + dir * special.radius, color = def.color })
	elseif kind == "dash" then
		local target = ctx.Enemies.NearestInFront(root.Position, dir, special.radius)
		local from = root.Position
		local to = if target then target - ((target - from) * FLAT).Unit * 4 else from + dir * 14
		to = Vector3.new(to.X, from.Y, to.Z)
		invulnUntil[player] = now + 0.7
		character:PivotTo(CFrame.lookAt(to, Vector3.new((target or to + dir).X, to.Y, (target or to + dir).Z)))
		ctx.Enemies.HitEnemies(player, { kind = "circle", origin = to, range = 8 }, base)
		ctx.FX(from, { kind = "dash", from = from, to = to, color = def.color })
	end
end

----------------------------------------------------------------------
-- Ausweichen: der Client macht den Sprung sofort, der Server gibt die Unverwundbarkeit
----------------------------------------------------------------------
function CombatService.Dodge(player: Player)
	local root = getRoot(player)
	if not root then
		return
	end
	local now = os.clock()
	if (dodgeReady[player] or 0) > now + 0.1 then
		return
	end
	dodgeReady[player] = now + DODGE_COOLDOWN
	invulnUntil[player] = now + DODGE_IFRAMES
end

----------------------------------------------------------------------
-- Waffen geben, ausrüsten, kaufen
----------------------------------------------------------------------
function CombatService.GiveWeapon(player: Player)
	local data = ctx.Data.Get(player)
	local backpack = player:FindFirstChildOfClass("Backpack")
	local character = player.Character
	if not data or not backpack then
		return
	end
	if not data.weapons[data.equippedWeapon] then
		data.equippedWeapon = Weapons.Default
	end
	local wasEquipped = false
	for _, container in { backpack, character } do
		if container then
			for _, item in container:GetChildren() do
				if item:IsA("Tool") and item:GetAttribute("WeaponId") then
					if item.Parent == character then
						wasEquipped = true
					end
					item:Destroy()
				end
			end
		end
	end
	local tool = Models.Weapon(data.equippedWeapon, data.equippedWeaponSkin)
	tool.Activated:Connect(function()
		CombatService.Attack(player, tool)
	end)
	tool.Parent = backpack
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if wasEquipped and humanoid then
		humanoid:EquipTool(tool)
	end
end

function CombatService.Equip(player: Player, weaponId: any): (boolean, string)
	local data = ctx.Data.Get(player)
	if not data or type(weaponId) ~= "string" or not Weapons.ById[weaponId] then
		return false, "Ungültig"
	end
	if not data.weapons[weaponId] then
		return false, "Diese Waffe besitzt du noch nicht."
	end
	data.equippedWeapon = weaponId
	abilityReady[player] = os.clock() + 1
	comboIndex[player] = 0
	CombatService.GiveWeapon(player)
	ctx.MarkDirty(player)
	return true, Weapons.ById[weaponId].name .. " ausgerüstet!"
end

function CombatService.Buy(player: Player, weaponId: any): (boolean, string)
	local data = ctx.Data.Get(player)
	local def = type(weaponId) == "string" and Weapons.ById[weaponId] or nil
	if not data or not def then
		return false, "Ungültig"
	end
	if data.weapons[def.id] then
		return CombatService.Equip(player, def.id)
	end
	if def.source ~= "shop" then
		return false, if def.source == "drop" then "Nur als seltene Boss-Beute erhältlich." else "Nur im Starterpaket erhältlich."
	end
	if data.maxPlanet < def.requiresPlanet then
		return false, "Erst " .. Config.Planets[def.requiresPlanet].name .. " erreichen!"
	end
	if data.coins < def.price then
		return false, "Nicht genug Münzen!"
	end
	data.coins -= def.price
	data.weapons[def.id] = true
	ctx.UpdateLeaderstats(player)
	ctx.Progress.Track(player, "weapon", def.id, 1)
	ctx.Remotes.Reward:FireClient(player, { kind = "weapon", id = def.id })
	ctx.Sound(player, "upgrade")
	return CombatService.Equip(player, def.id)
end

function CombatService.Cleanup(player: Player)
	nextAttack[player] = nil
	lastAttack[player] = nil
	comboIndex[player] = nil
	abilityReady[player] = nil
	dodgeReady[player] = nil
	invulnUntil[player] = nil
end

function CombatService.Init(c: any)
	ctx = c
end

return CombatService
