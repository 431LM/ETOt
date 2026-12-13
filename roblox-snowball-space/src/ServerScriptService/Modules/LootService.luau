-- LootService: alte Truhen in den Dimensionen (Münzen, Eier, verfluchte Truhen locken Monster an),
-- versteckte Schätze und Opas Tagebuchseiten (Story).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local Quests = require(ReplicatedStorage.Shared.Quests)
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
	local r = planet.radius - 16
	for _ = 1, 25 do
		local p = planet.center + Vector3.new(rng:NextNumber(-r, r), 0, rng:NextNumber(-r, r))
		if ((p - planet.safe) * Vector3.new(1, 0, 1)).Magnitude > 40 then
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
	local paid = ctx.AddCoins(player, coins, true)
	ctx.Popup(player, pos + Vector3.new(0, 5, 0), "+" .. Util.Format(paid) .. " Münzen", Color3.fromRGB(255, 220, 60), cursed)
	ctx.FX(pos, { kind = "chest", at = pos + Vector3.new(0, 3, 0), color = if cursed then Color3.fromRGB(200, 60, 255) else def.accentColor })
	ctx.Sound(player, "chest")
	data.stats.chests = (data.stats.chests or 0) + 1
	ctx.Progress.Track(player, "chest", "any", 1)
	ctx.Progress.AddXp(player, Config.Xp.chest)

	if cursed then
		ctx.Notify(player, "Die Truhe war verflucht. Etwas ist aufgewacht …", Color3.fromRGB(200, 90, 255))
		ctx.Enemies.SpawnAmbush(planet, pos, 3)
	elseif rng:NextNumber() < 0.1 then
		-- Planeten-Ei: wird in "Eier" ausgebrütet
		local eggId = Config.PlanetEgg[planet.index] or "frost"
		data.eggs[eggId] = (data.eggs[eggId] or 0) + 1
		ctx.Notify(player, Config.Eggs[eggId].name .. " gefunden! Öffne es unter „Eier“.", Color3.fromRGB(120, 255, 160))
		ctx.MarkDirty(player)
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
	local boxColor = if cursed then Color3.fromRGB(30, 14, 34) else Color3.fromRGB(52, 36, 28)
	local ribbon = if cursed then Color3.fromRGB(190, 40, 255) else Color3.fromRGB(200, 150, 70)
	piece(model, Vector3.new(5, 3.4, 4), base * CFrame.new(0, 1.7, 0), boxColor, Enum.Material.WoodPlanks)
	local lid = piece(model, Vector3.new(5.4, 1, 4.4), base * CFrame.new(0, 3.9, 0), boxColor:Lerp(Color3.new(0, 0, 0), 0.2), Enum.Material.WoodPlanks)
	lid.Name = "Lid"
	piece(model, Vector3.new(5.1, 0.4, 4.1), base * CFrame.new(0, 0.8, 0), Color3.fromRGB(30, 30, 34), Enum.Material.CorrodedMetal)
	piece(model, Vector3.new(5.1, 0.4, 4.1), base * CFrame.new(0, 2.8, 0), Color3.fromRGB(30, 30, 34), Enum.Material.CorrodedMetal)
	piece(model, Vector3.new(4.6, 0.25, 0.2), base * CFrame.new(0, 3.42, -2.05), ribbon, Enum.Material.Neon)
	local light = Instance.new("PointLight")
	light.Color = ribbon
	light.Range = 9
	light.Brightness = 0.7
	light.Parent = lid

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = if cursed then "Verfluchte Truhe öffnen" else "Öffnen"
	prompt.ObjectText = if cursed then "???" else planet.def.chestName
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

----------------------------------------------------------------------
-- Versteckte Schätze: einer pro Planet, für jeden Spieler einmal pro Tag
----------------------------------------------------------------------
local function buildTreasure(planet: any)
	local spot = planet.treasure
	if not spot then
		return
	end
	local model = Instance.new("Model")
	model.Name = "HiddenTreasure"
	local base = CFrame.new(spot)
	piece(model, Vector3.new(3, 2, 2.4), base * CFrame.new(0, 1, 0), Color3.fromRGB(255, 200, 50), Enum.Material.Foil)
	local lid = piece(model, Vector3.new(3.2, 0.7, 2.6), base * CFrame.new(0, 2.35, 0), Color3.fromRGB(255, 225, 110), Enum.Material.Foil)
	local sparkle = Instance.new("ParticleEmitter")
	sparkle.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparkle.Color = ColorSequence.new(Color3.fromRGB(255, 230, 120))
	sparkle.LightEmission = 1
	sparkle.Size = NumberSequence.new(0.4, 0)
	sparkle.Rate = 4
	sparkle.Lifetime = NumberRange.new(1, 1.5)
	sparkle.Speed = NumberRange.new(1, 2)
	sparkle.Parent = lid
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Schatz bergen"
	prompt.ObjectText = "Versteckter Schatz"
	prompt.HoldDuration = 1
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = lid
	model.Parent = planet.folder

	local key = tostring(planet.index)
	prompt.Triggered:Connect(function(player)
		local data = ctx.Data.Get(player)
		if not data then
			return
		end
		local day = math.floor(os.time() / 86400)
		if data.treasureDay ~= day then
			data.treasureDay = day
			data.treasures = {}
		end
		if data.treasures[key] then
			ctx.Notify(player, "Diesen Schatz hast du heute schon geborgen. Morgen wieder!", Color3.fromRGB(200, 210, 240))
			return
		end
		data.treasures[key] = true
		ctx.FX(spot, { kind = "chest", at = spot + Vector3.new(0, 3, 0), color = Color3.fromRGB(255, 220, 80) }, player)
		ctx.Progress.Grant(player, { coins = planet.def.chestCoins * 12, eggs = { [Config.PlanetEgg[planet.index] or "frost"] = 1 }, xp = 25 }, "Versteckter Schatz: " .. planet.def.name)
	end)
end

----------------------------------------------------------------------
-- Opas Tagebuchseiten: schweben an versteckten Orten, jede Seite erzählt ein Stück der Geschichte
----------------------------------------------------------------------
local function setupPages()
	for _, paper in ctx.World.map:GetDescendants() do
		if paper:IsA("BasePart") and paper:GetAttribute("PageId") then
			local pageId = paper:GetAttribute("PageId") :: string
			local prompt = Instance.new("ProximityPrompt")
			prompt.ActionText = "Seite lesen"
			prompt.ObjectText = "Tagebuchseite"
			prompt.HoldDuration = 0.4
			prompt.MaxActivationDistance = 10
			prompt.RequiresLineOfSight = false
			prompt.Parent = paper
			prompt.Triggered:Connect(function(player)
				local data = ctx.Data.Get(player)
				if not data then
					return
				end
				local page
				for _, pg in Quests.Pages do
					if pg.id == pageId then
						page = pg
					end
				end
				if not page then
					return
				end
				local first = not data.pages[pageId]
				data.pages[pageId] = true
				ctx.Remotes.Reward:FireClient(player, { kind = "page", id = pageId, title = page.title, text = page.text, first = first })
				if first then
					ctx.Progress.AddXp(player, Config.Xp.page)
					ctx.Progress.Track(player, "page", pageId, 1)
					ctx.Sound(player, "page")
				end
				ctx.MarkDirty(player)
			end)
		end
	end
end

function LootService.Init(c: any)
	ctx = c
	setupPages()
	for _, planet in ctx.World.planets do
		chestCount[planet.index] = 0
		for _ = 1, planet.def.maxChests do
			spawnChest(planet)
		end
		buildTreasure(planet)
	end
end

return LootService
