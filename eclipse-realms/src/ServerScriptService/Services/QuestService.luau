--!strict
-- QuestService: der Leitfaden. Eine Aufgabe nach der anderen, mit Fortschritt, Belohnung und Leitpfeil.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Quests = require(ReplicatedStorage.Shared.Quests)

local QuestService = {}

local ctx: any
local CREATURE_GUIDES = { deer = true, wolf = true, troll = true, thorn_fiend = true }

function QuestService.Current(player: Player): Quests.Quest?
	local data = ctx.Data.Get(player)
	if not data then
		return nil
	end
	return Quests.List[data.quest]
end

function QuestService.Track(player: Player, kind: string, target: string, n: number)
	local data = ctx.Data.Get(player)
	local q = QuestService.Current(player)
	if not data or not q or n <= 0 then
		return
	end
	if q.kind ~= kind or (q.target ~= "any" and q.target ~= target) then
		return
	end
	data.questProgress = math.min(q.amount, data.questProgress + n)
	if data.questProgress >= q.amount then
		data.quest += 1
		data.questProgress = 0
		ctx.Player.AddXp(player, q.xp)
		ctx.FX(player, { kind = "questDone", title = q.title, xp = q.xp })
		local nextQ = Quests.List[data.quest]
		if nextQ then
			ctx.Notify(player, "Neue Aufgabe: " .. nextQ.title, Color3.fromRGB(240, 210, 140))
		else
			ctx.Notify(player, "Du hast den Leitfaden von Verdantia abgeschlossen. Die Welt gehört dir!", Color3.fromRGB(240, 210, 140))
		end
	end
	ctx.MarkDirty(player)
end

-- Ziel für den Leitpfeil (nil = kein Pfeil)
function QuestService.GuidePoint(player: Player): Vector3?
	local q = QuestService.Current(player)
	local _, root = ctx.Player.Humanoid(player)
	if not q or not q.guide or not root then
		return nil
	end
	local g = q.guide :: string
	if g == "water" then
		return ctx.World.RiverPoint(root.Position.X)
	elseif CREATURE_GUIDES[g] then
		return ctx.Creatures.Nearest(g, root.Position)
	end
	return ctx.Resources.Nearest(g, root.Position)
end

function QuestService.Init(c: any)
	ctx = c
end

return QuestService
