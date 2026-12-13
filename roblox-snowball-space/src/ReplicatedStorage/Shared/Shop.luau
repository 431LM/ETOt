-- Shop: Monetarisierung (Game Passes, Developer Products). Der Boost-Schlüssel "snow" und der Pass
-- "DoubleSnow" heißen aus Kompatibilitätsgründen weiter so, wirken aber auf Erz.
--
-- WICHTIG: IDs werden im Creator Hub erstellt (Monetarisierung > Pässe / Entwicklerprodukte)
-- und hier eingetragen. 0 = noch nicht eingerichtet: das Angebot wird dann im Spiel als
-- "bald verfügbar" angezeigt und kann NICHT gekauft werden. Preise werden nie im Code
-- festgelegt, sondern live von Roblox geladen (MarketplaceService:GetProductInfo).
local Shop = {}

-- price = empfohlener Preis in Robux (nur zur Orientierung beim Anlegen im Creator Hub;
-- im Spiel wird immer der echte Preis von Roblox angezeigt)
export type PassDef = { key: string, id: number, name: string, icon: string, desc: string, price: number }

-- Permanente Vorteile (einmal kaufen, für immer)
Shop.GamePasses = {
	{ key = "FastDig", id = 0, price = 249, name = "Turbo-Spitzhacke", icon = "⛏️", desc = "+50 % Grabtempo mit jeder Spitzhacke. Für immer." },
	{ key = "BigBag", id = 0, price = 199, name = "Riesenbeutel", icon = "🎒", desc = "Doppelt so viel Erz im Beutel – seltener hochfahren." },
	{ key = "DoubleSnow", id = 0, price = 299, name = "2× Erz", icon = "💎", desc = "Jeder Erzbrocken gibt doppelt so viel. Schneller zu neuen Waffen und Spitzhacken." },
	{ key = "DoubleCoins", id = 0, price = 199, name = "2× Münzen", icon = "💰", desc = "Doppelte Münzen aus Fotos, Siegen, Truhen und deiner Scheune. Für immer." },
	{ key = "ExtraFilm", id = 0, price = 149, name = "Profi-Filmrolle", icon = "📸", desc = "Trage 1 Foto mehr – zwei Monster auf einer Fluchttour einfangen." },
	{ key = "VIP", id = 0, price = 399, name = "VIP", icon = "👑", desc = "+25 % Münzen & Erz, goldener VIP-Titel und ein Rettungs-Freischuss pro Tag." },
	{ key = "ExtraStorage", id = 0, price = 149, name = "Extra Monster Storage", icon = "🏛️", desc = "+4 zusätzliche Podeste in deiner Scheune für noch mehr Einkommen." },
	{ key = "AutoCollect", id = 0, price = 99, name = "Auto Collect", icon = "🧲", desc = "Die Kasse leert sich automatisch und du gräbst aus größerer Entfernung." },
	{ key = "LuckyHatch", id = 0, price = 249, name = "Lucky Hatch", icon = "🍀", desc = "Doppelte Chance auf Rare, Epic, Legendary, Mythic und Secret aus Eiern." },
} :: { PassDef }

export type ProductDef = {
	key: string,
	id: number,
	name: string,
	icon: string,
	desc: string,
	price: number, -- empfohlener Robux-Preis (nur Orientierung)
	once: boolean?, -- nur einmal kaufbar (Starterpaket)
	hidden: boolean?, -- nicht im Shop-Fenster (z. B. Rettung erscheint nur beim Umhauen)
	grant: { [string]: any },
}

-- Einmalig kaufbare Developer Products
Shop.Products = {
	{
		key = "StarterPack",
		id = 0,
		price = 99,
		name = "Starterpaket",
		icon = "🎁",
		desc = "Nur einmal pro Spieler: Kupfer-Spitzhacke, Kupfer-Speer, Polarlicht-Kamera, Premium-Ei, 5.000 Münzen und 30 Min 2× Münzen.",
		once = true,
		grant = {
			pick = "copper_pick",
			weapon = "copper_spear",
			camera = "aurora",
			eggs = { premium = 1 },
			coins = 5000,
			boost = { kind = "coins", minutes = 30 },
			title = "Pionier",
		},
	},
	{ key = "Revive", id = 0, price = 25, hidden = true, name = "Rettung", icon = "💗", desc = "Sofort an Ort und Stelle aufstehen – mit vollem Leben und deinem ganzen Erzbeutel.", grant = { revive = true } },
	{ key = "ShardPack", id = 0, price = 79, name = "5 Rissscherben", icon = "🔮", desc = "Fünf Rissscherben für das Tor – sofort.", grant = { ores = { shard = 5 } } },
	{ key = "OreCrate", id = 0, price = 49, name = "Erzkiste", icon = "📦", desc = "Eine Kiste voller Erz aus deiner tiefsten Schicht (direkt ins Lager).", grant = { oreCrate = true } },
	{ key = "CoinSack", id = 0, price = 49, name = "Münzsack", icon = "💰", desc = "Ein großer Sack Münzen – wächst mit deinem Fortschritt.", grant = { coinSack = 2500 } },
	{ key = "PremiumEgg", id = 0, price = 99, name = "Premium-Ei", icon = "💎", desc = "Ein Ei mit Chance auf Legendary, Mythic und Secret (aus freigeschalteten Dimensionen).", grant = { eggs = { premium = 1 } } },
	{ key = "PremiumEgg3", id = 0, price = 249, name = "3 Premium-Eier", icon = "💎", desc = "Drei Premium-Eier auf einmal.", grant = { eggs = { premium = 3 } } },
	{ key = "BoostSnow", id = 0, price = 39, name = "2× Erz · 15 Min", icon = "⏱️", desc = "Doppeltes Erz für 15 Minuten (stapelt die Zeit).", grant = { boost = { kind = "snow", minutes = 15 } } },
	{ key = "BoostCoins", id = 0, price = 39, name = "2× Münzen · 15 Min", icon = "⏱️", desc = "Doppelte Münzen für 15 Minuten (stapelt die Zeit).", grant = { boost = { kind = "coins", minutes = 15 } } },
	{ key = "SilverBox3", id = 0, price = 29, name = "3 Silber-Glücksboxen", icon = "🎁", desc = "Drei Silber-Glücksboxen: Münzen, Erz, Eier, Glück-Boosts – mit Chance auf eine Gold-Box.", grant = { boxes = { silver = 3 } } },
	{ key = "GoldBox", id = 0, price = 49, name = "Gold-Glücksbox", icon = "🎁", desc = "Eine Gold-Glücksbox: große Münzbeute, seltenes Erz, Premium-Ei-Chance, Chance auf Mythisch.", grant = { boxes = { gold = 1 } } },
	{ key = "GoldBox5", id = 0, price = 199, name = "5 Gold-Glücksboxen", icon = "🎁", desc = "Fünf Gold-Glücksboxen auf einmal (eine geschenkt).", grant = { boxes = { gold = 5 } } },
	{ key = "MythicBox", id = 0, price = 149, name = "Mythische Glücksbox", icon = "🔮", desc = "Die beste Box: Chance auf den JACKPOT, Premium-Eier, viel Frostkristall und lange Glück-Boosts.", grant = { boxes = { mythic = 1 } } },
	{ key = "BoostLuck", id = 0, price = 49, name = "Glück · 15 Min", icon = "🍀", desc = "Mehr Secret-Monster, mehr Elite-Beute und bessere Eier für 15 Minuten.", grant = { boost = { kind = "luck", minutes = 15 } } },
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

-- Zeitlich begrenzte Boosts
Shop.Boosts = {
	coins = { name = "2× Münzen", icon = "💰" },
	snow = { name = "2× Erz", icon = "⛏️" },
	luck = { name = "Glück", icon = "🍀" },
}

return Shop
