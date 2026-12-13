--!strict
-- InventoryService: das Inventar lebt nur auf dem Server. Der Client sieht eine Kopie und schickt Wünsche.
--   Add/Remove/Pay sind atomar: entweder alles passt, oder es ändert sich nichts.
--   Plätze 1–6 sind die Schnellleiste; der gewählte Platz bestimmt Waffe/Werkzeug in der Hand.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Items = require(ReplicatedStorage.Shared.Items)
local Models = require(ReplicatedStorage.Shared.Models)

local InventoryService = {}

local ctx: any
local SLOTS = Config.Inventory.slots
local selected: { [Player]: number } = {}

local function inv(player: Player): { [string]: any }?
	local data = ctx.Data.Get(player)
	return data and data.inv
end

function InventoryService.Count(player: Player, id: string): number
	local t = inv(player)
	local n = 0
	if t then
		for _, s in t do
			if s.i == id then
				n += s.n
			end
		end
	end
	return n
end

function InventoryService.Has(player: Player, cost: { [string]: number }): boolean
	for id, n in cost do
		if InventoryService.Count(player, id) < n then
			return false
		end
	end
	return true
end

-- Wie viele Stück passen noch hinein?
function InventoryService.Space(player: Player, id: string): number
	local t = inv(player)
	local def = Items.ById[id]
	if not t or not def then
		return 0
	end
	local free = 0
	for i = 1, SLOTS do
		local s = t[tostring(i)]
		if not s then
			free += def.stack
		elseif s.i == id then
			free += def.stack - s.n
		end
	end
	return free
end

-- Fügt hinzu; liefert die tatsächlich aufgenommene Menge (Rest passt nicht)
function InventoryService.Add(player: Player, id: string, n: number): number
	local t = inv(player)
	local def = Items.ById[id]
	if not t or not def or n <= 0 then
		return 0
	end
	local left = math.floor(n)
	-- zuerst auf vorhandene Stapel
	for i = 1, SLOTS do
		local s = t[tostring(i)]
		if s and s.i == id and s.n < def.stack then
			local put = math.min(def.stack - s.n, left)
			s.n += put
			left -= put
			if left == 0 then
				break
			end
		end
	end
	-- dann in freie Plätze (Werkzeuge bevorzugt in die Schnellleiste)
	if left > 0 then
		local order = {}
		local toolish = def.kind == "tool" or def.kind == "weapon"
		for i = 1, SLOTS do
			table.insert(order, i)
		end
		if not toolish then
			-- Rohstoffe lieber hinter die Schnellleiste
			table.sort(order, function(a, b)
				local ha, hb = a <= Config.Inventory.hotbar, b <= Config.Inventory.hotbar
				if ha ~= hb then
					return not ha
				end
				return a < b
			end)
		end
		for _, i in order do
			local key = tostring(i)
			if not t[key] then
				local put = math.min(def.stack, left)
				t[key] = { i = id, n = put }
				left -= put
				if left == 0 then
					break
				end
			end
		end
	end
	local added = math.floor(n) - left
	if added > 0 then
		ctx.MarkDirty(player)
		InventoryService.RefreshHeld(player)
	end
	return added
end

-- Entfernt genau n Stück oder gar nichts
function InventoryService.Remove(player: Player, id: string, n: number): boolean
	local t = inv(player)
	if not t or n <= 0 or InventoryService.Count(player, id) < n then
		return false
	end
	local left = n
	for i = SLOTS, 1, -1 do -- hinten zuerst, damit die Schnellleiste möglichst bleibt
		local key = tostring(i)
		local s = t[key]
		if s and s.i == id then
			local take = math.min(s.n, left)
			s.n -= take
			left -= take
			if s.n <= 0 then
				t[key] = nil
			end
			if left == 0 then
				break
			end
		end
	end
	ctx.MarkDirty(player)
	InventoryService.RefreshHeld(player)
	return true
end

-- Bezahlen: atomar (alles oder nichts)
function InventoryService.Pay(player: Player, cost: { [string]: number }): boolean
	if not InventoryService.Has(player, cost) then
		return false
	end
	for id, n in cost do
		InventoryService.Remove(player, id, n)
	end
	return true
end

-- Belohnung mit Überlauf-Hinweis
function InventoryService.Give(player: Player, id: string, n: number): number
	local added = InventoryService.Add(player, id, n)
	if added < n then
		ctx.Notify(player, "Inventar voll – " .. (n - added) .. "× " .. Items.ById[id].name .. " passen nicht mehr hinein.", Color3.fromRGB(255, 170, 120))
	end
	return added
end

-- Nimmt n Stück aus genau diesem Platz (z. B. beim Einlagern in eine Truhe)
function InventoryService.RemoveFromSlot(player: Player, slot: number, n: number): boolean
	local t = inv(player)
	local s = t and t[tostring(slot)]
	if not t or not s or n <= 0 or s.n < n then
		return false
	end
	s.n -= n
	if s.n <= 0 then
		t[tostring(slot)] = nil
	end
	ctx.MarkDirty(player)
	InventoryService.RefreshHeld(player)
	return true
end

function InventoryService.SlotItem(player: Player, slot: number): (string?, number)
	local t = inv(player)
	local s = t and t[tostring(slot)]
	if s then
		return s.i, s.n
	end
	return nil, 0
end

----------------------------------------------------------------------
-- Schnellleiste und Hand
----------------------------------------------------------------------
function InventoryService.Selected(player: Player): number
	return selected[player] or 1
end

-- Das gerade gehaltene Item (Waffe/Werkzeug) oder nil
function InventoryService.HeldItem(player: Player): Items.ItemDef?
	local id = InventoryService.SlotItem(player, InventoryService.Selected(player))
	local def = id and Items.ById[id]
	if def and (def.weapon or def.tool) then
		return def
	end
	return nil
end

function InventoryService.RefreshHeld(player: Player)
	local character = player.Character
	if not character then
		return
	end
	local def = InventoryService.HeldItem(player)
	local current = character:FindFirstChild("HeldItem")
	if current and def and current:GetAttribute("Item") == def.id then
		return
	end
	if current then
		current:Destroy()
	end
	if not def then
		return
	end
	local hand = (character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm")) :: BasePart?
	local model = Models.Held(def.id)
	if not hand or not model then
		return
	end
	model.Name = "HeldItem"
	model:SetAttribute("Item", def.id)
	local handle = model.PrimaryPart :: BasePart
	local gripOffset = if hand.Name == "RightHand" then CFrame.new(0, -0.15, -0.1) else CFrame.new(0, -1, 0)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = false
			if d ~= handle then
				local w = Instance.new("WeldConstraint")
				w.Part0 = handle
				w.Part1 = d
				w.Parent = d
			end
		end
	end
	local grip = Instance.new("Weld")
	grip.Name = "Grip"
	grip.Part0 = hand
	grip.Part1 = handle
	grip.C0 = gripOffset * CFrame.Angles(math.rad(-90), 0, 0)
	grip.Parent = handle
	model.Parent = character
end

function InventoryService.Select(player: Player, slot: number)
	selected[player] = math.clamp(slot, 1, Config.Inventory.hotbar)
	InventoryService.RefreshHeld(player)
	ctx.MarkDirty(player)
end

-- Platz tauschen / Stapel zusammenführen
function InventoryService.Move(player: Player, from: number, to: number): boolean
	local t = inv(player)
	if not t or from == to then
		return false
	end
	local a, b = t[tostring(from)], t[tostring(to)]
	if not a then
		return false
	end
	if b and b.i == a.i then
		local def = Items.ById[a.i]
		local put = math.min(def.stack - b.n, a.n)
		b.n += put
		a.n -= put
		if a.n <= 0 then
			t[tostring(from)] = nil
		end
	else
		t[tostring(from)], t[tostring(to)] = b, a
	end
	ctx.MarkDirty(player)
	InventoryService.RefreshHeld(player)
	return true
end

-- Benutzen: essen/trinken, Rüstung anziehen, Waffe/Werkzeug in die Hand nehmen
function InventoryService.Use(player: Player, slot: number): (boolean, string?)
	local data = ctx.Data.Get(player)
	local id = InventoryService.SlotItem(player, slot)
	local def = id and Items.ById[id]
	if not data or not def then
		return false, nil
	end
	if def.food then
		if not ctx.Player.Consume(player, def.food) then
			return false, "Du bist satt."
		end
		InventoryService.Remove(player, def.id, 1)
		if def.id == "flask_water" then
			InventoryService.Add(player, "flask_empty", 1)
		end
		ctx.Quest.Track(player, if def.food.thirst and not def.food.hunger then "drink" else "eat", def.id, 1)
		ctx.FX(player, { kind = "consume", id = def.id })
		return true, nil
	elseif def.kind == "armor" then
		-- Rüstung tauschen: alte zurück ins Inventar (Platz ist da, weil die neue rausgeht)
		InventoryService.Remove(player, def.id, 1)
		if data.armor then
			InventoryService.Add(player, data.armor, 1)
		end
		data.armor = def.id
		ctx.Player.ApplyArmor(player)
		ctx.MarkDirty(player)
		return true, def.name .. " angelegt."
	elseif def.weapon or def.tool then
		if slot <= Config.Inventory.hotbar then
			InventoryService.Select(player, slot)
			return true, nil
		end
		-- in die Schnellleiste holen
		for i = 1, Config.Inventory.hotbar do
			if not data.inv[tostring(i)] then
				InventoryService.Move(player, slot, i)
				InventoryService.Select(player, i)
				return true, nil
			end
		end
		InventoryService.Move(player, slot, InventoryService.Selected(player))
		return true, nil
	end
	return false, nil
end

function InventoryService.UnequipArmor(player: Player): boolean
	local data = ctx.Data.Get(player)
	if not data or not data.armor then
		return false
	end
	if InventoryService.Space(player, data.armor) < 1 then
		return false
	end
	InventoryService.Add(player, data.armor, 1)
	data.armor = nil
	ctx.Player.ApplyArmor(player)
	ctx.MarkDirty(player)
	return true
end

-- Alles aus dem Inventar nehmen (für den Beutel bei einer Niederlage)
function InventoryService.TakeAll(player: Player): { [string]: number }
	local t = inv(player)
	local out: { [string]: number } = {}
	if not t then
		return out
	end
	for key, s in t do
		out[s.i] = (out[s.i] or 0) + s.n
		t[key] = nil
	end
	ctx.MarkDirty(player)
	InventoryService.RefreshHeld(player)
	return out
end

-- Kompakte Kopie für den Client
function InventoryService.Snapshot(player: Player): { any }
	local t = inv(player)
	local list = {}
	if t then
		for i = 1, SLOTS do
			local s = t[tostring(i)]
			list[i] = if s then { s.i, s.n } else false
		end
	end
	return list
end

function InventoryService.Cleanup(player: Player)
	selected[player] = nil
end

function InventoryService.Init(c: any)
	ctx = c
end

return InventoryService
