--!strict
-- MonetizationService: nur kosmetische Käufe. Solange alle IDs 0 sind, wird nichts verkauft und nichts
-- vorgetäuscht – der Client zeigt dann keinen Shop. Eingetragene Produkte werden über ProcessReceipt
-- abgewickelt (nur echte Roblox-Belege, jede PurchaseId wird einmal gutgeschrieben).
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Monetization = require(ReplicatedStorage.Shared.Monetization)

local MonetizationService = {}

local ctx: any
local granted: { [string]: boolean } = {}

local function productByRobloxId(id: number): Monetization.Cosmetic?
	if id == 0 then
		return nil
	end
	for _, p in Monetization.Products do
		if p.id == id then
			return p
		end
	end
	return nil
end

function MonetizationService.Enabled(): boolean
	return Monetization.Configured()
end

function MonetizationService.OwnsPass(player: Player, key: string): boolean
	for _, p in Monetization.GamePasses do
		if p.key == key and p.id ~= 0 then
			local ok, owns = pcall(MarketplaceService.UserOwnsGamePassAsync, MarketplaceService, player.UserId, p.id)
			return ok and owns == true
		end
	end
	return false
end

local function processReceipt(info: any): Enum.ProductPurchaseDecision
	local product = productByRobloxId(info.ProductId)
	local player = Players:GetPlayerByUserId(info.PlayerId)
	if not product or not player then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local data = ctx.Data.Get(player)
	if not data then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	if granted[info.PurchaseId] then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	data.stats["cos_" .. product.key] = 1
	granted[info.PurchaseId] = true
	ctx.Guard.Log(player, "purchase", product.key)
	if not ctx.Data.Save(player, false) then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	ctx.Notify(player, "Danke! " .. product.name .. " ist freigeschaltet.", Color3.fromRGB(255, 220, 140))
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

function MonetizationService.Init(c: any)
	ctx = c
	if Monetization.Configured() then
		MarketplaceService.ProcessReceipt = processReceipt
	end
end

return MonetizationService
