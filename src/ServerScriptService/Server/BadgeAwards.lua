--!strict
-- BadgeAwards
-- Gives out the Roblox badges in Shared/Badges. (Roblox's own service is called
-- BadgeService, hence the name.)
--
-- Most badges can be read off the profile, so the same check serves the moment
-- they are earned and the heroes who earned them before badges existed:
-- catchUp runs on joining, on every floor cleared and when a run ends. Only the
-- first boss and a win in a party are told by the event itself.
--
-- profile.Badges = { [Key] = true | "owed" }, made on first use. "owed" is
-- earned, but Roblox hasn't confirmed it: its Id is still 0, or the call failed.
-- It is tried again on the next join. `true` is never asked about again.
--
-- Studio never calls Roblox. It prints what would have been given and keeps a
-- list of it (BadgeAwards.Record). Studio also plays on the live saves unless
-- the workspace attribute QAStore is set, so without it nothing is written
-- down: a pretend badge must not stop the real one.

local BadgeService = game:GetService("BadgeService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Badges = require(ReplicatedStorage.Shared.Badges)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local ServerEvents = require(script.Parent.ServerEvents)

local BadgeAwards = {}
local services: any

local IS_STUDIO = RunService:IsStudio()
local WRITES = not IS_STUDIO or workspace:GetAttribute("QAStore") ~= nil

-- after joining, so Roblox's own badge notice isn't lost behind the loading screen
local CATCH_UP_AFTER = 10
-- seconds before each new try, then it waits for the next join
BadgeAwards.RETRY = { 15, 60, 240 }
-- Studio: every badge that would have been given, as "UserId/Key"
BadgeAwards.Record = {} :: { string }

type Session = {
	settled: { [string]: boolean }, -- given, being given, or tried enough for today
	partyRun: number?, -- the shared run whose last boss fell to two heroes or more
}
local sessions: { [Player]: Session } = {}

-- ===== asking Roblox =====

-- true once the player has the badge
local function askRoblox(player: Player, badge: Badges.Badge): boolean
	local asked, has = pcall(function() return BadgeService:UserHasBadgeAsync(player.UserId, badge.Id) end)
	if asked and has == true then return true end
	local ok, given = pcall(function() return BadgeService:AwardBadgeAsync(player.UserId, badge.Id) end)
	if not ok then warn(("[Badges] %s for %s: %s"):format(badge.Key, player.Name, tostring(given))) end
	return ok and given == true
end

local function pretend(player: Player, badge: Badges.Badge): boolean
	print(("[Badges] Studio: %s would get \"%s\" (%d)"):format(player.Name, badge.Name, badge.Id))
	table.insert(BadgeAwards.Record, player.UserId .. "/" .. badge.Key)
	return true
end

-- (a field, so tools/qa/badges.lua can make it fail)
BadgeAwards._send = if IS_STUDIO then pretend else askRoblox

-- ===== the profile's side =====

-- the badges field, cleaned of anything that isn't ours: a table that mixes
-- numbers with words can't be stored and would cost the hero their whole save
local function bookOf(profile: any): { [string]: any }
	local old = profile.Badges
	local clean: { [string]: any } = {}
	local broken = type(old) ~= "table"
	if not broken then
		for k, v in old do
			if type(k) == "string" and (v == true or v == "owed") then clean[k] = v else broken = true end
		end
		if not broken then return old end
	end
	if WRITES then profile.Badges = clean end
	return clean
end

local function mark(profile: any, key: string, how: any)
	if WRITES then bookOf(profile)[key] = how end
end

-- keep trying, away from whatever the hero is doing
local function give(player: Player, s: Session, badge: Badges.Badge)
	task.spawn(function()
		for try = 0, #BadgeAwards.RETRY do
			if try > 0 then task.wait(BadgeAwards.RETRY[try]) end
			if sessions[player] ~= s then return end -- left: still owed
			local ok, done = pcall(BadgeAwards._send, player, badge)
			if ok and done == true then
				local profile = services.DataService:Get(player)
				if profile then mark(profile, badge.Key, true) end
				return
			end
		end
		warn(("[Badges] %s not given to %s this time; it is tried again when they next join"):format(badge.Key, player.Name))
	end)
end

local function earn(player: Player, key: string)
	local s, badge = sessions[player], Badges.ByKey[key]
	local profile = services.DataService:Get(player)
	if not s or not badge or not profile or s.settled[key] then return end
	s.settled[key] = true
	if type(profile.Badges) == "table" and profile.Badges[key] == true then return end
	mark(profile, key, "owed")
	if badge.Id == 0 then
		if IS_STUDIO then print(("[Badges] Studio: %s earned \"%s\", which has no Id yet"):format(player.Name, badge.Name)) end
		return
	end
	give(player, s, badge)
end

-- ===== who has earned what =====

-- what this profile has already done, whenever that was
function BadgeAwards.earnedBy(profile: any): { string }
	local out = {}
	-- TotalRuns goes up when a run ends, however it ends
	if (profile.TotalRuns or 0) >= 1 then table.insert(out, "FirstRun") end
	-- BestFloor is only the deepest floor REACHED; clearedOf takes one off it,
	-- for saves from before Cleared was kept
	local cleared = services.SanctuaryService.clearedOf(profile)
	for _, b in Badges.List do
		if b.Floor and cleared >= b.Floor then table.insert(out, b.Key) end
	end
	-- the Soul Tree notes each kind of boss at its first defeat. Saves older
	-- than the Tree have only their floors: past floor 5 means past its boss
	local soul = profile.Soul
	local bosses = type(soul) == "table" and soul.Bosses
	if (type(bosses) == "table" and next(bosses) ~= nil) or cleared >= GameConfig.FloorsPerBoss then
		table.insert(out, "FirstBoss")
	end
	-- Wins goes up at the last door, with the Nightmare dead
	if (profile.Wins or 0) >= 1 then table.insert(out, "Nightmare") end
	if type(profile.Prestige) == "table" then
		for _, p in profile.Prestige do
			if type(p) == "table" and (tonumber(p.Rank) or 0) >= 1 then table.insert(out, "Prestige") break end
		end
	end
	-- (nothing in a save says a win was shared, so PartyWin starts now)
	return out
end

local function catchUp(player: Player)
	local profile = services.DataService:Get(player)
	if not profile or not sessions[player] then return end
	for _, key in BadgeAwards.earnedBy(profile) do earn(player, key) end
	-- and what an earlier session couldn't give
	local owed = {}
	for key, how in bookOf(profile) do
		if how == "owed" then table.insert(owed, key) end
	end
	for _, key in owed do earn(player, key) end
end
BadgeAwards._catchUp = catchUp -- for tools/qa/badges.lua

-- start this player's session over, as if they had just joined (the same test)
function BadgeAwards._rejoin(player: Player)
	sessions[player] = { settled = {}, partyRun = nil }
	catchUp(player)
end

local function join(player: Player)
	if sessions[player] then return end
	sessions[player] = { settled = {}, partyRun = nil }
	while player.Parent == Players and not services.DataService:Get(player) do task.wait(0.5) end
	task.wait(CATCH_UP_AFTER)
	catchUp(player)
end

function BadgeAwards:Init(s)
	services = s

	ServerEvents.EnemyDied:Connect(function(enemy, _killer, info)
		if not info or not info.isBoss then return end
		-- everyone in the run beat it, whoever struck last
		local run = enemy:GetAttribute("RunOwnerUserId")
		local heroes = services.RunManager:MembersOf(run)
		for _, p in heroes do
			-- counted here and not at the dawn: friends leave through the last
			-- door one by one, and the last of them won together too
			local session = sessions[p]
			if session then session.partyRun = if #heroes >= 2 then run else nil end
			earn(p, "FirstBoss")
		end
	end)

	ServerEvents.FloorCleared:Connect(function(player) catchUp(player) end)
	ServerEvents.RunEnded:Connect(function(player) catchUp(player) end)

	ServerEvents.RunWon:Connect(function(player)
		catchUp(player)
		local session = sessions[player]
		if session and session.partyRun ~= nil and session.partyRun == services.RunManager:RunId(player) then
			earn(player, "PartyWin")
		end
	end)

	Players.PlayerAdded:Connect(join)
	for _, p in Players:GetPlayers() do task.spawn(join, p) end
	Players.PlayerRemoving:Connect(function(p) sessions[p] = nil end)
end

return BadgeAwards
