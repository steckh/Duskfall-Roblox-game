-- Duskfall QA: the lit and the dark stair, dark floors, the party's vote and the
-- Pact "Snuffed" (Studio only; not part of the game). Solo: the vote is tried as a
-- plain function, with up to four voters.
--
-- Set the workspace attribute QAStore before Play, then put this in a Script in
-- ServerScriptService. StairCases "rules,floors,votes,loot,lit,dark,resume,snuffed,quit"
-- narrows it. Results: workspace attribute StairsLog (StairsDone at the end); the
-- last line is "ALL RIGHT" or "n BAD", and server errors are listed above it. Takes
-- some minutes (it builds about 70 floors). Leave the hero alone meanwhile.
--
-- Not covered, for want of a second real player: a vote through real stairs, its
-- panel, and a friend who leaves or falls in the middle of one. How dark it looks is
-- for eyes: walk a dark floor on normal and on low graphics.
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local SSS = game.ServerScriptService.Server
local RM, DS, ES = require(SSS.RunManager), require(SSS.DataService), require(SSS.EnemyService)
local FG, RC, DarkStair = require(SSS.FloorGenerator), require(SSS.RoomController), require(SSS.DarkStair)
local Shared = game.ReplicatedStorage.Shared
local Stairs, Gear, Pacts = require(Shared.Stairs), require(Shared.Gear), require(Shared.Pacts)
local GameConfig = require(Shared.GameConfig)
local CS = game:GetService("CollectionService")
local TUNE = Stairs.TUNE

local errors, seen = {}, {}
game:GetService("LogService").MessageOut:Connect(function(msg, kind)
	if msg:find("ContentId", 1, true) then return end -- (pictures of the tester's own avatar)
	if kind ~= Enum.MessageType.MessageError and kind ~= Enum.MessageType.MessageWarning then return end
	local key = msg:sub(1, 200)
	if not seen[key] then seen[key] = true; table.insert(errors, (kind == Enum.MessageType.MessageError and "E: " or "W: ") .. key) end
end)
local lines, bad = {}, 0
local function log(s) table.insert(lines, s); workspace:SetAttribute("StairsLog", table.concat(lines, "\n")) end
workspace:SetAttribute("StairsDone", nil)

local p = game.Players:GetPlayers()[1] or game.Players.PlayerAdded:Wait()
while not DS:Get(p) or not p.Character do task.wait(0.2) end
local prof = DS:Get(p)
prof.TutorialDone, prof.HeroPicked, prof.SeenIntro = true, true, true
prof.SavedRun = nil

local want = workspace:GetAttribute("StairCases")
local why: { string } = {}
local function check(fine: any, what: string) if not fine then table.insert(why, what) end end
local function near(a: number, b: number, slack: number): boolean return math.abs(a - b) <= slack end
local function untilTrue(secs: number, fn: () -> any): boolean
	local t = os.clock()
	while os.clock() - t < secs do
		if fn() then return true end
		task.wait(0.1)
	end
	return fn() and true or false
end
local function case(part: string, name: string, fn: () -> ())
	if want and not table.find(want:split(","), part) then return end
	why = {}
	local ok, err = pcall(fn)
	if not ok then table.insert(why, "TEST ERROR " .. tostring(err)) end
	if RM:GetRunState(p) then
		pcall(function() RM:EndRun(p, "Quit") end)
		task.wait(2)
	end
	if #why > 0 then bad += 1 end
	log(name .. ": " .. (#why == 0 and "ok" or "BAD: " .. table.concat(why, "; ")))
end

local function root(): BasePart return p.Character:FindFirstChild("HumanoidRootPart") end
local function tp(at: Vector3)
	root().AssemblyLinearVelocity = Vector3.zero
	root().CFrame = CFrame.new(at)
end
local function shield()
	if p.Character:FindFirstChild("QAShield") then return end
	local ff = Instance.new("ForceField")
	ff.Name = "QAShield"
	ff.Visible = false
	ff.Parent = p.Character
end
local function mine(): { Model }
	local out = {}
	for _, e in CS:GetTagged("Enemy") do
		if e:GetAttribute("RunOwnerUserId") == RM:RunId(p) then table.insert(out, e) end
	end
	return out
end
local function kill()
	for _, e in mine() do
		local h = e:FindFirstChildOfClass("Humanoid")
		if h and h.Health > 0 then h.Health = 0 end
	end
end
-- on `floor`, its rooms without goals
local function arrived(floor: number): any
	assert(untilTrue(25, function() local s = RM:GetRunState(p) return s and s.Floor == floor and s.Floor_ and not RM:IsMoving(p) end), "never came to floor " .. floor)
	task.wait(0.5)
	local st = RM:GetRunState(p)
	st.XPToNext = 1e9 -- no level, so no boon to pick: that would stop everything
	for _, r in st.Floor_.rooms do r.goal = nil end
	RM:FloorReady(p)
	shield()
	return st
end
local function toFloor(seed: number, floor: number, pacts: { string }?): any
	RM:StartRun(p, "Warrior", seed, pacts)
	local st = arrived(1)
	st.Floor = floor - 1
	RM:AdvanceFloor(p)
	return arrived(floor)
end
-- win every room but the exit, then that one too, unless told to leave it
local function winRooms(st: any, leaveExit: boolean?)
	local fd = st.Floor_
	local function win(r: any)
		if r.cleared then return end
		tp(r.center + Vector3.new(0, 5, 16))
		check(untilTrue(6, function() return r.entered end), "room " .. r.id .. " never began")
		check(untilTrue(30, function() kill() return r.cleared end), "room " .. r.id .. " is stuck")
	end
	for _ = 1, 2 do
		for _, r in fd.rooms do if not r.isExit then win(r) end end
	end
	if not leaveExit then win(fd.rooms[fd.exitRoomId]) end
end
local function exitOf(st: any): any return st.Floor_.rooms[st.Floor_.exitRoomId] end
local function seedWith(floor: number, offered: boolean): number
	for seed = 7001, 7400 do if Stairs.offered(floor, seed) == offered then return seed end end
	error("no such seed")
end

-- ===== rules, as plain functions ============================================

case("rules", "where stairs are offered", function()
	local may, n = 0, 0
	for seed = 1, 400 do
		local last = false
		for floor = 1, 60 do
			local now = Stairs.offered(floor, seed)
			check(now == Stairs.offered(floor, seed), "not the same twice")
			if now then
				check(floor >= 3, "offered on floor " .. floor)
				check(floor % 10 ~= 0 and (floor + 1) % 10 ~= 0, "to or from a rest floor: " .. floor)
				check(not GameConfig.IsBossFloor(floor + 1), "down to a boss: " .. floor)
				check(floor ~= GameConfig.FinalFloor, "on the final floor")
				check(not last, "two floors in a row: " .. floor)
				check(Stairs.canBeDark(floor + 1), "leads to a floor that is never dark: " .. floor)
			end
			if Stairs.mayOffer(floor) then
				may += 1
				if now then n += 1 end
			end
			last = now
		end
		if #why > 5 then break end
	end
	check(near(n / may, 0.4, 0.03), "not two in five")
	log(("  offered on %.1f%% of the floors that may have one"):format(n / may * 100))
	for _, floor in { 1, 2, 3, 5, 10, 15, 20, 25, 30 } do check(not Stairs.canBeDark(floor), "floor " .. floor .. " can be dark") end
	check(Stairs.gloom(false, false) == nil, "a lit floor is dimmed")
	check(Stairs.isDark({ Floor = 4, DarkFloor = 4 }) and not Stairs.isDark({ Floor = 5, DarkFloor = 4 }) and not Stairs.isDark({ Floor = 4 }), "isDark")
end)

case("votes", "the party's vote", function()
	local L, D = { pick = "lit" }, { pick = "dark" }
	local function none() return {} end
	local function down(pick: string?) return { pick = pick, downed = true } end
	local function is(name: string, voters: any, timeUp: boolean, wanted: string?)
		local got = Stairs.decide(voters, timeUp)
		check(got == wanted, ("%s: %s, not %s"):format(name, tostring(got), tostring(wanted)))
	end
	is("one, lit", { L }, false, "lit")
	is("one, dark", { D }, false, "dark")
	is("two agree", { D, D }, false, "dark")
	is("two, a tie", { L, D }, false, "lit")
	is("three, two for dark", { D, L, D }, false, "dark")
	is("three, one for dark", { D, L, L }, false, "lit")
	is("four, a tie", { D, D, L, L }, false, "lit")
	is("four, three for dark", { D, D, L, D }, false, "dark")
	is("still waiting", { D, D, none() }, false, nil)
	-- time runs out
	is("time, one of two chose dark", { D, none() }, true, "lit")
	is("time, two of three chose dark", { D, D, none() }, true, "dark")
	is("time, two of four chose dark", { D, D, none(), none() }, true, "lit")
	is("time, one of two chose lit", { L, none() }, true, "lit")
	-- somebody left: they are not in the list any more
	is("the last one waited for left", { D, D }, false, "dark")
	is("the lit voter left", { D }, false, "dark")
	is("the only voter left", { none(), none() }, false, nil)
	is("the only voter left, time up", { none(), none() }, true, nil)
	check(Stairs.isOff({ none(), none() }) and Stairs.isOff({}) and not Stairs.isOff({ D, none() }), "isOff")
	is("nobody left", {}, true, nil)
	-- somebody is down
	is("down before choosing", { D, down() }, false, "dark")
	is("down after choosing", { D, down("lit") }, false, "lit")
	is("down after choosing dark", { D, down("dark"), L }, false, "dark")
	is("the only voter is down", { down("dark"), none() }, false, nil)
	is("all down", { down("dark"), down() }, false, nil)
	-- somebody new, or back up, has to choose too
	is("back on their feet", { D, D, none() }, false, nil)
	local lit, dark, of = Stairs.tally({ D, L, none(), down(), down("dark") })
	check(lit == 1 and dark == 2 and of == 4, ("tally %d/%d/%d"):format(lit, dark, of))
end)

case("loot", "gear luck and Snuffed", function()
	local function ranks(luck: number?): (number, { number })
		local rng, sum, by = Random.new(5), 0, { 0, 0, 0, 0, 0 }
		for _ = 1, 20000 do
			local r = Gear.RANK[Gear.roll(rng, 7, nil, nil, luck).rarity]
			sum += r
			by[r] += 1
		end
		return sum / 20000, by
	end
	local lit, a = ranks(nil)
	local dark, b = ranks(TUNE.GearLuck)
	check(dark > lit + 0.2, "no luckier")
	log(("  floor 7 gear of 20000, common to legendary: lit %s, dark %s"):format(table.concat(a, " "), table.concat(b, " ")))
	for _ = 1, 200 do
		check(Gear.RANK[Gear.roll(Random.new(), 7, 3, nil, TUNE.GearLuck).rarity] >= 3, "below the least rarity")
	end
	local row = Pacts.ById.Snuffed
	check(row and row.Heat == 2, "no pact")
	local set, heat = Pacts.sanitize({ "Snuffed" })
	check(set.Snuffed and heat == 2, "not kept")
end)

-- ===== floors ===============================================================

case("floors", "a dark floor beside its lit self", function()
	local at = Vector3.new(-30000, 200, -30000)
	local function look(floor: number, seed: number, gloom: any): (string, any, number)
		local fd = FG:Build(floor, seed, at, gloom)
		local out = {}
		for id, r in fd.rooms do
			out[id] = ("%d %s %d %s %s %s"):format(id, tostring(r.center), r.size, r.roomType, tostring(r.isExit), tostring(r.isSpawn))
		end
		local light = 0
		for _, d in fd.model:GetDescendants() do if d:IsA("PointLight") then light += d.Brightness * d.Range end end
		fd.model:Destroy()
		task.wait()
		return table.concat(out, "\n"), fd, light
	end
	for _, floor in { 4, 7, 13, 27 } do
		for seed = 1, 4 do
			local name = (" (floor %d, seed %d)"):format(floor, seed)
			local lit, litFd, litLight = look(floor, seed, nil)
			local again = look(floor, seed, nil)
			local dark, darkFd, darkLight = look(floor, seed, Stairs.gloom(true, false))
			local dark2 = look(floor, seed, Stairs.gloom(true, false))
			check(lit == again, "a lit floor differs from itself" .. name)
			check(dark == dark2, "a dark floor differs from itself" .. name)
			check(dark:sub(1, #lit) == lit, "the lit floor's rooms changed" .. name)
			check(darkFd.roomCount == litFd.roomCount + TUNE.Treasure, "not one room more" .. name)
			local extra = darkFd.rooms[darkFd.roomCount]
			check(extra.roomType == "treasure" and not extra.isExit and #extra.doorways >= 1, "the extra room is no treasure room" .. name)
			local spawn = darkFd.rooms[darkFd.spawnRoomId]
			check(math.abs(extra.gridX - spawn.gridX) + math.abs(extra.gridY - spawn.gridY) > 1, "treasure beside the camp" .. name)
			for _, dw in extra.doorways do
				local back = false
				for _, other in darkFd.rooms[dw.toId].doorways do back = back or other.toId == extra.id end
				check(back, "a doorway into a wall" .. name)
			end
			check(darkLight < litLight * 0.8 and darkLight > 0, "the lamps are not dimmer" .. name)
		end
	end
	-- the archway: at the same place each time, and none where none belongs
	local yes, no = seedWith(6, true), seedWith(6, false)
	local spots = {}
	for i, seed in { yes, yes, no } do
		local fd = FG:Build(6, seed, at)
		DarkStair:Place(fd, 6, seed)
		local room = fd.rooms[fd.exitRoomId]
		spots[i] = room.darkStair and room.darkStair.at
		if spots[i] then
			check(near((spots[i] - room.exitDoor.Position).Magnitude, TUNE.Beside, 0.01), "not beside the lit stair")
			check(TUNE.Beside + 9 < room.size / 2, "in the wall")
			check(room.darkStair.model.Parent == nil, "seen before its room")
			room.darkStair.model:Destroy()
		end
		fd.model:Destroy()
	end
	check(spots[1] and spots[1] == spots[2] and spots[3] == nil, "wrong floors have the archway")
end)

-- ===== in the world =========================================================

case("lit", "taking the lit stair", function()
	local st = toFloor(seedWith(3, true), 3)
	local way = exitOf(st)
	check(way.darkStair and not way.darkStair.model.Parent, "no stair, or it shows too early")
	check(not Stairs.isDark(st), "floor 3 is dark")
	winRooms(st, true)
	-- the last fight ends right at the lit stair: no one is taken down unasked
	tp(way.exitDoor.Position)
	check(untilTrue(6, function() return way.entered end), "the exit room never began")
	check(way.darkStair.model.Parent == st.Floor_.model and not way.darkStair.open, "the shut archway does not show")
	tp(way.darkStair.at)
	task.wait(0.3)
	RC:HandleInteract(p)
	task.wait(1)
	check(st.Floor == 3, "the dark stair opened early")
	tp(way.exitDoor.Position)
	check(untilTrue(30, function() kill() return way.cleared end), "the exit room is stuck")
	task.wait(1.5)
	check(st.Floor == 3, "taken down without a choice")
	check(way.darkStair.open and way.darkStair.gate:FindFirstChild("StairSign"), "the archway did not open")
	-- walk off and come back: it takes the hero at once, as ever
	tp(way.exitDoor.Position + Vector3.new(0, 0, 25))
	task.wait(0.5)
	tp(way.exitDoor.Position)
	local four = arrived(4)
	check(not Stairs.isDark(four) and four.DarkFloor == nil and not RM:OnDarkFloor(p), "the lit stair led to a dark floor")
	check(exitOf(four).darkStair == nil, "two floors in a row")
end)

case("dark", "taking the dark stair", function()
	local seed = seedWith(3, true)
	local st = toFloor(seed, 3)
	winRooms(st)
	local way = exitOf(st)
	local gold = RM:GoldMult(p)
	tp(way.darkStair.at)
	task.wait(1)
	check(st.Floor == 3, "it took the hero without a press of Use")
	RC:HandleInteract(p)
	st = arrived(4)
	check(Stairs.isDark(st) and RM:OnDarkFloor(p), "the floor is not dark")
	check(near(RM:GoldMult(p), gold * TUNE.Gold, 1e-6), "gold")
	local treasure = st.Floor_.rooms[st.Floor_.roomCount]
	check(treasure.roomType == "treasure", "no treasure room")

	-- the same foe, dark and lit, and which throws make an elite
	local id, at = RM:RunId(p), st.Floor_.spawnCFrame.Position
	local function foe(roll: number?): (number, number, boolean)
		local dice = roll and { Float = function() return roll end, Int = function() return 0 end } or nil
		local e = ES:Spawn("Skeleton", at + Vector3.new(20, 0, 20), 4, id, { noElite = roll == nil, rng = dice })
		local h, d, elite = e:FindFirstChildOfClass("Humanoid").MaxHealth, e:GetAttribute("Damage"), e:GetAttribute("Elite") ~= nil
		e:Destroy()
		return h, d, elite
	end
	local chance = 0.03 + 4 * 0.008 -- (EnemyService, floor 4)
	local h, d = foe()
	local _, _, e1 = foe(chance * TUNE.Foes.Elite - 0.001)
	local _, _, e2 = foe(chance * TUNE.Foes.Elite + 0.001)
	st.DarkFloor = nil
	local h0, d0 = foe()
	local _, _, e3 = foe(chance - 0.001)
	local _, _, e4 = foe(chance + 0.001)
	st.DarkFloor = 4
	check(near(h / h0, TUNE.Foes.Health, 0.02), ("health x%.2f"):format(h / h0))
	check(near(d / d0, TUNE.Foes.Damage, 0.02), ("damage x%.2f"):format(d / d0))
	check(e1 and not e2 and e3 and not e4, "elite chance is not double")

	-- the whole floor can be won, treasure too, and the next one is lit
	winRooms(st)
	check(treasure.cleared, "the treasure room does not count as found")
	tp(exitOf(st).exitDoor.Position + Vector3.new(0, 0, 25))
	task.wait(0.4)
	tp(exitOf(st).exitDoor.Position)
	st = arrived(5)
	check(not Stairs.isDark(st) and not RM:OnDarkFloor(p), "the boss's floor is dark")
end)

case("resume", "leaving the game on a dark floor", function()
	local seed = seedWith(5, true)
	local st = toFloor(seed, 5)
	RC:Stop(p)
	RM:AdvanceFloor(p, nil, "dark")
	st = arrived(6)
	check(Stairs.isDark(st), "not dark to begin with")
	local rooms = st.Floor_.roomCount
	check(RM:SaveRunOnLeave(p), "not saved")
	task.wait(1)
	local saved = RM:GetSavedRun(p)
	check(saved and saved.Floor == 5 and saved.DarkFloor == 6, "saved wrong")
	RM:ResumeRun(p)
	st = arrived(6)
	check(Stairs.isDark(st) and st.Floor_.roomCount == rooms, "resumed on a lit floor")
	-- a save from before there were dark floors
	check(RM:SaveRunOnLeave(p), "not saved again")
	task.wait(1)
	RM:GetSavedRun(p).DarkFloor = nil
	RM:ResumeRun(p)
	st = arrived(6)
	check(not Stairs.isDark(st) and st.Floor_.roomCount == rooms - TUNE.Treasure, "an old save is dark")
	-- the dark never leads to a boss or a rest floor, whoever asks
	st.Floor = 9
	RC:Stop(p)
	RM:AdvanceFloor(p, nil, "dark")
	st = arrived(10)
	check(not Stairs.isDark(st), "a rest floor is dark")
end)

case("snuffed", "the Pact Snuffed", function()
	prof.BestFloor = math.max(prof.BestFloor or 0, Pacts.UNLOCK_FLOOR)
	local st = toFloor(7001, 4, { "Snuffed" })
	check(st.Pacts.Snuffed and st.Heat == 2, "the pact was not taken")
	check(not Stairs.isDark(st) and not RM:OnDarkFloor(p), "it counts as a dark floor")
	local g = Stairs.gloom(false, true)
	check(g and not g.dark and g.dim == TUNE.Look.SnuffedDim and g.reach == TUNE.Look.Small.Reach, "wrong light")
	local both = Stairs.gloom(true, true)
	check(both and both.dark and both.dim == 1 and both.reach == TUNE.Look.Small.Reach, "wrong light on a dark floor")
	local plain = FG:Build(4, 7001, Vector3.new(-30000, 200, -30000))
	check(plain.roomCount == st.Floor_.roomCount, "the floor has other rooms")
	plain.model:Destroy()
end)

case("quit", "a run ended on a dark floor", function()
	toFloor(seedWith(5, true), 5)
	RC:Stop(p)
	RM:AdvanceFloor(p, nil, "dark")
	local st = arrived(6)
	local model, id = st.Floor_.model, RM:RunId(p)
	-- in the middle of a fight
	for _, r in st.Floor_.rooms do
		if r.roomType == "combat" and not r.isSpawn and not r.isExit then tp(r.center + Vector3.new(0, 5, 16)) break end
	end
	task.wait(1.5)
	RM:EndRun(p, "Quit")
	task.wait(3)
	check(RM:GetRunState(p) == nil or not RM:GetRunState(p).Alive, "the run goes on")
	check(not RM:OnDarkFloor(p), "still on a dark floor")
	check(model.Parent == nil, "the floor is left")
	check(workspace:FindFirstChild("DarkStair", true) == nil, "an archway is left")
	for _, e in CS:GetTagged("Enemy") do
		if e:GetAttribute("RunOwnerUserId") == id then check(false, "foes are left") break end
	end
	-- and the next run starts lit
	st = toFloor(seedWith(3, false), 4)
	check(not Stairs.isDark(st) and st.DarkFloor == nil, "the next run is dark")
end)

prof.SavedRun = nil
if p.Character and p.Character:FindFirstChild("QAShield") then p.Character.QAShield:Destroy() end
log("ERRORS:\n" .. (#errors > 0 and table.concat(errors, "\n") or "none"))
log(bad == 0 and "ALL RIGHT" or bad .. " BAD")
workspace:SetAttribute("StairsDone", true)
