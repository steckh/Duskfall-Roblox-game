-- Duskfall co-op test, server half (Studio only; not part of the game): two real
-- clients in one server. Party, shared run, boons, falling and raising, votes,
-- camps, raids on each other, and a friend who leaves.
--
-- Use: set the workspace attribute QAStore, put this in a Script in
-- ServerScriptService and coop_client.lua in a LocalScript in
-- StarterPlayerScripts (both in Edit), then from a plugin or the MCP:
--   StudioTestService:ExecuteMultiplayerTestAsync(2, "coop")
-- which returns the report. Delete both scripts before saving. It does nothing
-- in any other session. CoopCases "party,camp,raid,leave" narrows it.
local STS = game:GetService("StudioTestService")
if not game:GetService("RunService"):IsStudio() then return end
local okArgs, args = pcall(function() return STS:GetTestArgs() end)
if not okArgs or args ~= "coop" then return end
local Players = game:GetService("Players")
local CS = game:GetService("CollectionService")
local order = Instance.new("RemoteEvent")
order.Name = "QAOrder"
order.Parent = game:GetService("ReplicatedStorage")

local lines, bad = {}, 0
local errors, seenErr = {}, {}
local function note(e: string) if not seenErr[e] then seenErr[e] = true table.insert(errors, e) end end
local function log(s: string) table.insert(lines, ("%4d  %s"):format(os.clock(), s)) print("[coop] " .. s) end
local ended = false
local function finish(why: string)
	if ended then return end
	ended = true
	log("ERRORS:\n" .. (#errors > 0 and table.concat(errors, "\n") or "none"))
	log(why .. ": " .. (bad == 0 and "ALL RIGHT" or bad .. " BAD"))
	STS:EndTest(table.concat(lines, "\n"))
end
task.delay(workspace:GetAttribute("CoopLimit") or 600, function() bad += 1 finish("TIME UP") end)
game:GetService("LogService").MessageOut:Connect(function(msg, kind)
	if msg:find("ContentId", 1, true) then return end -- (pictures of the tester's own avatar)
	if kind == Enum.MessageType.MessageError or (kind == Enum.MessageType.MessageWarning and not msg:find("exture")) then
		note((kind == Enum.MessageType.MessageError and "server E: " or "server W: ") .. msg:sub(1, 220))
	end
end)

local SSS = game.ServerScriptService:WaitForChild("Server")
local RM, DS, RC = require(SSS.RunManager), require(SSS.DataService), require(SSS.RoomController)
local PS, CSV, CR = require(SSS.PartyService), require(SSS.CampService), require(SSS.CampRaids)
local Combat, US = require(SSS.CombatService), require(SSS.UpgradeService)
local Camps = require(game.ReplicatedStorage.Shared.Camps)

local ready, looks = {}, {}
order.OnServerEvent:Connect(function(p, what, data)
	if what == "ready" then ready[p] = true
	elseif what == "look" then looks[p] = data
	elseif what == "say" then log(p.Name .. ": " .. tostring(data))
	elseif what == "error" then note(p.Name .. " E: " .. tostring(data)) end
end)

local why: { string } = {}
local function check(fine: any, what: string): boolean if not fine then table.insert(why, what) end return fine and true or false end
local function untilTrue(secs: number, fn: () -> any): boolean
	local t = os.clock()
	while os.clock() - t < secs do
		if fn() then return true end
		task.wait(0.1)
	end
	return fn() and true or false
end
local want = workspace:GetAttribute("CoopCases")
local function wanted(part: string): boolean return not want or table.find(want:split(","), part) ~= nil end
local function case(name: string, fn: () -> ())
	why = {}
	local ok, err = pcall(fn)
	if not ok then table.insert(why, "TEST ERROR " .. tostring(err)) end
	if #why > 0 then bad += 1 end
	log(name .. ": " .. (#why == 0 and "ok" or "BAD: " .. table.concat(why, "; ")))
end
local function hum(p: Player): Humanoid return (p.Character :: any):FindFirstChildOfClass("Humanoid") end
local function root(p: Player): BasePart return (p.Character :: any).HumanoidRootPart end
local function tp(p: Player, at: Vector3)
	pcall(function() p:RequestStreamAroundAsync(at, 5) end)
	root(p).AssemblyLinearVelocity = Vector3.zero
	root(p).CFrame = CFrame.new(at)
end
local function look(p: Player): any
	looks[p] = nil
	order:FireClient(p, "look")
	untilTrue(6, function() return looks[p] end)
	return looks[p] or {}
end
local function rs(p: Player): any return RM:GetRunState(p) end
local function foes(p: Player): { any }
	local out = {}
	for _, e in CS:GetTagged("Enemy") do
		local h = e:FindFirstChildOfClass("Humanoid")
		if e:GetAttribute("RunOwnerUserId") == RM:RunId(p) and h and h.Health > 0 then table.insert(out, e) end
	end
	return out
end
local function kill(p: Player) for _, e in foes(p) do e:FindFirstChildOfClass("Humanoid").Health = 0 end end
local function quit(list: { Player })
	for _, p in list do
		order:FireClient(p, "rest")
		pcall(function() if rs(p) then RM:EndRun(p, "Quit") end end)
	end
	task.wait(1)
	for _, p in list do pcall(function() RM:HandleRespawnChoice(p, "hub") end) end
	task.wait(3)
end
-- everyone of a run on `floor`, no goals, no level-ups
local function toFloor(list: { Player }, floor: number)
	for _, p in list do rs(p).XPToNext = 1e9 end
	if rs(list[1]).Floor ~= floor then
		for _, p in list do rs(p).Floor = floor - 1 end
		RM:AdvanceFloor(list[1])
	end
	assert(untilTrue(25, function() return rs(list[1]).Floor == floor and rs(list[1]).Floor_ end), "no floor " .. floor)
	assert(untilTrue(15, function()
		for _, p in list do if root(p).Anchored then return false end end
		return not RM:IsMoving(list[1])
	end), "still held on floor " .. floor)
	for _, r in rs(list[1]).Floor_.rooms do r.goal = nil end
	task.wait(0.5)
end
local function clearAll(p: Player)
	local fd = rs(p).Floor_
	for _ = 1, 3 do
		for _, r in fd.rooms do
			if r.cleared then continue end
			tp(p, r.center + Vector3.new(0, 5, 12))
			untilTrue(6, function() return r.entered end)
			untilTrue(30, function() kill(p) return r.cleared end)
		end
	end
	return fd.rooms[fd.exitRoomId]
end
-- take blows until the hero falls
local function fell(p: Player): boolean
	return untilTrue(6, function()
		if rs(p).Downed then return true end
		rs(p).LastStandUsed = true
		rs(p).Modifiers.DodgeChance = 0
		Combat:ApplyDamageToPlayer(p, 1e6, root(p).Position + Vector3.new(0, 0, 5))
		return rs(p).Downed
	end)
end

if not untilTrue(150, function()
	local n = 0
	for p in ready do if DS:Get(p) and p.Character and p.Character:FindFirstChild("HumanoidRootPart") then n += 1 end end
	return n >= 2
end) then
	bad += 1
	finish("THE CLIENTS NEVER GOT READY (" .. #Players:GetPlayers() .. " players)")
	return
end
local list = Players:GetPlayers()
table.sort(list, function(x, y) return x.Name < y.Name end)
local a, b = list[1], list[2]
log(("%s (%d) and %s (%d) are in"):format(a.Name, a.UserId, b.Name, b.UserId))
for _, p in { a, b } do
	local prof = DS:Get(p)
	prof.TutorialDone, prof.HeroPicked, prof.SeenIntro = true, true, true
	prof.UnlockedClasses.Mage = true
	prof.Store = prof.Store or {}
	prof.Store.Feathers = 0
	if rs(p) then RM:EndRun(p, "Quit") end
end
task.wait(4)

-- ===== party and a shared run =====
local function party()
	order:FireClient(a, "fire", "PartyAction", "invite", b.UserId)
	task.wait(0.6)
	order:FireClient(b, "fire", "PartyAction", "accept", a.UserId)
	return untilTrue(4, function() return #PS:Members(a) == 2 and PS:Leader(b) == a end)
end
local function goDown(): boolean
	order:FireClient(a, "fire", "StartRun", "Warrior", 4242)
	return untilTrue(30, function() return rs(a) and rs(b) and rs(a).Floor_ and rs(b).Floor_ and not RM:IsMoving(a) end)
end
if wanted("party") then
	case("party by invite", function() check(party(), "no party") end)
	case("only the leader starts", function()
		order:FireClient(b, "fire", "StartRun", "Warrior", 1)
		task.wait(1.5)
		check(not rs(b), "the other one started alone")
	end)
	case("down together", function()
		if not check(goDown(), "no shared run") then return end
		check(RM:RunId(a) == RM:RunId(b) and rs(a).Floor_ == rs(b).Floor_, "two different floors")
		check(untilTrue(10, function() return not root(a).Anchored and not root(b).Anchored end), "still held")
		check((root(a).Position - root(b).Position).Magnitude < 20, "far apart")
		for _, p in { a, b } do
			local l = look(p)
			check(l.ground, p.Name .. " sees no ground")
			check(l.others == 1, p.Name .. " doesn't see the friend")
			log("  " .. p.Name .. " sees: " .. table.concat(l.guis or {}, ","))
		end
	end)
	case("a fight, both swinging", function()
		toFloor({ a, b }, 2)
		local fd = rs(a).Floor_
		local room
		for _, r in fd.rooms do if not r.isSpawn and not r.isExit and (r.roomType == nil or r.roomType == "combat") then room = r break end end
		tp(a, room.center + Vector3.new(0, 4, 8))
		tp(b, room.center + Vector3.new(4, 4, 8))
		check(untilTrue(6, function() return #foes(a) > 0 end), "no foes")
		local before = 0
		for _, e in foes(a) do local h = e:FindFirstChildOfClass("Humanoid") h.MaxHealth = 1e5 h.Health = 1e5 before += 1e5 end
		check(look(b).foes > 0, "the second client sees no foes")
		for _, p in { a, b } do
			hum(p).MaxHealth = 1e6 hum(p).Health = 1e6
			local r = foes(a)[1].PrimaryPart
			tp(p, r.Position + Vector3.new(p == a and 5 or -5, 1, 0))
			local sum = 0
			for _, e in foes(a) do sum += e:FindFirstChildOfClass("Humanoid").Health end
			order:FireClient(p, "fight")
			check(untilTrue(10, function()
				local s = 0
				for _, e in foes(a) do s += e:FindFirstChildOfClass("Humanoid").Health end
				return s < sum - 1
			end), p.Name .. "'s blows land on nothing")
			order:FireClient(p, "rest")
			task.wait(0.5)
		end
		-- one picks a boon, the other fights on
		rs(b).XPToNext = 10
		RM:_awardXP(b, rs(b), 12)
		check(untilTrue(4, function() return US:IsChoosing(b) end), "no boon for the second hero")
		check(not US:IsChoosing(a), "the first hero is held too")
		task.wait(1.5)
		check(look(b).offered >= 1, "the second client was offered nothing")
		local at = foes(a)[1].PrimaryPart.Position
		task.wait(2)
		check(#foes(a) == 0 or US:IsChoosing(b), "lost the offer")
		local Upgrades = require(game.ReplicatedStorage.Shared.Upgrades)
		for id, up in Upgrades do if type(up) == "table" and up.Id and US:IsChoosing(b) then US:HandleSelect(b, id) end end
		check(not US:IsChoosing(b), "the boon can't be picked")
		rs(b).XPToNext = 1e9
		check(untilTrue(30, function() kill(a) return room.cleared end), "the room never cleared")
	end)
	case("fallen and raised by a friend", function()
		tp(a, rs(a).Floor_.spawnCFrame.Position + Vector3.new(0, 1, 0))
		tp(b, rs(a).Floor_.spawnCFrame.Position + Vector3.new(4, 1, 0))
		task.wait(1)
		if not check(fell(b), "never fell") then return end
		check(b:GetAttribute("Downed") == true and root(b).Anchored, "not lying down")
		task.wait(1.2)
		order:FireClient(a, "revive", b)
		check(untilTrue(6, function() return not rs(b).Downed end), "holding Revive does nothing")
		task.wait(0.5)
		check(not root(b).Anchored and hum(b).Health > hum(b).MaxHealth * 0.3 and not root(b):FindFirstChild("RevivePrompt"), "not properly up")
	end)
	case("carried down the stairs", function()
		local way = clearAll(a)
		check(way.cleared, "the exit is shut")
		tp(b, way.center + Vector3.new(6, 4, 0))
		check(fell(b), "never fell")
		tp(a, way.exitDoor.Position + Vector3.new(0, 1, 0))
		check(untilTrue(25, function() return rs(a) and rs(a).Floor == 3 and rs(a).Floor_ end), "a fallen friend holds up the stairs")
		check(untilTrue(10, function() return rs(b) and not rs(b).Downed and not root(b).Anchored end), "the friend is still down")
		check(rs(b) and rs(b).Floor == 3 and (root(a).Position - root(b).Position).Magnitude < 25, "left behind")
	end)
	case("the stairs wait for a friend", function()
		toFloor({ a, b }, 3)
		local way = clearAll(a)
		tp(b, rs(a).Floor_.spawnCFrame.Position + Vector3.new(0, 1, 0))
		tp(a, way.exitDoor.Position + Vector3.new(0, 1, 0))
		task.wait(4)
		check(rs(a).Floor == 3, "gone without the friend")
		tp(b, way.exitDoor.Position + Vector3.new(2, 1, 0))
		check(untilTrue(10, function() return rs(a).Floor == 4 and rs(a).Floor_ end), "both said yes and nothing happens")
	end)
	case("a friend who never says yes", function()
		toFloor({ a, b }, 4)
		local way = clearAll(a)
		tp(b, rs(a).Floor_.spawnCFrame.Position + Vector3.new(0, 1, 0))
		tp(a, way.exitDoor.Position + Vector3.new(0, 1, 0))
		check(untilTrue(32, function() return rs(a).Floor == 5 and rs(a).Floor_ end), "waits for ever")
		check(untilTrue(10, function() return rs(b).Floor == 5 and not root(b).Anchored and look(b).ground end), "the friend fell behind")
	end)
end
if wanted("camp") then
	if not rs(a) then case("party again", function() check(#PS:Members(a) == 2 or party(), "no party") check(goDown(), "no run") end) end
	local roll = CSV.Roll
	case("asleep together, and monsters come", function()
		toFloor({ a, b }, 6)
		CSV.Roll = function() return 0 end
		local room = rs(a).Floor_.rooms[rs(a).Floor_.spawnRoomId]
		for i, p in { a, b } do
			hum(p).Health = hum(p).MaxHealth * 0.4
			tp(p, room.camp.fire + Vector3.new(i == 1 and -6 or 6, 4, 0))
		end
		task.wait(1)
		for _, p in { a, b } do order:FireClient(p, "fire", "CampAction", "sleep") end
		check(untilTrue(4, function() return root(a).Anchored and root(b).Anchored end), "not both asleep")
		check(untilTrue(16, function() return #foes(a) > 0 end), "nobody came")
		check(untilTrue(6, function() return not root(a).Anchored and not root(b).Anchored end), "a sleeper can't get up")
		check(untilTrue(40, function() kill(a) return not RC:FightOn(a) and #foes(a) == 0 end), "the fight never ends")
		CSV.Roll = roll
	end)
	case("raiding a camp together", function()
		order:FireClient(b, "fire", "CampAction", "camps")
		task.wait(3)
		order:FireClient(a, "fire", "CampAction", "camps")
		check(untilTrue(12, function() local c = look(a).camps return c and #c.camps >= 1 end), "no camps on the list")
		order:FireClient(a, "fire", "CampAction", "raid", 1)
		check(untilTrue(25, function() return CR:Of(a) and CR:Of(b) end), "not both on the raid")
		check(untilTrue(10, function() return not root(a).Anchored and not root(b).Anchored end), "still held")
		check((root(a).Position - root(b).Position).Magnitude < 40, "far apart")
		check(look(a).ground and look(b).ground, "no ground on a client")
		local r = CR:Of(a)
		if r then
			-- the second one falls on the raid: that costs no life
			hum(b).Health = 1
			untilTrue(6, function() Combat:ApplyDamageToPlayer(b, 1e6, root(b).Position + Vector3.new(0, 0, 5)) return r.heroOf[b].out end)
			check(r.heroOf[b].out and not b:GetAttribute("Downed"), "a raid took a life")
			CR:Close(r, "time")
		end
		check(untilTrue(10, function() return not CR:Of(a) and not CR:Of(b) end), "the raid never ends")
		check(untilTrue(10, function() return not root(a).Anchored and not root(b).Anchored end), "held after the raid")
		check(look(a).ground and look(b).ground, "not back on the floor")
		check(not rs(b).Downed and rs(b).Alive, "the second hero is still down")
	end)
	case("both fall", function()
		fell(b)
		fell(a)
		order:FireClient(a, "fire", "ReviveChoice", "giveup")
		order:FireClient(b, "fire", "ReviveChoice", "giveup")
		check(untilTrue(30, function() return not rs(a) and not rs(b) end), "the run goes on without anyone")
		task.wait(2)
		for _, p in { a, b } do order:FireClient(p, "fire", "RespawnChoice", "hub") end
		check(untilTrue(15, function()
			return a.Character and b.Character and hum(a) and hum(b) and hum(a).Health > 0 and hum(b).Health > 0 and look(a).ground and look(b).ground
		end), "not back home on their feet")
		check(#RM:RunIds() == 0 and #CS:GetTagged("Enemy") == 0, "something of the run is left")
	end)
	CSV.Roll = roll
end

-- ===== against each other =====
if wanted("raid") then
	quit({ a, b })
	if #PS:Members(a) > 1 then order:FireClient(b, "fire", "PartyAction", "leave") task.wait(1) end
	local function apart()
		order:FireClient(a, "fire", "StartRun", "Warrior", 11)
		order:FireClient(b, "fire", "StartRun", "Mage", 12)
		assert(untilTrue(30, function() return rs(a) and rs(b) and rs(a).Floor_ and rs(b).Floor_ end), "no two runs")
		task.wait(1)
		toFloor({ a }, 6)
		toFloor({ b }, 6)
	end
	local function call(): any
		order:FireClient(a, "fire", "CampAction", "camps")
		local n = nil
		untilTrue(12, function()
			local c = look(a).camps
			for i, v in c and c.camps or {} do if v.tag == "live" then n = i end end
			return n
		end)
		if not check(n, "the other camp isn't on the list") then return nil end
		order:FireClient(a, "fire", "CampAction", "raid", n)
		check(untilTrue(25, function() return CR:Of(a) and CR:Of(b) == CR:Of(a) end), "no raid")
		return CR:Of(a)
	end
	case("raiding a friend's camp", function()
		apart()
		check(rs(a).Floor_ ~= rs(b).Floor_, "one floor")
		rs(b).Gold = 500
		local gold = rs(a).Gold
		local r = call()
		if not r then return end
		check(untilTrue(12, function() return r.grace <= 0 and not root(a).Anchored and not root(b).Anchored end), "never begins")
		check(look(a).ground and look(b).ground and look(a).others == 1, "the raider doesn't see the camp")
		-- blows through the real attack message
		tp(b, r.fire + Vector3.new(10, 4, 0))
		tp(a, r.fire + Vector3.new(6, 4, 0))
		local before = hum(b).Health
		order:FireClient(a, "fight", b)
		check(untilTrue(10, function() return hum(b).Health < before - 1 end), "the raider's sword does nothing")
		local mine = hum(a).Health
		order:FireClient(b, "fight", a)
		check(untilTrue(12, function() return hum(a).Health < mine - 1 end), "the defender's shots do nothing")
		order:FireClient(b, "rest")
		hum(a).Health = hum(a).MaxHealth
		check(untilTrue(25, function()
			if not r.heroOf[b].out then root(a).CFrame = CFrame.new(root(b).Position + Vector3.new(-4, 0.5, 0)) end
			return r.heroOf[b].out
		end), "the defender can't be beaten")
		order:FireClient(a, "rest")
		tp(a, r.fire + Vector3.new(3, 4, 0))
		check(untilTrue(20, function()
			if (root(b).Position - r.fire).Magnitude < 25 and not r.heroOf[b].out then tp(b, r.fire + Vector3.new(0, 4, 32)) end
			return r.state.taken
		end), "the ember can't be taken")
		tp(a, r.way + Vector3.new(0, 4, 0))
		check(untilTrue(5, function() return not CR:Of(a) and not CR:Of(b) end), "no end to it")
		check(rs(a).Gold == gold + 50 and rs(b).Gold == 450, ("gold: raider %d to %d, camp 500 to %d"):format(gold, rs(a).Gold, rs(b).Gold))
		check(untilTrue(10, function() return not root(a).Anchored and not root(b).Anchored end), "still held")
		check(look(a).ground and look(b).ground, "not back on their floors")
		check(rs(b).Alive and not rs(b).Downed, "the defender is lost")
	end)
	quit({ a, b })
end
if wanted("leave") then
	case("the other side leaves the game", function()
		quit({ a, b })
		if #PS:Members(a) > 1 then PS:Handle(b, "leave") task.wait(0.5) end
		if #PS:Members(a) < 2 then
			-- together this time: a friend who goes in the middle of a fight, held
			-- up by nothing
			task.wait(10) -- (the same hero can't be asked again at once)
			check(party(), "no party")
		end
		check(goDown(), "no run")
		toFloor({ a, b }, 6)
		local room = rs(a).Floor_.rooms[rs(a).Floor_.spawnRoomId]
		tp(a, room.camp.fire + Vector3.new(-6, 4, 0))
		tp(b, room.camp.fire + Vector3.new(6, 4, 0))
		task.wait(1)
		order:FireClient(a, "fire", "CampAction", "camps")
		untilTrue(12, function() local c = look(a).camps return c and #c.camps >= 1 end)
		order:FireClient(a, "fire", "CampAction", "raid", 1)
		check(untilTrue(25, function() return CR:Of(a) and CR:Of(b) end), "no raid")
		task.wait(2)
		order:FireClient(b, "leave")
		check(untilTrue(15, function() return b.Parent == nil end), "never left")
		task.wait(2)
		check(rs(a) and rs(a).Alive, "the run ended with them")
		if CR:Of(a) then CR:Close(CR:Of(a), "time") end
		check(untilTrue(10, function() return not CR:Of(a) and not root(a).Anchored end), "stuck on the raid")
		check(#RM:Members(a) == 1 and #PS:Members(a) == 1, "a ghost in the party")
		local way = clearAll(a)
		check(way.cleared, "a room can't be won alone")
		tp(a, way.exitDoor.Position + Vector3.new(0, 1, 0))
		check(untilTrue(12, function() return rs(a).Floor == 7 and rs(a).Floor_ end), "waits for the one who left")
	end)
end
finish("DONE")
