--!strict
-- Bounties
-- Three small goals a day and one a week, paid in Echoes. The set is worked out
-- from the UTC day (or week) alone, so everyone on every server has the same one
-- without anything being stored or sent between servers. Only the numbers differ:
-- they follow the hero's deepest floor at the moment the set is dealt.
-- Server/BountyService counts progress and pays; the client only shows it.
--
-- Rules for a new goal: anyone must be able to finish it, whatever they own (only
-- the free heroes are ever named), and a party is never the only way.
--
-- Type is what moves a goal (see BountyService):
--   Foe, Elite, Boss   one beaten by the hero's run (a party shares them)
--   Room, Clean        a fight won; Clean ones without being hurt
--   PartyRoom          a fight won with a party
--   Open               a chest, altar or shrine used
--   Skill, Gold        a skill used; gold picked up
--   Stairs, Care       a floor finished; Care ones without losing much health
--   Reach, DailyReach  the deepest floor walked down to (DailyReach: in the Daily)
--   Run                a run finished at floor `Floor` or deeper
--   Goal               a room's own goal met (only if this version has those)

local Classes = require(script.Parent.Classes)

local Bounties = {}

-- what the three daily goals pay, easiest first, and the weekly one. A run that
-- ends on floor 6 to 8 pays 120 to 180: the three together are worth about one,
-- the weekly goal about three.
Bounties.DAILY_ECHOES = { 40, 50, 60 }
Bounties.WEEKLY_ECHOES = 450

-- "little damage": a Care floor may cost this much of max health, hits added up
Bounties.CARE = 0.5

-- one goal as it is kept in the profile: strings, numbers and booleans only
export type Entry = {
	Id: string,
	Target: number,
	Have: number,
	Done: boolean, -- finished, and paid
	Hero: string?,
	Floor: number?,
}

export type Goal = {
	Id: string,
	Kind: string,       -- the three goals of a day are of three kinds
	Type: string,
	Icon: string,       -- IconFactory glyph
	Note: string,       -- one line under the goal
	Say: (Entry) -> string,
	N: { number }?,     -- the target for new, able and deep heroes (tierOf)
	Target: ((number) -> number)?, -- or worked out from the best floor
	Floor: ((number) -> number)?,  -- a second number: Run's floor, Party's other way
	Best: boolean?,     -- progress is the best so far, not a sum
	Hero: number?,      -- names a free hero (the number keeps two such goals apart)
	Need: number?,      -- the best floor it takes to be dealt this one
	Event: string?,     -- the ServerEvents signal it depends on
	Instead: string?,   -- dealt when Need or Event is not met; same kind of effort
}

-- 1 = still on the floors before the first boss, 2 = past it, 3 = deep
local function tierOf(best: number): number
	return best <= 5 and 1 or (best <= 12 and 2 or 3)
end

-- a floor this hero gets to without a record run: 3 for a newcomer, 6 at a best
-- of 10, never deeper than 12
local function comfortable(best: number): number
	return math.clamp(math.ceil(best * 0.6), 3, 12)
end

local function many(n: number, one: string, more: string?): string
	return n == 1 and "1 " .. one or ("%d %s"):format(n, more or one .. "s")
end

local function heroName(id: string?): string
	local c = Classes[id or ""]
	return type(c) == "table" and c.Name or "hero"
end

-- ===== the daily goals: an easy, a steady and a harder list, one from each =====

local EASY: { Goal } = {
	{
		Id = "Rooms", Kind = "rooms", Type = "Room", Icon = "shield", N = { 8, 12, 16 },
		Say = function(e) return ("Clear %s"):format(many(e.Target, "room")) end,
		Note = "Any room with foes in it.",
	},
	{
		Id = "Skill", Kind = "skill", Type = "Skill", Icon = "bolt", N = { 15, 25, 35 },
		Say = function(e) return ("Use your skill %s"):format(many(e.Target, "time")) end,
		Note = "Any hero, any skill.",
	},
	{
		Id = "Foes", Kind = "foes", Type = "Foe", Icon = "sword", N = { 25, 50, 80 },
		Say = function(e) return ("Beat %s"):format(many(e.Target, "foe")) end,
		Note = "In a party, everyone's count.",
	},
	{
		Id = "Gold", Kind = "gold", Type = "Gold", Icon = "coin", N = { 150, 300, 450 },
		Say = function(e) return ("Pick up %d gold"):format(e.Target) end,
		Note = "Gold you spend still counts.",
	},
}

local STEADY: { Goal } = {
	{
		Id = "Open", Kind = "special", Type = "Open", Icon = "chest", N = { 2, 3, 5 },
		Say = function(e) return e.Target == 1 and "Use a chest, altar or shrine" or ("Use %d chests, altars or shrines"):format(e.Target) end,
		Note = "The rooms with something in the middle. Merchants don't count.",
	},
	{
		Id = "HeroReach", Kind = "depth", Type = "Reach", Icon = "helm", Best = true, Hero = 0, Target = comfortable,
		Say = function(e) return ("Reach floor %d as the %s"):format(e.Target, heroName(e.Hero)) end,
		Note = "Everyone has this hero. Change heroes in the menu.",
	},
	{
		Id = "Careful", Kind = "care", Type = "Care", Icon = "heartplus", N = { 1, 2, 3 },
		Say = function(e) return ("Finish %s with little harm"):format(many(e.Target, "floor")) end,
		Note = "Lose no more than half your health on the floor, all hits added up.",
	},
	{
		Id = "HeroFoes", Kind = "foes", Type = "Foe", Icon = "fist", Hero = 2, N = { 20, 35, 60 },
		Say = function(e) return ("Beat %s as the %s"):format(many(e.Target, "foe"), heroName(e.Hero)) end,
		Note = "Everyone has this hero. Change heroes in the menu.",
	},
	{
		Id = "Stairs", Kind = "depth", Type = "Stairs", Icon = "boot", N = { 3, 6, 9 },
		Say = function(e) return ("Finish %s"):format(many(e.Target, "floor")) end,
		Note = "Clear a floor and go down. All your runs add up.",
	},
	{
		Id = "Clean", Kind = "care", Type = "Clean", Icon = "ward", N = { 1, 2, 4 },
		Say = function(e) return ("Clear %s without being hurt"):format(many(e.Target, "room")) end,
		Note = "Roll through blows. They don't have to be in a row.",
	},
	{
		Id = "RoomGoals", Kind = "special", Type = "Goal", Icon = "star", N = { 1, 2, 2 }, Event = "RoomGoalDone", Instead = "Open",
		Say = function(e) return ("Meet %s"):format(many(e.Target, "room goal")) end,
		Note = "Some rooms ask for something. Do it before the fight ends.",
	},
}

local HARD: { Goal } = {
	{
		Id = "Reach", Kind = "depth", Type = "Reach", Icon = "arrow", Best = true, Target = comfortable,
		Say = function(e) return ("Reach floor %d"):format(e.Target) end,
		Note = "In one run. A Descent Key's start doesn't count.",
	},
	{
		Id = "Elites", Kind = "elite", Type = "Elite", Icon = "skull", N = { 1, 3, 5 },
		Say = function(e) return ("Beat %s"):format(many(e.Target, "elite foe")) end,
		Note = "They glow and have a name. From floor 3, or at a Combat Shrine.",
	},
	{
		Id = "Party", Kind = "party", Type = "PartyRoom", Icon = "heart", N = { 6, 8, 10 }, Floor = comfortable,
		Say = function(e) return ("Clear %s in a party, or reach floor %d"):format(many(e.Target, "room"), e.Floor or 3) end,
		Note = "Either one will do. A Descent Key's start doesn't count.",
	},
	{
		Id = "Boss", Kind = "boss", Type = "Boss", Icon = "crown", N = { 1, 1, 2 }, Need = 5, Instead = "Elites",
		Say = function(e) return e.Target == 1 and "Beat a boss" or ("Beat %d bosses"):format(e.Target) end,
		Note = "One waits on every fifth floor.",
	},
	{
		Id = "Descent", Kind = "daily", Type = "DailyReach", Icon = "hourglass", Best = true, N = { 2, 4, 5 },
		Say = function(e) return ("Reach floor %d in the Daily Descent"):format(e.Target) end,
		Note = "Under Daily in the menu. Practice counts too.",
	},
}

-- ===== the weekly goals =====

local WEEKLY: { Goal } = {
	{
		Id = "WeekRooms", Kind = "rooms", Type = "Room", Icon = "shield", N = { 40, 70, 90 },
		Say = function(e) return ("Clear %d rooms"):format(e.Target) end,
		Note = "Any room with foes in it.",
	},
	{
		Id = "WeekElites", Kind = "elite", Type = "Elite", Icon = "skull", N = { 5, 15, 25 },
		Say = function(e) return ("Beat %d elite foes"):format(e.Target) end,
		Note = "They glow and have a name. From floor 3, or at a Combat Shrine.",
	},
	{
		Id = "WeekRuns", Kind = "runs", Type = "Run", Icon = "hourglass", N = { 4, 4, 4 },
		Floor = function(best) return ({ 3, 5, 8 })[tierOf(best)] end,
		Say = function(e) return ("Finish %d runs on floor %d or deeper"):format(e.Target, e.Floor or 3) end,
		Note = "Falling there counts. Runs begun with a Descent Key don't.",
	},
	{
		Id = "WeekFoes", Kind = "foes", Type = "Foe", Icon = "sword", N = { 200, 400, 700 },
		Say = function(e) return ("Beat %d foes"):format(e.Target) end,
		Note = "In a party, everyone's count.",
	},
	{
		Id = "WeekBosses", Kind = "boss", Type = "Boss", Icon = "crown", N = { 2, 4, 6 }, Need = 5, Instead = "WeekStairs",
		Say = function(e) return ("Beat %d bosses"):format(e.Target) end,
		Note = "One waits on every fifth floor.",
	},
	{
		Id = "WeekStairs", Kind = "depth", Type = "Stairs", Icon = "boot", N = { 12, 22, 35 },
		Say = function(e) return ("Finish %d floors"):format(e.Target) end,
		Note = "Clear a floor and go down. All your runs add up.",
	},
}

Bounties.WEEKLY = WEEKLY

Bounties.ById = {} :: { [string]: Goal }
for _, list in { EASY, STEADY, HARD, WEEKLY } do
	for _, g in list do Bounties.ById[g.Id] = g end
end

-- the heroes everyone has
Bounties.HEROES = {} :: { string }
for _, c in Classes.getOrdered() do
	if c.UnlockCost == 0 then table.insert(Bounties.HEROES, c.Id) end
end

-- ===== the calendar (UTC) =====

-- days since the Unix epoch, as Shared/Daily counts them
function Bounties.day(t: number): number
	return math.floor(t / 86400)
end
-- weeks begin on Monday (day 0 was a Thursday)
function Bounties.week(t: number): number
	return math.floor((Bounties.day(t) + 3) / 7)
end
-- when a day or week is over
function Bounties.dayEnds(day: number): number
	return (day + 1) * 86400
end
function Bounties.weekEnds(week: number): number
	return ((week + 1) * 7 - 3) * 86400
end

-- ===== picking =====

-- 1..n in an order that only depends on the numbers given
local function shuffled(n: number, cycle: number, salt: number): { number }
	local x = (cycle * 7919 + salt * 104729 + 12345) % 2147483646 + 1
	for _ = 1, 3 do x = (x * 48271) % 2147483647 end
	local list = {}
	for i = 1, n do list[i] = i end
	for i = n, 2, -1 do
		x = (x * 48271) % 2147483647
		local j = x % i + 1
		list[i], list[j] = list[j], list[i]
	end
	return list
end

-- Which of n comes at this step: every one once in each n steps, in a new order
-- each time round, and never the same twice in a row (n of 3 or more).
local function turn(n: number, step: number, salt: number): number
	local cycle = math.floor(step / n)
	local list = shuffled(n, cycle, salt)
	-- (this swap never moves the last one, so looking at the last cycle's is safe)
	if n > 2 and list[1] == shuffled(n, cycle - 1, salt)[n] then list[1], list[2] = list[2], list[1] end
	return list[step % n + 1]
end

-- a goal with its numbers, for a hero whose deepest floor is `best`
local function deal(g: Goal, step: number, best: number, has: { [string]: boolean }): Entry
	local goal = g
	if (goal.Need and best < goal.Need) or (goal.Event and not has[goal.Event]) then
		goal = Bounties.ById[goal.Instead :: string]
	end
	local e: Entry = {
		Id = goal.Id, Have = 0, Done = false,
		Target = goal.Target and goal.Target(best) or (goal.N :: { number })[tierOf(best)],
	}
	if goal.Floor then e.Floor = goal.Floor(best) end
	if goal.Hero then
		-- the list this goal is in comes round every #STEADY days
		local round = math.floor(step / #STEADY)
		e.Hero = Bounties.HEROES[(turn(#Bounties.HEROES, round, 5) - 1 + goal.Hero) % #Bounties.HEROES + 1]
	end
	return e
end

-- The three goals of a day, easiest first. `has` names the optional ServerEvents
-- this version of the game has.
function Bounties.forDay(day: number, best: number, has: { [string]: boolean }): { Entry }
	local easy = EASY[turn(#EASY, day, 1)]
	local hard = HARD[turn(#HARD, day, 3)]
	-- the middle one gives way when it is of a kind the day already has
	local at = turn(#STEADY, day, 2)
	while STEADY[at].Kind == easy.Kind or STEADY[at].Kind == hard.Kind do at = at % #STEADY + 1 end
	return { deal(easy, day, best, has), deal(STEADY[at], day, best, has), deal(hard, day, best, has) }
end

-- the goal of a week, as a list of one
function Bounties.forWeek(week: number, best: number, has: { [string]: boolean }): { Entry }
	return { deal(WEEKLY[turn(#WEEKLY, week, 4)], week, best, has) }
end

-- ===== reading what was saved =====

local function count(v: any): number?
	if type(v) ~= "number" or v ~= v or v < 0 or v > 1e9 then return nil end
	return v
end

-- a saved goal as a clean copy, or nil when it can't be used: damaged, or from a
-- version that had other goals
function Bounties.read(saved: any): Entry?
	if type(saved) ~= "table" or type(saved.Id) ~= "string" then return nil end
	local goal = Bounties.ById[saved.Id]
	local target, have = count(saved.Target), count(saved.Have)
	if not goal or not target or target < 1 or not have then return nil end
	local e: Entry = { Id = saved.Id, Target = target, Have = math.min(have, target), Done = saved.Done == true }
	if goal.Floor then
		local floor = count(saved.Floor)
		if not floor then return nil end
		e.Floor = floor
	end
	if goal.Hero then
		if type(saved.Hero) ~= "string" or not table.find(Bounties.HEROES, saved.Hero) then return nil end
		e.Hero = saved.Hero
	end
	return e
end

return Bounties
