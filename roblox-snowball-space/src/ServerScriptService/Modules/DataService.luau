-- DataService: lädt und speichert Spielerdaten (DataStore) mit Wiederholversuchen.
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local DataService = {}

export type PlayerData = {
	coins: number,
	snow: number,
	upgrades: { [string]: number },
	monsters: { [string]: number },
	mutants: { [string]: { [string]: number } }, -- Mutationen je Monster (Teilmenge von monsters)
	boxes: { [string]: number },
	giftAt: number, -- Spielzeit (s) bis zum nächsten Gratis-Geschenk
	giftCount: number,
	maxPlanet: number,
	vault: number,
	lastIncome: number,
	lastOnline: number,
	totalCaptured: number, -- Fotos, die sicher heimgebracht wurden
	totalPhotos: number, -- alle geblitzten Monster (auch verlorene Fotos)
	-- seit dem großen Update
	xp: number,
	level: number,
	cameras: { [string]: boolean },
	equippedCamera: string,
	pages: { [string]: boolean }, -- gefundene Tagebuchseiten
	chapter: number, -- höchstes gesehenes Story-Kapitel (Karten nur einmal zeigen)
	eggs: { [string]: number },
	boosts: { [string]: number }, -- Ablauf als os.time()
	discovered: { [string]: boolean }, -- im Fotoalbum (fotografiert und heimgebracht)
	tutorial: number, -- nächster Schritt (1..10), 0 = fertig/übersprungen
	mission: number,
	missionProgress: number,
	daily: { day: number, list: { any } },
	weekly: { week: number, list: { any } },
	bounty: { progress: number, completed: number },
	login: { lastDay: number, streak: number },
	starterPackOffered: boolean,
	purchases: { [string]: boolean }, -- einmalige Produkte (Starterpaket, Skins)
	receipts: { [string]: number }, -- bereits verarbeitete Kauf-IDs (gegen doppelte Gutschrift)
	title: string,
	stats: { [string]: number },
	treasureDay: number,
	treasures: { [string]: boolean },
	-- Mine, Schmiede, Kampf
	ores: { [string]: number },
	trophies: { [string]: number },
	weapons: { [string]: boolean },
	equippedWeapon: string,
	armors: { [string]: boolean },
	equippedArmor: string,
	mineDepth: number, -- tiefste erreichte Höhle
	picks: { [string]: boolean },
	equippedPick: string,
	bag: { [string]: number }, -- Erz im Beutel (kommt erst am Förderkorb ins Lager)
	defeated: { [string]: number }, -- besiegte Bosse
	freeReviveDay: number, -- VIP: letzter Tag mit Gratis-Rettung
}

local store: DataStore? = nil
do
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(Config.DataStoreName)
	end)
	if ok then
		store = result
	else
		warn("[DataService] DataStore nicht verfügbar (in Studio: Game Settings > Security > API Services aktivieren):", result)
	end
end

local profiles: { [Player]: PlayerData } = {}
local canSave: { [Player]: boolean } = {}

local function defaultData(): PlayerData
	local upgrades = {}
	for _, def in Config.Upgrades do
		upgrades[def.id] = 0
	end
	return {
		coins = Config.StartCoins,
		snow = 0,
		upgrades = upgrades,
		monsters = {},
		mutants = {},
		boxes = { wood = 1 },
		giftAt = 0,
		giftCount = 0,
		maxPlanet = 0,
		vault = 0,
		lastIncome = 0,
		lastOnline = os.time(),
		totalCaptured = 0,
		totalPhotos = 0,
		xp = 0,
		level = 1,
		cameras = { box = true },
		equippedCamera = "box",
		pages = {},
		chapter = -1,
		eggs = {},
		boosts = {},
		discovered = {},
		tutorial = 1,
		mission = 1,
		missionProgress = 0,
		daily = { day = -1, list = {} },
		weekly = { week = -1, list = {} },
		bounty = { progress = 0, completed = 0 },
		login = { lastDay = -1, streak = 0 },
		starterPackOffered = false,
		purchases = {},
		receipts = {},
		title = "",
		stats = { goldenFlakes = 0, chests = 0, launches = 0, bossKills = 0, hatched = 0, caught = 0, escapes = 0, kills = 0, elites = 0, dug = 0, crafted = 0 },
		treasureDay = -1,
		treasures = {},
		ores = { copper = 0, iron = 0, gold = 0, frost = 0, shard = 0 },
		trophies = {},
		weapons = { stick = true },
		equippedWeapon = "stick",
		armors = {},
		equippedArmor = "",
		mineDepth = 0,
		picks = { old_pick = true },
		equippedPick = "old_pick",
		bag = {},
		defeated = {},
		freeReviveDay = -1,
	}
end

-- Fehlende Felder (z. B. nach einem Update) mit Standardwerten auffüllen
local function reconcile(data: any, template: any)
	for key, value in template do
		if data[key] == nil then
			data[key] = value
		elseif type(value) == "table" and type(data[key]) == "table" then
			reconcile(data[key], value)
		end
	end
end

local function key(player: Player): string
	return "p_" .. player.UserId
end

function DataService.Load(player: Player): PlayerData
	local data: PlayerData = defaultData()
	local loaded = false

	if store then
		for attempt = 1, 3 do
			local ok, result = pcall(function()
				return (store :: DataStore):GetAsync(key(player))
			end)
			if ok then
				if type(result) == "table" then
					local isOld = result.tutorial == nil
					local beforeMine = result.ores == nil
					local beforeTerrain = result.picks == nil
					reconcile(result, defaultData())
					data = result
					if (beforeMine or beforeTerrain) and (result.maxPlanet or 0) < 1 and data.tutorial > 0 then
						data.tutorial = 1 -- neues Tutorial (Mine statt Schneeball)
					end
					-- Bestehende Spieler (vor dem Update) überspringen das Tutorial
					if (isOld or beforeMine) and (result.maxPlanet or 0) >= 1 then
						data.tutorial = 0
					end
					-- alte Seltenheits-Namen sind nur Anzeige; Monster-IDs bleiben gleich
				end
				loaded = true
				break
			end
			warn(string.format("[DataService] Laden fehlgeschlagen (%d/3): %s", attempt, tostring(result)))
			task.wait(1.5 * attempt)
		end
	end

	-- Nur speichern, wenn wirklich geladen wurde, damit nie alte Daten überschrieben werden
	canSave[player] = loaded
	profiles[player] = data
	return data
end

function DataService.Get(player: Player): PlayerData?
	return profiles[player]
end

function DataService.CanSave(player: Player): boolean
	return canSave[player] == true
end

-- true = gespeichert
function DataService.Save(player: Player): boolean
	local data = profiles[player]
	if not data or not store or not canSave[player] then
		return false
	end
	-- alte Kauf-IDs ausdünnen (nur die letzten 60 behalten)
	local ids = {}
	for id, t in data.receipts do
		table.insert(ids, { id = id, t = t })
	end
	if #ids > 60 then
		table.sort(ids, function(a, b)
			return a.t > b.t
		end)
		for i = 61, #ids do
			data.receipts[ids[i].id] = nil
		end
	end
	data.lastOnline = os.time()
	for attempt = 1, 3 do
		local ok, err = pcall(function()
			(store :: DataStore):SetAsync(key(player), data, { player.UserId })
		end)
		if ok then
			return true
		end
		warn(string.format("[DataService] Speichern fehlgeschlagen (%d/3): %s", attempt, tostring(err)))
		task.wait(1.5 * attempt)
	end
	return false
end

function DataService.Release(player: Player)
	DataService.Save(player)
	profiles[player] = nil
	canSave[player] = nil
end

function DataService.All(): { [Player]: PlayerData }
	return profiles
end

return DataService
