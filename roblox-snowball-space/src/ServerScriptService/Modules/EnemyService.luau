-- EnemyService: Monster in den Dimensionen und in der Mine – Kampf und Foto-Mechanik.
--   Kampf:   Waffen machen Schaden. Besiegte Monster lassen ihre Trophäe fallen (+XP, Münzen, manchmal Rissscherben).
--   Elite:   ~8 % tragen eine Aura: mehr Leben, mehr Schaden, dreifache Beute. Wächter haben immer eine Boss-Aura.
--   Ruhe:    Monster wandern, drehen den Kopf zu dir. Seltene schleichen näher, wenn du wegschaust.
--   Fairness: höchstens EIN Monster greift dich von selbst an; nach Treffer/Sieg ein paar Sekunden Ruhe;
--            Nachschub erscheint weit weg von Spielern.
--   Foto:    FOTO halten, bis der Sucher scharf ist (Server prüft Reichweite, Blickkegel, Sichtlinie, Fokuszeit).
--   Blitz:   Das Monster ist kurz geblendet – dann JAGT es dich. Tempo = dein Lauftempo × Faktor (<1): immer schaffbar, aber knapp.
--   Rettung: Erreichst du den Lichtkreis, ist das Foto gerettet: das Monster erscheint auf einem Podest deiner Scheune.
--   Gefangen: Schreck-Moment, mitgetragene Fotos sind verloren, du wachst im Lichtkreis auf. Kein Tod, kein Blut.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Cameras = require(ReplicatedStorage.Shared.Cameras)
local Models = require(ReplicatedStorage.Shared.Models)

local EnemyService = {}

type Enemy = {
	uid: number,
	id: string,
	def: Config.EnemyDef,
	model: Model,
	planet: any,
	pos: Vector3,
	yaw: CFrame,
	home: Vector3,
	wander: Vector3?,
	state: string, -- "idle" | "stunned" | "hunt"
	stunUntil: number,
	hunter: Player?,
	isBoss: boolean,
	isEvent: boolean,
	isAmbush: boolean,
	isVoid: boolean,
	bornAt: number,
	height: number,
	phase: number,
	lungeUntil: number,
	nextLunge: number,
	attackPhase: string?, -- nil | "windup" | "strike"
	attackUntil: number,
	strikeTo: Vector3?,
	dead: boolean,
	hp: number,
	maxHp: number,
	elite: boolean,
	mut: string?,
	nextHit: number,
	lightSince: number,
	bar: Frame?,
}

type Carried = { uid: number, id: string, enemy: Enemy, boss: boolean, event: boolean, mut: string? }

local ctx: any
local enemies: { Enemy } = {}
local byUid: { [number]: Enemy } = {}
local nextUid = 0
local folder: Folder
local hubPlanet: any
local bossNextSpawn: { [number]: number } = {}
local bossAlive: { [number]: boolean } = {}
local eventBossNext = 0
local eventBossAlive = false
local rng = Random.new()

local carried: { [Player]: { Carried } } = {}
local focusStart: { [Player]: number } = {}
local aims: { [Player]: { dir: Vector3, t: number } } = {}
local lastPhoto: { [Player]: number } = {}
local emergencyReady: { [Player]: number } = {}
local catching: { [Player]: boolean } = {}
local minePlanets: { any } = {}
local calmUntil: { [Player]: number } = {}
local lastRefill: { [number]: number } = {}

local TICK = 1 / 20
local FLAT = Vector3.new(1, 0, 1)
local P = Config.Photo

----------------------------------------------------------------------
-- Hilfen
----------------------------------------------------------------------
local function flatDist(a: Vector3, b: Vector3): number
	return ((a - b) * FLAT).Magnitude
end

local function safeRadius(planet: any): number
	return planet.safeR or (if planet.index == 0 then Config.HubSafeRadius else P.safeRadius)
end

local function clampToArea(planet: any, p: Vector3): Vector3
	local rx = (planet.halfX or planet.radius) - 6
	local rz = (planet.halfZ or planet.radius) - 6
	local c = planet.center
	return Vector3.new(math.clamp(p.X, c.X - rx, c.X + rx), c.Y, math.clamp(p.Z, c.Z - rz, c.Z + rz))
end

-- Monster betreten den Lichtkreis nie
local function keepOutOfLight(planet: any, p: Vector3): Vector3
	local off = (p - planet.safe) * FLAT
	local minD = safeRadius(planet) + 2.5
	if off.Magnitude < minD then
		local dir = if off.Magnitude > 0.01 then off.Unit else Vector3.new(1, 0, 0)
		return planet.safe + dir * minD + Vector3.new(0, p.Y - planet.safe.Y, 0)
	end
	return p
end

local function randomPoint(planet: any, minDistFromSafe: number): Vector3
	for _ = 1, 25 do
		local rx = (planet.halfX or planet.radius) - 12
		local rz = (planet.halfZ or planet.radius) - 12
		local p = planet.center + Vector3.new(rng:NextNumber(-rx, rx), 0, rng:NextNumber(-rz, rz))
		if flatDist(p, planet.safe) > minDistFromSafe then
			return p
		end
	end
	return planet.center
end

local function rootOf(player: Player): (BasePart?, Humanoid?)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if root and humanoid and humanoid.Health > 0 then
		return root, humanoid
	end
	return nil, nil
end

local function planetOf(player: Player): any
	if ctx.Flying[player] then
		return nil
	end
	local planet = ctx.LastPlanet[player]
	if planet then
		return planet
	end
	local root = rootOf(player)
	if root then
		local level = Config.MineLevelAt(root.Position)
		if level > 0 and minePlanets[level] then
			return minePlanets[level]
		end
	end
	if root and math.abs(root.Position.X) < 400 and math.abs(root.Position.Z) < 400 then
		return hubPlanet
	end
	return nil
end

local function inLight(planet: any, pos: Vector3): boolean
	return flatDist(pos, planet.safe) <= safeRadius(planet)
end

local function playersOn(planet: any): { Player }
	local list = {}
	for _, player in Players:GetPlayers() do
		if planetOf(player) == planet and rootOf(player) then
			table.insert(list, player)
		end
	end
	return list
end

-- wie viele Monster jagen diesen Spieler gerade (Ausholen, Jagd, kurz geblendet mit Ziel)?
local function huntersOf(player: Player): (number, boolean)
	local n, boss = 0, false
	for _, e in enemies do
		if e.hunter == player and not e.dead and (e.state == "hunt" or e.state == "stunned") then
			n += 1
			boss = boss or e.isBoss
		end
	end
	return n, boss
end

-- Darf ein weiteres Monster diesen Spieler von selbst angreifen? Nur eins zur Zeit, nach Treffer/Sieg kurz Ruhe.
local function mayAggro(player: Player, isBoss: boolean): boolean
	if (calmUntil[player] or 0) > os.clock() then
		return false
	end
	local n, bossHunting = huntersOf(player)
	local cap = Config.Combat.maxHunters + (if isBoss and not bossHunting then 1 else 0)
	return n < cap
end

-- Nachschub erscheint weit weg von allen Spielern (nie direkt neben dir nach einem Sieg)
local function spawnPoint(planet: any): Vector3
	local roots = {}
	for _, p in playersOn(planet) do
		local r = rootOf(p)
		if r then
			table.insert(roots, r.Position)
		end
	end
	local best, bestD = planet.center, -1
	for _ = 1, 30 do
		local p = randomPoint(planet, 40)
		local d = math.huge
		for _, rp in roots do
			d = math.min(d, flatDist(p, rp))
		end
		if d >= Config.Combat.spawnAway then
			return p
		end
		if d > bestD then
			best, bestD = p, d
		end
	end
	return best
end

local function cameraOf(data: any): any
	return Cameras.ById[data.equippedCamera] or Cameras.ById[Cameras.Default]
end

local function aimDir(player: Player, root: BasePart): Vector3
	local a = aims[player]
	if a and os.clock() - a.t < 1.5 then
		return a.dir
	end
	return root.CFrame.LookVector
end

----------------------------------------------------------------------
-- Aufbau
----------------------------------------------------------------------
local function addPresence(model: Model, def: Config.EnemyDef)
	local fx = Config.RarityFx[def.rarity] or 0
	local root = model.PrimaryPart :: BasePart
	if fx >= 2 then
		local light = Instance.new("PointLight")
		light.Color = Config.RarityColors[def.rarity]
		light.Range = 10
		light.Brightness = 0.6
		light.Shadows = false
		light.Parent = root
	end
	if fx >= 3 or def.boss then
		-- Nebelschleier um große Monster
		local mist = Instance.new("ParticleEmitter")
		mist.Texture = "rbxasset://textures/particles/smoke_main.dds"
		mist.Color = ColorSequence.new(Color3.fromRGB(20, 18, 26))
		mist.Size = NumberSequence.new(3, 7)
		mist.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.3, 0.7), NumberSequenceKeypoint.new(1, 1) })
		mist.Rate = 4
		mist.Lifetime = NumberRange.new(2, 3)
		mist.Speed = NumberRange.new(0.5, 1.5)
		mist.SpreadAngle = Vector2.new(180, 30)
		mist.Parent = root
	end
end

-- Lebensbalken (und bei Elite/Wächter ein Namensschild mit Aura)
local function ensureBar(enemy: Enemy): Frame
	if enemy.bar and enemy.bar.Parent then
		return enemy.bar
	end
	local root = enemy.model.PrimaryPart :: BasePart
	local gui = Instance.new("BillboardGui")
	gui.Name = "HpBar"
	gui.Size = UDim2.fromScale(math.clamp(enemy.height * 0.6, 4, 9), 1.1)
	gui.StudsOffset = Vector3.new(0, enemy.height * 0.5 + 1.6, 0)
	gui.MaxDistance = 110
	gui.LightInfluence = 0
	local bg = Instance.new("Frame")
	bg.AnchorPoint = Vector2.new(0.5, 1)
	bg.Position = UDim2.fromScale(0.5, 1)
	bg.Size = UDim2.fromScale(1, 0.32)
	bg.BackgroundColor3 = Color3.fromRGB(12, 8, 14)
	bg.BorderSizePixel = 0
	bg.Parent = gui
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(math.clamp(enemy.hp / enemy.maxHp, 0, 1), 1)
	fill.BackgroundColor3 = if enemy.isBoss then Color3.fromRGB(235, 64, 82) elseif enemy.elite then Color3.fromRGB(190, 110, 255) else Color3.fromRGB(230, 200, 120)
	fill.BorderSizePixel = 0
	fill.Parent = bg
	if enemy.isBoss or enemy.elite then
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Size = UDim2.fromScale(1, 0.62)
		label.Font = Enum.Font.Fantasy
		label.TextScaled = true
		label.TextStrokeTransparency = 0.2
		label.TextColor3 = fill.BackgroundColor3
		label.Text = (if enemy.isBoss then "☠ " else "★ ELITE · ") .. enemy.def.name
		label.Parent = gui
	end
	gui.Parent = root
	enemy.bar = fill
	return fill
end

local function addAura(model: Model, color: Color3)
	local h = Instance.new("Highlight")
	h.Name = "Aura"
	h.FillColor = color
	h.FillTransparency = 0.82
	h.OutlineColor = color
	h.OutlineTransparency = 0.15
	h.DepthMode = Enum.HighlightDepthMode.Occluded
	h.Parent = model
	local root = model.PrimaryPart :: BasePart
	local motes = Instance.new("ParticleEmitter")
	motes.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	motes.Color = ColorSequence.new(color)
	motes.LightEmission = 1
	motes.Size = NumberSequence.new(0.5, 0)
	motes.Rate = 14
	motes.Lifetime = NumberRange.new(1, 1.8)
	motes.Speed = NumberRange.new(1, 3)
	motes.SpreadAngle = Vector2.new(180, 180)
	motes.Acceleration = Vector3.new(0, 2, 0)
	motes.Parent = root
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 16
	light.Brightness = 1.2
	light.Shadows = false
	light.Parent = root
end

local function spawnEnemy(planet: any, id: string, isBoss: boolean, at: Vector3?, isAmbush: boolean?, isEvent: boolean?): Enemy
	local def = Config.Enemies[id]
	local elite = not isBoss and not def.boss and rng:NextNumber() < Config.Combat.eliteChance
	local scale = if elite then def.scale * 1.15 else def.scale
	local model = Models.Build(id, scale)
	-- in den Höhlen: niemand ist so groß wie der Raum (Bosse höchstens halb so hoch wie die Höhle)
	if planet.mine and planet.ceiling then
		local cap = (planet.ceiling - planet.center.Y) * (if isBoss or def.boss then Config.Mine.bossHeight else Config.Mine.enemyHeight)
		local h = model:GetAttribute("Height") or 6
		if h > cap then
			model:Destroy()
			model = Models.Build(id, scale * cap / h)
		end
	end
	-- Mutation: Glück-Boost eines Spielers im Gebiet oder das Schwarze Loch verdoppeln die Chance
	local luck = if workspace:GetAttribute("BlackHoleActive") then 2 else 1
	for _, p in playersOn(planet) do
		if ctx.HasBoost(p, "luck") then
			luck *= 2
			break
		end
	end
	local mut = Config.RollMutation(function()
		return rng:NextNumber()
	end, luck)
	Models.ApplyMutation(model, mut)
	local pos = keepOutOfLight(planet, clampToArea(planet, at or spawnPoint(planet)))
	local yaw = CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0)
	model:PivotTo(CFrame.new(pos) * yaw)
	nextUid += 1
	local enemy: Enemy = {
		uid = nextUid,
		id = id,
		def = def,
		model = model,
		planet = planet,
		pos = pos,
		yaw = yaw,
		home = pos,
		wander = nil,
		state = "idle",
		stunUntil = 0,
		hunter = nil,
		isBoss = isBoss,
		isEvent = isEvent == true,
		isAmbush = isAmbush == true,
		isVoid = id == Config.BlackHole.creature,
		bornAt = os.clock(),
		height = model:GetAttribute("Height") or 6,
		phase = rng:NextNumber(0, 10),
		lungeUntil = 0,
		nextLunge = 0,
		attackPhase = nil,
		attackUntil = 0,
		strikeTo = nil,
		dead = false,
		hp = Config.EnemyHp(id, elite),
		maxHp = Config.EnemyHp(id, elite),
		elite = elite,
		mut = mut,
		nextHit = 0,
		lightSince = 0,
		bar = nil,
	}
	model:SetAttribute("Uid", enemy.uid)
	model:SetAttribute("EnemyId", id)
	model:SetAttribute("Boss", isBoss)
	model:SetAttribute("State", "idle")
	model:SetAttribute("Planet", planet.index)
	model:SetAttribute("Elite", elite)
	addPresence(model, def)
	if isBoss or def.boss then
		addAura(model, Color3.fromRGB(235, 50, 70))
	elseif elite then
		addAura(model, Color3.fromRGB(180, 90, 255))
	end
	model.Parent = folder
	if isBoss or elite then
		ensureBar(enemy)
	end
	table.insert(enemies, enemy)
	byUid[enemy.uid] = enemy
	return enemy
end

local function setState(enemy: Enemy, state: string)
	if state ~= "hunt" then
		enemy.attackPhase = nil
	end
	enemy.state = state
	enemy.model:SetAttribute("State", state)
	enemy.model:SetAttribute("Hunter", if enemy.hunter then enemy.hunter.UserId else 0)
end

local function despawn(enemy: Enemy, vanish: boolean)
	if enemy.dead then
		return
	end
	enemy.dead = true
	byUid[enemy.uid] = nil
	local i = table.find(enemies, enemy)
	if i then
		table.remove(enemies, i)
	end
	if vanish then
		ctx.FX(enemy.pos, { kind = "vanish", at = enemy.pos + Vector3.new(0, enemy.height * 0.5, 0), size = enemy.height })
	end
	if enemy.isBoss and not enemy.isEvent then
		bossAlive[enemy.planet.index] = false
		bossNextSpawn[enemy.planet.index] = os.clock() + Config.BossRespawnSeconds
	elseif enemy.isEvent then
		eventBossAlive = false
	end
	enemy.model:Destroy()
end

-- normales Monster der Dimension, mit kleiner Chance auf eine Secret-Variante (Glück-Boost verdoppelt sie)
local function rollPlanetEnemy(planet: any): string
	local secrets = planet.def.secrets
	if secrets then
		local mult = if workspace:GetAttribute("BlackHoleActive") then Config.BlackHole.secretMult else 1
		for _, s in secrets do
			if rng:NextNumber() < s.chance * mult then
				return s.id
			end
		end
	end
	return planet.def.enemies[rng:NextInteger(1, #planet.def.enemies)]
end

----------------------------------------------------------------------
-- Gefangen / Gerettet
----------------------------------------------------------------------
local function releaseHunters(player: Player, stun: number)
	local now = os.clock()
	for _, enemy in enemies do
		if enemy.hunter == player then
			enemy.hunter = nil
			enemy.stunUntil = now + stun
			setState(enemy, "idle")
			enemy.wander = enemy.home
		end
	end
end

local function catchPlayer(player: Player, enemy: Enemy)
	if catching[player] then
		return
	end
	catching[player] = true
	local data = ctx.Data.Get(player)
	local lost = carried[player] and #carried[player] or 0
	carried[player] = {}
	player:SetAttribute("Carried", 0)
	releaseHunters(player, 3)
	calmUntil[player] = os.clock() + 10
	if data then
		data.stats.caught = (data.stats.caught or 0) + 1
	end
	local planet = enemy.planet
	ctx.Remotes.FX:FireClient(player, { kind = "jumpscare", id = enemy.id, lost = lost })
	ctx.Sound(player, "scream")
	local root = rootOf(player)
	if root and planet.mine then
		ctx.Mine.OnKnockout(player, root.CFrame)
	end
	if root then
		root.Anchored = true
	end
	task.delay(1.6, function()
		catching[player] = nil
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.Health > 0 then
			humanoid.Health = humanoid.MaxHealth
		end
		local r = rootOf(player)
		if r then
			r.Anchored = false
			local land = if planet.index == 0 then ctx.World.hubSpawn else planet.landing
			r.Parent:PivotTo(land)
			r.AssemblyLinearVelocity = Vector3.zero
		end
		if lost > 0 then
			ctx.Notify(player, string.format("%s hat dich umgehauen. %d Foto%s verloren. Tipp: Rüstung aus der Schmiede hält mehr aus.", enemy.def.name, lost, if lost == 1 then "" else "s"), Color3.fromRGB(230, 110, 110))
		else
			ctx.Notify(player, enemy.def.name .. " hat dich umgehauen. Schmiede eine Rüstung – sie fängt Treffer ab.", Color3.fromRGB(230, 110, 110))
		end
	end)
	ctx.MarkDirty(player)
end

-- Beute: die Geisterlinse vom Dunklen Weihnachtsmann (beim Einfangen oder Besiegen)
local function dropCamera(player: Player, data: any, id: string)
	if id ~= "dark_santa" then
		return
	end
	for _, cam in Cameras.List do
		if cam.source == "drop" and not data.cameras[cam.id] then
			data.cameras[cam.id] = true
			ctx.Remotes.Reward:FireClient(player, { kind = "camera", id = cam.id })
			ctx.Notify(player, "Beute: " .. cam.name .. "! Du findest sie unter „Ausrüstung“.", cam.color)
		end
	end
end

-- Spieler nimmt Schaden. Rüstung fängt einen Teil ab. Bei 0 Leben: umgehauen (kein Tod, kein Blut).
local function hitPlayer(player: Player, enemy: Enemy)
	local data = ctx.Data.Get(player)
	local root, humanoid = rootOf(player)
	if not data or not root or not humanoid or catching[player] then
		return
	end
	-- Trifft dich ein Monster, dessen Foto du trägst, zerreißt es das Foto
	local list = carried[player]
	if list then
		for i, c in list do
			if c.enemy == enemy then
				table.remove(list, i)
				player:SetAttribute("Carried", #list)
				enemy.hunter = nil
				enemy.stunUntil = os.clock() + 2
				setState(enemy, "stunned")
				ctx.Remotes.FX:FireClient(player, { kind = "torn", id = enemy.id })
				ctx.Notify(player, enemy.def.name .. " hat dir das Foto entrissen! Schneller zum Lichtkreis – oder Laufschuhe kaufen.", Color3.fromRGB(230, 120, 110))
				ctx.MarkDirty(player)
				return
			end
		end
	end
	local armor = Config.ArmorById[data.equippedArmor]
	local dmg = Config.EnemyDamage(enemy.id, enemy.elite) * Config.Combat.damageMult * (1 - (if armor then armor.defense else 0))
	calmUntil[player] = math.max(calmUntil[player] or 0, os.clock() + Config.Combat.calmAfterHit)
	if humanoid.Health - dmg <= 1 then
		catchPlayer(player, enemy)
		return
	end
	humanoid.Health -= dmg
	ctx.Remotes.FX:FireClient(player, { kind = "hurt", amount = math.floor(dmg + 0.5), id = enemy.id, uid = enemy.uid })
	ctx.Sound(player, "hurt")
end

local function killEnemy(enemy: Enemy, player: Player)
	local data = ctx.Data.Get(player)
	local def = enemy.def
	local C = Config.Combat
	local at = enemy.pos + Vector3.new(0, enemy.height * 0.5, 0)
	-- mitgetragene Fotos dieses Monsters verblassen
	for p, list in carried do
		for i = #list, 1, -1 do
			if list[i].enemy == enemy then
				table.remove(list, i)
				p:SetAttribute("Carried", #list)
				if p ~= player then
					ctx.Notify(p, "Dein Foto von " .. def.name .. " ist verblasst – jemand hat es besiegt.", Color3.fromRGB(200, 160, 160))
				end
				ctx.MarkDirty(p)
			end
		end
	end
	despawn(enemy, false)
	calmUntil[player] = os.clock() + Config.Combat.calmAfterKill
	-- die anderen Monster in der Nähe weichen kurz zurück statt sofort nachzusetzen
	for _, other in enemies do
		if other.planet == enemy.planet and other.state == "idle" and flatDist(other.pos, enemy.pos) < 30 then
			local away = (other.pos - enemy.pos) * FLAT
			other.wander = keepOutOfLight(other.planet, clampToArea(other.planet, other.pos + (if away.Magnitude > 0.1 then away.Unit else Vector3.xAxis) * 18))
		end
	end
	ctx.FX(at, { kind = "kill", at = at, size = enemy.height, color = if enemy.isBoss then Color3.fromRGB(235, 64, 82) elseif enemy.elite then Color3.fromRGB(180, 90, 255) else Config.RarityColors[def.rarity] }, nil, 250)
	if not data then
		return
	end
	local mult = (if enemy.isBoss then C.bossReward else 1) * (if enemy.elite then C.eliteReward else 1) * math.sqrt(Config.MutationMult(enemy.mut))
	local coins = ctx.AddCoins(player, math.max(1, math.floor(def.coins * C.coinShare * mult)), true)
	local xp = math.floor((C.killXp[def.rarity] or 10) * mult)
	ctx.Progress.AddXp(player, xp)
	local trophy = def.trophy
	local trophyN = 0
	if trophy and (enemy.isBoss or enemy.elite or rng:NextNumber() < C.trophyChance) then
		trophyN = if enemy.isBoss then 2 elseif enemy.elite then 2 else 1
		data.trophies[trophy] = (data.trophies[trophy] or 0) + trophyN
	end
	local shards = 0
	if enemy.isBoss then
		shards = rng:NextInteger(2, 5)
	elseif rng:NextNumber() < (C.shardChance[def.rarity] or 0.05) * (if enemy.elite then 3 else 1) then
		shards = if enemy.elite then 2 else 1
	end
	if shards > 0 then
		data.ores.shard = (data.ores.shard or 0) + shards
	end
	data.discovered[enemy.id] = true
	data.stats.kills = (data.stats.kills or 0) + 1
	ctx.Progress.Track(player, "kill", enemy.id, 1)
	if enemy.elite then
		data.stats.elites = (data.stats.elites or 0) + 1
		ctx.Progress.Track(player, "elite", enemy.id, 1)
	end
	if enemy.isBoss then
		data.defeated[enemy.id] = (data.defeated[enemy.id] or 0) + 1
		data.stats.bossKills = (data.stats.bossKills or 0) + 1
		ctx.Progress.Track(player, "boss", enemy.id, 1)
		for _, p in playersOn(enemy.planet) do
			ctx.Remotes.Banner:FireClient(p, string.upper(def.name) .. " IST BESIEGT", Color3.fromRGB(230, 200, 120))
		end
	end
	if enemy.isEvent then
		local event = ctx.Events.Current()
		if event and event.bossEgg then
			ctx.Progress.Grant(player, { eggs = { [event.bossEgg] = 1 } }, event.name)
		end
	end
	dropCamera(player, data, enemy.id)
	if enemy.isBoss then
		ctx.Boxes.Drop(player, "boss", def.name .. " besiegt")
		if enemy.planet.mine then
			ctx.Boxes.Drop(player, "bossMine", "Wächter der Tiefe")
		end
	elseif enemy.elite then
		ctx.Boxes.Drop(player, "elite", "Elite besiegt")
	else
		ctx.Boxes.Drop(player, "kill", def.name .. " besiegt")
	end
	ctx.Remotes.Reward:FireClient(player, { kind = "kill", id = enemy.id, mut = enemy.mut, coins = coins, xp = xp, trophy = trophy, trophyN = trophyN, shards = shards, elite = enemy.elite, boss = enemy.isBoss })
	ctx.Sound(player, "kill")
	ctx.MarkDirty(player)
end

local function damageEnemy(enemy: Enemy, amount: number, player: Player)
	if enemy.dead then
		return
	end
	enemy.hp -= amount
	local fill = ensureBar(enemy)
	fill.Size = UDim2.fromScale(math.clamp(enemy.hp / enemy.maxHp, 0, 1), 1)
	ctx.Popup(player, enemy.pos + Vector3.new(0, enemy.height + 1, 0), "-" .. math.floor(amount + 0.5), Color3.fromRGB(255, 220, 150), amount >= enemy.maxHp * 0.25)
	if enemy.hp <= 0 then
		killEnemy(enemy, player)
		return
	end
	if enemy.state == "idle" then
		enemy.hunter = player
		setState(enemy, "hunt")
	end
end

-- Angriff mit der ausgerüsteten Waffe (Main prüft Abklingzeit und Richtung)
function EnemyService.Attack(player: Player, weapon: Config.WeaponDef, dir: Vector3): number
	local data = ctx.Data.Get(player)
	local root = rootOf(player)
	local planet = planetOf(player)
	if not data or not root or not planet or catching[player] then
		return 0
	end
	local flat = dir * FLAT
	flat = if flat.Magnitude > 0.05 then flat.Unit else (root.CFrame.LookVector * FLAT).Unit
	local damage = weapon.damage * (1 + (data.level - 1) * 0.02)
	local hits: { Enemy } = {}
	local targetPos: Vector3? = nil
	if weapon.kind == "ranged" then
		local head = root.Position + Vector3.new(0, 1.5, 0)
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		local exclude: { Instance } = { folder }
		for _, p in Players:GetPlayers() do
			if p.Character then
				table.insert(exclude, p.Character)
			end
		end
		params.FilterDescendantsInstances = exclude
		local best, bestScore = nil, -math.huge
		for _, enemy in enemies do
			if enemy.planet ~= planet or enemy.dead then
				continue
			end
			local center = enemy.pos + Vector3.new(0, enemy.height * 0.5, 0)
			local to = center - head
			local dist = to.Magnitude
			if dist > weapon.range + enemy.height * 0.3 then
				continue
			end
			local d = flat:Dot((to * FLAT).Unit)
			if d < weapon.arc then
				continue
			end
			local hit = workspace:Raycast(head, to, params)
			if hit and (hit.Position - head).Magnitude < dist - enemy.height * 0.4 - 1 then
				continue
			end
			local score = d * 2 - dist / weapon.range
			if score > bestScore then
				best, bestScore = enemy, score
			end
		end
		if best then
			targetPos = best.pos + Vector3.new(0, best.height * 0.5, 0)
			table.insert(hits, best)
			if weapon.splash then
				for _, enemy in enemies do
					if enemy ~= best and enemy.planet == planet and not enemy.dead and flatDist(enemy.pos, best.pos) <= weapon.splash then
						table.insert(hits, enemy)
					end
				end
			end
		end
	else
		for _, enemy in enemies do
			if enemy.planet ~= planet or enemy.dead or math.abs(enemy.pos.Y - (root.Position.Y - 3)) > enemy.height + 6 then
				continue
			end
			local to = (enemy.pos - root.Position) * FLAT
			local reach = to.Magnitude - enemy.height * 0.25
			if reach <= weapon.range and (to.Magnitude < 3 or flat:Dot(to.Unit) >= weapon.arc) then
				table.insert(hits, enemy)
			end
		end
	end
	ctx.FX(root.Position, { kind = "swing", at = root.Position, dir = flat, weapon = weapon.id, color = weapon.color, target = targetPos, owner = player.UserId, ranged = weapon.kind == "ranged" }, nil, 160)
	for _, enemy in hits do
		damageEnemy(enemy, damage, player)
	end
	return #hits
end

function EnemyService.Bank(player: Player)
	local list = carried[player]
	local data = ctx.Data.Get(player)
	if not list or #list == 0 or not data then
		return
	end
	carried[player] = {}
	player:SetAttribute("Carried", 0)
	local results = {}
	local totalCoins = 0
	for _, c in list do
		local def = Config.Enemies[c.id]
		local isNew = (data.monsters[c.id] or 0) == 0
		data.monsters[c.id] = (data.monsters[c.id] or 0) + 1
		if c.mut then
			local bucket = data.mutants[c.id] or {}
			data.mutants[c.id] = bucket
			bucket[c.mut] = (bucket[c.mut] or 0) + 1
			ctx.Progress.Track(player, "mutant", c.mut, 1)
		end
		data.discovered[c.id] = true
		data.totalCaptured += 1
		local coins = math.floor(def.coins * Config.MutationMult(c.mut))
		totalCoins += ctx.AddCoins(player, coins, true)
		ctx.Progress.AddXp(player, if c.boss then Config.Xp.boss else Config.Xp.photo)
		ctx.Progress.Track(player, "photo", c.id, 1)
		if c.boss then
			data.stats.bossKills = (data.stats.bossKills or 0) + 1
			ctx.Progress.Track(player, "boss", c.id, 1)
		end
		if c.event then
			local event = ctx.Events.Current()
			if event and event.bossEgg then
				ctx.Progress.Grant(player, { eggs = { [event.bossEgg] = 1 } }, event.name)
			end
		end
		dropCamera(player, data, c.id)
		table.insert(results, { id = c.id, new = isNew, coins = coins, mut = c.mut })
		despawn(c.enemy, true)
	end
	data.stats.escapes = (data.stats.escapes or 0) + 1
	releaseHunters(player, 0)
	ctx.Remotes.Capture:FireClient(player, { kind = "bank", list = results, coins = totalCoins })
	ctx.Sound(player, "bank")
	ctx.Bases.Refresh(player)
	ctx.UpdateLeaderstats(player)
	ctx.MarkDirty(player)
end

function EnemyService.IsCarrying(player: Player): boolean
	return carried[player] ~= nil and #carried[player] > 0
end

function EnemyService.CarryState(player: Player): any
	local data = ctx.Data.Get(player)
	local list = {}
	for _, c in (carried[player] or {}) :: { Carried } do
		table.insert(list, c.id)
	end
	return {
		list = list,
		max = if data then Config.Carry(data.upgrades.film or 0) + (if ctx.Monetization.HasPass(player, "ExtraFilm") then 1 else 0) else 2,
		emergency = math.max(0, (emergencyReady[player] or 0) - os.clock()),
	}
end

----------------------------------------------------------------------
-- Fotografieren (Remotes aus Main)
----------------------------------------------------------------------
function EnemyService.Aim(player: Player, dir: Vector3)
	aims[player] = { dir = dir.Unit, t = os.clock() }
end


-- bestes Ziel im Sucher (dieselbe Regel nutzt der Client für die Anzeige)
local function findTarget(player: Player, root: BasePart, dir: Vector3, range: number): Enemy?
	local planet = planetOf(player)
	if not planet then
		return nil
	end
	local head = root.Position + Vector3.new(0, 1.5, 0)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local exclude: { Instance } = { folder }
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(exclude, p.Character)
		end
	end
	params.FilterDescendantsInstances = exclude
	local best, bestScore = nil, -1
	for _, enemy in enemies do
		if enemy.planet ~= planet or enemy.state ~= "idle" or enemy.dead then
			continue
		end
		local center = enemy.pos + Vector3.new(0, enemy.height * 0.55, 0)
		local to = center - head
		local dist = to.Magnitude
		if dist > range + enemy.height * 0.3 then
			continue
		end
		local dot = dir:Dot(to.Unit)
		if dot < P.coneDot then
			continue
		end
		local hit = workspace:Raycast(head, to, params)
		if hit and (hit.Position - head).Magnitude < dist - enemy.height * 0.4 - 1 then
			continue
		end
		local score = dot - dist / (range * 4)
		if score > bestScore then
			best, bestScore = enemy, score
		end
	end
	return best
end

-- Scharfstellen: ab Rare bemerkt das Monster den Sucher nach kurzer Zeit und greift an.
-- Wer fotografieren will, muss also schnell sein – oder es vorher mit dem Notblitz lähmen.
function EnemyService.Focus(player: Player, on: boolean)
	if not on then
		focusStart[player] = nil
		return
	end
	local started = os.clock()
	focusStart[player] = started
	task.delay(P.noticeDelay, function()
		if focusStart[player] ~= started or catching[player] then
			return
		end
		local data = ctx.Data.Get(player)
		local root = rootOf(player)
		local planet = planetOf(player)
		if not data or not root or not planet or inLight(planet, root.Position) then
			return
		end
		local range = Config.PhotoRange(data.upgrades.flash or 0, cameraOf(data).range)
		local target = findTarget(player, root, aimDir(player, root), range)
		if not target or target.dead or target.state ~= "idle" or target.hunter then
			return
		end
		if (Config.RarityOrder[target.def.rarity] or 1) < 3 and not target.isBoss and not target.elite then
			return
		end
		if not mayAggro(player, target.isBoss) then
			return
		end
		target.hunter = player
		setState(target, "hunt")
		ctx.Remotes.FX:FireClient(player, { kind = "noticed", uid = target.uid, id = target.id, boss = target.isBoss })
	end)
end

function EnemyService.Photo(player: Player, dir: Vector3, uid: number?)
	local data = ctx.Data.Get(player)
	local root = rootOf(player)
	local now = os.clock()
	if not data or not root or catching[player] then
		return
	end
	if (lastPhoto[player] or 0) > now then
		return
	end
	lastPhoto[player] = now + 0.6
	local planet = planetOf(player)
	if not planet then
		return
	end
	if inLight(planet, root.Position) then
		ctx.Notify(player, "Im Lichtkreis ist dein Blitz zu schwach. Trau dich hinaus.", Color3.fromRGB(230, 200, 140))
		return
	end
	local list = carried[player] or {}
	carried[player] = list
	local max = Config.Carry(data.upgrades.film or 0) + (if ctx.Monetization.HasPass(player, "ExtraFilm") then 1 else 0)
	if #list >= max then
		ctx.Notify(player, string.format("Dein Film ist voll (%d/%d). Bring die Fotos erst in den Lichtkreis.", #list, max), Color3.fromRGB(230, 170, 120))
		return
	end
	local cam = cameraOf(data)
	local range = Config.PhotoRange(data.upgrades.flash or 0, cam.range)
	local target = findTarget(player, root, dir.Unit, range)
	-- der Client darf sein Ziel nennen, aber der Server prüft es trotzdem
	if uid and byUid[uid] and target ~= byUid[uid] then
		local wanted = byUid[uid]
		local again = findTarget(player, root, (wanted.pos + Vector3.new(0, wanted.height * 0.55, 0) - root.Position).Unit, range)
		if again == wanted and dir.Unit:Dot((wanted.pos - root.Position).Unit) > P.coneDot - 0.1 then
			target = wanted
		end
	end
	if not target then
		return
	end
	local needLevel = Config.CaptureLevel(target.id)
	if data.level < needLevel then
		focusStart[player] = nil
		ctx.Notify(player, string.format("%s ist zu stark für deinen Film: Einfangen ab Level %d (du bist Level %d). Besiegen geht immer – das gibt XP!", target.def.name, needLevel, data.level), Color3.fromRGB(230, 170, 120))
		return
	end
	local need = Config.FocusTime(target.id, data.upgrades.lens or 0, cam.focus)
	local started = focusStart[player]
	if not started or now - started < need * 0.8 - 0.2 then
		return
	end
	focusStart[player] = nil

	-- Blitz! Das Monster ist geblendet – und danach auf der Jagd.
	target.hunter = player
	target.stunUntil = now + Config.StunTime(data.upgrades.flash or 0, cam.flash)
	setState(target, "stunned")
	table.insert(list, { uid = target.uid, id = target.id, enemy = target, boss = target.isBoss, event = target.isEvent, mut = target.mut })
	player:SetAttribute("Carried", #list)
	data.totalPhotos = (data.totalPhotos or 0) + 1
	ctx.FX(root.Position, { kind = "flash", at = root.Position + Vector3.new(0, 1.5, 0), target = target.pos + Vector3.new(0, target.height * 0.55, 0), color = cam.color, owner = player.UserId }, nil, 200)
	ctx.Remotes.Capture:FireClient(player, { kind = "snap", id = target.id, mut = target.mut, uid = target.uid, carried = #list, max = max, stun = target.stunUntil - now, boss = target.isBoss })
	ctx.Sound(player, "shutter")
	ctx.Progress.Track(player, "snap", target.id, 1)
	ctx.MarkDirty(player)
end

function EnemyService.Emergency(player: Player)
	local data = ctx.Data.Get(player)
	local root = rootOf(player)
	local now = os.clock()
	if not data or not root or (emergencyReady[player] or 0) > now then
		return
	end
	emergencyReady[player] = now + P.emergencyCooldown
	local cam = cameraOf(data)
	local n = 0
	for _, enemy in enemies do
		if flatDist(enemy.pos, root.Position) <= P.emergencyRange and (enemy.hunter == player or enemy.state == "idle") then
			enemy.stunUntil = math.max(enemy.stunUntil, now + P.emergencyStun * cam.flash)
			if (enemy.state :: string) == "hunt" then
				setState(enemy, "stunned")
			end
			n += 1
		end
	end
	ctx.FX(root.Position, { kind = "emergency", at = root.Position + Vector3.new(0, 2, 0), color = cam.color }, nil, 200)
	ctx.Sound(player, "flash")
	ctx.Remotes.AbilityState:FireClient(player, P.emergencyCooldown)
	if n == 0 then
		ctx.Notify(player, "Notblitz verpufft – nichts in der Nähe.", Color3.fromRGB(180, 180, 200))
	end
end

----------------------------------------------------------------------
-- KI
----------------------------------------------------------------------
local function animate(enemy: Enemy, moving: boolean, now: number)
	local def = enemy.def
	-- Persönliche Bewegung je Kreaturtyp (Silhouette in Bewegung = Wiedererkennung)
	local t = now + enemy.phase
	local bob = if moving then math.abs(math.sin(t * 8)) * 0.6 else math.sin(t * 2) * 0.1
	local tilt = CFrame.identity
	local style = def.style
	if style == "wraith" then
		-- schwebt und wogt wie Nebel
		bob += 1.2 + math.sin(t * 2) * 0.6
		tilt = CFrame.Angles(math.sin(t * 1.3) * 0.08, 0, math.sin(t * 1.7) * 0.1)
	elseif style == "witch" then
		-- gleitet knapp über dem Boden
		bob += 0.8 + math.sin(t * 1.6) * 0.4
		tilt = CFrame.Angles(if moving then -0.18 else 0, 0, math.sin(t * 1.2) * 0.06)
	elseif style == "snowman" then
		-- schwerfälliges Wanken
		tilt = CFrame.Angles(0, 0, math.sin(t * (if moving then 6 else 1.4)) * (if moving then 0.12 else 0.05))
	elseif style == "krampus" or style == "perchta" then
		-- lauerndes, schweres Atmen; beim Laufen nach vorn gebeugt
		tilt = CFrame.Angles(if moving then -0.16 else math.sin(t * 1.1) * 0.04, math.sin(t * 0.7) * 0.06, 0)
	elseif style == "elf" then
		-- zappelig und unruhig
		tilt = CFrame.Angles(0, math.sin(t * 5) * 0.15, math.sin(t * 9) * 0.05)
	elseif style == "nutcracker" then
		-- steifer Marsch: ruckartiges Kippen
		tilt = CFrame.Angles(0, 0, (if math.sin(t * 6) > 0 then 1 else -1) * (if moving then 0.08 else 0.02))
	elseif style == "reindeer" then
		-- witterndes Kopfnicken
		tilt = CFrame.Angles(math.sin(t * 2.4) * (if moving then 0.1 else 0.05), 0, 0)
	elseif style == "santa" then
		-- bedrohliches, langsames Schwanken des Endbosses
		tilt = CFrame.Angles(0, math.sin(t * 0.6) * 0.08, math.sin(t * 0.9) * 0.04)
	elseif style == "bauble" then
		-- krabbelt hektisch, klappert mit dem Maul
		bob += if moving then math.abs(math.sin(t * 14)) * 0.35 else 0
		tilt = CFrame.Angles(math.sin(t * 7) * 0.08, math.sin(t * 3) * 0.2, 0)
	elseif style == "rotten" then
		-- schlurfender, schiefer Gang
		tilt = CFrame.Angles(if moving then -0.1 else 0, math.sin(t * 0.8) * 0.1, math.sin(t * (if moving then 3 else 0.9)) * 0.12)
	elseif style == "worm" then
		-- bäumt sich langsam auf und schwankt wie eine Schlange
		tilt = CFrame.Angles(math.sin(t * 0.9) * 0.08 + (if moving then -0.1 else 0), math.sin(t * 0.6) * 0.15, math.sin(t * 1.3) * 0.06)
		bob += math.sin(t * 1.1) * 0.4 - 0.4
	elseif style == "gingerbread" then
		-- hüpfender, krümeliger Gang
		bob += if moving then math.abs(math.sin(t * 10)) * 0.5 else 0
	end
	if enemy.attackPhase == "windup" then
		-- holt aus: richtet sich auf, lehnt sich zurück, zittert vor Wut
		tilt = tilt * CFrame.Angles(0.32 + math.sin(now * 45) * 0.04, 0, math.sin(now * 37) * 0.04)
		bob += 0.5
	elseif enemy.attackPhase == "strike" then
		-- springt nach vorn
		tilt = tilt * CFrame.Angles(-0.55, 0, 0)
		bob += 1.2
	elseif enemy.state == "stunned" then
		tilt = tilt * CFrame.Angles(math.sin(now * 31) * 0.05, math.sin(now * 23) * 0.12, 0)
	elseif enemy.state == "hunt" then
		tilt = tilt * CFrame.Angles(-0.2, 0, 0)
	end
	enemy.model:PivotTo(CFrame.new(enemy.pos + Vector3.new(0, bob, 0)) * enemy.yaw * tilt)
end

local function face(enemy: Enemy, toward: Vector3, dt: number, rate: number)
	local d = (toward - enemy.pos) * FLAT
	if d.Magnitude > 0.1 then
		local want = CFrame.lookAt(Vector3.zero, d.Unit).Rotation
		enemy.yaw = enemy.yaw:Lerp(want, math.clamp(dt * rate, 0, 1))
	end
end

local function moveToward(enemy: Enemy, goal: Vector3, speed: number, dt: number): boolean
	local delta = (goal - enemy.pos) * FLAT
	if delta.Magnitude < 0.4 then
		return false
	end
	local step = math.min(delta.Magnitude, speed * dt)
	local p = enemy.pos + delta.Unit * step
	p = keepOutOfLight(enemy.planet, clampToArea(enemy.planet, p))
	enemy.pos = Vector3.new(p.X, enemy.planet.center.Y, p.Z)
	return true
end

local function updateEnemy(enemy: Enemy, players: { Player }, dt: number, now: number)
	local def = enemy.def
	local planet = enemy.planet
	local moving = false

	if enemy.state == "stunned" then
		if now >= enemy.stunUntil then
			if enemy.hunter then
				setState(enemy, "hunt")
				ctx.Remotes.FX:FireClient(enemy.hunter, { kind = "hunt", uid = enemy.uid, id = enemy.id, boss = enemy.isBoss })
			else
				setState(enemy, "idle")
			end
		end
		animate(enemy, false, now)
		return
	end

	if enemy.state == "hunt" then
		local hunter = enemy.hunter
		local root: BasePart?, humanoid: Humanoid? = nil, nil
		if hunter then
			root, humanoid = rootOf(hunter)
		end
		if not hunter or not root or not humanoid or planetOf(hunter) ~= planet or catching[hunter] then
			enemy.hunter = nil
			setState(enemy, "idle")
			animate(enemy, false, now)
			return
		end
		local dist = flatDist(root.Position, enemy.pos)
		-- im Lichtkreis gibt es irgendwann auf; zu weit weg ebenso
		if inLight(planet, root.Position) then
			if enemy.lightSince == 0 then
				enemy.lightSince = now
			elseif now - enemy.lightSince > Config.Combat.giveUpInLight then
				enemy.hunter = nil
				enemy.lightSince = 0
				enemy.wander = enemy.home
				setState(enemy, "idle")
				animate(enemy, false, now)
				return
			end
		else
			enemy.lightSince = 0
		end
		if dist > 110 or math.abs(root.Position.Y - enemy.pos.Y) > 30 then
			enemy.hunter = nil
			setState(enemy, "idle")
			animate(enemy, false, now)
			return
		end
		local C = Config.Combat
		-- Angriff: Ausholen (sichtbar, man kann noch weglaufen) -> Sprung -> Treffer
		if enemy.attackPhase == "windup" then
			face(enemy, root.Position, dt, 14)
			if now >= enemy.attackUntil then
				enemy.attackPhase = "strike"
				enemy.attackUntil = now + C.strike
				local d = (root.Position - enemy.pos) * FLAT
				local len = math.min(d.Magnitude + 1.5, C.strikeRange + 3)
				local goal = enemy.pos + (if d.Magnitude > 0.1 then d.Unit else Vector3.zAxis) * len
				enemy.strikeTo = keepOutOfLight(planet, clampToArea(planet, goal))
				ctx.Remotes.FX:FireClient(hunter, { kind = "strike", uid = enemy.uid, id = enemy.id })
			end
			animate(enemy, false, now)
			return
		elseif enemy.attackPhase == "strike" then
			local goal = enemy.strikeTo or root.Position
			moveToward(enemy, goal, (C.strikeRange + 3) / C.strike, dt)
			if now >= enemy.attackUntil then
				enemy.attackPhase = nil
				enemy.nextHit = now + C.hitCooldown
				if flatDist(root.Position, enemy.pos) <= C.strikeReach + enemy.height * 0.12 and not inLight(planet, root.Position) then
					hitPlayer(hunter, enemy)
				else
					ctx.Remotes.FX:FireClient(hunter, { kind = "dodge", uid = enemy.uid })
				end
			end
			animate(enemy, true, now)
			return
		end
		local speed = humanoid.WalkSpeed * ((P.huntFactor[def.rarity] or 0.8) + (if enemy.isBoss then P.bossBonus else 0))
		moving = moveToward(enemy, root.Position, speed, dt)
		face(enemy, root.Position, dt, 12)
		if dist <= C.strikeRange + enemy.height * 0.1 and not inLight(planet, root.Position) and now >= enemy.nextHit then
			enemy.attackPhase = "windup"
			enemy.attackUntil = now + C.windup * (if enemy.isBoss then 1.3 else 1)
			ctx.Remotes.FX:FireClient(hunter, { kind = "windup", uid = enemy.uid, id = enemy.id, boss = enemy.isBoss })
		end
		animate(enemy, moving, now)
		return
	end

	-- Ruhe: beobachten, schleichen, wandern
	local nearest: Player? = nil
	local nearestRoot: BasePart? = nil
	local nearestDist = math.huge
	for _, player in players do
		local root = rootOf(player)
		if root then
			local d = flatDist(root.Position, enemy.pos)
			if d < nearestDist then
				nearest, nearestRoot, nearestDist = player, root, d
			end
		end
	end
	-- In der Mine, Elite-Monster und Wächter greifen von selbst an
	local aggro = if enemy.isBoss then Config.Combat.bossAggro elseif planet.mine then Config.Combat.aggroRange elseif enemy.elite then 12 else 0
	if nearest and nearestRoot and aggro > 0 and nearestDist < aggro and not inLight(planet, nearestRoot.Position) and now >= enemy.stunUntil and mayAggro(nearest, enemy.isBoss) then
		enemy.hunter = nearest
		setState(enemy, "hunt")
		ctx.Remotes.FX:FireClient(nearest, { kind = "aggro", uid = enemy.uid, id = enemy.id, boss = enemy.isBoss, elite = enemy.elite })
		animate(enemy, false, now)
		return
	end
	local creeper = enemy.isBoss or enemy.isVoid or (Config.RarityOrder[def.rarity] or 1) >= 3
	if nearest and nearestRoot and nearestDist < P.watchRange then
		face(enemy, nearestRoot.Position, dt, 3)
		if creeper and nearestDist < P.creepRange and nearestDist > 9 then
			local look = aimDir(nearest, nearestRoot)
			local toEnemy = ((enemy.pos - nearestRoot.Position) * FLAT).Unit
			local watched = (look * FLAT).Unit:Dot(toEnemy) > 0.35
			if not watched then
				-- es schleicht sich an, solange du nicht hinsiehst
				moving = moveToward(enemy, nearestRoot.Position, def.speed * P.creepFactor, dt)
				enemy.model:SetAttribute("Creeping", true)
			else
				enemy.model:SetAttribute("Creeping", false)
			end
		end
	else
		if enemy.isBoss and flatDist(enemy.pos, enemy.home) > 26 then
			enemy.wander = enemy.home
		end
		if not enemy.wander or flatDist(enemy.wander :: Vector3, enemy.pos) < 3 then
			local radius = if enemy.isBoss then 22 else 45
			local w = enemy.home + Vector3.new(rng:NextNumber(-radius, radius), 0, rng:NextNumber(-radius, radius))
			enemy.wander = keepOutOfLight(planet, clampToArea(planet, w))
		end
		moving = moveToward(enemy, enemy.wander :: Vector3, def.speed * 0.3, dt)
		if moving then
			face(enemy, enemy.wander :: Vector3, dt, 4)
		end
	end
	animate(enemy, moving, now)
end

----------------------------------------------------------------------
-- Kameras (Ausrüstung)
----------------------------------------------------------------------
function EnemyService.GiveCamera(player: Player)
	local data = ctx.Data.Get(player)
	local character = player.Character
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not data or not character or not backpack then
		return
	end
	for _, container in { character, backpack } do
		for _, tool in container:GetChildren() do
			if tool:IsA("Tool") and tool:GetAttribute("CameraId") then
				tool:Destroy()
			end
		end
	end
	if not Cameras.ById[data.equippedCamera] or not data.cameras[data.equippedCamera] then
		data.equippedCamera = Cameras.Default
	end
	local tool = Models.Camera(data.equippedCamera)
	tool.CanBeDropped = false
	tool.Parent = backpack
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid:EquipTool(tool)
	end
end

function EnemyService.BuyCamera(player: Player, id: any): (boolean, string)
	local data = ctx.Data.Get(player)
	local cam = type(id) == "string" and Cameras.ById[id]
	if not data or not cam then
		return false, "Ungültig"
	end
	if data.cameras[cam.id] then
		return EnemyService.EquipCamera(player, id)
	end
	if cam.source ~= "shop" then
		return false, if cam.source == "drop" then "Nur als Beute erhältlich." else "Nicht im Laden erhältlich."
	end
	if data.maxPlanet < cam.requiresPlanet then
		return false, "Öffne zuerst den Riss Nr. " .. cam.requiresPlanet .. "."
	end
	if data.coins < cam.price then
		return false, "Nicht genug Münzen!"
	end
	data.coins -= cam.price
	data.cameras[cam.id] = true
	data.equippedCamera = cam.id
	EnemyService.GiveCamera(player)
	ctx.UpdateLeaderstats(player)
	ctx.Progress.Track(player, "camera", cam.id, 1)
	ctx.Progress.CheckState(player)
	ctx.Sound(player, "upgrade")
	ctx.MarkDirty(player)
	return true, cam.name .. " gekauft!"
end

function EnemyService.EquipCamera(player: Player, id: any): (boolean, string)
	local data = ctx.Data.Get(player)
	if not data or type(id) ~= "string" or not Cameras.ById[id] or not data.cameras[id] then
		return false, "Diese Kamera besitzt du nicht."
	end
	data.equippedCamera = id
	EnemyService.GiveCamera(player)
	ctx.MarkDirty(player)
	return true, Cameras.ById[id].name .. " ausgerüstet."
end

----------------------------------------------------------------------
-- Öffentliche Helfer
----------------------------------------------------------------------
function EnemyService.SpawnAmbush(planet: any, at: Vector3, count: number)
	for i = 1, count do
		local id = planet.def.enemies[rng:NextInteger(1, #planet.def.enemies)]
		local a = i / count * math.pi * 2
		spawnEnemy(planet, id, false, at + Vector3.new(math.cos(a) * 14, 0, math.sin(a) * 14), true)
	end
end

-- Schwarzes Loch: der Schlundwandler erscheint in Frosthain
function EnemyService.SpawnVoid()
	local at = Vector3.new(rng:NextNumber(-60, 60), 0, rng:NextNumber(-60, 60))
	local enemy = spawnEnemy(hubPlanet, Config.BlackHole.creature, false, at)
	ctx.FX(enemy.pos, { kind = "bossSpawn", at = enemy.pos, color = Config.RarityColors.Secret }, nil, 600)
end

function EnemyService.ClearHub()
	for _, enemy in table.clone(enemies) do
		if enemy.planet == hubPlanet and enemy.state == "idle" then
			despawn(enemy, true)
		end
	end
end

function EnemyService.CleanupPlayer(player: Player)
	releaseHunters(player, 0)
	carried[player] = nil
	focusStart[player] = nil
	aims[player] = nil
	lastPhoto[player] = nil
	emergencyReady[player] = nil
	catching[player] = nil
	calmUntil[player] = nil
end

-- beim Verlassen einer Dimension (Teleport/Heimweg): Jäger geben auf, mitgetragene Fotos gehen verloren
function EnemyService.LeftDimension(player: Player)
	if EnemyService.IsCarrying(player) then
		carried[player] = {}
		player:SetAttribute("Carried", 0)
		ctx.Notify(player, "Deine ungeretteten Fotos sind im Riss verblasst.", Color3.fromRGB(200, 160, 160))
	end
	releaseHunters(player, 0)
end

local function countFor(planetIndex: number): number
	local n = 0
	for _, e in enemies do
		if e.planet.index == planetIndex and not e.isBoss and not e.isAmbush and not e.isEvent then
			n += 1
		end
	end
	return n
end

local function announceBoss(planet: any, def: Config.EnemyDef, pos: Vector3)
	ctx.FX(pos, { kind = "bossSpawn", at = pos, color = Config.RarityColors[def.rarity] }, nil, 2000)
	for _, player in playersOn(planet) do
		ctx.Remotes.Banner:FireClient(player, "DER WÄCHTER ERWACHT: " .. string.upper(def.name), Color3.fromRGB(220, 60, 60))
		ctx.Sound(player, "boss")
	end
end

function EnemyService.Init(c: any)
	ctx = c
	folder = Instance.new("Folder")
	folder.Name = "Monsters"
	folder.Parent = workspace
	hubPlanet = {
		index = 0,
		def = { name = "Frosthain", enemies = {}, accentColor = Color3.fromRGB(255, 170, 90) },
		center = Vector3.zero,
		radius = 170,
		safe = ctx.World.hubSafe,
		landing = ctx.World.hubSpawn,
	}
	EnemyService.Hub = hubPlanet
	-- die Höhlen der Mine sind Gebiete wie die Dimensionen (Umgehauen = zurück an die Oberfläche)
	for k, level in ctx.World.mine.levels do
		level.landing = ctx.World.mine.surfaceLift
		minePlanets[k] = level
	end
	EnemyService.MinePlanets = minePlanets
	local areas = table.clone(ctx.World.planets)
	for _, level in minePlanets do
		table.insert(areas, level)
	end
	for _, planet in areas do
		bossNextSpawn[planet.index] = os.clock() + 30
		for _ = 1, planet.def.maxEnemies do
			spawnEnemy(planet, rollPlanetEnemy(planet), false)
		end
	end
	eventBossNext = os.clock() + 90

	-- Nachschub, Wächter, Event-Boss, verirrte Hinterhalt-Monster aufräumen
	task.spawn(function()
		while true do
			task.wait(4)
			local now = os.clock()
			for _, planet in areas do
				if countFor(planet.index) < planet.def.maxEnemies and now >= (lastRefill[planet.index] or 0) then
					lastRefill[planet.index] = now + Config.Combat.refillDelay
					local enemy = spawnEnemy(planet, rollPlanetEnemy(planet), false)
					local mdef = enemy.mut and Config.MutationById[enemy.mut]
					if mdef and mdef.mult >= 5 then
						for _, player in playersOn(planet) do
							ctx.Notify(player, string.format("Eine %s-Mutation ist aufgetaucht: %s (×%s Einkommen)!", mdef.name, Config.MutatedName(enemy.id, enemy.mut), tostring(mdef.mult)), mdef.color)
						end
					end
					if enemy.def.rarity == "Secret" then
						for _, player in playersOn(planet) do
							ctx.Notify(player, "Etwas Seltenes ist erschienen: " .. enemy.def.name .. ". Halte die Kamera bereit.", Config.RarityColors.Secret)
						end
					end
				end
				local bossId = planet.def.boss
				if bossId and not bossAlive[planet.index] and now >= bossNextSpawn[planet.index] then
					bossAlive[planet.index] = true
					spawnEnemy(planet, bossId, true, planet.arena)
					announceBoss(planet, Config.Enemies[bossId], planet.arena)
				end
			end
			local event = ctx.Events.Current()
			if event and event.boss and not eventBossAlive and now >= eventBossNext then
				local planet = ctx.World.planets[event.bossPlanet]
				if planet then
					eventBossAlive = true
					eventBossNext = now + event.bossEverySeconds
					local pos = planet.center + Vector3.new(planet.radius * 0.4, 0, -planet.radius * 0.1)
					spawnEnemy(planet, event.boss, true, pos, false, true)
					announceBoss(planet, Config.Enemies[event.boss], pos)
					for _, player in Players:GetPlayers() do
						ctx.Notify(player, event.name .. ": " .. Config.Enemies[event.boss].name .. " wandert über den " .. planet.def.name .. ".", event.color)
					end
				end
			end
			for _, enemy in table.clone(enemies) do
				if enemy.isAmbush and enemy.state == "idle" and now - enemy.bornAt > 90 then
					despawn(enemy, true)
				end
			end
		end
	end)

	-- Lichtkreis-Prüfung: wer mit Fotos im Kreis steht, rettet sie
	task.spawn(function()
		while true do
			task.wait(0.2)
			for player, list in carried do
				if #list > 0 and not catching[player] then
					local root = rootOf(player)
					local planet = planetOf(player)
					if root and planet and inLight(planet, root.Position) then
						EnemyService.Bank(player)
					end
				end
			end
		end
	end)

	-- KI-Schleife (nur Orte mit Spielern werden berechnet)
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc < TICK then
			return
		end
		local step = math.min(acc, 0.2)
		acc = 0
		local now = os.clock()
		local present: { [any]: { Player } } = {}
		for _, enemy in table.clone(enemies) do
			if enemy.dead then
				continue
			end
			local list = present[enemy.planet]
			if not list then
				list = playersOn(enemy.planet)
				present[enemy.planet] = list
			end
			if #list > 0 then
				updateEnemy(enemy, list, step, now)
			end
		end
	end)
end

return EnemyService
