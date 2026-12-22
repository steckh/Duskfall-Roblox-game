--!strict
-- RetiredHeroes
-- Heroes that were folded into another one. A profile that played them keeps
-- everything: weapons, skill points and prestige go to the heir, Soul Shards
-- spent on them come back, and a saved run goes on as the heir. Runs once per
-- profile, when it loads (DataService); after that there is nothing left to move.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoulTree = require(ReplicatedStorage.Shared.SoulTree)
local Paths = require(ReplicatedStorage.Shared.Paths)

local RetiredHeroes = {}

-- retired hero -> { heir, the 100 skill points it started with }
RetiredHeroes.HEIRS = { Duelist = "Warrior" } :: { [string]: string }
local STARTING_POINTS = 100

local function take(t: any, id: string): any
	if type(t) ~= "table" then return nil end
	local v = t[id]
	t[id] = nil
	return v
end

local function move(profile: any, old: string, heir: string)
	take(profile.UnlockedClasses, old)
	take(profile.HeroLook, old)
	take(profile.EquippedWeapon, old)
	if type(profile.Gear) == "table" then take(profile.Gear.Equip, old) end -- the pieces stay in the shared stash
	if profile.SelectedClass == old then profile.SelectedClass = heir end

	-- weapons
	local arms = take(profile.Inventory, old)
	if type(arms) == "table" then
		profile.Inventory[heir] = profile.Inventory[heir] or {}
		local own = profile.Inventory[heir]
		for _, id in arms do if not table.find(own, id) then table.insert(own, id) end end
	end

	-- skill points earned, spent or not
	local levels, points = take(profile.SkillLevels, old), take(profile.SkillPoints, old)
	local earned = tonumber(points) or 0
	if type(levels) == "table" then
		local sum = 0
		for _, n in levels do sum += tonumber(n) or 0 end
		earned += math.max(0, sum - STARTING_POINTS)
	end
	if earned > 0 and type(profile.SkillPoints) == "table" then
		profile.SkillPoints[heir] = (profile.SkillPoints[heir] or 0) + earned
	end

	-- prestige: whichever of the two went further
	local rank = take(profile.Prestige, old)
	if type(rank) == "table" then
		local own = profile.Prestige[heir]
		if type(own) ~= "table" or (own.Rank or 0) < (rank.Rank or 0) then profile.Prestige[heir] = rank end
	end
	local wins = take(profile.WinsByClass, old)
	if wins then profile.WinsByClass[heir] = (profile.WinsByClass[heir] or 0) + wins end

	-- shards spent on this hero alone
	local soul = profile.Soul
	if type(soul) == "table" then
		local back = 0
		local n = tonumber(take(soul.Ability, old)) or 0
		for i = 1, math.min(n, #SoulTree.ABILITY_RANKS) do back += SoulTree.ABILITY_RANKS[i].Cost end
		local walked = take(soul.Paths, old)
		for _, steps in type(walked) == "table" and walked.Steps or {} do
			for i = 1, math.min(steps, #Paths.COSTS) do back += Paths.COSTS[i] end
		end
		soul.Shards = (soul.Shards or 0) + back
	end

	local run = profile.SavedRun
	if type(run) == "table" and run.ClassId == old then run.ClassId = heir end
end

function RetiredHeroes.migrate(profile: any)
	for old, heir in RetiredHeroes.HEIRS do
		local known = false
		for _, t in { profile.UnlockedClasses, profile.SkillLevels, profile.Inventory, profile.Prestige } do
			if type(t) == "table" and t[old] ~= nil then known = true end
		end
		if known or profile.SelectedClass == old then move(profile, old, heir) end
	end
end

return RetiredHeroes
