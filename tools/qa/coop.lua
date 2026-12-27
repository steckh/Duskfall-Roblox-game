-- Duskfall co-op test, server half (Studio only; not part of the game): two real
-- clients in one server. Party, shared run, boons, falling and raising, votes,
-- camps, raids on each other, and a friend who leaves.
--
-- Use: set the workspace attribute QAStore, put this in a Script in
-- ServerScriptService and coop_client.lua in a LocalScript in
-- StarterPlayerScripts (both in Edit), then from a plugin or the MCP:
--   StudioTestService:ExecuteMultiplayerTestAsync(2, "coop")
-- which returns the report. Delete both scripts before saving. It does nothing
-- in any other session. CoopCases "party,bonds,camp,raid,fresh,leave" narrows it
-- ("fresh": squads, a boss hall and weapon shines for two).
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
-- until both answer promptly
untilTrue(40, function()
	local fast = true
	for p in ready do
		local t = os.clock()
		looks[p] = nil
		order:FireClient(p, "look")
		if not untilTrue(3, function() return looks[p] end) or os.clock() - t > 0.4 then fast = false end
	end
	return fast
end)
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
	-- (a client that has just loaded answers slowly: say yes until it is heard)
	return untilTrue(15, function()
		if #PS:Members(a) == 2 and PS:Leader(b) == a then return true end
		task.wait(0.8)
		order:FireClient(b, "fire", "PartyAction", "accept", a.UserId)
		return false
	end)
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
		-- a foe counts for the quests of both, whoever fells it
		local QS = require(game.ServerScriptService.Server.QuestService)
		local bumped = { [a] = 0, [b] = 0 }
		local bump = QS._bump
		QS._bump = function(self, p, kind, n)
			if kind == "Kill" then bumped[p] += n end
			return bump(self, p, kind, n)
		end
		check(untilTrue(30, function() kill(a) return room.cleared end), "the room never cleared")
		task.wait(0.5)
		QS._bump = bump
		check(bumped[a] > 0 and bumped[a] == bumped[b], ("quests counted %d and %d foes"):format(bumped[a], bumped[b]))
	end)
	case("a stranger deals with each of them", function()
		local SG = require(game.ServerScriptService.Server.StrangerService)
		local function here() for _, r in rs(a).Floor_.rooms do if r.roomType == "stranger" then return r end end return nil end
		for f = 3, 14 do
			if here() then break end
			toFloor({ a, b }, f)
		end
		local room = here()
		if not check(room, "nobody met on ten floors") then return end
		room.stranger = "Broker"
		for i, p in { a, b } do tp(p, room.center + Vector3.new(i * 4 - 6, 4, 7)) end
		check(untilTrue(6, function() return room.entered and room.cleared end), "the room is not open")
		task.wait(0.6)
		local ga, gb = rs(a).Gold, rs(b).Gold
		RC:HandleInteract(a)
		order:FireClient(a, "fire", "StrangerDeal", 1)
		check(untilTrue(4, function() return rs(a).Gold > ga end), "the first deal gave nothing")
		check(rs(b).Gold == gb, "the friend was paid too")
		order:FireClient(b, "fire", "StrangerDeal", 1)
		check(untilTrue(4, function() return rs(b).Gold > gb end), "the friend can't deal")
		-- the prisoner's fight is everyone's, and one of them starts it
		rs(a).PaidHere, rs(b).PaidHere, room.settled, room.fought = nil, nil, nil, nil
		room.stranger = "Prisoner"
		local function boons(p) local n = 0 for _, k in rs(p).UpgradeStacks do n += k end return n end
		local ba, bb = boons(a), boons(b)
		order:FireClient(b, "fire", "StrangerDeal", 1)
		check(untilTrue(4, function() return not room.cleared end), "no fight")
		check(untilTrue(30, function() kill(a) return room.cleared end), "their captors never fall")
		check(untilTrue(5, function() return boons(a) > ba and boons(b) > bb end), ("boons for the fight: %d and %d"):format(boons(a) - ba, boons(b) - bb))
		toFloor({ a, b }, 2) -- where the next cases begin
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
-- ===== squads, boss halls and shines for two =====
if wanted("dress") then
	-- a body that was far away when it came into being is a hero once it is near
	case("friends stay dressed", function()
		quit({ a, b })
		PS:Handle(b, "leave")
		task.wait(1)
		check(look(a).dressed and look(b).dressed, "undressed in the castle")
		RM:StartRun(b, "Warrior", 77)
		check(untilTrue(15, function() return rs(b) and rs(b).Floor_ end), "no run for the second hero")
		task.wait(2)
		log("  b far away has " .. tostring(look(b).bodies))
		a:LoadCharacter() -- in the castle, while the other is thousands of studs away
		task.wait(9)
		log("  b after a came back " .. tostring(look(b).bodies))
		b:LoadCharacter()
		task.wait(9)
		quit({ a, b })
		task.wait(5)
		log("  a sees " .. tostring(look(a).bodies))
		log("  b sees " .. tostring(look(b).bodies))
		for i, p in { a, b } do
			local seen = {}
			for _ = 1, 6 do
				table.insert(seen, tostring(look(p).dressed))
				task.wait(0.5)
			end
			log("  dressed as " .. p.Name .. " sees it: " .. table.concat(seen, " "))
			check(not table.find(seen, "false") and table.find(seen, "true") ~= nil, (i == 1 and "the first" or "the second") .. " hero sees a bare friend")
		end
	end)
end
if wanted("fresh") then
	local FS, HZ, MS, COS = require(SSS.FoeSquads), require(SSS.Hazards), require(SSS.MasteryService), require(SSS.CosmeticService)
	case("a squad against two", function()
		if not rs(a) then
			if #PS:Members(a) < 2 then check(party(), "no party") end
			if not check(goDown(), "no shared run") then return end
		end
		local pick = FS.Pick
		FS.Pick = function(fl, count, r) return pick(fl, math.max(count, 5), r, true) end
		toFloor({ a, b }, 10)
		local room
		for _, r in rs(a).Floor_.rooms do
			if not r.isExit and not r.isSpawn and not r.shade and (r.roomType == nil or r.roomType == "combat") then room = r break end
		end
		room.hazardSet, room.goal = nil, nil
		tp(a, room.center + Vector3.new(-6, 4, 12))
		tp(b, room.center + Vector3.new(6, 4, 12))
		local squad = {}
		untilTrue(10, function()
			squad = {}
			for _, e in foes(a) do if e:GetAttribute("Squad") then table.insert(squad, e) end end
			return #squad > 1
		end)
		FS.Pick = pick
		if not check(#squad > 1, "no squad") then return end
		table.sort(squad, function(x, y) return (tonumber(x:GetAttribute("UID")) or 0) < (tonumber(y:GetAttribute("UID")) or 0) end)
		local low = { [a] = 1, [b] = 1 }
		local t = os.clock()
		while os.clock() - t < 7 do
			task.wait(0.1)
			for _, p in { a, b } do
				low[p] = math.min(low[p], hum(p).Health / hum(p).MaxHealth)
				hum(p).Health = hum(p).MaxHealth
			end
		end
		log(("  %s and %d more; one blow cost them at most %.0f%% and %.0f%%"):format(tostring(squad[1]:GetAttribute("EnemyId")), #squad - 1, (1 - low[a]) * 100, (1 - low[b]) * 100))
		check(look(a).foes > 0 and look(b).foes > 0, "a client sees no foes")
		Combat:ApplyDamageToEnemy(squad[1], 1e7, { attacker = b })
		task.wait(0.3)
		local dazed = 0
		for i = 2, #squad do if (squad[i]:GetAttribute("StunnedUntil") or 0) > os.clock() then dazed += 1 end end
		check(dazed == #squad - 1, dazed .. " of " .. (#squad - 1) .. " falter")
		check(untilTrue(30, function() kill(a) return room.cleared end), "the room never cleared")
	end)
	case("a boss hall for two", function()
		if not check(rs(a), "no run") then return end
		toFloor({ a, b }, 15)
		local room = rs(a).Floor_.rooms[rs(a).Floor_.exitRoomId]
		for _, r in rs(a).Floor_.rooms do if not r.isExit then r.entered, r.cleared = true, true end end
		tp(a, room.center + Vector3.new(-5, 4, 16))
		tp(b, room.center + Vector3.new(5, 4, 16))
		local boss
		untilTrue(10, function() for _, e in foes(a) do if e:GetAttribute("IsBoss") then boss = e end end return boss end)
		if not check(boss, "no boss") then return end
		task.wait(1)
		local h = boss:FindFirstChildOfClass("Humanoid")
		h.Health = h.MaxHealth * 0.48
		check(untilTrue(5, function() return HZ:Active(a) ~= nil end), "the hall never woke")
		check(HZ:Active(b) == HZ:Active(a), "only one of them is in it")
		local t = os.clock()
		while os.clock() - t < 6 do
			task.wait(0.1)
			for _, p in { a, b } do hum(p).Health = hum(p).MaxHealth end
			if h.Health > 0 then h.Health = math.max(h.Health, h.MaxHealth * 0.4) end
		end
		check(untilTrue(20, function() kill(a) return room.cleared end), "the hall never cleared")
		task.wait(0.6)
		check(HZ:Active(a) == nil and HZ:Active(b) == nil and HZ:Props() == 0, "the hall goes on after the fight")
	end)
	case("mastery is each one's own, and a friend sees the shine", function()
		if not check(rs(a), "no run") then return end
		local mine, theirs = MS.Book(DS:Get(a)), MS.Book(DS:Get(b))
		local fam = require(game.ReplicatedStorage.Shared.Weapons).familyOf(rs(b).WeaponId)
		local x, y = mine[fam] or 0, theirs[fam] or 0
		local e = require(SSS.EnemyService):Spawn("Skeleton", root(b).Position + Vector3.new(0, 2, 8), 1, RM:RunId(a), { noElite = true })
		task.wait(0.3)
		Combat:ApplyDamageToEnemy(e, 1e8, { attacker = b })
		task.wait(0.5)
		check((theirs[fam] or 0) == y + 1 and (mine[fam] or 0) == x, ("counted %d and %d"):format((theirs[fam] or 0) - y, (mine[fam] or 0) - x))
		theirs[fam] = 3000
		COS:Equip(b, "ShineDuskglass")
		check(untilTrue(8, function() return look(a).shine end), "the friend does not see it")
	end)
end
-- ===== bonds, combined abilities, signals =====
if wanted("bonds") then
	case("bonds between two real heroes", function()
		if not rs(a) then
			if #PS:Members(a) < 2 then check(party(), "no party") end
			if not check(goDown(), "no shared run") then return end
		end
		local BS, AS = require(SSS.BondService), require(SSS.AbilityService)
		local ES = require(SSS.EnemyService)
		toFloor({ a, b }, 2)
		local spot = rs(a).Floor_.spawnCFrame.Position
		tp(a, spot + Vector3.new(0, 1, 0))
		tp(b, spot + Vector3.new(6, 1, 0))
		task.wait(1)
		for _, p in { a, b } do rs(p).Level = 6 end
		US:Grant(a, rs(a), "Tether")
		check(BS:PartnerOf(a) == b, "bound to nobody")
		task.wait(1)
		check(BS:Guard(a) > 0 and BS:Guard(b) > 0, "Tether guards only one")
		check(look(b).cord, "the friend's client sees no cord")
		check(not BS:Pick(a, rs(a), nil, { Float = function() return 0 end, Pick = function(_, l) return l[1] end }), "offered a second bond")
		check(BS:Pick(b, rs(b), nil, { Float = function() return 0 end, Pick = function(_, l) return l[1] end }) ~= nil, "the friend is offered none")
		-- lightning through three foes
		local foe = {}
		for i = 1, 3 do
			local e = ES:Spawn("Skeleton", spot + Vector3.new(4 + i * 5, 2, 10), 2, RM:RunId(a), { noElite = true })
			local h = e:FindFirstChildOfClass("Humanoid")
			h.MaxHealth, h.Health = 1e5, 1e5
			e.PrimaryPart.Anchored = true
			foe[i] = e
		end
		task.wait(0.5)
		BS:Landed(a, "FrostNova", foe[1], 200)
		BS:Landed(b, "Thunderstorm", foe[1], 200)
		task.wait(1)
		local struck = 0
		for i = 2, 3 do if foe[i]:FindFirstChildOfClass("Humanoid").Health < 1e5 - 1 then struck += 1 end end
		check(struck >= 1, "Conduct jumps to nobody")
		log("  Conduct struck " .. struck .. " others")
		for _, two in { { "FrostNova", "Meteor" }, { "Meteor", "Thunderstorm" }, { "PoisonFlask", "Meteor" }, { "Meteor", "Leap" }, { "HolyLight", "Hex" } } do
			task.wait(3.2)
			BS:Landed(a, two[1], foe[1], 50)
			BS:Landed(b, two[2], foe[1], 50)
		end
		task.wait(1)
		check((look(a).combos or 0) >= 5 and (looks[a].words or 0) >= 1, "client a saw " .. tostring(looks[a].combos) .. " combos")
		for _, e in foe do e:Destroy() end
		-- a word and a gesture
		order:FireClient(a, "fire", "Signal", "look", root(a).Position + Vector3.new(8, -2, 0))
		check(untilTrue(3, function() return look(b).signal == "look" end), "the friend gets no signal")
		task.wait(1)
		order:FireClient(b, "fire", "Signal", "wave")
		check(untilTrue(3, function() return look(a).signal == "wave" end), "the friend gets no wave")
		check((look(a).button) == true, "no signal button")
		rs(a).UpgradeStacks.Tether = nil
	end)
	case("a title for two", function()
		local prof = DS:Get(a)
		prof.Friends, DS:Get(b).Friends = nil, nil
		local BS = require(SSS.BondService)
		for _ = 1, 9 do BS:Together(RM:MembersOf(RM:RunId(a)), "B") end
		check(BS:TitleFor(a) == nil, "too early")
		BS:Together(RM:MembersOf(RM:RunId(a)), "B")
		check(BS:TitleFor(a) == "Sworn" and BS:TitleFor(b) == "Sworn", "no title: " .. tostring(BS:TitleFor(a)))
		check(hum(b).DisplayName:find(", Sworn", 1, true), "not by the name: " .. hum(b).DisplayName)
		task.wait(0.5)
		check(untilTrue(3, function() return look(a).title == "Sworn" end), "the friend's client isn't told")
	end)
	case("Last Breath when a friend falls", function()
		US:Grant(a, rs(a), "LastBreath")
		local was = rs(a).Modifiers.DamageMult
		check(fell(b), "never fell")
		check(rs(a).Modifiers.DamageMult > was * 1.2, "no more damage")
		task.wait(1)
		tp(a, root(b).Position + Vector3.new(3, 0, 0))
		task.wait(0.6)
		order:FireClient(a, "revive", b)
		check(untilTrue(6, function() return not rs(b).Downed end), "can't raise them")
	end)
	if want then quit({ a, b }) end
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
		-- (only from beside the own fire)
		tp(a, rs(a).Floor_.rooms[rs(a).Floor_.spawnRoomId].camp.fire + Vector3.new(-6, 4, 0))
		task.wait(1)
		order:FireClient(a, "fire", "CampAction", "camps")
		local n = nil
		untilTrue(12, function()
			local c = look(a).camps
			for i, v in c and c.camps or {} do if v.tag == "live" then n = i end end
			return n
		end)
		if not n then
			local c, r0 = looks[a] and looks[a].camps, rs(a).Floor_.rooms[rs(a).Floor_.spawnRoomId]
			local tags = {}
			for _, v in c and c.camps or {} do table.insert(tags, v.name .. ":" .. tostring(v.tag)) end
			log(("  camps: %s, why %s, now %s; a is %.0f from the fire; b: fight %s, choosing %s, raids on %s, floor %s"):format(table.concat(tags, ","),
				tostring(c and c.why), tostring(CR:WhyNot(a)), r0.camp and (root(a).Position - r0.camp.fire).Magnitude or -1, tostring(RC:FightOn(b)),
				tostring(US:IsChoosing(b)), tostring(CSV:RaidsOn(b)), tostring(rs(b).Floor)))
		end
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
		check(untilTrue(25, function() return CR:Of(a) and CR:Of(b) end), "no raid: " .. tostring(CR:WhyNot(a)) .. ", camps " .. tostring(looks[a].camps and #looks[a].camps.camps))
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
