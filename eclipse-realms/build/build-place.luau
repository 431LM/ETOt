-- Baut aus den Quelldateien eine fertige Roblox-Place-Datei.
-- Aufruf (im Ordner eclipse-realms): lune run build/build-place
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
workspace.StreamingEnabled = false -- die Welt wird per Skript gebaut; Detailmodelle sind sparsam, daher ohne Streaming
workspace.FallenPartsDestroyHeight = -2000 -- Zeit für die Absturz-Rettung des Servers
local terrain = Instance.new("Terrain")
terrain.Parent = workspace

local lighting = game:GetService("Lighting")
lighting.Technology = roblox.Enum.Technology.Future -- moderne Beleuchtung mit echten Schatten
lighting.GlobalShadows = true
lighting.EnvironmentDiffuseScale = 1
lighting.EnvironmentSpecularScale = 1
-- Charaktere: R15, kein Standard-Rucksack (eigenes Inventar)
local sp = game:GetService("StarterPlayer")
sp.CharacterWalkSpeed = 16
sp.CharacterUseJumpPower = true
sp.CharacterJumpPower = 46
game:GetService("Players")
game:GetService("SoundService")

-- Alle Skripte aus src/ übernehmen (wie Rojo):
--   *.server.luau -> Script, *.client.luau -> LocalScript, sonst ModuleScript, Ordner -> Folder
local function className(file: string): (string, string)
	if file:match("%.server%.luau$") then
		return "Script", (file:gsub("%.server%.luau$", ""))
	elseif file:match("%.client%.luau$") then
		return "LocalScript", (file:gsub("%.client%.luau$", ""))
	end
	return "ModuleScript", (file:gsub("%.luau$", ""))
end

local sourcemap = { name = "Game", className = "DataModel", children = {} }

local function addDir(dir: string, parent: any, mapNode: any)
	local entries = fs.readDir(dir)
	table.sort(entries)
	for _, entry in entries do
		local path = dir .. "/" .. entry
		if fs.isDir(path) then
			local f = folder(entry, parent)
			local node = { name = entry, className = "Folder", children = {} }
			table.insert(mapNode.children, node)
			addDir(path, f, node)
		elseif entry:match("%.luau$") then
			local cls, name = className(entry)
			script(cls, name, path, parent)
			table.insert(mapNode.children, { name = name, className = cls, filePaths = { path } })
		end
	end
end

local roots = {
	{ dir = "src/ReplicatedStorage", parent = game:GetService("ReplicatedStorage"), name = "ReplicatedStorage" },
	{ dir = "src/ServerScriptService", parent = game:GetService("ServerScriptService"), name = "ServerScriptService" },
}
local sps = Instance.new("StarterPlayerScripts")
sps.Parent = sp
table.insert(roots, { dir = "src/StarterPlayerScripts", parent = sps, name = "StarterPlayerScripts" })

-- Leeres "Health"-Skript ersetzt die Standard-Regeneration von Roblox (Regeneration rechnet PlayerService)
local scs = Instance.new("StarterCharacterScripts")
scs.Parent = sp
script("Script", "Health", "build/EmptyHealth.server.luau", scs)

for _, root in roots do
	local node = { name = root.name, className = if root.name == "StarterPlayerScripts" then "StarterPlayerScripts" else root.name, children = {} }
	if root.name == "StarterPlayerScripts" then
		table.insert(sourcemap.children, { name = "StarterPlayer", className = "StarterPlayer", children = { node } })
	else
		table.insert(sourcemap.children, node)
	end
	addDir(root.dir, root.parent, node)
end

local serde = require("@lune/serde")
fs.writeFile("sourcemap.json", serde.encode("json", sourcemap, true))

fs.writeFile("EclipseRealms.rbxl", roblox.serializePlace(game))
print("✔ EclipseRealms.rbxl gebaut")

-- Kontrolle: Datei wieder einlesen und Inhalt auflisten
local check = roblox.deserializePlace(fs.readFile("EclipseRealms.rbxl"))
for _, inst in check:GetDescendants() do
	if inst:IsA("LuaSourceContainer") then
		print(string.format("  %-14s %-40s %6d Zeichen", inst.ClassName, inst:GetFullName(), #(inst :: any).Source))
	end
end
