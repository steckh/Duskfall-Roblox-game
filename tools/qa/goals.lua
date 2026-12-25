-- Duskfall QA: plays every room goal, won and lost (Studio only; not part of the
-- game). Solo. For each case it goes to a floor, gives one fight room the goal,
-- walks in and makes it end one way, then checks that it began with foes, that
-- RoomGoalDone fired once with the right result, that the room cleared and its
-- gates went, and that no foe, loop or panel state is left behind.
--
-- Set the workspace attribute QAStore before Play, then put this in a Script in
-- ServerScriptService. GoalCases "lamp win,thief loss" narrows it, GoalFloor 8
-- picks the floor (3 by default). Results: workspace attribute GoalsLog
-- (GoalsDone at the end). At the end it also checks that one seed deals the same
-- goals twice, and that none falls on a wrong room.
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local SSS = game.ServerScriptService.Server
local RM, DS, RG, ES = require(SSS.RunManager), require(SSS.DataService), require(SSS.RoomGoals), require(SSS.EnemyService)
local FG = require(SSS.FloorGenerator)
local ServerEvents = require(SSS.ServerEvents)
local CS = game:GetService("CollectionService")

local errors, seen = {}, {}
game:GetService("LogService").MessageOut:Connect(function(msg, kind)
	if msg:find("ContentId", 1, true) then return end -- (pictures of the tester's own avatar)
	if kind ~= Enum.MessageType.MessageError and kind ~= Enum.MessageType.MessageWarning then return end
	local key = msg:sub(1, 200)
	if not seen[key] then seen[key] = true; table.insert(errors, (kind == Enum.MessageType.MessageError and "E: " or "W: ") .. key) end
end)
local lines, bad = {}, 0
local function log(s) table.insert(lines, s); workspace:SetAttribute("GoalsLog", table.concat(lines, "\n")) end
workspace:SetAttribute("GoalsDone", nil)

local p = game.Players:GetPlayers()[1] or game.Players.PlayerAdded:Wait()
while not DS:Get(p) or not p.Character do task.wait(0.2) end
local prof = DS:Get(p)
prof.TutorialDone, prof.HeroPicked, prof.SeenIntro = true, true, true

local fired = {}
ServerEvents.RoomGoalDone:Connect(function(who, id, success)
	if who == p then table.insert(fired, id .. (success and " win" or " loss")) end
end)

local FLOOR = workspace:GetAttribute("GoalFloor") or 3
local function untilTrue(secs: number, fn: () -> any): boolean
	local t = os.clock()
	while os.clock() - t < secs do
		if fn() then return true end
		task.wait(0.1)
	end
	return fn() and true or false
end
local function shield()
	local c = p.Character
	if c and not c:FindFirstChild("QAShield") then
		local ff = Instance.new("ForceField")
		ff.Name = "QAShield"
		ff.Visible = false
		ff.Parent = c
	end
end
local function foesOf(room): { Model }
	local out = {}
	for _, e in CS:GetTagged("Enemy") do
		if e:GetAttribute("RunOwnerUserId") == RM:RunId(p) and e:GetAttribute("RoomId") == room.id then table.insert(out, e) end
	end
	return out
end
local function kill(room, spare: string?)
	for _, e in foesOf(room) do
		local h = e:FindFirstChildOfClass("Humanoid")
		if h and h.Health > 0 and not (spare and e:GetAttribute(spare)) then h.Health = 0 end
	end
end
local function tp(at: Vector3)
	local root = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
	if root then
		root.AssemblyLinearVelocity = Vector3.zero
		root.CFrame = CFrame.new(at)
	end
end

-- how each case is brought about, once its goal is running (g = the live goal)
local CASES = {
	{ "lamp", "win", function(g, room) -- the time runs out with foes still about
		task.wait(2)
		-- a boon being picked stops the clock
		ES:SetOwnerFrozen(p.UserId, true)
		task.wait(0.5)
		local left = g.left
		task.wait(1.5)
		if math.abs(g.left - left) > 0.01 then bad += 1 log("  FAILED: the clock ran on while a boon was picked") end
		ES:SetOwnerFrozen(p.UserId, false)
		g.left = 1
	end },
	{ "lamp", "win", function(g, room) -- every wave is beaten before that
		local t = os.clock()
		while not g.over and os.clock() - t < 35 do kill(room) task.wait(0.3) end
	end },
	{ "lamp", "loss", function(g, room) -- a foe really strikes it out
		local at = room.center + Vector3.new(20, 4, 20)
		tp(at)
		g.health = 1
		local foe = nil
		for _, e in foesOf(room) do if not e:GetAttribute("Ranged") then foe = e end end
		foe = foe or foesOf(room)[1]
		if foe then foe:SetAttribute("Goal", "lamp") end
		if not untilTrue(25, function() return g.over end) and foe then
			log("  note: no foe reached the lamp by itself in 25 s")
			RG:StrikeLamp(foe)
		end
	end },
	{ "nests", "win", function(g, room)
		task.wait(6) -- time for the nests to send a few
		log(("  %d foes out of the nests, %d standing"):format(g.born, room.enemyCount - #g.nests))
		kill(room, "Brood") -- the nests first
	end },
	{ "nests", "loss", function(g) g.hard = 0.5 end },
	{ "thief", "win", function(g) -- walk into it
		task.wait(1)
		local t = os.clock()
		while not g.over and os.clock() - t < 10 do
			if g.body.Parent then tp(g.body.Position + Vector3.new(0, 2, 0)) end
			task.wait(0.1)
		end
	end },
	{ "thief", "win", function(g) task.wait(1) g.hum.Health = 0 end },
	{ "thief", "loss", function(g, room)
		-- follow at a distance for a while: it should cover ground
		local from, far = g.body.Position, 0
		for _ = 1, 30 do
			if g.over then break end
			local side = (room.center - g.body.Position) * Vector3.new(1, 0, 1)
			side = side.Magnitude > 1 and side.Unit or Vector3.xAxis
			tp(g.body.Position + side * 17 + Vector3.new(0, 3, 0)) -- never close enough to catch it
			task.wait(0.2)
			far = math.max(far, (g.body.Position - from).Magnitude)
		end
		log(("  the thief got %d studs away from its start"):format(far))
		g.left = 0.3
	end },
	{ "quiet", "win", function(g, room) -- the first blow is a hard one, and wakes it
		task.wait(1.5)
		local foe, s = next(g.sleepers)
		if foe then
			local h = foe:FindFirstChildOfClass("Humanoid")
			local before = h.Health
			require(SSS.CombatService):ApplyDamageToEnemy(foe, 4, {})
			task.wait(0.3)
			log(("  4 damage took %.1f (x%.1f wanted); awake: %s"):format(before - h.Health, 2 * (s.mult or 1), tostring(g.sleepers[foe] == nil)))
		end
		kill(room)
	end },
	{ "quiet", "loss", function(g) g.hard = 0.5 end },
}

local function toFloor(seed: number): any
	RM:StartRun(p, "Warrior", seed)
	if not untilTrue(15, function() local s = RM:GetRunState(p) return s and s.Floor_ end) then return nil end
	task.wait(1)
	local st = RM:GetRunState(p)
	st.Floor = FLOOR - 1
	RM:AdvanceFloor(p)
	if not untilTrue(15, function() return st.Floor == FLOOR and st.Floor_ end) then return nil end
	task.wait(1.5)
	shield()
	st.XPToNext = 1e9 -- no level, so no boon to pick: that would stop the clocks
	return st
end

local want = workspace:GetAttribute("GoalCases")
for i, case in CASES do
	local id, how, act = case[1], case[2], case[3]
	local name = id .. " " .. how
	if want and not table.find(want:split(","), name) then continue end
	local ok, err = pcall(function()
		local st = toFloor(5000 + i)
		if not st then log(name .. ": NO RUN") bad += 1 return end
		local fd = st.Floor_
		local room = nil
		for _, r in fd.rooms do
			if RG:Force(r, id) then room = r break end
		end
		if not room then log(name .. ": NO FIGHT ROOM") bad += 1 return end
		table.clear(fired)
		-- in at a door, like a hero (the quiet room's foes keep away from it)
		local door = room.doorCenters[room.doorways[1].dir]
		tp(door:Lerp(Vector3.new(room.center.X, door.Y, room.center.Z), 0.3) * Vector3.new(1, 0, 1) + Vector3.new(0, room.center.Y + 5, 0))
		local why = {}
		local function check(fine: any, what: string) if not fine then table.insert(why, what) end end
		if not untilTrue(6, function() return RG:Active(p) end) then log(name .. ": NEVER BEGAN") bad += 1 return end
		local g = RG:Active(p)
		check(g.id == id, "began as " .. tostring(g.id))
		check((room.enemyCount or 0) > 0, "no foes at the start")
		check(#room.barriers > 0, "not sealed")
		act(g, room)
		check(untilTrue(12, function()
			if id == "quiet" and how == "win" then kill(room) end -- (slimes split)
			return g.over
		end), "goal never ended")
		-- what is left is an ordinary fight
		local t = os.clock()
		check(untilTrue(20, function() kill(room) return room.cleared end), "ROOM STUCK with " .. tostring(room.enemyCount))
		local took = os.clock() - t
		task.wait(2.5)
		check(#fired == 1 and fired[1] == name, "events: " .. table.concat(fired, ","))
		check(#foesOf(room) == 0, #foesOf(room) .. " foes left behind")
		check(RG:Active(p) == nil, "its loop still runs")
		check(#room.barriers == 0, "gates still shut")
		check(next(g.told) == nil, "a panel was never told")
		for _, e in workspace.Enemies:GetChildren() do
			if e:GetAttribute("RoomId") == room.id and e:GetAttribute("RunOwnerUserId") == RM:RunId(p) then check(false, e.Name .. " still in the folder") end
		end
		if #why > 0 then bad += 1 end
		log(("%s: %s (cleared %.1f s after)"):format(name, #why == 0 and "ok" or "FAILED: " .. table.concat(why, "; "), took))
	end)
	if not ok then bad += 1 log(name .. ": TEST ERROR " .. tostring(err)) end
	pcall(function() RM:EndRun(p, "Quit") end)
	task.wait(2)
end

-- the run ends in the middle of one
if not want then
	local ok, err = pcall(function()
		local st = toFloor(5100)
		for _, r in st.Floor_.rooms do
			if RG:Force(r, "nests") then tp(r.center + Vector3.new(0, 5, 0)) break end
		end
		untilTrue(6, function() return RG:Active(p) end)
		local g = RG:Active(p)
		table.clear(fired)
		RM:EndRun(p, "Quit")
		task.wait(1.5)
		local fine = g ~= nil and g.over and #fired == 0 and next(g.told) == nil
		if not fine then bad += 1 end
		log("run ended half way: " .. (fine and "ok" or "FAILED"))
	end)
	if not ok then bad += 1 log("run ended half way: TEST ERROR " .. tostring(err)) end
	task.wait(1.5)

	-- one seed, one deal; and only ever on ordinary fight rooms
	local rooms, dealt, wrong = 0, 0, 0
	local kinds = {}
	local st = toFloor(5200)
	if st then
		local keep = st.Seed
		for seed = 1, 6 do
			for _, floor in { 2, 3, 6 } do
				local fd = FG:Build(floor, seed, Vector3.new(-30000, 200, -30000))
				st.Seed = seed
				RG:Assign(p, fd, floor)
				local first, n, used = {}, 0, {}
				for id, r in fd.rooms do
					first[id] = r.goal or ""
					local fight = (r.roomType == nil or r.roomType == "combat") and not r.isSpawn and not r.isExit
					if fight then rooms += 1 end
					if r.goal then
						n += 1
						dealt += 1
						kinds[r.goal] = (kinds[r.goal] or 0) + 1
						if not fight or used[r.goal] or floor < 3 then wrong += 1 end
						used[r.goal] = true
					end
				end
				if n > 2 then wrong += 1 end
				RG:Assign(p, fd, floor)
				for id, r in fd.rooms do if (r.goal or "") ~= first[id] then wrong += 1 end end
				fd.model:Destroy()
				task.wait()
			end
		end
		st.Seed = keep
		if wrong > 0 then bad += 1 end
		local s = {}
		for id, n in kinds do table.insert(s, id .. " " .. n) end
		log(("deal: %d goals in %d fight rooms (%s), %d wrong"):format(dealt, rooms, table.concat(s, ", "), wrong))
		RM:EndRun(p, "Quit")
	end
end
log(("%d FAILED"):format(bad))
log("ERRORS:\n" .. (#errors > 0 and table.concat(errors, "\n") or "none"))
workspace:SetAttribute("GoalsDone", true)
