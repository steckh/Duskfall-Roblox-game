-- Duskfall QA: shades of fallen heroes (Studio only; not part of the game). Put
-- it into ServerScriptService while playing with the workspace attribute QAStore
-- set, and read the workspace attribute ShadesLog. ShadesOnly (a class) runs one.
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local SSS = game.ServerScriptService.Server
local RM, DS, SH = require(SSS.RunManager), require(SSS.DataService), require(SSS.ShadeService)
local Shades = require(game.ReplicatedStorage.Shared.Shades)
local Classes = require(game.ReplicatedStorage.Shared.Classes)
local CS = game:GetService("CollectionService")
local p = game.Players:GetPlayers()[1] or game.Players.PlayerAdded:Wait()
while not DS:Get(p) or not p.Character do task.wait(0.2) end
local prof = DS:Get(p)
prof.TutorialDone, prof.HeroPicked, prof.SeenIntro = true, true, true
local lines, bad = {}, 0
local function check(ok, what)
	if not ok then bad += 1 end
	table.insert(lines, (ok and "ok   " or "BAD  ") .. what)
	workspace:SetAttribute("ShadesLog", table.concat(lines, "\n"))
end
local function foesOf()
	local out = {}
	for _, e in CS:GetTagged("Enemy") do
		if e:GetAttribute("RunOwnerUserId") == RM:RunId(p) and not e:GetAttribute("Dead") then table.insert(out, e) end
	end
	return out
end
local function gear() local n = 0 for _ in (prof.Gear and prof.Gear.Stash) or {} do n += 1 end return n end
local function toFloor(n: number, opts)
	RM:StartRun(p, "Warrior", 4242, nil, opts)
	local t = os.clock()
	repeat task.wait(0.1) until (RM:GetRunState(p) and RM:GetRunState(p).Floor_) or os.clock() - t > 15
	task.wait(1)
	local rs = RM:GetRunState(p)
	if not rs then check(false, ("no run started for floor %d, daily %s"):format(n, tostring(opts and opts.daily))) end
	rs.XPToNext = math.huge -- a boon on offer would freeze the fight
	rs.Floor = n - 1
	RM:AdvanceFloor(p)
	task.wait(1.2)
	return rs
end
local function shadeRoom(rs)
	for _, room in rs.Floor_.rooms do if room.shade then return room end end
	return nil
end
local function stop() RM:EndRun(p, "Quit") task.wait(1.5) end

-- damaged records
for i, raw in { 5, {}, { class = "Nobody", floor = 9 }, { class = "Mage" }, { class = "Mage", floor = 3 }, { class = "Mage", floor = 0 / 0 } } do
	check(Shades.clean(raw) == nil, "bad record " .. i .. " refused")
end
local odd = Shades.clean({ class = "Mage", floor = 7.9, weapon = "Nope", look = 4, gear = {}, gold = -5 })
check(odd ~= nil and odd.weapon == Classes.Mage.StartingWeapon and odd.floor == 7 and odd.gold == 0, "odd record mended")

-- a death leaves one
prof.Shade = nil
local rs = toFloor(6)
check(shadeRoom(rs) == nil, "none waits before anybody fell")
rs.Gold = 500
RM:EndRun(p, "death")
task.wait(1.5)
check(prof.Shade ~= nil and prof.Shade.floor == 6 and prof.Shade.gold == 500 and prof.Shade.class == "Warrior", "death on floor 6 leaves one")
rs = toFloor(2)
RM:EndRun(p, "death")
task.wait(1.5)
check(prof.Shade ~= nil and prof.Shade.floor == 6, "death on floor 2 leaves it alone")
rs = toFloor(5)
check(shadeRoom(rs) == nil, "not on floor 5")
stop()

-- each hero's shade: spawns, fights, pays once
local only = workspace:GetAttribute("ShadesOnly")
for _, class in Classes.getOrdered() do
	if only and only ~= class.Id then continue end
	prof.Shade = { class = class.Id, look = "M:Own", gear = "", weapon = class.StartingWeapon, floor = 6, gold = 500, at = os.time() }
	rs = toFloor(6)
	local room = shadeRoom(rs)
	if not room then check(false, class.Id .. " has no room") stop() continue end
	p.Character.HumanoidRootPart.CFrame = CFrame.new(room.center + Vector3.new(0, 4, 22))
	task.wait(0.8)
	local shade, others = nil, 0
	for _, e in foesOf() do
		if e:GetAttribute("ShadeRoom") then shade = e else others += 1 end
	end
	for _ = 1, 3 do -- (slimes split)
		for _, e in foesOf() do if not e:GetAttribute("ShadeRoom") then e.Humanoid.Health = 0 end end
		task.wait(0.3)
	end
	if not shade then check(false, class.Id .. " did not spawn") stop() continue end
	workspace:SetAttribute("ShadeNow", class.Id)
	local hum = p.Character.Humanoid
	local dealt, casts, blows, last = 0, 0, 0, hum.Health
	local c1 = hum.HealthChanged:Connect(function(h) if h < last then dealt += last - h end last = h end)
	local c2 = shade:GetAttributeChangedSignal("AttackSeq"):Connect(function()
		if shade:GetAttribute("ShadeCast") then casts += 1 else blows += 1 end
	end)
	local full = hum.MaxHealth
	for _ = 1, 45 do
		task.wait(0.2)
		if hum.Health < full * 0.5 then hum.Health = full last = full end
	end
	c1:Disconnect() c2:Disconnect()
	local gold, had = rs.Gold, gear()
	check(casts > 0 and blows > 0 and dealt > 0, ("%s: hp %d, %d foes beside it, %d blows, %d casts, %d%% of a Warrior's health in 9 s"):format(
		class.Id, shade.Humanoid.MaxHealth, others, blows, casts, dealt / full * 100))
	for _ = 1, 20 do if shade.Humanoid.WalkSpeed > 0 then break end task.wait(0.2) end
	check(shade.Humanoid.WalkSpeed > 0, class.Id .. " walks after its moves")
	shade.Humanoid.Health = 0
	task.wait(2)
	check(room.cleared, class.Id .. " room clears")
	check(prof.Shade == nil and gear() > had and rs.Gold >= gold + 200, ("%s pays %d gold, %d gear"):format(class.Id, rs.Gold - gold, gear() - had))
	stop()
end

-- one a run, none in a daily, and a friend's
if not only then
	prof.Shade = { class = "Mage", look = "F:Own", gear = "", weapon = "TatteredTome", floor = 6, gold = 0, at = 1 }
	rs = toFloor(6)
	rs.ShadeMet = 5
	RM:AdvanceFloor(p)
	task.wait(1.2)
	check(shadeRoom(rs) == nil, "one a run")
	stop()
	rs = toFloor(6, { daily = true })
	check(shadeRoom(rs) == nil, "none in a daily")
	stop()
	prof.Shade = nil
	SH:_addKin(p, "1", "Friend", { class = "Ranger", look = "F:Green", gear = "", weapon = "FrayedBow", floor = 7, gold = 90, at = 77 })
	local met = 0
	for _ = 1, 8 do
		rs = toFloor(6)
		local room = shadeRoom(rs)
		if room then
			met += 1
			if met == 1 then
				check(room.shade.label == "Friend's Shade", "a friend's is named")
				p.Character.HumanoidRootPart.CFrame = CFrame.new(room.center + Vector3.new(0, 4, 22))
				task.wait(0.8)
				for _ = 1, 3 do
					for _, e in foesOf() do e.Humanoid.Health = 0 end
					task.wait(0.4)
				end
				check(prof.Kin["1"] == 77, "a friend's beaten is noted")
			else
				check(false, "beaten friend came back")
			end
		end
		stop()
	end
	check(met == 1, "a friend's shows up once: " .. met)
end
check(bad == 0, bad .. " problems")
workspace:SetAttribute("ShadesDone", true)
