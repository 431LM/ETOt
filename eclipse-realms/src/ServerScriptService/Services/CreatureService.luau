--!strict
-- CreatureService: wilde und gezähmte Kreaturen (vom Server bewegt, 10 Hz).
--   Verhalten: scheu (flieht), aggressiv (greift an), Revier (nur nahe am Revier). Angriffe mit sichtbarem Ausholen.
--   Fairness: höchstens 2 wilde Kreaturen jagen denselben Spieler gleichzeitig (außer man greift sie selbst an).
--   Zähmen: zähmbare Kreaturen brechen unter 25 % Leben erschöpft zusammen. Dann füttern (Lieblingsfutter),
--   bis der Balken voll ist. Gezähmte folgen, kämpfen mit, lassen sich füttern, trainieren (Stufen durch Kämpfe)
--   und – Wolf und Moostroll – reiten. Gezähmte werden im Spielstand gespeichert.
--   Noch nicht umgesetzt: Züchten (geplant für Phase 3b).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Creatures = require(ReplicatedStorage.Shared.Creatures)
local Items = require(ReplicatedStorage.Shared.Items)
local Models = require(ReplicatedStorage.Shared.Models)

local CreatureService = {}

export type Creature = {
	uid: number,
	id: string,
	def: Creatures.CreatureDef,
	model: Model,
	pos: Vector3,
	yaw: number,
	home: Vector3,
	state: string, -- wander | chase | windup | flee | exhausted | follow | stay | ridden | dead
	stateUntil: number,
	hp: number,
	maxHp: number,
	target: Player?,
	wanderTo: Vector3?,
	nextAttack: number,
	staggerUntil: number,
	tameProgress: number,
	exhaustedBy: Player?,
	owner: Player?,
	name: string,
	level: number,
	xp: number,
	hunger: number,
	rider: Player?,
	rideMove: Vector3,
	rideSprint: boolean,
	lastHurtBy: Player?,
	lastHurtAt: number,
	aimAt: Vector3?,
	prompt: ProximityPrompt?,
	speedShown: number,
}

local ctx: any
local creatures: { Creature } = {}
local byUid: { [number]: Creature } = {}
local nextUid = 0
local folder: Folder
local rng = Random.new()
local T = Config.Taming
local FLAT = Vector3.new(1, 0, 1)
local TICK = 1 / 15 -- 15× pro Sekunde (flüssigere Bewegung, Server bleibt entspannt)

local function flat(v: Vector3): Vector3
	local f = v * FLAT
	return if f.Magnitude > 0.01 then f.Unit else Vector3.zAxis
end

local function groundAt(x: number, z: number): number
	return ctx.World.HeightAt(x, z)
end

----------------------------------------------------------------------
-- Erzeugen / Bewegen
----------------------------------------------------------------------
local function setPrompt(c: Creature, action: string?, object: string?)
	if not action then
		if c.prompt then
			c.prompt.Enabled = false
		end
		return
	end
	if not c.prompt then
		local p = Instance.new("ProximityPrompt")
		p.HoldDuration = 0.4
		p.MaxActivationDistance = math.max(10, c.def.size + 4)
		p.RequiresLineOfSight = false
		p.Parent = c.model.PrimaryPart
		p.Triggered:Connect(function(player)
			CreatureService.Interact(player, c)
		end)
		c.prompt = p
	end
	local prompt = c.prompt :: ProximityPrompt
	prompt.ActionText = action
	prompt.ObjectText = object or c.name
	prompt.Enabled = true
end

local function updateTags(c: Creature)
	c.model:SetAttribute("Hp", math.max(0, math.floor(c.hp)))
	c.model:SetAttribute("MaxHp", c.maxHp)
	c.model:SetAttribute("Owner", if c.owner then c.owner.UserId else 0)
	c.model:SetAttribute("Name", c.name)
	c.model:SetAttribute("State", c.state)
	c.model:SetAttribute("Level", c.level)
	c.model:SetAttribute("Tame", c.tameProgress)
end

local function spawn(id: string, pos: Vector3): Creature
	local def = Creatures.ById[id]
	local model = Models.Creature(id)
	nextUid += 1
	local c: Creature = {
		uid = nextUid,
		id = id,
		def = def,
		model = model,
		pos = pos,
		yaw = rng:NextNumber(0, math.pi * 2),
		home = pos,
		state = "wander",
		stateUntil = 0,
		hp = def.health,
		maxHp = def.health,
		target = nil,
		wanderTo = nil,
		nextAttack = 0,
		staggerUntil = 0,
		tameProgress = 0,
		exhaustedBy = nil,
		owner = nil,
		name = def.name,
		level = 1,
		xp = 0,
		hunger = 100,
		rider = nil,
		rideMove = Vector3.zero,
		rideSprint = false,
		lastHurtBy = nil,
		lastHurtAt = 0,
		aimAt = nil,
		prompt = nil,
		speedShown = -1,
	}
	model:SetAttribute("CreatureUid", c.uid)
	model:SetAttribute("CreatureId", id)
	model:SetAttribute("Rarity", def.rarity)
	updateTags(c)
	local h = (tonumber(model:GetAttribute("Height")) or def.size) :: number
	model:PivotTo(CFrame.new(pos + Vector3.new(0, h / 2, 0)) * CFrame.Angles(0, c.yaw, 0))
	model.Parent = folder
	table.insert(creatures, c)
	byUid[c.uid] = c
	return c
end

local function despawn(c: Creature)
	c.state = "dead"
	byUid[c.uid] = nil
	local i = table.find(creatures, c)
	if i then
		table.remove(creatures, i)
	end
	c.model:Destroy()
end

local function blocked(c: Creature, p: Vector3): boolean
	if c.owner == nil and ctx.World.InSafe(p * FLAT + Vector3.new(0, 0, 0)) then
		return true
	end
	if math.sqrt(p.X * p.X + p.Z * p.Z) < Config.World.safeRadius + 4 and c.owner == nil then
		return true
	end
	if c.rider == nil and ctx.World.RiverDistance(p.X, p.Z) < 9 then
		return true
	end
	if ctx.Build.CellBlocked(p) then
		return true
	end
	local half = Config.World.halfSize - 48
	return math.abs(p.X) > half or math.abs(p.Z) > half
end

local function place(c: Creature)
	local h = (tonumber(c.model:GetAttribute("Height")) or c.def.size) :: number
	c.model:PivotTo(CFrame.new(c.pos + Vector3.new(0, h / 2, 0)) * CFrame.Angles(0, c.yaw, 0))
end

local function face(c: Creature, toward: Vector3, dt: number, rate: number)
	local d = flat(toward - c.pos)
	local want = math.atan2(-d.X, -d.Z)
	local diff = (want - c.yaw + math.pi) % (math.pi * 2) - math.pi
	c.yaw += math.clamp(diff, -rate * dt, rate * dt)
end

-- Schritt in Richtung Ziel; weicht Hindernissen seitlich aus. true = bewegt
local function step(c: Creature, goal: Vector3, speed: number, dt: number): boolean
	local to = (goal - c.pos) * FLAT
	local dist = to.Magnitude
	if dist < 0.6 then
		return false
	end
	local dir = to.Unit
	local move = math.min(speed * dt, dist)
	local candidates = { dir, (dir + dir:Cross(Vector3.yAxis) * 0.9).Unit, (dir - dir:Cross(Vector3.yAxis) * 0.9).Unit }
	for _, d in candidates do
		local np = c.pos + d * move
		if not blocked(c, np) then
			c.pos = Vector3.new(np.X, groundAt(np.X, np.Z), np.Z)
			face(c, c.pos + d, dt, 7)
			return true
		end
	end
	return false
end

local function setSpeed(c: Creature, s: number)
	local r = math.floor(s + 0.5)
	if r ~= c.speedShown then
		c.speedShown = r
		c.model:SetAttribute("Speed", r)
	end
end

local function setState(c: Creature, state: string, untilT: number?)
	c.state = state
	c.stateUntil = untilT or 0
	c.model:SetAttribute("State", state)
end

----------------------------------------------------------------------
-- Ziele
----------------------------------------------------------------------
local function playerPos(p: Player): (Vector3?, Humanoid?)
	local hum, root = ctx.Player.Humanoid(p)
	if hum and root then
		return root.Position, hum
	end
	return nil, nil
end

local function huntersOf(p: Player): number
	local n = 0
	for _, c in creatures do
		if c.owner == nil and c.target == p and (c.state == "chase" or c.state == "windup") then
			n += 1
		end
	end
	return n
end

local function validTarget(c: Creature, p: Player): boolean
	local pos = playerPos(p)
	local st = ctx.Player.State(p)
	if not pos or not st or st.dead or ctx.World.InSafe(pos) then
		return false
	end
	if st.protectedUntil > os.clock() then
		return false
	end
	return true
end

local function nearestPlayer(c: Creature, range: number): (Player?, number)
	local best, bestD = nil, range
	for _, p in Players:GetPlayers() do
		local pos = playerPos(p)
		if pos then
			local d = ((pos - c.pos) * FLAT).Magnitude
			if d < bestD and math.abs(pos.Y - c.pos.Y) < 20 then
				best, bestD = p, d
			end
		end
	end
	return best, bestD
end

----------------------------------------------------------------------
-- Schaden, Tod, Erschöpfung
----------------------------------------------------------------------
local function giveXpToPet(c: Creature, amount: number)
	c.xp += amount
	local need = 60 * c.level
	if c.xp >= need and c.level < 10 then
		c.xp -= need
		c.level += 1
		local ratio = c.hp / c.maxHp
		c.maxHp = math.floor(c.def.health * (1 + 0.08 * (c.level - 1)) * (1 + 0.1 * (if c.owner then (ctx.Data.Get(c.owner) or { talents = {} }).talents.tamer or 0 else 0)))
		c.hp = c.maxHp * ratio
		if c.owner then
			ctx.Notify(c.owner, c.name .. " ist jetzt Stufe " .. c.level .. ".", Color3.fromRGB(160, 230, 160))
		end
	end
	updateTags(c)
end

local function kill(c: Creature, killer: Player?)
	if c.state == "dead" then
		return
	end
	local def = c.def
	ctx.FXAll(c.pos, { kind = "creatureDeath", at = c.pos + Vector3.new(0, def.size * 0.4, 0), size = def.size })
	if c.owner then
		ctx.Notify(c.owner, c.name .. " ist gefallen.", Color3.fromRGB(255, 150, 120))
		CreatureService.ForgetPet(c)
	end
	if killer and c.owner ~= killer then
		local got = {}
		for _, d in def.drops do
			if rng:NextNumber() <= d.chance then
				local n = rng:NextInteger(d.min, d.max)
				local added = ctx.Inventory.Give(killer, d.id, n)
				if added > 0 then
					table.insert(got, added .. "× " .. Items.ById[d.id].name)
				end
			end
		end
		ctx.Player.AddXp(killer, def.xp)
		ctx.Quest.Track(killer, "kill", c.id, 1)
		local data = ctx.Data.Get(killer)
		if data then
			data.stats.kills = (data.stats.kills or 0) + 1
		end
		ctx.FX(killer, { kind = "loot", name = def.name, lines = got, xp = def.xp })
		-- eigene Gefährten in der Nähe lernen mit
		for _, pet in creatures do
			if pet.owner == killer and (pet.pos - c.pos).Magnitude < 40 then
				giveXpToPet(pet, def.xp)
			end
		end
	end
	if c.rider then
		CreatureService.Dismount(c.rider)
	end
	despawn(c)
end

function CreatureService.Damage(c: Creature, amount: number, src: any)
	if c.state == "dead" or amount <= 0 then
		return
	end
	local attacker: Player? = src.player
	if attacker and c.owner == attacker then
		return -- eigene Gefährten nicht verletzen
	end
	if c.owner and ctx.World.InSafe(c.pos) then
		return
	end
	local before = c.hp
	c.hp -= amount
	c.lastHurtBy = attacker
	c.lastHurtAt = os.clock()
	ctx.FXAll(c.pos, { kind = "hit", at = c.pos + Vector3.new(0, c.def.size * 0.6, 0), amount = math.floor(amount + 0.5), element = src.element, uid = c.uid })
	-- zähmbar und über die Schwelle gefallen -> erschöpft statt tot
	local threshold = c.maxHp * T.exhaustAt
	if c.owner == nil and c.def.tameFood and attacker and c.state ~= "exhausted" and before > threshold and c.hp <= threshold then
		c.hp = math.max(1, c.hp)
		c.exhaustedBy = attacker
		c.tameProgress = 0
		c.target = nil
		setState(c, "exhausted", os.clock() + T.exhaustSeconds)
		setSpeed(c, 0)
		local food = Items.ById[c.def.tameFood :: string]
		setPrompt(c, "Füttern (" .. food.name .. ")", c.def.name .. " – erschöpft")
		ctx.Notify(attacker, c.def.name .. " ist erschöpft! Füttere es mit " .. food.name .. ", um es zu zähmen – oder schlag weiter zu.", Color3.fromRGB(170, 230, 160))
		updateTags(c)
		return
	end
	if c.hp <= 0 then
		kill(c, attacker)
		return
	end
	if c.owner == nil and attacker and c.state ~= "exhausted" then
		if c.def.behavior == "passive" or (c.def.fleeAt and c.hp / c.maxHp <= c.def.fleeAt) then
			c.target = attacker
			setState(c, "flee", os.clock() + 5)
		elseif c.state ~= "windup" then
			c.target = attacker
			setState(c, "chase")
			-- Rudel: Wölfe in der Nähe helfen
			if c.id == "wolf" then
				for _, other in creatures do
					if other ~= c and other.id == "wolf" and other.owner == nil and other.state == "wander" and (other.pos - c.pos).Magnitude < 30 then
						other.target = attacker
						setState(other, "chase")
					end
				end
			end
		end
	end
	updateTags(c)
end

function CreatureService.DamageByUid(uid: number, amount: number, src: any)
	local c = byUid[uid]
	if c then
		CreatureService.Damage(c, amount, src)
	end
end

function CreatureService.Stagger(c: Creature, t: number)
	c.staggerUntil = os.clock() + t
	if c.state == "windup" then
		setState(c, "chase")
	end
	ctx.FXAll(c.pos, { kind = "staggerC", uid = c.uid, at = c.pos + Vector3.new(0, c.def.size, 0) })
end

function CreatureService.InCone(origin: Vector3, look: Vector3, range: number, dot: number): { { creature: Creature, d: number } }
	local out = {}
	for _, c in creatures do
		if c.state ~= "dead" then
			local to = c.pos - origin
			local reach = range + c.def.size * 0.25
			local d = (to * FLAT).Magnitude
			if d <= reach and math.abs(to.Y) < c.def.size + 6 and (d < 3 or flat(to):Dot(look) >= dot) then
				table.insert(out, { creature = c, d = d })
			end
		end
	end
	return out
end

function CreatureService.Nearest(id: string, from: Vector3): Vector3?
	local best, bestD = nil, math.huge
	for _, c in creatures do
		if c.id == id and c.owner == nil and c.state ~= "dead" then
			local d = (c.pos - from).Magnitude
			if d < bestD then
				best, bestD = c.pos, d
			end
		end
	end
	return best
end

----------------------------------------------------------------------
-- Zähmen, Füttern, Befehle
----------------------------------------------------------------------
local function petCount(player: Player): number
	local n = 0
	for _, c in creatures do
		if c.owner == player then
			n += 1
		end
	end
	return n
end

local function becomeTamed(c: Creature, player: Player)
	local data = ctx.Data.Get(player)
	c.owner = player
	c.name = c.def.name .. " von " .. player.DisplayName
	c.target = nil
	c.hunger = 80
	local tamerRank = if data then data.talents.tamer or 0 else 0
	c.maxHp = math.floor(c.def.health * (1 + 0.1 * tamerRank))
	c.hp = c.maxHp * 0.5
	setState(c, "follow")
	if c.def.rideable then
		setPrompt(c, "Reiten", c.name)
	else
		setPrompt(c, nil)
	end
	updateTags(c)
	if data then
		data.stats.tamed = (data.stats.tamed or 0) + 1
	end
	ctx.Player.AddXp(player, 60)
	ctx.Quest.Track(player, "tame", c.id, 1)
	ctx.Guard.Log(player, "tame", c.id)
	ctx.FXAll(c.pos, { kind = "tamed", at = c.pos + Vector3.new(0, c.def.size, 0) })
	ctx.Notify(player, c.def.name .. " ist jetzt dein Gefährte! Befehle im Menü „Kreaturen“.", Color3.fromRGB(150, 240, 170))
	CreatureService.SavePets(player)
	ctx.MarkDirty(player)
end

local function feed(player: Player, c: Creature): (boolean, string?)
	local food = c.def.tameFood
	if not food then
		return false, nil
	end
	if not ctx.Inventory.Remove(player, food, 1) then
		return false, "Du hast kein " .. Items.ById[food].name .. "."
	end
	if c.state == "exhausted" then
		local data = ctx.Data.Get(player)
		local rank = if data then data.talents.tamer or 0 else 0
		c.tameProgress += (1 / (c.def.tameFeeds or 3)) * (1 + 0.25 * rank)
		c.stateUntil = math.max(c.stateUntil, os.clock() + 10)
		ctx.FXAll(c.pos, { kind = "feed", at = c.pos + Vector3.new(0, c.def.size * 0.7, 0) })
		updateTags(c)
		if c.tameProgress >= 0.999 then
			becomeTamed(c, player)
			return true, nil
		end
		return true, string.format("Zähmen: %d %%", math.floor(c.tameProgress * 100))
	end
	c.hunger = math.min(100, c.hunger + 40)
	c.hp = math.min(c.maxHp, c.hp + c.maxHp * 0.3)
	updateTags(c)
	ctx.FXAll(c.pos, { kind = "feed", at = c.pos + Vector3.new(0, c.def.size * 0.7, 0) })
	CreatureService.SavePets(player)
	return true, c.name .. " ist satt."
end

function CreatureService.Interact(player: Player, c: Creature)
	local _, root = ctx.Player.Humanoid(player)
	if not root or (root.Position - c.pos).Magnitude > c.def.size + 10 or not ctx.Guard.Rate(player, "creatureInteract", 0.35) then
		return
	end
	if c.state == "exhausted" then
		if petCount(player) >= T.maxTamed then
			ctx.Notify(player, "Du hast schon " .. T.maxTamed .. " Gefährten. Lass erst einen frei.", Color3.fromRGB(255, 190, 120))
			return
		end
		local ok, msg = feed(player, c)
		if msg then
			ctx.Notify(player, msg, if ok then Color3.fromRGB(170, 230, 160) else Color3.fromRGB(255, 170, 120))
		end
	elseif c.owner == player and c.def.rideable then
		CreatureService.Mount(player, c)
	end
end

function CreatureService.Command(player: Player, uid: any, cmd: any): (boolean, string?)
	local c = if type(uid) == "number" then byUid[uid] else nil
	if not c or c.owner ~= player or type(cmd) ~= "string" then
		return false, nil
	end
	if cmd == "follow" then
		setState(c, "follow")
		return true, c.name .. " folgt dir."
	elseif cmd == "stay" then
		c.home = c.pos
		setState(c, "stay")
		return true, c.name .. " wartet hier."
	elseif cmd == "feed" then
		return feed(player, c)
	elseif cmd == "call" then
		local _, root = ctx.Player.Humanoid(player)
		if not root then
			return false, nil
		end
		local st = ctx.Player.State(player)
		if st and st.combatUntil > os.clock() then
			return false, "Nicht im Kampf."
		end
		local p = root.Position + flat(root.CFrame.LookVector) * -6
		c.pos = Vector3.new(p.X, groundAt(p.X, p.Z), p.Z)
		place(c)
		setState(c, "follow")
		return true, c.name .. " ist bei dir."
	elseif cmd == "release" then
		if c.rider then
			CreatureService.Dismount(c.rider)
		end
		CreatureService.ForgetPet(c)
		c.owner = nil
		c.name = c.def.name
		c.home = c.pos
		setPrompt(c, nil)
		setState(c, "wander")
		updateTags(c)
		CreatureService.SavePets(player)
		ctx.Guard.Log(player, "release", c.id)
		return true, "Freigelassen."
	end
	return false, nil
end

----------------------------------------------------------------------
-- Reiten
----------------------------------------------------------------------
function CreatureService.Mount(player: Player, c: Creature)
	local hum = ctx.Player.Humanoid(player)
	local st = ctx.Player.State(player)
	local seat = c.model:FindFirstChild("Saddle") :: Seat?
	if not hum or not st or not seat or c.rider or st.riding then
		return
	end
	seat.Disabled = false
	c.rider = player
	st.riding = c
	setState(c, "ridden")
	seat:Sit(hum)
	ctx.FX(player, { kind = "mounted", uid = c.uid, name = c.name })
end

function CreatureService.Dismount(player: Player)
	for _, c in creatures do
		if c.rider == player then
			c.rider = nil
			c.rideMove = Vector3.zero
			local seat = c.model:FindFirstChild("Saddle") :: Seat?
			if seat then
				local weld = seat:FindFirstChild("SeatWeld")
				if weld then
					weld:Destroy()
				end
				seat.Disabled = true
			end
			setState(c, "follow")
			setSpeed(c, 0)
			ctx.FX(player, { kind = "dismounted" })
		end
	end
	local st = ctx.Player.State(player)
	if st then
		st.riding = nil
	end
end

function CreatureService.RideInput(player: Player, move: any, sprint: any)
	local st = ctx.Player.State(player)
	if not st or not st.riding or typeof(move) ~= "Vector3" then
		return
	end
	local c = st.riding :: Creature
	local m = (move :: Vector3) * FLAT
	c.rideMove = if m.Magnitude > 1 then m.Unit elseif m.Magnitude ~= m.Magnitude then Vector3.zero else m
	c.rideSprint = sprint == true
end

function CreatureService.MountAttack(player: Player)
	local st = ctx.Player.State(player)
	local c = st and st.riding :: Creature?
	if not c or not ctx.Guard.Rate(player, "mountAttack", c.def.attackCooldown * 0.6) then
		return
	end
	ctx.Player.EndProtection(player)
	local look = Vector3.new(-math.sin(c.yaw), 0, -math.cos(c.yaw))
	local dmg = c.def.damage * (1 + 0.08 * (c.level - 1)) * 1.2
	ctx.FXAll(c.pos, { kind = "cstrike", uid = c.uid, at = c.pos + look * 3 })
	for _, t in CreatureService.InCone(c.pos, look, c.def.attackRange + 2, 0.3) do
		if t.creature ~= c and t.creature.owner ~= player then
			CreatureService.Damage(t.creature, dmg, { player = player, name = player.DisplayName, from = c.pos })
		end
	end
	for _, p in Players:GetPlayers() do
		if p ~= player then
			local pos = playerPos(p)
			if pos and ((pos - c.pos) * FLAT).Magnitude <= c.def.attackRange + 2 and flat(pos - c.pos):Dot(look) > 0.3 then
				ctx.Combat.DamagePlayer(p, dmg, { player = player, name = player.DisplayName, from = c.pos })
			end
		end
	end
end

----------------------------------------------------------------------
-- Speichern / Laden der Gefährten
----------------------------------------------------------------------
function CreatureService.SavePets(player: Player)
	local data = ctx.Data.Get(player)
	if not data then
		return
	end
	local list = {}
	for _, c in creatures do
		if c.owner == player then
			table.insert(list, { id = c.id, lvl = c.level, xp = c.xp, hp = math.clamp(c.hp / c.maxHp, 0.1, 1), hu = math.floor(c.hunger) })
		end
	end
	data.creatures = list
	ctx.MarkDirty(player)
end

function CreatureService.ForgetPet(c: Creature)
	local owner = c.owner
	c.owner = nil
	if owner then
		CreatureService.SavePets(owner)
	end
	c.owner = owner
end

function CreatureService.LoadPets(player: Player)
	local data = ctx.Data.Get(player)
	local _, root = ctx.Player.Humanoid(player)
	if not data or not root then
		return
	end
	local saved = data.creatures
	data.creatures = {}
	for i, rec in saved do
		if type(rec) == "table" and Creatures.ById[rec.id] and Creatures.ById[rec.id].tameFood and i <= T.maxTamed then
			local a = i / 4 * math.pi * 2
			local p = root.Position + Vector3.new(math.cos(a) * 8, 0, math.sin(a) * 8)
			local c = spawn(rec.id, Vector3.new(p.X, groundAt(p.X, p.Z), p.Z))
			c.owner = player
			c.name = c.def.name .. " von " .. player.DisplayName
			c.level = math.clamp(math.floor(tonumber(rec.lvl) or 1), 1, 10)
			c.xp = math.clamp(tonumber(rec.xp) or 0, 0, 10000)
			c.maxHp = math.floor(c.def.health * (1 + 0.08 * (c.level - 1)) * (1 + 0.1 * (data.talents.tamer or 0)))
			c.hp = c.maxHp * math.clamp(tonumber(rec.hp) or 1, 0.1, 1)
			c.hunger = math.clamp(tonumber(rec.hu) or 80, 0, 100)
			setState(c, "follow")
			if c.def.rideable then
				setPrompt(c, "Reiten", c.name)
			end
			updateTags(c)
		end
	end
	CreatureService.SavePets(player)
end

function CreatureService.UnloadPets(player: Player)
	CreatureService.Dismount(player)
	CreatureService.SavePets(player)
	for _, c in table.clone(creatures) do
		if c.owner == player then
			despawn(c)
		end
	end
end

function CreatureService.PetList(player: Player): { any }
	local list = {}
	for _, c in creatures do
		if c.owner == player then
			table.insert(list, { uid = c.uid, id = c.id, name = c.name, hp = math.floor(c.hp), maxHp = c.maxHp, level = c.level, hunger = math.floor(c.hunger), state = c.state, rideable = c.def.rideable == true, food = c.def.tameFood })
		end
	end
	return list
end

----------------------------------------------------------------------
-- KI
----------------------------------------------------------------------
local function startAttack(c: Creature, now: number)
	local target = c.target :: Player
	local pos = playerPos(target)
	if not pos then
		return
	end
	setState(c, "windup", now + c.def.windup)
	c.aimAt = pos
	ctx.FXAll(c.pos, { kind = "cwindup", uid = c.uid, at = c.pos + Vector3.new(0, c.def.size * 0.8, 0), ranged = c.def.ranged == true })
end

local function strike(c: Creature, now: number)
	local target = c.target
	c.nextAttack = now + c.def.attackCooldown
	setState(c, "chase")
	if not target then
		return
	end
	local pos = playerPos(target)
	if not pos then
		return
	end
	local dmg = c.def.damage * (1 + 0.08 * (c.level - 1))
	if c.def.ranged then
		-- Sporenwurf: fliegt zum Punkt, an dem das Ziel beim Ausholen stand – zur Seite springen hilft
		local aim = c.aimAt or pos
		local from = c.pos + Vector3.new(0, c.def.size * 0.7, 0)
		local flight = (aim - from).Magnitude / 55
		ctx.FXAll(c.pos, { kind = "projectile", from = from, to = aim + Vector3.new(0, 1.5, 0), style = "spore", time = flight }, nil, 260)
		task.delay(flight, function()
			local now2 = playerPos(target)
			if now2 and ((now2 - aim) * FLAT).Magnitude < 5 then
				local applied = ctx.Combat.DamagePlayer(target, dmg, { creature = c, name = c.def.name, element = "poison", from = c.pos })
				if applied > 0 then
					ctx.Combat.Poison(target, 2, 4)
				end
			end
		end)
		return
	end
	ctx.FXAll(c.pos, { kind = "cstrike", uid = c.uid, at = c.pos + flat(pos - c.pos) * 3 })
	local look = flat(pos - c.pos)
	local reach = c.def.attackRange + 2
	-- Troll: Erdstoß trifft alle vor ihm; andere: nur das Ziel
	local victims: { Player } = if c.id == "troll" then Players:GetPlayers() else { target }
	for _, p in victims do
		local pp = playerPos(p)
		if pp and ((pp - c.pos) * FLAT).Magnitude <= reach and (((pp - c.pos) * FLAT).Magnitude < 3 or flat(pp - c.pos):Dot(look) > 0.2) then
			ctx.Combat.DamagePlayer(p, dmg, { creature = c, name = c.def.name, from = c.pos })
		end
	end
end

local function wildTick(c: Creature, dt: number, now: number)
	local def = c.def
	if c.state == "exhausted" then
		if now >= c.stateUntil then
			c.hp = math.max(c.hp, c.maxHp * T.recoverHealth)
			c.tameProgress = 0
			setPrompt(c, nil)
			c.target = c.exhaustedBy
			setState(c, if def.behavior == "passive" then "flee" else "chase", now + 5)
			updateTags(c)
		end
		return
	end
	if c.staggerUntil > now then
		setSpeed(c, 0)
		return
	end
	if c.state == "flee" then
		local from = if c.target then playerPos(c.target) else nil
		if now >= c.stateUntil or not from then
			c.target = nil
			setState(c, "wander")
			return
		end
		local away = flat(c.pos - from)
		local moved = step(c, c.pos + away * 10, def.runSpeed, dt)
		setSpeed(c, if moved then def.runSpeed else 0)
		return
	end
	if c.state == "windup" then
		if c.target then
			local p = playerPos(c.target)
			if p then
				face(c, p, dt, 9)
			end
		end
		setSpeed(c, 0)
		if now >= c.stateUntil then
			strike(c, now)
		end
		return
	end
	if c.state == "chase" then
		local target = c.target
		local pos = if target then playerPos(target) else nil
		local giveUp = not target or not pos or not validTarget(c, target :: Player) or ((pos :: Vector3) - c.pos).Magnitude > 90
		if not giveUp and def.behavior == "territorial" and (c.pos - c.home).Magnitude > 60 then
			giveUp = true
		end
		if giveUp then
			c.target = nil
			c.wanderTo = c.home
			setState(c, "wander")
			return
		end
		local p = pos :: Vector3
		local d = ((p - c.pos) * FLAT).Magnitude
		if d <= def.attackRange and now >= c.nextAttack then
			face(c, p, dt, 9)
			startAttack(c, now)
			setSpeed(c, 0)
			return
		end
		local keep = if def.ranged then def.attackRange * 0.7 else def.attackRange * 0.6
		if d > keep then
			local moved = step(c, p, def.runSpeed, dt)
			setSpeed(c, if moved then def.runSpeed else 0)
		else
			face(c, p, dt, 8)
			setSpeed(c, 0)
		end
		return
	end
	-- wandern + Wahrnehmung
	local range = def.aggroRange * (if workspace:GetAttribute("Night") then 1.25 else 1)
	local near = nearestPlayer(c, range)
	if near and validTarget(c, near) then
		if def.behavior == "passive" then
			c.target = near
			setState(c, "flee", now + 4)
			return
		elseif (def.behavior == "aggressive" or (def.behavior == "territorial" and (c.pos - c.home).Magnitude < 45)) and huntersOf(near) < 2 then
			c.target = near
			setState(c, "chase")
			ctx.FX(near, { kind = "aggro", uid = c.uid, name = def.name })
			return
		end
	end
	if not c.wanderTo or ((c.wanderTo :: Vector3) - c.pos).Magnitude < 2 or rng:NextNumber() < 0.004 then
		local r = if def.behavior == "territorial" then 25 else 45
		local w = c.home + Vector3.new(rng:NextNumber(-r, r), 0, rng:NextNumber(-r, r))
		c.wanderTo = Vector3.new(w.X, 0, w.Z)
	end
	local moved = step(c, c.wanderTo :: Vector3, def.speed * 0.6, dt)
	setSpeed(c, if moved then def.speed * 0.6 else 0)
	if not moved then
		c.wanderTo = nil
	end
end

local function petTick(c: Creature, dt: number, now: number)
	local owner = c.owner :: Player
	local opos = playerPos(owner)
	c.hunger = math.max(0, c.hunger - c.def.hungerRate / 60 * dt)
	if c.hunger > 20 and c.hp < c.maxHp then
		c.hp = math.min(c.maxHp, c.hp + c.maxHp * 0.01 * dt)
	end
	if c.state == "ridden" then
		local rider = c.rider
		if not rider then
			setState(c, "follow")
			return
		end
		local hum = ctx.Player.Humanoid(rider)
		local seat = c.model:FindFirstChild("Saddle")
		if not hum or hum.SeatPart ~= seat then
			CreatureService.Dismount(rider)
			return
		end
		local speed = (c.def.rideSpeed or c.def.runSpeed) * (if c.rideSprint then 1.35 else 1) * (if c.hunger <= 0 then 0.6 else 1)
		if c.rideMove.Magnitude > 0.1 then
			local moved = step(c, c.pos + c.rideMove * 8, speed, dt)
			setSpeed(c, if moved then speed else 0)
		else
			setSpeed(c, 0)
		end
		place(c)
		return
	end
	if not opos then
		setSpeed(c, 0)
		return
	end
	-- Gefährte verteidigt: Kreatur, die den Besitzer jagt oder die der Besitzer gerade angreift
	local foe: Creature? = nil
	if c.state ~= "stay" or (c.pos - c.home).Magnitude < 20 then
		for _, o in creatures do
			if o.owner == nil and o.state ~= "dead" and o.state ~= "exhausted" and (o.pos - c.pos).Magnitude < 28 and (o.target == owner or (o.lastHurtBy == owner and now - o.lastHurtAt < 6)) then
				foe = o
				break
			end
		end
	end
	if foe then
		local d = ((foe.pos - c.pos) * FLAT).Magnitude
		if d <= math.max(c.def.attackRange, 6) + foe.def.size * 0.3 then
			face(c, foe.pos, dt, 9)
			setSpeed(c, 0)
			if now >= c.nextAttack then
				c.nextAttack = now + c.def.attackCooldown
				ctx.FXAll(c.pos, { kind = "cstrike", uid = c.uid, at = foe.pos })
				local dmg = c.def.damage * (1 + 0.08 * (c.level - 1)) * (if c.hunger <= 0 then 0.8 else 1)
				CreatureService.Damage(foe, dmg, { player = owner, name = c.name, from = c.pos })
			end
		else
			local moved = step(c, foe.pos, c.def.runSpeed, dt)
			setSpeed(c, if moved then c.def.runSpeed else 0)
		end
		place(c)
		return
	end
	if c.state == "stay" then
		setSpeed(c, 0)
		return
	end
	local d = ((opos - c.pos) * FLAT).Magnitude
	if d > 140 then
		local p = opos - Vector3.new(4, 0, 4)
		c.pos = Vector3.new(p.X, groundAt(p.X, p.Z), p.Z)
	elseif d > T.followDistance then
		local speed = if d > 25 then c.def.runSpeed else c.def.speed
		local moved = step(c, opos, speed, dt)
		setSpeed(c, if moved then speed else 0)
	else
		face(c, opos, dt, 3)
		setSpeed(c, 0)
	end
	place(c)
end

local function aiLoop()
	local acc = 0
	local hungerAcc = 0
	while true do
		local dt = task.wait(TICK)
		local now = os.clock()
		local pls = {}
		for _, p in Players:GetPlayers() do
			local pos = playerPos(p)
			if pos then
				table.insert(pls, pos)
			end
		end
		for _, c in table.clone(creatures) do
			if c.state == "dead" then
				continue
			end
			if c.owner then
				petTick(c, dt, now)
			else
				local active = false
				for _, pos in pls do
					if (pos - c.pos).Magnitude < 220 then
						active = true
						break
					end
				end
				if active then
					wildTick(c, dt, now)
					place(c)
				end
			end
		end
		acc += dt
		hungerAcc += dt
		if hungerAcc > 30 then
			hungerAcc = 0
			for _, p in Players:GetPlayers() do
				if petCount(p) > 0 then
					CreatureService.SavePets(p)
				end
			end
		end
		if acc > 1 then
			acc = 0
			for _, c in creatures do
				updateTags(c)
			end
		end
	end
end

----------------------------------------------------------------------
-- Bevölkerung
----------------------------------------------------------------------
local BIOME_OK = {
	meadow = { meadow = true },
	forest = { forest = true },
	hills = { hills = true },
	ruins = { ruins = true },
}

local function spawnPoint(def: Creatures.CreatureDef): Vector3?
	local W = ctx.World
	local half = Config.World.halfSize - 60
	local wanted = BIOME_OK[def.spawn.biome]
	for _ = 1, 40 do
		local x, z
		if def.spawn.biome == "ruins" then
			local r = W.Ruins[rng:NextInteger(1, #W.Ruins)]
			x, z = r.X + rng:NextNumber(-30, 30), r.Z + rng:NextNumber(-30, 30)
		elseif def.spawn.biome == "hills" then
			local a = rng:NextNumber(0, math.pi * 2)
			x, z = W.Hill.X + math.cos(a) * rng:NextNumber(40, 95), W.Hill.Z + math.sin(a) * rng:NextNumber(40, 95)
		else
			x, z = rng:NextNumber(-half, half), rng:NextNumber(-half, half)
		end
		local biome = W.Biome(x, z)
		if (wanted[biome] or def.spawn.biome == "hills" and biome ~= "camp" and biome ~= "river") and W.RiverDistance(x, z) > 14 then
			local p = Vector3.new(x, W.HeightAt(x, z), z)
			local farFromPlayers = true
			for _, pl in Players:GetPlayers() do
				local pp = playerPos(pl)
				if pp and (pp - p).Magnitude < 60 then
					farFromPlayers = false
				end
			end
			if farFromPlayers and not W.InSafe(p) and math.sqrt(x * x + z * z) > Config.World.safeRadius + 25 then
				return p
			end
		end
	end
	return nil
end

local function wildCount(id: string): number
	local n = 0
	for _, c in creatures do
		if c.id == id and c.owner == nil then
			n += 1
		end
	end
	return n
end

local function populate()
	local night = workspace:GetAttribute("Night") == true
	for _, def in Creatures.List do
		local max = def.spawn.max * (if night and def.id == "thorn_fiend" then 1.6 else 1)
		local n = wildCount(def.id)
		if n < max then
			local p = spawnPoint(def)
			if p then
				spawn(def.id, p)
			end
		end
	end
end

function CreatureService.Count(): number
	return #creatures
end

function CreatureService.All(): { Creature }
	return creatures
end

function CreatureService.Init(c: any)
	ctx = c
	folder = workspace:WaitForChild("Creatures") :: Folder
	for _ = 1, 10 do
		populate()
	end
	task.spawn(aiLoop)
	task.spawn(function()
		while true do
			task.wait(6)
			populate()
		end
	end)
end

return CreatureService
