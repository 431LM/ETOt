-- EnemyService: Spawnen, KI, Kampf, Bosse und Einfangen der Monster.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local Config = require(ReplicatedStorage.Shared.Config)
local Util = require(ReplicatedStorage.Shared.Util)
local Models = require(script.Parent.Models)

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
	isBoss: boolean,
	isAmbush: boolean,
	lastHitBy: Player?,
	fill: Frame,
	hpText: TextLabel,
	height: number,
	phase: number,
	dead: boolean,
}

local ctx: any
local enemies: { Enemy } = {}
local bossNextSpawn: { [number]: number } = {}
local bossAlive: { [number]: boolean } = {}
local attackCooldown: { [Player]: number } = {}
local rng = Random.new()

local TICK = 1 / 20

local function makeHealthBar(enemy: Enemy, root: BasePart)
	local def = enemy.def
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromOffset(if enemy.isBoss then 260 else 150, if enemy.isBoss then 56 else 40)
	gui.StudsOffset = Vector3.new(0, enemy.height * 0.5 + 1.5, 0)
	gui.MaxDistance = if enemy.isBoss then 400 else 110
	gui.AlwaysOnTop = enemy.isBoss
	gui.LightInfluence = 0
	gui.Parent = root

	local name = Instance.new("TextLabel")
	name.Size = UDim2.fromScale(1, 0.5)
	name.BackgroundTransparency = 1
	name.Text = (if enemy.isBoss then "👑 " else "") .. def.name
	name.TextColor3 = Config.RarityColors[def.rarity] or Color3.new(1, 1, 1)
	name.TextScaled = true
	name.Font = Enum.Font.FredokaOne
	name.TextStrokeTransparency = 0.3
	name.Parent = gui

	local bg = Instance.new("Frame")
	bg.Size = UDim2.fromScale(1, 0.4)
	bg.Position = UDim2.fromScale(0, 0.55)
	bg.BackgroundColor3 = Color3.fromRGB(25, 25, 30)
	bg.BorderSizePixel = 0
	bg.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = bg

	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = Color3.fromRGB(230, 50, 60)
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
		if ((p - planet.landing.Position) * Vector3.new(1, 0, 1)).Magnitude > minDistFromLanding then
			return p
		end
	end
	return planet.center
end

local function spawnEnemy(planet: any, id: string, isBoss: boolean, at: Vector3?, isAmbush: boolean?): Enemy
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
		nextSpecial = os.clock() + 6,
		isBoss = isBoss,
		isAmbush = isAmbush == true,
		lastHitBy = nil,
		fill = nil :: any,
		hpText = nil :: any,
		height = model:GetAttribute("Height") or 6,
		phase = rng:NextNumber(0, 10),
		dead = false,
	}
	makeHealthBar(enemy, root)
	model.Parent = planet.folder
	table.insert(enemies, enemy)
	return enemy
end

local function playersOnPlanet(planet: any): { { player: Player, root: BasePart, humanoid: Humanoid } }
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

local function shockwave(enemy: Enemy, radius: number)
	local ring = Instance.new("Part")
	ring.Shape = Enum.PartType.Cylinder
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.Material = Enum.Material.Neon
	ring.Color = enemy.planet.def.accentColor
	ring.Transparency = 0.2
	ring.Size = Vector3.new(0.6, 2, 2)
	ring.CFrame = CFrame.new(enemy.pos + Vector3.new(0, 0.5, 0)) * CFrame.Angles(0, 0, math.rad(90))
	ring.Parent = workspace
	TweenService:Create(ring, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.6, radius * 2, radius * 2),
		Transparency = 1,
	}):Play()
	Debris:AddItem(ring, 0.6)
end

local function damagePlayer(target: { player: Player, root: BasePart, humanoid: Humanoid }, amount: number)
	target.humanoid:TakeDamage(amount)
	ctx.Remotes.Hit:FireClient(target.player, amount)
end

local function updateEnemy(enemy: Enemy, targets: { any }, dt: number, now: number)
	local def = enemy.def
	local planet = enemy.planet
	local aggro = if enemy.isBoss then 120 else 70
	local attackRange = 4 + enemy.height * 0.35

	-- nächstes Ziel suchen
	local best, bestDist = nil, aggro
	for _, t in targets do
		local d = (t.root.Position - enemy.pos) * Vector3.new(1, 0, 1)
		local dist = d.Magnitude
		if dist < bestDist then
			best, bestDist = t, dist
		end
	end

	local moveTo: Vector3? = nil
	local speed = def.speed
	if best then
		if bestDist > attackRange * 0.8 then
			moveTo = best.root.Position
		end
		if bestDist <= attackRange and now - enemy.lastAttack >= (if enemy.isBoss then 1.6 else 1.2) then
			enemy.lastAttack = now
			damagePlayer(best, def.damage)
		end
		-- Boss-Spezialangriff: Stampfer
		if enemy.isBoss and now >= enemy.nextSpecial then
			enemy.nextSpecial = now + 7
			local radius = 14 + enemy.height
			shockwave(enemy, radius)
			for _, t in targets do
				if ((t.root.Position - enemy.pos) * Vector3.new(1, 0, 1)).Magnitude <= radius then
					damagePlayer(t, def.damage * 1.3)
					t.root.AssemblyLinearVelocity = ((t.root.Position - enemy.pos).Unit * 60) + Vector3.new(0, 45, 0)
				end
			end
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
		local delta = (moveTo - enemy.pos) * Vector3.new(1, 0, 1)
		if delta.Magnitude > 0.5 then
			local step = math.min(delta.Magnitude, speed * dt)
			local newPos = enemy.pos + delta.Unit * step
			-- auf dem Planeten bleiben
			local fromCenter = (newPos - planet.center) * Vector3.new(1, 0, 1)
			if fromCenter.Magnitude > planet.radius - 8 then
				newPos = planet.center + fromCenter.Unit * (planet.radius - 8)
			end
			enemy.pos = Vector3.new(newPos.X, planet.center.Y, newPos.Z)
			enemy.yaw = CFrame.lookAt(Vector3.zero, delta.Unit).Rotation
			moving = true
		end
	end
	if best then
		local face = (best.root.Position - enemy.pos) * Vector3.new(1, 0, 1)
		if face.Magnitude > 0.1 then
			enemy.yaw = CFrame.lookAt(Vector3.zero, face.Unit).Rotation
		end
	end

	local bob = if moving then math.abs(math.sin(now * 8 + enemy.phase)) * 0.6 else math.sin(now * 2 + enemy.phase) * 0.1
	if def.style == "wraith" then
		bob += 1.2 + math.sin(now * 2 + enemy.phase) * 0.6
	end
	enemy.model:PivotTo(CFrame.new(enemy.pos + Vector3.new(0, bob, 0)) * enemy.yaw)
end

local function spawnOrb(enemy: Enemy, killer: Player)
	local def = enemy.def
	local color = Config.RarityColors[def.rarity] or Color3.new(1, 1, 1)
	local orb = Instance.new("Part")
	orb.Name = "SoulOrb"
	orb.Shape = Enum.PartType.Ball
	orb.Size = Vector3.new(3, 3, 3)
	orb.Material = Enum.Material.Neon
	orb.Color = color
	orb.Anchored = true
	orb.CanCollide = false
	orb.Position = enemy.pos + Vector3.new(0, 3, 0)
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 16
	light.Brightness = 3
	light.Parent = orb
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromOffset(220, 44)
	gui.StudsOffset = Vector3.new(0, 3, 0)
	gui.LightInfluence = 0
	gui.Parent = orb
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = "👻 " .. def.name .. "\nfür " .. killer.DisplayName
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
		if player ~= killer then
			ctx.Notify(player, "Diese Seele gehört " .. killer.DisplayName .. "!", Color3.fromRGB(255, 150, 150))
			return
		end
		local data = ctx.Data.Get(player)
		if not data then
			return
		end
		taken = true
		data.monsters[enemy.id] = (data.monsters[enemy.id] or 0) + 1
		data.totalCaptured += 1
		ctx.Notify(player, string.format("🎉 %s eingefangen! +%s/s in deiner Basis", def.name, Util.Format(def.income)), color)
		ctx.Sound(player, "capture")
		ctx.Bases.Refresh(player)
		orb:Destroy()
	end)
	Debris:AddItem(orb, 45)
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
	local killer = enemy.lastHitBy
	if enemy.isBoss then
		bossAlive[enemy.planet.index] = false
		bossNextSpawn[enemy.planet.index] = os.clock() + Config.BossRespawnSeconds
	end

	-- kleiner "Zerplatzen"-Effekt
	for _, d in enemy.model:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide = false
			TweenService:Create(d, TweenInfo.new(0.4), { Transparency = 1 }):Play()
		end
	end
	Debris:AddItem(enemy.model, 0.5)

	if killer and killer.Parent then
		local data = ctx.Data.Get(killer)
		if data then
			data.totalKills += 1
			local coins = def.coins
			ctx.AddCoins(killer, coins, true)
			ctx.Popup(killer, enemy.pos + Vector3.new(0, enemy.height + 2, 0), "+" .. Util.Format(coins * ctx.CoinMult(killer)) .. " 💰", Color3.fromRGB(255, 220, 60))
			if rng:NextNumber() < def.captureChance then
				spawnOrb(enemy, killer)
				ctx.Notify(killer, "👻 Seele erschienen – halte E / tippe zum Einfangen!", Config.RarityColors[def.rarity])
			end
			if enemy.isBoss then
				for _, t in playersOnPlanet(enemy.planet) do
					ctx.Notify(t.player, "🏆 " .. def.name .. " wurde von " .. killer.DisplayName .. " besiegt!", Color3.fromRGB(255, 210, 60))
				end
			end
		end
	end
end

function EnemyService.PlayerAttack(player: Player, damage: number, range: number)
	local now = os.clock()
	if (attackCooldown[player] or 0) > now then
		return
	end
	attackCooldown[player] = now + 0.38
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return
	end
	local look = root.CFrame.LookVector * Vector3.new(1, 0, 1)
	look = if look.Magnitude > 0 then look.Unit else Vector3.new(0, 0, -1)
	for _, enemy in table.clone(enemies) do
		local offset = (enemy.pos - root.Position) * Vector3.new(1, 0, 1)
		local reach = range + enemy.height * 0.3
		local dist = offset.Magnitude
		local vertical = math.abs(enemy.pos.Y - root.Position.Y)
		if dist <= reach and vertical < 15 + enemy.height and (dist < 4 or look:Dot(offset.Unit) > 0.15) then
			enemy.hp -= damage
			enemy.lastHitBy = player
			ctx.Popup(player, enemy.pos + Vector3.new(rng:NextNumber(-1.5, 1.5), enemy.height + 0.5, 0), Util.Format(damage), Color3.fromRGB(255, 255, 255))
			-- Rückstoß (Bosse kaum)
			if dist > 0.1 then
				enemy.pos += offset.Unit * (if enemy.isBoss then 0.3 else 2.2)
			end
			local hl = Instance.new("Highlight")
			hl.FillColor = Color3.fromRGB(255, 60, 60)
			hl.FillTransparency = 0.3
			hl.OutlineTransparency = 1
			hl.Parent = enemy.model
			Debris:AddItem(hl, 0.12)
			if enemy.hp <= 0 then
				kill(enemy)
			else
				enemy.fill.Size = UDim2.fromScale(math.max(enemy.hp / enemy.maxHp, 0), 1)
				enemy.hpText.Text = Util.Format(enemy.hp)
			end
		end
	end
end

function EnemyService.SpawnAmbush(planet: any, at: Vector3, count: number)
	for i = 1, count do
		local id = planet.def.enemies[rng:NextInteger(1, #planet.def.enemies)]
		local a = i / count * math.pi * 2
		spawnEnemy(planet, id, false, at + Vector3.new(math.cos(a) * 10, 0, math.sin(a) * 10), true)
	end
end

function EnemyService.CleanupPlayer(player: Player)
	attackCooldown[player] = nil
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

function EnemyService.Init(c: any)
	ctx = c
	for _, planet in ctx.World.planets do
		bossNextSpawn[planet.index] = os.clock() + 20
		for _ = 1, planet.def.maxEnemies do
			spawnEnemy(planet, planet.def.enemies[rng:NextInteger(1, #planet.def.enemies)], false)
		end
	end

	-- Nachschub + Bosse
	task.spawn(function()
		while true do
			task.wait(3)
			local now = os.clock()
			for _, planet in ctx.World.planets do
				if countFor(planet.index) < planet.def.maxEnemies then
					spawnEnemy(planet, planet.def.enemies[rng:NextInteger(1, #planet.def.enemies)], false)
				end
				local bossId = planet.def.boss
				if bossId and not bossAlive[planet.index] and now >= bossNextSpawn[planet.index] then
					bossAlive[planet.index] = true
					spawnEnemy(planet, bossId, true, planet.center + Vector3.new(0, 0, -planet.radius * 0.35))
					for _, t in playersOnPlanet(planet) do
						ctx.Notify(t.player, "⚠️ BOSS: " .. Config.Enemies[bossId].name .. " ist erschienen!", Color3.fromRGB(255, 80, 80))
						ctx.Sound(t.player, "boss")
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
		local step = acc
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
