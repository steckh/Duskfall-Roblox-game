-- Duskfall QA soak test (Studio only; not part of the game).
-- Drives real runs on the server: visits every room of every floor, kills the
-- enemies, uses each special room (shop, treasure, altar, shrines, trial),
-- takes the exit, and ends the run. On odd floors it clears the exit room first
-- and tries to leave: the door must hold until every room is clear. Reports progress, instance counts (to spot
-- leaks) and every server error or warning.
--
-- Use: paste into a Script in ServerScriptService, press Play, and read the
-- workspace attribute "SoakLog" (it ends with ERRORS). Delete the Script
-- before saving or publishing. Set the workspace attribute QAStore first, so the
-- run is saved under a test name and never on a real profile. The hero gets an invisible ForceField, and
-- the test unlocks the free classes on the temporary Studio profile only.

-- QA soak: drives real runs through rooms, specials, bosses and descents.
-- Reports to workspace attributes "SoakLog" (progress) and "SoakDone".
local SSS = game.ServerScriptService.Server
local RM = require(SSS.RunManager)
local RC = require(SSS.RoomController)
local DS = require(SSS.DataService)
local CS = game:GetService("CollectionService")
local LogService = game:GetService("LogService")

local CLASSES = { "Warrior", "Mage", "Ranger", "Assassin", "Lamplighter", "Hollow", "Frostweaver", "Berserker", "Reaper", "Tempest" }
local FLOORS = 3
-- workspace attributes can narrow it: SoakClasses "Warrior,Mage", SoakFloors 21
-- (SoakDark true takes the dark stair wherever there is one)
-- (21 floors with one hero pass four bosses and two rest sites)
local want = workspace:GetAttribute("SoakClasses")
if want then CLASSES = want:split(",") end
FLOORS = workspace:GetAttribute("SoakFloors") or FLOORS

local errors, seen = {}, {}
LogService.MessageOut:Connect(function(msg, kind)
	if msg:find("ContentId", 1, true) then return end -- (pictures of the tester's own avatar)
	if kind == Enum.MessageType.MessageError or kind == Enum.MessageType.MessageWarning then
		if msg:find("Soak") then return end
		local key = msg:sub(1, 160)
		if not seen[key] then seen[key] = true; table.insert(errors, (kind == Enum.MessageType.MessageError and "E: " or "W: ") .. key) end
	end
end)

local lines = {}
local function log(s) table.insert(lines, s); workspace:SetAttribute("SoakLog", table.concat(lines, "\n")) end

local p = game.Players:GetPlayers()[1] or game.Players.PlayerAdded:Wait()
while not DS:Get(p) or not p.Character do task.wait(0.2) end
local prof = DS:Get(p)
for _, id in CLASSES do prof.UnlockedClasses[id] = true end
if RM:GetRunState(p) then RM:EndRun(p, "Quit") task.wait(3) end
prof.TutorialDone = true; prof.HeroPicked = true; prof.SeenIntro = true
-- SoakPath 1, 2, 3 (4): every hero walks that path of theirs to mastery
local Paths = require(game.ReplicatedStorage.Shared.Paths)
local pathNo = workspace:GetAttribute("SoakPath")
if pathNo then
	prof.Soul = prof.Soul or { Shards = 0, Nodes = {}, Ability = {}, Paths = {}, Bosses = {} }
	prof.Soul.Paths = prof.Soul.Paths or {}
	for _, id in CLASSES do
		local list = Paths.ByClass[id]
		local path = list[(pathNo - 1) % #list + 1]
		prof.Soul.Paths[id] = { Active = path.Id, Steps = { [path.Id] = 3 } }
	end
end
local AS = require(SSS.AbilityService)
-- a room's foes meet the path's two skills before they are cleared away
local turn = 0
local function cast()
	local st, r = RM:GetRunState(p), p.Character and p.Character:FindFirstChild("HumanoidRootPart")
	if not pathNo or not st or not r then return end
	turn += 1
	st.Mana = 1000
	local ok, err = pcall(function() AS:HandleRequest(p, r.CFrame.LookVector, 2 + turn % 2) end)
	if not ok then table.insert(errors, "E: cast: " .. tostring(err)) end
	task.wait(0.5)
end

local function root()
	for _ = 1, 30 do
		local r = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
		if r then return r end
		task.wait(0.2)
	end
	return nil
end
local function tp(pos)
	pcall(function() p:RequestStreamAroundAsync(pos, 5) end)
	local r = root()
	if r then r.CFrame = CFrame.new(pos) end
	return r
end
local function shield()
	local c = p.Character
	if c and not c:FindFirstChild("SoakShield") then
		local ff = Instance.new("ForceField"); ff.Name = "SoakShield"; ff.Visible = false; ff.Parent = c
	end
end
local function heal()
	shield()
	local h = p.Character and p.Character:FindFirstChildOfClass("Humanoid")
	if h and h.Health > 0 then h.Health = h.MaxHealth end
end
local function myEnemies()
	local t = {}
	for _, e in CS:GetTagged("Enemy") do
		if e:GetAttribute("RunOwnerUserId") == RM:RunId(p) and e.Parent then table.insert(t, e) end
	end
	return t
end
-- a room whose goal goes on (RoomGoals): its next wave is on the way
local function goalOn(): boolean
	local g = require(SSS.RoomGoals):Active(p)
	return g ~= nil and not g.room.cleared
end
-- a boon on offer stops the foes and a goal's clock until it is picked
local US, Upgrades = require(SSS.UpgradeService), require(game.ReplicatedStorage.Shared.Upgrades)
local function pickBoon()
	if US:OwedCount(p) == 0 then return end
	for id, up in Upgrades do
		if type(up) == "table" and up.Id then US:HandleSelect(p, id) end
	end
end
local function killAll()
	local since = os.clock()
	while os.clock() - since < (goalOn() and 90 or 11) do
		pickBoon()
		local es = myEnemies()
		if #es == 0 and not goalOn() then return true end
		for _, e in es do
			local h = e:FindFirstChildOfClass("Humanoid")
			if h and h.Health > 0 then h.Health = 0 end
		end
		heal()
		task.wait(0.35)
	end
	return #myEnemies() == 0
end
local function counts()
	local n = #workspace:GetDescendants()
	return n
end

local base = counts()
log(("start descendants=%d"):format(base))
for _, classId in CLASSES do
	local t0 = os.clock()
	RM:StartRun(p, classId)
	task.wait(1.5)
	root(); shield()
	local st = RM:GetRunState(p)
	if not st then log(classId .. ": RUN DID NOT START"); continue end
	local stuck = false
	-- SoakFrom 8 goes straight to floor 8
	local from = workspace:GetAttribute("SoakFrom") or 1
	if from > 1 then
		while not st.Floor_ do task.wait(0.1) end
		st.Floor = from - 1
		RM:AdvanceFloor(p)
		task.wait(2)
		shield()
	end
	for f = from, FLOORS do
		st = RM:GetRunState(p)
		if not st or not st.Alive then log(classId .. " f" .. f .. ": run gone"); stuck = true; break end
		-- a floor is built over several frames: wait for it
		local tBuild = os.clock()
		while not st.Floor_ and os.clock() - tBuild < 15 do task.wait(0.1) end
		local fd = st.Floor_
		if not fd then log(classId .. " f" .. f .. ": FLOOR NEVER BUILT"); stuck = true; break end
		local floorNow = st.Floor
		local specials = {}
		local early = f % 2 == 1 -- the exit room first, to try its door
		local held = nil
		-- visit every room in order, nearest unvisited first
		for _ = 1, 40 do
			local r = root(); if not r then break end
			if RM:GetRunState(p) and RM:GetRunState(p).Floor ~= floorNow then break end
			local best, bd
			local others = false
			for _, room in fd.rooms do
				if not room.entered and room.id ~= fd.exitRoomId then others = true end
			end
			local way = fd.rooms[fd.exitRoomId]
			if early and others and not way.entered then
				tp(way.center + Vector3.new(0, 4, 0)); task.wait(0.5)
				cast(); killAll(); heal()
				tp(way.exitDoor.Position + Vector3.new(0, 1, 0)); task.wait(1.5)
				held = way.cleared and RM:GetRunState(p) and RM:GetRunState(p).Floor == floorNow and way.exitDoor.Material ~= Enum.Material.Neon
				if not held then table.insert(errors, ("E: %s f%d: THE EXIT OPENED EARLY (cleared=%s)"):format(classId, floorNow, tostring(way.cleared))) end
				continue
			end
			for _, room in fd.rooms do
				if not room.entered and not (others and room.id == fd.exitRoomId) then
					local d = (room.center - r.Position).Magnitude
					if not bd or d < bd then best, bd = room, d end
				end
			end
			if not best then break end
			tp(best.center + Vector3.new(0, 4, 0))
			task.wait(0.5)
			-- (a room lets nobody in while another is still fought in)
			local tIn, busy = os.clock(), {}
			while not best.entered and os.clock() - tIn < 8 do
				for _, room in fd.rooms do if room.entered and not room.cleared then busy[room.id] = ("%s goal=%s foes=%s"):format(tostring(room.roomType), tostring(room.goal), tostring(room.enemyCount)) end end
				killAll()
				if (root() and (root().Position - best.center) * Vector3.new(1, 0, 1) or Vector3.zero).Magnitude > 20 then tp(best.center + Vector3.new(0, 4, 0)) end
				task.wait(0.25)
			end
			if os.clock() - tIn > 1 then
				local why = {} for id, s in busy do table.insert(why, id .. ": " .. s) end
				log(("  %s f%d room %d opened after %.1fs, busy {%s}"):format(classId, floorNow, best.id, os.clock() - tIn, table.concat(why, "; ")))
			end
			if not best.entered then
				local rp = root() and root().Position
				log(("  NOT ENTERED %s id=%d center=%s min=%s max=%s pos=%s"):format(tostring(best.roomType), best.id,
					tostring(best.center), tostring(best.triggerMin), tostring(best.triggerMax), tostring(rp)))
				best.entered = true -- skip it so the soak continues
			end
			if best.roomType and best.roomType ~= "combat" then
				-- go stand by its pedestal and interact
				for _, d in fd.model:GetChildren() do
					if d:GetAttribute("RoomId") == best.id and d:GetAttribute("InteractType") and d:IsA("BasePart") then
						tp(d.Position + Vector3.new(0, 3, 5)); task.wait(0.2)
						local ok, err = pcall(function() RC:HandleInteract(p) end)
						if not ok then table.insert(errors, "E: interact " .. best.roomType .. ": " .. tostring(err)) end
						break
					end
				end
				table.insert(specials, best.roomType)
				task.wait(0.4)
				if best.roomType == "trial" then killAll() end
			end
			cast()
			killAll()
			heal()
		end
		local exitRoom = fd.rooms[fd.exitRoomId]
		if not (exitRoom and exitRoom.cleared) then killAll(); task.wait(0.5) end
		if not (exitRoom and exitRoom.cleared) then
			log(("%s f%d: EXIT NOT CLEARED (entered=%s)"):format(classId, floorNow, tostring(exitRoom and exitRoom.entered)))
			stuck = true; break
		end
		local r = root()
		if not r then log(classId .. ": NO CHARACTER at exit"); stuck = true; break end
		local missed = 0
		local which = {}
		for _, room in fd.rooms do
			if not room.cleared then
				missed += 1
				table.insert(which, ("room %d %s goal=%s shade=%s entered=%s foes=%s holds=%s"):format(room.id, tostring(room.roomType), tostring(room.goal),
					tostring(room.shade ~= nil), tostring(room.entered), tostring(room.enemyCount), tostring(room.goalHolds)))
			end
		end
		if missed > 0 or exitRoom.exitDoor.Material ~= Enum.Material.Neon then
			table.insert(errors, ("E: %s f%d: rooms done but the door is shut (%d not clear: %s)"):format(classId, floorNow, missed, table.concat(which, "; ")))
		end
		-- a floor with two ways down: the lit one, or with SoakDark the dark one
		local two = exitRoom.darkStair
		local dark = two ~= nil and workspace:GetAttribute("SoakDark") == true
		tp((dark and two.at or exitRoom.exitDoor.Position) + Vector3.new(0, 1, 0))
		if two then task.wait(0.2) RC:HandleInteract(p) end
		local w = 0
		local tDoor = os.clock()
		while RM:GetRunState(p) and RM:GetRunState(p).Floor == floorNow and w < 40 do
			task.wait(0.25); w += 1
			-- a rest site asks first: go on down
			if RM:GetRunState(p) and RM:GetRunState(p).AwaitingRest then RM:HandleRestChoice(p, "continue") end
		end
		local st2 = RM:GetRunState(p)
		if dark and st2 and st2.DarkFloor ~= st2.Floor then table.insert(errors, ("E: %s f%d: took the dark stair to a lit floor"):format(classId, floorNow)) end
		log(("%s f%d -> %s%s build=%.2fs rooms=%d specials=[%s] held=%s enemiesLeft=%d desc=%d"):format(classId, floorNow,
			tostring(st2 and st2.Floor), st2 and st2.DarkFloor == st2.Floor and " (dark)" or two and " (lit of two)" or "", os.clock() - tDoor, #fd.rooms, table.concat(specials, ","), held == nil and "-" or tostring(held), #myEnemies(), counts()))
		if not st2 or st2.Floor == floorNow then log(classId .. ": DID NOT DESCEND"); stuck = true; break end
		task.wait(0.8)
	end
	RM:EndRun(p, "Quit")
	task.wait(1)
	log(("%s done in %.0fs, desc after end=%d, enemies=%d"):format(classId, os.clock() - t0, counts(), #myEnemies()))
	task.wait(1)
end
log("ERRORS:\n" .. (#errors > 0 and table.concat(errors, "\n") or "none"))
workspace:SetAttribute("SoakDone", true)
