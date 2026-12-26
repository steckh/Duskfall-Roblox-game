--!strict
-- CosmeticService
-- Owns and equips cosmetics (Shared/Cosmetics): slash colours, auras, trails
-- and weapon shines. Looks only. Echo purchases are saved in profile.Cosmetics.Owned;
-- depth unlocks follow BestFloor; Robux items are Game Passes, checked with
-- MonetizationService (so ownership always comes from Roblox, never the
-- profile). The equipped looks are set as character attributes, which every
-- client draws (EquipmentController).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MarketplaceService = game:GetService("MarketplaceService")

local Cosmetics = require(ReplicatedStorage.Shared.Cosmetics)
local Mastery = require(ReplicatedStorage.Shared.Mastery)
local Monetization = require(ReplicatedStorage.Shared.Monetization)
local Net = require(ReplicatedStorage.Shared.Net)

local CosmeticService = {}
local services

local ATTR = { Slash = "CosmeticSlash", Aura = "CosmeticAura", Trail = "CosmeticTrail", Shine = "CosmeticShine" }

local function dataOf(profile)
	local c = profile.Cosmetics
	if type(c) ~= "table" then
		c = { Owned = {}, Equip = {} }
		profile.Cosmetics = c
	end
	c.Owned = c.Owned or {}
	c.Equip = c.Equip or {}
	return c
end

local function passFor(it): number
	if it.Supporter then return Monetization.SupporterPass or 0 end
	return Monetization.CosmeticPass[it.Id] or 0
end

function CosmeticService:Owns(player: Player, profile, id: string): boolean
	local it = Cosmetics.ITEMS[id]
	if not it then return false end
	if it.Free then return true end
	if it.Echoes then return dataOf(profile).Owned[id] == true end
	if it.Floor then return (profile.BestFloor or 0) >= it.Floor end
	if it.Rank then return Mastery.best(profile.Mastery) >= it.Rank end
	if it.Pass or it.Supporter then
		local passId = passFor(it)
		return passId ~= 0 and services.MonetizationService:Owns(player, passId)
	end
	return false
end

-- the equipped id for a kind, falling back to the default if no longer owned
function CosmeticService:Equipped(player: Player, profile, kind: string): string
	local id = dataOf(profile).Equip[kind]
	if id and Cosmetics.ITEMS[id] and Cosmetics.ITEMS[id].Kind == kind and self:Owns(player, profile, id) then
		return id
	end
	return Cosmetics.DEFAULT[kind]
end

-- write the equipped looks onto the character
function CosmeticService:Apply(player: Player)
	local profile = services.DataService:Get(player)
	local char = player.Character
	if not profile or not char then return end
	for _, kind in Cosmetics.KINDS do
		char:SetAttribute(ATTR[kind], self:Equipped(player, profile, kind))
	end
	-- (a shine shows only on the kinds of weapon that have its rank)
	char:SetAttribute("WeaponMastery", Mastery.pack(profile.Mastery))
end

local function sync(player: Player)
	services.PlayerManager:SyncProfile(player)
end

function CosmeticService:Equip(player: Player, id: string)
	local profile = services.DataService:Get(player)
	local it = Cosmetics.ITEMS[id]
	if not profile or not it or not self:Owns(player, profile, id) then return end
	dataOf(profile).Equip[it.Kind] = id
	self:Apply(player)
	sync(player)
end

function CosmeticService:BuyWithEchoes(player: Player, id: string)
	local profile = services.DataService:Get(player)
	local it = Cosmetics.ITEMS[id]
	if not profile or not it or not it.Echoes then return end
	local c = dataOf(profile)
	if c.Owned[id] then return end
	if profile.Echoes < it.Echoes then
		Net:Get(Net.Names.Notify):FireClient(player, { text = ("Need %d Echoes."):format(it.Echoes), rarity = "Common" })
		return
	end
	profile.Echoes -= it.Echoes
	if services.Analytics then services.Analytics:Echoes(player, -it.Echoes, "Shop", id) end
	c.Owned[id] = true
	c.Equip[it.Kind] = id
	Net:Get(Net.Names.Notify):FireClient(player, { text = "Unlocked: " .. it.Name, rarity = "Epic" })
	self:Apply(player)
	sync(player)
end

-- what the Wardrobe needs: what's owned, what's worn, which passes are live
function CosmeticService:Payload(player: Player, profile)
	local owned, equip, passes = {}, {}, {}
	for id, it in Cosmetics.ITEMS do
		if self:Owns(player, profile, id) then owned[id] = true end
		if it.Pass or it.Supporter then passes[id] = passFor(it) end
	end
	for _, kind in Cosmetics.KINDS do equip[kind] = self:Equipped(player, profile, kind) end
	return { owned = owned, equip = equip, passes = passes }
end

function CosmeticService:Init(s)
	services = s
	Net:Get(Net.Names.CosmeticAction).OnServerEvent:Connect(function(player, action, id)
		if typeof(id) ~= "string" then return end
		if action == "equip" then
			CosmeticService:Equip(player, id)
		elseif action == "buy" then
			CosmeticService:BuyWithEchoes(player, id)
		end
	end)
	-- a pass bought in-game: equip its look straight away
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, wasPurchased)
		if not wasPurchased then return end
		local profile = services.DataService:Get(player)
		if not profile then return end
		for id, it in Cosmetics.ITEMS do
			if (it.Pass or it.Supporter) and passFor(it) == passId then
				dataOf(profile).Equip[it.Kind] = id
			end
		end
		task.defer(function()
			CosmeticService:Apply(player)
			sync(player)
		end)
	end)
end

return CosmeticService
