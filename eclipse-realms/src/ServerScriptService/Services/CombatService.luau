--!strict
-- CombatService: Echtzeit-Kampf. Der Server entscheidet über Treffer, Schaden, Abklingzeiten und gültige Aktionen.
--   Nahkampf: Kegel vor der Spielfigur (Reichweite der Waffe). Leicht/Schwer (schwer = mehr Schaden, mehr Ausdauer).
--   Fernkampf: Bogen (Pfeile) und Glutstab (Mana) – Strahl vom Kopf in Zielrichtung.
--   Verteidigung: Blocken (Schaden -75 %, kostet Ausdauer), Parieren (Block genau im Moment des Treffers:
--   kein Schaden, Angreifer taumelt), Ausweichen (kurze Unverwundbarkeit).
--   PvP überall außer im Lager. Spawnschutz 20 s (endet beim eigenen Angriff).
--   Niederlage: Inventar fällt in einen Beutel (5 Minuten, jeder kann ihn öffnen). Keine Blut-Effekte.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Items = require(ReplicatedStorage.Shared.Items)
local Models = require(ReplicatedStorage.Shared.Models)

local CombatService = {}

local ctx: any
local C = Config.Combat
local FLAT = Vector3.new(1, 0, 1)

export type Source = { player: Player?, creature: any?, name: string, kind: string?, element: string?, from: Vector3? }

local function flat(v: Vector3): Vector3
	local f = v * FLAT
	return if f.Magnitude > 0.01 then f.Unit else Vector3.zAxis
end

----------------------------------------------------------------------
-- Schwung-Animation (serverseitig am Schulter-Gelenk, damit alle sie sehen)
----------------------------------------------------------------------
local swinging: { [Model]: boolean } = {}
local function swingArm(character: Model, heavy: boolean, style: string)
	if swinging[character] then
		return
	end
	local upper = character:FindFirstChild("RightUpperArm")
	local motor = (if upper then upper:FindFirstChild("RightShoulder") else nil) :: Motor6D?
	if not motor then
		local torso = character:FindFirstChild("Torso")
		motor = (if torso then torso:FindFirstChild("Right Shoulder") else nil) :: Motor6D?
	end
	if not motor then
		return
	end
	swinging[character] = true
	local base = motor.C0
	task.spawn(function()
		local raise = if style == "spear" or style == "dagger" then CFrame.Angles(math.rad(80), 0, 0) else CFrame.Angles(math.rad(130), 0, math.rad(-20))
		local strike = if style == "spear" or style == "dagger" then CFrame.Angles(math.rad(95), 0, 0) * CFrame.new(0, 0, -0.6) else CFrame.Angles(math.rad(20), 0, math.rad(25))
		local steps = if heavy then 6 else 3
		for i = 1, steps do
			if not motor.Parent then
				break
			end
			motor.C0 = base * CFrame.identity:Lerp(raise, i / steps)
			task.wait(0.03)
		end
		for i = 1, 3 do
			if not motor.Parent then
				break
			end
			motor.C0 = base * raise:Lerp(strike, i / 3)
			task.wait(0.025)
		end
		task.wait(0.08)
		if not motor.Parent then
			swinging[character] = nil
			return
		end
		for i = 1, 4 do
			if not motor.Parent then
				break
			end
			motor.C0 = base * strike:Lerp(CFrame.identity, i / 4)
			task.wait(0.03)
		end
		if motor.Parent then
			motor.C0 = base
		end
		swinging[character] = nil
	end)
end

----------------------------------------------------------------------
-- Schaden an Spielern
----------------------------------------------------------------------
function CombatService.DamagePlayer(target: Player, amount: number, src: Source): number
	local st = ctx.Player.State(target)
	local hum, root = ctx.Player.Humanoid(target)
	if not st or not hum or not root or st.dead or amount <= 0 then
		return 0
	end
	local now = os.clock()
	if st.protectedUntil > now then
		if src.player then
			ctx.Notify(src.player, target.DisplayName .. " steht unter Spawnschutz.", Color3.fromRGB(200, 200, 255))
		end
		return 0
	end
	if src.player then
		local _, aroot = ctx.Player.Humanoid(src.player)
		if ctx.World.InSafe(root.Position) or (aroot and ctx.World.InSafe(aroot.Position)) then
			return 0
		end
	end
	if st.invulnUntil > now then
		ctx.FXAll(root.Position, { kind = "dodged", at = root.Position + Vector3.new(0, 2, 0) })
		return 0
	end
	local fromPos = src.from or root.Position
	local facing = flat(root.CFrame.LookVector)
	local toAttacker = flat(fromPos - root.Position)
	if st.blocking and facing:Dot(toAttacker) > C.blockAngleDot then
		if now - st.blockSince <= C.parryWindow then
			-- Parade!
			ctx.FXAll(root.Position, { kind = "parry", at = root.Position + facing * 2 + Vector3.new(0, 2, 0) })
			if src.player then
				local ast = ctx.Player.State(src.player)
				if ast then
					ast.staggerUntil = now + C.parryStagger
				end
				ctx.FX(src.player, { kind = "staggered", t = C.parryStagger })
			elseif src.creature then
				ctx.Creatures.Stagger(src.creature, C.parryStagger + 0.4)
			end
			ctx.FX(target, { kind = "parried" })
			return 0
		end
		local held = ctx.Inventory.HeldItem(target)
		local reduction = if held and held.weapon then C.blockReduction else 0.5
		st.stamina = math.max(0, st.stamina - amount * C.blockStaminaPerDamage)
		amount *= 1 - reduction
		st.lastSpend = now
		if st.stamina <= 0 then
			st.blocking = false
			st.staggerUntil = now + 0.8
			ctx.FX(target, { kind = "guardBreak" })
		end
		ctx.FXAll(root.Position, { kind = "blocked", at = root.Position + facing * 2 + Vector3.new(0, 2, 0) })
	end
	local data = ctx.Data.Get(target)
	local armorDef = data and data.armor and Items.ById[data.armor]
	if armorDef and armorDef.armor then
		amount *= 1 - armorDef.armor
	end
	if src.player then
		amount *= C.pvpDamageMult
		ctx.Player.Tag(src.player)
	end
	ctx.Player.Tag(target)
	amount = math.max(1, math.floor(amount + 0.5))
	hum.Health -= amount
	ctx.FX(target, { kind = "hurt", amount = amount, from = fromPos, by = src.name })
	ctx.FXAll(root.Position, { kind = "hit", at = root.Position + Vector3.new(0, 2.5, 0), amount = amount, element = src.element }, target)
	if hum.Health <= 0 and src.player then
		local adata = ctx.Data.Get(src.player)
		if adata then
			adata.stats.pvpKills = (adata.stats.pvpKills or 0) + 1
		end
		ctx.Player.AddXp(src.player, 40)
		ctx.Notify(src.player, "Du hast " .. target.DisplayName .. " besiegt.", Color3.fromRGB(255, 200, 120))
		ctx.Guard.Log(src.player, "pvp", "besiegt " .. target.UserId)
	end
	return amount
end

function CombatService.Poison(target: Player, dps: number, seconds: number)
	local st = ctx.Player.State(target)
	if st then
		st.poisonUntil = math.max(st.poisonUntil, os.clock() + seconds)
		st.poisonDps = dps
	end
end

----------------------------------------------------------------------
-- Angriff
----------------------------------------------------------------------
local function talentMult(player: Player, id: string, per: number): number
	local data = ctx.Data.Get(player)
	return 1 + per * (if data then data.talents[id] or 0 else 0)
end

local function playersInCone(attacker: Player, origin: Vector3, look: Vector3, range: number): { { player: Player, d: number } }
	local out = {}
	for _, p in Players:GetPlayers() do
		if p ~= attacker then
			local hum, root = ctx.Player.Humanoid(p)
			if hum and root then
				local to = root.Position - origin
				local d = (to * FLAT).Magnitude
				if d <= range + 2 and math.abs(to.Y) < 7 and (d < 2.5 or flat(to):Dot(look) >= C.coneDot) then
					table.insert(out, { player = p, d = d })
				end
			end
		end
	end
	return out
end

local function rangedAttack(player: Player, root: BasePart, aim: Vector3, weapon: Items.WeaponStats, dmg: number)
	local origin = root.Position + Vector3.new(0, 1.5, 0)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local exclude: { Instance } = {}
	for _, name in { "Drops", "Effects" } do
		local f = workspace:FindFirstChild(name)
		if f then
			table.insert(exclude, f)
		end
	end
	if player.Character then
		table.insert(exclude, player.Character)
	end
	params.FilterDescendantsInstances = exclude
	local result = workspace:Raycast(origin, aim * weapon.range, params)
	local hitPos = if result then result.Position else origin + aim * weapon.range
	ctx.FXAll(origin, { kind = "projectile", from = origin, to = hitPos, style = weapon.style, element = weapon.element }, nil, 260)
	if not result then
		return
	end
	local inst: Instance? = result.Instance
	while inst and inst ~= workspace do
		if inst:IsA("Model") then
			local uid = inst:GetAttribute("CreatureUid")
			if uid then
				ctx.Creatures.DamageByUid(uid, dmg, { player = player, name = player.DisplayName, element = weapon.element, from = origin })
				return
			end
			local hitPlayer = Players:GetPlayerFromCharacter(inst)
			if hitPlayer then
				CombatService.DamagePlayer(hitPlayer, dmg, { player = player, name = player.DisplayName, element = weapon.element, from = origin })
				return
			end
			if inst:GetAttribute("PieceKey") then
				ctx.Build.DamagePiece(inst, dmg * C.structureMult, player)
				return
			end
		end
		inst = inst.Parent
	end
end

function CombatService.Attack(player: Player, kind: any, aimAny: any)
	local st = ctx.Player.State(player)
	local hum, root = ctx.Player.Humanoid(player)
	if not st or not hum or not root or st.dead then
		return
	end
	local now = os.clock()
	if st.staggerUntil > now then
		return
	end
	if st.riding then
		ctx.Creatures.MountAttack(player)
		return
	end
	local heavy = kind == "heavy"
	local held = ctx.Inventory.HeldItem(player)
	local weapon: Items.WeaponStats = if held and held.weapon then held.weapon else Items.Fist
	local cooldown = weapon.cooldown * (if heavy then C.heavyCooldownMult else 1)
	if not ctx.Guard.Rate(player, "attack", cooldown * 0.9) then
		return
	end
	local stamina = weapon.stamina * (if heavy then 2 else 1)
	if not ctx.Player.Spend(player, stamina) then
		ctx.FX(player, { kind = "tired" })
		return
	end
	ctx.Player.EndProtection(player)
	st.blocking = false
	local mult = if heavy then C.heavyMult else 1
	local look = flat(root.CFrame.LookVector)
	if weapon.ranged then
		local aim = ctx.Guard.Unit(aimAny) or root.CFrame.LookVector
		if weapon.mana then
			if not ctx.Player.SpendMana(player, weapon.mana * (if heavy then 1.6 else 1)) then
				ctx.Notify(player, "Nicht genug Mana.", Color3.fromRGB(150, 140, 255))
				return
			end
		elseif weapon.ammo then
			if not ctx.Inventory.Remove(player, weapon.ammo, 1) then
				ctx.Notify(player, "Keine Pfeile mehr. Stelle Steinpfeile her.", Color3.fromRGB(255, 190, 120))
				return
			end
		end
		local dmg = weapon.damage * mult * (if weapon.mana then talentMult(player, "arcane", 0.08) else 1)
		rangedAttack(player, root, aim, weapon, dmg)
		return
	end
	swingArm(player.Character :: Model, heavy, weapon.style)
	ctx.FXAll(root.Position, { kind = "swing", owner = player.UserId, style = weapon.style, heavy = heavy, at = root.Position, look = look }, nil, 120)
	local dmg = weapon.damage * mult * talentMult(player, "warrior", 0.06)
	local maxTargets = if heavy then (if weapon.style == "greatsword" or weapon.style == "axe" then 3 else 2) else 1
	-- Ziele sammeln: Spieler und Kreaturen im Kegel, nach Abstand sortiert
	local targets: { { kind: string, ref: any, d: number } } = {}
	for _, t in playersInCone(player, root.Position, look, weapon.range) do
		table.insert(targets, { kind = "player", ref = t.player, d = t.d })
	end
	for _, c in ctx.Creatures.InCone(root.Position, look, weapon.range, C.coneDot) do
		table.insert(targets, { kind = "creature", ref = c.creature, d = c.d })
	end
	table.sort(targets, function(a, b)
		return a.d < b.d
	end)
	local hits = 0
	for _, t in targets do
		if hits >= maxTargets then
			break
		end
		if t.kind == "player" then
			CombatService.DamagePlayer(t.ref, dmg, { player = player, name = player.DisplayName, from = root.Position })
		else
			ctx.Creatures.Damage(t.ref, dmg, { player = player, name = player.DisplayName, from = root.Position })
		end
		hits += 1
	end
	if hits > 0 then
		return
	end
	-- kein Gegner: Gebäude? Rohstoff?
	if ctx.Build.TryHit(player, root, look, held, dmg) then
		return
	end
	ctx.Resources.TryHit(player, root, look, held)
end

----------------------------------------------------------------------
-- Beutel nach einer Niederlage
----------------------------------------------------------------------
local bags: { [Model]: { items: { [string]: number }, owner: number, expires: number } } = {}

local function lootBag(player: Player, model: Model)
	local bag = bags[model]
	local _, root = ctx.Player.Humanoid(player)
	if not bag or not root or not model.PrimaryPart or (root.Position - model.PrimaryPart.Position).Magnitude > 12 then
		return
	end
	if not ctx.Guard.Rate(player, "loot", 0.4) then
		return
	end
	local taken = 0
	for id, n in bag.items do
		local got = ctx.Inventory.Add(player, id, n)
		taken += got
		bag.items[id] = n - got
		if bag.items[id] <= 0 then
			bag.items[id] = nil
		end
	end
	if taken > 0 then
		ctx.Guard.Log(player, "loot", "beutel von " .. bag.owner .. " (" .. taken .. " Stück)")
		ctx.Notify(player, taken .. " Gegenstände aus dem Beutel genommen.", Color3.fromRGB(230, 200, 140))
	end
	if next(bag.items) == nil then
		bags[model] = nil
		model:Destroy()
	elseif taken == 0 then
		ctx.Notify(player, "Kein Platz im Inventar.", Color3.fromRGB(255, 170, 120))
	end
end

-- Beutel mit Gegenständen in die Welt legen (Tod, zerstörte Truhe)
function CombatService.DropBag(pos: Vector3, items: { [string]: number }, label: string, ownerId: number)
	if next(items) == nil then
		return
	end
	local model = Models.Bag(CFrame.new(pos))
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Öffnen"
	prompt.ObjectText = label
	prompt.HoldDuration = 0.6
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = model.PrimaryPart
	prompt.Triggered:Connect(function(p)
		lootBag(p, model)
	end)
	model.Parent = workspace:FindFirstChild("Drops")
	bags[model] = { items = items, owner = ownerId, expires = os.clock() + C.deathBagSeconds }
end

function CombatService.OnPlayerDied(player: Player, at: CFrame)
	local st = ctx.Player.State(player)
	if st then
		st.poisonUntil = 0
		st.riding = nil
	end
	ctx.Creatures.Dismount(player)
	local items = ctx.Inventory.TakeAll(player)
	if next(items) == nil then
		return
	end
	local pos = at.Position - Vector3.new(0, 2.5, 0)
	CombatService.DropBag(pos, items, "Beutel von " .. player.DisplayName, player.UserId)
	ctx.Notify(player, "Dein Inventar liegt in einem Beutel dort, wo du gefallen bist (5 Minuten).", Color3.fromRGB(255, 180, 120))
	ctx.FX(player, { kind = "bagAt", at = pos })
end

function CombatService.Init(c: any)
	ctx = c
	task.spawn(function()
		while true do
			task.wait(5)
			local now = os.clock()
			for model, bag in bags do
				if now > bag.expires then
					bags[model] = nil
					model:Destroy()
				end
			end
		end
	end)
end

return CombatService
