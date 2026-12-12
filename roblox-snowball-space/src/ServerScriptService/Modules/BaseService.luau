-- BaseService: Grundstücke, Monster-Sockel, Tresor (Münzen pro Sekunde), Basis-Deko je Ausbaustufe.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage.Shared.Config)
local Util = require(ReplicatedStorage.Shared.Util)
local Models = require(script.Parent.Models)
local WorldBuilder = require(script.Parent.WorldBuilder)

local BaseService = {}

type Pedestal = {
	part: Part,
	ring: Part,
	label: TextLabel,
	display: Model?,
	fx: Folder?,
	monsterId: string?,
	cf: CFrame,
}

type Plot = {
	index: number,
	origin: CFrame,
	owner: Player?,
	folder: Folder,
	decor: Folder,
	decorLevel: number,
	pedestals: { Pedestal },
	signLabel: TextLabel,
	vaultLabel: TextLabel,
	vault: Part,
	vaultBase: CFrame,
	baseIncome: number, -- ohne Multiplikatoren
	income: number, -- aktuell pro Sekunde (mit Pässen, Boosts, Event)
	signature: string,
}

local ctx: any
local plots: { Plot } = {}
local playerPlot: { [Player]: Plot } = {}
local vaultDebounce: { [Player]: number } = {}
local tickCount = 0

local LOCKED_COLOR = Color3.fromRGB(70, 75, 90)
local OPEN_COLOR = Color3.fromRGB(235, 238, 245)
local COLS, ROWS = 7, 4

local function make(className: string, parent: Instance, props: { [string]: any }): any
	local inst = Instance.new(className)
	for k, v in props do
		(inst :: any)[k] = v
	end
	inst.Parent = parent
	return inst
end

local function showLabel(label: TextLabel, visible: boolean)
	local gui = label.Parent
	if gui and gui:IsA("BillboardGui") then
		gui.Enabled = visible
	end
end

local function buildPlot(index: number, origin: CFrame): Plot
	local folder = Instance.new("Folder")
	folder.Name = "Plot" .. index
	folder.Parent = ctx.World.map

	local half = Config.PlotSize / 2
	local wallColor = Color3.fromRGB(150, 90, 60)
	-- Boden der Basis, damit sie sich vom Schnee abhebt
	make("Part", folder, { Name = "Floor", Anchored = true, Size = Vector3.new(Config.PlotSize - 2, 0.4, Config.PlotSize - 2), CFrame = origin * CFrame.new(0, 0.2, 0), Color = Color3.fromRGB(205, 215, 230), Material = Enum.Material.Slate })
	make("Part", folder, { Anchored = true, Size = Vector3.new(Config.PlotSize, 3, 1), CFrame = origin * CFrame.new(0, 2.5, half - 0.5), Color = wallColor, Material = Enum.Material.Wood, Name = "Fence" })
	for _, s in { -1, 1 } do
		make("Part", folder, { Anchored = true, Size = Vector3.new(1, 3, Config.PlotSize), CFrame = origin * CFrame.new(s * (half - 0.5), 2.5, 0), Color = wallColor, Material = Enum.Material.Wood, Name = "Fence" })
		make("Part", folder, { Anchored = true, Size = Vector3.new(half - 10, 3, 1), CFrame = origin * CFrame.new(s * (10 + (half - 10) / 2), 2.5, -half + 0.5), Color = wallColor, Material = Enum.Material.Wood, Name = "Fence" })
		make("Part", folder, { Anchored = true, Size = Vector3.new(1.5, 14, 1.5), CFrame = origin * CFrame.new(s * 10, 7, -half + 0.5), Color = Color3.fromRGB(220, 40, 50), Material = Enum.Material.SmoothPlastic })
	end
	local beam = make("Part", folder, { Anchored = true, Size = Vector3.new(21.5, 2, 1.5), CFrame = origin * CFrame.new(0, 14, -half + 0.5), Color = Color3.fromRGB(250, 250, 250), Material = Enum.Material.SmoothPlastic })
	local signLabel = WorldBuilder.Billboard(beam, "Freies Grundstück", Color3.fromRGB(255, 255, 255), UDim2.fromScale(20, 3), 3, 250)

	-- 28 Sockel (7 × 4)
	local pedestals = {}
	for row = 0, ROWS - 1 do
		for col = 0, COLS - 1 do
			local cf = origin * CFrame.new(-39 + col * 13, 1.7, -14 + row * 15)
			local ped = make("Part", folder, {
				Name = "Pedestal",
				Anchored = true,
				Shape = Enum.PartType.Cylinder,
				Size = Vector3.new(1.4, 9, 9),
				CFrame = cf * CFrame.Angles(0, 0, math.rad(90)),
				Color = LOCKED_COLOR,
				Material = Enum.Material.Marble,
			})
			local ring = make("Part", folder, {
				Anchored = true,
				CanCollide = false,
				Shape = Enum.PartType.Cylinder,
				Size = Vector3.new(1.0, 9.6, 9.6),
				CFrame = cf * CFrame.new(0, -0.3, 0) * CFrame.Angles(0, 0, math.rad(90)),
				Color = Color3.fromRGB(50, 52, 62),
				Material = Enum.Material.Neon,
			})
			local label = WorldBuilder.Billboard(ped, "", Color3.fromRGB(200, 200, 210), UDim2.fromScale(8, 2.2), 1.5, 70)
			showLabel(label, false)
			table.insert(pedestals, { part = ped, ring = ring, label = label, cf = cf })
		end
	end

	-- Tresor (vorne links, neben dem Eingang)
	local vaultBase = origin * CFrame.new(-30, 2.2, -42)
	local vault = make("Part", folder, {
		Name = "Vault",
		Anchored = true,
		Size = Vector3.new(9, 4, 6),
		CFrame = vaultBase,
		Color = Color3.fromRGB(255, 200, 40),
		Material = Enum.Material.Foil,
	})
	make("Part", folder, { Anchored = true, CanCollide = false, Size = Vector3.new(9.4, 0.6, 6.4), CFrame = vaultBase * CFrame.new(0, 2.2, 0), Color = Color3.fromRGB(255, 240, 150), Material = Enum.Material.Neon })
	local vaultLight = Instance.new("PointLight")
	vaultLight.Color = Color3.fromRGB(255, 210, 80)
	vaultLight.Range = 18
	vaultLight.Brightness = 1.5
	vaultLight.Parent = vault
	local vaultLabel = WorldBuilder.Billboard(vault, "💰 Tresor", Color3.fromRGB(255, 230, 120), UDim2.fromScale(12, 3.6), 5, 120)
	showLabel(vaultLabel, false)

	local decor = Instance.new("Folder")
	decor.Name = "Decor"
	decor.Parent = folder

	local plot: Plot = {
		index = index,
		origin = origin,
		owner = nil,
		folder = folder,
		decor = decor,
		decorLevel = -1,
		pedestals = pedestals,
		signLabel = signLabel,
		vaultLabel = vaultLabel,
		vault = vault,
		vaultBase = vaultBase,
		baseIncome = 0,
		income = 0,
		signature = "",
	}

	vault.Touched:Connect(function(hit)
		local owner = plot.owner
		if not owner then
			return
		end
		local character = hit:FindFirstAncestorOfClass("Model")
		if not character or Players:GetPlayerFromCharacter(character) ~= owner then
			return
		end
		BaseService.CollectVault(owner)
	end)

	return plot
end

----------------------------------------------------------------------
-- Deko je Basis-Stufe (Config.BaseDecorText)
----------------------------------------------------------------------
local function buildDecor(plot: Plot, level: number)
	if plot.decorLevel == level then
		return
	end
	plot.decorLevel = level
	plot.decor:ClearAllChildren()
	local o = plot.origin
	local half = Config.PlotSize / 2
	local f = plot.decor
	local function p(props: { [string]: any }): Part
		props.Anchored = true
		props.CanQuery = false
		return make("Part", f, props)
	end
	if level >= 1 then
		-- Lichterketten auf dem Zaun
		local colors = { Color3.fromRGB(255, 60, 60), Color3.fromRGB(60, 255, 120), Color3.fromRGB(255, 210, 60), Color3.fromRGB(80, 170, 255) }
		local n = 0
		for x = -half + 4, half - 4, 6 do
			n += 1
			p({ Shape = Enum.PartType.Ball, Size = Vector3.new(0.9, 0.9, 0.9), CFrame = o * CFrame.new(x, 4.4, half - 0.5), Color = colors[n % 4 + 1], Material = Enum.Material.Neon, CanCollide = false })
		end
	end
	if level >= 2 then
		for _, s in { -1, 1 } do
			for z = -40, 30, 18 do
				p({ Size = Vector3.new(0.6, 6, 0.6), CFrame = o * CFrame.new(s * 6, 3.2, z), Color = Color3.fromRGB(30, 30, 35), Material = Enum.Material.Metal })
				local lamp = p({ Shape = Enum.PartType.Ball, Size = Vector3.new(1.4, 1.4, 1.4), CFrame = o * CFrame.new(s * 6, 6.6, z), Color = Color3.fromRGB(255, 220, 140), Material = Enum.Material.Neon, CanCollide = false })
				make("PointLight", lamp, { Range = 12, Brightness = 1.2, Color = Color3.fromRGB(255, 210, 140) })
			end
		end
	end
	if level >= 3 then
		local base = o * CFrame.new(32, 0.4, -40)
		for i, s in { 9, 7, 5, 3 } do
			p({ Shape = Enum.PartType.Ball, Size = Vector3.new(s, s, s), CFrame = base * CFrame.new(0, i * 2.6, 0), Color = Color3.fromRGB(30, 110, 50), Material = Enum.Material.Grass })
		end
		p({ Size = Vector3.new(1.6, 1.6, 1.6), CFrame = base * CFrame.new(0, 13.4, 0) * CFrame.Angles(0, 0, math.rad(45)), Color = Color3.fromRGB(255, 220, 60), Material = Enum.Material.Neon })
	end
	if level >= 4 then
		p({ Size = Vector3.new(10, 0.15, 60), CFrame = o * CFrame.new(0, 0.48, -18), Color = Color3.fromRGB(170, 20, 35), Material = Enum.Material.Fabric, CanCollide = false })
	end
	if level >= 5 then
		for _, s in { -1, 1 } do
			p({ Size = Vector3.new(3, 8, 3), CFrame = o * CFrame.new(s * 44, 4.4, 40) * CFrame.Angles(0, math.rad(45), 0), Color = Color3.fromRGB(170, 225, 255), Material = Enum.Material.Ice, Transparency = 0.2 })
			p({ Shape = Enum.PartType.Ball, Size = Vector3.new(4, 4, 4), CFrame = o * CFrame.new(s * 44, 10, 40), Color = Color3.fromRGB(190, 235, 255), Material = Enum.Material.Ice, Transparency = 0.2 })
		end
	end
	if level >= 6 then
		for _, s in { -1, 1 } do
			p({ Size = Vector3.new(1.2, 0.6, Config.PlotSize), CFrame = o * CFrame.new(s * (half - 0.5), 4.3, 0), Color = Color3.fromRGB(255, 200, 50), Material = Enum.Material.Foil, CanCollide = false })
		end
		p({ Size = Vector3.new(Config.PlotSize, 0.6, 1.2), CFrame = o * CFrame.new(0, 4.3, half - 0.5), Color = Color3.fromRGB(255, 200, 50), Material = Enum.Material.Foil, CanCollide = false })
	end
	if level >= 7 then
		for _, s in { -1, 1 } do
			local fountain = p({ Size = Vector3.new(2, 1, 2), CFrame = o * CFrame.new(s * 10, 1, -44), Color = Color3.fromRGB(60, 60, 70), Material = Enum.Material.Metal })
			make("ParticleEmitter", fountain, {
				Texture = "rbxasset://textures/particles/sparkles_main.dds",
				Color = ColorSequence.new(Color3.fromRGB(255, 220, 90), Color3.fromRGB(255, 120, 60)),
				LightEmission = 1,
				Size = NumberSequence.new(0.6, 0),
				Rate = 25,
				Lifetime = NumberRange.new(0.8, 1.2),
				Speed = NumberRange.new(14, 18),
				SpreadAngle = Vector2.new(12, 12),
				Acceleration = Vector3.new(0, -25, 0),
				EmissionDirection = Enum.NormalId.Top,
			})
		end
	end
	if level >= 8 then
		for i = 0, 10 do
			local a = math.pi * i / 10
			p({ Size = Vector3.new(2, 2, 1.2), CFrame = o * CFrame.new(math.cos(a) * 14, 16 + math.sin(a) * 8, -half + 0.5), Color = Color3.fromHSV(0.35 + i / 30, 0.7, 1), Material = Enum.Material.Neon, CanCollide = false, Transparency = 0.2 })
		end
	end
	if level >= 9 then
		local pyr = p({ Size = Vector3.new(5, 7, 5), CFrame = o * CFrame.new(-32, 4, 40) * CFrame.Angles(0, math.rad(45), 0), Color = Color3.fromRGB(170, 120, 255), Material = Enum.Material.Glass, Transparency = 0.3 })
		make("PointLight", pyr, { Range = 16, Brightness = 2, Color = Color3.fromRGB(170, 120, 255) })
	end
	if level >= 10 then
		local throne = p({ Size = Vector3.new(12, 1.2, 10), CFrame = o * CFrame.new(0, 0.9, 42), Color = Color3.fromRGB(255, 200, 50), Material = Enum.Material.Foil })
		make("ParticleEmitter", throne, {
			Texture = "rbxasset://textures/particles/sparkles_main.dds",
			Color = ColorSequence.new(Color3.fromRGB(255, 230, 120)),
			LightEmission = 1,
			Size = NumberSequence.new(0.8, 0),
			Rate = 12,
			Lifetime = NumberRange.new(1, 2),
			Speed = NumberRange.new(2, 4),
			EmissionDirection = Enum.NormalId.Top,
		})
	end
end

----------------------------------------------------------------------
-- Effekte am Sockel je Seltenheit
----------------------------------------------------------------------
local function pedestalFx(ped: Pedestal, rarity: string?)
	if ped.fx then
		ped.fx:Destroy()
		ped.fx = nil
	end
	if not rarity then
		return
	end
	local fx = Config.RarityFx[rarity] or 0
	local color = Config.RarityColors[rarity] or OPEN_COLOR
	local folder = Instance.new("Folder")
	folder.Name = "Fx"
	-- kleine Münz-Funken: "dieses Monster verdient Geld"
	local anchor = make("Part", folder, { Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, Transparency = 1, Size = Vector3.new(6, 0.2, 6), CFrame = ped.cf * CFrame.new(0, 1, 0) })
	make("ParticleEmitter", anchor, {
		Texture = "rbxasset://textures/particles/sparkles_main.dds",
		Color = ColorSequence.new(Color3.fromRGB(255, 215, 70)),
		LightEmission = 0.8,
		Size = NumberSequence.new(0.5, 0),
		Rate = 2 + fx * 3,
		Lifetime = NumberRange.new(1, 1.6),
		Speed = NumberRange.new(2, 4),
		EmissionDirection = Enum.NormalId.Top,
	})
	if fx >= 1 then
		make("PointLight", anchor, { Color = color, Range = 10 + fx * 4, Brightness = 1 + fx * 0.6 })
	end
	if fx >= 3 then
		local pillar = make("Part", folder, {
			Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false,
			Shape = Enum.PartType.Cylinder, Material = Enum.Material.Neon, Color = color, Transparency = 0.75,
			Size = Vector3.new(30, 7, 7), CFrame = ped.cf * CFrame.new(0, 15, 0) * CFrame.Angles(0, 0, math.rad(90)),
		})
		TweenService:Create(pillar, TweenInfo.new(1.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Transparency = 0.9 }):Play()
	end
	folder.Parent = ped.part
	ped.fx = folder
end

function BaseService.Init(c: any)
	ctx = c
	for i, origin in ctx.World.plotOrigins do
		plots[i] = buildPlot(i, origin)
	end
end

local function updateVaultLabel(plot: Plot, data: any)
	plot.vaultLabel.Text = string.format("💰 %s\n+%s/s", Util.Format(data.vault), Util.Format(plot.income))
end

function BaseService.CollectVault(player: Player, silent: boolean?)
	local data = ctx.Data.Get(player)
	local plot = playerPlot[player]
	if not data or not plot then
		return
	end
	local now = os.clock()
	if not silent and (vaultDebounce[player] or 0) > now then
		return
	end
	vaultDebounce[player] = now + 1
	local amount = math.floor(data.vault)
	if amount < 1 then
		return
	end
	data.vault -= amount
	ctx.AddCoins(player, amount, false)
	if not silent then
		ctx.Sound(player, "collect")
		ctx.FX(plot.vault.Position, { kind = "vault", at = plot.vault.Position + Vector3.new(0, 3, 0), amount = amount }, player)
		-- Tresor hüpft
		plot.vault.CFrame = plot.vaultBase * CFrame.new(0, 0.8, 0)
		TweenService:Create(plot.vault, TweenInfo.new(0.5, Enum.EasingStyle.Bounce), { CFrame = plot.vaultBase }):Play()
	end
	ctx.Progress.Track(player, "vault", "any", amount)
	updateVaultLabel(plot, data)
end

-- Welche Monster werden ausgestellt? Die mit dem höchsten Einkommen zuerst.
local function displayedMonsters(data: any, slots: number): { string }
	local ids = {}
	for id, count in data.monsters do
		if count > 0 and Config.Enemies[id] then
			table.insert(ids, id)
		end
	end
	table.sort(ids, function(a, b)
		return Config.Enemies[a].income > Config.Enemies[b].income
	end)
	local result = {}
	for _, id in ids do
		for _ = 1, data.monsters[id] do
			if #result >= slots then
				return result
			end
			table.insert(result, id)
		end
	end
	return result
end
BaseService.DisplayedMonsters = displayedMonsters

local function recalcIncome(player: Player, plot: Plot, data: any)
	plot.income = plot.baseIncome * ctx.CoinMult(player, true)
	data.lastIncome = plot.baseIncome * ctx.CoinMult(player, false) -- Offline: nur dauerhafte Boni
end

function BaseService.Refresh(player: Player)
	local data = ctx.Data.Get(player)
	local plot = playerPlot[player]
	if not data or not plot then
		return
	end
	local baseLevel = data.upgrades.base or 0
	local slots = ctx.Monetization.Slots(player)
	local shown = displayedMonsters(data, slots)

	local income = 0
	for _, id in shown do
		income += Config.Enemies[id].income
	end
	plot.baseIncome = income * Config.BaseIncomeMult(baseLevel)
	recalcIncome(player, plot, data)
	buildDecor(plot, baseLevel)

	local signature = slots .. "|" .. baseLevel .. "|" .. table.concat(shown, ",")
	if signature ~= plot.signature then
		plot.signature = signature
		for i, ped in plot.pedestals do
			local id = shown[i]
			if ped.monsterId ~= id or not id then
				if ped.display then
					ped.display:Destroy()
					ped.display = nil
				end
				ped.monsterId = id
				if id then
					local def = Config.Enemies[id]
					local model = Models.Build(id, math.clamp(def.scale * 0.75, 0.6, 1.7))
					local top = ped.part.Position + Vector3.new(0, 0.7, 0)
					local look = (plot.origin * CFrame.new(0, 0, -100)).Position
					model:PivotTo(CFrame.lookAt(top, Vector3.new(look.X, top.Y, look.Z)))
					model.Parent = plot.folder
					ped.display = model
				end
				pedestalFx(ped, if id then Config.Enemies[id].rarity else nil)
			end
			if i > slots then
				ped.part.Color = LOCKED_COLOR
				ped.ring.Color = Color3.fromRGB(50, 52, 62)
				showLabel(ped.label, false)
			elseif id then
				local def = Config.Enemies[id]
				ped.part.Color = OPEN_COLOR
				ped.ring.Color = Config.RarityColors[def.rarity] or OPEN_COLOR
				ped.label.Text = string.format("%s\n+%s/s", def.name, Util.Format(def.income * Config.BaseIncomeMult(baseLevel)))
				ped.label.TextColor3 = Config.RarityColors[def.rarity] or OPEN_COLOR
				showLabel(ped.label, true)
			else
				ped.part.Color = OPEN_COLOR
				ped.ring.Color = Color3.fromRGB(120, 200, 255)
				showLabel(ped.label, false)
			end
		end
	end
	updateVaultLabel(plot, data)
	ctx.MarkDirty(player)
end

function BaseService.Assign(player: Player): boolean
	for _, plot in plots do
		if not plot.owner then
			plot.owner = player
			playerPlot[player] = plot
			plot.signLabel.Text = "🏰 Basis von " .. player.DisplayName
			showLabel(plot.vaultLabel, true)
			plot.signature = ""
			BaseService.Refresh(player)
			return true
		end
	end
	return false
end

function BaseService.Release(player: Player)
	local plot = playerPlot[player]
	playerPlot[player] = nil
	vaultDebounce[player] = nil
	if not plot then
		return
	end
	plot.owner = nil
	plot.income = 0
	plot.baseIncome = 0
	plot.signature = ""
	plot.signLabel.Text = "Freies Grundstück"
	plot.vaultLabel.Text = "💰 Tresor"
	showLabel(plot.vaultLabel, false)
	buildDecor(plot, 0)
	for _, ped in plot.pedestals do
		if ped.display then
			ped.display:Destroy()
			ped.display = nil
		end
		pedestalFx(ped, nil)
		ped.monsterId = nil
		ped.part.Color = LOCKED_COLOR
		ped.ring.Color = Color3.fromRGB(50, 52, 62)
		showLabel(ped.label, false)
	end
end

function BaseService.GetSpawn(player: Player): CFrame
	local plot = playerPlot[player]
	if plot then
		local pos = (plot.origin * CFrame.new(0, 4, -38)).Position
		local look = (plot.origin * CFrame.new(0, 4, 0)).Position
		return CFrame.lookAt(pos, look)
	end
	return ctx.World.hubSpawn
end

function BaseService.GetFirstPedestal(player: Player): Vector3?
	local plot = playerPlot[player]
	return plot and plot.pedestals[1].part.Position + Vector3.new(0, 2, 0)
end

function BaseService.GetVaultPosition(player: Player): Vector3?
	local plot = playerPlot[player]
	return plot and plot.vault.Position
end

function BaseService.IsInPlot(player: Player, position: Vector3): boolean
	local plot = playerPlot[player]
	if not plot then
		return false
	end
	local localPos = plot.origin:PointToObjectSpace(position)
	return math.abs(localPos.X) <= Config.PlotSize / 2 + 6 and math.abs(localPos.Z) <= Config.PlotSize / 2 + 6 and localPos.Y < 40
end

function BaseService.GetIncome(player: Player): number
	local plot = playerPlot[player]
	return if plot then plot.income else 0
end

-- Wird jede Sekunde aufgerufen
function BaseService.Tick()
	tickCount += 1
	for player, plot in playerPlot do
		local data = ctx.Data.Get(player)
		if data then
			recalcIncome(player, plot, data) -- Boosts/Events können ablaufen
			data.vault += plot.income
			if ctx.Monetization.HasPass(player, "AutoCollect") and tickCount % 5 == 0 then
				BaseService.CollectVault(player, true)
			end
			updateVaultLabel(plot, data)
			ctx.MarkDirty(player)
		end
	end
end

return BaseService
