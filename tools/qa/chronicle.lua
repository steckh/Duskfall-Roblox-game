-- Duskfall QA: the book of the last runs (Studio only; not part of the game).
-- Real runs end in several ways, then many made-up ones; the book keeps 20, adds
-- up and can be saved. Set QAStore; put this into a Script in ServerScriptService.
-- Results: ChronLog, ChronDone. It leaves a full book behind, to look at in the Codex.
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local SSS = game.ServerScriptService.Server
local RM, DS, CH, CB = require(SSS.RunManager), require(SSS.DataService), require(SSS.ChronicleService), require(SSS.CombatService)
local lines, bad = {}, 0
local function check(ok, what)
	if not ok then bad += 1 end
	table.insert(lines, (ok and "ok   " or "BAD  ") .. what)
	workspace:SetAttribute("ChronLog", table.concat(lines, "\n"))
end
local p = game.Players:GetPlayers()[1]
while not DS:Get(p) or not p.Character do task.wait(0.2) end
local prof = DS:Get(p)
prof.TutorialDone, prof.HeroPicked, prof.SeenIntro, prof.SavedRun, prof.TotalRuns = true, true, true, nil, 3
local function start(class)
	RM:StartRun(p, class)
	local t, rs = os.clock(), nil
	repeat task.wait(0.1) rs = RM:GetRunState(p) until (rs and rs.Floor_) or os.clock() - t > 30
	task.wait(1)
	return rs
end
local ok, err = xpcall(function()
	if RM:GetRunState(p) then RM:EndRun(p, "abandoned") task.wait(1) end -- (one the last Play left behind)
	prof.Chronicle, prof.SavedRun = nil, nil
	local rs = start("Warrior")
	RM:EndRun(p, "abandoned")
	task.wait(1)
	check(#CH.Book(prof).Runs == 0, "a run nobody did anything in isn't written down")
	rs = start("Mage")
	rs.Floor, rs.Kills, rs.Gold, rs.UpgradeStacks = 12, 40, 321, { Swift = 2, Warding = 1, Nonsense = 3 }
	rs.LastHitBy, rs.LastHitId = "Bone Lord", "Boss_BoneLord"
	RM:EndRun(p, "death")
	task.wait(1)
	local r = CH.Book(prof).Runs[1]
	check(r and r.floor == 12 and r.class == "Mage" and r.by == "Bone Lord" and r.kills == 40 and r.gold == 321 and r.echoes > 0, "a death is written down")
	check(r and r.boons.Swift == 2 and r.boons.Warding == 1 and r.boons.Nonsense == nil, "with its boons, and only real ones")
	check(prof.Chronicle.Slain.Boss_BoneLord == 1 and prof.Chronicle.Deep.Mage == 12, "slayer and depth are counted")
	rs = start("Warrior")
	rs.Floor, rs.Kills, rs.LastHitBy, rs.LastHitId = 7, 9, "Bone Lord", "Boss_BoneLord"
	RM:EndRun(p, "abandoned")
	task.wait(1)
	r = CH.Book(prof).Runs[1]
	check(r.by == nil and r.reason == "abandoned" and prof.Chronicle.Slain.Boss_BoneLord == 1, "turning back is nobody's kill")
	rs = start("Warrior")
	rs.Floor, rs.Kills, rs.LastHitBy, rs.LastHitId = 9, 30, "Somebody's Shade", "Made_Up"
	RM:EndRun(p, "death")
	task.wait(1)
	check(CH.Book(prof).Runs[1].by == "Somebody's Shade" and prof.Chronicle.Slain.Made_Up == nil, "a shade is named but not counted")
	local modes, ways = { "weekly", "rush" }, { "death", "victory", "prestige", "death" }
	for i = 1, 24 do
		CH:Write(p, { Floor = i + 5, ClassId = i % 2 == 0 and "Ranger" or "Hollow", Level = i, Gold = i * 90, Kills = i * 12, UpgradeStacks = { Swift = 1, Warding = 1, Juggernaut = 1 },
			WeaponId = "Rapier", Seed = 1234, Heat = i % 3, Contest = modes[i % 9 + 1], Rush = i % 9 == 1, Won = i % 4 == 1, LastHitId = "Troll" },
			{ reason = ways[i % 4 + 1], killer = i % 4 == 0 and "Troll" or nil, echoes = i * 30, seconds = i * 200 })
	end
	local b = CH.Book(prof)
	check(#b.Runs == 20 and b.Runs[1].floor == 29 and b.Count == 27, "the last 20 are kept, all are counted")
	local json = game:GetService("HttpService"):JSONEncode(b)
	check(#json < 12000, ("a full book is %d letters"):format(#json))
	for i, r in b.Runs do r.at -= i * 9000 end
end, debug.traceback)
if not ok then check(false, tostring(err)) end
table.insert(lines, bad == 0 and "ALL RIGHT" or bad .. " BAD")
workspace:SetAttribute("ChronLog", table.concat(lines, "\n"))
workspace:SetAttribute("ChronDone", true)
