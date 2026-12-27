--!strict
-- BountyService
-- Counts the bounties of the day and the week (Shared/Bounties) and pays them.
-- Like quests, a bounty pays by itself the moment it is finished: nothing can be
-- claimed twice, nothing is left behind when the day changes, and the client has
-- nothing to ask for (it only ever receives BountyUpdate).
--
-- Kept in the profile, made on first use:
--   Bounty = { Day, Week, Daily = { Entry, Entry, Entry }, Weekly = { Entry } }
-- Progress and Echoes live in the same profile and are saved together by
-- DataService, so a goal can't be paid without being marked, or the other way
-- round. Every use looks at the clock first: a new day deals new goals, also in
-- the middle of a run, and the numbers stay as they were dealt.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Bounties = require(ReplicatedStorage.Shared.Bounties)
local Net = require(ReplicatedStorage.Shared.Net)
local ServerEvents = require(script.Parent.ServerEvents)

local BountyService = {}
local services: any

-- the optional ServerEvents this version has; goals that need another aren't dealt
local has: { [string]: boolean } = {}

-- the clock, which tests can set (from server code only: nothing sent by a
-- client reaches this)
local pretend: number? = nil
local function now(): number
	return pretend or os.time()
end
function BountyService:PretendTime(t: number?)
	pretend = t
end

-- ===== the book: what the profile holds =====

-- books made or checked by this server, so a saved one is read with care once
local known: { [any]: boolean } = setmetatable({}, { __mode = "k" }) :: any

local function pay(player: Player, profile: any, entry: any, echoes: number, weekly: boolean)
	if entry.Done then return end
	entry.Done = true
	profile.Echoes = (profile.Echoes or 0) + echoes
	if services.Analytics then services.Analytics:Echoes(player, echoes, "Gameplay", weekly and "BountyWeekly" or "BountyDaily") end
	local goal = Bounties.ById[entry.Id]
	Net:Get(Net.Names.Notify):FireClient(player, {
		text = ("<b>%s done.</b> %s.  +%d Echoes"):format(weekly and "Weekly bounty" or "Bounty", goal.Say(entry), echoes),
		rarity = weekly and "Legendary" or "Epic", icon = goal.Icon,
	})
end

local function echoesOf(i: number, weekly: boolean): number
	return weekly and Bounties.WEEKLY_ECHOES or Bounties.DAILY_ECHOES[i]
end

-- `dealt` with the saved goals put back in, where those can still be read
local function restore(saved: any, dealt: { any }): { any }
	local list: { any } = {}
	for i, fresh in dealt do
		local old = type(saved) == "table" and saved[i] or nil
		local entry = Bounties.read(old)
		if not entry then
			entry = fresh
			-- it was paid before it became unreadable: don't pay for that place again
			if type(old) == "table" and old.Done == true then fresh.Done = true end
		end
		list[i] = entry
	end
	return list
end

-- A new day or week. Two servers' clocks can be a moment apart: a hero who got
-- today's goals from one and lands on the other just before midnight keeps them,
-- instead of getting yesterday's to do again. (Any further ahead is damage.)
local function over(saved: number, today: number): boolean
	return today > saved or saved > today + 1
end

local function whole(v: any): number
	return type(v) == "number" and v == v and v >= 0 and v < 1e7 and math.floor(v) or 0
end

-- the profile and its book, with today's goals in it; nil while it loads
local function bookOf(player: Player): (any, any)
	local profile = services.DataService:Get(player)
	if not profile then return nil, nil end
	local t = now()
	local best = whole(profile.BestFloor)
	local book: any = profile.Bounty
	if type(book) ~= "table" or not known[book] then
		local saved = type(book) == "table" and book or {}
		local day, week = whole(saved.Day), whole(saved.Week)
		book = {
			Day = day, Week = week,
			Daily = restore(saved.Daily, Bounties.forDay(day, best, has)),
			Weekly = restore(saved.Weekly, Bounties.forWeek(week, best, has)),
		}
		known[book] = true
		profile.Bounty = book
		-- finished but not paid can't happen here; if a save says so, it is paid
		-- now, whatever day it is from
		local owed = false
		for _, weekly in { false, true } do
			for i, e in (weekly and book.Weekly or book.Daily) :: { any } do
				if not e.Done and e.Have >= e.Target then
					pay(player, profile, e, echoesOf(i, weekly), weekly)
					owed = true
				end
			end
		end
		if owed then
			-- (later: this may be running inside SyncProfile)
			task.defer(function()
				if player.Parent then services.PlayerManager:SyncProfile(player) end
			end)
		end
	end
	local day, week = Bounties.day(t), Bounties.week(t)
	if over(book.Day, day) then
		book.Day = day
		book.Daily = Bounties.forDay(day, best, has)
	end
	if over(book.Week, week) then
		book.Week = week
		book.Weekly = Bounties.forWeek(week, best, has)
	end
	return profile, book
end

-- ===== telling the client =====

-- progress is sent at most this often: a fight moves it many times a second
local SYNC_EVERY = 1
local lastSync: { [Player]: number } = {}
local syncDue: { [Player]: boolean } = {}

local function rows(list: { any }, weekly: boolean): { any }
	local out = {}
	for i, e in list do
		local goal = Bounties.ById[e.Id]
		table.insert(out, {
			id = e.Id, text = goal.Say(e), note = goal.Note, icon = goal.Icon,
			have = math.floor(e.Have), target = e.Target, done = e.Done, echoes = echoesOf(i, weekly),
		})
	end
	return out
end

function BountyService:Sync(player: Player)
	local _, book = bookOf(player)
	if not book then return end
	if player.Parent then lastSync[player] = os.clock() end
	syncDue[player] = nil
	local t = now()
	Net:Get(Net.Names.BountyUpdate):FireClient(player, {
		day = book.Day, daily = rows(book.Daily, false), dayLeft = math.max(0, Bounties.dayEnds(book.Day) - t),
		weekly = rows(book.Weekly, true), weekLeft = math.max(0, Bounties.weekEnds(book.Week) - t),
	})
end

local function syncSoon(player: Player)
	if syncDue[player] or not player.Parent then return end
	local left = SYNC_EVERY - (os.clock() - (lastSync[player] or -math.huge))
	if left <= 0 then
		BountyService:Sync(player)
		return
	end
	syncDue[player] = true
	task.delay(left, function()
		if not syncDue[player] then return end -- sent (or gone) meanwhile
		syncDue[player] = nil
		if player.Parent then BountyService:Sync(player) end
	end)
end

-- ===== counting =====

-- Something of this type happened `n` times (for a goal that keeps its best: a
-- floor `n` was reached). Pays whatever that finishes.
local function bump(player: Player, kind: string, n: number)
	if n <= 0 then return end
	local profile, book = bookOf(player)
	if not book then return end
	local run = services.RunManager:GetRunState(player)
	local moved, paid = false, false
	for _, weekly in { false, true } do
		for i, e in (weekly and book.Weekly or book.Daily) :: { any } do
			local goal = Bounties.ById[e.Id]
			if e.Done then continue end
			if e.Hero and (not run or run.ClassId ~= e.Hero) then continue end
			local have: number = e.Have
			if goal.Type == kind then
				if kind == "Run" and (not run or run.Floor < (e.Floor or 1)) then continue end
				have = goal.Best and math.max(have, n) or have + n
			elseif goal.Type == "PartyRoom" and kind == "Reach" and n >= (e.Floor or math.huge) then
				have = e.Target -- its other way: the floor, alone or not
			end
			have = math.min(have, e.Target)
			if have <= e.Have then continue end
			e.Have = have
			moved = true
			if have >= e.Target then
				pay(player, profile, e, echoesOf(i, weekly), weekly)
				paid = true
			end
		end
	end
	if paid then
		-- the Echoes on every screen; the bounties go along (PlayerManager)
		services.PlayerManager:SyncProfile(player)
	elseif moved then
		syncSoon(player)
	end
end

-- how the floor a hero is on has gone: { floor, hurt (share of max health lost,
-- hits added up), stung (hurt since the last room) }
local walk: { [Player]: { floor: number, hurt: number, stung: boolean } } = {}

local function onFloor(player: Player, floor: number)
	local was = walk[player]
	walk[player] = { floor = floor, hurt = 0, stung = false }
	-- Only a floor walked down to counts. Leaving the game and coming back puts a
	-- hero on the same floor again, and a Descent Key starts on a deep one.
	if not was or was.floor ~= floor - 1 then return end
	local run = services.RunManager:GetRunState(player)
	if not run then return end
	bump(player, "Stairs", 1)
	if was.hurt <= Bounties.CARE then bump(player, "Care", 1) end
	-- (Echoes for a depth that was paid for in Robux would be Echoes for Robux)
	if not run.KeyStart then bump(player, "Reach", floor) end
	if run.Daily then bump(player, "DailyReach", floor) end
end

-- a fight was won (RoomController)
function BountyService:RoomCleared(player: Player)
	bump(player, "Room", 1)
	if services.RunManager:IsCoop(player) then bump(player, "PartyRoom", 1) end
	local w = walk[player]
	if w then
		if not w.stung then bump(player, "Clean", 1) end
		w.stung = false
	end
end

-- a chest, altar or shrine was used, once each (SpecialRooms)
function BountyService:RoomOpened(player: Player)
	bump(player, "Open", 1)
end

function BountyService:Init(s)
	services = s

	ServerEvents.EnemyDied:Connect(function(enemy, _killer, info)
		if not enemy or not info then return end
		for _, p in services.RunManager:MembersOf(enemy:GetAttribute("RunOwnerUserId")) do
			bump(p, "Foe", 1)
			if info.isElite then bump(p, "Elite", 1) end
			if info.isBoss then bump(p, "Boss", 1) end
		end
	end)
	ServerEvents.AbilityUsed:Connect(function(player) bump(player, "Skill", 1) end)
	ServerEvents.GoldCollected:Connect(function(player, amount) bump(player, "Gold", amount) end)

	ServerEvents.RunStarted:Connect(function(player) walk[player] = nil end)
	ServerEvents.FloorReached:Connect(onFloor)
	ServerEvents.PlayerDamaged:Connect(function(player, amount)
		local w = walk[player]
		if not w then return end
		w.stung = true
		if amount <= 0 then
			w.hurt += 1 -- it would have killed: a feather burned for it
			return
		end
		local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		w.hurt += amount / math.max(1, hum and hum.MaxHealth or 100)
	end)
	ServerEvents.RunEnded:Connect(function(player)
		local run = services.RunManager:GetRunState(player) -- still there: it goes after this
		if run and not run.KeyStart then bump(player, "Run", 1) end
		walk[player] = nil
	end)

	-- rooms with goals of their own, if this version has them
	local goalDone = (ServerEvents :: any).RoomGoalDone
	if goalDone then
		has.RoomGoalDone = true
		goalDone:Connect(function(player, _goalId, success)
			if success then bump(player, "Goal", 1) end
		end)
	end

	-- a blow that puts a hero down is no PlayerDamaged, but it is harm
	local function watch(player: Player)
		player:GetAttributeChangedSignal("Downed"):Connect(function()
			local w = walk[player]
			if w and player:GetAttribute("Downed") then
				w.hurt += 1
				w.stung = true
			end
		end)
	end
	Players.PlayerAdded:Connect(watch)
	for _, p in Players:GetPlayers() do watch(p) end

	Players.PlayerRemoving:Connect(function(player)
		-- (in a while: the run they leave behind still ends, and counts)
		task.delay(10, function()
			lastSync[player] = nil
			syncDue[player] = nil
			walk[player] = nil
		end)
	end)

	-- a new day: everyone gets the new goals, whatever they are doing
	task.spawn(function()
		local day = Bounties.day(now())
		while true do
			task.wait(15)
			local today = Bounties.day(now())
			if today ~= day then
				day = today
				for _, p in Players:GetPlayers() do
					BountyService:Sync(p)
					services.PlayerManager:SyncProfile(p) -- (the Daily, the week's contests, the Smith)
				end
			end
		end
	end)
end

return BountyService
