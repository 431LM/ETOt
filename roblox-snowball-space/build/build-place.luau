-- Baut aus den Quelldateien eine fertige Roblox-Place-Datei.
-- Aufruf (im Ordner roblox-snowball-space): lune run build/build-place
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local Instance = roblox.Instance

local game = Instance.new("DataModel")

local function script(className: string, name: string, path: string, parent: any)
	local s = Instance.new(className)
	s.Name = name
	s.Source = fs.readFile(path)
	s.Parent = parent
	return s
end

local function folder(name: string, parent: any)
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

local workspace = game:GetService("Workspace")
workspace.StreamingEnabled = false -- die Map wird per Skript gebaut, alles soll sofort sichtbar sein
local terrain = Instance.new("Terrain")
terrain.Parent = workspace

local lighting = game:GetService("Lighting")
lighting.Technology = roblox.Enum.Technology.Future -- moderne Beleuchtung mit echten Schatten
game:GetService("Players")
game:GetService("SoundService")

local replicated = game:GetService("ReplicatedStorage")
local shared = folder("Shared", replicated)
script("ModuleScript", "Config", "src/ReplicatedStorage/Shared/Config.luau", shared)
script("ModuleScript", "Util", "src/ReplicatedStorage/Shared/Util.luau", shared)

local sss = game:GetService("ServerScriptService")
script("Script", "Main", "src/ServerScriptService/Main.server.luau", sss)
local modules = folder("Modules", sss)
for _, name in { "DataService", "WorldBuilder", "Models", "BaseService", "EnemyService", "SnowService", "LootService" } do
	script("ModuleScript", name, "src/ServerScriptService/Modules/" .. name .. ".luau", modules)
end

local starterPlayer = game:GetService("StarterPlayer")
local sps = Instance.new("StarterPlayerScripts")
sps.Parent = starterPlayer
script("LocalScript", "Client", "src/StarterPlayerScripts/Client.client.luau", sps)

fs.writeFile("SnowballToSpace.rbxl", roblox.serializePlace(game))
print("✔ SnowballToSpace.rbxl gebaut")

-- Kontrolle: Datei wieder einlesen und Inhalt auflisten
local check = roblox.deserializePlace(fs.readFile("SnowballToSpace.rbxl"))
for _, inst in check:GetDescendants() do
	if inst:IsA("LuaSourceContainer") then
		print(string.format("  %-14s %-40s %6d Zeichen", inst.ClassName, inst:GetFullName(), #(inst :: any).Source))
	end
end
