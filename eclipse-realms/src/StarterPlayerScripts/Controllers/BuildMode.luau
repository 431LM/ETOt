--!strict
-- BuildMode: Vorschau („Geist“) im Raster, Drehen, Platzieren sowie Ausbauen/Abreißen eigener Teile.
-- Zielen: Fadenkreuz in der Bildschirmmitte (Tablet) bzw. Maus. Der Server prüft jede Platzierung endgültig;
-- die Farbe des Geistes ist nur eine Vorabschätzung (grün = frei, rot = belegt/ungültig).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Buildings = require(ReplicatedStorage.Shared.Buildings)
local Config = require(ReplicatedStorage.Shared.Config)
local Models = require(ReplicatedStorage.Shared.Models)
local Theme = require(script.Parent:WaitForChild("Theme"))

local BuildMode = {}

local App: any
local C = Theme.C
local player = Players.LocalPlayer
local G, H = Buildings.G, Buildings.H

local pieceId: string? = nil
local tier: string? = nil
local rot = 0
local ghost: Model? = nil
local _ghostKey = ""
local spec: any = nil
local valid = false
local bar: Frame
local editBar: Frame
local editInfo: TextLabel
local selected: Model? = nil
local highlight: Highlight
local label: TextLabel

----------------------------------------------------------------------
-- Eigene Bauteile (aus den Attributen der Modelle)
----------------------------------------------------------------------
local function myFolder(): Instance?
	local f = workspace:FindFirstChild("PlayerBases")
	return f and f:FindFirstChild(tostring(player.UserId))
end

local function allKeys(): { [string]: Model }
	local out = {}
	local f = workspace:FindFirstChild("PlayerBases")
	if f then
		for _, d in f:GetDescendants() do
			if d:IsA("Model") then
				local k = d:GetAttribute("PieceKey")
				if type(k) == "string" then
					out[k] = d
				end
			end
		end
	end
	return out
end

local function foundationTop(keys: { [string]: Model }, gx: number, gz: number): number?
	local m = keys["F:" .. gx .. ":" .. gz]
	if m and m:GetAttribute("Owner") == player.UserId then
		return m:GetAttribute("TopY") :: number
	end
	return nil
end

-- Bezugshöhe in der Nähe (eigenes Fundament dieser oder benachbarter Zellen)
local function nearTop(keys: { [string]: Model }, gx: number, gz: number): number?
	local t = foundationTop(keys, gx, gz)
	if t then
		return t
	end
	for dx = -1, 1 do
		for dz = -1, 1 do
			t = foundationTop(keys, gx + dx, gz + dz)
			if t then
				return t
			end
		end
	end
	-- auch über Decken/Wände (TopY steht an jedem Teil)
	local f = myFolder()
	if f then
		local cx, cz = gx * G, gz * G
		local best, bestD = nil, 3 * G
		for _, m in f:GetChildren() do
			local top = m:GetAttribute("TopY")
			if typeof(top) == "number" and m:IsA("Model") then
				local p = m:GetPivot().Position
				local d = math.abs(p.X - cx) + math.abs(p.Z - cz)
				if d < bestD then
					best, bestD = top, d
				end
			end
		end
		return best
	end
	return nil
end

----------------------------------------------------------------------
-- Zielen
----------------------------------------------------------------------
local function aimRay(): (Vector3?, Instance?)
	local cam = workspace.CurrentCamera
	if not cam then
		return nil, nil
	end
	local ray
	if App.touch or UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter then
		local vp = cam.ViewportSize
		ray = cam:ViewportPointToRay(vp.X / 2, vp.Y / 2)
	else
		local m = UserInputService:GetMouseLocation()
		ray = cam:ViewportPointToRay(m.X, m.Y)
	end
	local params = RaycastParams.new()
	local ignore: { Instance } = {}
	if player.Character then
		table.insert(ignore, player.Character)
	end
	if ghost then
		table.insert(ignore, ghost)
	end
	for _, n in { "Creatures", "Drops", "Effects" } do
		local f = workspace:FindFirstChild(n)
		if f then
			table.insert(ignore, f)
		end
	end
	params.FilterDescendantsInstances = ignore
	params.FilterType = Enum.RaycastFilterType.Exclude
	local hit = workspace:Raycast(ray.Origin, ray.Direction * 90, params)
	if hit then
		return hit.Position, hit.Instance
	end
	return nil, nil
end

local function pieceModelOf(inst: Instance?): Model?
	while inst and inst ~= workspace do
		if inst:IsA("Model") and inst:GetAttribute("PieceKey") then
			return inst
		end
		inst = inst.Parent
	end
	return nil
end

----------------------------------------------------------------------
-- Geist
----------------------------------------------------------------------
local function paintGhost(ok: boolean)
	if not ghost then
		return
	end
	for _, d in ghost:GetDescendants() do
		if d:IsA("BasePart") then
			d.Color = if ok then Color3.fromRGB(110, 230, 120) else Color3.fromRGB(240, 90, 80)
			d.Material = Enum.Material.ForceField
			d.Transparency = 0.25
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.Anchored = true
		elseif d:IsA("Fire") or d:IsA("PointLight") or d:IsA("Weld") then
			d:Destroy()
		end
	end
end

local function setGhost(model: Model, key: string)
	if ghost then
		ghost:Destroy()
	end
	ghost = model
	_ghostKey = key
	model.Name = "BuildGhost"
	model.Parent = workspace
	paintGhost(valid)
end

local function computeSpec(): (any, CFrame?, Vector3?, string?, string?)
	local id = pieceId :: string
	local def = Buildings.ById[id]
	local hitPos, hitInst = aimRay()
	if not hitPos then
		return nil, nil, nil, nil, "Ziele auf den Boden oder ein Bauteil."
	end
	local keys = allKeys()
	local gx, gz = Buildings.WorldToCell(hitPos.X, hitPos.Z)
	if def.placement == "free" then
		local cf = CFrame.new(hitPos) * CFrame.Angles(0, math.rad(rot * 90), 0)
		return { x = hitPos.X, y = hitPos.Y, z = hitPos.Z, rot = rot }, cf, nil, "free", nil
	elseif id == "foundation" then
		local top = nearTop(keys, gx, gz)
		local y = if top and math.abs(top - hitPos.Y) < 3 then top else hitPos.Y + 0.5
		local cf, size = Buildings.Geometry("foundation", gx, gz, 0, 0, y)
		return { a = gx, b = gz }, cf, size, "F:" .. gx .. ":" .. gz, nil
	end
	local top = nearTop(keys, gx, gz)
	if not top then
		return nil, nil, nil, nil, "Baue zuerst ein Fundament."
	end
	if def.placement == "cell" then
		local level = math.clamp(math.floor((hitPos.Y - top) / H + 0.5), 1, Config.Build.maxLevels)
		local cf, size = Buildings.Geometry("ceiling", gx, gz, level, 0, top)
		return { a = gx, b = gz, level = level }, cf, size, "C:" .. gx .. ":" .. gz .. ":" .. level, nil
	elseif def.placement == "ramp" then
		local level = math.clamp(math.floor((hitPos.Y - top) / H + 0.25), 0, Config.Build.maxLevels - 1)
		local cf, size = Buildings.Geometry("ramp", gx, gz, level, rot, top)
		return { a = gx, b = gz, level = level, rot = rot }, cf, size, "R:" .. gx .. ":" .. gz .. ":" .. level, nil
	end
	-- Kanten: Tür rastet in einen angezielten Türrahmen ein
	if def.placement == "door" then
		local m = pieceModelOf(hitInst)
		if m and m:GetAttribute("PieceId") == "doorway" then
			local k = m:GetAttribute("PieceKey") :: string
			local ex, ez, l = string.match(k, "^E:(%-?%d+):(%-?%d+):(%d+)$")
			if ex then
				local exn, ezn, ln = tonumber(ex) :: number, tonumber(ez) :: number, tonumber(l) :: number
				local cf, size = Buildings.Geometry("door", exn, ezn, ln, 0, m:GetAttribute("TopY") :: number)
				return { a = exn, b = ezn, level = ln }, cf, size, "D:" .. exn .. ":" .. ezn .. ":" .. ln, nil
			end
		end
		return nil, nil, nil, nil, "Ziele auf einen eigenen Türrahmen."
	end
	local cx, cz = Buildings.CellCenter(gx, gz)
	local dx, dz = hitPos.X - cx, hitPos.Z - cz
	local side = if math.abs(dx) >= math.abs(dz) then (if dx >= 0 then 0 else 1) else (if dz >= 0 then 2 else 3)
	local ex, ez = Buildings.EdgeOf(gx, gz, side)
	local level = math.clamp(math.floor((hitPos.Y - top + 0.3) / H), 0, Config.Build.maxLevels - 1)
	local cf, size = Buildings.Geometry("wall", ex, ez, level, 0, top)
	return { a = ex, b = ez, level = level }, cf, size, "E:" .. ex .. ":" .. ez .. ":" .. level, nil
end

local lastKey = ""
local function update()
	if App.mode ~= "build" or not pieceId then
		return
	end
	local s, cf, size, key, err = computeSpec()
	spec = s
	if not s or not cf then
		if ghost then
			ghost:Destroy()
			ghost = nil
		end
		label.Text = err or ""
		valid = false
		lastKey = ""
		return
	end
	local keys = allKeys()
	local id = pieceId :: string
	local occupied = key ~= "free" and keys[key :: string] ~= nil :: any
	local inSafe = (cf.Position * Vector3.new(1, 0, 1)).Magnitude < Config.World.safeRadius + 4
	valid = not occupied and not inSafe
	label.Text = if occupied then "Platz belegt" elseif inSafe then "Im Lager darf niemand bauen" else Buildings.ById[id].name .. (if tier then " (" .. Buildings.TierById[tier].name .. ")" else "")
	local signature = (key or "") .. ":" .. rot .. ":" .. tostring(valid)
	if key == "free" then
		local p = cf.Position
		signature ..= string.format(":%.1f:%.1f:%.1f", p.X, p.Y, p.Z)
	end
	if signature ~= lastKey or not ghost then
		lastKey = signature
		if key == "free" then
			setGhost(Models.Deployable(id, cf), id)
		else
			setGhost(Models.Piece(id, tier, cf, size :: Vector3), key :: string)
		end
	end
end

----------------------------------------------------------------------
-- Öffentliche Funktionen
----------------------------------------------------------------------
local function place()
	if App.mode == "build" and pieceId and spec then
		App.Act("place", pieceId, tier, spec)
	end
end

local function rotate()
	rot = (rot + 1) % 4
	lastKey = ""
end

function BuildMode.Start(id: string, t: string?)
	BuildMode.Stop()
	pieceId = id
	tier = t
	App.mode = "build"
	bar.Visible = true
	App.Crosshair.Visible = App.touch
	if App.ActionPad then
		App.ActionPad.Visible = false
	end
	App.Notify(if App.touch then "Ziele mit dem Fadenkreuz und tippe „Platzieren“." else "Linksklick platziert, R dreht, X beendet.", C.gold)
end

function BuildMode.Edit()
	BuildMode.Stop()
	App.mode = "edit"
	editBar.Visible = true
	App.Crosshair.Visible = App.touch
	if App.ActionPad then
		App.ActionPad.Visible = false
	end
	editInfo.Text = "Ziele auf ein eigenes Bauteil."
end

function BuildMode.Stop()
	if ghost then
		ghost:Destroy()
		ghost = nil
	end
	pieceId = nil
	spec = nil
	selected = nil
	if highlight then
		highlight.Adornee = nil
	end
	if App and App.mode ~= "play" then
		App.mode = "play"
		App.Crosshair.Visible = false
		if App.ActionPad then
			App.ActionPad.Visible = App.touch
		end
	end
	if bar then
		bar.Visible = false
		editBar.Visible = false
	end
end

local function editTarget()
	local _, inst = aimRay()
	local m = pieceModelOf(inst)
	if m and m:GetAttribute("Owner") == player.UserId then
		selected = m
		highlight.Adornee = m
		local id = m:GetAttribute("PieceId") :: string
		local def = Buildings.ById[id]
		local tierId = m:GetAttribute("Tier") :: string
		local tdef = Buildings.TierById[tierId]
		local nextT = tdef and Buildings.Tiers[Buildings.TierIndex[tierId] + 1]
		local up = ""
		if def and def.tiered and nextT and nextT.available then
			local cost = Buildings.Cost(id, nextT.id)
			local parts = {}
			for k, n in (cost or {}) :: { [string]: number } do
				table.insert(parts, n .. " " .. k)
			end
			up = "   ·  Ausbau zu " .. nextT.name .. ": " .. table.concat(parts, ", ")
		end
		editInfo.Text = string.format("%s%s  ·  %d/%d Leben%s", if def then def.name else id, if tdef then " (" .. tdef.name .. ")" else "", tonumber(m:GetAttribute("Hp")) or 0, tonumber(m:GetAttribute("MaxHp")) or 0, up)
	else
		selected = nil
		highlight.Adornee = nil
		editInfo.Text = "Ziele auf ein eigenes Bauteil."
	end
end

function BuildMode.Input(input: InputObject, began: boolean)
	if not began then
		return
	end
	if App.mode == "build" then
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			place()
		elseif input.KeyCode == Enum.KeyCode.R then
			rotate()
		elseif input.KeyCode == Enum.KeyCode.X or input.KeyCode == Enum.KeyCode.B then
			BuildMode.Stop()
		end
	elseif App.mode == "edit" then
		if input.KeyCode == Enum.KeyCode.X then
			BuildMode.Stop()
		elseif input.KeyCode == Enum.KeyCode.U and selected then
			App.Act("upgrade", selected:GetAttribute("PieceKey"))
		end
	end
end

function BuildMode.Init(app: any)
	App = app
	App.Build = BuildMode
	bar = Theme.Frame(App.gui, UDim2.new(0, 640, 0, 110), UDim2.new(0.5, 0, 1, -110), C.panel, 0.2)
	bar.AnchorPoint = Vector2.new(0.5, 1)
	bar.Visible = false
	bar.ZIndex = 10
	Theme.Corner(bar, 12)
	Theme.Stroke(bar, C.border, 2)
	label = Theme.Label(bar, "", UDim2.new(1, -20, 0, 26), 17, C.gold, Theme.Bold)
	label.Position = UDim2.new(0, 10, 0, 4)
	label.TextXAlignment = Enum.TextXAlignment.Center
	local row = Theme.Frame(bar, UDim2.new(1, -20, 0, 64), UDim2.new(0, 10, 0, 36), C.bg, 1)
	Theme.List(row, 10, true)
	Theme.Button(row, "✔ Platzieren", UDim2.new(0, 200, 0, 62), place, Color3.fromRGB(50, 90, 50), 20)
	Theme.Button(row, "⟳ Drehen", UDim2.new(0, 190, 0, 62), rotate, C.panel2, 20)
	Theme.Button(row, "✕ Fertig", UDim2.new(0, 190, 0, 62), function()
		BuildMode.Stop()
	end, Color3.fromRGB(80, 40, 40), 20)

	editBar = Theme.Frame(App.gui, UDim2.new(0, 760, 0, 118), UDim2.new(0.5, 0, 1, -110), C.panel, 0.2)
	editBar.AnchorPoint = Vector2.new(0.5, 1)
	editBar.Visible = false
	editBar.ZIndex = 10
	Theme.Corner(editBar, 12)
	Theme.Stroke(editBar, C.border, 2)
	editInfo = Theme.Label(editBar, "", UDim2.new(1, -20, 0, 40), 15, C.text, Theme.Bold)
	editInfo.Position = UDim2.new(0, 10, 0, 4)
	editInfo.TextXAlignment = Enum.TextXAlignment.Center
	local erow = Theme.Frame(editBar, UDim2.new(1, -20, 0, 60), UDim2.new(0, 10, 0, 50), C.bg, 1)
	Theme.List(erow, 10, true)
	Theme.Button(erow, "⬆ Ausbauen", UDim2.new(0, 230, 0, 58), function()
		if selected then
			App.Act("upgrade", selected:GetAttribute("PieceKey"))
		else
			App.Notify("Erst ein eigenes Bauteil anzielen.", C.bad)
		end
	end, Color3.fromRGB(70, 60, 30), 19)
	local armed: Model? = nil
	Theme.Button(erow, "🗑 Abreißen", UDim2.new(0, 230, 0, 58), function()
		if not selected then
			App.Notify("Erst ein eigenes Bauteil anzielen.", C.bad)
			return
		end
		if armed ~= selected then
			armed = selected
			App.Notify("Nochmal tippen zum Abreißen (Teile darüber stürzen mit ein, 50 % Material zurück).", C.bad)
			return
		end
		armed = nil
		App.Act("demolish", selected:GetAttribute("PieceKey"))
	end, Color3.fromRGB(90, 40, 40), 19)
	Theme.Button(erow, "✕ Fertig", UDim2.new(0, 230, 0, 58), function()
		BuildMode.Stop()
	end, C.panel2, 19)

	highlight = Instance.new("Highlight")
	highlight.FillTransparency = 0.7
	highlight.OutlineColor = C.gold
	highlight.FillColor = C.gold
	highlight.Parent = App.gui

	local acc = 0
	RunService.RenderStepped:Connect(function(dt)
		if App.mode == "build" then
			update()
		elseif App.mode == "edit" then
			acc += dt
			if acc > 0.15 then
				acc = 0
				editTarget()
			end
		end
	end)
	player.CharacterRemoving:Connect(function()
		BuildMode.Stop()
	end)
end

return BuildMode
