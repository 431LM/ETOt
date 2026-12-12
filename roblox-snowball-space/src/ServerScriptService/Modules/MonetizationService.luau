-- MonetizationService: Game Passes, Developer Products (mit sicherer Receipt-Verarbeitung), Skins, Boosts.
--
-- Sicherheit:
--  * Jede Kauf-ID (PurchaseId) wird im Spielstand gemerkt -> kein Produkt wird doppelt gutgeschrieben.
--  * PurchaseGranted wird erst zurückgegeben, wenn der Spielstand gespeichert wurde. Schlägt das fehl,
--    fragt Roblox später erneut an (NotProcessedYet) und die gemerkte ID verhindert eine Doppelgutschrift.
--  * Ist der Spielstand nicht sicher geladen, wird nichts vergeben (Roblox versucht es später erneut).
local Players = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shop = require(ReplicatedStorage.Shared.Shop)
local Weapons = require(ReplicatedStorage.Shared.Weapons)
local Config = require(ReplicatedStorage.Shared.Config)

local MonetizationService = {}

local ctx: any
local passes: { [Player]: { [string]: boolean } } = {}

function MonetizationService.HasPass(player: Player, key: string): boolean
	local p = passes[player]
	return p ~= nil and p[key] == true
end

function MonetizationService.Passes(player: Player): { [string]: boolean }
	return passes[player] or {}
end

function MonetizationService.LoadPasses(player: Player)
	passes[player] = {}
	for _, def in Shop.GamePasses do
		if def.id ~= 0 then
			local ok, owns = pcall(function()
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, def.id)
			end)
			passes[player][def.key] = ok and owns == true
		end
	end
end

----------------------------------------------------------------------
-- Skins
----------------------------------------------------------------------
function MonetizationService.OwnsBallSkin(player: Player, skinId: string): boolean
	local data = ctx.Data.Get(player)
	local skin = Shop.BallSkinById[skinId]
	if not data or not skin then
		return false
	end
	if skin.source == "default" then
		return true
	elseif skin.source == "level" then
		return data.level >= (skin.level or 1)
	elseif skin.source == "planet" then
		return data.maxPlanet >= (skin.planet or 1)
	elseif skin.source == "vip" then
		return MonetizationService.HasPass(player, "VIP")
	end
	return data.ballSkins[skinId] == true
end

function MonetizationService.EquipSkin(player: Player, kind: any, skinId: any): (boolean, string)
	local data = ctx.Data.Get(player)
	if not data or type(skinId) ~= "string" then
		return false, "Ungültig"
	end
	if kind == "ball" then
		if not MonetizationService.OwnsBallSkin(player, skinId) then
			return false, "Diesen Skin besitzt du noch nicht."
		end
		data.equippedBall = skinId
		ctx.Snow.RefreshSkin(player)
	elseif kind == "weapon" then
		if not Weapons.SkinById[skinId] or not (skinId == "none" or data.weaponSkins[skinId]) then
			return false, "Diesen Skin besitzt du noch nicht."
		end
		data.equippedWeaponSkin = skinId
		ctx.Combat.GiveWeapon(player)
	else
		return false, "Ungültig"
	end
	ctx.MarkDirty(player)
	return true, "Skin ausgerüstet!"
end

----------------------------------------------------------------------
-- Boosts
----------------------------------------------------------------------
function MonetizationService.AddBoost(player: Player, kind: string, minutes: number)
	local data = ctx.Data.Get(player)
	if not data or not Shop.Boosts[kind] then
		return
	end
	local now = os.time()
	data.boosts[kind] = math.max(now, data.boosts[kind] or 0) + math.floor(minutes * 60)
	ctx.Bases.Refresh(player)
	ctx.MarkDirty(player)
end

function MonetizationService.HasBoost(player: Player, kind: string): boolean
	local data = ctx.Data.Get(player)
	return data ~= nil and (data.boosts[kind] or 0) > os.time()
end

----------------------------------------------------------------------
-- Produkte gutschreiben
----------------------------------------------------------------------
local function grantProduct(player: Player, product: Shop.ProductDef)
	local data = ctx.Data.Get(player)
	if product.once and data.purchases[product.key] then
		-- schon besessen (z. B. doppelt gekauft): fairer Ersatz statt nichts
		ctx.Progress.Grant(player, { eggs = { premium = 1 } }, product.name .. " (bereits besessen – Ersatz)")
		return
	end
	if product.once then
		data.purchases[product.key] = true
	end
	local g = product.grant
	if g.ballSkin then
		data.ballSkins[g.ballSkin] = true
		data.equippedBall = g.ballSkin
		ctx.Snow.RefreshSkin(player)
	end
	if g.weapon then
		data.weapons[g.weapon] = true
		data.equippedWeapon = g.weapon
		ctx.Combat.GiveWeapon(player)
	end
	if g.weaponSkin then
		data.weaponSkins[g.weaponSkin] = true
		data.equippedWeaponSkin = g.weaponSkin
		ctx.Combat.GiveWeapon(player)
	end
	if g.title then
		data.title = g.title
		ctx.UpdateTitle(player)
	end
	ctx.Progress.Grant(player, { coins = g.coins, eggs = g.eggs, boost = g.boost }, "Danke für deinen Kauf: " .. product.name)
	ctx.Remotes.Banner:FireClient(player, "⭐ " .. string.upper(product.name) .. " ⭐", Color3.fromRGB(255, 215, 80))
	ctx.Sound(player, "capture")
end

local function processReceipt(info: any): Enum.ProductPurchaseDecision
	local player = Players:GetPlayerByUserId(info.PlayerId)
	if not player then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local data = ctx.Data.Get(player)
	if not data or not ctx.Data.CanSave(player) then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local key = tostring(info.PurchaseId)
	if data.receipts[key] then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	local product = Shop.ProductById[info.ProductId]
	if not product then
		warn("[Monetization] Unbekannte Produkt-ID", info.ProductId, "– in Shop.luau eintragen!")
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	data.receipts[key] = os.time()
	local ok, err = pcall(grantProduct, player, product)
	if not ok then
		warn("[Monetization] Gutschrift fehlgeschlagen:", err)
		data.receipts[key] = nil
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	ctx.MarkDirty(player)
	if ctx.Data.Save(player) then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	return Enum.ProductPurchaseDecision.NotProcessedYet
end

----------------------------------------------------------------------
-- Starterpaket: einmal nach dem Tutorial vorstellen (kein Countdown, kein Fake-Rabatt)
----------------------------------------------------------------------
function MonetizationService.OfferStarterPack(player: Player)
	local data = ctx.Data.Get(player)
	local product = Shop.ProductByKey.StarterPack
	if not data or product.id == 0 or data.purchases.StarterPack or data.starterPackOffered then
		return
	end
	data.starterPackOffered = true
	ctx.Remotes.Offer:FireClient(player, "StarterPack")
	ctx.MarkDirty(player)
end

function MonetizationService.Cleanup(player: Player)
	passes[player] = nil
end

function MonetizationService.Init(c: any)
	ctx = c
	MarketplaceService.ProcessReceipt = processReceipt

	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, purchased)
		if not purchased then
			return
		end
		for _, def in Shop.GamePasses do
			if def.id ~= 0 and def.id == passId then
				passes[player] = passes[player] or {}
				passes[player][def.key] = true
				ctx.Remotes.Banner:FireClient(player, "⭐ " .. string.upper(def.name) .. " AKTIV ⭐", Color3.fromRGB(255, 215, 80))
				ctx.Notify(player, "Danke! " .. def.name .. " ist jetzt aktiv.", Color3.fromRGB(255, 220, 60))
				if def.key == "VIP" then
					ctx.UpdateTitle(player)
				end
				ctx.Bases.Refresh(player)
				ctx.MarkDirty(player)
			end
		end
	end)
end

-- Multiplikatoren (Pässe dauerhaft, Boosts & Events zeitlich)
function MonetizationService.CoinMult(player: Player, includeTemporary: boolean): number
	local m = 1
	if MonetizationService.HasPass(player, "DoubleCoins") then
		m *= 2
	end
	if MonetizationService.HasPass(player, "VIP") then
		m *= Shop.VipMult
	end
	if includeTemporary then
		if MonetizationService.HasBoost(player, "coins") then
			m *= 2
		end
		local event = ctx.Events.Current()
		if event then
			m *= event.coinMult
		end
	end
	return m
end

function MonetizationService.SnowMult(player: Player): number
	local m = 1
	if MonetizationService.HasPass(player, "DoubleSnow") then
		m *= 2
	end
	if MonetizationService.HasPass(player, "VIP") then
		m *= Shop.VipMult
	end
	if MonetizationService.HasBoost(player, "snow") then
		m *= 2
	end
	return m
end

function MonetizationService.Slots(player: Player): number
	local data = ctx.Data.Get(player)
	local base = Config.BaseSlots(if data then data.upgrades.base or 0 else 0)
	if MonetizationService.HasPass(player, "ExtraStorage") then
		base += Config.ExtraStorageSlots
	end
	return math.min(base, Config.MaxPedestals)
end

return MonetizationService
