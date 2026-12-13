--!strict
-- Worlds: die fünf Welten des Universums. Jede Welt wird ein eigener Roblox-Place.
-- placeId = 0 bedeutet: Place existiert noch nicht -> Reisen ist gesperrt (RealmService prüft das).
local Worlds = {}

export type WorldDef = { id: string, name: string, theme: string, placeId: number, playable: boolean, minLevel: number }

Worlds.List = {
	{ id = "verdantia", name = "Verdantia", theme = "Magischer Urwald, Flüsse, Höhlen, Ruinen", placeId = 0, playable = true, minLevel = 1 },
	{ id = "ashen_crown", name = "Ashen Crown", theme = "Vulkane, Lava, Feuerdrachen, Dämonen", placeId = 0, playable = false, minLevel = 15 },
	{ id = "frostfall", name = "Frostfall", theme = "Gletscher, Eisriesen, Frostwyvern", placeId = 0, playable = false, minLevel = 25 },
	{ id = "sunken_veil", name = "The Sunken Veil", theme = "Verfluchte Sümpfe, Alchemie, dunkle Magie", placeId = 0, playable = false, minLevel = 35 },
	{ id = "celestial_reach", name = "Celestial Reach", theme = "Schwebende Inseln, uralte Drachen, Dungeons", placeId = 0, playable = false, minLevel = 45 },
} :: { WorldDef }

Worlds.Current = "verdantia" -- dieser Place

Worlds.ById = {} :: { [string]: WorldDef }
for _, w in Worlds.List do
	Worlds.ById[w.id] = w
end

return Worlds
