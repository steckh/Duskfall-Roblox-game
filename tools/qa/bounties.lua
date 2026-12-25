-- Duskfall QA: bounties, on the server (Studio only; not part of the game).
-- Paste into a Script in ServerScriptService, set the workspace attribute QAStore
-- to a name of your own, press Play. Results: workspace attribute BountyLog
-- (BountyDone at the end). It picks 60 days and 20 weeks of goals, moves every
-- kind of progress, checks that each pays once, turns the day over in the middle
-- of a run and loads damaged saves. Delete the Script before saving the place.
local SSS = game.ServerScriptService.Server
local Shared = game.ReplicatedStorage.Shared
local HttpService = game:GetService("HttpService")
local RM, DS, ES, BS = require(SSS.RunManager), require(SSS.DataService), require(SSS.EnemyService), require(SSS.BountyService)
local Events = require(SSS.ServerEvents)
local B, Classes, Enemies = require(Shared.Bounties), require(Shared.Classes), require(Shared.Enemies)

local lines, bad = {}, 0
local function log(s) table.insert(lines, s); workspace:SetAttribute("BountyLog", table.concat(lines, "\n")) end
local function check(name: string, ok: any, got: any?)
	if not ok then bad += 1 end
	log((ok and "ok    " or "WRONG ") .. name .. ((not ok and got ~= nil) and ("  got " .. tostring(got)) or ""))
end
game:GetService("LogService").MessageOut:Connect(function(msg, kind)
	if msg:find("ContentId", 1, true) then return end -- (pictures of the tester's own avatar)
	if kind == Enum.MessageType.MessageError and not msg:find("TexturePack") then bad += 1 log("ERROR " .. msg:sub(1, 220)) end
end)

local p = game.Players:GetPlayers()[1] or game.Players.PlayerAdded:Wait()
while not DS:Get(p) or not p.Character do task.wait(0.2) end
local prof = DS:Get(p)
prof.TutorialDone, prof.HeroPicked, prof.SeenIntro = true, true, true
if RM:GetRunState(p) then RM:EndRun(p, "Quit") task.wait(1) end
prof.SavedRun = nil

local HAS = { RoomGoalDone = true }
local DAY0 = 20812 -- 2026-12-25

local function begin(classId: string)
	RM:StartRun(p, classId)
	local t = os.clock()
	while not (RM:GetRunState(p) and RM:GetRunState(p).Floor_) and os.clock() - t < 12 do task.wait(0.1) end
	task.wait(0.5)
	return RM:GetRunState(p)
end

-- one goal in place `i` (4 is the weekly one); the others can't be finished
local function only(i: number, id: string, target: number, more: any?)
	BS:Sync(p)
	local book = prof.Bounty
	for k = 1, 4 do
		local e: any = { Id = k == i and id or "Gold", Target = k == i and target or 1e8, Have = 0, Done = false }
		if k == i then for key, v in more or {} do e[key] = v end end
		if k == 4 then book.Weekly[1] = e else book.Daily[k] = e end
	end
	return i == 4 and book.Weekly[1] or book.Daily[i]
end

local function same(a: { any }, b: { any }): boolean
	if #a ~= #b then return false end
	for i, x in a do
		for _, k in { "Id", "Target", "Have", "Done", "Hero", "Floor" } do
			if x[k] ~= b[i][k] then return false end
		end
	end
	return true
end

-- why this list of goals is no good, or nil
local function wrong(list: { any }, n: number, best: number): string?
	if #list ~= n then return #list .. " goals" end
	local kinds = {}
	for _, e in list do
		local goal = B.ById[e.Id]
		if not goal then return "unknown " .. tostring(e.Id) end
		if kinds[goal.Kind] then return "two of kind " .. goal.Kind end
		kinds[goal.Kind] = true
		if not B.read(e) then return "unreadable " .. e.Id end
		if e.Target < 1 or e.Target % 1 ~= 0 or e.Have ~= 0 or e.Done then return "numbers of " .. e.Id end
		if goal.Best and e.Target > math.max(3, best) then return ("floor %d at a best of %d"):format(e.Target, best) end
		if goal.Type == "Boss" and best < 5 then return "a boss for a newcomer" end
		if e.Hero and Classes[e.Hero].UnlockCost ~= 0 then return "a hero to unlock: " .. e.Hero end
		local text = goal.Say(e)
		if text == "" or text:find("nil") or text:find("the hero") then return "words: " .. text end
	end
	return nil
end

local function picks()
	local why: string? = nil
	for _, best in { 0, 3, 5, 6, 12, 13, 30 } do
		for _, has in { HAS, {} } do
			for day = DAY0, DAY0 + 59 do
				local list = B.forDay(day, best, has)
				why = why or wrong(list, 3, best)
				if not same(list, B.forDay(day, best, has)) then why = why or "two answers for one day" end
				if same(list, B.forDay(day + 1, best, has)) then why = why or "the same two days running, day " .. day end
				for _, e in list do
					if B.ById[e.Id].Event and not has[B.ById[e.Id].Event] then why = why or "a goal without its event" end
				end
			end
			for week = B.week(DAY0 * 86400), B.week(DAY0 * 86400) + 19 do
				local list = B.forWeek(week, best, has)
				why = why or wrong(list, 1, best)
				if best >= 5 and list[1].Id == B.forWeek(week + 1, best, has)[1].Id then why = why or "the same two weeks running" end
			end
		end
	end
	check("60 days and 20 weeks of goals are sound", why == nil, why)
	local seen, n, sets, nSets = {}, 0, {}, 0
	for day = DAY0, DAY0 + 59 do
		local key = ""
		for _, e in B.forDay(day, 10, HAS) do
			if not seen[e.Id] then seen[e.Id] = true; n += 1 end
			key ..= e.Id .. " "
		end
		if not sets[key] then sets[key] = true; nSets += 1 end
	end
	check("all 16 daily goals come up in 60 days", n == 16, n)
	check("in many mixes", nSets >= 40, nSets)
	local weeks, nWeeks = {}, 0
	for week = 2973, 2992 do
		local id = B.forWeek(week, 10, HAS)[1].Id
		if not weeks[id] then weeks[id] = true; nWeeks += 1 end
	end
	check("all 6 weekly goals come up in 20 weeks", nWeeks == 6, nWeeks)
	local monday = 1767571200 -- 5 January 2026, 00:00 UTC
	check("weeks turn on Monday", B.week(monday) == B.week(monday - 1) + 1 and B.weekEnds(B.week(monday - 1)) == monday)
	log("today: " .. (function()
		local t = {}
		for _, e in B.forDay(B.day(os.time()), prof.BestFloor or 0, {}) do table.insert(t, B.ById[e.Id].Say(e)) end
		return table.concat(t, " / ")
	end)())
end

-- kill one foe of the run; opts as EnemyService:Spawn takes them
local function slay(id: string, opts: any?)
	local at = p.Character.HumanoidRootPart.Position + Vector3.new(15, 4, 0)
	local foe = ES:Spawn(id, at, 5, RM:RunId(p), opts)
	if not foe then check("a foe to slay", false) return end
	task.wait(0.1)
	foe:FindFirstChildOfClass("Humanoid").Health = 0
	task.wait(0.4)
end

local function progress()
	local run = begin("Warrior")
	if not run then check("a run starts", false) return end
	local shield = Instance.new("ForceField")
	shield.Visible = false
	shield.Parent = p.Character
	local hum = p.Character:FindFirstChildOfClass("Humanoid")

	local e = only(1, "Rooms", 9)
	BS:RoomCleared(p) BS:RoomCleared(p)
	check("rooms", e.Have == 2, e.Have)
	e = only(2, "Clean", 9)
	Events.PlayerDamaged:Fire(p, 1)
	BS:RoomCleared(p)
	check("a room with a scratch isn't clean", e.Have == 0, e.Have)
	BS:RoomCleared(p)
	check("the next one is", e.Have == 1, e.Have)
	e = only(3, "Party", 9, { Floor = 40 })
	BS:RoomCleared(p)
	check("alone is no party", e.Have == 0, e.Have)
	e = only(2, "Open", 9)
	BS:RoomOpened(p)
	check("chests and shrines", e.Have == 1, e.Have)
	e = only(1, "Skill", 9)
	Events.AbilityUsed:Fire(p, "Whirlwind")
	check("skills", e.Have == 1, e.Have)
	e = only(1, "Gold", 900)
	Events.GoldCollected:Fire(p, 30)
	check("gold", e.Have == 30, e.Have)

	e = only(1, "Foes", 9)
	slay("Slime")
	check("foes", e.Have >= 1, e.Have)
	e = only(2, "HeroFoes", 9, { Hero = "Mage" })
	slay("Slime")
	check("not as another hero", e.Have == 0, e.Have)
	e = only(2, "HeroFoes", 9, { Hero = "Warrior" })
	slay("Slime")
	check("as the hero asked for", e.Have >= 1, e.Have)
	e = only(3, "Elites", 9)
	slay("Slime", { noElite = true })
	check("a plain foe is no elite", e.Have == 0, e.Have)
	slay("Slime", { forceElite = true })
	check("an elite is", e.Have == 1, e.Have)
	e = only(3, "Boss", 9)
	slay(Enemies.bossForFloor(5, run.Seed))
	check("a boss", e.Have == 1, e.Have)

	-- nothing may hit the hero for real from here on (some elites go off late)
	task.wait(1.2)
	for _, foe in game:GetService("CollectionService"):GetTagged("Enemy") do foe:Destroy() end
	task.wait(0.5)
	-- floors: told that the hero walks down, without building them
	local floor = 50
	local function down(n: number?)
		floor += n or 1
		Events.FloorReached:Fire(p, floor)
	end
	down()
	e = only(2, "Stairs", 9)
	down()
	check("a floor finished", e.Have == 1, e.Have)
	down(0)
	check("put back on the same floor: nothing", e.Have == 1, e.Have)
	down(5)
	check("nor for floors that were skipped", e.Have == 1, e.Have)
	e = only(2, "Careful", 9)
	Events.PlayerDamaged:Fire(p, hum.MaxHealth * 0.3)
	down()
	check("a floor with little harm", e.Have == 1, e.Have)
	Events.PlayerDamaged:Fire(p, hum.MaxHealth * 0.3)
	Events.PlayerDamaged:Fire(p, hum.MaxHealth * 0.3)
	down()
	check("harm adds up", e.Have == 1, e.Have)
	e = only(3, "Reach", 900)
	down()
	check("depth", e.Have == floor, e.Have)
	run.KeyStart = true
	down()
	check("a Descent Key's floors don't count", e.Have == floor - 1, e.Have)
	run.KeyStart = nil
	e = only(3, "Descent", 900)
	down()
	check("only the Daily Descent counts for itself", e.Have == 0, e.Have)
	run.Daily = B.day(os.time())
	down()
	run.Daily = nil
	check("the Daily Descent", e.Have == floor, e.Have)
	e = only(3, "Party", 9, { Floor = floor + 1 })
	down()
	check("a party's goal, done alone by depth", e.Done and e.Have == 9, e.Have)

	if (Events :: any).RoomGoalDone then
		e = only(2, "RoomGoals", 9)
		;(Events :: any).RoomGoalDone:Fire(p, "Test", false)
		check("a room's goal missed", e.Have == 0, e.Have)
		;(Events :: any).RoomGoalDone:Fire(p, "Test", true)
		check("a room's goal met", e.Have == 1, e.Have)
	else
		log("(no room goals in this version)")
	end

	e = only(4, "WeekRuns", 9, { Floor = 5 })
	run.Floor = 4
	RM:EndRun(p, "Quit")
	check("a run that ended too early", e.Have == 0, e.Have)
	task.wait(1)
	run = begin("Warrior")
	run.Floor = 5
	RM:EndRun(p, "Quit")
	check("a run deep enough", e.Have == 1, e.Have)
	task.wait(1)
end

local function once()
	for i = 1, 4 do
		local pays = i == 4 and B.WEEKLY_ECHOES or B.DAILY_ECHOES[i]
		local e = only(i, "Rooms", 2)
		local had = prof.Echoes
		BS:RoomCleared(p)
		check(("place %d: nothing before it is done"):format(i), prof.Echoes == had and not e.Done, prof.Echoes - had)
		for _ = 1, 5 do BS:RoomCleared(p) end
		BS:Sync(p)
		check(("place %d pays %d, once"):format(i, pays), prof.Echoes - had == pays and e.Done and e.Have == 2, prof.Echoes - had)
	end
end

local function rollover()
	-- a day that isn't the last of its week, before one that asks for rooms
	local day = DAY0
	while B.forDay(day + 1, 10, HAS)[1].Id ~= "Rooms" or B.week(day * 86400) ~= B.week((day + 1) * 86400) do day += 1 end
	local run = begin("Warrior")
	local best = prof.BestFloor
	prof.BestFloor = 10
	prof.Bounty = nil
	BS:PretendTime(day * 86400 + 43200)
	BS:Sync(p)
	check("a set for the day", prof.Bounty and prof.Bounty.Day == day and wrong(prof.Bounty.Daily, 3, 10) == nil)
	local dealt = table.clone(prof.Bounty.Daily)
	prof.BestFloor = 30
	BS:Sync(p)
	check("its numbers stay when the record goes up", same(dealt, prof.Bounty.Daily))
	prof.BestFloor = 10
	only(1, "Rooms", 2)
	local week = prof.Bounty.Weekly[1]
	week.Have = 7
	BS:RoomCleared(p) BS:RoomCleared(p)
	local had = prof.Echoes
	BS:PretendTime((day + 1) * 86400 + 5)
	check("the run goes on over midnight", run ~= nil and RM:GetRunState(p) == run)
	BS:RoomCleared(p)
	local now = prof.Bounty
	check("the new day's goals", now.Day == day + 1 and now.Daily[1].Id == "Rooms" and now.Daily[1].Target > 2, now.Day)
	check("what is done after midnight counts for them", now.Daily[1].Have == 1 and not now.Daily[1].Done, now.Daily[1].Have)
	check("the week goes on", now.Weekly[1] == week and week.Have == 7, week.Have)
	check("nothing was paid again", prof.Echoes == had, prof.Echoes - had)
	-- a server whose clock is a little behind
	BS:PretendTime((day + 1) * 86400 - 5)
	BS:RoomCleared(p)
	check("a clock a little behind changes nothing", prof.Bounty.Day == day + 1 and prof.Bounty.Daily[1].Have == 2, prof.Bounty.Day)
	BS:PretendTime(B.weekEnds(prof.Bounty.Week) + 5)
	BS:Sync(p)
	check("a new week", prof.Bounty.Weekly[1] ~= week and prof.Bounty.Weekly[1].Have == 0)
	RM:EndRun(p, "Quit")
	task.wait(1)

	-- yesterday's goal, finished but not paid
	had = prof.Echoes
	prof.Bounty = {
		Day = day, Week = B.week(day * 86400), Weekly = B.forWeek(B.week(day * 86400), 10, HAS),
		Daily = { { Id = "Foes", Target = 5, Have = 5, Done = false }, { Id = "Open", Target = 2, Have = 1, Done = false }, { Id = "Boss", Target = 1, Have = 1, Done = true } },
	}
	BS:PretendTime((day + 1) * 86400 + 5)
	BS:Sync(p)
	BS:Sync(p)
	check("a finished goal of yesterday isn't lost", prof.Echoes - had == B.DAILY_ECHOES[1] and prof.Bounty.Day == day + 1, prof.Echoes - had)
	prof.BestFloor = best
end

local function damaged()
	local day = DAY0 + 1
	local week = B.week(day * 86400)
	BS:PretendTime(day * 86400 + 60)
	local had = prof.Echoes
	local junk: { any } = {
		5, "x", true, {}, { 1, 2, 3 }, { Day = "a", Week = {}, Daily = 7, Weekly = "no" }, { Day = 0 / 0, Week = 1e300 }, { Day = day + 500, Week = -3 },
		{ Day = day, Week = week, Daily = { { Id = "Nope", Target = 3, Have = 1 }, { Id = "Foes", Target = "x" }, false }, Weekly = { [3] = 1 } },
		{ Day = day, Week = week, Extra = 1, [1] = 2, Daily = { { Id = "Rooms", Target = 0 / 0, Have = 0 }, { Id = "HeroFoes", Target = 5, Have = 0, Hero = "Reaper" }, { Id = "Party", Target = 5, Have = 0 } } },
		{ Day = day, Week = week, Daily = { a = { Id = "Rooms" } }, Weekly = {} },
	}
	for i, j in junk do
		prof.Bounty = j
		local ok, err = pcall(function() BS:Sync(p) end)
		local b = prof.Bounty
		local fine = ok and type(b) == "table" and b.Day == day and b.Week == week and #b.Weekly == 1 and #b.Daily == 3
		if fine then
			for _, list in { b.Daily, b.Weekly } do for _, e in list do fine = fine and B.read(e) ~= nil end end
			for k in b do fine = fine and type(k) == "string" end
		end
		check(("damaged save %d is mended"):format(i), fine, err)
		check(("  and can be stored"), (pcall(HttpService.JSONEncode, HttpService, b)))
	end
	check("none of it paid anything", prof.Echoes == had, prof.Echoes - had)
	prof.Bounty = { Day = day, Week = week, Daily = { { Id = "Gone", Done = true } } }
	BS:Sync(p)
	check("a paid goal this version doesn't know stays paid", prof.Bounty.Daily[1].Done == true)
	-- out to the DataStore's kind of text and back
	only(1, "Rooms", 9)
	BS:RoomCleared(p)
	local before = prof.Bounty
	prof.Bounty = HttpService:JSONDecode(HttpService:JSONEncode(before))
	BS:Sync(p)
	check("progress lives through a save", prof.Bounty ~= before and prof.Bounty.Daily[1].Have == 1 and prof.Bounty.Weekly[1].Target == before.Weekly[1].Target)
	log("saving: " .. (DS:Save(p) and "written" or "not written (no DataStores here?)"))
end

for _, t in { { "picks", picks }, { "progress", progress }, { "once", once }, { "rollover", rollover }, { "damaged", damaged } } do
	local name, fn = t[1] :: string, t[2] :: any
	local ok, err = pcall(fn)
	if not ok then bad += 1 log("TEST ERROR " .. name .. ": " .. tostring(err)) end
end
-- back to the real day
BS:PretendTime(nil)
prof.Bounty = nil
BS:Sync(p)
log(bad == 0 and "ALL RIGHT" or bad .. " WRONG")
workspace:SetAttribute("BountyDone", true)
