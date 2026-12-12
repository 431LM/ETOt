-- SnowService: Schneeflocken sammeln, rollender Schneeball, Start zur Rampe und Flug zum Planeten.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")

local Config = require(ReplicatedStorage.Shared.Config)
local Util = require(ReplicatedStorage.Shared.Util)
local Models = require(ReplicatedStorage.Shared.Models)

local SnowService = {}

local ctx: any
local rng = Random.new()
local flakeFolder: Folder
local flakeCount = 0
local balls: { [Player]: { part: Part, last: Vector3, rot: CFrame } } = {}
local flakes: { [Part]: boolean } = {}
local MAGNET_RANGE = 22
local ballFolder: Folder

local collectFlake: (Part, Player) -> ()

local function ballDiameter(snow: number): number
	return Config.BallDiameter(snow)
end

local function spawnFlake()
	local golden = rng:NextNumber() < Config.GoldenFlakeChance
	local min, max = Config.SnowfieldMin, Config.SnowfieldMax
	local flake = Instance.new("Part")
	flake.Name = if golden then "GoldenFlake" else "Flake"
	flake.Shape = Enum.PartType.Ball
	flake.Size = if golden then Vector3.new(3, 3, 3) else Vector3.new(1.8, 1.8, 1.8)
	flake.Material = Enum.Material.Neon
	flake.Color = if golden then Color3.fromRGB(255, 210, 60) else Color3.fromRGB(150, 220, 255)
	flake.Anchored = true
	flake.CanCollide = false
	flake.CanQuery = false
	flake.Position = Vector3.new(rng:NextNumber(min.X, max.X), 2.2, rng:NextNumber(min.Z, max.Z))
	flake:SetAttribute("Golden", golden)
	if golden then
		local light = Instance.new("PointLight")
		light.Color = flake.Color
		light.Range = 10
		light.Parent = flake
	end
	flakeCount += 1
	flakes[flake] = true

	flake.Touched:Connect(function(hit)
		local character = hit:FindFirstAncestorOfClass("Model")
		local player = character and Players:GetPlayerFromCharacter(character)
		if player then
			collectFlake(flake, player)
		end
	end)
	flake.Parent = flakeFolder
end

collectFlake = function(flake: Part, player: Player)
	if not flakes[flake] then
		return
	end
	local data = ctx.Data.Get(player)
	if not data then
		return
	end
	flakes[flake] = nil
	local golden = flake:GetAttribute("Golden") == true
	local oldDiameter = ballDiameter(data.snow)
	local amount = math.floor(Config.SnowPerFlake(data.upgrades.growth or 0) * ctx.SnowMult(player))
	if golden then
		amount *= Config.GoldenFlakeMult
		data.stats.goldenFlakes = (data.stats.goldenFlakes or 0) + 1
	end
	data.snow += amount
	ctx.Popup(player, flake.Position + Vector3.new(0, 2, 0), "+" .. Util.Format(amount), if golden then Color3.fromRGB(255, 222, 140) else Color3.fromRGB(190, 240, 255), golden)
	ctx.Sound(player, if golden then "golden" else "flake")
	if golden then
		ctx.FX(flake.Position, { kind = "golden", at = flake.Position, amount = amount }, player)
	end
	-- Wachstums-Effekt, wenn der Ball sichtbar größer wird
	local b = balls[player]
	if b and math.floor(ballDiameter(data.snow)) > math.floor(oldDiameter) then
		ctx.FX(b.part.Position, { kind = "grow", at = b.part.Position, size = ballDiameter(data.snow) }, player)
	end
	ctx.Progress.Track(player, "flake", "any", 1)
	ctx.Progress.Track(player, "flakes", "any", 1)
	if golden then
		ctx.Progress.Track(player, "golden", "any", 1)
	end
	ctx.MarkDirty(player)
	flake:Destroy()
	flakeCount -= 1
	task.delay(rng:NextNumber(2, 5), spawnFlake)
end

local function removeBall(player: Player)
	local b = balls[player]
	if b then
		b.part:Destroy()
		balls[player] = nil
	end
end

local function updateBalls()
	for _, player in Players:GetPlayers() do
		local data = ctx.Data.Get(player)
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not data or not root or data.snow <= 0 or root.Position.Y > 300 or ctx.Flying[player] then
			if not ctx.Flying[player] then
				removeBall(player)
			end
			continue
		end
		local b = balls[player]
		if not b then
			local skin = if ctx.Monetization.OwnsBallSkin(player, data.equippedBall) then data.equippedBall else "snow"
			local part = Models.Snowball(2, skin)
			part.Parent = ballFolder
			b = { part = part, last = root.Position, rot = CFrame.identity }
			balls[player] = b
		end
		local d = ballDiameter(data.snow)
		if math.abs(b.part.Size.X - d) > 0.01 then
			Models.ResizeSnowball(b.part, d)
		end
		local look = root.CFrame.LookVector * Vector3.new(1, 0, 1)
		look = if look.Magnitude > 0 then look.Unit else Vector3.new(0, 0, -1)
		local pos = Vector3.new(root.Position.X, d / 2, root.Position.Z) + look * (d / 2 + 2)
		local moved = (pos - b.last) * Vector3.new(1, 0, 1)
		if moved.Magnitude > 0.05 and moved.Magnitude < 20 then
			local axis = Vector3.yAxis:Cross(moved.Unit)
			b.rot = CFrame.fromAxisAngle(axis, moved.Magnitude / (d / 2)) * b.rot
		end
		b.last = pos
		b.part.CFrame = CFrame.new(pos) * b.rot
	end
end

local function bezier(p0: Vector3, p1: Vector3, p2: Vector3, t: number): Vector3
	local u = 1 - t
	return p0 * (u * u) + p1 * (2 * u * t) + p2 * (t * t)
end

function SnowService.RefreshSkin(player: Player)
	removeBall(player)
end

function SnowService.IsNearRamp(player: Player): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	return root ~= nil and (root.Position - Config.RampPosition).Magnitude <= 40
end

function SnowService.Launch(player: Player)
	local data = ctx.Data.Get(player)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not data or not root or not humanoid or humanoid.Health <= 0 or ctx.Flying[player] then
		return
	end

	local power = Config.LaunchPower(data.snow, data.upgrades.booster or 0)
	local planets = ctx.World.planets
	local first = planets[1].def.required
	if power < first then
		ctx.Notify(player, string.format("Zu wenig Startkraft! %s / %s – sammle Schneeflocken im Schneefeld ❄️", Util.Format(power), Util.Format(first)), Color3.fromRGB(255, 140, 140))
		return
	end
	local target = planets[1]
	for _, planet in planets do
		if power >= planet.def.required then
			target = planet
		end
	end

	local firstTime = target.index > data.maxPlanet
	if firstTime then
		data.maxPlanet = target.index
		ctx.UpdateLeaderstats(player)
	end
	local diameter = ballDiameter(data.snow)
	data.snow = 0
	data.stats.launches = (data.stats.launches or 0) + 1
	ctx.MarkDirty(player)
	ctx.Progress.Track(player, "launch", tostring(target.index), 1)
	ctx.Progress.AddXp(player, Config.Xp.launch)
	ctx.FX(Config.RampPosition, { kind = "launch", at = ctx.World.rampTop }, nil, 600)

	ctx.Flying[player] = true
	removeBall(player)
	local skin = if ctx.Monetization.OwnsBallSkin(player, data.equippedBall) then data.equippedBall else "snow"
	local ball = Models.Snowball(math.min(diameter, 14), skin)
	local fire = Instance.new("Fire")
	fire.Size = 12
	fire.Heat = 20
	fire.Color = Color3.fromRGB(255, 140, 40)
	fire.SecondaryColor = Color3.fromRGB(255, 230, 120)
	fire.Parent = ball
	-- Kometenschweif: cyanfarbener Lichtstreifen + Funken, damit der Start wie ein Ereignis wirkt
	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, ball.Size.Y * 0.45, 0)
	a0.Parent = ball
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, -ball.Size.Y * 0.45, 0)
	a1.Parent = ball
	local trail = Instance.new("Trail")
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = 0.9
	trail.LightEmission = 1
	trail.FaceCamera = true
	trail.Color = ColorSequence.new(Color3.fromRGB(236, 246, 255), Color3.fromRGB(96, 232, 255))
	trail.Transparency = NumberSequence.new(0.1, 1)
	trail.Parent = ball
	local sparks = Instance.new("ParticleEmitter")
	sparks.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparks.Color = ColorSequence.new(Color3.fromRGB(150, 240, 255), Color3.fromRGB(255, 222, 140))
	sparks.LightEmission = 1
	sparks.Size = NumberSequence.new(1.2, 0)
	sparks.Rate = 60
	sparks.Lifetime = NumberRange.new(0.5, 1)
	sparks.Speed = NumberRange.new(2, 6)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Parent = ball
	ball.Parent = ballFolder

	local duration = 4.5
	ctx.Remotes.LaunchFX:FireClient(player, target.def.name, duration, target.index)
	ctx.Sound(player, "launch")

	root.Anchored = true
	local p0 = ctx.World.rampTop + Vector3.new(0, ball.Size.Y / 2 + 3, 0)
	local p2 = target.landing.Position + Vector3.new(0, 30, 0)
	local p1 = (p0 + p2) / 2 + Vector3.new(0, 700, 0)
	local start = os.clock()
	while true do
		local t = math.clamp((os.clock() - start) / duration, 0, 1)
		local eased = 1 - (1 - t) ^ 2
		local pos = bezier(p0, p1, p2, eased)
		local ahead = bezier(p0, p1, p2, math.min(eased + 0.02, 1))
		local dir = ahead - pos
		local cf = if dir.Magnitude > 0.01 then CFrame.lookAt(pos, pos + dir) else CFrame.new(pos)
		if not root.Parent then
			break
		end
		root.CFrame = cf
		ball.CFrame = cf * CFrame.new(0, -(ball.Size.Y / 2 + 3), 0) * CFrame.Angles(-t * 40, 0, 0)
		if t >= 1 then
			break
		end
		RunService.Heartbeat:Wait()
	end

	-- Landung: Schneeball zerplatzt
	local burst = Instance.new("ParticleEmitter")
	burst.Color = ColorSequence.new(Color3.new(1, 1, 1))
	burst.Size = NumberSequence.new(1.5, 0)
	burst.Speed = NumberRange.new(20, 40)
	burst.SpreadAngle = Vector2.new(180, 180)
	burst.Lifetime = NumberRange.new(0.8, 1.4)
	burst.Rate = 0
	burst.Parent = ball
	ball.Transparency = 1
	fire.Enabled = false
	burst:Emit(80)
	Debris:AddItem(ball, 2)

	if root.Parent then
		root.CFrame = target.landing
		root.Anchored = false
		root.AssemblyLinearVelocity = Vector3.zero
	end
	ctx.Flying[player] = false
	ctx.LastPlanet[player] = target
	if firstTime then
		ctx.Remotes.Discover:FireClient(player, target.index)
		ctx.Notify(player, "🔓 Neuer Planet! Über „Planeten“ kannst du jetzt jederzeit hierher reisen.", Color3.fromRGB(120, 255, 160))
		ctx.Progress.CheckState(player)
	else
		ctx.Notify(player, "🌍 Gelandet auf " .. target.def.name .. "!", target.def.accentColor)
	end
end

function SnowService.CleanupPlayer(player: Player)
	removeBall(player)
end

function SnowService.Init(c: any)
	ctx = c
	flakeFolder = Instance.new("Folder")
	flakeFolder.Name = "Flakes"
	flakeFolder.Parent = ctx.World.map
	ballFolder = Instance.new("Folder")
	ballFolder.Name = "Snowballs"
	ballFolder.Parent = workspace

	for _ = 1, Config.MaxFlakes do
		spawnFlake()
	end

	ctx.World.rampPrompt.Triggered:Connect(function(player)
		SnowService.Launch(player)
	end)

	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc >= 1 / 20 then
			acc = 0
			updateBalls()
		end
	end)

	-- Auto Collect: Magnet zieht Flocken in der Nähe ein
	task.spawn(function()
		while true do
			task.wait(0.25)
			for _, player in Players:GetPlayers() do
				if ctx.Monetization.HasPass(player, "AutoCollect") then
					local character = player.Character
					local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
					if root and root.Position.Y < 100 then
						for flake in flakes do
							if (flake.Position - root.Position).Magnitude <= MAGNET_RANGE then
								collectFlake(flake, player)
							end
						end
					end
				end
			end
		end
	end)
end

return SnowService
