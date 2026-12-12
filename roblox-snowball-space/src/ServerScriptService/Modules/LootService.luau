-- LootService: Geschenk-Truhen auf den Planeten (Münzen, Monster-Eier, verfluchte Truhen mit Hinterhalt).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local Util = require(ReplicatedStorage.Shared.Util)

local LootService = {}

local ctx: any
local rng = Random.new()
local chestCount: { [number]: number } = {}

local function piece(model: Model, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = model
	return p
end

local function randomSpot(planet: any): Vector3
	for _ = 1, 25 do
		local a = rng:NextNumber(0, math.pi * 2)
		local d = rng:NextNumber(20, planet.radius - 18)
		local p = planet.center + Vector3.new(math.cos(a) * d, 0, math.sin(a) * d)
		if ((p - planet.landing.Position) * Vector3.new(1, 0, 1)).Magnitude > 30 then
			return p
		end
	end
	return planet.center
end

local spawnChest: (planet: any) -> ()

local function openChest(planet: any, model: Model, cursed: boolean, player: Player, pos: Vector3)
	local data = ctx.Data.Get(player)
	if not data then
		return
	end
	local def = planet.def
	local coins = math.floor(def.chestCoins * rng:NextNumber(0.8, 1.3) * (if cursed then 4 else 1))
	ctx.AddCoins(player, coins, true)
	ctx.Popup(player, pos + Vector3.new(0, 5, 0), "+" .. Util.Format(coins * ctx.CoinMult(player)) .. " 💰", Color3.fromRGB(255, 220, 60))
	ctx.Sound(player, "chest")

	if cursed then
		ctx.Notify(player, "💀 Verfluchte Truhe! Ein Hinterhalt!", Color3.fromRGB(200, 90, 255))
		ctx.Enemies.SpawnAmbush(planet, pos, 3)
	elseif rng:NextNumber() < 0.1 then
		-- Monster-Ei: direkt ein Monster für die Basis
		local id = def.enemies[rng:NextInteger(1, #def.enemies)]
		data.monsters[id] = (data.monsters[id] or 0) + 1
		data.totalCaptured += 1
		ctx.Notify(player, "🥚 Monster-Ei gefunden: " .. Config.Enemies[id].name .. " ist jetzt in deiner Basis!", Color3.fromRGB(120, 255, 160))
		ctx.Bases.Refresh(player)
	else
		ctx.Notify(player, "🎁 Truhe geöffnet!", Color3.fromRGB(255, 230, 120))
	end

	-- Deckel fliegt weg, dann verschwinden
	local lid = model:FindFirstChild("Lid") :: BasePart?
	if lid then
		TweenService:Create(lid, TweenInfo.new(0.5), { CFrame = lid.CFrame * CFrame.new(0, 4, 2) * CFrame.Angles(math.rad(-70), 0, 0), Transparency = 1 }):Play()
	end
	task.delay(0.6, function()
		model:Destroy()
	end)
	chestCount[planet.index] -= 1
	task.delay(Config.ChestRespawnSeconds, function()
		spawnChest(planet)
	end)
end

spawnChest = function(planet: any)
	local cursed = rng:NextNumber() < Config.CursedChestChance
	local pos = randomSpot(planet)
	local model = Instance.new("Model")
	model.Name = if cursed then "CursedChest" else "Chest"
	local yaw = CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0)
	local base = CFrame.new(pos) * yaw
	local boxColor = if cursed then Color3.fromRGB(60, 20, 80) else planet.def.accentColor
	local ribbon = if cursed then Color3.fromRGB(255, 40, 60) else Color3.fromRGB(255, 215, 60)
	piece(model, Vector3.new(5, 3.4, 4), base * CFrame.new(0, 1.7, 0), boxColor)
	local lid = piece(model, Vector3.new(5.4, 1, 4.4), base * CFrame.new(0, 3.9, 0), boxColor:Lerp(Color3.new(1, 1, 1), 0.15))
	lid.Name = "Lid"
	piece(model, Vector3.new(1, 3.5, 4.05), base * CFrame.new(0, 1.75, 0), ribbon, Enum.Material.Neon)
	piece(model, Vector3.new(5.05, 3.5, 1), base * CFrame.new(0, 1.75, 0), ribbon, Enum.Material.Neon)
	piece(model, Vector3.new(1.6, 1.2, 1.6), base * CFrame.new(0, 4.9, 0) * CFrame.Angles(0, math.rad(45), 0), ribbon, Enum.Material.Neon)
	local light = Instance.new("PointLight")
	light.Color = ribbon
	light.Range = 12
	light.Parent = lid

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = if cursed then "Verfluchte Truhe öffnen" else "Truhe öffnen"
	prompt.ObjectText = if cursed then "💀 ???" else "🎁 Geschenk"
	prompt.HoldDuration = 0.8
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = lid

	local opened = false
	prompt.Triggered:Connect(function(player)
		if opened then
			return
		end
		opened = true
		prompt.Enabled = false
		openChest(planet, model, cursed, player, pos)
	end)

	model.Parent = planet.folder
	chestCount[planet.index] = (chestCount[planet.index] or 0) + 1
end

function LootService.Init(c: any)
	ctx = c
	for _, planet in ctx.World.planets do
		chestCount[planet.index] = 0
		for _ = 1, planet.def.maxChests do
			spawnChest(planet)
		end
	end
end

return LootService
