--!strict
-- Guard: Schutz gegen manipulierte Anfragen.
--   Rate-Limits je Spieler und Aktion, Typ- und Plausibilitätsprüfungen, Transaktionsprotokoll.
local Guard = {}

local calls: { [Player]: { [string]: number } } = {}
local strikes: { [Player]: number } = {}
local ctx: any

function Guard.Init(c: any)
	ctx = c
end

-- true, wenn die Aktion erlaubt ist (und merkt sich den Zeitpunkt)
function Guard.Rate(player: Player, action: string, interval: number): boolean
	local now = os.clock()
	local t = calls[player]
	if not t then
		t = {}
		calls[player] = t
	end
	if (t[action] or 0) > now then
		return false
	end
	t[action] = now + interval
	return true
end

-- Rate-Limit nachträglich verlängern (z. B. schwere Angriffe)
function Guard.Extend(player: Player, action: string, seconds: number)
	local t = calls[player]
	if t then
		t[action] = math.max(t[action] or 0, os.clock() + seconds)
	end
end

function Guard.Vector(v: any, maxMagnitude: number?): boolean
	if typeof(v) ~= "Vector3" then
		return false
	end
	local vec = v :: Vector3
	if vec.X ~= vec.X or vec.Y ~= vec.Y or vec.Z ~= vec.Z then
		return false
	end
	return vec.Magnitude <= (maxMagnitude or 1e5)
end

function Guard.Unit(v: any): Vector3?
	if not Guard.Vector(v, 2) then
		return nil
	end
	local vec = v :: Vector3
	if vec.Magnitude < 0.5 then
		return nil
	end
	return vec.Unit
end

function Guard.Int(v: any, lo: number, hi: number): number?
	if type(v) ~= "number" or v ~= v or v ~= math.floor(v) or v < lo or v > hi then
		return nil
	end
	return v
end

function Guard.Str(v: any, maxLen: number): string?
	if type(v) ~= "string" or #v == 0 or #v > maxLen then
		return nil
	end
	return v
end

-- Verdächtiges Verhalten zählen (keine Sofort-Kicks bei Lag, erst bei Häufung)
function Guard.Strike(player: Player, reason: string)
	strikes[player] = (strikes[player] or 0) + 1
	if strikes[player] == 25 then
		warn("[Guard] Viele ungültige Anfragen von", player.Name, reason)
	end
end

-- Transaktionsprotokoll (im Spielstand, max. 40 Einträge, plus Server-Ausgabe)
function Guard.Log(player: Player, kind: string, detail: string)
	local data = ctx and ctx.Data.Get(player)
	local line = os.date("!%Y-%m-%d %H:%M") .. " " .. kind .. " " .. detail
	if data then
		table.insert(data.log, line)
		while #data.log > 40 do
			table.remove(data.log, 1)
		end
	end
end

function Guard.Cleanup(player: Player)
	calls[player] = nil
	strikes[player] = nil
end

return Guard
