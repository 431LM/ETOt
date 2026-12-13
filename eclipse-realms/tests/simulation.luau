local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local task = require("@lune/task")
local Instance = roblox.Instance
local ROOT = "./" -- aus dem Ordner eclipse-realms starten
local game = roblox.deserializePlace(fs.readFile(ROOT .. "EclipseRealms.rbxl"))
local workspace = game:GetService("Workspace")

local function signal()
	local s = { cbs = {} }
	function s:Connect(f) table.insert(self.cbs, f) return { Disconnect = function() end, Connected = true } end
	function s:Once(f) return self:Connect(f) end
	function s:Wait() return nil end
	function s:Fire(...) for _, f in self.cbs do f(...) end end
	return s
end
local sigCache = setmetatable({}, { __mode = "k" })
local function sigOf(inst, name)
	sigCache[inst] = sigCache[inst] or {}
	sigCache[inst][name] = sigCache[inst][name] or signal()
	return sigCache[inst][name]
end
roblox.implementMethod("Instance", "WaitForChild", function(self, name, timeout)
	local c = self:FindFirstChild(name)
	if not c and not timeout then error("INFINITE YIELD: " .. self:GetFullName() .. "." .. name) end
	return c
end)
roblox.implementMethod("Instance", "GetPropertyChangedSignal", function(self, p) return sigOf(self, "prop" .. p) end)
for _, ev in { "ChildAdded", "ChildRemoved", "DescendantAdded", "DescendantRemoving", "Changed", "AncestryChanged", "Destroying", "AttributeChanged" } do
	roblox.implementProperty("Instance", ev, function(self) return sigOf(self, ev) end)
end
roblox.implementMethod("Instance", "GetAttributeChangedSignal", function(self, p) return sigOf(self, "attr" .. p) end)
for _, ev in { "Activated", "MouseButton1Click", "MouseButton1Down", "MouseButton1Up", "MouseEnter", "MouseLeave", "InputBegan", "InputEnded", "InputChanged", "FocusLost", "Triggered", "Died", "Touched", "Equipped", "Unequipped", "CharacterAdded", "CharacterRemoving", "Ended", "Completed" } do
	roblox.implementProperty("Instance", ev, function(self) return sigOf(self, ev) end)
end

_G.__P = function(x)
	if typeof(x) == "Instance" and x:IsA("BasePart") then return x.CFrame.Position end
	return x.Position
end
local function posTransform(s)
	local out = {}
	local last = 1
	local i = 1
	while true do
		local a, b = s:find("%.Position", i)
		if not a then break end
		local nextc = s:sub(b + 1, b + 1)
		if nextc:match("[%w_]") or s:sub(b + 1):match("^%s*=[^=]") then i = b + 1 continue end
		local j = a - 1
		while j >= last do
			local c = s:sub(j, j)
			if c == ")" or c == "]" then
				local open = if c == ")" then "(" else "["
				local depth = 0
				while j >= 1 do
					local cc = s:sub(j, j)
					if cc == c then depth += 1 elseif cc == open then depth -= 1 if depth == 0 then break end end
					j -= 1
				end
				j -= 1
			elseif c:match("[%w_%.:]") then
				j -= 1
			else
				break
			end
		end
		local expr = s:sub(j + 1, a - 1)
		table.insert(out, s:sub(last, j))
		table.insert(out, "__P(" .. expr .. ")")
		last = b + 1
		i = b + 1
	end
	table.insert(out, s:sub(last))
	return table.concat(out)
end
_G.posTransform = posTransform
local remotes = {}
roblox.implementProperty("RemoteEvent", "OnClientEvent", function(self) remotes[self.Name] = sigOf(self, "OnClientEvent") return remotes[self.Name] end)
roblox.implementMethod("RemoteEvent", "FireServer", function(self, ...) print("CLIENT->", self.Name) end)
roblox.implementMethod("RemoteFunction", "InvokeServer", function() return nil end)
for _, m in { "Play", "Stop", "Pause", "Resume", "Emit", "AddTag", "RemoveTag", "Clear", "Fire" } do
	roblox.implementMethod("Instance", m, function() end)
end
roblox.implementMethod("Instance", "HasTag", function() return false end)
roblox.implementMethod("Model", "ScaleTo", function() end)
roblox.implementMethod("Model", "GetExtentsSize", function() return roblox.Vector3.new(4, 8, 4) end)
roblox.implementMethod("Model", "GetBoundingBox", function() return roblox.CFrame.new(), roblox.Vector3.new(4, 8, 4) end)
roblox.implementMethod("Player", "GetMouse", function() return { Target = nil, Hit = roblox.CFrame.new() } end)
roblox.implementMethod("Humanoid", "EquipTool", function() end)
roblox.implementMethod("Humanoid", "UnequipTools", function() end)
roblox.implementMethod("Camera", "WorldToScreenPoint", function(_, p) return roblox.Vector3.new(500, 300, 10), true end)
roblox.implementMethod("Camera", "WorldToViewportPoint", function(_, p) return roblox.Vector3.new(500, 300, 10), true end)
roblox.implementProperty("Camera", "ViewportSize", function() return roblox.Vector2.new(2000, 1400) end)
roblox.implementMethod("BasePart", "GetMass", function() return 1 end)


-- ===== Terrain-Stub (dünnes Voxel-Gitter, 4 Studs) =====
local VOXMAP = {}
local AIRM = roblox.Enum.Material.Air
local function vkey(x, y, z) return x .. "," .. y .. "," .. z end
local function setv(x, y, z, m, o) if m == AIRM or o <= 0 then VOXMAP[vkey(x, y, z)] = nil else VOXMAP[vkey(x, y, z)] = { m, o } end end
_G.VOXMAP = VOXMAP
roblox.implementMethod("Terrain", "SetMaterialColor", function() end)
roblox.implementMethod("Terrain", "Clear", function() table.clear(VOXMAP) end)
roblox.implementMethod("Terrain", "FillBlock", function(_, cf, size, mat)
	local c = cf.Position
	local lo, hi = c - size / 2, c + size / 2
	for x = math.floor(lo.X / 4), math.ceil(hi.X / 4) - 1 do
		for y = math.floor(lo.Y / 4), math.ceil(hi.Y / 4) - 1 do
			for z = math.floor(lo.Z / 4), math.ceil(hi.Z / 4) - 1 do
				local px, py, pz = x * 4 + 2, y * 4 + 2, z * 4 + 2
				if px >= lo.X and px <= hi.X and py >= lo.Y and py <= hi.Y and pz >= lo.Z and pz <= hi.Z then setv(x, y, z, mat, 1) end
			end
		end
	end
end)
roblox.implementMethod("Terrain", "FillBall", function(_, c, r, mat)
	for x = math.floor((c.X - r) / 4), math.floor((c.X + r) / 4) do
		for y = math.floor((c.Y - r) / 4), math.floor((c.Y + r) / 4) do
			for z = math.floor((c.Z - r) / 4), math.floor((c.Z + r) / 4) do
				if (roblox.Vector3.new(x * 4 + 2, y * 4 + 2, z * 4 + 2) - c).Magnitude <= r then setv(x, y, z, mat, 1) end
			end
		end
	end
end)
roblox.implementMethod("Terrain", "ReadVoxels", function(_, region, res)
	local lo, hi = region.Min, region.Max
	local nx, ny, nz = (hi.X - lo.X) / 4, (hi.Y - lo.Y) / 4, (hi.Z - lo.Z) / 4
	local mats, occs = { Size = roblox.Vector3.new(nx, ny, nz) }, { Size = roblox.Vector3.new(nx, ny, nz) }
	for x = 1, nx do mats[x] = {} occs[x] = {} for y = 1, ny do mats[x][y] = {} occs[x][y] = {} for z = 1, nz do
		local v = VOXMAP[vkey(lo.X / 4 + x - 1, lo.Y / 4 + y - 1, lo.Z / 4 + z - 1)]
		mats[x][y][z] = if v then v[1] else AIRM
		occs[x][y][z] = if v then v[2] else 0
	end end end
	return mats, occs
end)
roblox.implementMethod("Terrain", "WriteVoxels", function(_, region, res, mats, occs)
	local lo = region.Min
	for x = 1, #mats do for y = 1, #mats[x] do for z = 1, #mats[x][y] do
		setv(lo.X / 4 + x - 1, lo.Y / 4 + y - 1, lo.Z / 4 + z - 1, mats[x][y][z], occs[x][y][z])
	end end end
end)
local Region3 = { new = function(a, b) return { Min = a, Max = b, CFrame = roblox.CFrame.new((a + b) / 2), Size = b - a } end }

local player = Instance.new("Player")
player.Name = "Tester" player.DisplayName = "Tester"
pcall(function() player.UserId = 1001 end)
local function makeChar()
	local ch = Instance.new("Model") ch.Name = "Tester"
	local hum = Instance.new("Humanoid") hum.Parent = ch hum.Health = 100 hum.MaxHealth = 100 hum.WalkSpeed = 16 hum.CameraOffset = roblox.Vector3.zero
	local root = Instance.new("Part") root.Name = "HumanoidRootPart" root.Size = roblox.Vector3.new(2, 2, 1) root.CFrame = roblox.CFrame.new(0, 3, 26) root.Parent = ch
	local head = Instance.new("Part") head.Name = "Head" head.Parent = ch
	ch.PrimaryPart = root
	ch.Parent = workspace
	return ch
end
local bp = Instance.new("Backpack") bp.Parent = player
player.Parent = game:GetService("Players")
_G.NOW = 1000
_G.BASE = os.time() - 1000
local fakeOs = { clock = function() return _G.NOW end, time = function(t) if t then return os.time(t) end return math.floor(_G.BASE + _G.NOW) end, date = os.date }
local queue = {}
local function sched(co, ...) table.insert(queue, { co = co, args = { ... } }) end
local function run(co, ...)
	local ok, e = coroutine.resume(co, ...)
	if not ok then print("TASK ERROR:", e, debug.traceback(co)) end
end
local taskShim = {}
taskShim.spawn = function(f, ...) local co = if type(f) == "thread" then f else coroutine.create(f) run(co, ...) return co end
taskShim.defer = function(f, ...) local co = coroutine.create(f) sched(co, ...) return co end
taskShim.delay = function(t, f, ...) local co = coroutine.create(f) sched(co, ...) return co end
taskShim.wait = function(t) if coroutine.isyieldable() then local co = coroutine.running() sched(co) coroutine.yield() end return t or 0 end
taskShim.cancel = function() end
local heartbeat = signal()
local function tweenStub() return { Play = function() end, Cancel = function() end, Completed = signal() } end
local playerAdded = signal()
local mp = { UserOwnsGamePassAsync = function() return false end, PromptProductPurchase = function() end, PromptGamePassPurchase = function() end, PromptGamePassPurchaseFinished = signal(), PromptProductPurchaseFinished = signal(), GetProductInfo = function() return {} end }
local store = { GetAsync = function() return nil end, SetAsync = function() end, UpdateAsync = function(_, k, f) return f(nil) end, IncrementAsync = function() return 1 end }
local stubs = {
	Players = { PlayerAdded = playerAdded, PlayerRemoving = signal(), GetPlayers = function() return { player } end, GetPlayerFromCharacter = function() return player end },
	TweenService = { Create = function() return tweenStub() end },
	RunService = { Heartbeat = heartbeat, Stepped = signal(), IsStudio = function() return false end },
	CollectionService = { GetTagged = function() return {} end, AddTag = function() end },
	MarketplaceService = mp,
	DataStoreService = { GetDataStore = function() return store end, GetOrderedDataStore = function() return store end },
}
local store2 = setmetatable({}, { __mode = "k" })
local function vprop(class, name, default)
	pcall(roblox.implementProperty, class, name, function(self) local t = store2[self] return if t and t[name] ~= nil then t[name] else default end,
		function(self, v) store2[self] = store2[self] or {} store2[self][name] = v end)
end
for k, v in { Health = 100, MaxHealth = 100, WalkSpeed = 16, JumpPower = 50, JumpHeight = 7.2, UseJumpPower = true, MoveDirection = roblox.Vector3.zero, FloorMaterial = roblox.Enum.Material.Air, BreakJointsOnDeath = true, DisplayDistanceType = roblox.Enum.HumanoidDisplayDistanceType.Viewer, AutoRotate = true, PlatformStand = false, Sit = false } do vprop("Humanoid", k, v) end
pcall(roblox.implementProperty, "Player", "DisplayName", function(self) return self.Name end)
pcall(function() player.CameraMaxZoomDistance = 128 end)
pcall(roblox.implementProperty, "BasePart", "Position", function(self) return self.CFrame.Position end, function(self, v) self.CFrame = roblox.CFrame.new(v) * self.CFrame.Rotation end)
local invokers = {}
roblox.implementProperty("RemoteFunction", "OnServerInvoke", function(self) return invokers[self.Name] end, function(self, f) invokers[self.Name] = f end)
roblox.implementProperty("Instance", "ProcessReceipt", function() return nil end, function() end)
roblox.implementMethod("Player", "Kick", function() end)
roblox.implementMethod("Instance", "SetNetworkOwner", function() end)
roblox.implementMethod("BasePart", "ApplyImpulse", function() end)
roblox.implementMethod("Humanoid", "MoveTo", function() end)
roblox.implementMethod("Instance", "BindToClose", function() end)
_G.fired = {}
_G.kinds = {}
roblox.implementMethod("RemoteEvent", "FireClient", function(self, p, ...) local a1 = ... if _G.onFire then _G.onFire(self, p, ...) end if type(a1) == "table" and a1.kind then _G.kinds[self.Name .. ":" .. a1.kind] = (_G.kinds[self.Name .. ":" .. a1.kind] or 0) + 1 end _G.fired[self.Name] = (_G.fired[self.Name] or 0) + 1 _G.last = _G.last or {} _G.last[self.Name] = { ... }  end)
roblox.implementMethod("RemoteEvent", "FireAllClients", function(self, ...) end)
roblox.implementProperty("RemoteEvent", "OnServerEvent", function(self) return sigOf(self, "OnServerEvent") end)
roblox.implementMethod("Model", "PivotTo", function(self, cf) local r = self.PrimaryPart if r then r.CFrame = cf end end)
roblox.implementMethod("Model", "GetPivot", function(self) local r = self.PrimaryPart return if r then r.CFrame else roblox.CFrame.new() end)
roblox.implementMethod("Humanoid", "GetState", function() return roblox.Enum.HumanoidStateType.Running end)
roblox.implementMethod("Humanoid", "ChangeState", function() end)
roblox.implementMethod("Player", "RequestStreamAroundAsync", function() end)
local gameProxy = setmetatable({}, { __index = function(_, k)
	if k == "GetService" then return function(_, name) return stubs[name] or game:GetService(name) end end
	if k == "BindToClose" then return function() end end
	if k == "JobId" then return "test-job" end
	if k == "PlaceId" then return 0 end
	return game[k]
end })
local RandomShim = {} RandomShim.__index = RandomShim
function RandomShim.new() return setmetatable({}, RandomShim) end
function RandomShim:NextNumber(a, b) a = a or 0; b = b or 1; return a + math.random() * (b - a) end
function RandomShim:NextInteger(a, b) if a > b then error("NextInteger: max < min " .. a .. " " .. b) end return math.random(a, b) end
local loaded = {}
local function req(target)
	if loaded[target] then return loaded[target] end
	local env = setmetatable({ game = gameProxy, workspace = workspace, script = target, Instance = Instance, Random = RandomShim, require = req, task = taskShim,
		TweenInfo = { new = function(...) return { ... } end }, Vector3 = roblox.Vector3, CFrame = roblox.CFrame, Color3 = roblox.Color3,
		Region3 = Region3, RaycastParams = { new = function() return {} end }, Ray = { new = function(o, d) return { Origin = o, Direction = d } end }, UDim2 = roblox.UDim2, UDim = roblox.UDim, Vector2 = roblox.Vector2, Enum = roblox.Enum, Rect = roblox.Rect, Font = roblox.Font,
		NumberSequence = roblox.NumberSequence, ColorSequence = roblox.ColorSequence, NumberRange = roblox.NumberRange, NumberSequenceKeypoint = roblox.NumberSequenceKeypoint, ColorSequenceKeypoint = roblox.ColorSequenceKeypoint,
		DateTime = { now = function() return { UnixTimestamp = os.time() } end }, tick = os.clock, time = os.clock, wait = taskShim.wait, spawn = taskShim.spawn, delay = taskShim.delay, os = fakeOs, __P = _G.__P, typeof = roblox.typeof or typeof,
	}, { __index = _G })
	local src = _G.posTransform(target.Source):gsub("[%w_]+%.MoveDirection", "Vector3.zero"):gsub("([%w_]+)%.SeatPart", "_G.__SP(%1)")
	local fn = luau.load(src, { debugName = target:GetFullName(), environment = env })
	loaded[target] = fn()
	return loaded[target]
end
-- ===== Eclipse-spezifische Stubs =====
roblox.implementMethod("WorldRoot", "Raycast", function() if _G.clientRaycast then return _G.clientRaycast() end return nil end)
pcall(roblox.implementMethod, "Workspace", "Raycast", function() if _G.clientRaycast then return _G.clientRaycast() end return nil end)
stubs.Players.GetPlayerByUserId = function() return player end
stubs.TeleportService = { TeleportAsync = function() error("teleport in test") end }
local seated = {}
roblox.implementMethod("Seat", "Sit", function(self, hum) seated[hum] = self end)
_G.__SP = function(h) return seated[h] end local okSP = true
print("SeatPart stub", okSP)
local function makeChar2(at)
	local ch = makeChar()
	ch.PrimaryPart.CFrame = at or roblox.CFrame.new(0, 20, 0)
	local hand = Instance.new("Part") hand.Name = "RightHand" hand.Parent = ch
	local arm = Instance.new("Part") arm.Name = "RightUpperArm" arm.Parent = ch
	local m = Instance.new("Motor6D") m.Name = "RightShoulder" m.Part1 = arm m.Parent = arm
	return ch
end
roblox.implementMethod("Player", "LoadCharacter", function(self)
	if self.Character then self.Character:Destroy() end
	local ch = makeChar2()
	self.Character = ch
	sigOf(self, "CharacterAdded"):Fire(ch)
end)

local main = game:GetService("ServerScriptService"):FindFirstChild("Main")
local co = coroutine.create(function() req(main) end)
local t0 = os.clock()
run(co)
print("MAIN top-level", coroutine.status(co), string.format("%.1fs", os.clock() - t0))
local function steps(n, dt)
	for _ = 1, n do
		_G.NOW += dt or 0.1
		local q = queue queue = {}
		for _, item in q do if coroutine.status(item.co) == "suspended" then run(item.co, table.unpack(item.args)) end end
	end
end
steps(5)
local SSS = game:GetService("ServerScriptService")
local function M(name) return req(SSS.Services:FindFirstChild(name)) end
local Data = req(SSS.Data.DataService)
local Inv, PS, Res, Craft, Combat, Build, Cre, Quest = M("InventoryService"), M("PlayerService"), M("ResourceService"), M("CraftingService"), M("CombatService"), M("BuildService"), M("CreatureService"), M("QuestService")
local World = M("WorldService")
local RS = game:GetService("ReplicatedStorage")
local Act = sigOf(RS.Remotes.Act, "OnServerEvent")
local function act(...) Act:Fire(player, ...) end
local lastNotify = {}
_G.onFire = function(self, p, a1, ...)
	if self.Name == "Notify" then table.insert(lastNotify, a1) end
end
local function notes() local t = lastNotify lastNotify = {} return table.concat(t, " | ") end

print("Kreaturen:", Cre.Count(), "Ressourcen:", Res.Count())
local counts = {} for _, c in Cre.All() do counts[c.id] = (counts[c.id] or 0) + 1 end
for k, v in counts do print("  ", k, v) end
print("Char:", player.Character ~= nil, "Pos", player.Character and player.Character.PrimaryPart.CFrame.Position)
local data = Data.Get(player)
print("Data:", data ~= nil, "level", data and data.level, "canSave", Data.CanSave(player))
steps(10)
print("Vitals fired", _G.fired.Vitals, "State fired", _G.fired.State)

local root = player.Character.PrimaryPart
local function tp(pos, look)
	root.CFrame = roblox.CFrame.lookAt(pos, pos + (look or roblox.Vector3.new(0, 0, -1)))
end
local function count(id) return Inv.Count(player, id) end

-- 1) Sammeln mit der Faust an einem Baum
local treePos = Res.Nearest("tree", roblox.Vector3.new(80, 0, 0))
print("Baum bei", treePos)
local function faceTo(p, dist)
	local d = (p - root.CFrame.Position)
	local stand = p + roblox.Vector3.new(dist or 4, 0, 0)
	stand = roblox.Vector3.new(stand.X, World.HeightAt(stand.X, stand.Z) + 3, stand.Z)
	tp(stand, (roblox.Vector3.new(p.X, stand.Y, p.Z) - stand).Unit)
end
faceTo(treePos, 4)
print("DBG TryHit direkt:", Res.TryHit(player, root, root.CFrame.LookVector, nil), count("wood"), "root", root.CFrame.Position, "look", root.CFrame.LookVector)
for i = 1, 12 do act("attack", "light", root.CFrame.LookVector) steps(8) end
print("Holz nach 12 Faustschlägen:", count("wood"), notes())

-- 2) Herstellen
Inv.Add(player, "wood", 60) Inv.Add(player, "stone", 60) Inv.Add(player, "fiber", 30)
act("craft", "stone_hatchet") steps(5)
act("craft", "stone_pickaxe") steps(5)
act("craft", "stone_spear") steps(5)
print("Beil/Hacke/Speer:", count("stone_hatchet"), count("stone_pickaxe"), count("stone_spear"), notes())
print("Quest", data.quest, data.questProgress)
-- Beil wählen und Baum fällen
for s = 1, 6 do local id = Inv.SlotItem(player, s) if id == "stone_hatchet" then act("select", s) end end
steps(3)
local w0 = count("wood")
for i = 1, 6 do act("attack", "light", root.CFrame.LookVector) steps(8) end
print("Holz mit Beil +", count("wood") - w0, "Held:", Inv.HeldItem(player) and Inv.HeldItem(player).id)

-- 3) Bauen außerhalb des Lagers
local bx, bz = 120, -40
local gx, gz = math.floor(bx / 8 + 0.5), math.floor(bz / 8 + 0.5)
local function standNear(x, z) local y = World.HeightAt(x, z) tp(roblox.Vector3.new(x, y + 3, z)) end
-- flache Stelle suchen
local found = false
for tries = 1, 400 do
	local x, z = math.random(-250, 250), math.random(-250, 250)
	local cx, cz = math.floor(x / 8 + 0.5), math.floor(z / 8 + 0.5)
	local ok = true
	for dx = 0, 1 do for dz = 0, 1 do
		local hs = {}
		local px, pz = (cx + dx) * 8, (cz + dz) * 8
		local hi, lo = -1e9, 1e9
		for _, o in { { 0, 0 }, { -3.5, -3.5 }, { 3.5, 3.5 }, { -3.5, 3.5 }, { 3.5, -3.5 } } do local h = World.HeightAt(px + o[1], pz + o[2]) hi = math.max(hi, h) lo = math.min(lo, h) end
		if hi - lo > 2 or World.RiverDistance(px, pz) < 12 or World.InSafe(roblox.Vector3.new(px, hi, pz)) or Build.Occupied(roblox.Vector3.new(px, hi, pz), 6) then ok = false end
	end end
	if ok then
		-- keine Ressourcen dort
		local blocked = false
		for _, m in workspace.Resources:GetChildren() do local p = m:GetPivot().Position if math.abs(p.X - cx * 8 - 4) < 14 and math.abs(p.Z - cz * 8 - 4) < 14 then blocked = true end end
		if not blocked then gx, gz = cx, cz found = true break end
	end
end
print("Bauplatz", found, gx, gz)
standNear(gx * 8 - 14, gz * 8 + 4)
Inv.Add(player, "wood", 300) Inv.Add(player, "fiber", 40) Inv.Add(player, "hide", 10) Inv.Add(player, "stone", 200)
data.level = 5
print("DBG Stein:", count("stone"), "Holz:", count("wood"), "Snapshot:", #Inv.Snapshot(player))
local used = 0 for s = 1, 30 do if Inv.SlotItem(player, s) then used += 1 end end print("DBG belegte Plätze", used)
local function place(id, tier, spec) act("place", id, tier, spec) steps(3) local n = notes() return n end
print("F1", place("foundation", "wood", { a = gx, b = gz }))
print("F2", place("foundation", "wood", { a = gx + 1, b = gz }))
print("F3", place("foundation", "wood", { a = gx, b = gz + 1 }))
print("F4", place("foundation", "wood", { a = gx + 1, b = gz + 1 }))
print("F doppelt:", place("foundation", "wood", { a = gx, b = gz }))
local nWalls = 0
for _, cell in { { gx, gz }, { gx + 1, gz }, { gx, gz + 1 }, { gx + 1, gz + 1 } } do
	for side = 0, 3 do
		local d = ({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } })[side + 1]
		local nx, nz = cell[1] + d[1], cell[2] + d[2]
		local outside = not (nx >= gx and nx <= gx + 1 and nz >= gz and nz <= gz + 1)
		if outside then
			local ex, ez = cell[1] * 2 + d[1], cell[2] * 2 + d[2]
			local id = if cell[1] == gx and cell[2] == gz and side == 3 then "doorway" else "wall"
			local r = place(id, "wood", { a = ex, b = ez, level = 0 })
			if r ~= "" then print("  Wand", ex, ez, r) end
			nWalls += 1
		end
	end
end
print("Wände gesetzt:", nWalls, "Teile:", Build.PieceCount(player))
local dex, dez = gx * 2, gz * 2 - 1
print("Tür", place("door", "wood", { a = dex, b = dez, level = 0 }))
print("Decke frei schwebend:", place("ceiling", "wood", { a = gx + 5, b = gz, level = 1 }))
for _, cell in { { gx, gz }, { gx + 1, gz }, { gx, gz + 1 }, { gx + 1, gz + 1 } } do
	local r = place("ceiling", "wood", { a = cell[1], b = cell[2], level = 1 })
	if r ~= "" then print("  Decke", r) end
end
standNear(gx * 8 + 4, gz * 8 + 4)
local top = Build.All()["F:" .. gx .. ":" .. gz].topY
print("Truhe", place("chest", nil, { x = gx * 8 + 2, y = top, z = gz * 8 + 2, rot = 0 }))
print("Bett", place("bed", nil, { x = gx * 8 + 10, y = top, z = gz * 8 + 9, rot = 1 }))
print("Werkbank", place("workbench", nil, { x = gx * 8 - 1, y = top, z = gz * 8 + 10, rot = 0 }))
print("Teile:", Build.PieceCount(player), "Bett:", data.bed, "BedSpawn:", Build.BedSpawn(player) and Build.BedSpawn(player).Position)
print("Quest", data.quest, data.questProgress)
-- Truhe benutzen
local chestKey
for k, p in Build.All() do if p.id == "chest" then chestKey = k end end
local chest = Build.All()[chestKey]
Build.OpenChest(player, chest)
local woodSlot
for s = 1, 30 do local id = Inv.SlotItem(player, s) if id == "wood" then woodSlot = s break end end
local before = count("wood")
local ChestEv = sigOf(RS.Remotes.Chest, "OnServerEvent")
ChestEv:Fire(player, { cmd = "put", slot = woodSlot }) steps(2)
print("Truhe put: Holz", before, "->", count("wood"), "Truhe:", chest.storage["1"] and chest.storage["1"].n)
ChestEv:Fire(player, { cmd = "take", slot = 1 }) steps(2)
print("Truhe take: Holz", count("wood"), "Truhe leer:", next(chest.storage) == nil)
ChestEv:Fire(player, { cmd = "put", slot = woodSlot }) steps(2)
-- Ausbau auf Stein
local fKey = "F:" .. gx .. ":" .. gz
Inv.Add(player, "wood", 20)
act("upgrade", fKey) steps(3)
print("Upgrade:", Build.All()[fKey].tier, Build.All()[fKey].maxHp, notes())
-- Tür öffnen
local door = Build.All()["D:" .. dex .. ":" .. dez .. ":0"]
print("Tür vorhanden", door ~= nil)
-- Speichern/Laden der Basis
local nBefore = Build.PieceCount(player)
Build.UnloadBase(player)
print("Nach Entladen:", Build.PieceCount(player), "Modelle:", #workspace.PlayerBases:GetChildren(), "Records:", #data.pieces)
Build.LoadBase(player)
print("Nach Laden:", Build.PieceCount(player), "von", nBefore, notes())
chest = nil
for k, p in Build.All() do if p.id == "chest" then chest = p end end
print("Truheninhalt nach Laden:", chest and chest.storage["1"] and chest.storage["1"].n)
-- Abriss einer Wand unter der Decke, dann Fundament -> Einsturz
local wallKey
for k, p in Build.All() do if p.kind == "E" and p.id == "wall" then wallKey = k break end end
act("demolish", wallKey) steps(3)
print("Abriss Wand:", Build.PieceCount(player), notes())
act("demolish", "F:" .. (gx + 1) .. ":" .. (gz + 1)) steps(3)
print("Abriss Fundament:", Build.PieceCount(player), notes())
-- Fremdschaden: Bauschutz
local someWall
for k, p in Build.All() do if p.kind == "E" then someWall = p break end end
Build.DamagePiece(someWall.model, 100, nil)
print("Schaden in Schutzzeit:", someWall.hp, "/", someWall.maxHp)
someWall.placedAt -= 2000
Build.DamagePiece(someWall.model, 10000, nil)
print("Schaden nach Schutz: Teil weg?", Build.All()[someWall.key] == nil, "Teile:", Build.PieceCount(player))

-- 4) Kreaturen: Wolf schwächen und zähmen
local wolf
for _, c in Cre.All() do if c.id == "wolf" and c.owner == nil then wolf = c break end end
print("Wolf", wolf ~= nil, wolf and wolf.pos)
standNear(wolf.pos.X + 4, wolf.pos.Z)
steps(2)
Cre.Damage(wolf, wolf.maxHp * 0.8, { player = player, name = "Tester" })
print("Wolf Zustand:", wolf.state, math.floor(wolf.hp), notes())
Inv.Add(player, "raw_meat", 5)
standNear(wolf.pos.X + 3, wolf.pos.Z)
for i = 1, 3 do Cre.Interact(player, wolf) steps(5) end
print("Wolf Besitzer:", wolf.owner == player, wolf.state, notes())
print("Pets:", #Cre.PetList(player), "data.creatures:", #data.creatures)
act("pet", wolf.uid, "stay") steps(2)
print("stay:", wolf.state, notes())
act("pet", wolf.uid, "follow") steps(30)
print("follow: Abstand", math.floor((wolf.pos - root.CFrame.Position).Magnitude))
-- Reiten
Cre.Mount(player, wolf)
print("Reitet:", PS.State(player).riding == wolf, wolf.state)
local p0 = wolf.pos
act("ride", roblox.Vector3.new(1, 0, 0), true)
print("DBG rideMove", wolf.rideMove, "SeatPart", player.Character:FindFirstChildOfClass("Humanoid").SeatPart)
steps(20)
print("Ritt: bewegt", math.floor((wolf.pos - p0).Magnitude), "Studs")
act("attack", "light", roblox.Vector3.new(1, 0, 0)) steps(2)
act("dismount") steps(2)
print("Abgestiegen:", PS.State(player).riding == nil, wolf.state)

-- 5) Kampf: Troll greift an
local troll
for _, c in Cre.All() do if c.id == "troll" and c.owner == nil then troll = c break end end
PS.State(player).protectedUntil = 0
local hum = player.Character:FindFirstChildOfClass("Humanoid")
hum.Health = 100
standNear(troll.pos.X + 6, troll.pos.Z)
troll.home = troll.pos
steps(60)
print("Troll:", troll.state, "Spieler HP:", math.floor(hum.Health), "Kinds:", _G.kinds["FX:cwindup"], _G.kinds["FX:cstrike"], _G.kinds["FX:hurt"])
-- Blocken
hum.Health = 100
act("block", true) steps(1)
PS.State(player).blockSince = _G.NOW - 1
do local p0 = root.CFrame.Position local tgt = roblox.Vector3.new(troll.pos.X, p0.Y, troll.pos.Z) root.CFrame = roblox.CFrame.lookAt(p0, tgt) end
do local st = PS.State(player) local r2 = player.Character.PrimaryPart print("DBG block", st.blocking, st.dead, r2 == root, r2.CFrame.LookVector, (troll.pos - r2.CFrame.Position).Unit, st.staggerUntil > _G.NOW) end
local dmg = Combat.DamagePlayer(player, 30, { creature = troll, name = "Troll", from = troll.pos })
print("Geblockt: Schaden", dmg, "Ausdauer", math.floor(PS.State(player).stamina))
act("block", false)
-- Ausweichen
local okD = PS.Dodge(player)
print("Ausweichen", okD, "Schaden in Iframes:", Combat.DamagePlayer(player, 30, { creature = troll, name = "Troll", from = troll.pos }))
-- Spieler greift Troll an mit Speer
for s = 1, 6 do local id = Inv.SlotItem(player, s) if id == "stone_spear" then act("select", s) end end
steps(2)
local trollHp = troll.hp
local tp2 = troll.pos + roblox.Vector3.new(5, 3, 0)
tp(tp2, troll.pos + roblox.Vector3.new(0, 3, 0))
_G.NOW += 5
act("attack", "light", (troll.pos - tp2).Unit) steps(2)
print("Troll HP", math.floor(trollHp), "->", math.floor(troll.hp))
-- Tod und Beutel
PS.State(player).protectedUntil = 0
PS.State(player).invulnUntil = 0
local itemsBefore = count("stone")
Combat.DamagePlayer(player, 999, { creature = troll, name = "Troll", from = troll.pos })
sigOf(hum, "Died"):Fire()
steps(3)
print("Tod: Stein im Inventar", count("stone"), "(vorher", itemsBefore, ") Beutel:", #workspace.Drops:GetChildren(), "tot:", PS.State(player).dead)
_G.NOW += 5
act("respawn") steps(5)
print("Respawn: tot?", PS.State(player).dead, "Pos", player.Character.PrimaryPart.CFrame.Position)

-- 6) Hunger/Durst
local h0, t0v = data.vitals.hunger, data.vitals.thirst
steps(100, 1)
print("Hunger", math.floor(h0), "->", math.floor(data.vitals.hunger), "Durst", math.floor(t0v), "->", math.floor(data.vitals.thirst))

-- 7) Speichern
local okSave = Data.Save(player, false)
print("Speichern:", okSave, "Teile gespeichert:", #data.pieces, "Kreaturen gespeichert:", #data.creatures)
print("Quest am Ende", data.quest, data.questProgress, "Level", data.level, "XP", data.xp)
print("Log:", #data.log)
local ks = {} for k, v in _G.kinds do table.insert(ks, k .. "=" .. v) end table.sort(ks) print(table.concat(ks, " "))
-- Verlassen
sigOf(stubs.Players, "x")

-- ===================== CLIENT =====================
print("===== CLIENT =====")
root = player.Character.PrimaryPart
local pg = Instance.new("PlayerGui") pg.Parent = player
local cam = Instance.new("Camera") cam.Parent = workspace
cam.CFrame = roblox.CFrame.lookAt(root.CFrame.Position + roblox.Vector3.new(0, 8, 14), root.CFrame.Position)
workspace.CurrentCamera = cam
local renderStepped = signal()
pcall(roblox.implementMethod, "Camera", "ViewportPointToRay", function(self, x, y) return { Origin = self.CFrame.Position, Direction = self.CFrame.LookVector } end)
local rayHit = nil
_G.clientRaycast = function() return rayHit end
local cstubs = {
	Players = { LocalPlayer = player, GetPlayerByUserId = function() return nil end, PlayerAdded = signal(), PlayerRemoving = signal(), GetPlayers = function() return { player } end },
	TweenService = { Create = function() return tweenStub() end },
	RunService = { RenderStepped = renderStepped, Heartbeat = signal(), Stepped = signal(), IsStudio = function() return false end },
	UserInputService = { TouchEnabled = true, KeyboardEnabled = false, MouseBehavior = roblox.Enum.MouseBehavior.Default, InputBegan = signal(), InputEnded = signal(), InputChanged = signal(), GetMouseLocation = function() return roblox.Vector2.new(0, 0) end },
	ReplicatedStorage = game:GetService("ReplicatedStorage"),
}
local cgame = setmetatable({}, { __index = function(_, k)
	if k == "GetService" then return function(_, name) return cstubs[name] or game:GetService(name) end end
	return game[k]
end })
local cloaded = {}
local function creq(target)
	if cloaded[target] then return cloaded[target] end
	local env = setmetatable({ game = cgame, workspace = workspace,
		script = target, Instance = Instance, Random = RandomShim, require = creq, task = taskShim,
		TweenInfo = { new = function(...) return { ... } end }, Vector3 = roblox.Vector3, CFrame = roblox.CFrame, Color3 = roblox.Color3,
		RaycastParams = { new = function() return {} end }, UDim2 = roblox.UDim2, UDim = roblox.UDim, Vector2 = roblox.Vector2, Enum = roblox.Enum, Font = roblox.Font,
		NumberSequence = roblox.NumberSequence, ColorSequence = roblox.ColorSequence, NumberRange = roblox.NumberRange,
		os = fakeOs, __P = _G.__P,
	}, { __index = _G })
	local src = _G.posTransform(target.Source):gsub("[%w_]+%.MoveDirection", "Vector3.zero"):gsub("[%w_%.]+%.ViewportSize", "Vector2.new(2000, 1400)")
	local fn, err = luau.load(src, { debugName = target:GetFullName(), environment = env })
	cloaded[target] = fn()
	return cloaded[target]
end
-- Client-Skripte liegen zur Laufzeit in PlayerScripts; hier direkt aus StarterPlayerScripts
local sps = game:GetService("StarterPlayer"):FindFirstChild("StarterPlayerScripts")
local client = sps:FindFirstChild("Client")
local cco = coroutine.create(function() creq(client) end)
run(cco)
print("CLIENT top-level", coroutine.status(cco))
local rf = RS:FindFirstChild("Remotes")
local clientFired = {}
_G.onFire = function(self, p, a1, ...)
	if self.Name == "Notify" then table.insert(lastNotify, a1) end
	local sg = sigOf(self, "OnClientEvent")
	local ok, e = pcall(sg.Fire, sg, a1, ...)
	if not ok then print("CLIENT EVENT ERROR", self.Name, a1 and type(a1) == "table" and a1.kind, e) end
end
-- FireServer vom Client direkt an den Server weiterreichen
pcall(roblox.implementMethod, "RemoteEvent", "FireServer", function() end)
local function frames(n)
	for i = 1, n do
		_G.NOW += 0.016
		local q = queue queue = {}
		for _, item in q do if coroutine.status(item.co) == "suspended" then run(item.co, table.unpack(item.args)) end end
		local ok, e = pcall(function() renderStepped:Fire(0.016) end)
		if not ok then print("CLIENT FRAME ERROR", i, e) break end
	end
end
-- Zustand schicken
data.quest = 3
local Main = req(SSS.Main)
steps(5)
frames(10)
local ui = pg:FindFirstChild("EclipseUI")
print("UI vorhanden:", ui ~= nil, "Elemente:", ui and #ui:GetDescendants())
root = player.Character.PrimaryPart
-- Alle FX-Arten einmal auslösen
local fxs = {
	{ kind = "hit", at = root.CFrame.Position, amount = 12, element = "fire" }, { kind = "hurt", amount = 5, by = "Wolf" }, { kind = "parry", at = root.CFrame.Position },
	{ kind = "gather", node = "tree", at = root.CFrame.Position, item = "wood", n = 3 }, { kind = "crafted", id = "stone_spear", n = 1 },
	{ kind = "loot", name = "Wolf", lines = { "2× Holz" }, xp = 25 }, { kind = "cwindup", uid = 1, at = root.CFrame.Position, ranged = true },
	{ kind = "cstrike", uid = 1, at = root.CFrame.Position }, { kind = "projectile", from = root.CFrame.Position, to = root.CFrame.Position + roblox.Vector3.new(10, 0, 0), style = "staff", element = "fire" },
	{ kind = "tamed", at = root.CFrame.Position }, { kind = "levelup", level = 3 }, { kind = "questDone", title = "Test", xp = 10 },
	{ kind = "mounted", uid = 1, name = "Wolf" }, { kind = "dismounted" }, { kind = "collapse", at = root.CFrame.Position }, { kind = "guardBreak" }, { kind = "tired" },
	{ kind = "death", respawnIn = 4 },
}
for _, fx in fxs do
	local sg = sigOf(rf.FX, "OnClientEvent")
	local ok, e = pcall(sg.Fire, sg, fx)
	if not ok then print("FX ERROR", fx.kind, e) end
end
frames(30)
sigOf(player, "CharacterAdded"):Fire(player.Character)
-- Fenster öffnen
local Windows = creq(sps.Controllers.Windows)
local BuildMode = creq(sps.Controllers.BuildMode)
for _, w in { "inventory", "craft", "build", "creatures", "character" } do
	local ok, e = pcall(Windows.Open, w)
	frames(2)
	print("Fenster", w, ok, e or "")
end
Windows.CloseAll()
-- Truhe über Remote
local chestMsg = { open = true, key = "X", slots = { { id = "wood", n = 5 }, false } }
local sgc = sigOf(rf.Chest, "OnClientEvent") local okc, ec = pcall(sgc.Fire, sgc, chestMsg)
print("Truhe-Fenster", okc, ec or "")
Windows.CloseAll()
-- Baumodus: Fundament anzielen
local tgt = roblox.Vector3.new(gx * 8 + 20, World.HeightAt(gx * 8 + 20, gz * 8), gz * 8)
rayHit = { Position = tgt, Instance = workspace.Terrain }
for _, id in { "foundation", "wall", "ceiling", "door", "ramp", "campfire", "bed" } do
	local ok, e = pcall(BuildMode.Start, id, if id == "campfire" or id == "bed" then nil else "wood")
	frames(3)
	print("Baumodus", id, ok, e or "", "Geist:", workspace:FindFirstChild("BuildGhost") ~= nil)
end
BuildMode.Stop()
local okE, eE = pcall(BuildMode.Edit) frames(12) print("Bearbeiten-Modus", okE, eE or "")
BuildMode.Stop()
frames(5)
print("Client-Test fertig. Toasts:", #ui:FindFirstChildWhichIsA("Frame"):GetChildren())
