-- Duskfall QA: the foes of the six depths (Studio only; not part of the game).
-- First the table: who is met on each floor, that all can be met and none is a
-- minion. Then two of each foe fight a shielded hero in a real room of a floor
-- where they live. One is stunned in the middle of its first move, both have to
-- show what they do, stay in the room, die, and leave nothing behind. About five
-- minutes for all of them.
--
-- Put it into ServerScriptService while playing alone, with the workspace
-- attribute QAStore set. FoesOnly "Yeti,Mimic" narrows it. Read the workspace
-- attribute FoesLog; FoesDone is set at the end, and the last line is ALL RIGHT
-- or how many were BAD.
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local SSS = game.ServerScriptService.Server
local RM, DS, ES, CB = require(SSS.RunManager), require(SSS.DataService), require(SSS.EnemyService), require(SSS.CombatService)
local RC, EM, FP = require(SSS.RoomController), require(SSS.EnemyMoves), require(SSS.FoePowers)
local ServerEvents = require(SSS.ServerEvents)
local Enemies = require(game.ReplicatedStorage.Shared.Enemies)
local Codex = require(game.ReplicatedStorage.Shared.Codex)
local GameConfig = require(game.ReplicatedStorage.Shared.GameConfig)
local CS = game:GetService("CollectionService")

local NEW = { "Kobold", "Sporeling", "CaveCrawler", "Rockslinger", "PowderRat", "Tunneler",
	"ShieldBones", "BonePikeman", "Mimic", "GraveDrummer", "WrappedOne", "CryptPriest",
	"ShardSpider", "GemLeech", "GeodeBeetle", "PrismWatcher", "HollowArmor", "MirrorWisp",
	"FrostWolf", "Rimeghast", "RimeArcher", "FrozenKnight", "SnowStalker", "Yeti",
	"VoidStalker", "Duskcaller", -- (in the order of their floors: building one takes a while)
	"Cinderling", "MagmaCrab", "EmberDrake", "AshKnight", "LavaSerpent", "ForgeBrute",
	"DrownedMiner", "BrineCrawler", "LureFish", "BilgeEel", "TideCaller", "OldDiver" }
-- marks that belong to a move and must be gone once it is over
local MARKS = { "Buried", "Rolling", "Latched", "Beaming", "Mending", "Fuse" }

local lines, bad = {}, 0
workspace:SetAttribute("FoesDone", nil)
local function log(s) table.insert(lines, s) workspace:SetAttribute("FoesLog", table.concat(lines, "\n")) end
local function check(ok, what)
	if ok then return end
	bad += 1
	log("BAD  " .. what)
end

-- errors and warnings of the foes' own code while this runs
local errors = {}
game:GetService("LogService").MessageOut:Connect(function(msg, kind)
	if msg:find("ContentId", 1, true) then return end -- (pictures of the tester's own avatar)
	if kind ~= Enum.MessageType.MessageError and kind ~= Enum.MessageType.MessageWarning then return end
	if msg:find("FoePowers") or msg:find("EnemyMoves") or msg:find("EnemyService") or msg:find("RoomController") then
		errors[msg:sub(1, 200)] = true
	end
end)

-- ===== the table =====
local stay = {}
for floor = 1, 41 do -- (the endless ones past 40 keep its foes)
	local pool = Enemies.poolForFloor(floor)
	local fresh = {}
	for _, id in pool do
		local def = Enemies[id]
		check(def ~= nil and not def.Minion and not def.IsBoss, ("floor %d holds %s"):format(floor, id))
		if not stay[id] then
			stay[id] = { floor, floor }
			table.insert(fresh, id)
		end
		stay[id][2] = floor
		check(floor > 3 or not def.Ranged, ("%s shoots on floor %d"):format(id, floor))
	end
	check(#pool >= 4 and #pool <= 13, ("floor %d has %d kinds"):format(floor, #pool))
	check(floor == 1 or floor > 6 or #fresh == 1, ("floor %d brings %d new kinds"):format(floor, #fresh))
	check(table.isfrozen(pool) and Enemies.poolForFloor(floor) == pool, ("floor %d makes its list again"):format(floor))
	log(("floor %2d  %2d kinds, new: %s"):format(floor, #pool, table.concat(fresh, ", ")))
end
for id, def in Enemies do
	if type(def) ~= "table" or def.IsBoss or def.Minion or not def.MaxHealth then continue end
	check(stay[id] ~= nil, id .. " is on no floor")
	check(table.find(Codex.FOE_ORDER, id) ~= nil and Codex.FOE_LORE[id] ~= nil, id .. " is missing from the Codex")
end

-- ===== the fights =====
local p = game.Players:GetPlayers()[1] or game.Players.PlayerAdded:Wait()
while not DS:Get(p) or not p.Character do task.wait(0.2) end
local prof = DS:Get(p)
prof.TutorialDone, prof.HeroPicked, prof.SeenIntro = true, true, true

local dealt = 0
ServerEvents.PlayerDamaged:Connect(function(who, amount) if who == p then dealt += amount end end)

-- who is in the middle of a move, and which moves each foe has made
local busy, made = {}, {}
local try = EM.try
EM.try = function(kind, model, ...)
	busy[model] = os.clock()
	local used = try(kind, model, ...)
	busy[model] = nil
	if used then made[model] = (made[model] or 0) + 1 end
	return used
end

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
local function tp(at: Vector3)
	local root = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
	if root then
		root.AssemblyLinearVelocity = Vector3.zero
		root.CFrame = CFrame.new(at)
	end
end
-- the hero to the middle of the far side of a room, some 15 studs from the foe
local function stepBack(room, foe: Model)
	local body = foe.PrimaryPart
	if not body then return end
	local side = body.Position.Z > room.center.Z and -1 or 1
	tp(Vector3.new(room.center.X, room.center.Y + 4, math.clamp(body.Position.Z + side * 15, room.center.Z - 22, room.center.Z + 22)))
end
-- the living foes of a room; `mine` for those under test (and what they call)
local function foesOf(room, mine: boolean?)
	local out = {}
	for _, e in CS:GetTagged("Enemy") do
		if e:GetAttribute("RunOwnerUserId") == RM:RunId(p) and e:GetAttribute("RoomId") == room.id
			and not e:GetAttribute("Dead") and (mine == nil or (e:GetAttribute("QA") == true) == mine) then
			table.insert(out, e)
		end
	end
	return out
end
local rs = nil
local function toFloor(n: number)
	if not rs or not RM:GetRunState(p) then
		RM:StartRun(p, "Warrior", 4242)
		untilTrue(15, function() local s = RM:GetRunState(p) return s and s.Floor_ end)
		task.wait(1)
		rs = RM:GetRunState(p)
	end
	rs.XPToNext = 1e9 -- a boon on offer would freeze the fight
	rs.Group.AdvancingUntil = 0
	rs.Floor = n - 1
	RM:AdvanceFloor(p)
	untilTrue(15, function() return rs.Floor == n and rs.Floor_ end)
	task.wait(1)
	shield()
end
-- an ordinary fight nobody has walked into yet
local function freeRoom()
	for _, room in rs and rs.Floor_ and rs.Floor_.rooms or {} do
		if room.roomType == "combat" and not room.entered and not room.cleared and not room.isSpawn and not room.isExit
			and not room.goal and not room.shade then return room end
	end
	return nil
end
-- never an elite: this is about the kind itself
local PLAIN = { Float = function() return 1 end, Int = function() return 0 end }

local function fight(id: string)
	local def = Enemies[id]
	-- a boss floor's fights are fewer; stay clear of them where the stay allows it
	local floor = stay[id][1]
	if floor % GameConfig.FloorsPerBoss == 0 and floor < stay[id][2] then floor += 1 end
	if not rs or rs.Floor ~= floor or not freeRoom() then toFloor(floor) end
	local room = freeRoom()
	if not room then
		check(false, ("%s: floor %d has no free fight room"):format(id, floor))
		return
	end
	local at = room.center + Vector3.new(0, 4, 9)
	tp(at)
	if not untilTrue(3, function() return room.entered and (room.enemyCount or 0) > 0 end) then
		check(false, ("%s: walking into the room on floor %d started no fight"):format(id, floor))
		return
	end
	-- two of them in, everyone else out
	local two = {}
	RC:AddToRoom(p, room.id, 2)
	for i = 1, 2 do
		local e = ES:Spawn(id, room.center + Vector3.new(i * 12 - 18, 3, -9), floor, RM:RunId(p), { rng = PLAIN })
		e:SetAttribute("RoomId", room.id)
		e:SetAttribute("QA", true)
		two[i] = e
	end
	-- a drummer and a priest need somebody to help
	local friend = nil
	if def.Behavior == "rally" or def.Behavior == "mend" then
		RC:AddToRoom(p, room.id, 1)
		friend = ES:Spawn("Brute", room.center + Vector3.new(0, 3, -14), floor, RM:RunId(p), { rng = PLAIN })
		friend:SetAttribute("RoomId", room.id)
		friend:SetAttribute("QA", true)
		friend.Humanoid.Health *= 0.5
	end
	for _ = 1, 4 do -- (slimes split)
		for _, e in foesOf(room, false) do e.Humanoid.Health = 0 end
		task.wait(0.15)
	end

	-- let them act; stun the first in the middle of its first move
	local hum = p.Character.Humanoid
	dealt = 0
	local passive = def.Behavior == nil or EM.COOLDOWN[def.Behavior] == nil
	local t0, stunned, most, buried, strayed = os.clock(), false, 0, {}, false
	local hid = two[1]:GetAttribute("Hiding") or two[2]:GetAttribute("Hiding")
	local moves, stepped = 0, os.clock()
	while os.clock() - t0 < 10 do
		task.wait(0.1)
		hum.Health = hum.MaxHealth
		most = math.max(most, (FP.counts()))
		moves = (made[two[1]] or 0) + (made[two[2]] or 0)
		-- pounces and charges want some way to go: a hero toe to toe with a foe
		-- that has shown nothing yet steps back across the room
		if not passive and os.clock() - stepped > 2 and not (made[two[1]] and made[two[2]]) and not busy[two[1]] and not busy[two[2]] then
			stepped = os.clock()
			stepBack(room, made[two[1]] and two[2] or two[1])
		end
		local since = busy[two[1]]
		if since and not stunned and os.clock() - since > 0.3 then
			stunned = true
			CB.Stun(two[1], 1)
		end
		for _, e in foesOf(room) do
			local body = e.PrimaryPart
			if not body then continue end
			local pos = body.Position
			if pos.X < room.triggerMin.X - 8 or pos.X > room.triggerMax.X + 8 or pos.Z < room.triggerMin.Z - 8
				or pos.Z > room.triggerMax.Z + 8 or pos.Y < room.center.Y - 11 or pos.Y > room.center.Y + 30 then strayed = true end
			buried[e] = e:GetAttribute("Buried") and (buried[e] or 0) + 0.1 or nil
			if (buried[e] or 0) > 3.5 then
				check(false, id .. " stays under the ground")
				buried[e] = -math.huge
			end
		end
		local shown = passive or (moves >= 1 and (made[two[2]] or 0) >= 1)
		if os.clock() - t0 > 3.5 and shown and dealt > 0 and (stunned or passive) then break end
		if #foesOf(room, true) == 0 then break end -- bombs go off
	end
	local hits = dealt

	-- once their moves are over nothing of them may stay
	untilTrue(6, function() return not busy[two[1]] and not busy[two[2]] end)
	for i, e in two do
		if not e.Parent or e:GetAttribute("Dead") then continue end
		check(not busy[e], ("%s %d never ends its move"):format(id, i))
		if busy[e] then continue end
		for _, mark in MARKS do check(not e:GetAttribute(mark), ("%s %d keeps the mark %s"):format(id, i, mark)) end
		check(e.PrimaryPart and not e.PrimaryPart.Anchored, ("%s %d is left anchored"):format(id, i))
		check(e.PrimaryPart and e.PrimaryPart.CanCollide, ("%s %d is left without a body"):format(id, i))
		if not e:GetAttribute("Slowed") then check(e.Humanoid.WalkSpeed > 0, ("%s %d can't walk"):format(id, i)) end
		-- and it can be hit: through a shield, ice or a chest's lid
		local before = e.Humanoid.Health
		for _ = 1, 6 do CB:ApplyDamageToEnemy(e, before * 0.1, {}) end
		check(e.Humanoid.Health < before, ("%s %d can't be hurt"):format(id, i))
	end
	if hid ~= nil then check(not two[1]:GetAttribute("Hiding"), id .. " never woke") end
	check(passive or moves > 0, ("%s made no move in 10 s"):format(id))
	check(hits > 0, ("%s did no harm in 10 s"):format(id))
	check(not strayed, ("%s left its room"):format(id))
	if def.Behavior == "trail" then check(most > 0, id .. " left no trail") end

	-- the end of them
	local before = 0
	for _ = 1, 6 do
		for _, e in foesOf(room) do e.Humanoid.Health = 0 end
		task.wait(0.2)
		if def.Behavior == "spores" then before = math.max(before, (FP.counts())) end
	end
	if def.Behavior == "spores" then check(before > 0, id .. " left no spores") end
	check(untilTrue(2, function() return room.cleared end), ("%s: the room stays shut, %d to go"):format(id, room.enemyCount or -1))
	task.wait(0.3)
	local left = 0
	for _, e in CS:GetTagged("Enemy") do
		if e:GetAttribute("RoomId") == room.id and e:GetAttribute("RunOwnerUserId") == RM:RunId(p) then left += 1 end
	end
	check(left == 0, ("%s: %d bodies left behind"):format(id, left))
	log(("%-12s floor %2d  health %4d, damage %3d  %s x%d%s, %d%% of a Warrior's health, %d patches"):format(id, floor,
		def.MaxHealth * GameConfig.GetFloorDifficulty(floor), def.Damage * GameConfig.GetFloorDamageScale(floor),
		def.Behavior or "no move", moves, stunned and ", one stunned" or "", hits / hum.MaxHealth * 100, most))
end

local only = workspace:GetAttribute("FoesOnly")
only = type(only) == "string" and only ~= "" and only:split(",") or nil
for _, id in NEW do
	if only and not table.find(only, id) then continue end
	if not Enemies[id] or not stay[id] then
		check(false, id .. " is not in the table")
		continue
	end
	local ok, err = pcall(fight, id)
	if not ok then
		check(false, id .. ": " .. tostring(err))
		pcall(function() RM:EndRun(p, "Quit") end)
		task.wait(1.5)
		rs = nil
	end
end

-- a leech lets go of a hero who rolls
if (not only or table.find(only, "GemLeech")) and stay.GemLeech then
	local ok, err = pcall(function()
		if not rs or not freeRoom() then toFloor(stay.GemLeech[1]) end
		local room = freeRoom()
		tp(room.center + Vector3.new(0, 4, 9))
		untilTrue(3, function() return room.entered and (room.enemyCount or 0) > 0 end)
		RC:AddToRoom(p, room.id, 1)
		local e = ES:Spawn("GemLeech", room.center + Vector3.new(0, 3, -6), rs.Floor, RM:RunId(p), { rng = PLAIN })
		e:SetAttribute("RoomId", room.id)
		e:SetAttribute("QA", true)
		for _ = 1, 4 do
			for _, o in foesOf(room, false) do o.Humanoid.Health = 0 end
			task.wait(0.15)
		end
		local stepped = os.clock()
		if untilTrue(12, function()
			if os.clock() - stepped > 2 and not busy[e] then
				stepped = os.clock()
				stepBack(room, e)
			end
			return e:GetAttribute("Latched")
		end) then
			CB:Dodge(p, Vector3.xAxis)
			check(untilTrue(0.6, function() return not e:GetAttribute("Latched") end), "GemLeech holds on through a roll")
			log("GemLeech     let go when the hero rolled")
		else
			check(false, "GemLeech never took hold in 12 s")
		end
		for _ = 1, 3 do
			for _, o in foesOf(room) do o.Humanoid.Health = 0 end
			task.wait(0.3)
		end
	end)
	check(ok, "GemLeech roll: " .. tostring(err))
end

EM.try = try
pcall(function() RM:EndRun(p, "Quit") end)
task.wait(7)
local patches, minds = FP.counts()
check(patches == 0, patches .. " patches still on the ground")
check(minds == 0, minds .. " foes still remembered")
for msg in errors do check(false, "in the log: " .. msg) end
log(bad == 0 and "ALL RIGHT" or bad .. " BAD")
workspace:SetAttribute("FoesDone", true)
