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
	maxPlanet: number,
	vault: number,
	lastIncome: number,
	lastOnline: number,
	totalCaptured: number,
	totalKills: number,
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
		maxPlanet = 0,
		vault = 0,
		lastIncome = 0,
		lastOnline = os.time(),
		totalCaptured = 0,
		totalKills = 0,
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
					reconcile(result, defaultData())
					data = result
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

function DataService.Save(player: Player)
	local data = profiles[player]
	if not data or not store or not canSave[player] then
		return
	end
	data.lastOnline = os.time()
	for attempt = 1, 3 do
		local ok, err = pcall(function()
			(store :: DataStore):SetAsync(key(player), data, { player.UserId })
		end)
		if ok then
			return
		end
		warn(string.format("[DataService] Speichern fehlgeschlagen (%d/3): %s", attempt, tostring(err)))
		task.wait(1.5 * attempt)
	end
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
