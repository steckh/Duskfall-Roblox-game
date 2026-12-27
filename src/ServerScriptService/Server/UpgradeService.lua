--!strict
-- UpgradeService
-- Every other level, offers the player a few random boons (weighted by rarity), tracks
-- the pending offer, and applies the chosen one to the run's modifiers, then
-- re-derives the player's stats. The player and their enemies are frozen while
-- choosing. Level-ups that arrive while an offer is open are queued and offered
-- one after another, so no boon is lost. Each offer can be rerolled while the
-- run has rerolls (one more per floor), and every boon gained from any source
-- goes through Grant, which unlocks build-tag set bonuses (see Upgrades.Sets).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Upgrades = require(ReplicatedStorage.Shared.Upgrades)
local Util = require(ReplicatedStorage.Shared.Util)
local Net = require(ReplicatedStorage.Shared.Net)
local RNG = require(ReplicatedStorage.Shared.RNG)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Weapons = require(ReplicatedStorage.Shared.Weapons)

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

-- one boon as the client shows it: rarity, tag and how far that tag's set is
local function describe(runState, up, player: Player?)
	local tags = Upgrades.tagCounts(runState.UpgradeStacks)
	local tag = Upgrades.tagOf(up.Id)
	local have = tags[tag] or 0
	local set = Upgrades.Sets[tag]
	return {
		id = up.Id, name = up.Name, description = up.Description, rarity = up.Rarity,
		tag = tag, tagCount = have, nextSet = Upgrades.nextThreshold(have),
		setName = set and set.Name, setDescription = set and set.Description,
		stacks = runState.UpgradeStacks[up.Id] or 0, maxStacks = up.MaxStacks,
		bond = up.Bond and player and (services.BondService:Offered(player) or "a friend") or nil,
	}
end
UpgradeService.Describe = describe

-- roll `n` distinct boons; in every 4th offer one of them is Rare or better
local function rollChoices(player: Player, runState, exclude: { [string]: boolean }?)
	local rng = RNG.new(runState.Seed + runState.Level * 131 + math.floor(os.clock() * 1000) % 100000)
	local weapon = Weapons[runState.WeaponId]
	local pool = Upgrades.weightedPool(runState.UpgradeStacks, nil, weapon and weapon.Type)
	if exclude then
		for i = #pool, 1, -1 do
			if exclude[pool[i].value.Id] then table.remove(pool, i) end
		end
	end
	local n = GameConfig.UpgradeChoicesPerLevel + (runState.Modifiers.ExtraChoices or 0)
	local picks = {}
	local function take(entries)
		if #entries == 0 then return nil end
		local pick = rng:Weighted(entries)
		for i, e in pool do
			if e.value.Id == pick.Id then table.remove(pool, i) break end
		end
		table.insert(picks, pick)
		return pick
	end
	if runState.Level % (4 * GameConfig.LevelsPerBoon) == 0 then
		local good = {}
		for _, e in pool do
			if Upgrades.rarityRank(e.value.Rarity) >= 3 then table.insert(good, e) end
		end
		take(good)
	end
	while #picks < n and #pool > 0 do take(pool) end
	-- in a party the last one may be a bond
	local bond = services.BondService:Pick(player, runState, exclude, rng)
	if bond then picks[math.max(1, math.min(#picks, n))] = bond end
	-- every boon taken: top the offer up with repeatable fallbacks
	if #picks < n then
		for _, f in Upgrades.fillers() do
			if #picks >= n then break end
			if not (exclude and exclude[f.Id]) or #picks == 0 then table.insert(picks, f) end
		end
	end
	return picks
end

local function sendChoices(player: Player, runState, picks)
	local ids = {}
	local choices = {}
	for _, up in picks do
		ids[up.Id] = true
		table.insert(choices, describe(runState, up, player))
	end
	pending[player] = ids
	Net:Get(Net.Names.ShowUpgradeChoices):FireClient(player, {
		choices = choices, rerolls = runState.Rerolls or 0, level = runState.Level,
	})
end

-- does reaching this level bring a boon?
function UpgradeService.boonLevel(level: number): boolean
	return level % GameConfig.LevelsPerBoon == 0
end

function UpgradeService:Offer(player: Player, runState)
	if pending[player] then
		queued[player] = (queued[player] or 0) + 1
		return
	end
	local picks = rollChoices(player, runState)
	if #picks == 0 then return end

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
	sendChoices(player, runState, picks)
end

-- spend a reroll on the open offer: a fresh set, none of the current ones
function UpgradeService:Reroll(player: Player)
	local open = pending[player]
	local runState = services.RunManager:GetRunState(player)
	if not open or not runState or (runState.Rerolls or 0) <= 0 then return end
	local picks = rollChoices(player, runState, open)
	if #picks == 0 then return end
	runState.Rerolls -= 1
	sendChoices(player, runState, picks)
end

-- Give the run a boon from any source (level-up, shop, treasure, altar): apply
-- it, count the stack, unlock a set bonus when its tag reaches a threshold, and
-- re-derive stats. Returns the set bonus unlocked, if any.
function UpgradeService:Grant(player: Player, runState, upgradeId: string, verb: string?)
	local up = Upgrades[upgradeId]
	if not up or not up.Id then return nil end
	services.PathService:Bare(player, runState, function() up.Apply(runState) end)
	if up.Filler then
		Net:Get(Net.Names.Notify):FireClient(player, { text = (verb or "Took") .. ": <b>" .. up.Name .. "</b>", rarity = "Common", icon = up.Icon })
		services.RunManager:DeriveStats(runState)
		services.RunManager:PushHUD(player)
		return nil
	end
	runState.UpgradeStacks[upgradeId] = (runState.UpgradeStacks[upgradeId] or 0) + 1
	if not runState.Practice then services.DataService:Discover(player, "Boons", upgradeId) end
	if up.Bond then services.BondService:Taken(player, runState, upgradeId) end

	local tag = Upgrades.tagOf(upgradeId)
	local count = tag and Upgrades.tagCounts(runState.UpgradeStacks)[tag] or 0
	local unlocked = nil
	for _, t in Upgrades.SET_THRESHOLDS do
		if tag and count == t then
			local set = Upgrades.Sets[tag]
			if set then
				services.PathService:Bare(player, runState, function() set.Apply(runState) end)
				runState.SetBonuses = runState.SetBonuses or {}
				runState.SetBonuses[tag] = (runState.SetBonuses[tag] or 0) + 1
				unlocked = set
			end
		end
	end

	services.RunManager:DeriveStats(runState)
	Net:Get(Net.Names.Notify):FireClient(player, {
		text = tag and ("%s: <b>%s</b>  (%s %d/%d)"):format(verb or "Gained", up.Name, Upgrades.Sets[tag].Name, count, Upgrades.SET_SIZE)
			or ("%s: <b>%s</b>"):format(verb or "Gained", up.Name),
		rarity = up.Rarity, icon = up.Icon, tag = tag,
	})
	if unlocked then
		local tier = ""
		Net:Get(Net.Names.Notify):FireClient(player, {
			text = ("Set complete: <b>%s%s</b> — %s"):format(unlocked.Name, tier, unlocked.Description), rarity = "Legendary",
			icon = ({ Might = "sword", Guard = "shield", Swift = "wing", Precision = "target", Blood = "drop", Arcane = "star", Fortune = "coin", Volley = "arrows", Thorns = "thorns", Elements = "flask" })[tag],
			tag = tag,
		})
		Net:Get(Net.Names.PlayEffect):FireClient(player, { name = "SetBonus", color = unlocked.Color })
	end
	services.RunManager:CheckEvolution(player)
	return unlocked
end

-- an open offer holds the hero to the ground: let them jump again
local function free(player: Player)
	local h = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if not h then return end
	h.JumpPower = 50
	h.JumpHeight = 7.2
	h.UseJumpPower = false
end

function UpgradeService:HandleSelect(player: Player, upgradeId: string)
	local legal = pending[player]
	if not legal or not legal[upgradeId] then return end
	pending[player] = nil

	local runState = services.RunManager:GetRunState(player)
	if not runState then return end
	-- a stranger or a trial gave them this very boon while the cards were up: deal again
	if (runState.UpgradeStacks[upgradeId] or 0) > 0 then
		UpgradeService:Offer(player, runState)
		if pending[player] then return end
	else
		UpgradeService:Grant(player, runState, upgradeId)
	end

	-- another level-up is waiting: stay frozen and offer it straight away
	if (queued[player] or 0) > 0 then
		queued[player] -= 1
		UpgradeService:Offer(player, runState)
		-- nothing left to offer: fall through and unfreeze
		if pending[player] then return end
	end
	queued[player] = nil

	-- unfreeze: re-enable enemies and restore the player's movement
	services.EnemyService:SetOwnerFrozen(player.UserId, false)
	free(player)
	services.RunManager:DeriveStats(runState)
	services.RunManager:PushHUD(player)
end

-- level-up choices still owed (the open one plus any queued behind it)
function UpgradeService:OwedCount(player: Player): number
	return (pending[player] and 1 or 0) + (queued[player] or 0)
end

function UpgradeService:Clear(player: Player)
	if pending[player] then free(player) end -- (the run ended with a choice still open)
	pending[player] = nil
	queued[player] = nil
	services.EnemyService:SetOwnerFrozen(player.UserId, false)
end

return UpgradeService
