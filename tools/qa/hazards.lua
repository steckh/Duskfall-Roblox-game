-- Duskfall QA: plays every room hazard and the Pacts of Server/PactRules (Studio
-- only; not part of the game). Solo. Each hazard gets a room twice: once the
-- hero steps away from every warning and must not be hit, once they stand still
-- and must lose the right share, with a foe beside them that is hurt too and one
-- that dies of it. Foes' own blows are switched off, so only hazards count.
--
-- Set the workspace attribute QAStore before Play, then put this in a Script in
-- ServerScriptService. HazardCases "cart,ice,Purse" narrows it (the names are in
-- the log). Results: workspace attribute HazardsLog, HazardsDone at the end. The
-- last line is "ALL RIGHT" or "n BAD". It takes about eight minutes.
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local SSS = game.ServerScriptService.Server
local Shared = game.ReplicatedStorage.Shared
local RM, DS, ES = require(SSS.RunManager), require(SSS.DataService), require(SSS.EnemyService)
local RC = require(SSS.RoomController)
local HZ, PR, RG = require(SSS.Hazards), require(SSS.PactRules), require(SSS.RoomGoals)
local Combat, FG = require(SSS.CombatService), require(SSS.FloorGenerator)
local Rules = require(Shared.Hazards)
local TUNE = Rules.TUNE :: any
local CS = game:GetService("CollectionService")
local FLAT = Vector3.new(1, 0, 1)
-- (its light would draw the hero off the raft, as it should)
;(require(Shared.Enemies) :: any).LureFish.Behavior = nil

local errors, seen = {}, {}
game:GetService("LogService").MessageOut:Connect(function(msg, kind)
	if msg:find("ContentId", 1, true) then return end -- (pictures of the tester's own avatar)
	if kind ~= Enum.MessageType.MessageError and kind ~= Enum.MessageType.MessageWarning then return end
	local key = msg:sub(1, 200)
	if not seen[key] then seen[key] = true; table.insert(errors, (kind == Enum.MessageType.MessageError and "E: " or "W: ") .. key) end
end)
local lines, bad = {}, 0
local function log(s) table.insert(lines, s); workspace:SetAttribute("HazardsLog", table.concat(lines, "\n")) end
local function check(fine: any, what: string)
	if not fine then bad += 1 end
	log((fine and "ok   " or "BAD  ") .. what)
end
workspace:SetAttribute("HazardsDone", nil)

local p = game.Players:GetPlayers()[1] or game.Players.PlayerAdded:Wait()
while not DS:Get(p) or not p.Character do task.wait(0.2) end
local prof = DS:Get(p)
prof.TutorialDone, prof.HeroPicked, prof.SeenIntro = true, true, true
prof.Shade = nil

-- what the server told the clients to draw, and what a hazard took from the hero
local drawn: { any } = {}
local onDraw: ((any) -> ())? = nil
local effectNear = ES.EffectNear
ES.EffectNear = function(self, d)
	table.insert(drawn, { name = d.name, t = os.clock() })
	if onDraw then onDraw(d) end
	return effectNear(self, d)
end
local hits: { any } = {}
local hurt = Combat.ApplyDamageToPlayer
Combat.ApplyDamageToPlayer = function(self, who, amount, from, plain)
	if not plain then return nil end
	local hum = who.Character:FindFirstChildOfClass("Humanoid")
	hum.Health = hum.MaxHealth
	local landed = hurt(self, who, amount, from, plain)
	if landed then
		local st = RM:GetRunState(who)
		table.insert(hits, { share = 1 - hum.Health / hum.MaxHealth, t = os.clock(), by = st and st.LastHitBy })
		hum.Health = hum.MaxHealth
	end
	return landed
end
local function count(name: string, since: number): number
	local n = 0
	for _, d in drawn do if d.name == name and d.t >= since then n += 1 end end
	return n
end

local function untilTrue(secs: number, fn: () -> any): boolean
	local t = os.clock()
	while os.clock() - t < secs do
		if fn() then return true end
		task.wait(0.1)
	end
	return fn() and true or false
end
local function tp(at: Vector3)
	local root = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
	if root then
		root.AssemblyLinearVelocity = Vector3.zero
		root.CFrame = CFrame.new(at)
	end
end
local function foesOf(room): { Model }
	local out = {}
	for _, e in CS:GetTagged("Enemy") do
		if e:GetAttribute("RunOwnerUserId") == RM:RunId(p) and e:GetAttribute("RoomId") == room.id then
			local h = e:FindFirstChildOfClass("Humanoid")
			if h and h.Health > 0 then table.insert(out, e) end
		end
	end
	return out
end
local function hold(room)
	for _, e in foesOf(room) do if e.PrimaryPart then e.PrimaryPart.Anchored = true end end
end
local function killAll(room)
	for _, e in foesOf(room) do (e:FindFirstChildOfClass("Humanoid") :: Humanoid).Health = 0 end
end
local function put(foe: Model, at: Vector3)
	local root = foe.PrimaryPart
	if root then
		root.Anchored = true
		root.CFrame = CFrame.new(at.X, at.Y + root.Size.Y / 2 + 0.2, at.Z)
	end
end
local function stop()
	onDraw = nil
	pcall(function() ES:SetOwnerFrozen(p.UserId, false) end)
	pcall(function() RM:EndRun(p, "Quit") end)
	task.wait(2)
end
local function toFloor(floor: number, seed: number, pacts: { [string]: boolean }?): any
	RM:StartRun(p, "Warrior", seed)
	if not untilTrue(15, function() local s = RM:GetRunState(p) return s and s.Floor_ end) then error("no run") end
	task.wait(1)
	local st = RM:GetRunState(p)
	st.Pacts = pacts or {}
	st.XPToNext = 1e9 -- no level, so no boon to pick: that would stop the clocks
	st.Modifiers.DodgeChance = 0
	st.Floor = floor - 1
	RM:AdvanceFloor(p)
	if not untilTrue(15, function() return st.Floor == floor and st.Floor_ end) then error("no floor") end
	task.wait(1.5)
	return st
end
local function plain(r): boolean
	return (r.roomType == nil or r.roomType == "combat") and not r.isSpawn and not r.isExit
end
local function enter(room): boolean
	local door = room.doorCenters[room.doorways[1].dir]
	tp(door:Lerp(Vector3.new(room.center.X, door.Y, room.center.Z), 0.3) * FLAT + Vector3.new(0, room.center.Y + 5, 0))
	return untilTrue(6, function() return room.entered and (room.enemyCount or 0) > 0 end)
end
-- a room with this hazard, its fight just begun
local function begin(id: string, floor: number, seed: number): (any, any, any)
	local st = toFloor(floor, seed)
	local room = nil
	for _, r in st.Floor_.rooms do
		for try = 1, 6 do
			if HZ:Force(r, st.Floor_, id, seed + try) then room = r break end
		end
		if room then break end
	end
	if not room then error("no room took it") end
	table.clear(drawn)
	table.clear(hits)
	if not enter(room) then error("the fight never began") end
	if not untilTrue(3, function() return HZ:Active(p) end) then error("it never started") end
	hold(room)
	return st, room, HZ:Active(p)
end
-- nothing of it is left in the world but plain scenery
local function clean(what: string)
	local left = {}
	for _, e in workspace.Enemies:GetChildren() do
		if e:GetAttribute("Hazard") then table.insert(left, e.Name) end
	end
	check(HZ:Active(p) == nil and HZ:Props() == 0 and #left == 0,
		("%s: over, nothing left (%d props, %s)"):format(what, HZ:Props(), table.concat(left, ",")))
end

-- ===== where its pieces stand =====

local DIRS = { N = Vector3.zAxis, S = -Vector3.zAxis, E = Vector3.xAxis, W = -Vector3.xAxis }
local function wrongPlace(room): string?
	local set = room.hazardSet
	if not set then return "not built" end
	local spots = {}
	for _, item in set.items do table.insert(spots, { item.at, TUNE[set.id].Foot }) end
	if set.lane then
		for k = -4, 4 do table.insert(spots, { (set.lane * CFrame.new(0, 0, set.long / 8 * k)).Position, TUNE.cart.Half }) end
	end
	for _, s in spots do
		local rel = (s[1] - room.center) * FLAT
		if math.max(math.abs(rel.X), math.abs(rel.Z)) > room.size / 2 - 5 then return "in a wall" end
		for _, dw in room.doorways do
			local d = DIRS[dw.dir]
			local along, side = rel:Dot(d), (rel - d * rel:Dot(d)).Magnitude
			if along > 0 and side < 8 + s[2] - 0.01 then return "on the way in from " .. dw.dir end
		end
		for _, sp in room.spawnPoints do
			if ((sp - s[1]) * FLAT).Magnitude < s[2] + 0.5 then return "where foes appear" end
		end
	end
	return nil
end

-- ===== the hazards =====

-- the warnings of each, how far from what they mark is safe, and for how long
-- the mark is worth minding
local WARNS = {
	ceiling = { "CeilingWarn", 8, 1.4 }, kegs = { "KegFuse", 11, 1.1 }, cart = { "CartBell", 8, 3.8 },
	crystals = { "CrystalHum", 14.5, 1.3 }, ice = { "IceCrack", 8, 2 }, vents = { "Vents", 7, 2.2 },
	flood = { "FloodBell", 0, 0 }, -- (nowhere on the floor is safe: up on a raft)
}
local FLOORS = { ceiling = 3, kegs = 4, cart = 8, crystals = 14, ice = 21, vents = 26, flood = 31 }

-- where to stand to be hit, and how it is set off
local function bait(id: string, h): (Vector3, Vector3, () -> ())
	local set = h.set
	local item = set.items[1]
	if id == "flood" then
		-- well clear of every raft
		for k = 0, 40 do
			local at = h.room.center + Vector3.new(math.cos(k * 2.4), 0, math.sin(k * 2.4)) * k * 0.6 + Vector3.new(0, 1.5, 0)
			local free = true
			for _, it in set.items do if ((it.at - at) * FLAT).Magnitude < 9 then free = false end end
			if free then return at, at + Vector3.new(3, 0, 0), function() end end
		end
	end
	local function strike() Combat:ApplyDamageToEnemy(item.model, 1, { attacker = p }) end
	if id == "ceiling" then
		local at = h.room.center + Vector3.new(6, 1.5, 6)
		return at, at + Vector3.new(1, 0, 0), function() end
	elseif id == "cart" then
		local at = set.lane.Position
		return at, at, function() end
	elseif id == "kegs" then
		return item.at + Vector3.new(4.5, 0, 0), item.at - Vector3.new(4.5, 0, 0), strike
	elseif id == "crystals" then
		return item.at + Vector3.new(9, 0, 0), item.at - Vector3.new(9, 0, 0), strike
	end
	return item.at, item.at, function() end
end

local function moves(id: string, floor: number)
	local _, room, h = begin(id, floor, 6100 + floor)
	check(wrongPlace(room) == nil, id .. ": stands where it may (" .. tostring(wrongPlace(room)) .. ")")
	local marks: { any } = {}
	local warn, far, mind = WARNS[id][1], WARNS[id][2], WARNS[id][3]
	local since = os.clock()
	local at, _, setOff = bait(id, h)
	tp(at + Vector3.new(0, 3, 0))
	if id == "flood" then
		-- (a charging foe can shove a hero off a raft, which is fair, but not what is asked here)
		for _, e in foesOf(room) do if e.PrimaryPart then e.PrimaryPart.Anchored = true end end
	end
	-- away from everything that is marked
	onDraw = function(d)
		if d.name ~= warn then return end
		for _, s in d.spots or { d.cframe.Position } do table.insert(marks, { at = s, lane = d.from and d.cframe, t = os.clock() }) end
		if id == "flood" then
			-- up on a raft; and back on it when a charging foe shoves them off
			task.delay(0.8, function()
				tp(d.spots[1] + Vector3.new(0, 4, 0))
				for _ = 1, 60 do
					task.wait(0.1)
					local root = p.Character and p.Character.PrimaryPart
					if root and ((root.Position - d.spots[1]) * FLAT).Magnitude > 3 and onDraw then tp(d.spots[1] + Vector3.new(0, 7.5, 0)) end
				end
			end)
			return
		end
		task.delay(0.35, function() -- a person's reaction, more or less
			for _ = 1, 200 do
				local r = room.size / 2 - 14
				local to = room.center + Vector3.new((math.random() * 2 - 1) * r, 5, (math.random() * 2 - 1) * r)
				local free = true
				for _, m in marks do
					if os.clock() - m.t > mind then continue end
					local off = m.lane and math.abs(m.lane:PointToObjectSpace(to).X) or ((to - m.at) * FLAT).Magnitude
					if off < far then free = false end
				end
				-- (nor onto other ice, which would crack in its turn)
				for _, item in h.set.items do
					if ((to - item.at) * FLAT).Magnitude < 7 then free = false end
				end
				if free then tp(to) return end
			end
		end)
	end
	setOff()
	task.wait((id == "cart" or id == "flood") and 13 or 9)
	onDraw = nil
	check(count(warn, since) > 0, ("%s: warns (%d times)"):format(id, count(warn, since)))
	check(#hits == 0, ("%s: misses a hero who steps away (%d hits)"):format(id, #hits))
	-- it holds its breath while a boon is picked
	ES:SetOwnerFrozen(p.UserId, true)
	task.wait(0.4)
	local from = os.clock()
	table.clear(hits)
	task.wait(5)
	check(#hits == 0 and count(warn, from) == 0, id .. ": stands still while a boon is picked")
	ES:SetOwnerFrozen(p.UserId, false)
	-- and ends with the fight
	untilTrue(20, function() killAll(room) return room.cleared end)
	task.wait(1)
	check(room.cleared, id .. ": the room clears")
	clean(id .. ", room cleared")
	from = os.clock()
	table.clear(hits)
	tp(at + Vector3.new(0, 3, 0))
	task.wait(4)
	check(#hits == 0 and count(warn, from) == 0, id .. ": harmless afterwards")
	stop()
end

local function stands(id: string, floor: number)
	local st, room, h = begin(id, floor, 6200 + floor)
	local at, foeAt, setOff = bait(id, h)
	local whole, weak = nil, nil
	local swimmer = nil
	if id == "flood" then
		-- what lives in the Works breathes water: two of the drier kind, and one that swims
		for i, kind in { "Brute", "Brute", "DrownedMiner" } do
			RC:AddToRoom(p, room.id, 1)
			local e = ES:Spawn(kind, room.center + Vector3.new(i * 3, 3, 0), floor, RM:RunId(p), { noElite = true })
			e:SetAttribute("RoomId", room.id)
			if i == 1 then whole = e elseif i == 2 then weak = e else swimmer = e end
		end
		put(swimmer, foeAt + Vector3.new(4, 0, 0))
	end
	for _, e in whole and {} or foesOf(room) do
		if e:GetAttribute("Elite") or e:GetAttribute("Buried") then continue end
		local row = (require(game.ReplicatedStorage.Shared.Enemies) :: any)[e:GetAttribute("EnemyId")]
		if row.Trick or row.Behavior == "barrier" or row.Ranged then continue end -- (a shell of ice, the ground over a digger: some shrug it off)
		if not whole then whole = e elseif not weak then weak = e end
	end
	if not whole then error("no ordinary foe") end
	put(whole, foeAt)
	local hum = whole:FindFirstChildOfClass("Humanoid") :: Humanoid
	local least = hum.Health
	local watch = hum.HealthChanged:Connect(function(v) least = math.min(least, v) end)
	local kills, xp = st.Kills or 0, st.XP
	if weak then
		put(weak, foeAt + Vector3.new(0.5, 0, 0));
		(weak:FindFirstChildOfClass("Humanoid") :: Humanoid).Health = 1
		task.wait(0.2)
	end
	tp(at + Vector3.new(0, 3, 0))
	task.wait(0.5)
	setOff()
	-- (rock falls near a hero, not always on them; the rest strike the first time)
	-- (the foes share the spot and may shove the hero off it: back they go)
	untilTrue(18, function()
		local root = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
		if id ~= "ceiling" and root and ((root.Position - at) * FLAT).Magnitude > 2 then tp(at + Vector3.new(0, 3, 0)) end
		return #hits > 0
	end)
	if #hits == 0 then
		local root = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
		log(("     nothing struck: paused %s, clock %s, frozen %s, choosing %s, downed %s, room cleared %s, live %s, hero %s from it, floor %s"):format(tostring(h.paused), tostring(h.clock),
			tostring(ES:IsOwnerFrozen(h.runId)), tostring(st.PendingOffer ~= nil), tostring(st.Downed), tostring(room.cleared), tostring(HZ:Active(p) == h),
			root and tostring(root.Position - at) or "gone", tostring(st.Floor)))
	end
	local full = TUNE[id].Hero
	check(#hits > 0 and math.abs(hits[1].share - full) < 0.01 and hits[1].by == Rules.SLAYER[id],
		("%s: a hero who stands there loses %.0f%% (%s; %.0f%% wanted)"):format(id, hits[1] and hits[1].share * 100 or 0, tostring(hits[1] and hits[1].by), full * 100))
	untilTrue(12, function() return least < hum.MaxHealth * 0.99 end)
	watch:Disconnect()
	local lost = 1 - least / hum.MaxHealth
	if swimmer then check(swimmer.Humanoid.Health == swimmer.Humanoid.MaxHealth, id .. ": a foe that swims loses nothing") end
	check(lost > full, ("%s: %s loses %.0f%% (%.0f%% a hit wanted)"):format(id, tostring(whole:GetAttribute("EnemyId")), lost * 100, full * TUNE.Foe * 100))
	if weak then check((st.Kills or 0) > kills and st.XP > xp, ("%s: a foe that dies of it counts (%d kills, %.0f XP)"):format(id, (st.Kills or 0) - kills, st.XP - xp)) end
	local close = false
	for i = 2, #hits do if hits[i].t - hits[i - 1].t < TUNE.Between - 0.05 then close = true end end
	check(not close, id .. ": never twice in a second")
	stop()
	clean(id .. ", run ended")
end

-- ===== the rest =====

local function rules()
	local st = toFloor(3, 6301)
	table.clear(hits)
	st.DerivedStats.Armor = 500
	check(HZ:Hurt(p, 0.12, "kegs") and #hits == 1 and math.abs(hits[1].share - 0.12) < 0.01, "armor makes no difference")
	check(not HZ:Hurt(p, 0.12, "vents") and #hits == 1, "a second source within a second does nothing")
	stop()
	-- lit when the run ends, and struck when the floor changes
	for _, how in { "run ended", "floor changed" } do
		local st2, room, h = begin("kegs", 4, how == "run ended" and 6302 or 6303)
		Combat:ApplyDamageToEnemy(h.set.items[1].model, 1, { attacker = p, dot = "burn" })
		check(not h.set.items[1].left, "a burn doesn't light a keg")
		Combat:ApplyDamageToEnemy(h.set.items[1].model, 1, { attacker = p })
		check(h.set.items[1].left, "a blow does")
		local t = os.clock()
		if how == "run ended" then
			RM:EndRun(p, "Quit")
		else
			RM:AdvanceFloor(p)
			untilTrue(15, function() return st2.Floor == 5 end)
		end
		task.wait(1.5)
		clean("a lit fuse, " .. how)
		check(#hits == 0 or how ~= "run ended", "nobody is hurt after the end")
		log(("     (%d blasts after it, room %d)"):format(count("KegBlast", t), room.id))
		stop()
	end
end

-- seeds: the same floors, goals and rooms as before, and the same hazards twice
local function deal()
	local st = toFloor(3, 6401)
	local keep = st.Seed
	local rooms, dealt, wrong, moved, fell, slowest = 0, 0, 0, 0, 0, 0
	local kinds, why = {}, {}
	for seed = 1, 8 do
		for _, floor in { 2, 3, 8, 14, 21, 26, 33 } do
			local fd = FG:Build(floor, seed, Vector3.new(-30000, 200, -30000))
			st.Seed = seed
			RG:Assign(p, fd, floor)
			local parts = #fd.model:GetDescendants()
			local goals = {}
			for id, r in fd.rooms do goals[id] = (r.goal or "") .. #r.spawnPoints .. tostring(r.roomType) end
			local function deal1(): { [any]: string }
				local t = os.clock()
				HZ:Assign(p, fd, floor)
				slowest = math.max(slowest, os.clock() - t)
				local out = {}
				for id, r in fd.rooms do
					local s = r.hazard or ""
					if r.hazardSet then
						for _, item in r.hazardSet.items do s ..= (" %.1f,%.1f"):format(item.at.X, item.at.Z) end
						if r.hazardSet.lane then s ..= tostring(r.hazardSet.lane.Position) end
					end
					out[id] = s
				end
				return out
			end
			local first = deal1()
			for id, r in fd.rooms do
				if goals[id] ~= (r.goal or "") .. #r.spawnPoints .. tostring(r.roomType) then moved += 1 end
				if plain(r) and not r.goal and floor >= 3 then rooms += 1 end
				if not r.hazard then continue end
				dealt += 1
				kinds[r.hazard] = (kinds[r.hazard] or 0) + 1
				if not plain(r) or r.goal or floor < 3 then wrong += 1 table.insert(why, "a wrong room") end
				if not table.find(Rules.kindsFor(floor), r.hazard) then fell += 1 end
				local place = wrongPlace(r)
				if place then wrong += 1 table.insert(why, r.hazard .. " " .. place) end
			end
			local again = deal1()
			for id, s in first do if again[id] ~= s then wrong += 1 table.insert(why, "not the same twice") end end
			-- the pact: every one of them
			st.Pacts = { Unquiet = true }
			HZ:Assign(p, fd, floor)
			for _, r in fd.rooms do
				if (plain(r) and not r.goal) ~= (r.hazard ~= nil) then wrong += 1 table.insert(why, "Unquiet missed a room") end
			end
			st.Pacts = {}
			for _, r in fd.rooms do if r.hazardSet then r.hazardSet.folder:Destroy() r.hazardSet = nil end end
			if #fd.model:GetDescendants() ~= parts then moved += 1 end
			fd.model:Destroy()
			task.wait()
		end
	end
	st.Seed = keep
	local s = {}
	for id, n in kinds do table.insert(s, id .. " " .. n) end
	check(moved == 0, ("layouts and goals are as they were (%d changed)"):format(moved))
	check(wrong == 0, ("deal: %d hazards in %d rooms (%s), %d wrong %s"):format(dealt, rooms, table.concat(s, ", "), wrong, table.concat(why, "; ", 1, math.min(#why, 6))))
	check(dealt > rooms * 0.18 and dealt < rooms * 0.42, ("about three in ten (%.0f%%)"):format(dealt / math.max(1, rooms) * 100))
	log(("     %d fell back to rock; the slowest floor took %.0f ms"):format(fell, slowest * 1000))
	stop()
end

local function shadeRoom(st) for _, r in st.Floor_.rooms do if r.shade then return r end end return nil end
local function haunted()
	prof.Shade = nil
	local st = toFloor(4, 6501)
	check(shadeRoom(st) == nil, "Haunted off: no shade on floor 4")
	stop()
	st = toFloor(3, 6501, { Haunted = true })
	check(shadeRoom(st) == nil, "Haunted: none on floor 3")
	stop()
	st = toFloor(9, 6501, { Haunted = true })
	local room = shadeRoom(st)
	check(room and room.shade.made and not room.goal and not room.hazard, "Haunted: one on floor 9, no goal or hazard with it")
	if room and enter(room) then
		local shade = nil
		for _, e in foesOf(room) do if e:GetAttribute("ShadeRoom") then shade = e end end
		check(shade, "it is there")
		local met = st.ShadeMet
		untilTrue(20, function() killAll(room) return room.cleared end)
		check(room.cleared and room.shade.beaten and st.ShadeMet == met, "it can be beaten, and a friend's may still come")
	end
	stop()
end

local function fightRoom(st): any
	for _, r in st.Floor_.rooms do
		if plain(r) and not r.goal and not r.shade and not r.hazard then return r end
	end
	error("no plain room")
end
local function purse()
	local withhold, held = PR.Withhold, 0
	PR.Withhold = function(self, e, rs, gold, boss)
		local left = withhold(self, e, rs, gold, boss)
		if left == nil then held += gold end
		return left
	end
	local ok, err = pcall(function()
		for _, how in { "off", "unhurt", "hurt" } do
			held = 0
			local st = toFloor(6, 6601, how ~= "off" and { Purse = true } or {})
			local room = fightRoom(st)
			enter(room)
			task.wait(1)
			local shield = p.Character:FindFirstChildOfClass("ForceField")
			if shield then shield:Destroy() end -- (a hero just arrived takes no harm for ten seconds)
			if how == "hurt" then HZ:Hurt(p, 0.1, "kegs") end
			local gold = st.Gold
			untilTrue(20, function() killAll(room) return room.cleared end)
			local got = st.Gold - gold -- (before any gold on the ground is picked up)
			task.wait(2.5)
			if how == "off" then
				check(held == 0 and st.Gold > gold, "Purse off: foes drop gold")
			elseif how == "hurt" then
				check(held > 0 and st.Gold == gold, ("Purse, hurt: nothing (%d)"):format(st.Gold - gold))
			else
				local wanted = math.floor(held * PR.TUNE.purse.Pay * RM:GoldMult(p))
				check(held > 0 and got == wanted and st.Gold == gold + got, ("Purse, unhurt: %d gold (%d wanted)"):format(got, wanted))
			end
			stop()
		end
	end)
	PR.Withhold = withhold
	if not ok then error(err) end
end

local function hotGround()
	for _, on in { false, true } do
		local st = toFloor(6, 6701, on and { HotGround = true } or {})
		local room = fightRoom(st)
		enter(room)
		hold(room)
		table.clear(hits)
		local at = room.center + Vector3.new(6, 5, 6)
		if on then
			for i = 1, 6 do
				tp(at + Vector3.new(i % 2 * 9, 0, 0))
				task.wait(0.9)
			end
			check(#PR:Fires(p) == 0 and #hits == 0, "Hot Ground: nothing under a hero who keeps moving")
		end
		tp(at + Vector3.new(0, 0, 12))
		task.wait(3.6)
		check((#PR:Fires(p) > 0) == on, on and "Hot Ground: it lights after 3 seconds" or "Hot Ground off: no fire")
		check(#hits == 0, "no harm before it burns")
		task.wait(2.5)
		check((#hits > 0) == on, ("and burns whoever stays (%d hits)"):format(#hits))
		untilTrue(20, function() killAll(room) return room.cleared end)
		task.wait(0.6)
		check(#PR:Fires(p) == 0, "out when the fight is won")
		stop()
	end
end

local function grudge()
	for _, on in { false, true } do
		local st = toFloor(6, 6801, on and { Grudge = true } or {})
		local room = fightRoom(st)
		enter(room)
		task.wait(1)
		local list = foesOf(room)
		for i, e in list do put(e, room.center + Vector3.new(i * 5 - 14, 1.5, 9)) end
		task.wait(0.3)
		if list[1] then (list[1]:FindFirstChildOfClass("Humanoid") :: Humanoid).Health = 0 end
		task.wait(0.4)
		local angry = 0
		for _, e in foesOf(room) do
			if ((e:GetAttribute("RalliedUntil") :: number?) or 0) > os.clock() then angry += 1 end
		end
		check((angry > 0) == on, ("Blood Grudge %s: %d of %d faster"):format(on and "on" or "off", angry, #foesOf(room)))
		untilTrue(20, function() killAll(room) return room.cleared end)
		stop()
	end
end

-- ===== play =====

local want = workspace:GetAttribute("HazardCases")
local function case(name: string, fn: () -> ())
	if want and not table.find(want:split(","), name) then return end
	log("-- " .. name)
	local ok, err = pcall(fn)
	if not ok then
		check(false, name .. ": TEST ERROR " .. tostring(err))
		stop()
	end
end
for _, id in { "ceiling", "kegs", "cart", "crystals", "ice", "vents", "flood" } do
	case(id, function() moves(id, FLOORS[id]) end)
	case(id, function() stands(id, FLOORS[id]) end)
end
case("rules", rules)
case("deal", deal)
case("Haunted", haunted)
case("Purse", purse)
case("HotGround", hotGround)
case("Grudge", grudge)

ES.EffectNear = effectNear
Combat.ApplyDamageToPlayer = hurt
log("ERRORS:\n" .. (#errors > 0 and table.concat(errors, "\n") or "none"))
log(bad == 0 and "ALL RIGHT" or ("%d BAD"):format(bad))
workspace:SetAttribute("HazardsDone", true)
