-- Preview: 3D-Vorschauen in der Oberfläche (Monster, Kameras, Waffen, Spitzhacken, Eier, Risse).
-- Alle Modelle kommen aus Shared/Models – dieselben, die auch in der Welt stehen. Die Kamera kreist langsam;
-- unsichtbare Vorschauen werden nicht bewegt (spart Leistung auf Tablets und Handys).
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Models = require(Shared:WaitForChild("Models"))

local Preview = {}

type Spin = { camera: Camera, center: Vector3, distance: number, height: number, angle: number, speed: number, sway: boolean?, t: number }
local spinning: { [ViewportFrame]: Spin } = {}

local function isShown(gui: GuiObject): boolean
	local node: Instance? = gui
	while node and node:IsA("GuiObject") do
		if not node.Visible then
			return false
		end
		node = node.Parent
	end
	if node and node:IsA("LayerCollector") then
		return node.Enabled
	end
	return node ~= nil
end

local function setup(vp: ViewportFrame, content: Instance, center: Vector3, distance: number, height: number, speed: number?, sway: boolean?)
	vp:ClearAllChildren()
	local world = Instance.new("WorldModel")
	content.Parent = world
	world.Parent = vp
	local camera = Instance.new("Camera")
	camera.FieldOfView = 32
	camera.Parent = vp
	vp.CurrentCamera = camera
	local spin = { camera = camera, center = center, distance = distance, height = height, angle = if sway then math.pi else 0.6, speed = speed or 0.45, sway = sway, t = math.random() * 6 }
	spinning[vp] = spin
	camera.CFrame = CFrame.lookAt(center + Vector3.new(math.sin(spin.angle) * distance, height, math.cos(spin.angle) * distance), center)
end

-- Begrenzungsbox aller Teile (Tools und lose Teile haben kein GetBoundingBox)
local function bounds(root: Instance): (Vector3, number)
	local minV, maxV = Vector3.new(math.huge, math.huge, math.huge), Vector3.new(-math.huge, -math.huge, -math.huge)
	local parts = if root:IsA("BasePart") then { root } else {}
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") then
			table.insert(parts, d)
		end
	end
	for _, p in parts do
		local half = p.Size / 2
		minV = minV:Min(p.Position - half)
		maxV = maxV:Max(p.Position + half)
	end
	if minV.X == math.huge then
		return Vector3.zero, 2
	end
	return (minV + maxV) / 2, (maxV - minV).Magnitude
end

-- Monster: entdeckt in Farbe, unentdeckt als dunkle Silhouette mit glimmenden Augen
function Preview.monster(vp: ViewportFrame, id: string, discovered: boolean, mut: string?)
	local model = Models.Build(id, 1)
	if discovered and mut then
		Models.ApplyMutation(model, mut)
	end
	local height = model:GetAttribute("Height") or 6
	if not discovered then
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") then
				if d.Material == Enum.Material.Neon then
					d.Color = Color3.fromRGB(120, 30, 40)
				else
					d.Color = Color3.fromRGB(6, 8, 16)
					d.Material = Enum.Material.SmoothPlastic
				end
			elseif d:IsA("ParticleEmitter") or d:IsA("Light") or d:IsA("Highlight") then
				d:Destroy()
			end
		end
		vp.Ambient = Color3.fromRGB(10, 12, 24)
		vp.LightColor = Color3.fromRGB(60, 70, 100)
	else
		vp.Ambient = Color3.fromRGB(110, 125, 165)
		vp.LightColor = Color3.fromRGB(240, 245, 255)
	end
	-- Monster schauen nach -Z: die Kamera pendelt vor ihnen, statt um sie herumzufahren
	setup(vp, model, Vector3.new(0, height * 0.5, 0), height * 2.6 + 2, height * 0.25, 0.5, true)
end

-- Schreckmoment: Nahaufnahme des Gesichts (die Augen sind Neon-Teile). Gibt Kamera, Gesichtsmitte und Abstand zurück.
function Preview.face(vp: ViewportFrame, id: string): (Camera, Vector3, number)
	vp:ClearAllChildren()
	spinning[vp] = nil
	local model = Models.Build(id, 1)
	local height = model:GetAttribute("Height") or 6
	local sum, n = Vector3.zero, 0
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d.Material == Enum.Material.Neon and d.CFrame.Position.Y > height * 0.35 then
			sum += d.CFrame.Position
			n += 1
		end
	end
	local face = if n > 0 then sum / n else Vector3.new(0, height * 0.8, 0)
	local world = Instance.new("WorldModel")
	model.Parent = world
	world.Parent = vp
	local camera = Instance.new("Camera")
	camera.FieldOfView = 55
	camera.Parent = vp
	vp.CurrentCamera = camera
	local dist = math.max(2.2, height * 0.32)
	camera.CFrame = CFrame.lookAt(face + Vector3.new(0, 0, -dist), face)
	return camera, face, dist
end

function Preview.camera(vp: ViewportFrame, cameraId: string)
	local tool = Models.Camera(cameraId)
	local model = Instance.new("Model")
	for _, d in tool:GetChildren() do
		d.Parent = model
	end
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
		end
	end
	local center, size = bounds(model)
	setup(vp, model, center, size * 2.2 + 1, size * 0.2, 0.7)
end

local function toolPreview(vp: ViewportFrame, tool: Tool)
	local model = Instance.new("Model")
	for _, d in tool:GetChildren() do
		d.Parent = model
	end
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
		end
	end
	model:PivotTo(CFrame.Angles(0, 0, math.rad(-35)))
	local center, size = bounds(model)
	setup(vp, model, center, size * 1.6 + 1, size * 0.1, 0.7)
end

function Preview.weapon(vp: ViewportFrame, weaponId: string)
	toolPreview(vp, Models.Weapon(weaponId))
end

function Preview.pick(vp: ViewportFrame, pickId: string)
	toolPreview(vp, Models.Pickaxe(pickId))
end

function Preview.egg(vp: ViewportFrame, eggId: string)
	local egg = Config.Eggs[eggId]
	local model = Instance.new("Model")
	local shell = Instance.new("Part")
	shell.Anchored = true
	shell.Size = Vector3.new(3, 3, 3)
	shell.CFrame = CFrame.new(0, 2, 0)
	shell.Color = egg.color
	shell.Material = if eggId == "premium" then Enum.Material.Glass else Enum.Material.SmoothPlastic
	shell.Reflectance = if eggId == "premium" then 0.25 else 0.05
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Scale = Vector3.new(1, 1.32, 1)
	mesh.Parent = shell
	shell.Parent = model
	-- Zierband
	local band = Instance.new("Part")
	band.Anchored = true
	band.Shape = Enum.PartType.Cylinder
	band.Size = Vector3.new(0.35, 3.05, 3.05)
	band.CFrame = CFrame.new(0, 1.9, 0) * CFrame.Angles(0, 0, math.rad(90))
	band.Color = Color3.fromRGB(232, 196, 110)
	band.Material = Enum.Material.Foil
	band.Parent = model
	setup(vp, model, Vector3.new(0, 2, 0), 11, 1, 0.8)
end

-- Ein Riss: zerklüfteter Spalt im Nichts über einem Stück Boden der Dimension
function Preview.planet(vp: ViewportFrame, index: number)
	local def = Config.Planets[index]
	local model = Instance.new("Model")
	local ground = Instance.new("Part")
	ground.Anchored = true
	ground.Size = Vector3.new(10, 0.6, 6)
	ground.CFrame = CFrame.new(0, -3.4, 0)
	ground.Color = def.groundColor
	ground.Material = def.groundMaterial
	ground.Parent = model
	local rng = Random.new(index)
	local y = -3
	local x = 0
	for _ = 1, 9 do
		local h = rng:NextNumber(0.6, 1)
		local nx = rng:NextNumber(-0.5, 0.5)
		local seg = Instance.new("Part")
		seg.Anchored = true
		seg.Size = Vector3.new(0.35 + (1 - math.abs(y) / 4) * 0.9, 0.2, h + 0.15)
		seg.CFrame = CFrame.lookAt(Vector3.new((x + nx) / 2, y + h / 2, 0), Vector3.new(nx, y + h, 0)) * CFrame.Angles(math.rad(90), 0, 0)
		seg.Color = def.accentColor
		seg.Material = Enum.Material.Neon
		seg.Parent = model
		x, y = nx, y + h
	end
	local void = Instance.new("Part")
	void.Anchored = true
	void.Shape = Enum.PartType.Ball
	void.Size = Vector3.new(2.4, 7, 0.4)
	void.CFrame = CFrame.new(0, 0.3, 0.15)
	void.Color = Color3.new(0, 0, 0)
	void.Material = Enum.Material.SmoothPlastic
	void.Parent = model
	setup(vp, model, Vector3.new(0, 0, 0), 13, 1.5, 0.3, true)
end

-- Vorschau entfernen (z. B. beim Neuaufbau)
function Preview.release(vp: ViewportFrame)
	spinning[vp] = nil
end

local acc = 0
RunService.RenderStepped:Connect(function(dt)
	acc += dt
	if acc < 1 / 30 then
		return
	end
	local step = acc
	acc = 0
	for vp, s in spinning do
		if not vp.Parent then
			spinning[vp] = nil
		elseif isShown(vp) then
			if s.sway then
				s.t += step * s.speed
				s.angle = math.pi + math.sin(s.t) * 0.55
			else
				s.angle += step * s.speed
			end
			s.camera.CFrame = CFrame.lookAt(s.center + Vector3.new(math.sin(s.angle) * s.distance, s.height, math.cos(s.angle) * s.distance), s.center)
		end
	end
end)

return Preview
