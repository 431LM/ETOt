-- BlackHoleService: das Schwarze-Loch-Event über Frosthain.
-- Ablauf: Warnung (Himmel verzerrt sich) -> Schlund öffnet sich (Schnee ×2, Secrets häufiger,
-- der Schlundwandler streift durchs Dorf) -> Schlund schließt sich.
-- Der Server setzt nur Workspace-Attribute; jeder Client baut die Erscheinung selbst (keine Netzwerklast).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local BlackHoleService = {}
local ctx: any

local function broadcast(text: string, color: Color3)
	for _, player in Players:GetPlayers() do
		ctx.Notify(player, text, color)
	end
end

local function runEvent()
	local bh = Config.BlackHole
	local now = os.time()
	workspace:SetAttribute("BlackHoleWarning", now + bh.warning)
	broadcast("Der Himmel über Frosthain verbiegt sich. Etwas öffnet sich …", Color3.fromRGB(170, 140, 255))
	task.wait(bh.warning)
	workspace:SetAttribute("BlackHoleWarning", nil)
	workspace:SetAttribute("BlackHoleActive", true)
	workspace:SetAttribute("BlackHoleEnds", os.time() + bh.duration)
	for _, player in Players:GetPlayers() do
		ctx.Remotes.Banner:FireClient(player, "DER SCHLUND IST OFFEN", Color3.fromRGB(190, 120, 255))
		ctx.Sound(player, "boss")
	end
	broadcast(string.format("Schwarzes Loch: %d× Schnee, mehr Secret-Monster – und der Schlundwandler ist im Dorf. Fotografiere ihn!", bh.snowMult), Color3.fromRGB(190, 150, 255))
	ctx.Enemies.SpawnVoid()
	task.wait(bh.duration)
	workspace:SetAttribute("BlackHoleActive", nil)
	workspace:SetAttribute("BlackHoleEnds", nil)
	ctx.Enemies.ClearHub()
	broadcast("Der Schlund hat sich geschlossen. Vorerst.", Color3.fromRGB(160, 150, 190))
end

-- nur für Tests/Studio: sofort starten
function BlackHoleService.Trigger()
	task.spawn(runEvent)
end

function BlackHoleService.Init(c: any)
	ctx = c
	task.spawn(function()
		task.wait(Config.BlackHole.firstAfter)
		while true do
			runEvent()
			task.wait(math.max(60, Config.BlackHole.every - Config.BlackHole.duration - Config.BlackHole.warning))
		end
	end)
end

return BlackHoleService
