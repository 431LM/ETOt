-- BaseService: Grundstücke, Monster-Sockel, Tresor (Münzen pro Sekunde).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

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
	monsterId: string?,
}

type Plot = {
	index: number,
	origin: CFrame,
	owner: Player?,
	folder: Folder,
	pedestals: { Pedestal },
	signLabel: TextLabel,
	vaultLabel: TextLabel,
	vault: Part,
	income: number,
	signature: string,
}

local ctx: any
local plots: { Plot } = {}
local playerPlot: { [Player]: Plot } = {}
local vaultDebounce: { [Player]: number } = {}

local LOCKED_COLOR = Color3.fromRGB(90, 95, 110)
local OPEN_COLOR = Color3.fromRGB(235, 235, 240)

local function make(className: string, parent: Instance, props: { [string]: any }): any
	local inst = Instance.new(className)
	for k, v in props do
		(inst :: any)[k] = v
	end
	inst.Parent = parent
	return inst
end

-- Schilder nur zeigen, wenn sie etwas Sinnvolles sagen (sonst Text-Chaos)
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
	-- Zaun (vorne mit Eingang Richtung Platz = lokal -Z)
	make("Part", folder, { Anchored = true, Size = Vector3.new(Config.PlotSize, 3, 1), CFrame = origin * CFrame.new(0, 2.5, half - 0.5), Color = wallColor, Material = Enum.Material.Wood })
	for _, s in { -1, 1 } do
		make("Part", folder, { Anchored = true, Size = Vector3.new(1, 3, Config.PlotSize), CFrame = origin * CFrame.new(s * (half - 0.5), 2.5, 0), Color = wallColor, Material = Enum.Material.Wood })
		make("Part", folder, { Anchored = true, Size = Vector3.new(half - 10, 3, 1), CFrame = origin * CFrame.new(s * (10 + (half - 10) / 2), 2.5, -half + 0.5), Color = wallColor, Material = Enum.Material.Wood })
		make("Part", folder, { Anchored = true, Size = Vector3.new(1.5, 14, 1.5), CFrame = origin * CFrame.new(s * 10, 7, -half + 0.5), Color = Color3.fromRGB(220, 40, 50), Material = Enum.Material.SmoothPlastic })
	end
	local beam = make("Part", folder, { Anchored = true, Size = Vector3.new(21.5, 2, 1.5), CFrame = origin * CFrame.new(0, 14, -half + 0.5), Color = Color3.fromRGB(250, 250, 250), Material = Enum.Material.SmoothPlastic })
	local signLabel = WorldBuilder.Billboard(beam, "Freies Grundstück", Color3.fromRGB(255, 255, 255), UDim2.fromScale(20, 3), 3, 250)

	-- Sockel 6 x 4
	local pedestals = {}
	for row = 0, 3 do
		for col = 0, 5 do
			local cf = origin * CFrame.new(-37.5 + col * 15, 1.7, -8 + row * 16)
			local ped = make("Part", folder, {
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
				Color = Color3.fromRGB(60, 60, 70),
				Material = Enum.Material.Neon,
			})
			local label = WorldBuilder.Billboard(ped, "", Color3.fromRGB(200, 200, 210), UDim2.fromScale(8, 2.2), 1.5, 70)
			showLabel(label, false)
			table.insert(pedestals, { part = ped, ring = ring, label = label })
		end
	end

	-- Tresor
	local vault = make("Part", folder, {
		Name = "Vault",
		Anchored = true,
		Size = Vector3.new(10, 1.2, 10),
		CFrame = origin * CFrame.new(-34, 1.6, -36),
		Color = Color3.fromRGB(255, 200, 40),
		Material = Enum.Material.Neon,
	})
	local vaultLabel = WorldBuilder.Billboard(vault, "💰 Tresor", Color3.fromRGB(255, 230, 120), UDim2.fromScale(11, 3.4), 5, 90)
	showLabel(vaultLabel, false)

	local plot: Plot = {
		index = index,
		origin = origin,
		owner = nil,
		folder = folder,
		pedestals = pedestals,
		signLabel = signLabel,
		vaultLabel = vaultLabel,
		vault = vault,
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
		local now = os.clock()
		if (vaultDebounce[owner] or 0) > now then
			return
		end
		vaultDebounce[owner] = now + 1
		BaseService.CollectVault(owner)
	end)

	return plot
end

function BaseService.Init(c: any)
	ctx = c
	for i, origin in ctx.World.plotOrigins do
		plots[i] = buildPlot(i, origin)
	end
end

local function updateVaultLabel(plot: Plot, data: any)
	plot.vaultLabel.Text = string.format("💰 Tresor: %s\n+%s/s · drauflaufen!", Util.Format(data.vault), Util.Format(plot.income))
end

function BaseService.CollectVault(player: Player)
	local data = ctx.Data.Get(player)
	local plot = playerPlot[player]
	if not data or not plot then
		return
	end
	local amount = math.floor(data.vault)
	if amount < 1 then
		return
	end
	data.vault -= amount
	ctx.AddCoins(player, amount, false)
	ctx.Popup(player, plot.vault.Position + Vector3.new(0, 4, 0), "+" .. Util.Format(amount) .. " 💰", Color3.fromRGB(255, 220, 60))
	ctx.Sound(player, "collect")
	updateVaultLabel(plot, data)
end

-- Welche Monster werden ausgestellt? Die mit dem höchsten Einkommen zuerst.
local function displayedMonsters(data: any): { string }
	local ids = {}
	for id, count in data.monsters do
		if count > 0 and Config.Enemies[id] then
			table.insert(ids, id)
		end
	end
	table.sort(ids, function(a, b)
		return Config.Enemies[a].income > Config.Enemies[b].income
	end)
	local slots = Config.BaseSlots(data.upgrades.base or 0)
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

function BaseService.Refresh(player: Player)
	local data = ctx.Data.Get(player)
	local plot = playerPlot[player]
	if not data or not plot then
		return
	end
	local baseLevel = data.upgrades.base or 0
	local slots = Config.BaseSlots(baseLevel)
	local shown = displayedMonsters(data)

	local income = 0
	for _, id in shown do
		income += Config.Enemies[id].income
	end
	plot.income = income * Config.BaseIncomeMult(baseLevel) * ctx.CoinMult(player)

	local signature = slots .. "|" .. table.concat(shown, ",")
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
			end
			if i > slots then
				ped.part.Color = LOCKED_COLOR
				ped.ring.Color = Color3.fromRGB(60, 60, 70)
				showLabel(ped.label, false)
			elseif id then
				local def = Config.Enemies[id]
				ped.part.Color = OPEN_COLOR
				ped.ring.Color = Config.RarityColors[def.rarity] or OPEN_COLOR
				ped.label.Text = string.format("%s\n+%s/s", def.name, Util.Format(def.income))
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
	plot.signature = ""
	plot.signLabel.Text = "Freies Grundstück"
	plot.vaultLabel.Text = "💰 Tresor"
	showLabel(plot.vaultLabel, false)
	for _, ped in plot.pedestals do
		if ped.display then
			ped.display:Destroy()
			ped.display = nil
		end
		ped.monsterId = nil
		ped.part.Color = LOCKED_COLOR
		ped.ring.Color = Color3.fromRGB(60, 60, 70)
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

function BaseService.GetIncome(player: Player): number
	local plot = playerPlot[player]
	return if plot then plot.income else 0
end

-- Wird jede Sekunde aufgerufen
function BaseService.Tick()
	for player, plot in playerPlot do
		local data = ctx.Data.Get(player)
		if data then
			data.vault += plot.income
			data.lastIncome = plot.income
			updateVaultLabel(plot, data)
			ctx.MarkDirty(player)
		end
	end
end

return BaseService
