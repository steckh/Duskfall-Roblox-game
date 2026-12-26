-- Duskfall QA: foes that fight as a squad (Studio only; not part of the game).
-- For each depth: a room with a squad, the hero 30 studs off. Do the shooters get
-- behind the wall, does the wall stand between, does a drummer keep back, do the
-- rest falter when the lead falls? Set QAStore, put this into a Script in
-- ServerScriptService. SquadFloors "8,9" narrows it, SquadHold N stays N seconds
-- to be looked at. Results: SquadNow, SquadLog, SquadDone.
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local SSS = game.ServerScriptService.Server
local RM, DS, CB, FS, RNG = require(SSS.RunManager), require(SSS.DataService), require(SSS.CombatService), require(SSS.FoeSquads), require(game.ReplicatedStorage.Shared.RNG)
local CS = game:GetService("CollectionService")
local FLAT = Vector3.new(1, 0, 1)
local lines, bad, errors = {}, 0, {}
local function log(s) table.insert(lines, s); workspace:SetAttribute("SquadLog", table.concat(lines, "\n")) end
local function check(ok, what) if not ok then bad += 1 end log((ok and "ok   " or "FAIL ") .. what) end
local function untilTrue(s, f) local t = os.clock() repeat task.wait(0.1) until f() or os.clock() - t > s return f() end
game:GetService("LogService").MessageOut:Connect(function(m, k) if k == Enum.MessageType.MessageError and #errors < 8 then table.insert(errors, m) end end)
local p = game.Players:GetPlayers()[1]
while not DS:Get(p) or not p.Character do task.wait(0.2) end
local prof = DS:Get(p)
prof.TutorialDone, prof.HeroPicked, prof.SeenIntro, prof.SavedRun = true, true, true, nil
-- the dice: about as often as wanted, and never where none fits
local n, rng = 0, RNG.new(5)
for _ = 1, 2000 do if FS.Pick(10, 9, rng) then n += 1 end end
check(n > 600 and n < 800, ("a squad in %.0f%% of rooms"):format(n / 20))
check(FS.Pick(3, 9, rng, true) == nil and FS.Pick(10, 2, rng, true) == nil, "none on floor 3, none in a room of two")
for _, f in (workspace:GetAttribute("SquadFloors") or "8,10d,13,18,22,27,36"):split(",") do
	local floor, only = tonumber((f:gsub("d", ""))), f:find("d") and "drum" or nil -- "10d": the drummer's
	RM:StartRun(p, "Warrior")
	local rs
	repeat task.wait(0.1); rs = RM:GetRunState(p) until rs and rs.Floor_
	task.wait(0.4)
	rs.Seed, rs.Floor, rs.Group.AdvancingUntil = 4000 + floor, floor - 1, 0
	local pick = FS.Pick
	FS.Pick = function(fl, count, r) return pick(fl, math.max(count, 5), r, true, only) end
	RM:AdvanceFloor(p)
	untilTrue(15, function() return rs.Floor == floor and rs.Floor_ ~= nil end)
	task.wait(0.6)
	local room
	for _, r in rs.Floor_.rooms do
		if not r.isExit and not r.isSpawn and not r.shade and (r.roomType == nil or r.roomType == "combat") then room = r break end
	end
	room.hazardSet, room.goal = nil, nil
	p.Character:PivotTo(CFrame.new(room.center + Vector3.new(0, 4, 0)))
	local squad = {}
	untilTrue(8, function()
		squad = {}
		for _, e in CS:GetTagged("Enemy") do if e:GetAttribute("Squad") then table.insert(squad, e) end end
		return #squad > 1
	end)
	task.wait(0.3)
	FS.Pick = pick
	if #squad < 2 then check(false, ("floor %d: no squad"):format(floor)) RM:EndRun(p, "Quit") task.wait(2) continue end
	-- only the squad, at one side of the hall, and the hero at the other
	for _, e in CS:GetTagged("Enemy") do if not e:GetAttribute("Squad") and not e:GetAttribute("Prop") then e:Destroy() end end
	table.sort(squad, function(a, b) return (tonumber(a:GetAttribute("UID")) or 0) < (tonumber(b:GetAttribute("UID")) or 0) end)
	local lead = squad[1]
	local drum = squad[1]:GetAttribute("Squad") == "drum"
	local me = p.Character.PrimaryPart
	for i, e in squad do e:PivotTo(CFrame.new(room.center + Vector3.new(i * 5 - 12, e.PrimaryPart.Size.Y / 2 + 1.5, 16))) end
	me.CFrame = CFrame.new(room.center + Vector3.new(0, 4.5, -14))
	workspace:SetAttribute("SquadNow", floor)
	local between, back, looks, faced, hops = 0, 0, 0, 0, 0
	local foot = lead.PrimaryPart.Position.Y
	local t = os.clock()
	while os.clock() - t < (workspace:GetAttribute("SquadHold") or 7) do
		task.wait(0.1)
		local h = p.Character:FindFirstChildOfClass("Humanoid")
		h.Health = h.MaxHealth
		if os.clock() - t < 2.5 or not lead.PrimaryPart then continue end
		looks += 1
		local L = (lead.PrimaryPart.Position - me.Position) * FLAT
		local behind = 0
		for i = 2, #squad do
			local R = squad[i].PrimaryPart
			if R and ((R.Position - me.Position) * FLAT).Magnitude > L.Magnitude then behind += 1 end
		end
		if lead.PrimaryPart.Position.Y > foot + 2.5 and lead:GetAttribute("AtPost") then hops += 1 end
		if behind == #squad - 1 then between += 1 end
		if L.Magnitude > 20 then back += 1 end
		if lead.PrimaryPart.CFrame.LookVector:Dot(-L.Unit) > 0.9 then faced += 1 end
	end
	local names = {}
	for _, e in squad do table.insert(names, e:GetAttribute("EnemyId")) end
	if drum then
		check(back / looks > 0.7, ("floor %d %s: the drummer kept back %.0f%% of the time"):format(floor, table.concat(names, "+"), back / looks * 100))
	else
		check(between / looks > 0.7, ("floor %d %s: the wall stood in front %.0f%%, faced the hero %.0f%% of the time"):format(floor, table.concat(names, "+"), between / looks * 100, faced / looks * 100))
	end
	check(hops < looks * 0.05, ("floor %d: it stands still (%d of %d looks in the air)"):format(floor, hops, looks))
	CB:ApplyDamageToEnemy(lead, 1e7, { attacker = p })
	task.wait(0.3)
	local dazed = 0
	for i = 2, #squad do if ((squad[i]:GetAttribute("StunnedUntil")) or 0) > os.clock() then dazed += 1 end end
	check(dazed == #squad - 1, ("floor %d: %d of %d falter when it falls"):format(floor, dazed, #squad - 1))
	RM:EndRun(p, "Quit")
	task.wait(1.5)
end
log("ERRORS: " .. (#errors > 0 and table.concat(errors, "\n") or "none"))
log(bad == 0 and "ALL RIGHT" or bad .. " WRONG")
workspace:SetAttribute("SquadDone", true)
