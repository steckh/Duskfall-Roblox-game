--!strict
-- MetaService
-- Handles spending Echoes on permanent meta-shop upgrades and claiming the daily
-- reward. Both mutate the persistent profile and re-sync it to the client.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MetaShop = require(ReplicatedStorage.Shared.MetaShop)
local Classes = require(ReplicatedStorage.Shared.Classes)
local Monetization = require(ReplicatedStorage.Shared.Monetization)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Net = require(ReplicatedStorage.Shared.Net)

local MetaService = {}
local services

function MetaService:Init(s)
	services = s
end

-- pick which owned weapon a class starts its runs with (the Hub's armory)
function MetaService:EquipWeapon(player: Player, classId: string, weaponId: string)
	if services.RunManager:GetRunState(player) then return end
	local profile = services.DataService:Get(player)
	if not profile or not Classes[classId] then return end
	if not services.RunManager:OwnsWeapon(profile, classId, weaponId) then return end
	profile.EquippedWeapon = profile.EquippedWeapon or {}
	profile.EquippedWeapon[classId] = weaponId
	services.PlayerManager:ApplyHeroLook(player)
	services.PlayerManager:SyncProfile(player)
end

function MetaService:BuyMetaUpgrade(player: Player, upgradeId: string)
	-- can't shop mid-run
	if services.RunManager:GetRunState(player) then
		Net:Get(Net.Names.Notify):FireClient(player, { text = "Finish your run first.", rarity = "Common" })
		return
	end
	local profile = services.DataService:Get(player)
	local up = MetaShop[upgradeId]
	if not profile or not up then return end

	local level = (profile.MetaLevels[upgradeId] or 0)
	if level >= up.MaxLevel then
		Net:Get(Net.Names.Notify):FireClient(player, { text = up.Name .. " is maxed.", rarity = "Common" })
		return
	end

	local cost = MetaShop.costFor(upgradeId, level)
	if profile.Echoes < cost then
		Net:Get(Net.Names.Notify):FireClient(player, { text = "Not enough Echoes.", rarity = "Common" })
		return
	end

	profile.Echoes -= cost
	if services.Analytics then services.Analytics:Echoes(player, -cost, "Upgrade", "Meta_" .. upgradeId) end
	profile.MetaLevels[upgradeId] = level + 1
	Net:Get(Net.Names.Notify):FireClient(player, {
		text = ("%s upgraded to Lv.%d"):format(up.Name, level + 1), rarity = "Uncommon",
	})
	services.PlayerManager:SyncProfile(player) -- (first: the save can take a while)
	services.DataService:Save(player)
end

-- spend Echoes to permanently unlock a hero class (mirrors meta-upgrade purchase)
function MetaService:UnlockClass(player: Player, classId: string)
	if services.RunManager:GetRunState(player) then
		Net:Get(Net.Names.Notify):FireClient(player, { text = "Finish your run first.", rarity = "Common" })
		return
	end
	local profile = services.DataService:Get(player)
	local class = Classes[classId]
	if not profile or not class then return end
	if profile.UnlockedClasses[classId] then return end          -- already owned
	-- Robux-gated heroes can ONLY be bought with Robux (Game Pass), not Echoes
	if Monetization.isGated(classId) then
		Net:Get(Net.Names.Notify):FireClient(player, {
			text = class.Name .. " is unlocked with Robux.", rarity = "Common",
		})
		return
	end
	if (class.UnlockCost or 0) <= 0 then
		profile.UnlockedClasses[classId] = true                   -- free class, just grant it
		services.PlayerManager:SyncProfile(player)
		return
	end
	if profile.Echoes < class.UnlockCost then
		Net:Get(Net.Names.Notify):FireClient(player, { text = "Not enough Echoes.", rarity = "Common" })
		return
	end
	profile.Echoes -= class.UnlockCost
	if services.Analytics then services.Analytics:Echoes(player, -class.UnlockCost, "Shop", "Class_" .. classId) end
	profile.UnlockedClasses[classId] = true
	Net:Get(Net.Names.Notify):FireClient(player, {
		text = ("Unlocked the %s!"):format(class.Name), rarity = "Epic",
	})
	services.PlayerManager:SyncProfile(player) -- (first: the save can take a while)
	services.DataService:Save(player)
end

function MetaService:ClaimDaily(player: Player, auto: boolean?)
	local profile = services.DataService:Get(player)
	if not profile then return end
	local now = os.time()
	if now - (profile.LastDailyClaim or 0) < GameConfig.DailyRewardCooldown then
		if auto then return end
		local remaining = GameConfig.DailyRewardCooldown - (now - profile.LastDailyClaim)
		local hrs = math.ceil(remaining / 3600)
		Net:Get(Net.Names.Notify):FireClient(player, {
			text = ("Daily reward in ~%dh."):format(hrs), rarity = "Common",
		})
		return
	end
	-- the streak: a day in a row extends it, a long gap starts it over
	local streak = profile.DailyStreak or 0
	if (profile.LastDailyClaim or 0) > 0 and now - profile.LastDailyClaim > GameConfig.DailyStreakGrace then
		streak = 0
	end
	local n = #GameConfig.DailyStreakEchoes
	streak += 1
	local day = ((streak - 1) % n) + 1
	profile.DailyStreak = streak
	profile.LastDailyClaim = now
	local echoes = GameConfig.DailyStreakEchoes[day]
	local shards = GameConfig.DailyStreakShards[day] or 0
	profile.Echoes += echoes
	if shards > 0 and services.SoulService then services.SoulService:GrantShards(player, shards) end
	if services.Analytics then services.Analytics:Echoes(player, echoes, "TimedReward", "DailyReward") end
	local nextEchoes = GameConfig.DailyStreakEchoes[(day % n) + 1]
	Net:Get(Net.Names.Notify):FireClient(player, {
		text = ("<b>Day %d streak!</b> +%d Echoes%s. Come back tomorrow for %d."):format(
			streak, echoes, shards > 0 and (" and " .. shards .. (shards == 1 and " Soul Shard" or " Soul Shards")) or "", nextEchoes),
		rarity = day == n and "Legendary" or "Epic",
	})
	services.PlayerManager:SyncProfile(player) -- (first: the save can take a while)
	services.DataService:Save(player)
end

return MetaService
