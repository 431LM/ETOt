-- Shop: Monetarisierung (Game Passes, Developer Products) und Schneeball-Skins.
--
-- WICHTIG: IDs werden im Creator Hub erstellt (Monetarisierung > Pässe / Entwicklerprodukte)
-- und hier eingetragen. 0 = noch nicht eingerichtet: das Angebot wird dann im Spiel als
-- "bald verfügbar" angezeigt und kann NICHT gekauft werden. Preise werden nie im Code
-- festgelegt, sondern live von Roblox geladen (MarketplaceService:GetProductInfo).
local Shop = {}

export type PassDef = { key: string, id: number, name: string, icon: string, desc: string }

-- Permanente Vorteile (einmal kaufen, für immer)
Shop.GamePasses = {
	{ key = "DoubleCoins", id = 0, name = "2× Münzen", icon = "💰", desc = "Doppelte Münzen aus Monstern, Truhen und deiner Basis. Für immer." },
	{ key = "DoubleSnow", id = 0, name = "2× Schnee", icon = "❄️", desc = "Jede Schneeflocke zählt doppelt. Schneller zu neuen Planeten." },
	{ key = "VIP", id = 0, name = "VIP", icon = "👑", desc = "+25 % Münzen & Schnee, goldener VIP-Schneeball und VIP-Titel über dem Kopf." },
	{ key = "ExtraStorage", id = 0, name = "Extra Monster Storage", icon = "🏛️", desc = "+4 zusätzliche Sockel in deiner Basis für noch mehr Einkommen." },
	{ key = "AutoCollect", id = 0, name = "Auto Collect", icon = "🧲", desc = "Tresor leert sich automatisch und ein Magnet zieht Schneeflocken an." },
	{ key = "LuckyHatch", id = 0, name = "Lucky Hatch", icon = "🍀", desc = "Doppelte Chance auf Rare, Epic, Legendary, Mythic und Secret aus Eiern." },
} :: { PassDef }

export type ProductDef = {
	key: string,
	id: number,
	name: string,
	icon: string,
	desc: string,
	once: boolean?, -- nur einmal kaufbar (Starterpaket, Skins)
	grant: { [string]: any },
}

-- Einmalig kaufbare Developer Products
Shop.Products = {
	{
		key = "StarterPack",
		id = 0,
		name = "Starterpaket",
		icon = "🎁",
		desc = "Nur einmal pro Spieler.",
		once = true,
		grant = {
			ballSkin = "aurora",
			weapon = "star_cane",
			eggs = { premium = 1 },
			coins = 5000,
			boost = { kind = "coins", minutes = 30 },
			title = "Pionier",
		},
	},
	{ key = "PremiumEgg", id = 0, name = "Premium-Ei", icon = "💎", desc = "Ein Ei mit Chance auf Legendary, Mythic und Secret (aus freigeschalteten Planeten).", grant = { eggs = { premium = 1 } } },
	{ key = "PremiumEgg3", id = 0, name = "3 Premium-Eier", icon = "💎", desc = "Drei Premium-Eier auf einmal.", grant = { eggs = { premium = 3 } } },
	{ key = "BoostCoins", id = 0, name = "2× Münzen · 15 Min", icon = "⏱️", desc = "Doppelte Münzen für 15 Minuten (stapelt die Zeit).", grant = { boost = { kind = "coins", minutes = 15 } } },
	{ key = "BoostSnow", id = 0, name = "2× Schnee · 15 Min", icon = "⏱️", desc = "Doppelter Schnee für 15 Minuten (stapelt die Zeit).", grant = { boost = { kind = "snow", minutes = 15 } } },
	{ key = "BoostLuck", id = 0, name = "Glück · 15 Min", icon = "🍀", desc = "Doppelte Fangchance und bessere Eier für 15 Minuten.", grant = { boost = { kind = "luck", minutes = 15 } } },
	{ key = "SkinGalaxy", id = 0, name = "Galaxie-Schneeball", icon = "🌌", desc = "Exklusiver Schneeball-Skin.", once = true, grant = { ballSkin = "galaxy" } },
	{ key = "SkinLava", id = 0, name = "Lava-Schneeball", icon = "🌋", desc = "Exklusiver Schneeball-Skin.", once = true, grant = { ballSkin = "lava" } },
	{ key = "WeaponSkinGold", id = 0, name = "Gold-Waffenskin", icon = "✨", desc = "Alle Waffen in purem Gold.", once = true, grant = { weaponSkin = "gold" } },
	{ key = "WeaponSkinVoid", id = 0, name = "Leere-Waffenskin", icon = "🕳️", desc = "Alle Waffen in leuchtender Leere.", once = true, grant = { weaponSkin = "void" } },
} :: { ProductDef }

Shop.PassByKey = {} :: { [string]: PassDef }
for _, p in Shop.GamePasses do
	Shop.PassByKey[p.key] = p
end
Shop.ProductByKey = {} :: { [string]: ProductDef }
Shop.ProductById = {} :: { [number]: ProductDef }
for _, p in Shop.Products do
	Shop.ProductByKey[p.key] = p
	if p.id ~= 0 then
		Shop.ProductById[p.id] = p
	end
end

-- Multiplikatoren der Pässe
Shop.VipMult = 1.25

----------------------------------------------------------------------
-- Schneeball-Skins
----------------------------------------------------------------------
export type BallSkin = {
	id: string,
	name: string,
	color: Color3,
	material: Enum.Material,
	sparkle: Color3?, -- leuchtende Partikel
	fire: boolean?,
	source: string, -- "default" | "level" | "planet" | "starter" | "vip" | "product"
	level: number?,
	planet: number?,
}

Shop.BallSkins = {
	{ id = "snow", name = "Schnee", color = Color3.fromRGB(240, 246, 255), material = Enum.Material.Snow, source = "default" },
	{ id = "candy", name = "Zuckerguss", color = Color3.fromRGB(255, 150, 200), material = Enum.Material.SmoothPlastic, source = "level", level = 10 },
	{ id = "ice", name = "Gletscher", color = Color3.fromRGB(150, 220, 255), material = Enum.Material.Ice, source = "planet", planet = 3 },
	{ id = "aurora", name = "Polarlicht", color = Color3.fromRGB(110, 255, 210), material = Enum.Material.Glass, sparkle = Color3.fromRGB(150, 120, 255), source = "starter" },
	{ id = "vip_gold", name = "VIP-Gold", color = Color3.fromRGB(255, 200, 50), material = Enum.Material.Foil, sparkle = Color3.fromRGB(255, 240, 150), source = "vip" },
	{ id = "galaxy", name = "Galaxie", color = Color3.fromRGB(50, 20, 90), material = Enum.Material.Neon, sparkle = Color3.fromRGB(200, 180, 255), source = "product" },
	{ id = "lava", name = "Lava", color = Color3.fromRGB(255, 90, 20), material = Enum.Material.CrackedLava, fire = true, source = "product" },
} :: { BallSkin }
Shop.BallSkinById = {} :: { [string]: BallSkin }
for _, s in Shop.BallSkins do
	Shop.BallSkinById[s.id] = s
end

-- Zeitlich begrenzte Boosts
Shop.Boosts = {
	coins = { name = "2× Münzen", icon = "💰" },
	snow = { name = "2× Schnee", icon = "❄️" },
	luck = { name = "Glück", icon = "🍀" },
}

return Shop
