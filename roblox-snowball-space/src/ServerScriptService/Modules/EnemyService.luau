-- EnemyService: Spawnen, KI mit angekündigten Angriffen, Bosse mit Spezialattacken, Treffer, Einfangen.
-- Die gesamte Kampfberechnung läuft auf dem Server. Optische Effekte schickt ctx.FX an die Clients in der Nähe.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local Config = require(ReplicatedStorage.Shared.Config)
local Util = require(ReplicatedStorage.Shared.Util)
local Weapons = require(ReplicatedStorage.Shared.Weapons)
local Models = require(ReplicatedStorage.Shared.Models)

local EnemyService = {}

type Enemy = {
	id: string,
	def: Config.EnemyDef,
	model: Model,
	planet: any,
	hp: number,
	maxHp: number,
	pos: Vector3,
	yaw: CFrame,
	wander: Vector3?,
	lastAttack: number,
	nextSpecial: number,
	specialIndex: number,
	isBoss: boolean,
	isEvent: boolean,
	isAmbush: boolean,
	lastHitBy: Player?,
	attackers: { [Player]: number },
	fill: Frame,
	hpText: TextLabel,
	height: number,
	phase: number,
	dead: boolean,
	-- Zustände
	stunUntil: number,
	slowUntil: number,
	windup: { at: Vector3, radius: number, resolve: number, damage: number, kind: string, dir: Vector3?, length: number? }?,
	charge: { from: Vector3, to: Vector3, start: number, duration: number, hit: { [Player]: boolean } }?,
	summoned: { [number]: boolean },
}

export type HitShape = {
	kind: string, -- "cone" | "circle" | "line"
	origin: Vector3,
	dir: Vector3?,
	range: number,
	arc: number?,
	width: number?,
}

export type HitOptions = {
	damage: number,
	critChance: number,
	critMult: number,
	knockback: number,
	stun: number?,
	slow: number?,
	execute: number?,
	maxTargets: number?,
}

local ctx: any
local enemies: { Enemy } = {}
local bossNextSpawn: { [number]: number } = {}
local bossAlive: { [number]: boolean } = {}
local eventBossNext = 0
local eventBossAlive = false
local rng = Random.new()

local TICK = 1 / 20
local FLAT = Vector3.new(1, 0, 1)

----------------------------------------------------------------------
-- Aufbau
----------------------------------------------------------------------
local function makeHealthBar(enemy: Enemy, root: BasePart)
	local def = enemy.def
	local color = Config.RarityColors[def.rarity] or Color3.new(1, 1, 1)
	local gui = Instance.new("BillboardGui")
	-- Größe in Studs: wirkt aus jeder Entfernung gleich groß zur Figur
	gui.Size = if enemy.isBoss then UDim2.fromScale(16, 3) else UDim2.fromScale(6.5, 1.5)
	gui.StudsOffset = Vector3.new(0, enemy.height * 0.5 + (if enemy.isBoss then 2.5 else 1.2), 0)
	gui.MaxDistance = if enemy.isBoss then 500 else 120
	gui.LightInfluence = 0
	gui.Parent = root

	local name = Instance.new("TextLabel")
	name.Size = UDim2.fromScale(1, 0.52)
	name.BackgroundTransparency = 1
	name.Text = (if enemy.isBoss then "👑 " elseif def.rarity == "Secret" then "✨ " else "") .. def.name
	name.TextColor3 = color
	name.TextScaled = true
	name.Font = Enum.Font.FredokaOne
	name.TextStrokeTransparency = 0.2
	name.Parent = gui

	local bg = Instance.new("Frame")
	bg.Size = UDim2.fromScale(1, 0.4)
	bg.Position = UDim2.fromScale(0, 0.58)
	bg.BackgroundColor3 = Color3.fromRGB(20, 20, 28)
	bg.BorderSizePixel = 0
	bg.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = bg
	local strokeLine = Instance.new("UIStroke")
	strokeLine.Color = color
	strokeLine.Thickness = 1.5
	strokeLine.Parent = bg

	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = if enemy.isBoss then Color3.fromRGB(255, 60, 70) else Color3.fromRGB(235, 70, 70)
	fill.BorderSizePixel = 0
	fill.Parent = bg
	local corner2 = Instance.new("UICorner")
	corner2.CornerRadius = UDim.new(0.5, 0)
	corner2.Parent = fill

	local hpText = Instance.new("TextLabel")
	hpText.Size = UDim2.fromScale(1, 1)
	hpText.BackgroundTransparency = 1
	hpText.Text = Util.Format(enemy.hp)
	hpText.TextColor3 = Color3.new(1, 1, 1)
	hpText.TextScaled = true
	hpText.Font = Enum.Font.FredokaOne
	hpText.TextStrokeTransparency = 0.4
	hpText.ZIndex = 2
	hpText.Parent = bg

	enemy.fill = fill
	enemy.hpText = hpText
end

local function randomPointOnPlanet(planet: any, minDistFromLanding: number): Vector3
	for _ = 1, 20 do
		local a = rng:NextNumber(0, math.pi * 2)
		local d = math.sqrt(rng:NextNumber()) * (planet.radius - 15)
		local p = planet.center + Vector3.new(math.cos(a) * d, 0, math.sin(a) * d)
		if ((p - planet.landing.Position) * FLAT).Magnitude > minDistFromLanding then
			return p
		end
	end
	return planet.center
end

local function addRarityGlow(model: Model, def: Config.EnemyDef)
	local fx = Config.RarityFx[def.rarity] or 0
	if fx < 2 then
		return
	end
	local root = model.PrimaryPart :: BasePart
	local color = Config.RarityColors[def.rarity]
	local sparkle = Instance.new("ParticleEmitter")
	sparkle.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparkle.Color = ColorSequence.new(color)
	sparkle.LightEmission = 1
	sparkle.Size = NumberSequence.new(0.8, 0)
	sparkle.Rate = if fx >= 3 then 18 else 8
	sparkle.Lifetime = NumberRange.new(0.8, 1.4)
	sparkle.Speed = NumberRange.new(1, 3)
	sparkle.SpreadAngle = Vector2.new(180, 180)
	sparkle.Parent = root
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 14
	light.Brightness = 2
	light.Shadows = false
	light.Parent = root
	if fx >= 3 then
		-- Mythic/Secret: leuchtende Kontur, auch im Getümmel sofort erkennbar
		local outline = Instance.new("Highlight")
		outline.FillTransparency = 1
		outline.OutlineColor = color
		outline.OutlineTransparency = 0.25
		outline.DepthMode = Enum.HighlightDepthMode.Occluded
		outline.Parent = model
	end
end

local function spawnEnemy(planet: any, id: string, isBoss: boolean, at: Vector3?, isAmbush: boolean?, isEvent: boolean?): Enemy
	local def = Config.Enemies[id]
	local model = Models.Build(id)
	local pos = at or randomPointOnPlanet(planet, 45)
	local yaw = CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0)
	model:PivotTo(CFrame.new(pos) * yaw)
	local root = model.PrimaryPart :: BasePart

	local enemy: Enemy = {
		id = id,
		def = def,
		model = model,
		planet = planet,
		hp = def.hp,
		maxHp = def.hp,
		pos = pos,
		yaw = yaw,
		wander = nil,
		lastAttack = 0,
		nextSpecial = os.clock() + 5,
		specialIndex = 0,
		isBoss = isBoss,
		isEvent = isEvent == true,
		isAmbush = isAmbush == true,
		lastHitBy = nil,
		attackers = {},
		fill = nil :: any,
		hpText = nil :: any,
		height = model:GetAttribute("Height") or 6,
		phase = rng:NextNumber(0, 10),
		dead = false,
		stunUntil = 0,
		slowUntil = 0,
		windup = nil,
		charge = nil,
		summoned = {},
	}
	makeHealthBar(enemy, root)
	addRarityGlow(model, def)
	model.Parent = planet.folder
	table.insert(enemies, enemy)
	return enemy
end

-- normales Monster des Planeten, mit kleiner Chance auf eine Secret-Variante
local function rollPlanetEnemy(planet: any): string
	local secrets = planet.def.secrets
	if secrets then
		for _, s in secrets do
			if rng:NextNumber() < s.chance then
				return s.id
			end
		end
	end
	return planet.def.enemies[rng:NextInteger(1, #planet.def.enemies)]
end

type Target = { player: Player, root: BasePart, humanoid: Humanoid }

local function playersOnPlanet(planet: any): { Target }
	local list = {}
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if root and humanoid and humanoid.Health > 0 then
			local offset = root.Position - planet.center
			if Vector3.new(offset.X, 0, offset.Z).Magnitude <= planet.radius + 30 and offset.Y > -40 and offset.Y < 120 then
				table.insert(list, { player = player, root = root, humanoid = humanoid })
			end
		end
	end
	return list
end

----------------------------------------------------------------------
-- Schaden an Spielern (mit Ausweich-Unverwundbarkeit)
----------------------------------------------------------------------
local function damagePlayer(t: Target, amount: number, from: Vector3, knock: number)
	if ctx.Combat.IsInvulnerable(t.player) then
		ctx.FX(t.root.Position, { kind = "text", at = t.root.Position + Vector3.new(0, 4, 0), text = "AUSGEWICHEN!", color = Color3.fromRGB(150, 255, 200) }, t.player)
		return
	end
	t.humanoid:TakeDamage(amount)
	local away = (t.root.Position - from) * FLAT
	local dir = if away.Magnitude > 0.1 then away.Unit else Vector3.new(0, 0, 1)
	-- Rückstoß setzt der Client um (er besitzt die Physik seines Charakters)
	ctx.Remotes.Hit:FireClient(t.player, amount, dir * knock + Vector3.new(0, if knock > 0 then knock * 0.6 else 0, 0))
end

local function inCircle(t: Target, at: Vector3, radius: number): boolean
	return ((t.root.Position - at) * FLAT).Magnitude <= radius + 1.2 and math.abs(t.root.Position.Y - at.Y) < 14
end

local function distanceToSegment(p: Vector3, a: Vector3, b: Vector3): number
	local ab = (b - a) * FLAT
	local ap = (p - a) * FLAT
	local len2 = ab:Dot(ab)
	local t = if len2 > 0 then math.clamp(ap:Dot(ab) / len2, 0, 1) else 0
	return (ap - ab * t).Magnitude
end

----------------------------------------------------------------------
-- Boss-Spezialangriffe
----------------------------------------------------------------------
local function bossSpecial(enemy: Enemy, targets: { Target }, now: number)
	enemy.specialIndex += 1
	local nearest: Target? = nil
	local best = math.huge
	for _, t in targets do
		local d = ((t.root.Position - enemy.pos) * FLAT).Magnitude
		if d < best then
			nearest, best = t, d
		end
	end
	local useCharge = enemy.specialIndex % 2 == 0 and nearest ~= nil and best > 12
	if useCharge and nearest then
		-- Sturmangriff: rote Linie, dann rast der Boss hindurch
		local dir = ((nearest.root.Position - enemy.pos) * FLAT).Unit
		local length = math.min(best + 14, 60)
		local to = enemy.pos + dir * length
		local fromCenter = (to - enemy.planet.center) * FLAT
		if fromCenter.Magnitude > enemy.planet.radius - 8 then
			to = enemy.planet.center + fromCenter.Unit * (enemy.planet.radius - 8)
			to = Vector3.new(to.X, enemy.planet.center.Y, to.Z)
		end
		enemy.windup = { at = enemy.pos, radius = 5, resolve = now + 1.1, damage = enemy.def.damage * 1.4, kind = "charge", dir = dir, length = (to - enemy.pos).Magnitude }
		ctx.FX(enemy.pos, { kind = "teleLine", from = enemy.pos, to = to, width = 8, duration = 1.1 })
	else
		local radius = 14 + enemy.height
		enemy.windup = { at = enemy.pos, radius = radius, resolve = now + 1.2, damage = enemy.def.damage * 1.3, kind = "stomp" }
		ctx.FX(enemy.pos, { kind = "tele", at = enemy.pos, radius = radius, duration = 1.2, boss = true })
	end
end

local function summonMinions(enemy: Enemy)
	local list = enemy.planet.def.enemies
	for i = 1, 3 do
		local a = i / 3 * math.pi * 2
		spawnEnemy(enemy.planet, list[rng:NextInteger(1, #list)], false, enemy.pos + Vector3.new(math.cos(a) * 12, 0, math.sin(a) * 12), true)
	end
	ctx.FX(enemy.pos, { kind = "summon", at = enemy.pos, color = enemy.planet.def.accentColor })
	for _, t in playersOnPlanet(enemy.planet) do
		ctx.Notify(t.player, "⚠️ " .. enemy.def.name .. " ruft Verstärkung!", Color3.fromRGB(255, 120, 80))
	end
end

local function resolveWindup(enemy: Enemy, targets: { Target }, now: number)
	local w = enemy.windup
	if not w then
		return
	end
	enemy.windup = nil
	if w.kind == "charge" and w.dir and w.length then
		enemy.charge = { from = enemy.pos, to = enemy.pos + w.dir * w.length, start = now, duration = 0.45, hit = {} }
		return
	end
	if w.kind == "stomp" then
		ctx.FX(w.at, { kind = "shock", at = w.at, radius = w.radius, color = enemy.planet.def.accentColor })
	else
		ctx.FX(w.at, { kind = "slam", at = w.at, radius = w.radius, color = Color3.fromRGB(255, 90, 90) })
	end
	for _, t in targets do
		if inCircle(t, w.at, w.radius) then
			damagePlayer(t, w.damage, enemy.pos, if w.kind == "stomp" then 70 else 25)
		end
	end
end

----------------------------------------------------------------------
-- KI
----------------------------------------------------------------------
local function updateEnemy(enemy: Enemy, targets: { Target }, dt: number, now: number)
	local def = enemy.def
	local planet = enemy.planet

	-- Sturmangriff läuft
	if enemy.charge then
		local c = enemy.charge
		local t = math.clamp((now - c.start) / c.duration, 0, 1)
		enemy.pos = c.from:Lerp(c.to, t)
		for _, target in targets do
			if not c.hit[target.player] and distanceToSegment(target.root.Position, c.from, enemy.pos) <= 5 then
				c.hit[target.player] = true
				damagePlayer(target, def.damage * 1.4, enemy.pos, 80)
			end
		end
		enemy.model:PivotTo(CFrame.new(enemy.pos) * enemy.yaw)
		if t >= 1 then
			enemy.charge = nil
			ctx.FX(enemy.pos, { kind = "slam", at = enemy.pos, radius = 8, color = planet.def.accentColor })
		end
		return
	end

	-- angekündigter Angriff
	if enemy.windup then
		if now >= enemy.windup.resolve then
			resolveWindup(enemy, targets, now)
		end
		enemy.model:PivotTo(CFrame.new(enemy.pos + Vector3.new(0, math.sin(now * 30) * 0.15, 0)) * enemy.yaw)
		return
	end

	if now < enemy.stunUntil then
		enemy.model:PivotTo(CFrame.new(enemy.pos) * enemy.yaw * CFrame.Angles(0, math.sin(now * 25) * 0.15, 0))
		return
	end

	local aggro = if enemy.isBoss then 120 else 70
	local attackRange = 4 + enemy.height * 0.35

	local best: Target? = nil
	local bestDist = aggro
	for _, t in targets do
		local dist = ((t.root.Position - enemy.pos) * FLAT).Magnitude
		if dist < bestDist then
			best, bestDist = t, dist
		end
	end

	local moveTo: Vector3? = nil
	local speed = def.speed * (if now < enemy.slowUntil then 0.45 else 1)
	if best then
		if bestDist > attackRange * 0.8 then
			moveTo = best.root.Position
		end
		-- Bosse: Verstärkung bei 50 % und 25 % Leben
		if enemy.isBoss then
			for _, threshold in { 0.5, 0.25 } do
				if enemy.hp / enemy.maxHp <= threshold and not enemy.summoned[threshold] then
					enemy.summoned[threshold] = true
					summonMinions(enemy)
				end
			end
			if now >= enemy.nextSpecial then
				enemy.nextSpecial = now + 6.5
				bossSpecial(enemy, targets, now)
				return
			end
		end
		-- normaler Angriff mit Vorwarnung: roter Kreis, dann Treffer
		local cooldown = if enemy.isBoss then 1.8 else 1.5
		if bestDist <= attackRange and now - enemy.lastAttack >= cooldown then
			enemy.lastAttack = now
			local look = ((best.root.Position - enemy.pos) * FLAT)
			look = if look.Magnitude > 0.1 then look.Unit else enemy.yaw.LookVector
			local at = enemy.pos + look * attackRange * 0.55
			local radius = attackRange * 0.6 + 1.5
			local windupTime = if enemy.isBoss then 0.75 else 0.5
			enemy.windup = { at = at, radius = radius, resolve = now + windupTime, damage = def.damage, kind = "melee" }
			ctx.FX(at, { kind = "tele", at = at, radius = radius, duration = windupTime })
			return
		end
	else
		if not enemy.wander or ((enemy.wander :: Vector3) - enemy.pos).Magnitude < 3 then
			enemy.wander = randomPointOnPlanet(planet, 0)
		end
		moveTo = enemy.wander
		speed *= 0.35
	end

	local moving = false
	if moveTo then
		local delta = (moveTo - enemy.pos) * FLAT
		if delta.Magnitude > 0.5 then
			local step = math.min(delta.Magnitude, speed * dt)
			local newPos = enemy.pos + delta.Unit * step
			local fromCenter = (newPos - planet.center) * FLAT
			if fromCenter.Magnitude > planet.radius - 8 then
				newPos = planet.center + fromCenter.Unit * (planet.radius - 8)
			end
			enemy.pos = Vector3.new(newPos.X, planet.center.Y, newPos.Z)
			enemy.yaw = CFrame.lookAt(Vector3.zero, delta.Unit).Rotation
			moving = true
		end
	end
	if best then
		local face = (best.root.Position - enemy.pos) * FLAT
		if face.Magnitude > 0.1 then
			enemy.yaw = CFrame.lookAt(Vector3.zero, face.Unit).Rotation
		end
	end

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
	elseif style == "gingerbread" then
		-- hüpfender, krümeliger Gang
		bob += if moving then math.abs(math.sin(t * 10)) * 0.5 else 0
	end
	enemy.model:PivotTo(CFrame.new(enemy.pos + Vector3.new(0, bob, 0)) * enemy.yaw * tilt)
end

----------------------------------------------------------------------
-- Seelenkugel zum Einfangen
----------------------------------------------------------------------
local function spawnOrb(enemy: Enemy, owner: Player, offset: Vector3)
	local def = enemy.def
	local color = Config.RarityColors[def.rarity] or Color3.new(1, 1, 1)
	local fx = Config.RarityFx[def.rarity] or 0
	local orb = Instance.new("Part")
	orb.Name = "SoulOrb"
	orb.Shape = Enum.PartType.Ball
	orb.Size = Vector3.new(3, 3, 3) * (1 + fx * 0.15)
	orb.Material = Enum.Material.Neon
	orb.Color = color
	orb.Anchored = true
	orb.CanCollide = false
	orb.CanQuery = false
	orb.Position = enemy.pos + Vector3.new(0, 3, 0) + offset
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 16 + fx * 6
	light.Brightness = 3
	light.Parent = orb
	local sparkle = Instance.new("ParticleEmitter")
	sparkle.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparkle.Color = ColorSequence.new(color)
	sparkle.LightEmission = 1
	sparkle.Size = NumberSequence.new(1, 0)
	sparkle.Rate = 10 + fx * 10
	sparkle.Lifetime = NumberRange.new(0.6, 1.2)
	sparkle.Speed = NumberRange.new(2, 5)
	sparkle.SpreadAngle = Vector2.new(180, 180)
	sparkle.Parent = orb
	if fx >= 1 then
		-- Lichtsäule für seltene Fänge: von weitem sichtbar
		local pillar = Instance.new("Part")
		pillar.Name = "Pillar"
		pillar.Anchored = true
		pillar.CanCollide = false
		pillar.CanQuery = false
		pillar.CanTouch = false
		pillar.CastShadow = false
		pillar.Material = Enum.Material.Neon
		pillar.Color = color
		pillar.Transparency = 0.6
		pillar.Shape = Enum.PartType.Cylinder
		pillar.Size = Vector3.new(60, 1.2, 1.2)
		pillar.CFrame = CFrame.new(orb.Position + Vector3.new(0, 30, 0)) * CFrame.Angles(0, 0, math.rad(90))
		pillar.Parent = orb
	end
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromScale(10, 2.4)
	gui.StudsOffset = Vector3.new(0, 3.2, 0)
	gui.LightInfluence = 0
	gui.MaxDistance = 160
	gui.Parent = orb
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = def.name .. " · " .. def.rarity .. "\nfür " .. owner.DisplayName
	label.TextColor3 = color
	label.TextScaled = true
	label.Font = Enum.Font.FredokaOne
	label.TextStrokeTransparency = 0.2
	label.Parent = gui
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Einfangen"
	prompt.ObjectText = def.name
	prompt.HoldDuration = 0.6
	prompt.MaxActivationDistance = 14
	prompt.RequiresLineOfSight = false
	prompt.Parent = orb
	orb.Parent = enemy.planet.folder

	TweenService:Create(orb, TweenInfo.new(1, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {
		Position = orb.Position + Vector3.new(0, 1.5, 0),
	}):Play()

	local taken = false
	prompt.Triggered:Connect(function(player)
		if taken then
			return
		end
		if player ~= owner then
			ctx.Notify(player, "Diese Seele gehört " .. owner.DisplayName .. "!", Color3.fromRGB(255, 150, 150))
			return
		end
		local data = ctx.Data.Get(player)
		if not data then
			return
		end
		taken = true
		local isNew = (data.monsters[enemy.id] or 0) == 0
		data.monsters[enemy.id] = (data.monsters[enemy.id] or 0) + 1
		data.discovered[enemy.id] = true
		data.totalCaptured += 1
		ctx.Remotes.Capture:FireClient(player, enemy.id, isNew)
		ctx.Sound(player, "capture")
		ctx.Bases.Refresh(player)
		ctx.Progress.AddXp(player, Config.Xp.capture)
		ctx.Progress.Track(player, "capture", enemy.id, 1)
		orb:Destroy()
	end)
	Debris:AddItem(orb, 45)
end

----------------------------------------------------------------------
-- Tod & Belohnung
----------------------------------------------------------------------
local function rewardPlayer(player: Player, enemy: Enemy, isKiller: boolean, orbOffset: Vector3)
	local data = ctx.Data.Get(player)
	if not data then
		return
	end
	local def = enemy.def
	data.totalKills += 1
	data.discovered[enemy.id] = true
	local paid = ctx.AddCoins(player, def.coins, true)
	ctx.Popup(player, enemy.pos + Vector3.new(0, enemy.height + 2, 0), "+" .. Util.Format(paid) .. " 💰", Color3.fromRGB(255, 220, 60))
	ctx.Progress.AddXp(player, if enemy.isBoss then Config.Xp.bossKill else Config.Xp.kill)
	ctx.Progress.Track(player, "kill", enemy.id, 1)
	if enemy.isBoss then
		data.stats.bossKills = (data.stats.bossKills or 0) + 1
		ctx.Progress.Track(player, "boss", enemy.id, 1)
	end

	-- Einfangen: Tutorial garantiert den ersten Fang, Glück verdoppelt die Chance
	local chance = def.captureChance
	if ctx.HasBoost(player, "luck") then
		chance = math.min(1, chance * 2)
	end
	if ctx.Tutorial.IsAt(player, "kill") or ctx.Tutorial.IsAt(player, "capture") then
		chance = 1
	end
	if rng:NextNumber() < chance then
		spawnOrb(enemy, player, orbOffset)
		ctx.Notify(player, "👻 Seele erschienen – halte die Taste / tippe zum Einfangen!", Config.RarityColors[def.rarity])
	end

	-- Legendäre Waffe als seltene Beute
	local drop = Weapons.LegendaryDrop
	if enemy.id == drop.enemy and not data.weapons[drop.weapon] and rng:NextNumber() < drop.chance then
		data.weapons[drop.weapon] = true
		ctx.Remotes.Reward:FireClient(player, { kind = "weapon", id = drop.weapon })
		ctx.Notify(player, "🌌 LEGENDÄR! Du hast die " .. Weapons.ById[drop.weapon].name .. " erbeutet!", Color3.fromRGB(90, 255, 200))
	end

	-- Event-Boss: jedes beteiligte Mitglied bekommt ein Event-Ei
	if enemy.isEvent and ctx.Events.Current() then
		local event = ctx.Events.Current()
		if event.bossEgg then
			ctx.Progress.Grant(player, { eggs = { [event.bossEgg] = 1 } }, event.name)
		end
	end
	ctx.MarkDirty(player)
	if not isKiller then
		ctx.Notify(player, "🤝 Boss-Beteiligung: volle Belohnung!", Color3.fromRGB(150, 255, 180))
	end
end

local function kill(enemy: Enemy)
	if enemy.dead then
		return
	end
	enemy.dead = true
	local idx = table.find(enemies, enemy)
	if idx then
		table.remove(enemies, idx)
	end
	local def = enemy.def
	if enemy.isBoss and not enemy.isEvent then
		bossAlive[enemy.planet.index] = false
		bossNextSpawn[enemy.planet.index] = os.clock() + Config.BossRespawnSeconds
	end
	if enemy.isEvent then
		eventBossAlive = false
	end

	for _, d in enemy.model:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide = false
			TweenService:Create(d, TweenInfo.new(0.4), { Transparency = 1 }):Play()
		end
	end
	Debris:AddItem(enemy.model, 0.5)
	ctx.FX(enemy.pos, { kind = "death", at = enemy.pos + Vector3.new(0, enemy.height * 0.5, 0), color = Config.RarityColors[def.rarity], big = enemy.isBoss })

	local killer = enemy.lastHitBy
	if enemy.isBoss then
		-- alle, die mindestens 5 % Schaden gemacht haben, bekommen die volle Belohnung
		local i = 0
		for player, dealt in enemy.attackers do
			if player.Parent and dealt >= enemy.maxHp * 0.05 then
				i += 1
				local a = i * 1.3
				rewardPlayer(player, enemy, player == killer, Vector3.new(math.cos(a) * 5, 0, math.sin(a) * 5))
			end
		end
		if killer and killer.Parent then
			for _, t in playersOnPlanet(enemy.planet) do
				ctx.Notify(t.player, "🏆 " .. def.name .. " wurde besiegt!", Color3.fromRGB(255, 210, 60))
			end
		end
	elseif killer and killer.Parent then
		rewardPlayer(killer, enemy, true, Vector3.zero)
	end
end

----------------------------------------------------------------------
-- Treffer durch Spieler (von CombatService berechnet und aufgerufen)
----------------------------------------------------------------------
local function inShape(enemy: Enemy, shape: HitShape): boolean
	local offset = (enemy.pos - shape.origin) * FLAT
	local dist = offset.Magnitude
	local reach = shape.range + enemy.height * 0.3
	if math.abs(enemy.pos.Y - shape.origin.Y) > 15 + enemy.height then
		return false
	end
	if shape.kind == "circle" then
		return dist <= reach
	elseif shape.kind == "line" then
		local dir = shape.dir or Vector3.new(0, 0, -1)
		local along = offset:Dot(dir)
		if along < -2 or along > reach then
			return false
		end
		return (offset - dir * along).Magnitude <= (shape.width or 4) + enemy.height * 0.25
	else
		if dist > reach then
			return false
		end
		if dist < 4 then
			return true
		end
		return (shape.dir or Vector3.new(0, 0, -1)):Dot(offset.Unit) > (shape.arc or 0.15)
	end
end

function EnemyService.HitEnemies(player: Player, shape: HitShape, opts: HitOptions): number
	local now = os.clock()
	local hits = 0
	local candidates = {}
	for _, enemy in enemies do
		if not enemy.dead and inShape(enemy, shape) then
			table.insert(candidates, enemy)
		end
	end
	table.sort(candidates, function(a, b)
		return ((a.pos - shape.origin) * FLAT).Magnitude < ((b.pos - shape.origin) * FLAT).Magnitude
	end)
	for _, enemy in candidates do
		if opts.maxTargets and hits >= opts.maxTargets then
			break
		end
		hits += 1
		local damage = opts.damage
		if opts.execute and enemy.hp / enemy.maxHp < 0.3 then
			damage *= 1 + opts.execute
		end
		local crit = rng:NextNumber() < opts.critChance
		if crit then
			damage *= opts.critMult
		end
		damage = math.max(1, math.floor(damage))
		enemy.hp -= damage
		enemy.lastHitBy = player
		enemy.attackers[player] = (enemy.attackers[player] or 0) + damage
		ctx.Popup(player, enemy.pos + Vector3.new(rng:NextNumber(-1.5, 1.5), enemy.height + 0.5, 0), (if crit then "💥 " else "") .. Util.Format(damage), if crit then Color3.fromRGB(255, 210, 40) else Color3.fromRGB(255, 255, 255), crit)
		ctx.FX(enemy.pos, { kind = "hit", at = enemy.pos + Vector3.new(0, enemy.height * 0.5, 0), crit = crit })

		local away = (enemy.pos - shape.origin) * FLAT
		if away.Magnitude > 0.1 and not enemy.charge then
			enemy.pos += away.Unit * (if enemy.isBoss then opts.knockback * 0.12 else opts.knockback)
		end
		if opts.stun and not enemy.isBoss then
			enemy.stunUntil = math.max(enemy.stunUntil, now + opts.stun)
		elseif opts.stun then
			enemy.stunUntil = math.max(enemy.stunUntil, now + opts.stun * 0.3)
		end
		if opts.slow then
			enemy.slowUntil = math.max(enemy.slowUntil, now + opts.slow)
		end

		local hl = Instance.new("Highlight")
		hl.FillColor = if crit then Color3.fromRGB(255, 220, 60) else Color3.fromRGB(255, 60, 60)
		hl.FillTransparency = 0.3
		hl.OutlineTransparency = 1
		hl.DepthMode = Enum.HighlightDepthMode.Occluded
		hl.Parent = enemy.model
		Debris:AddItem(hl, 0.12)
		if enemy.hp <= 0 then
			kill(enemy)
		else
			enemy.fill.Size = UDim2.fromScale(math.max(enemy.hp / enemy.maxHp, 0), 1)
			enemy.hpText.Text = Util.Format(enemy.hp)
		end
	end
	return hits
end

-- Für den Schattensprung: nächster Gegner im Kegel vor dem Spieler
function EnemyService.NearestInFront(origin: Vector3, dir: Vector3, range: number): Vector3?
	local best, bestDist = nil, range
	for _, enemy in enemies do
		if not enemy.dead then
			local offset = (enemy.pos - origin) * FLAT
			local d = offset.Magnitude
			if d < bestDist and d > 0.1 and dir:Dot(offset.Unit) > 0.3 and math.abs(enemy.pos.Y - origin.Y) < 20 then
				best, bestDist = enemy.pos, d
			end
		end
	end
	return best
end

function EnemyService.SpawnAmbush(planet: any, at: Vector3, count: number)
	for i = 1, count do
		local id = planet.def.enemies[rng:NextInteger(1, #planet.def.enemies)]
		local a = i / count * math.pi * 2
		spawnEnemy(planet, id, false, at + Vector3.new(math.cos(a) * 10, 0, math.sin(a) * 10), true)
	end
end

function EnemyService.CleanupPlayer(player: Player)
	for _, enemy in enemies do
		enemy.attackers[player] = nil
		if enemy.lastHitBy == player then
			enemy.lastHitBy = nil
		end
	end
end

local function countFor(planetIndex: number): number
	local n = 0
	for _, e in enemies do
		if e.planet.index == planetIndex and not e.isBoss and not e.isAmbush then
			n += 1
		end
	end
	return n
end

local function announceBoss(planet: any, def: Config.EnemyDef, pos: Vector3)
	ctx.FX(pos, { kind = "bossSpawn", at = pos, color = Config.RarityColors[def.rarity] }, nil, 2000)
	for _, t in playersOnPlanet(planet) do
		ctx.Remotes.Banner:FireClient(t.player, "⚠️ BOSS: " .. string.upper(def.name), Color3.fromRGB(255, 80, 80))
		ctx.Sound(t.player, "boss")
	end
end

function EnemyService.Init(c: any)
	ctx = c
	for _, planet in ctx.World.planets do
		bossNextSpawn[planet.index] = os.clock() + 20
		for _ = 1, planet.def.maxEnemies do
			spawnEnemy(planet, rollPlanetEnemy(planet), false)
		end
	end
	eventBossNext = os.clock() + 60

	-- Nachschub, Bosse, Event-Boss
	task.spawn(function()
		while true do
			task.wait(3)
			local now = os.clock()
			for _, planet in ctx.World.planets do
				if countFor(planet.index) < planet.def.maxEnemies then
					local id = rollPlanetEnemy(planet)
					local enemy = spawnEnemy(planet, id, false)
					if enemy.def.rarity == "Secret" then
						for _, t in playersOnPlanet(planet) do
							ctx.Notify(t.player, "✨ Ein SECRET-Monster ist erschienen: " .. enemy.def.name .. "!", Config.RarityColors.Secret)
						end
					end
				end
				local bossId = planet.def.boss
				if bossId and not bossAlive[planet.index] and now >= bossNextSpawn[planet.index] then
					bossAlive[planet.index] = true
					local pos = planet.arena or (planet.center + Vector3.new(0, 0, -planet.radius * 0.35))
					spawnEnemy(planet, bossId, true, pos)
					announceBoss(planet, Config.Enemies[bossId], pos)
				end
			end
			local event = ctx.Events.Current()
			if event and event.boss and not eventBossAlive and now >= eventBossNext then
				local planet = ctx.World.planets[event.bossPlanet]
				if planet then
					eventBossAlive = true
					eventBossNext = now + event.bossEverySeconds
					local pos = planet.center + Vector3.new(planet.radius * 0.3, 0, -planet.radius * 0.1)
					spawnEnemy(planet, event.boss, true, pos, false, true)
					announceBoss(planet, Config.Enemies[event.boss], pos)
					for _, player in Players:GetPlayers() do
						ctx.Notify(player, event.icon .. " EVENT-BOSS " .. Config.Enemies[event.boss].name .. " ist auf dem " .. planet.def.name .. " erschienen!", event.color)
					end
				end
			end
		end
	end)

	-- KI-Schleife (nur Planeten mit Spielern werden berechnet)
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc < TICK then
			return
		end
		local step = math.min(acc, 0.2)
		acc = 0
		local now = os.clock()
		local targetsByPlanet = {}
		for _, planet in ctx.World.planets do
			targetsByPlanet[planet.index] = playersOnPlanet(planet)
		end
		for _, enemy in table.clone(enemies) do
			local targets = targetsByPlanet[enemy.planet.index]
			if #targets > 0 and not enemy.dead then
				updateEnemy(enemy, targets, step, now)
			end
		end
	end)
end

return EnemyService
