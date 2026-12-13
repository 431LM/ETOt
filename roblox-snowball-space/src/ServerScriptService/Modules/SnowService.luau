-- SnowService: Schneehaufen im Schneefeld einsammeln, der Schneeball wächst (Torkraft), das Tor öffnet einen Riss.
-- Performance: Der Server bewegt KEINE Schneeball-Teile mehr. Er setzt nur Attribute am Spieler
-- (Snow, BallSkin, BallVisible); jeder Client rollt die Bälle selbst – flüssig und ohne Netzwerk-Ruckeln.
-- Einsammeln läuft über eine leichte Abstandsprüfung statt Touched-Events.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Util = require(ReplicatedStorage.Shared.Util)

local SnowService = {}

local ctx: any
local rng = Random.new()
local pileFolder: Folder
local piles: { [Part]: boolean } = {}
local MAGNET_RANGE = 20
local TRAVEL_SECONDS = 3.6

local function ballDiameter(snow: number): number
	return Config.BallDiameter(snow)
end

local function inSnowfield(pos: Vector3, margin: number): boolean
	local min, max = Config.SnowfieldMin, Config.SnowfieldMax
	return pos.X > min.X - margin and pos.X < max.X + margin and pos.Z > min.Z - margin and pos.Z < max.Z + margin
end

-- Ein Schneehaufen: flacher, heller Hügel mit Glitzern. Deutlich sichtbar im dunklen Feld.
local function spawnPile()
	local golden = rng:NextNumber() < Config.GoldenPileChance
	local min, max = Config.SnowfieldMin, Config.SnowfieldMax
	local pos = Vector3.new(rng:NextNumber(min.X + 4, max.X - 4), 0, rng:NextNumber(min.Z + 4, max.Z - 4))
	local pile = Instance.new("Part")
	pile.Name = if golden then "GoldenPile" else "SnowPile"
	pile.Shape = Enum.PartType.Ball
	pile.Size = if golden then Vector3.new(5, 2.6, 5) else Vector3.new(4.2, 2, 4.2)
	pile.Material = if golden then Enum.Material.Neon else Enum.Material.Snow
	pile.Color = if golden then Color3.fromRGB(255, 196, 90) else Color3.fromRGB(226, 238, 255)
	pile.Anchored = true
	pile.CanCollide = false
	pile.CanQuery = false
	pile.CanTouch = false
	pile.CastShadow = false
	pile.CFrame = CFrame.new(pos + Vector3.new(0, 0.5, 0)) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0)
	pile:SetAttribute("Golden", golden)
	local light = Instance.new("PointLight")
	light.Color = if golden then Color3.fromRGB(255, 190, 90) else Color3.fromRGB(150, 210, 255)
	light.Range = if golden then 14 else 8
	light.Brightness = if golden then 1.4 else 0.7
	light.Shadows = false
	light.Parent = pile
	local sparkle = Instance.new("ParticleEmitter")
	sparkle.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparkle.Color = ColorSequence.new(light.Color)
	sparkle.LightEmission = 1
	sparkle.Size = NumberSequence.new(if golden then 0.6 else 0.35, 0)
	sparkle.Rate = if golden then 10 else 4
	sparkle.Lifetime = NumberRange.new(0.8, 1.4)
	sparkle.Speed = NumberRange.new(1, 2.5)
	sparkle.SpreadAngle = Vector2.new(60, 60)
	sparkle.EmissionDirection = Enum.NormalId.Top
	sparkle.Parent = pile
	piles[pile] = true
	pile.Parent = pileFolder
end

local function collectPile(pile: Part, player: Player)
	if not piles[pile] then
		return
	end
	local data = ctx.Data.Get(player)
	if not data then
		return
	end
	piles[pile] = nil
	local golden = pile:GetAttribute("Golden") == true
	local oldDiameter = ballDiameter(data.snow)
	local mult = ctx.SnowMult(player)
	if workspace:GetAttribute("BlackHoleActive") then
		mult *= Config.BlackHole.snowMult
	end
	local amount = math.max(1, math.floor(Config.SnowPerPile(data.upgrades.growth or 0) * mult))
	if golden then
		amount *= Config.GoldenPileMult
		data.stats.goldenFlakes = (data.stats.goldenFlakes or 0) + 1
	end
	data.snow += amount
	player:SetAttribute("Snow", data.snow)
	ctx.Popup(player, pile.Position + Vector3.new(0, 3, 0), "+" .. Util.Format(amount) .. " Schnee", if golden then Color3.fromRGB(255, 210, 130) else Color3.fromRGB(200, 230, 255), golden)
	ctx.Sound(player, if golden then "golden" else "flake")
	ctx.FX(pile.Position, { kind = if golden then "golden" else "pile", at = pile.Position, amount = amount }, player)
	if math.floor(ballDiameter(data.snow)) > math.floor(oldDiameter) then
		ctx.FX(pile.Position, { kind = "grow", size = ballDiameter(data.snow) }, player)
	end
	ctx.Progress.Track(player, "flake", "any", 1)
	ctx.Progress.Track(player, "flakes", "any", 1)
	if golden then
		ctx.Progress.Track(player, "golden", "any", 1)
	end
	ctx.MarkDirty(player)
	pile:Destroy()
	task.delay(rng:NextNumber(2.5, 6), spawnPile)
end

function SnowService.SyncAttributes(player: Player)
	local data = ctx.Data.Get(player)
	if not data then
		return
	end
	player:SetAttribute("Snow", data.snow)
	player:SetAttribute("BallSkin", if ctx.Monetization.OwnsBallSkin(player, data.equippedBall) then data.equippedBall else "snow")
end

function SnowService.RefreshSkin(player: Player)
	SnowService.SyncAttributes(player)
end

function SnowService.IsNearRamp(player: Player): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	return root ~= nil and (root.Position - Config.PortalPosition).Magnitude <= 40
end

-- Reise in eine Dimension (über das Tor oder die Karte). Der Client spielt dazu den Riss-Übergang.
function SnowService.Travel(player: Player, target: any, viaGate: boolean)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root or ctx.Flying[player] then
		return
	end
	ctx.Flying[player] = true
	ctx.Remotes.LaunchFX:FireClient(player, target.def.name, TRAVEL_SECONDS, target.index, viaGate)
	ctx.Sound(player, "launch")
	root.Anchored = true
	-- Ziel vorladen, damit der Boden schon da ist, wenn du ankommst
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

-- Das Tor: der Schneeball wird geopfert, seine Torkraft reißt die Dimension auf.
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
	-- Ziel: die nächste noch verschlossene Dimension, wenn die Kraft reicht – sonst die tiefste erreichbare
	local target = nil
	for _, planet in planets do
		if power >= planet.def.required then
			target = planet
		end
	end
	if not target then
		local nextReq = planets[math.min(data.maxPlanet + 1, #planets)].def.required
		ctx.Notify(player, string.format("Das Tor bleibt stumm. Torkraft %s / %s – rolle Schneehaufen im Schneefeld auf.", Util.Format(power), Util.Format(nextReq)), Color3.fromRGB(220, 140, 140))
		return
	end
	if target.index <= data.maxPlanet then
		-- schon weiter gekommen: über die Karte reisen, Schnee behalten
		local nextPlanet = planets[data.maxPlanet + 1]
		if nextPlanet then
			ctx.Notify(player, string.format("Für den nächsten Riss (%s) brauchst du %s Torkraft. Bekannte Dimensionen erreichst du über „Die Risse“.", nextPlanet.def.name, Util.Format(nextPlanet.def.required)), Color3.fromRGB(200, 180, 255))
		end
		SnowService.Travel(player, planets[data.maxPlanet], true)
		return
	end

	local firstTime = target.index > data.maxPlanet
	if firstTime then
		data.maxPlanet = target.index
		ctx.UpdateLeaderstats(player)
	end
	data.snow = 0
	player:SetAttribute("Snow", 0)
	data.stats.launches = (data.stats.launches or 0) + 1
	ctx.MarkDirty(player)
	ctx.Progress.Track(player, "launch", tostring(target.index), 1)
	ctx.Progress.AddXp(player, Config.Xp.launch)
	ctx.FX(Config.PortalPosition, { kind = "launch", at = ctx.World.rampTop }, nil, 300)

	SnowService.Travel(player, target, true)
	if firstTime then
		ctx.Remotes.Discover:FireClient(player, target.index)
		ctx.Notify(player, "Ein neuer Riss. Ab jetzt kannst du über „Die Risse“ jederzeit hierher.", Color3.fromRGB(180, 160, 255))
		ctx.Progress.CheckState(player)
	end
end

function SnowService.CleanupPlayer(_player: Player) end

function SnowService.Init(c: any)
	ctx = c
	pileFolder = Instance.new("Folder")
	pileFolder.Name = "SnowPiles"
	pileFolder.Parent = ctx.World.map
	for _ = 1, Config.MaxPiles do
		spawnPile()
	end

	ctx.World.rampPrompt.Triggered:Connect(function(player)
		SnowService.Launch(player)
	end)

	-- Einsammeln: Abstand Spieler/Ball zu Haufen. Der Ball wird größer, also wächst auch die Reichweite.
	task.spawn(function()
		while true do
			task.wait(0.15)
			for _, player in Players:GetPlayers() do
				local data = ctx.Data.Get(player)
				local character = player.Character
				local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
				if not data or not root or ctx.Flying[player] or not inSnowfield(root.Position, 10) then
					continue
				end
				local reach = 4 + ballDiameter(data.snow) * 0.6
				if ctx.Monetization.HasPass(player, "AutoCollect") then
					reach = math.max(reach, MAGNET_RANGE)
				end
				local flat = Vector3.new(root.Position.X, 0, root.Position.Z)
				for pile in piles do
					local pp = pile.Position
					if (Vector3.new(pp.X, 0, pp.Z) - flat).Magnitude <= reach then
						collectPile(pile, player)
					end
				end
			end
		end
	end)
end

return SnowService
