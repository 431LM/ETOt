-- SnowService: Schneeflocken sammeln, rollender Schneeball, Start zur Rampe und Flug zum Planeten.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")

local Config = require(ReplicatedStorage.Shared.Config)
local Util = require(ReplicatedStorage.Shared.Util)
local Models = require(script.Parent.Models)

local SnowService = {}

local ctx: any
local rng = Random.new()
local flakeFolder: Folder
local flakeCount = 0
local balls: { [Player]: { part: Part, last: Vector3, rot: CFrame } } = {}
local ballFolder: Folder

local function ballDiameter(snow: number): number
	return math.clamp(2 + snow ^ 0.38, 2, 26)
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

	local taken = false
	flake.Touched:Connect(function(hit)
		if taken then
			return
		end
		local character = hit:FindFirstAncestorOfClass("Model")
		local player = character and Players:GetPlayerFromCharacter(character)
		if not player then
			return
		end
		local data = ctx.Data.Get(player)
		if not data then
			return
		end
		taken = true
		local amount = Config.SnowPerFlake(data.upgrades.growth or 0) * ctx.SnowMult(player)
		if golden then
			amount *= Config.GoldenFlakeMult
		end
		data.snow += amount
		ctx.Popup(player, flake.Position + Vector3.new(0, 2, 0), "+" .. Util.Format(amount) .. " ❄️", if golden then Color3.fromRGB(255, 220, 80) else Color3.fromRGB(170, 230, 255))
		ctx.Sound(player, if golden then "golden" else "flake")
		ctx.MarkDirty(player)
		flake:Destroy()
		flakeCount -= 1
		task.delay(rng:NextNumber(2, 5), spawnFlake)
	end)
	flake.Parent = flakeFolder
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
			local part = Models.Snowball(2)
			part.Parent = ballFolder
			b = { part = part, last = root.Position, rot = CFrame.identity }
			balls[player] = b
		end
		local d = ballDiameter(data.snow)
		b.part.Size = Vector3.new(d, d, d)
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
	ctx.MarkDirty(player)

	ctx.Flying[player] = true
	removeBall(player)
	local ball = Models.Snowball(math.min(diameter, 14))
	local fire = Instance.new("Fire")
	fire.Size = 12
	fire.Heat = 20
	fire.Color = Color3.fromRGB(255, 140, 40)
	fire.SecondaryColor = Color3.fromRGB(255, 230, 120)
	fire.Parent = ball
	ball.Parent = ballFolder

	local duration = 4.5
	ctx.Remotes.LaunchFX:FireClient(player, target.def.name, duration)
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
	ctx.Notify(player, "🌍 Gelandet auf " .. target.def.name .. "!", target.def.accentColor)
	if firstTime then
		ctx.Notify(player, "🔓 Neuer Planet! Über „Planeten“ kannst du jetzt jederzeit hierher reisen.", Color3.fromRGB(120, 255, 160))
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
end

return SnowService
