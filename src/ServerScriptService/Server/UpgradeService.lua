--!strict
-- UpgradeService
-- On level-up, offers the player a few random boons (weighted by rarity), tracks
-- the pending offer, and applies the chosen one to the run's modifiers, then
-- re-derives the player's stats. The player and their enemies are frozen while
-- choosing. Level-ups that arrive while an offer is open are queued and offered
-- one after another, so no boon is lost.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Upgrades = require(ReplicatedStorage.Shared.Upgrades)
local Util = require(ReplicatedStorage.Shared.Util)
local Net = require(ReplicatedStorage.Shared.Net)
local RNG = require(ReplicatedStorage.Shared.RNG)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local UpgradeService = {}
local services

-- pending[player] = { [upgradeId]=true, ... } the legal choices right now
local pending: { [Player]: { [string]: boolean } } = {}
-- queued[player] = level-ups still owed an offer while one is already open
local queued: { [Player]: number } = {}

function UpgradeService:Init(s)
	services = s
end

-- true while the player has an open boon choice (they and their enemies are frozen)
function UpgradeService:IsChoosing(player: Player): boolean
	return pending[player] ~= nil
end

function UpgradeService:Offer(player: Player, runState)
	if pending[player] then
		queued[player] = (queued[player] or 0) + 1
		return
	end
	local rng = RNG.new(runState.Seed + runState.Level * 131 + os.clock() * 1000 % 1000)
	local poolEntries = Upgrades.weightedPool(runState.UpgradeStacks)

	local choices = {}
	local chosenIds = {}
	local n = math.min(GameConfig.UpgradeChoicesPerLevel, #poolEntries)
	for _ = 1, n do
		if #poolEntries == 0 then break end
		local pick = rng:Weighted(poolEntries)
		-- remove picked from pool to avoid duplicate offers
		for i, e in poolEntries do
			if e.value.Id == pick.Id then
				table.remove(poolEntries, i)
				break
			end
		end
		chosenIds[pick.Id] = true
		table.insert(choices, {
			id = pick.Id, name = pick.Name,
			description = pick.Description, rarity = pick.Rarity,
		})
	end

	pending[player] = chosenIds
	-- freeze the game while choosing: idle this owner's enemies and lock the player
	services.EnemyService:SetOwnerFrozen(player.UserId, true)
	local character = player.Character
	if character then
		local h = character:FindFirstChildOfClass("Humanoid")
		if h then
			h.WalkSpeed = 0
			h.JumpPower = 0
			h.JumpHeight = 0
		end
	end
	Net:Get(Net.Names.ShowUpgradeChoices):FireClient(player, choices)
end

function UpgradeService:HandleSelect(player: Player, upgradeId: string)
	local legal = pending[player]
	if not legal or not legal[upgradeId] then return end
	pending[player] = nil

	local up = Upgrades[upgradeId]
	if not up then return end

	local runState = services.RunManager:GetRunState(player)
	if not runState then return end

	up.Apply(runState)
	runState.UpgradeStacks[upgradeId] = (runState.UpgradeStacks[upgradeId] or 0) + 1

	-- another level-up is waiting: stay frozen and offer it straight away
	if (queued[player] or 0) > 0 then
		queued[player] -= 1
		services.RunManager:DeriveStats(runState)
		Net:Get(Net.Names.Notify):FireClient(player, { text = "Gained: " .. up.Name, rarity = up.Rarity })
		UpgradeService:Offer(player, runState)
		return
	end
	queued[player] = nil

	-- unfreeze: re-enable enemies and restore the player's movement
	services.EnemyService:SetOwnerFrozen(player.UserId, false)
	local character = player.Character
	if character then
		local h = character:FindFirstChildOfClass("Humanoid")
		if h then
			h.JumpPower = 50
			h.JumpHeight = 7.2
			h.UseJumpPower = false
		end
	end

	services.RunManager:DeriveStats(runState)

	-- (health top-off on upgrade removed; recover via health orbs instead)

	Net:Get(Net.Names.Notify):FireClient(player, { text = "Gained: " .. up.Name, rarity = up.Rarity })
	services.RunManager:PushHUD(player)
end

function UpgradeService:Clear(player: Player)
	pending[player] = nil
	queued[player] = nil
	services.EnemyService:SetOwnerFrozen(player.UserId, false)
end

return UpgradeService
