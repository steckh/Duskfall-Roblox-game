-- Duskfall QA: the Weekly Descent's rules and the Boss Rush (Studio only; not
-- part of the game). Solo. Every rule gets a floor 6 run and is measured; the
-- rush is run from the first hall to the last with bosses that fall at once.
--
-- Set the workspace attribute QAStore before Play, then put this in a Script in
-- ServerScriptService. ContestCases "Giants,rush" narrows it. Results: workspace
-- attribute ContestLog, ContestDone at the end. The last line is "ALL RIGHT" or
-- "n BAD". About two minutes.
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local SSS = game.ServerScriptService.Server
local Shared = game.ReplicatedStorage.Shared
local RM, DS, ES = require(SSS.RunManager), require(SSS.DataService), require(SSS.EnemyService)
local US, RC, HZ = require(SSS.UpgradeService), require(SSS.RoomController), require(SSS.Hazards)
local Daily, CB = require(SSS.DailyService), require(SSS.CombatService)
local Contests, Enemies, GameConfig = require(Shared.Contests), require(Shared.Enemies), require(Shared.GameConfig)
local Upgrades = require(Shared.Upgrades)
local CS = game:GetService("CollectionService")

local errors, seen = {}, {}
game:GetService("LogService").MessageOut:Connect(function(msg, kind)
	if msg:find("ContentId", 1, true) then return end
	if kind ~= Enum.MessageType.MessageError and kind ~= Enum.MessageType.MessageWarning then return end
	local key = msg:sub(1, 200)
	if not seen[key] then seen[key] = true; table.insert(errors, key) end
end)
local lines, bad = {}, 0
local function log(s) table.insert(lines, s); workspace:SetAttribute("ContestLog", table.concat(lines, "\n")) end
local function check(fine: any, what: string)
	if not fine then bad += 1 end
	log((fine and "ok   " or "BAD  ") .. what)
end
workspace:SetAttribute("ContestDone", nil)

local p = game.Players:GetPlayers()[1] or game.Players.PlayerAdded:Wait()
while not DS:Get(p) or not p.Character do task.wait(0.2) end
local prof = DS:Get(p)
prof.TutorialDone, prof.HeroPicked, prof.SeenIntro = true, true, true
prof.SavedRun = nil

local sent: { any } = {}
local submit = Daily.Submit
Daily.Submit = function(_, who, kind, key, score) table.insert(sent, { kind = kind, key = key, score = score }) end

local function untilTrue(secs: number, fn: () -> any): boolean
	local t = os.clock()
	while os.clock() - t < secs do
		if fn() then return true end
		task.wait(0.05)
	end
	return fn() and true or false
end
local function tp(at: Vector3)
	local root = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
	if root then root.CFrame = CFrame.new(at) end
end
local function shield()
	if p.Character:FindFirstChild("QAShield") then return end
	local ff = Instance.new("ForceField")
	ff.Name, ff.Visible, ff.Parent = "QAShield", false, p.Character
end
local function foes(): { Model }
	local out = {}
	for _, e in CS:GetTagged("Enemy") do
		if e:GetAttribute("RunOwnerUserId") == RM:RunId(p) and not e:GetAttribute("Dead") then table.insert(out, e) end
	end
	return out
end
local function stop()
	pcall(function() RM:EndRun(p, "Quit") end)
	task.wait(1)
	RM:HandleRespawnChoice(p, "hub")
	task.wait(1)
end
local function begin(contest: string?, rule: string?): any
	local pick = Contests.ruleFor
	if rule then Contests.ruleFor = function() return Contests.ById[rule] end end
	RM:StartRun(p, "Warrior", 4242, nil, contest and { contest = contest } or nil)
	Contests.ruleFor = pick
	if not untilTrue(15, function() local s = RM:GetRunState(p) return s and s.Floor_ and s.Group.AdvancingUntil == 0 end) then error("no run") end
	shield()
	return RM:GetRunState(p)
end
-- a fight on floor `n`: what stands in it
local function fightOn(rs, n: number): any
	rs.XPToNext = 1e9
	rs.Floor = n - 1
	rs.Group.AdvancingUntil = 0
	RM:AdvanceFloor(p)
	untilTrue(15, function() return rs.Floor == n and rs.Floor_ and rs.Group.AdvancingUntil == 0 end)
	for _, room in rs.Floor_.rooms do
		if (room.roomType == nil or room.roomType == "combat") and not room.isSpawn and not room.isExit and not room.shade then
			room.goal = nil -- (a small floor may have no plain fight)
			tp(room.center + Vector3.new(0, 5, 0))
			untilTrue(4, function() return room.entered and (room.enemyCount or 0) > 0 end)
			return room
		end
	end
	error("no fight on floor " .. n)
end
local function sizeUp(): (number, number, number, number)
	local list, hp, dmg, vol, k = foes(), 0, 0, 0, 0
	for _, e in list do
		local def = Enemies[e:GetAttribute("EnemyId")]
		if e:GetAttribute("Elite") or not def then continue end -- (a powder keg is no foe)
		k += 1
		hp += e.Humanoid.MaxHealth / def.MaxHealth
		dmg += e:GetAttribute("Damage") / def.Damage
		vol += e.PrimaryPart.Size.Y / def.Size.Y
	end
	k = math.max(1, k)
	return #list, hp / k, dmg / k, vol / k
end

local only = workspace:GetAttribute("ContestCases")
local function case(name: string, fn: () -> ())
	if only and not table.find(only:split(","), name) then return end
	log("-- " .. name)
	local ok, err = pcall(fn)
	if not ok then check(false, name .. ": TEST ERROR " .. tostring(err)) end
	stop()
end

local plainStats: { number }? = nil
case("plain", function()
	local rs = begin(nil, nil)
	fightOn(rs, 7)
	plainStats = { sizeUp() }
	log(("     plain floor 7: %d foes, health x%.2f, damage x%.2f, size x%.2f"):format(table.unpack(plainStats :: any)))
end)
for _, rule in Contests.Rules do
	case(rule.Id, function()
		prof.Contests = nil
		table.clear(sent)
		local rs = begin("weekly", rule.Id)
		check(rs.Rule == rule.Id and rs.Contest == "weekly" and rs.Seed == Contests.seedFor(Contests.week(), "weekly"), "the week's seed and rule")
		check(rs.FirstOfWeek == true and prof.Contests.went == true, "the first of the week")
		local had = rs.WeaponId
		local room = fightOn(rs, 6)
		local n, hp, dmg, size = sizeUp()
		log(("     floor 6: %d foes, health x%.2f, damage x%.2f, size x%.2f, weapon %s"):format(n, hp, dmg, size, rs.WeaponId))
		if rule.Size then check(math.abs(size - rule.Size) < 0.02, ("foes are %.2f their size"):format(size)) end
		if rule.Hazard then check(room.hazard == rule.Hazard, "the room has its " .. rule.Hazard) end
		if rule.Lend then
			local a = rs.WeaponId
			fightOn(rs, 7)
			check(a ~= had and rs.WeaponId ~= a, ("a new weapon each floor: %s, %s, %s"):format(had, a, rs.WeaponId))
		end
		for _, id in rule.Pacts or {} do check(rs.Pacts[id] == true and rs.Heat == 0, "the pact " .. id .. ", without Heat") end
		if rule.Drain then
			local hum = p.Character.Humanoid
			hum.Health = hum.MaxHealth * 0.6
			task.wait(0.1)
			local from = hum.Health
			local trail = {}
			for _ = 1, 6 do
				task.wait(0.5)
				table.insert(trail, ("%.0f/%d"):format(hum.Health / hum.MaxHealth * 100, #foes()))
			end
			log("     health/foes " .. table.concat(trail, " "))
			local lost = (from - hum.Health) / hum.MaxHealth / 3
			check(lost > rule.Drain * 0.6 and lost < rule.Drain * 1.3, ("a fight takes %.1f%% a second"):format(lost * 100))
			local before = hum.Health
			CB:ApplyDamageToEnemy(foes()[1], 1e7, { attacker = p })
			task.wait(0.15)
			check(hum.Health > before, "and a kill gives some back")
		end
		local echoes = prof.Echoes
		RM:EndRun(p, "death")
		task.wait(0.3)
		check(sent[1] and sent[1].kind == "weekly" and sent[1].score == (rule.Lend and 7 or 6) and prof.Echoes > echoes,
			("the board gets floor %s, %d Echoes"):format(tostring(sent[1] and sent[1].score), prof.Echoes - echoes))
	end)
end

case("rush", function()
	prof.Contests, prof.BestFloor = nil, 12
	prof.Cleared = prof.Cleared or 0
	table.clear(sent)
	local cleared, shards = prof.Cleared, #((prof.Gear and prof.Gear.Stash) or {})
	local rs = begin("rush", nil)
	local halls = {}
	-- boons answer themselves
	local choosing = task.spawn(function()
		while true do
			task.wait(0.1)
			-- (only one that is on offer is taken)
			for id, up in Upgrades do
				if not US:IsChoosing(p) then break end
				if type(up) == "table" and up.Rarity then US:HandleSelect(p, id) end
			end
		end
	end)
	for i = 1, Enemies.rushLength() do
		if not untilTrue(20, function() return rs.Floor == i * 5 and rs.Floor_ and rs.Group.AdvancingUntil == 0 end) then error("stuck before hall " .. i) end
		shield()
		local rooms = 0
		for _ in rs.Floor_.rooms do rooms += 1 end
		local hall = rs.Floor_.rooms[rs.Floor_.exitRoomId]
		if rooms ~= 2 then check(false, ("hall %d has %d rooms"):format(i, rooms)) end
		untilTrue(25, function() return not US:IsChoosing(p) end)
		tp(hall.center + Vector3.new(0, 5, 20))
		untilTrue(5, function() return hall.entered and #foes() > 0 end)
		local boss = foes()[1]
		table.insert(halls, ("%s L%d %s"):format(boss and boss:GetAttribute("EnemyId") or "nobody", rs.Level, rs.WeaponId))
		if #foes() ~= 1 then check(false, ("hall %d has %d foes"):format(i, #foes())) end
		task.wait(0.8)
		for _ = 1, 10 do
			for _, e in foes() do e.Humanoid.Health = 0 end
			if untilTrue(0.6, function() return hall.cleared end) then break end
		end
		check(hall.cleared and rs.RushBosses == i, ("hall %d: %s, %d down, %.1fs"):format(i, halls[i], rs.RushBosses, rs.RushTime))
		if i == Enemies.rushLength() then break end
		task.wait(0.3)
		untilTrue(25, function() return not US:IsChoosing(p) end)
		tp((hall.exitDoor and hall.exitDoor.Position or rs.Floor_.exitCFrame and rs.Floor_.exitCFrame.Position or hall.center) + Vector3.new(0, 3, 0))
	end
	local hall = rs.Floor_.rooms[rs.Floor_.exitRoomId]
	local echoes = prof.Echoes
	untilTrue(25, function() return not US:IsChoosing(p) end)
	tp((hall.exitDoor and hall.exitDoor.Position or hall.center) + Vector3.new(0, 3, 0))
	check(untilTrue(8, function() return RM:GetRunState(p) == nil end), "the last door ends it")
	task.cancel(choosing)
	local bosses, secs = Contests.readRush(sent[1] and sent[1].score or 0)
	check(bosses == Enemies.rushLength() and math.abs(secs - rs.RushTime) <= 1, ("the board gets %d bosses in %s"):format(bosses, Contests.clock(secs)))
	check(prof.Echoes - echoes >= bosses * Contests.RUSH_ECHOES + Contests.RUSH_ALL, ("%d Echoes"):format(prof.Echoes - echoes))
	check(prof.BestFloor == 12 and prof.Cleared == cleared, "no record and no new home from it")
	check(#((prof.Gear and prof.Gear.Stash) or {}) == shards, "no gear from it")
end)

Daily.Submit = submit
log("ERRORS:\n" .. (#errors > 0 and table.concat(errors, "\n") or "none"))
log(bad == 0 and "ALL RIGHT" or ("%d BAD"):format(bad))
workspace:SetAttribute("ContestDone", true)
