-- ProgressService: Spielerlevel, Belohnungen, Tutorial, Missionen, tägliche/wöchentliche Aufgaben,
-- Kopfgeld und Login-Serie. Fortschritt wird nur hier auf dem Server gezählt und vergeben.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Quests = require(ReplicatedStorage.Shared.Quests)
local Util = require(ReplicatedStorage.Shared.Util)

local ProgressService = {}
local Tutorial = {}
ProgressService.Tutorial = Tutorial

local ctx: any
local tutorialCount: { [Player]: number } = {}

-- auf welchem Planeten ein Monster vorkommt (für Seltenheits-/Fundort-Logik)
local monsterPlanet: { [string]: number } = {}
for i, def in Config.Planets do
	for _, id in def.enemies do
		monsterPlanet[id] = monsterPlanet[id] or i
	end
	if def.boss then
		monsterPlanet[def.boss] = monsterPlanet[def.boss] or i
	end
	for _, s in def.secrets or {} do
		monsterPlanet[s.id] = monsterPlanet[s.id] or i
	end
end
ProgressService.MonsterPlanet = monsterPlanet

-- die 11 regulären Planeten-Monster (für die Sammel-Mission)
local regularMonsters = {}
for id, def in Config.Enemies do
	if not def.eventOnly and def.rarity ~= "Secret" then
		table.insert(regularMonsters, id)
	end
end

----------------------------------------------------------------------
-- Belohnungen
----------------------------------------------------------------------
function ProgressService.PlanetEgg(data: any): string
	return Config.PlanetEgg[math.clamp(data.maxPlanet, 1, #Config.PlanetEgg)]
end

-- Vergibt eine Belohnung und zeigt sie dem Spieler als Karte an
function ProgressService.Grant(player: Player, reward: Quests.Reward, source: string)
	local data = ctx.Data.Get(player)
	if not data then
		return
	end
	local lines = {}
	if reward.coins and reward.coins > 0 then
		data.coins += reward.coins
		table.insert(lines, Util.Format(reward.coins) .. " Münzen")
	end
	local eggs = table.clone(reward.eggs or {})
	if reward.planetEgg then
		local id = ProgressService.PlanetEgg(data)
		eggs[id] = (eggs[id] or 0) + reward.planetEgg
	end
	for id, n in eggs do
		if Config.Eggs[id] then
			data.eggs[id] = (data.eggs[id] or 0) + n
			table.insert(lines, n .. "× " .. Config.Eggs[id].name)
		end
	end
	if reward.ores then
		for id, n in reward.ores do
			if Config.Ores[id] then
				data.ores[id] = (data.ores[id] or 0) + n
				table.insert(lines, n .. "× " .. Config.Ores[id].name)
			end
		end
		ProgressService.CheckState(player)
	end
	if reward.boxes then
		for id, n in reward.boxes do
			if Config.Boxes[id] then
				data.boxes[id] = (data.boxes[id] or 0) + n
				table.insert(lines, n .. "× " .. Config.Boxes[id].name)
			end
		end
	end
	if reward.boost then
		ctx.AddBoost(player, reward.boost.kind, reward.boost.minutes)
		table.insert(lines, "Boost: " .. reward.boost.kind .. " " .. reward.boost.minutes .. " Min")
	end
	if reward.xp then
		ProgressService.AddXp(player, reward.xp)
		table.insert(lines, reward.xp .. " XP")
	end
	ctx.UpdateLeaderstats(player)
	ctx.MarkDirty(player)
	ctx.Remotes.Reward:FireClient(player, { kind = "grant", title = source, lines = lines })
end

----------------------------------------------------------------------
-- Level
----------------------------------------------------------------------
function ProgressService.AddXp(player: Player, amount: number)
	local data = ctx.Data.Get(player)
	if not data or amount <= 0 then
		return
	end
	data.xp += amount
	local leveled = false
	while data.xp >= Config.XpForLevel(data.level) do
		data.xp -= Config.XpForLevel(data.level)
		data.level += 1
		leveled = true
		local coins = Config.TierCoins(data.maxPlanet, 80 + data.level * 15)
		data.coins += coins
		ctx.Remotes.LevelUp:FireClient(player, data.level, coins)
		for _, w in Config.Weapons do
			if w.level == data.level and w.level > 1 then
				ctx.Notify(player, "Level " .. data.level .. ": In der Schmiede kannst du jetzt " .. w.name .. " bauen.", w.color)
			end
		end
		for _, pk in Config.Picks do
			if pk.level == data.level and pk.level > 1 then
				ctx.Notify(player, "Level " .. data.level .. ": In der Schmiede kannst du jetzt die " .. pk.name .. " bauen.", pk.head)
			end
		end
		for _, a in Config.Armors do
			if a.level == data.level then
				ctx.Notify(player, "Level " .. data.level .. ": In der Schmiede kannst du jetzt " .. a.name .. " bauen.", a.color)
			end
		end
	end
	if leveled then
		ctx.UpdateTitle(player)
		ctx.UpdateLeaderstats(player)
	end
	ctx.MarkDirty(player)
end

----------------------------------------------------------------------
-- Aufgaben
----------------------------------------------------------------------
local function matches(quest: any, kind: string, key: string): boolean
	if quest.kind ~= kind then
		return false
	end
	if quest.target == "any" or quest.target == key then
		return true
	end
	if (kind == "photo" or kind == "boss" or kind == "kill") and Config.RarityOrder[quest.target] then
		local def = Config.Enemies[key]
		return def ~= nil and (Config.RarityOrder[def.rarity] or 0) >= Config.RarityOrder[quest.target]
	end
	return false
end

local function complete(player: Player, quest: any, label: string)
	quest.done = true
	quest.progress = quest.amount
	ctx.Notify(player, label .. " erledigt: " .. quest.text, Color3.fromRGB(150, 220, 170))
	ctx.Sound(player, "quest")
	ProgressService.Grant(player, quest.reward, label .. ": " .. quest.text)
end

-- Opas Funkgerät: meldet sich zum aktuellen Schritt (Tutorial oder Story-Mission)
function ProgressService.Radio(player: Player, delay: number?)
	task.delay(delay or 2.5, function()
		local data = ctx.Data.Get(player)
		if not data or not player.Parent then
			return
		end
		local text: string? = nil
		local step = if data.tutorial > 0 then Quests.Tutorial[data.tutorial] else nil
		if step then
			text = Quests.TutorialRadio[step.id]
		else
			text = Quests.Radio[data.mission]
		end
		if text then
			local chapter = (Quests.Missions[data.mission] and Quests.Missions[data.mission].chapter) or 5
			ctx.Remotes.Reward:FireClient(player, { kind = "radio", text = text, chapter = Quests.ChapterNames[chapter] or "" })
		end
	end)
end

local function advanceMission(player: Player, data: any)
	local mission = Quests.Missions[data.mission]
	if not mission then
		return
	end
	if data.missionProgress >= mission.amount then
		complete(player, table.clone(mission), "Mission")
		data.mission += 1
		data.missionProgress = 0
		if data.tutorial <= 0 then
			ProgressService.Radio(player, 3)
		end
		ProgressService.CheckState(player)
	end
end

-- Zustände, die man nicht "zählt", sondern prüft (Planet erreicht, Basis-Stufe, Sammlung, Startkraft)
function ProgressService.CheckState(player: Player)
	local data = ctx.Data.Get(player)
	if not data then
		return
	end
	local mission = Quests.Missions[data.mission]
	if mission then
		local value: number? = nil
		if mission.kind == "reach" then
			value = if data.maxPlanet >= (tonumber(mission.target) or 99) then 1 else 0
		elseif mission.kind == "baselevel" then
			value = data.upgrades.base or 0
		elseif mission.kind == "collection" then
			local n = 0
			for _, id in regularMonsters do
				if (data.monsters[id] or 0) > 0 then
					n += 1
				end
			end
			value = n
		elseif mission.kind == "camera" and data.cameras[mission.target] then
			value = 1
		elseif mission.kind == "page" then
			value = if data.pages[mission.target] then 1 else 0
		elseif mission.kind == "depth" then
			value = if data.mineDepth >= (tonumber(mission.target) or 99) then 1 else 0
		elseif mission.kind == "craft" and (data.weapons[mission.target] or data.armors[mission.target] or data.picks[mission.target]) then
			value = 1
		end
		if value then
			data.missionProgress = math.min(value, mission.amount)
			advanceMission(player, data)
		end
	end
	-- Story: neues Kapitel, sobald ein Riss geöffnet oder der letzte Wächter fotografiert wurde
	local chapter = math.clamp(data.maxPlanet, 0, 4)
	if (data.monsters.dark_santa or 0) > 0 then
		chapter = 5
	end
	if chapter > data.chapter then
		data.chapter = chapter
		local story = Quests.Story[chapter]
		if story then
			task.delay(if chapter == 0 then 2 else 4.5, function()
				if player.Parent then
					ctx.Remotes.Reward:FireClient(player, { kind = "chapter", index = chapter, title = story.title, text = story.text })
				end
			end)
		end
	end
	-- Tutorial-Schritte, die man prüft statt zählt
	if Tutorial.IsAt(player, "forge") and data.weapons.copper_spear then
		Tutorial.Advance(player)
	elseif Tutorial.IsAt(player, "pick") and data.picks.copper_pick then
		Tutorial.Advance(player)
	elseif Tutorial.IsAt(player, "shard") and ((data.ores.shard or 0) >= 3 or data.maxPlanet >= 1) then
		Tutorial.Advance(player)
	end
	ctx.MarkDirty(player)
end

function ProgressService.Track(player: Player, kind: string, key: string, amount: number)
	local data = ctx.Data.Get(player)
	if not data then
		return
	end
	for _, list in { data.daily.list, data.weekly.list } do
		for _, quest in list do
			if not quest.done and matches(quest, kind, key) then
				quest.progress = math.min(quest.amount, quest.progress + amount)
				if quest.progress >= quest.amount then
					complete(player, quest, if list == data.weekly.list then "Wochen-Challenge" else "Tagesaufgabe")
				end
			end
		end
	end
	local mission = Quests.Missions[data.mission]
	if mission and matches(mission, kind, key) and mission.kind ~= "reach" and mission.kind ~= "baselevel" and mission.kind ~= "collection" and mission.kind ~= "page" and mission.kind ~= "camera" then
		data.missionProgress = math.min(mission.amount, data.missionProgress + amount)
		advanceMission(player, data)
	end
	if kind == "photo" then
		data.bounty.progress += amount
		if data.bounty.progress >= Quests.BountyAmount then
			data.bounty.progress = 0
			data.bounty.completed += 1
			ctx.Notify(player, "Fotojagd #" .. data.bounty.completed .. " erfüllt!", Color3.fromRGB(230, 180, 100))
			ProgressService.Grant(player, Quests.BountyReward(data.maxPlanet), "Fotojagd")
		end
	end
	Tutorial.OnEvent(player, kind, amount)
	if kind == "photo" or kind == "upgrade" or kind == "camera" or kind == "page" or kind == "craft" or kind == "ore" then
		ProgressService.CheckState(player)
	end
	ctx.MarkDirty(player)
end

-- neue Tages-/Wochenaufgaben, wenn ein neuer Tag/eine neue Woche begonnen hat
function ProgressService.EnsureQuests(player: Player)
	local data = ctx.Data.Get(player)
	if not data then
		return
	end
	local now = os.time()
	local day = Quests.DayNumber(now)
	if data.daily.day ~= day then
		data.daily = { day = day, list = Quests.GenerateDaily(player.UserId, day, data.maxPlanet) }
		ctx.MarkDirty(player)
	end
	local week = Quests.WeekNumber(now)
	if data.weekly.week ~= week then
		data.weekly = { week = week, list = Quests.GenerateWeekly(player.UserId, week, data.maxPlanet) }
		ctx.MarkDirty(player)
	end
end

-- Tägliche Login-Belohnung
function ProgressService.Login(player: Player)
	local data = ctx.Data.Get(player)
	if not data then
		return
	end
	local day = Quests.DayNumber(os.time())
	if data.login.lastDay == day then
		return
	end
	data.login.streak = if data.login.lastDay == day - 1 then data.login.streak + 1 else 1
	data.login.lastDay = day
	local index = ((data.login.streak - 1) % #Quests.LoginRewards) + 1
	local entry = Quests.LoginRewards[index]
	local reward = table.clone(entry.reward)
	if reward.coins then
		reward.coins = Config.TierCoins(data.maxPlanet, reward.coins)
	end
	ctx.Remotes.Login:FireClient(player, data.login.streak, index)
	ProgressService.Grant(player, reward, "Tag " .. data.login.streak .. " · Login-Belohnung")
end

----------------------------------------------------------------------
-- Tutorial
----------------------------------------------------------------------
local function stepId(data: any): string?
	local step = Quests.Tutorial[data.tutorial]
	return step and step.id
end

function Tutorial.IsAt(player: Player, id: string): boolean
	local data = ctx.Data.Get(player)
	return data ~= nil and data.tutorial > 0 and stepId(data) == id
end

function Tutorial.Advance(player: Player)
	local data = ctx.Data.Get(player)
	if not data or data.tutorial <= 0 then
		return
	end
	tutorialCount[player] = 0
	data.tutorial += 1
	ctx.Sound(player, "quest")
	if data.tutorial > #Quests.Tutorial then
		data.tutorial = 0
		ctx.Remotes.Banner:FireClient(player, "DU HAST DIE ERSTE NACHT ÜBERLEBT", Color3.fromRGB(230, 190, 120))
		ProgressService.Grant(player, Quests.TutorialReward, "Tutorial-Belohnung")
		-- Starterpaket genau jetzt einmal vorstellen (nur wenn es im Creator Hub eingerichtet ist)
		task.delay(4, function()
			if player.Parent then
				ctx.Monetization.OfferStarterPack(player)
			end
		end)
		ProgressService.Radio(player, 9)
	else
		ProgressService.Radio(player, 1.5)
		-- der nächste Schritt könnte schon erfüllt sein (z. B. genug Schnee)
		ProgressService.CheckState(player)
	end
	ctx.MarkDirty(player)
end

function Tutorial.Skip(player: Player)
	local data = ctx.Data.Get(player)
	if data and data.tutorial > 0 then
		data.tutorial = 0
		ctx.Notify(player, "Tutorial übersprungen. Deine Ziele stehen in „Opas Tagebuch“.", Color3.fromRGB(200, 210, 240))
		ctx.MarkDirty(player)
	end
end

local TUTORIAL_COUNT = { dig = { kind = "dig", n = 12 }, ore = { kind = "ore", n = 6 } }

function Tutorial.OnEvent(player: Player, kind: string, amount: number)
	local data = ctx.Data.Get(player)
	if not data or data.tutorial <= 0 then
		return
	end
	local id = stepId(data)
	local goal = TUTORIAL_COUNT[id or ""]
	if goal and goal.kind == kind then
		tutorialCount[player] = (tutorialCount[player] or 0) + amount
		if tutorialCount[player] >= goal.n then
			Tutorial.Advance(player)
		end
	elseif (id == "kill" and kind == "kill") or (id == "forge" and kind == "craft") or (id == "pick" and kind == "craft") or (id == "bank" and kind == "bank")
		or (id == "vault" and kind == "vault") or (id == "upgrade" and kind == "upgrade") then
		Tutorial.Advance(player)
	end
end

function Tutorial.Progress(player: Player): number
	return tutorialCount[player] or 0
end

-- Zielpunkt für den Pfeil
function Tutorial.Target(player: Player): Vector3?
	local data = ctx.Data.Get(player)
	if not data or data.tutorial <= 0 then
		return nil
	end
	local id = stepId(data)
	if id == "dig" or id == "ore" or id == "shard" then
		return Vector3.new(0, 3, Config.Mine.max.Z - 6)
	elseif id == "forge" or id == "pick" then
		return Config.ForgePosition + Vector3.new(0, 3, 0)
	elseif id == "bank" then
		return ctx.World.mine.surfaceLift.Position
	elseif id == "kill" then
		local level = ctx.World.mine.levels[1]
		return level.center + Vector3.new(0, 3, 0)
	elseif id == "home" then
		return ctx.Bases.GetSpawn(player).Position
	elseif id == "pedestal" then
		return ctx.Bases.GetFirstPedestal(player)
	elseif id == "vault" then
		return ctx.Bases.GetVaultPosition(player)
	end
	return nil
end

-- Schritte, die über die Position erkannt werden (Rampe, Basis, Sockel)
local function proximityLoop()
	while true do
		task.wait(0.5)
		for _, player in Players:GetPlayers() do
			local data = ctx.Data.Get(player)
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if data and data.tutorial > 0 and root then
				local id = stepId(data)
				local target: Vector3? = nil
				local radius = 0
				if id == "home" then
					target, radius = ctx.Bases.GetSpawn(player).Position, 45
				elseif id == "pedestal" then
					target, radius = ctx.Bases.GetFirstPedestal(player), 14
				end
				if target and (root.Position - target).Magnitude <= radius then
					Tutorial.Advance(player)
				end
			end
		end
	end
end

function Tutorial.State(player: Player): any
	local data = ctx.Data.Get(player)
	if not data or data.tutorial <= 0 then
		return nil
	end
	local step = Quests.Tutorial[data.tutorial]
	local text = step.text
	local goal = TUTORIAL_COUNT[step.id]
	if goal then
		text ..= string.format(" (%d/%d)", math.min(goal.n, tutorialCount[player] or 0), goal.n)
	elseif step.id == "shard" then
		text ..= string.format(" (%d/3)", math.min(3, data.ores.shard or 0))
	end
	return { step = data.tutorial, total = #Quests.Tutorial, text = text, hint = step.hint, target = Tutorial.Target(player) }
end

function ProgressService.Cleanup(player: Player)
	tutorialCount[player] = nil
end

function ProgressService.Init(c: any)
	ctx = c
	task.spawn(proximityLoop)
	-- Tageswechsel während des Spielens
	task.spawn(function()
		while true do
			task.wait(60)
			for _, player in Players:GetPlayers() do
				ProgressService.EnsureQuests(player)
				ProgressService.Login(player)
			end
		end
	end)
end

return ProgressService
