--!strict
-- MasteryService
-- Counts the foes felled with each kind of weapon (Shared/Mastery) in
-- profile.Mastery, [family] = kills, and says so when a kind goes up a rank.
-- Looks only: see CosmeticService for what a rank opens.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Mastery = require(ReplicatedStorage.Shared.Mastery)
local Net = require(ReplicatedStorage.Shared.Net)
local Weapons = require(ReplicatedStorage.Shared.Weapons)
local ServerEvents = require(script.Parent.ServerEvents)

local MasteryService = {}
local services

function MasteryService.Book(profile: any): { [string]: number }
	if type(profile.Mastery) ~= "table" then profile.Mastery = {} end
	return profile.Mastery
end

function MasteryService:Add(player: Player, family: string, kills: number)
	local profile = services.DataService:Get(player)
	if not profile or not Mastery.NAME[family] then return end
	local book = MasteryService.Book(profile)
	local was = tonumber(book[family]) or 0
	if was ~= was or was < 0 then was = 0 end
	book[family] = was + kills
	local rank = Mastery.rank(book[family])
	if rank <= Mastery.rank(was) then return end
	Net:Get(Net.Names.Notify):FireClient(player, {
		text = ("<b>%s: %s.</b> A new shine waits in the Wardrobe."):format(Mastery.NAME[family], Mastery.RANKS[rank].Name), rarity = "Epic",
	})
	services.CosmeticService:Apply(player)
	services.PlayerManager:SyncProfile(player)
end

function MasteryService:Init(s)
	services = s
	-- (foes of the practice yard and out of nests don't come this way: RoomGoals.BroodDied)
	ServerEvents.EnemyDied:Connect(function(_enemy, killer: Player?, info)
		local rs = killer and services.RunManager:GetRunState(killer)
		if not rs or not rs.WeaponId then return end
		MasteryService:Add(killer :: Player, Weapons.familyOf(rs.WeaponId), info and info.isBoss and Mastery.BOSS or 1)
	end)
end

return MasteryService
