-- Duskfall QA: sleeping at the camp, monsters that come for sleepers, camp records
-- and raids on other camps (Studio only; not part of the game). Solo: the other
-- side of a live raid is a stand-in, a dummy with a run state of its own.
--
-- Set the workspace attribute QAStore before Play, then put this in a Script in
-- ServerScriptService. CampCases "rules,records,sleep,saved,live" narrows it.
-- Results: workspace attribute CampsLog (CampsDone at the end); the last line is
-- "ALL RIGHT" or "n BAD". Takes about six minutes. Leave the hero alone meanwhile:
-- walking wakes a sleeper.
--
-- Not covered, for want of a second real player: shots and swings through the
-- attack remote, both screens, the list of live camps, parties, and a rival who
-- leaves the game.
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local SSS = game.ServerScriptService.Server
local RM, DS, ES = require(SSS.RunManager), require(SSS.DataService), require(SSS.EnemyService)
local FG, RC = require(SSS.FloorGenerator), require(SSS.RoomController)
local CSV, CR = require(SSS.CampService), require(SSS.CampRaids)
local Combat = require(SSS.CombatService)
local Camps = require(game.ReplicatedStorage.Shared.Camps)
local GameConfig = require(game.ReplicatedStorage.Shared.GameConfig)
local CS = game:GetService("CollectionService")
local TUNE = Camps.TUNE

local errors, seen = {}, {}
game:GetService("LogService").MessageOut:Connect(function(msg, kind)
	if msg:find("ContentId", 1, true) then return end -- (pictures of the tester's own avatar)
	if kind ~= Enum.MessageType.MessageError and kind ~= Enum.MessageType.MessageWarning then return end
	local key = msg:sub(1, 200)
	if not seen[key] then seen[key] = true; table.insert(errors, (kind == Enum.MessageType.MessageError and "E: " or "W: ") .. key) end
end)
local lines, bad = {}, 0
local function log(s) table.insert(lines, s); workspace:SetAttribute("CampsLog", table.concat(lines, "\n")) end
workspace:SetAttribute("CampsDone", nil)

local p = game.Players:GetPlayers()[1] or game.Players.PlayerAdded:Wait()
while not DS:Get(p) or not p.Character do task.wait(0.2) end
local prof = DS:Get(p)
prof.TutorialDone, prof.HeroPicked, prof.SeenIntro = true, true, true
if type(prof.Settings) == "table" then prof.Settings.campRaids = nil end

local FLOOR = 6
local want = workspace:GetAttribute("CampCases")
local function wanted(part: string): boolean
	return not want or table.find(want:split(","), part) ~= nil
end

local why: { string } = {}
local function check(fine: any, what: string) if not fine then table.insert(why, what) end end
local function near(a: number, b: number, slack: number): boolean return math.abs(a - b) <= slack end
local function case(name: string, fn: () -> ())
	why = {}
	local ok, err = pcall(fn)
	if not ok then table.insert(why, "TEST ERROR " .. tostring(err)) end
	if #why > 0 then bad += 1 end
	log(name .. ": " .. (#why == 0 and "ok" or "BAD: " .. table.concat(why, "; ")))
end
local function untilTrue(secs: number, fn: () -> any): boolean
	local t = os.clock()
	while os.clock() - t < secs do
		if fn() then return true end
		task.wait(0.1)
	end
	return fn() and true or false
end

local function hum(): Humanoid return p.Character:FindFirstChildOfClass("Humanoid") end
local function root(): BasePart return p.Character:FindFirstChild("HumanoidRootPart") end
local function shield(on: boolean)
	local ff = p.Character:FindFirstChild("QAShield")
	if on and not ff then
		ff = Instance.new("ForceField")
		ff.Name = "QAShield"
		ff.Visible = false
		ff.Parent = p.Character
	elseif not on and ff then
		ff:Destroy()
	end
end
local function tp(at: Vector3)
	root().AssemblyLinearVelocity = Vector3.zero
	root().CFrame = CFrame.new(at)
end
local function mine(): { Model }
	local out = {}
	for _, e in CS:GetTagged("Enemy") do
		local h = e:FindFirstChildOfClass("Humanoid")
		if e:GetAttribute("RunOwnerUserId") == RM:RunId(p) and h and h.Health > 0 then table.insert(out, e) end
	end
	return out
end
local function kill()
	for _, e in mine() do e:FindFirstChildOfClass("Humanoid").Health = 0 end
end
-- a run on `floor`, its rooms without goals, standing by the fire
local function toFloor(seed: number, floor: number): any
	RM:StartRun(p, "Warrior", seed)
	assert(untilTrue(15, function() local s = RM:GetRunState(p) return s and s.Floor_ end), "no run")
	task.wait(1)
	local st = RM:GetRunState(p)
	st.XPToNext = 1e9 -- no level, so no boon to pick: that would stop the clocks
	st.Floor = floor - 1
	RM:AdvanceFloor(p)
	assert(untilTrue(20, function() return st.Floor == floor and st.Floor_ end), "no floor")
	task.wait(1.5)
	for _, r in st.Floor_.rooms do r.goal = nil end
	RM:FloorReady(p)
	shield(true)
	return st
end
local function fireOf(st: any): Vector3 return st.Floor_.rooms[st.Floor_.spawnRoomId].camp.fire end
local function toFire(st: any) tp(fireOf(st) + Vector3.new(-6, 4, 0)) task.wait(0.4) end
local function quit()
	pcall(function() RM:EndRun(p, "Quit") end)
	task.wait(2)
end

local function freePlot(): number
	local n = RM:TakePlot()
	RM:GivePlot(n)
	return n
end
-- nothing of a sleep or a raid is left anywhere
local function clean(st: any?, plot: number?)
	local n, m = CSV:Counts()
	check(n == 0 and m == 0, ("%d sleeps and %d raids still run"):format(n, m))
	check(CR:Count() == 0 and CR:Of(p) == nil, "a raid is left")
	for _, name in { "Campsite", "WayBack" } do check(workspace:FindFirstChild(name) == nil, name .. " left in the world") end
	if plot then check(freePlot() == plot, "a plot was not given back") end
	if st then
		check(st.Alive and RM:GetRunState(p) == st, "the run is over")
		check(not st.Downed and not st._knockedOut, "still down")
		check(untilTrue(8, function() return not root().Anchored end), "still held")
		check(#mine() == 0, #mine() .. " foes left")
		check(not RC:FightOn(p), "a fight is still on")
		check((root().Position - fireOf(st)).Magnitude < 120, "not at home")
	end
end
-- every room of the floor can still be won, and then the way down opens
local function playOn(st: any)
	local fd = st.Floor_
	for _ = 1, 3 do
		for _, r in fd.rooms do
			if r.cleared then continue end
			tp(r.center + Vector3.new(0, 5, 12))
			check(untilTrue(6, function() return r.entered end), "room " .. r.id .. " never began")
			check(untilTrue(25, function() kill() return r.cleared end), "room " .. r.id .. " is stuck")
		end
	end
	local door = fd.rooms[fd.exitRoomId].exitDoor
	check(untilTrue(3, function() return door.Material == Enum.Material.Neon end), "the way down is shut")
end
local function hurtTo(frac: number) hum().Health = hum().MaxHealth * frac end

-- ===== rules, as plain functions =====
if wanted("rules") then
	case("chance of monsters", function()
		check(near(Camps.raidChance(2, 1), 0.25, 1e-6) and near(Camps.raidChance(5, 1), 0.25, 1e-6), "early")
		check(near(Camps.raidChance(20, 1), 0.5, 1e-6) and near(Camps.raidChance(80, 1), 0.5, 1e-6), "deep")
		check(near(Camps.raidChance(5, 4), 0.55, 1e-6), "party of four")
		for floor = 2, 60 do
			local a, b = Camps.waves(floor)
			check(a >= 1 and b >= 1 and a + b <= TUNE.Monsters.Most, "waves on floor " .. floor)
		end
	end)
	case("hits between heroes", function()
		for _, t in { 0.22, 0.3, 0.5, 0.8, 1.2, 1.6 } do
			for _, edge in { -30, 0, 30 } do
				-- the first blow lands at once, so n blows take n-1 pauses
				local time = (math.ceil(1 / Camps.hitShare(t, edge, 0) - 1e-9) - 1) * t
				check(time >= 8.5 and time <= 12, ("%.2f s weapon, gear %d: %.1f s"):format(t, edge, time))
			end
			check(near(Camps.hitShare(t, 30, 0) / Camps.hitShare(t, 0, 0), 1 + TUNE.Live.Edge, 1e-6) and TUNE.Live.Edge <= 0.15, "gear counts too much")
		end
	end)
	case("gold and health", function()
		local taken, total = Camps.loot({ 100, 50, 0 }, 6)
		check(taken[1] == 10 and taken[2] == 5 and taken[3] == 0 and total == 15, "a tenth")
		local _, most = Camps.loot({ 90000, 90000 }, 6)
		check(most <= 78 and most >= 76, "cap: " .. most)
		local parts = Camps.split(11, 3)
		check(parts[1] + parts[2] + parts[3] == 11 and #parts == 3, "shares")
		check(Camps.healthAfter(true, true, 1, 100, 100) == 35, "a fallen raider")
		check(Camps.healthAfter(true, true, 1, 20, 100) == 20, "a raid heals")
		check(Camps.healthAfter(true, false, 60, 100, 100) == 60, "a raider's wounds")
		check(Camps.healthAfter(false, true, 1, 80, 100) == 80 and Camps.healthAfter(false, false, 90, 80, 100) == 90, "a defender")
		check(Camps.riseHealth(80, 100) == 40, "getting up")
		check(Camps.heldEchoes(3, 0) == 24 and Camps.heldEchoes(9, 0) == 40 and Camps.heldEchoes(2, 40) == 0, "Echoes")
	end)
	case("how a raid ends", function()
		local s = { left = 60, ember = 0, taken = false }
		local v = { live = true, raiders = 1, foes = 1, atFire = true, home = false }
		check(Camps.advance(s, v, 7.9) == nil and not s.taken, "too soon")
		check(Camps.advance(s, v, 0.2) == nil and s.taken, "not taken")
		v.home = true
		check(Camps.advance(s, v, 0.2) == "won", "not won")
		check(Camps.advance({ left = 60, ember = 0, taken = false }, { live = true, raiders = 1, foes = 0, atFire = false, home = true }, 1) == nil, "won with nothing")
		check(Camps.advance({ left = 60, ember = 0, taken = false }, { live = false, raiders = 1, foes = 0, atFire = false, home = false }, 1) == "won", "guards beaten")
		check(Camps.advance(s, { live = true, raiders = 0, foes = 1, atFire = false, home = false }, 1) == "held", "all down")
		check(Camps.advance({ left = 0.5, ember = 0, taken = false }, { live = true, raiders = 1, foes = 1, atFire = false, home = false }, 1) == "time", "time")
		local fire = Vector3.new(0, 0, 0)
		local free, blocked = Camps.reach({ Vector3.new(3, 0, 0) }, { Vector3.new(20, 0, 0) }, fire)
		check(free and not blocked, "free")
		free, blocked = Camps.reach({ Vector3.new(3, 0, 0) }, { Vector3.new(6, 0, 0) }, fire)
		check(not free and blocked, "a foe is near")
		free = Camps.reach({ Vector3.new(30, 0, 0) }, {}, fire)
		check(not free, "too far")
	end)
	case("who may raid whom", function()
		check(Camps.whyNoRaid({ floor = 4, leads = true }) == nil, "floor 4")
		for _, s in { { floor = 3, leads = true }, { floor = 5, leads = false }, { floor = 5, leads = true, daily = true }, { floor = 5, leads = true, raided = true },
			{ floor = 5, leads = true, fight = true }, { floor = 5, leads = true, down = true }, { floor = 5, leads = true, asleep = true }, { floor = 5, leads = true, busy = true } } do
			check(Camps.whyNoRaid(s :: any) ~= nil, "let through")
		end
		check(Camps.canRaidLive({ floor = 10, on = true, since = 1e9 }, 6), "4 floors apart")
		for _, t in { { floor = 13, on = true, since = 1e9 }, { floor = 3, on = true, since = 1e9 }, { floor = 6, on = false, since = 1e9 },
			{ floor = 6, on = true, since = 60 }, { floor = 6, on = true, since = 1e9, fight = true }, { floor = 6, on = true, since = 1e9, away = true } } do
			check(not Camps.canRaidLive(t :: any, 6), "let through (live)")
		end
	end)
end

-- ===== records =====
local now = os.time()
local function raw(id: number, floor: number, at: number?): any
	return { id = id, name = "Hero " .. id, class = "Mage", weapon = "Sword", look = "", gear = "", floor = floor, power = 9, at = at or now }
end
if wanted("records") then
	case("bad records", function()
		for i, r in { 5, "x", {}, { id = 1 }, { id = 1, class = "Nobody", floor = 9 }, raw(0, 9), raw(1.5, 9), raw(0 / 0, 9), raw(1, 3), raw(1, 0 / 0) } :: { any } do
			check(Camps.clean(r, now) == nil, "record " .. i .. " was let in")
		end
		check(Camps.clean(nil, now) == nil, "nil was let in")
		local wild = raw(7, 9, now + 9e6)
		wild.name, wild.power, wild.weapon, wild.gear = "<b>" .. ("x"):rep(90) .. "\n", 1e9, "Nonsense", ("g"):rep(5000)
		local r = Camps.clean(wild, now)
		check(r and not r.name:find("[<>%c]") and #r.name <= 20 and r.power == 30 and #r.gear <= 300 and r.at <= now, "not clamped")
		check(Camps.cleanName(5) == "A hero" and Camps.cleanName("  \n ") == "A hero" and Camps.cleanName("\255\254") == "A hero", "names")
	end)
	case("the lists", function()
		local old = {}
		for i = 1, 60 do old[i] = raw(i, 5, now - i) end
		old[61], old[62] = "junk", raw(500, 5, now - 40 * 86400)
		local list = Camps.merge(old, { raw(3, 6, now) }, now)
		check(#list == TUNE.Records.PerBand, #list .. " kept")
		check(list[1].id == 3 and list[1].floor == 6, "the newest isn't first")
		local ids = {}
		for _, r in list do
			check(not ids[r.id], "twice")
			ids[r.id] = true
		end
		check(not ids[500], "too old")
		check(#Camps.merge("junk", {}, now) == 0 and #Camps.merge(nil, {}, now) == 0, "junk list")
		check(#Camps.merge({ raw(9, 5) }, {}, now, { [9] = true }) == 0, "not forgotten")
		for floor = 4, 200 do check(#Camps.bandsNear(floor) <= 3, "lists read on floor " .. floor) end
	end)
	case("which camps are offered", function()
		local all = { raw(1, 6), raw(2, 6), raw(3, 20), raw(4, 9), raw(5, 7), raw(6, 40) }
		local got = Camps.pick(all :: any, { floor = 6, now = now, want = 3, never = { [1] = true }, friends = { [4] = true }, payback = 6 })
		check(#got == 3 and got[1].id == 6 and got[2].id == 4 and got[3].id == 2, "order")
	end)
	case("what an owner is told", function()
		local keep = { prof.CampDay, prof.CampPayback }
		prof.CampDay = nil
		local before = prof.Echoes
		local text = CSV:Deliver(p, { "junk", { id = 1, by = "<b>Rude</b>", held = true, at = now } })
		check(text and text:find("held") and not text:find("<b>Rude</b></b>"), tostring(text))
		check(prof.Echoes == before + TUNE.Records.HeldEchoes, ("Echoes went from %s to %s"):format(tostring(before), tostring(prof.Echoes)))
		check(prof.CampPayback and prof.CampPayback.id == 1, "payback")
		for _ = 1, 9 do CSV:Deliver(p, { { id = 1, by = "R", held = true, at = now } }) end
		check(prof.Echoes == before + TUNE.Records.EchoesPerDay, "the day's cap")
		check(CSV:Deliver(p, {}) == nil and CSV:Deliver(p, 7) == nil, "nothing to tell")
		prof.Echoes = before
		prof.CampDay, prof.CampPayback = keep[1], keep[2]
	end)
	case("the switch and the store", function()
		local st = toFloor(7001, FLOOR)
		local set = prof.Settings
		prof.Settings = { campRaids = false }
		check(CSV:RecordOf(p) == nil, "kept although switched off")
		prof.Settings = set
		local rec = CSV:RecordOf(p)
		check(rec and rec.floor == FLOOR and rec.id == p.UserId and rec.class == "Warrior", "no record")
		CSV:Record(p)
		task.wait(8)
		local ok, own, list = pcall(function()
			local s = game:GetService("DataStoreService"):GetDataStore(GameConfig.StorePrefix .. "Camps_v1")
			return s:GetAsync("u_" .. p.UserId), s:GetAsync("i_" .. Camps.band(FLOOR))
		end)
		if ok then
			-- (the floor before was recorded on the way down, less than a minute ago)
			check(own and own.floor >= FLOOR - 1, "own camp not in the store")
			check(type(list) == "table" and #list >= 1 and #list <= TUNE.Records.PerBand, "not in the list")
		else
			log("  note: no DataStore here, so saving wasn't checked")
		end
		local found = CSV:SavedCamps(p, { p }, FLOOR, 3)
		for _, r in found do check(r.id ~= p.UserId, "offered their own camp") end
		check(st.Alive, "the run")
	end)
	quit()
end

-- ===== sleep =====
local realRoll = CSV.Roll
if wanted("sleep") then
	case("sleep, nobody comes", function()
		CSV.Roll = function() return 0.999 end
		local st = toFloor(7101, FLOOR)
		hurtTo(0.3)
		CSV:HandleAction(p, "sleep")
		check(CSV:Counts() == 0, "asleep from across the room")
		toFire(st)
		CSV:HandleAction(p, "sleep")
		check(CSV:Counts() == 1 and root().Anchored, "never lay down")
		task.wait(3)
		check(hum().Health > hum().MaxHealth * 0.35 and hum().Health < hum().MaxHealth * 0.6, "not a steady heal")
		check(untilTrue(12, function() return CSV:Counts() == 0 end), "never woke")
		check(near(hum().Health / hum().MaxHealth, 0.7, 0.04), ("woke with %d%%"):format(hum().Health / hum().MaxHealth * 100))
		clean(st)
		hurtTo(0.3)
		toFire(st)
		CSV:HandleAction(p, "sleep")
		check(CSV:Counts() == 0, "slept twice on a floor")
		playOn(st)
		RM:AdvanceFloor(p)
		check(untilTrue(20, function() return st.Floor == FLOOR + 1 and st.Floor_ end), "the way down leads nowhere")
	end)
	quit()
	case("up early", function()
		local st = toFloor(7102, FLOOR)
		hurtTo(0.3)
		toFire(st)
		CSV:HandleAction(p, "sleep")
		task.wait(5)
		CSV:HandleAction(p, "wake")
		check(CSV:Counts() == 0, "still asleep")
		local h = hum().Health / hum().MaxHealth
		check(h > 0.42 and h < 0.58, ("got up with %d%%"):format(h * 100))
		clean(st)
		toFire(st)
		CSV:HandleAction(p, "sleep")
		check(CSV:Counts() == 0, "slept twice on a floor")
	end)
	quit()
	case("monsters come, and are beaten", function()
		CSV.Roll = function() return 0 end
		local st = toFloor(7103, FLOOR)
		local room = st.Floor_.rooms[st.Floor_.spawnRoomId]
		hurtTo(0.3)
		toFire(st)
		CSV:HandleAction(p, "sleep")
		check(untilTrue(11, function() local _, m = CSV:Counts() return m == 1 end), "nobody came")
		check(not root().Anchored and Combat.Untouchable(p), "not awake and safe for a moment")
		check(#room.barriers > 0 and not room.cleared and RC:FightOn(p), "not shut in")
		CSV:HandleAction(p, "sleep")
		check(CSV:Counts() == 0, "asleep in a fight")
		check(untilTrue(5, function() return #mine() > 0 end), "no foes")
		for _, e in mine() do check(e:GetAttribute("RoomId") == room.id, "a foe of no room") end
		check(#mine() <= TUNE.Monsters.Alive, "too many at once")
		local gold = st.Gold
		check(untilTrue(45, function() kill() local _, m = CSV:Counts() return m == 0 end), "never ended")
		check(untilTrue(5, function() return room.cleared and #room.barriers == 0 end), "gates still shut")
		check(untilTrue(6, function() return st.Gold >= gold + Camps.purse(TUNE.Monsters, FLOOR) end), "no gold")
		clean(st)
		-- the sleep may be finished, and nobody comes again
		hurtTo(0.3)
		toFire(st)
		CSV:HandleAction(p, "sleep")
		check(CSV:Counts() == 1, "can't finish the sleep")
		check(untilTrue(12, function() return CSV:Counts() == 0 end), "never woke")
		local _, m = CSV:Counts()
		check(m == 0, "a second raid")
		clean(st)
		playOn(st)
	end)
	quit()
	case("monsters come, and time runs out", function()
		local st = toFloor(7104, FLOOR)
		local room = st.Floor_.rooms[st.Floor_.spawnRoomId]
		hurtTo(0.3)
		toFire(st)
		CSV:HandleAction(p, "sleep")
		check(untilTrue(11, function() local _, m = CSV:Counts() return m == 1 end), "nobody came")
		untilTrue(5, function() return #mine() > 0 end)
		local hard = TUNE.Monsters.Hard
		TUNE.Monsters.Hard = 0.1
		check(untilTrue(4, function() local _, m = CSV:Counts() return m == 0 end), "no end to it")
		TUNE.Monsters.Hard = hard
		task.wait(1.5)
		check(room.cleared and #room.barriers == 0, "gates still shut")
		clean(st)
		playOn(st)
	end)
	quit()
	case("the run ends asleep, and in the fight", function()
		local st = toFloor(7105, FLOOR)
		hurtTo(0.3)
		toFire(st)
		CSV:HandleAction(p, "sleep")
		task.wait(1)
		quit()
		clean()
		st = toFloor(7106, FLOOR)
		hurtTo(0.3)
		toFire(st)
		CSV:HandleAction(p, "sleep")
		check(untilTrue(11, function() local _, m = CSV:Counts() return m == 1 end), "nobody came")
		task.wait(2.5)
		quit()
		clean()
		task.wait(1)
		for _, e in CS:GetTagged("Enemy") do check(e:GetAttribute("RunOwnerUserId") ~= p.UserId, "a foe outlived the run") end
	end)
	quit()
	CSV.Roll = realRoll
end

-- ===== a saved camp =====
local other = Camps.clean(raw(424242, FLOOR + 1), now) :: any
local function feathers(): number return prof.Store and prof.Store.Feathers or 0 end
local function setOut(seed: number): (any, any, number)
	local st = toFloor(seed, FLOOR)
	hurtTo(0.8)
	local plot = freePlot()
	toFire(st)
	assert(CR:RaidSaved(p, other), "never set out")
	local r = CR:Of(p)
	assert(r, "no raid")
	check(workspace:FindFirstChild("Campsite") ~= nil and #mine() >= 2, "no camp or no guards")
	check((root().Position - r.way).Magnitude < 8, "not at the way in")
	untilTrue(8, function() return r.grace <= 0 and not root().Anchored end)
	check(not root().Anchored, "still held")
	return st, r, plot
end
-- the guards stand far off and do nothing
local function park(r: any)
	for i, e in mine() do
		e:SetAttribute("StunnedUntil", os.clock() + 600)
		e:PivotTo(CFrame.new(r.site.center + Vector3.new(-34, 6, -20 + i * 5)))
		e.PrimaryPart.Anchored = true
	end
end
if wanted("saved") then
	case("a saved camp, with the ember", function()
		local st, r, plot = setOut(7201)
		park(r)
		local guard = mine()[1]
		tp(r.fire + Vector3.new(4, 4, 0))
		guard:PivotTo(CFrame.new(r.fire + Vector3.new(4, 4, 3)))
		task.wait(1)
		check(r.state.ember < 0.5, "taken under a guard's nose")
		park(r)
		check(untilTrue(12, function() return r.state.taken end), "ember never taken")
		check(CR:Of(p) == r, "won before the way out")
		local gold, health = st.Gold, hum().Health
		tp(r.way + Vector3.new(0, 4, 0))
		check(untilTrue(3, function() return CR:Of(p) == nil end), "not won")
		check(st.Gold >= gold + Camps.purse(TUNE.Saved, r.level), "no gold")
		check(near(hum().Health, health, hum().MaxHealth * 0.05), "health changed")
		task.wait(1)
		clean(st, plot)
		check(CR:WhyNot(p) ~= nil, "a second raid on this floor")
		playOn(st)
	end)
	quit()
	case("a saved camp, every guard beaten", function()
		local st, r, plot = setOut(7202)
		check(untilTrue(15, function() kill() return CR:Of(p) == nil end), "not won")
		task.wait(1)
		clean(st, plot)
		check(r.level >= FLOOR, "its floor")
	end)
	quit()
	case("a saved camp, fallen", function()
		local st, r, plot = setOut(7203)
		park(r)
		shield(false)
		local gold, had = st.Gold, feathers()
		untilTrue(4, function() return not Combat.Untouchable(p) end)
		hum().Health = 2
		st.Modifiers.DodgeChance = 0 -- (a lucky dodge would spoil it)
		Combat:ApplyDamageToPlayer(p, 500)
		check(untilTrue(3, function() return CR:Of(p) == nil end), "the raid goes on")
		shield(true)
		check(near(hum().Health / hum().MaxHealth, TUNE.Raid.Beaten, 0.03), ("home with %d%%"):format(hum().Health / hum().MaxHealth * 100))
		check(st.Gold == gold, "gold changed")
		check(feathers() == had and not st.FeatherUsed and not st.ReviveOffered and not st.LastStandUsed, "it cost a life")
		check(p:GetAttribute("Downed") == nil, "marked as down")
		task.wait(1)
		clean(st, plot)
		playOn(st)
	end)
	quit()
	case("a saved camp, too slow", function()
		local st, r, plot = setOut(7204)
		park(r)
		local gold = st.Gold
		r.state.left = 0.5
		check(untilTrue(4, function() return CR:Of(p) == nil end), "no end to it")
		check(st.Gold == gold and near(hum().Health / hum().MaxHealth, 0.8, 0.05), "gold or health changed")
		task.wait(1)
		clean(st, plot)
	end)
	quit()
	case("a saved camp, and the run ends", function()
		local _, _, plot = setOut(7205)
		quit()
		clean()
		check(freePlot() <= plot, "a plot was not given back") -- (the run's own plot is free now too)
		task.wait(1)
		for _, e in CS:GetTagged("Enemy") do check(e:GetAttribute("RunOwnerUserId") ~= p.UserId, "a guard outlived the run") end
	end)
	quit()
	case("a saved camp, and the floor changes", function()
		local st, _, plot = setOut(7206)
		RM:AdvanceFloor(p)
		check(untilTrue(20, function() return st.Floor == FLOOR + 1 and st.Floor_ end), "no new floor")
		task.wait(2)
		RM:FloorReady(p)
		clean(st, plot)
		check(CR:WhyNot(p) == nil, "can't raid on the new floor: " .. tostring(CR:WhyNot(p)))
	end)
	quit()
end

-- ===== a live raid, against a stand-in =====
if wanted("live") then
	local function dummy(at: Vector3, rs: any, raider: boolean): any
		local m = Instance.new("Model")
		m.Name = "Stand-in"
		local body = Instance.new("Part")
		body.Name = "HumanoidRootPart"
		body.Size = Vector3.new(2, 2, 1)
		body.Anchored = true
		body.CanCollide = false
		body.CanQuery = false
		body.CFrame = CFrame.new(at)
		body.Parent = m
		local h = Instance.new("Humanoid")
		h.RequiresNeck = false
		h.EvaluateStateMachine = false
		h.MaxHealth = 200
		h.Health = 160
		h.Parent = m
		m.PrimaryPart = body
		m.Parent = workspace
		return CR.StandIn(m, rs, raider, 5)
	end
	local far = nil
	local function theirCamp(): any
		far = far or FG:Build(FLOOR, 77, Vector3.new(-30000, 200, -30000))
		return far.rooms[far.spawnRoomId]
	end
	local function hits(r: any, a: any, b: any, most: number): number
		local n = 0
		for _ = 1, most do
			if b.out then break end
			a.hits[b] = nil -- (as if its pause had passed)
			if CR.Land(r, a, b) then n += 1 else task.wait(0.1) end
		end
		return n
	end
	local function attack(seed: number): (any, any, any, any)
		local st = toFloor(seed, FLOOR)
		hurtTo(0.8)
		local room = theirCamp()
		local them = dummy(room.camp.fire + Vector3.new(5, 3, 0), { Floor = FLOOR, Gold = 5000, Alive = true }, false)
		local me = CR.NewHero(p, true)
		local r = CR:StartLive({ me }, { them }, room, FLOOR, p)
		untilTrue(8, function() return r.grace <= 0 and not root().Anchored end)
		return st, r, me, them
	end

	case("raiding a live camp", function()
		local st, r, me, them = attack(7301)
		me.interval = 0.5
		local n = hits(r, me, them, 60)
		check(them.out and n * 0.5 >= 6.5 and n * 0.5 <= 11.5, ("80%% of a hero took %d blows of 0.5 s"):format(n))
		check(not CR.Land(r, me, them), "hit a hero who is down")
		check(untilTrue(8, function() return not them.out end), "never got up")
		them.body.PrimaryPart.Anchored = true -- (it would fall through the ground)
		local h = them.body:FindFirstChildOfClass("Humanoid")
		check(near(h.Health, 80, 1), "got up with " .. h.Health)
		them.body:PivotTo(CFrame.new(r.fire + Vector3.new(0, 3, -30)))
		tp(r.fire + Vector3.new(3, 4, 0))
		check(untilTrue(12, function() return r.state.taken end), "ember never taken")
		local gold = st.Gold
		tp(r.way + Vector3.new(0, 4, 0))
		check(untilTrue(3, function() return CR:Of(p) == nil end), "not won")
		local cap = TUNE.Live.Cap + TUNE.Live.CapPerFloor * FLOOR
		check(st.Gold == gold + cap and them.rs.Gold == 5000 - cap, ("gold %d and %d"):format(st.Gold - gold, them.rs.Gold))
		check(h.Health == 160 and not them.rs.Downed, "the defender's health was not given back")
		them.body:Destroy()
		task.wait(1)
		clean(st)
		playOn(st)
	end)
	quit()
	case("knocked out in a live raid", function()
		local st, r, me, them = attack(7302)
		shield(false)
		untilTrue(4, function() return not Combat.Untouchable(p) end)
		local had = feathers()
		hits(r, them, me, 80)
		shield(true)
		check(untilTrue(2, function() return CR:Of(p) == nil end), "the raid goes on")
		check(near(hum().Health / hum().MaxHealth, TUNE.Raid.Beaten, 0.03), "home with the wrong health")
		check(them.rs.Gold == 5000 + TUNE.Live.HoldGold + TUNE.Live.HoldGoldPerFloor * FLOOR, "no thanks for the defender")
		check(feathers() == had and not st.ReviveOffered, "it cost a life")
		them.body:Destroy()
		task.wait(1)
		clean(st)
	end)
	quit()
	case("a live raid, and the run ends", function()
		local _, _, _, them = attack(7303)
		quit()
		clean()
		check(not them.rs.Downed, "the other side is still down")
		them.body:Destroy()
	end)
	quit()

	local function defend(seed: number): (any, any, any, any)
		local st = toFloor(seed, FLOOR)
		hurtTo(0.8)
		toFire(st)
		local room = st.Floor_.rooms[st.Floor_.spawnRoomId]
		local them = dummy(room.center, { Floor = FLOOR, Gold = 100, Alive = true }, true)
		local me = CR.NewHero(p, false)
		local r = CR:StartLive({ them }, { me }, room, FLOOR, nil)
		untilTrue(6, function() return r.grace <= 0 end)
		return st, r, me, them
	end
	case("a camp is held", function()
		local st, r, me, them = defend(7304)
		check((r.way - r.fire).Magnitude >= 20, "the raiders come in at the fire")
		-- down and up again
		shield(false)
		untilTrue(4, function() return not Combat.Untouchable(p) end)
		hits(r, them, me, 80)
		check(me.out and root().Anchored, "never fell")
		check(untilTrue(8, function() return not me.out and not root().Anchored end), "never got up")
		check(near(hum().Health / hum().MaxHealth, 0.4, 0.03), "got up with the wrong health")
		shield(true)
		tp(st.Floor_.rooms[st.Floor_.spawnRoomId].center + Vector3.new(-32, 5, -30))
		task.wait(0.3)
		if (root().Position - r.fire).Magnitude > 40 then
			CR:Defend(p)
			check((root().Position - r.fire).Magnitude < 15, "Defend leads elsewhere")
		end
		local gold = st.Gold
		r.state.left = 0.5
		check(untilTrue(4, function() return CR:Of(p) == nil end), "no end to it")
		check(st.Gold == gold + TUNE.Live.HoldGold + TUNE.Live.HoldGoldPerFloor * FLOOR, "no gold for holding")
		check(near(hum().Health / hum().MaxHealth, 0.8, 0.03), "health was not given back")
		them.body:Destroy()
		task.wait(1)
		clean(st)
		playOn(st)
	end)
	quit()
	case("a fight begins during a live raid", function()
		local st, r, _, them = defend(7305)
		local gold = st.Gold
		for _, room in st.Floor_.rooms do
			if not room.isSpawn and not room.isExit and (room.roomType == nil or room.roomType == "combat") then
				tp(room.center + Vector3.new(0, 5, 12))
				break
			end
		end
		task.wait(2)
		check(not RC:FightOn(p), "a new fight opened during the raid")
		check(CR:Of(p) ~= nil, "walking off ended the raid")
		local home = st.Floor_.rooms[st.Floor_.spawnRoomId]
		tp(home.camp.fire + Vector3.new(-6, 4, 0))
		check(RC:StartCampFight(p, home), "no fight to try")
		check(untilTrue(3, function() return CR:Of(p) == nil and CR:Count() == 0 end), "the raid goes on")
		RC:GoalOver(p, home)
		check(st.Gold == gold and them.rs.Gold == 100, "gold changed hands")
		them.body:Destroy()
		check(untilTrue(25, function() kill() return not RC:FightOn(p) end), "the fight is stuck")
		task.wait(1)
		clean()
		playOn(st)
	end)
	quit()
	case("a live raid, and the floor changes", function()
		local st, _, _, them = defend(7306)
		RM:AdvanceFloor(p)
		check(untilTrue(20, function() return st.Floor == FLOOR + 1 and st.Floor_ end), "no new floor")
		task.wait(2)
		RM:FloorReady(p)
		them.body:Destroy()
		clean(st)
	end)
	quit()
	if far then far.model:Destroy() end
end

ES:SetOwnerFrozen(p.UserId, false)
log("ERRORS:\n" .. (#errors > 0 and table.concat(errors, "\n") or "none"))
log(bad == 0 and "ALL RIGHT" or bad .. " BAD")
workspace:SetAttribute("CampsDone", true)
