--!strict
-- DataService: Speichern und Laden der Spielerdaten.
--   * Sitzungssperre (lock = JobId + Zeit), damit zwei Server nie gleichzeitig denselben Stand schreiben.
--   * Schema-Version + Bereinigung beim Laden (unbekannte Items, falsche Mengen, kaputte Felder fliegen raus).
--   * Autosave alle Config.AutosaveSeconds, beim Verlassen und beim Herunterfahren.
--   * Wenn der DataStore nicht erreichbar ist: Spiel geht weiter, aber canSave = false (Spieler wird gewarnt).
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Items = require(ReplicatedStorage.Shared.Items)

local DataService = {}

export type Slot = { i: string, n: number }
export type PlayerData = {
	v: number,
	level: number,
	xp: number,
	talentPoints: number,
	talents: { [string]: number },
	vitals: { hp: number, hunger: number, thirst: number, mana: number },
	inv: { [string]: Slot }, -- Schlüssel "1".."30" (DataStore-sicher, keine Lücken-Arrays)
	armor: string?,
	quest: number,
	questProgress: number,
	pieces: { any }, -- Bauteile (BuildService prüft sie beim Laden)
	creatures: { any }, -- gezähmte Kreaturen
	bed: string?,
	stats: { [string]: number },
	log: { string },
	lock: { job: string, t: number }?,
	created: number,
}

local store: DataStore? = nil
local profiles: { [Player]: PlayerData } = {}
local canSave: { [Player]: boolean } = {}
local jobId = if game.JobId ~= "" then game.JobId else "studio-" .. tostring(math.random(1, 1e9))
local LOCK_TIMEOUT = 10 * 60

local ok, result = pcall(function()
	return DataStoreService:GetDataStore(Config.DataStoreName)
end)
if ok then
	store = result
else
	warn("[DataService] DataStore nicht verfügbar:", result)
end

function DataService.Template(): PlayerData
	return {
		v = Config.SchemaVersion,
		level = 1,
		xp = 0,
		talentPoints = 0,
		talents = {},
		vitals = { hp = Config.Stats.health, hunger = 80, thirst = 80, mana = Config.Stats.mana },
		inv = {},
		armor = nil,
		quest = 1,
		questProgress = 0,
		pieces = {},
		creatures = {},
		bed = nil,
		stats = { kills = 0, deaths = 0, crafted = 0, gathered = 0, tamed = 0, built = 0, playtime = 0 },
		log = {},
		lock = nil,
		created = os.time(),
	}
end

local function num(v: any, default: number, lo: number, hi: number): number
	if type(v) ~= "number" or v ~= v then
		return default
	end
	return math.clamp(v, lo, hi)
end

-- Bereinigung: alles, was nicht ins Schema passt, wird korrigiert oder verworfen
function DataService.Sanitize(raw: any): PlayerData
	local d = DataService.Template()
	if type(raw) ~= "table" then
		return d
	end
	d.level = math.floor(num(raw.level, 1, 1, Config.MaxLevel))
	d.xp = math.floor(num(raw.xp, 0, 0, 1e9))
	d.talentPoints = math.floor(num(raw.talentPoints, 0, 0, Config.MaxLevel))
	if type(raw.talents) == "table" then
		for id, rank in raw.talents do
			local t = Config.TalentById[id]
			if t and type(rank) == "number" then
				d.talents[id] = math.clamp(math.floor(rank), 0, t.maxRank)
			end
		end
	end
	if type(raw.vitals) == "table" then
		d.vitals.hp = num(raw.vitals.hp, Config.Stats.health, 1, 10000)
		d.vitals.hunger = num(raw.vitals.hunger, 80, 15, 100) -- nie verhungert einloggen
		d.vitals.thirst = num(raw.vitals.thirst, 80, 15, 100)
		d.vitals.mana = num(raw.vitals.mana, Config.Stats.mana, 0, 10000)
	end
	if type(raw.inv) == "table" then
		for key, slot in raw.inv do
			local idx = tonumber(key)
			if idx and idx >= 1 and idx <= Config.Inventory.slots and idx == math.floor(idx) and type(slot) == "table" then
				local def = Items.ById[slot.i]
				if def and type(slot.n) == "number" and slot.n >= 1 then
					d.inv[tostring(idx)] = { i = def.id, n = math.min(math.floor(slot.n), def.stack) }
				end
			end
		end
	end
	if type(raw.armor) == "string" and Items.ById[raw.armor] and Items.ById[raw.armor].kind == "armor" then
		d.armor = raw.armor
	end
	d.quest = math.floor(num(raw.quest, 1, 1, 1000))
	d.questProgress = math.floor(num(raw.questProgress, 0, 0, 1e6))
	if type(raw.pieces) == "table" then
		d.pieces = raw.pieces
	end
	if type(raw.creatures) == "table" then
		d.creatures = raw.creatures
	end
	if type(raw.bed) == "string" then
		d.bed = raw.bed
	end
	if type(raw.stats) == "table" then
		for k, v in raw.stats do
			if type(k) == "string" and type(v) == "number" then
				d.stats[k] = math.max(0, math.floor(v))
			end
		end
	end
	if type(raw.log) == "table" then
		for i = math.max(1, #raw.log - 39), #raw.log do
			if type(raw.log[i]) == "string" then
				table.insert(d.log, raw.log[i])
			end
		end
	end
	d.created = num(raw.created, os.time(), 0, 1e12)
	return d
end

local function key(player: Player): string
	return "player_" .. player.UserId
end

function DataService.Load(player: Player): PlayerData
	local data: PlayerData? = nil
	local saved = false
	if store then
		for attempt = 1, 5 do
			local okLoad, err = pcall(function()
				(store :: DataStore):UpdateAsync(key(player), function(raw: any)
					local lock = type(raw) == "table" and raw.lock
					if type(lock) == "table" and lock.job ~= jobId and type(lock.t) == "number" and os.time() - lock.t < LOCK_TIMEOUT and attempt < 5 then
						-- anderer Server hält noch die Sitzung: nicht überschreiben, gleich erneut versuchen
						data = nil
						return nil
					end
					local clean = DataService.Sanitize(raw)
					clean.lock = { job = jobId, t = os.time() }
					data = clean
					return clean
				end)
			end)
			if okLoad and data then
				saved = true
				break
			elseif not okLoad then
				warn("[DataService] Laden fehlgeschlagen (Versuch " .. attempt .. "):", err)
			end
			task.wait(if attempt < 3 then 2 else 4)
		end
	end
	local final = data or DataService.Template()
	profiles[player] = final
	canSave[player] = saved
	return final
end

function DataService.Get(player: Player): PlayerData?
	return profiles[player]
end

function DataService.CanSave(player: Player): boolean
	return canSave[player] == true
end

function DataService.Save(player: Player, release: boolean): boolean
	local data = profiles[player]
	if not data or not store or not canSave[player] then
		return false
	end
	data.lock = if release then nil else { job = jobId, t = os.time() }
	local okSave, err = pcall(function()
		(store :: DataStore):UpdateAsync(key(player), function(raw: any)
			local lock = type(raw) == "table" and raw.lock
			if type(lock) == "table" and lock.job ~= jobId and type(lock.t) == "number" and os.time() - lock.t < LOCK_TIMEOUT then
				warn("[DataService] Sitzung gehört einem anderen Server – Speichern übersprungen")
				return nil
			end
			return data
		end)
	end)
	if not okSave then
		warn("[DataService] Speichern fehlgeschlagen:", err)
	end
	return okSave
end

function DataService.Release(player: Player)
	DataService.Save(player, true)
	profiles[player] = nil
	canSave[player] = nil
end

function DataService.All(): { [Player]: PlayerData }
	return profiles
end

function DataService.Init()
	task.spawn(function()
		while true do
			task.wait(Config.AutosaveSeconds)
			for player in profiles do
				task.spawn(DataService.Save, player, false)
			end
		end
	end)
	if not RunService:IsStudio() or store then
		game:BindToClose(function()
			for player in profiles do
				DataService.Save(player, true)
			end
		end)
	end
end

return DataService
