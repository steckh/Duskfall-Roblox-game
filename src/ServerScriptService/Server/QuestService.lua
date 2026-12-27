--!strict
-- QuestService
-- Tracks persistent questlines. Subscribes to ServerEvents, updates the player's
-- profile QuestProgress, grants Echoes / class unlocks on completion, advances to
-- the next quest in the line, and syncs quest state to the client UI.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Quests = require(ReplicatedStorage.Shared.Quests)
local Net = require(ReplicatedStorage.Shared.Net)
local ServerEvents = require(script.Parent.ServerEvents)

local QuestService = {}
local services

-- The quest list is sent when progress was made, at most this often: a fight
-- moves the kill and gold quests many times a second. (A finished quest goes
-- out at once, with the profile.)
local SYNC_EVERY = 0.5
local lastSync: { [Player]: number } = {}
local syncDue: { [Player]: boolean } = {}

local function syncSoon(player: Player)
	if syncDue[player] then return end
	local left = SYNC_EVERY - (os.clock() - (lastSync[player] or -math.huge))
	if left <= 0 then
		QuestService:Sync(player)
		return
	end
	syncDue[player] = true
	task.delay(left, function()
		if not syncDue[player] then return end -- sent (or gone) meanwhile
		syncDue[player] = nil
		if player.Parent then QuestService:Sync(player) end
	end)
end

function QuestService:Init(s)
	services = s

	-- a foe counts for everyone in the run, whoever lands the last blow (and
	-- when a trap does); one from outside any run counts for its killer
	ServerEvents.EnemyDied:Connect(function(enemy, killer, info)
		local heroes = enemy and services.RunManager:MembersOf(enemy:GetAttribute("RunOwnerUserId")) or {}
		if #heroes == 0 then heroes = { killer } end
		for _, p in heroes do
			QuestService:_bump(p, "Kill", 1)
			if info and info.isBoss then QuestService:_bump(p, "KillBoss", 1) end
		end
		if not killer then return end
		local profile = services.DataService:Get(killer)
		if profile then
			profile.TotalKills = (profile.TotalKills or 0) + 1
		end
	end)

	ServerEvents.GoldCollected:Connect(function(player, amount)
		QuestService:_bump(player, "CollectGold", amount)
	end)

	ServerEvents.AbilityUsed:Connect(function(player)
		QuestService:_bump(player, "UseAbility", 1)
	end)

	ServerEvents.FloorReached:Connect(function(player, floor)
		QuestService:_setMax(player, "ReachFloor", floor)
	end)

	ServerEvents.RunEnded:Connect(function(player)
		QuestService:_bump(player, "CompleteRuns", 1)
		-- (a Descent Key's skipped bosses weren't beaten, and the Boss Rush is its own thing)
		local run = services.RunManager:GetRunState(player)
		if run and not run.Rush and (run.BossFloorCleared or 0) > (run.KeyBosses or 0) then
			QuestService:_bump(player, "WinRun", 1)
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		lastSync[player] = nil
		syncDue[player] = nil
	end)
end

-- active quests for a player, by type, that aren't completed
local function activeQuestsOfType(profile, qType: string): { string }
	local ids = {}
	for id, state in profile.QuestProgress do
		local q = Quests[id]
		if q and q.Type == qType and state.active and not state.completed then
			table.insert(ids, id)
		end
	end
	return ids
end

function QuestService:_bump(player: Player, qType: string, amount: number)
	local profile = services.DataService:Get(player)
	if not profile then return end
	local moved = false
	for _, id in activeQuestsOfType(profile, qType) do
		local state = profile.QuestProgress[id]
		state.progress += amount
		moved = true
		QuestService:_checkComplete(player, profile, id)
	end
	if moved then syncSoon(player) end
end

function QuestService:_setMax(player: Player, qType: string, value: number)
	local profile = services.DataService:Get(player)
	if not profile then return end
	local moved = false
	for _, id in activeQuestsOfType(profile, qType) do
		local state = profile.QuestProgress[id]
		if value > state.progress then
			state.progress = value
			moved = true
		end
		QuestService:_checkComplete(player, profile, id)
	end
	if moved then syncSoon(player) end
end

function QuestService:_checkComplete(player: Player, profile, id: string)
	local q = Quests[id]
	local state = profile.QuestProgress[id]
	if not q or state.completed then return end
	if state.progress >= q.Target then
		state.completed = true
		state.active = false
		profile.Echoes += q.RewardEchoes
		if services.Analytics then services.Analytics:Echoes(player, q.RewardEchoes, "Gameplay", "Quest") end

		local unlockMsg = ""
		if q.UnlockClass and not profile.UnlockedClasses[q.UnlockClass] then
			profile.UnlockedClasses[q.UnlockClass] = true
			unlockMsg = " Unlocked the " .. q.UnlockClass .. "!"
		end

		-- advance the line
		if q.Next and profile.QuestProgress[q.Next] == nil then
			profile.QuestProgress[q.Next] = { progress = 0, completed = false, active = true }
		end

		Net:Get(Net.Names.Notify):FireClient(player, {
			text = ("Quest complete: %s  (+%d Echoes)%s"):format(q.Name, q.RewardEchoes, unlockMsg),
			rarity = "Legendary",
		})
		services.PlayerManager:SyncProfile(player)
	end
end

-- Build a client-friendly snapshot of quests and send it.
function QuestService:Sync(player: Player)
	local profile = services.DataService:Get(player)
	if not profile then return end
	local list = {}
	for id, state in profile.QuestProgress do
		local q = Quests[id]
		if q then
			table.insert(list, {
				id = id, name = q.Name, line = q.Line,
				description = q.Description, target = q.Target,
				progress = math.min(state.progress, q.Target),
				completed = state.completed, active = state.active,
			})
		end
	end
	if player.Parent then lastSync[player] = os.clock() end
	syncDue[player] = nil
	Net:Get(Net.Names.QuestUpdate):FireClient(player, list)
end

return QuestService
