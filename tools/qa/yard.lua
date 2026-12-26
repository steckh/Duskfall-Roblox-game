-- Duskfall QA: the practice yard (Studio only; not part of the game). A locked
-- hero goes in, strikes dummies, calls foes, "dies", goes deeper, runs out of
-- time; nothing of it may stay on the profile. Then an owned hero leaves by hand.
-- Set QAStore; put this into a Script in ServerScriptService. Results: YardLog,
-- YardDone. YardHold N: stay N seconds in the yard to be looked at.
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local SSS = game.ServerScriptService.Server
local Shared = game.ReplicatedStorage.Shared
local RM, DS, ES, CB, Yard = require(SSS.RunManager), require(SSS.DataService), require(SSS.EnemyService), require(SSS.CombatService), require(SSS.Yard)
local Rules, Http = require(Shared.YardRules), game:GetService("HttpService")
local CS = game:GetService("CollectionService")
local lines, bad = {}, 0
local function check(ok, what)
	if not ok then bad += 1 end
	table.insert(lines, (ok and "ok   " or "FAIL ") .. what)
	workspace:SetAttribute("YardLog", table.concat(lines, "\n"))
end
local function wait(s, f) local t = os.clock() repeat task.wait(0.1) until f() or os.clock() - t > s return f() end
local p = game.Players:GetPlayers()[1]
while not DS:Get(p) or not p.Character do task.wait(0.2) end
local prof = DS:Get(p)
prof.TutorialDone, prof.HeroPicked, prof.SeenIntro, prof.SavedRun, prof.BestFloor = true, true, true, nil, 9
prof.UnlockedClasses.Reaper = nil
local KEYS = { "Echoes", "TotalRuns", "BestFloor", "Cleared", "Codex", "Quests", "Bounties", "Soul", "Gear", "LastRun", "SavedRun", "UnlockedClasses", "Weapons", "OwnedWeapons", "Trophies" }
local function picture() local t = {} for _, k in KEYS do t[k] = Http:JSONEncode({ prof[k] }) end return t end
if workspace:GetAttribute("YardOnly") == "timeup" then -- to look at what comes after a trial
	RM:StartRun(p, "Reaper", nil, nil, { practice = true })
	wait(12, function() return p.Character.PrimaryPart and not p.Character.PrimaryPart.Anchored end)
	RM:GetRunState(p).YardEnds = os.clock() + 2
	wait(8, function() return RM:GetRunState(p) == nil end)
	workspace:SetAttribute("YardDone", true)
	return
end
require(SSS.SoulService).SoulOf(prof) -- (a new profile gets its empty tree on the first look)
task.wait(1)
local before = picture()
local function mine(kind)
	local n, list = 0, {}
	for _, e in CS:GetTagged("Enemy") do
		if e:GetAttribute("RunOwnerUserId") == RM:RunId(p) and not e:GetAttribute("Dead") and (e:GetAttribute("Dummy") == true) == (kind == "dummy") then n += 1; table.insert(list, e) end
	end
	return n, list
end
RM:StartRun(p, "Reaper")
check(RM:GetRunState(p) == nil, "a locked hero can't go on a real run")
RM:StartRun(p, "Reaper", nil, nil, { practice = true })
local rs = RM:GetRunState(p)
check(rs ~= nil and rs.Practice == 1 and rs.YardEnds ~= nil, "but can be tried in the yard, on a clock")
check(wait(12, function() return mine("dummy") == Rules.DUMMIES end), "the dummies stand: " .. mine("dummy"))
wait(8, function() return p.Character.PrimaryPart and not p.Character.PrimaryPart.Anchored end)
check(rs.Level == Rules.LEVEL, "at level " .. rs.Level)
local _, d = mine("dummy")
for _ = 1, 12 do CB:ApplyDamageToEnemy(d[2], 50, { attacker = p }) task.wait(0.2) end
local h = d[2]:FindFirstChildOfClass("Humanoid")
check(h.Health == h.MaxHealth and d[2].Parent ~= nil, "a dummy never falls")
Yard:HandleAction(p, "foes")
task.wait(1)
check(mine("foe") == Rules.CALL, "foes come when called: " .. mine("foe"))
Yard:HandleAction(p, "foes"); Yard:HandleAction(p, "foes")
task.wait(0.6)
check(mine("foe") <= Rules.MOST, "never too many: " .. mine("foe"))
if workspace:GetAttribute("YardHold") then task.wait(workspace:GetAttribute("YardHold")) end
local hum = p.Character:FindFirstChildOfClass("Humanoid")
for _, f in p.Character:GetChildren() do if f:IsA("ForceField") then f:Destroy() end end
for _ = 1, 12 do CB:ApplyDamageToPlayer(p, 400, p.Character.PrimaryPart.Position) task.wait(0.15) end
check(hum.Health > 0 and RM:GetRunState(p) == rs, "a killing blow kills nobody")
local _, foes = mine("foe")
for _, e in foes do CB:ApplyDamageToEnemy(e, 1e6, { attacker = p }) end
task.wait(1.5)
for _ = 1, 4 do
	local n, more = mine("foe") -- (what split off or was raised)
	if n == 0 then break end
	for _, e in more do CB:ApplyDamageToEnemy(e, 1e6, { attacker = p }) end
	task.wait(1)
end
check(mine("foe") == 0 and mine("dummy") == Rules.DUMMIES and RM:GetRunState(p) == rs, "foes fall, the yard stays shut")
check(rs.XP == 0 and rs.Gold == 0 and (rs.Kills or 0) == 0, ("nothing earned: %d XP, %d gold, %d kills"):format(rs.XP, rs.Gold, rs.Kills or 0))
Yard:HandleAction(p, "deeper")
check(wait(12, function() return rs.Floor == 9 and mine("dummy") == Rules.DUMMIES end), "deeper: floor " .. rs.Floor)
wait(8, function() return p.Character.PrimaryPart and not p.Character.PrimaryPart.Anchored end)
Yard:HandleAction(p, "foes")
task.wait(6)
Yard:HandleAction(p, "deeper")
task.wait(1)
check(rs.Floor == 9, "no deeper than the hero has been")
rs.YardEnds = os.clock() + 1
check(wait(5, function() return RM:GetRunState(p) == nil end), "the time is up")
task.wait(2)
local at = p.Character.PrimaryPart
check(at and not at.Anchored and p.Character:FindFirstChildOfClass("Humanoid").Health > 0, "home and on their feet")
check(#CS:GetTagged("Enemy") == 0, "nothing left standing: " .. #CS:GetTagged("Enemy"))
RM:StartRun(p, "Warrior", nil, nil, { practice = true })
local rs2 = RM:GetRunState(p)
check(rs2 and rs2.YardEnds == nil, "an owned hero has no clock")
wait(10, function() return mine("dummy") == Rules.DUMMIES end)
Yard:HandleAction(p, "leave")
check(RM:GetRunState(p) == nil, "and leaves by the button")
task.wait(1)
local after = picture()
local diff = {}
for _, k in KEYS do if before[k] ~= after[k] then table.insert(diff, k .. " " .. before[k]:sub(1, 60) .. " -> " .. after[k]:sub(1, 60)) end end
check(#diff == 0, "nothing stays on the profile " .. table.concat(diff, "; "))
RM:StartRun(p, "Warrior")
task.wait(4)
local rs3 = RM:GetRunState(p)
check(rs3 and not rs3.Practice and rs3.Floor == 1, "a real run starts as ever")
if rs3 then RM:EndRun(p, "Quit") end
table.insert(lines, bad == 0 and "ALL RIGHT" or bad .. " WRONG")
workspace:SetAttribute("YardLog", table.concat(lines, "\n"))
workspace:SetAttribute("YardDone", true)
