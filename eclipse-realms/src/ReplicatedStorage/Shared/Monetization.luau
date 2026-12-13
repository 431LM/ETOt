--!strict
-- Monetarisierung: NUR Kosmetik (keine Kampfvorteile). Alle IDs sind 0 = Platzhalter.
-- Erst wenn im Creator Hub echte Produkte/Pässe angelegt und hier eingetragen sind, wird verkauft.
local Monetization = {}

export type Cosmetic = { key: string, kind: string, id: number, name: string, desc: string, priceHint: number }

Monetization.GamePasses = {
	{ key = "WandererCloak", kind = "pass", id = 0, name = "Wanderermantel", desc = "Kosmetischer Umhang mit Glutsaum.", priceHint = 149 },
	{ key = "SeasonCosmetics", kind = "pass", id = 0, name = "Saison-Kosmetikpass", desc = "Saisonale Skins und Emotes (rein kosmetisch).", priceHint = 399 },
} :: { Cosmetic }

Monetization.Products = {
	{ key = "WolfSkinMoon", kind = "product", id = 0, name = "Mondfell (Wolf-Skin)", desc = "Silbriges Fell für deine gezähmten Wölfe.", priceHint = 79 },
	{ key = "BannerEclipse", kind = "product", id = 0, name = "Finsternis-Banner", desc = "Dekoration für deine Festung.", priceHint = 49 },
} :: { Cosmetic }

function Monetization.Configured(): boolean
	for _, list in { Monetization.GamePasses, Monetization.Products } do
		for _, c in list do
			if c.id ~= 0 then
				return true
			end
		end
	end
	return false
end

return Monetization
