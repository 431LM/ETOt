--!strict
-- Windows: Inventar, Herstellen, Bauen, Gefährten, Charakter und Truhe.
-- Jeder Knopf löst eine echte Server-Anfrage aus; der Server prüft und antwortet mit einer Meldung.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Buildings = require(ReplicatedStorage.Shared.Buildings)
local Config = require(ReplicatedStorage.Shared.Config)
local Creatures = require(ReplicatedStorage.Shared.Creatures)
local Items = require(ReplicatedStorage.Shared.Items)
local Recipes = require(ReplicatedStorage.Shared.Recipes)
local Worlds = require(ReplicatedStorage.Shared.Worlds)
local Theme = require(script.Parent:WaitForChild("Theme"))

local Windows = {}

local App: any
local C = Theme.C
local wins: { [string]: { frame: Frame, body: Frame, render: () -> () } } = {}
local openName: string? = nil

local function count(id: string): number
	local s = App.State
	if not s then
		return 0
	end
	local n = 0
	for _, slot in s.inv do
		if slot and slot.id == id then
			n += slot.n
		end
	end
	return n
end

local function costLine(parent: Instance, cost: { [string]: number }, size: UDim2): TextLabel
	local parts = {}
	local keys = {}
	for id in cost do
		table.insert(keys, id)
	end
	table.sort(keys)
	for _, id in keys do
		local need = cost[id]
		local have = count(id)
		local def = Items.ById[id]
		local col = if have >= need then "#82d78c" else "#eb6e5f"
		table.insert(parts, string.format('<font color="%s">%s %d/%d</font>', col, if def then def.icon .. " " .. def.name else id, have, need))
	end
	local l = Theme.Label(parent, table.concat(parts, "   "), size, 15, C.text)
	l.RichText = true
	return l
end

local function clear(f: Instance)
	for _, c in f:GetChildren() do
		if not c:IsA("UIListLayout") and not c:IsA("UIGridLayout") and not c:IsA("UIPadding") then
			c:Destroy()
		end
	end
end

local function slotButton(parent: Instance, slot: any, size: number, selected: boolean, onClick: () -> ()): TextButton
	local b = Instance.new("TextButton")
	b.Size = UDim2.new(0, size, 0, size)
	b.BackgroundColor3 = if selected then C.slotSel else C.slot
	b.Text = ""
	b.AutoButtonColor = true
	b.Parent = parent
	Theme.Corner(b, 8)
	local def = slot and Items.ById[slot.id]
	Theme.Stroke(b, if selected then C.gold elseif def then Config.RarityColors[def.rarity] or C.borderDim else C.borderDim, if selected then 2.5 else 1.5)
	if def then
		local icon = Theme.Label(b, def.icon, UDim2.new(1, 0, 1, -12), math.floor(size * 0.48), C.text)
		icon.TextXAlignment = Enum.TextXAlignment.Center
		if slot.n > 1 then
			local n = Theme.Label(b, tostring(slot.n), UDim2.new(1, -5, 0, 16), 13, C.text, Theme.Bold)
			n.Position = UDim2.new(0, 0, 1, -17)
			n.TextXAlignment = Enum.TextXAlignment.Right
		end
	end
	b.Activated:Connect(onClick)
	return b
end

local function grid(parent: Instance, cell: number, gap: number)
	local g = Instance.new("UIGridLayout")
	g.CellSize = UDim2.new(0, cell, 0, cell)
	g.CellPadding = UDim2.new(0, gap, 0, gap)
	g.SortOrder = Enum.SortOrder.LayoutOrder
	g.Parent = parent
	return g
end

----------------------------------------------------------------------
-- Inventar
----------------------------------------------------------------------
local invSel = 1
local moveFrom: number? = nil

local function statLines(def: Items.ItemDef): string
	local t = {}
	if def.weapon then
		local w = def.weapon
		table.insert(t, "Schaden " .. w.damage .. "   Reichweite " .. w.range .. "   Takt " .. w.cooldown .. " s")
		if w.ammo then
			table.insert(t, "Munition: " .. Items.ById[w.ammo].name)
		end
		if w.mana then
			table.insert(t, "Mana je Zauber: " .. w.mana)
		end
	end
	if def.tool then
		table.insert(t, (if def.tool.type == "axe" then "Beil" else "Spitzhacke") .. " – Stufe " .. def.tool.tier .. ", Ertrag ×" .. def.tool.power)
	end
	if def.food then
		local f = def.food
		local parts = {}
		if f.hunger then
			table.insert(parts, "Hunger +" .. f.hunger)
		end
		if f.thirst then
			table.insert(parts, "Durst +" .. f.thirst)
		end
		if f.health then
			table.insert(parts, "Leben +" .. f.health)
		end
		if f.mana then
			table.insert(parts, "Mana +" .. f.mana)
		end
		table.insert(t, table.concat(parts, "   "))
	end
	if def.armor then
		table.insert(t, "Schadensminderung " .. math.floor(def.armor * 100) .. " %")
	end
	return table.concat(t, "\n")
end

local function renderInventory()
	local w = wins.inventory
	clear(w.body)
	local s = App.State
	if not s then
		return
	end
	local left = Theme.Frame(w.body, UDim2.new(0, 6 * 70 + 10, 1, 0), nil, C.bg, 1)
	Theme.Label(left, if moveFrom then "Tippe auf den Zielplatz." else "Obere Reihe = Schnellleiste. Tippe einen Gegenstand an.", UDim2.new(1, 0, 0, 22), 14, if moveFrom then C.gold else C.dim)
	local g = Theme.Frame(left, UDim2.new(1, 0, 1, -28), UDim2.new(0, 0, 0, 28), C.bg, 1)
	grid(g, 64, 6)
	for i = 1, Config.Inventory.slots do
		local b = slotButton(g, s.inv[i], 64, i == invSel, function()
			if moveFrom then
				App.Act("move", moveFrom, i)
				moveFrom = nil
				invSel = i
			else
				invSel = i
			end
			renderInventory()
		end)
		b.LayoutOrder = i
		if i <= Config.Inventory.hotbar then
			local k = Theme.Label(b, tostring(i), UDim2.new(0, 14, 0, 14), 11, C.gold, Theme.Bold)
			k.Position = UDim2.new(0, 4, 0, 2)
		end
	end
	-- Detail
	local right = Theme.Frame(w.body, UDim2.new(1, -(6 * 70 + 26), 1, 0), UDim2.new(0, 6 * 70 + 26, 0, 0), C.panel2, 0.3)
	Theme.Corner(right, 10)
	Theme.Pad(right, 12)
	Theme.List(right, 8)
	local slot = s.inv[invSel]
	local def = slot and Items.ById[slot.id]
	if def then
		local name = Theme.Label(right, def.icon .. "  " .. def.name .. (if slot.n > 1 then "  ×" .. slot.n else ""), UDim2.new(1, 0, 0, 30), 24, Config.RarityColors[def.rarity] or C.text, Theme.Title)
		name.LayoutOrder = 1
		local desc = Theme.Label(right, def.desc, UDim2.new(1, 0, 0, 0), 15, C.text)
		desc.AutomaticSize = Enum.AutomaticSize.Y
		desc.LayoutOrder = 2
		local st = statLines(def)
		if st ~= "" then
			local sl = Theme.Label(right, st, UDim2.new(1, 0, 0, 0), 14, C.dim)
			sl.AutomaticSize = Enum.AutomaticSize.Y
			sl.LayoutOrder = 3
		end
		local verb = if def.food then (if def.food.thirst and not def.food.hunger then "Trinken" else "Essen/Benutzen")
			elseif def.armor then "Anlegen"
			elseif def.weapon or def.tool then "In die Hand nehmen"
			else nil
		if verb then
			local b = Theme.Button(right, verb, UDim2.new(1, 0, 0, 46), function()
				App.Act("use", invSel)
			end, Color3.fromRGB(60, 80, 50))
			b.LayoutOrder = 4
		end
		local mv = Theme.Button(right, "Verschieben", UDim2.new(1, 0, 0, 46), function()
			moveFrom = invSel
			renderInventory()
		end)
		mv.LayoutOrder = 5
	else
		local e = Theme.Label(right, "Leerer Platz.", UDim2.new(1, 0, 0, 24), 16, C.dim)
		e.LayoutOrder = 1
	end
	local armorDef = s.armor and Items.ById[s.armor]
	local al = Theme.Label(right, "Rüstung: " .. (if armorDef then armorDef.icon .. " " .. armorDef.name else "keine"), UDim2.new(1, 0, 0, 24), 15, C.gold, Theme.Bold)
	al.LayoutOrder = 10
	if armorDef then
		local ab = Theme.Button(right, "Rüstung ablegen", UDim2.new(1, 0, 0, 40), function()
			App.Act("unequipArmor")
		end)
		ab.LayoutOrder = 11
	end
end

----------------------------------------------------------------------
-- Herstellen
----------------------------------------------------------------------
local function renderCraft()
	local w = wins.craft
	clear(w.body)
	local s = App.State
	if not s then
		return
	end
	Theme.Label(w.body, "Stationen (Werkbank, Schmiede, Lagerfeuer) musst du in der Nähe haben – im Lager stehen ein Feuer und eine Werkbank.", UDim2.new(1, 0, 0, 38), 14, C.dim)
	local list = Theme.Scroll(w.body, UDim2.new(1, 0, 1, -44), UDim2.new(0, 0, 0, 44))
	Theme.List(list, 6)
	local order = 0
	local lastStation = "?"
	for _, r in Recipes.List do
		local st = r.station or "hand"
		if st ~= lastStation then
			lastStation = st
			order += 1
			local h = Theme.Label(list, if st == "hand" then "Aus der Hand" else (Recipes.StationNames :: any)[st], UDim2.new(1, -10, 0, 28), 20, C.gold, Theme.Title)
			h.LayoutOrder = order
		end
		order += 1
		local def = Items.ById[r.output]
		local row = Theme.Frame(list, UDim2.new(1, -10, 0, 70), nil, C.panel2, 0.3)
		row.LayoutOrder = order
		Theme.Corner(row, 8)
		local icon = Theme.Label(row, def.icon, UDim2.new(0, 56, 1, 0), 34, C.text)
		icon.TextXAlignment = Enum.TextXAlignment.Center
		local locked = s.level < r.level
		local name = Theme.Label(row, def.name .. (if r.count > 1 then "  ×" .. r.count else "") .. (if locked then "   (ab Stufe " .. r.level .. ")" else ""), UDim2.new(1, -220, 0, 26), 18, if locked then C.dim else Config.RarityColors[def.rarity] or C.text, Theme.Bold)
		name.Position = UDim2.new(0, 60, 0, 6)
		local cl = costLine(row, r.cost, UDim2.new(1, -220, 0, 30))
		cl.Position = UDim2.new(0, 60, 0, 34)
		local b = Theme.Button(row, "Herstellen", UDim2.new(0, 140, 0, 48), function()
			App.Act("craft", r.id)
		end, if locked then C.panel else Color3.fromRGB(70, 56, 34))
		b.Position = UDim2.new(1, -150, 0, 11)
	end
end

----------------------------------------------------------------------
-- Bauen
----------------------------------------------------------------------
local buildTier = "wood"

local function renderBuild()
	local w = wins.build
	clear(w.body)
	local s = App.State
	if not s then
		return
	end
	local top = Theme.Frame(w.body, UDim2.new(1, 0, 0, 50), nil, C.bg, 1)
	Theme.List(top, 8, true)
	for _, t in Buildings.Tiers do
		if t.available then
			local b = Theme.Button(top, t.name, UDim2.new(0, 130, 0, 44), function()
				buildTier = t.id
				renderBuild()
			end, if buildTier == t.id then C.slotSel else C.panel2)
			b.LayoutOrder = Buildings.TierIndex[t.id]
		end
	end
	local edit = Theme.Button(top, "🔧 Ausbauen / Abreißen", UDim2.new(0, 230, 0, 44), function()
		Windows.CloseAll()
		App.Build.Edit()
	end, Color3.fromRGB(60, 50, 70))
	edit.LayoutOrder = 10
	local info = Theme.Label(w.body, string.format("Bauteile: %d / %d.  Neue Teile sind 15 Minuten unzerstörbar. Deine Basis existiert nur, solange du online bist – offline kann sie niemand angreifen. Spätere Stufen (Verstärkter Stein, Runenstahl, Drachenmaterial) folgen.", s.pieces, s.maxPieces), UDim2.new(1, 0, 0, 40), 13, C.dim)
	info.Position = UDim2.new(0, 0, 0, 54)
	local list = Theme.Scroll(w.body, UDim2.new(1, 0, 1, -100), UDim2.new(0, 0, 0, 100))
	Theme.List(list, 6)
	for i, p in Buildings.List do
		local row = Theme.Frame(list, UDim2.new(1, -10, 0, 74), nil, C.panel2, 0.3)
		row.LayoutOrder = i
		Theme.Corner(row, 8)
		local icon = Theme.Label(row, p.icon, UDim2.new(0, 56, 1, 0), 32, C.text)
		icon.TextXAlignment = Enum.TextXAlignment.Center
		local locked = s.level < p.level
		local tierName = if p.tiered then " (" .. Buildings.TierById[buildTier].name .. ")" else ""
		local name = Theme.Label(row, p.name .. tierName .. (if locked then "   – ab Stufe " .. p.level else ""), UDim2.new(1, -220, 0, 24), 18, if locked then C.dim else C.text, Theme.Bold)
		name.Position = UDim2.new(0, 60, 0, 4)
		local cost = Buildings.Cost(p.id, if p.tiered then buildTier else nil)
		if cost then
			local cl = costLine(row, cost, UDim2.new(1, -220, 0, 22))
			cl.Position = UDim2.new(0, 60, 0, 28)
		end
		local d = Theme.Label(row, p.desc, UDim2.new(1, -220, 0, 20), 13, C.dim)
		d.Position = UDim2.new(0, 60, 0, 50)
		local b = Theme.Button(row, "Platzieren", UDim2.new(0, 140, 0, 50), function()
			Windows.CloseAll()
			App.Build.Start(p.id, if p.tiered then buildTier else nil)
		end, Color3.fromRGB(70, 56, 34))
		b.Position = UDim2.new(1, -150, 0, 12)
	end
end

----------------------------------------------------------------------
-- Gefährten
----------------------------------------------------------------------
local releaseArmed: number? = nil

local function renderCreatures()
	local w = wins.creatures
	clear(w.body)
	local pets = if App.Slow then App.Slow.pets else {}
	local list = Theme.Scroll(w.body, UDim2.new(1, 0, 1, 0))
	Theme.List(list, 8)
	local intro = Theme.Label(list, string.format("Gefährten: %d / %d.  Zähmen: Schwäche eine zähmbare Kreatur, bis sie erschöpft zusammenbricht (unter 25 %% Leben), dann halte E / tippe auf „Füttern“ mit ihrem Lieblingsfutter.", #pets, Config.Taming.maxTamed), UDim2.new(1, -10, 0, 0), 14, C.dim)
	intro.AutomaticSize = Enum.AutomaticSize.Y
	intro.LayoutOrder = 0
	for i, p in pets do
		local row = Theme.Frame(list, UDim2.new(1, -10, 0, 128), nil, C.panel2, 0.3)
		row.LayoutOrder = i
		Theme.Corner(row, 8)
		Theme.Pad(row, 8)
		local def = Creatures.ById[p.id]
		local food = p.food and Items.ById[p.food]
		local stateText = ({ follow = "folgt", stay = "wartet", ridden = "wird geritten" } :: any)[p.state] or p.state
		Theme.Label(row, string.format("%s  ·  Stufe %d  ·  %s", p.name, p.level, stateText), UDim2.new(1, 0, 0, 24), 18, C.gold, Theme.Bold)
		local info = Theme.Label(row, string.format("Leben %d/%d   Hunger %d %%   %s%s", p.hp, p.maxHp, p.hunger, if def then def.ability or "" else "", if p.rideable then "   ·  Reitbar (am Tier „Reiten“)" else ""), UDim2.new(1, 0, 0, 22), 14, C.dim)
		info.Position = UDim2.new(0, 0, 0, 26)
		local bar = Theme.Frame(row, UDim2.new(1, 0, 0, 22), UDim2.new(0, 0, 0, 54), C.bg, 1)
		Theme.List(bar, 6, true)
		local function cmd(label: string, c: string, color: Color3?)
			Theme.Button(bar, label, UDim2.new(0, 116, 0, 52), function()
				if c == "release" then
					if releaseArmed ~= p.uid then
						releaseArmed = p.uid
						App.Notify("Nochmal „Freilassen“ tippen, um " .. p.name .. " wirklich freizulassen.", C.bad)
						return
					end
					releaseArmed = nil
				end
				App.Act("pet", p.uid, c)
			end, color)
		end
		cmd("Folgen", "follow")
		cmd("Warten", "stay")
		cmd("Rufen", "call")
		cmd("Füttern" .. (if food then " " .. food.icon else ""), "feed", Color3.fromRGB(60, 80, 50))
		cmd("Freilassen", "release", Color3.fromRGB(80, 40, 40))
	end
	if #pets == 0 then
		local e = Theme.Label(list, "Noch keine Gefährten. Zähmbar in Verdantia: Graufell-Wolf (rohes Fleisch, reitbar), Moostroll (Beeren, reitbar), Dornschlinger (Heilkraut).", UDim2.new(1, -10, 0, 0), 16, C.text)
		e.AutomaticSize = Enum.AutomaticSize.Y
		e.LayoutOrder = 1
	end
end

----------------------------------------------------------------------
-- Charakter
----------------------------------------------------------------------
local function renderCharacter()
	local w = wins.character
	clear(w.body)
	local s = App.State
	if not s then
		return
	end
	Theme.Label(w.body, string.format("Stufe %d   ·   EP %d / %d   ·   Talentpunkte: %d", s.level, s.xp, s.xpNext, s.tp), UDim2.new(1, 0, 0, 30), 20, C.gold, Theme.Bold)
	local list = Theme.Scroll(w.body, UDim2.new(0.58, 0, 1, -36), UDim2.new(0, 0, 0, 36))
	Theme.List(list, 6)
	for i, t in Config.Talents do
		local rank = s.talents[t.id] or 0
		local row = Theme.Frame(list, UDim2.new(1, -10, 0, 64), nil, C.panel2, 0.3)
		row.LayoutOrder = i
		Theme.Corner(row, 8)
		local n = Theme.Label(row, string.format("%s   %d / %d", t.name, rank, t.maxRank), UDim2.new(1, -80, 0, 24), 17, C.text, Theme.Bold)
		n.Position = UDim2.new(0, 10, 0, 6)
		local d = Theme.Label(row, t.desc .. (if s.level < t.minLevel then "  (ab Stufe " .. t.minLevel .. ")" else ""), UDim2.new(1, -80, 0, 28), 13, C.dim)
		d.Position = UDim2.new(0, 10, 0, 30)
		if rank < t.maxRank then
			local b = Theme.Button(row, "+", UDim2.new(0, 52, 0, 52), function()
				App.Act("talent", t.id)
			end, if s.tp > 0 and s.level >= t.minLevel then Color3.fromRGB(80, 64, 30) else C.panel, 26)
			b.Position = UDim2.new(1, -60, 0, 6)
		end
	end
	local right = Theme.Frame(w.body, UDim2.new(0.4, 0, 1, -36), UDim2.new(0.6, 0, 0, 36), C.panel2, 0.3)
	Theme.Corner(right, 8)
	Theme.Pad(right, 10)
	Theme.List(right, 6)
	local wt = Theme.Label(right, "Welten", UDim2.new(1, 0, 0, 26), 20, C.gold, Theme.Title)
	wt.LayoutOrder = 0
	for i, wd in Worlds.List do
		local here = wd.id == Worlds.Current
		local l = Theme.Label(right, (if here then "● " else "○ ") .. wd.name .. "\n" .. wd.theme .. (if here then "  – du bist hier" elseif wd.placeId == 0 then "  – noch nicht erschlossen" else "  – ab Stufe " .. wd.minLevel), UDim2.new(1, 0, 0, 44), 13, if here then C.text else C.dim)
		l.LayoutOrder = i
	end
	local save = Theme.Label(right, if s.canSave then "💾 Fortschritt wird gespeichert." else "⚠ Speichern gerade nicht möglich.", UDim2.new(1, 0, 0, 22), 13, if s.canSave then C.good else C.bad)
	save.LayoutOrder = 20
end

----------------------------------------------------------------------
-- Truhe
----------------------------------------------------------------------
local chestSlots: { any } = {}

local function renderChest()
	local w = wins.chest
	clear(w.body)
	local s = App.State
	Theme.Label(w.body, "Truhe – antippen zum Nehmen", UDim2.new(0.48, 0, 0, 24), 16, C.gold, Theme.Bold)
	local g1 = Theme.Frame(w.body, UDim2.new(0.48, 0, 1, -30), UDim2.new(0, 0, 0, 30), C.bg, 1)
	grid(g1, 56, 6)
	for i = 1, Config.Inventory.chestSlots do
		local b = slotButton(g1, chestSlots[i], 56, false, function()
			if chestSlots[i] then
				(App.remotes.Chest :: RemoteEvent):FireServer({ cmd = "take", slot = i })
			end
		end)
		b.LayoutOrder = i
	end
	local l2 = Theme.Label(w.body, "Inventar – antippen zum Einlagern", UDim2.new(0.48, 0, 0, 24), 16, C.gold, Theme.Bold)
	l2.Position = UDim2.new(0.52, 0, 0, 0)
	local g2 = Theme.Frame(w.body, UDim2.new(0.48, 0, 1, -30), UDim2.new(0.52, 0, 0, 30), C.bg, 1)
	grid(g2, 56, 6)
	if s then
		for i = 1, Config.Inventory.slots do
			local b = slotButton(g2, s.inv[i], 56, false, function()
				if s.inv[i] then
					(App.remotes.Chest :: RemoteEvent):FireServer({ cmd = "put", slot = i })
				end
			end)
			b.LayoutOrder = i
		end
	end
end

----------------------------------------------------------------------
-- Steuerung
----------------------------------------------------------------------
function Windows.CloseAll()
	for name, w in wins do
		if w.frame.Visible and name == "chest" then
			(App.remotes.Chest :: RemoteEvent):FireServer({ cmd = "close" })
		end
		w.frame.Visible = false
	end
	openName = nil
	moveFrom = nil
end

function Windows.Open(name: string)
	Windows.CloseAll()
	local w = wins[name]
	if not w then
		return
	end
	if App.mode ~= "play" then
		App.Build.Stop()
	end
	openName = name
	w.frame.Visible = true
	w.render()
end

function Windows.Toggle(name: string)
	if openName == name then
		Windows.CloseAll()
	else
		Windows.Open(name)
	end
end

function Windows.IsOpen(): boolean
	return openName ~= nil
end

function Windows.Init(app: any)
	App = app
	App.Windows = Windows
	local defs: { any } = {
		{ id = "inventory", title = "Inventar", size = UDim2.new(0, 860, 0, 440), render = renderInventory },
		{ id = "craft", title = "Herstellen", size = UDim2.new(0, 820, 0, 560), render = renderCraft },
		{ id = "build", title = "Bauen", size = UDim2.new(0, 820, 0, 580), render = renderBuild },
		{ id = "creatures", title = "Gefährten", size = UDim2.new(0, 760, 0, 520), render = renderCreatures },
		{ id = "character", title = "Charakter & Talente", size = UDim2.new(0, 860, 0, 540), render = renderCharacter },
		{ id = "chest", title = "Lagertruhe", size = UDim2.new(0, 860, 0, 420), render = renderChest },
	}
	for _, d in defs do
		local frame, body = Theme.Window(App.gui, d.title, d.size, function()
			Windows.CloseAll()
		end)
		wins[d.id] = { frame = frame, body = body, render = d.render }
	end
	App.On("state", function()
		if openName and openName ~= "creatures" then
			wins[openName].render()
		end
	end)
	local lastPets = ""
	App.On("slow", function(sl)
		if openName == "creatures" then
			local parts = {}
			for _, p in sl.pets do
				table.insert(parts, string.format("%d:%d:%d:%d:%s", p.uid, p.hp, p.level, p.hunger, p.state))
			end
			local sig = table.concat(parts, "|")
			if sig ~= lastPets then
				lastPets = sig
				renderCreatures()
			end
		end
	end)
	App.On("chest", function(msg)
		if msg.open then
			chestSlots = msg.slots or {}
			if openName ~= "chest" then
				Windows.Open("chest")
			else
				renderChest()
			end
		elseif openName == "chest" then
			wins.chest.frame.Visible = false
			openName = nil
		end
	end)
end

return Windows
