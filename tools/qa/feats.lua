-- Duskfall QA: the feats and their titles (Studio only; not part of the game).
-- Every feat of Shared/Feats is earned once, the way FeatService hears of it, and
-- not before; then a title is worn and taken off. Set QAStore; put this into a
-- Script in ServerScriptService. Results: FeatLog, FeatDone ("ALL RIGHT" or "n BAD").
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local SSS = game.ServerScriptService.Server
local Shared = game.ReplicatedStorage.Shared
local RM, DS, FS, SE = require(SSS.RunManager), require(SSS.DataService), require(SSS.FeatService), require(SSS.ServerEvents)
local ES, CB, SG = require(SSS.EnemyService), require(SSS.CombatService), require(SSS.StrangerService)
local Feats, Codex, Trophies, Classes, Bonds, Strangers = require(Shared.Feats), require(Shared.Codex), require(Shared.Trophies), require(Shared.Classes), require(Shared.Bonds), require(Shared.Strangers)
local lines, bad, errors = {}, 0, {}
local function check(ok, what)
	if not ok then bad += 1 end
	table.insert(lines, (ok and "ok   " or "BAD  ") .. what)
	workspace:SetAttribute("FeatLog", table.concat(lines, "\n"))
end
local conn = game:GetService("LogService").MessageOut:Connect(function(msg, kind)
	if kind == Enum.MessageType.MessageError or (kind == Enum.MessageType.MessageWarning and not msg:find("Badges") and not msg:find("DataStore request was added")) then table.insert(errors, msg:sub(1, 200)) end
end)
local p = game.Players:GetPlayers()[1]
while not DS:Get(p) or not p.Character do task.wait(0.2) end
local prof = DS:Get(p)
prof.TutorialDone, prof.HeroPicked, prof.SeenIntro, prof.SavedRun, prof.TotalRuns = true, true, true, nil, 3
task.wait(9) -- (its own first look comes 8 seconds after joining)
local tried = {}
local function book() return FS.Book(prof) end
-- `short` must not earn it, `full` must
local function feat(id, short, full)
	tried[id] = true
	book().Done[id], book().N[id] = nil, nil
	if short then short() task.wait() end
	local early = book().Done[id]
	full()
	task.wait()
	check(not early and book().Done[id] == true, id .. (early and ": too early" or book().Done[id] and "" or ": never earned"))
end
local function run()
	prof.Feats, prof.Cleared, prof.BestFloor = nil, 16, 17
	FS:CatchUp(p)
	check(book().Known and book().Done.Clear5 and book().Done.Clear15 and not book().Done.Clear40, "an older hero gets what they have done")
	for id, f in Feats.ById do
		if f.Floor then feat(id, function() prof.Cleared = f.Floor - 1 prof.BestFloor = f.Floor FS:CatchUp(p) end, function() prof.Cleared = f.Floor FS:CatchUp(p) end) end
	end
	prof.Cleared, prof.BestFloor = 0, 0
	feat("Dawn", function() prof.Wins = 0 FS:CatchUp(p) end, function() prof.Wins = 1 FS:CatchUp(p) end)
	feat("Prestige", function() prof.Prestige = { Mage = { Rank = 0 } } FS:CatchUp(p) end, function() prof.Prestige = { Mage = { Rank = 1, Marks = {} } } FS:CatchUp(p) end)
	prof.Prestige = {}
	feat("Weapon", function() prof.Mastery = { Bow = 2499 } FS:CatchUp(p) end, function() prof.Mastery = { Bow = 2500 } FS:CatchUp(p) end)
	prof.Mastery = {}
	feat("Trophies", function() prof.Trophies = {} for i, id in Trophies.ORDER do if i > 1 then prof.Trophies[id] = 1 end end FS:CatchUp(p) end,
		function() prof.Trophies[Trophies.ORDER[1]] = 1 FS:CatchUp(p) end)
	feat("Foes", function() local f = DS:Codex(p).Foes for i, id in Codex.FOE_ORDER do f[id] = i > 1 and 1 or nil end FS:CatchUp(p) end,
		function() DS:Codex(p).Foes[Codex.FOE_ORDER[1]] = 1 FS:CatchUp(p) end)

	-- in a run
	RM:StartRun(p, "Warrior")
	local rs
	local t = os.clock()
	repeat task.wait(0.1) rs = RM:GetRunState(p) until (rs and rs.Floor_) or os.clock() - t > 30
	rs.XPToNext = math.huge
	task.wait(2)
	local hum = p.Character:FindFirstChildOfClass("Humanoid")
	local function through(floor, dark, hurt)
		rs.Floor, rs.DarkFloor, rs.HurtOn = floor, dark and floor or nil, hurt and floor or nil
		SE.FloorCleared:Fire(p, floor)
	end
	feat("FloorUnhurt", function() through(8, false, true) through(5, false, false) end, function() through(8, false, false) end)
	feat("DarkUnhurt", function() through(4, true, true) through(4, false, false) end, function() through(4, true, false) end)
	feat("Fast10", function() rs.Played = 16 * 60 through(10) end, function() rs.Played = 10 * 60 through(10) end)
	local ids = {}
	for _, c in Classes.getOrdered() do table.insert(ids, c.Id) end
	local function as(n) for i = 1, n do rs.ClassId = ids[i] through(10) end end
	book().Ten = {}
	feat("Heroes5", function() as(4) end, function() as(5) end)
	feat("HeroesAll", function() as(#ids - 1) end, function() as(#ids) end)
	rs.ClassId = "Warrior"
	feat("Dark4", function() rs.DarkStairs = nil for f = 3, 5 do rs.Floor, rs.DarkFloor = f, f SE.FloorReached:Fire(p, f) end rs.Floor, rs.DarkFloor = 6, nil SE.FloorReached:Fire(p, 6) end,
		function() rs.Floor, rs.DarkFloor = 7, 7 SE.FloorReached:Fire(p, 7) end)
	feat("Weekly", function() SE.FloorReached:Fire(p, 20) rs.Contest = "weekly" SE.FloorReached:Fire(p, 14) end, function() SE.FloorReached:Fire(p, 15) end)
	rs.Contest = nil
	local function ended(n) rs.Contest, rs.Rush, rs.RushBosses = "rush", true, n SE.RunEnded:Fire(p, { floor = 1, echoes = 0 }) end
	feat("Rush", function() ended(7) end, function() ended(require(Shared.Enemies).rushLength()) end)
	rs.Contest, rs.Rush, rs.RushBosses = nil, nil, nil
	feat("Gilded", function() rs.Gold = 1499 SE.GoldCollected:Fire(p, 1) end, function() rs.Gold = 1500 SE.GoldCollected:Fire(p, 1) end)
	for id, goal in { Quiet = "quiet", Thief = "thief", Lamp = "lamp" } do
		feat(id, function() for _ = 2, Feats.ById[id].Of do SE.RoomGoalDone:Fire(p, goal, true) end SE.RoomGoalDone:Fire(p, goal, false) end, function() SE.RoomGoalDone:Fire(p, goal, true) end)
	end
	feat("Edge", function() hum.Health = hum.MaxHealth * 0.2 FS:RoomCleared(p) end, function() hum.Health = hum.MaxHealth * 0.05 FS:RoomCleared(p) end)
	hum.Health = hum.MaxHealth

	-- real foes and a real boss
	for _, f in p.Character:GetChildren() do if f:IsA("ForceField") then f:Destroy() end end
	rs.Floor, rs.DarkFloor = 12, nil
	local function foe(id)
		local e = ES:Spawn(id, p.Character:GetPivot().Position + Vector3.new(0, 0, 30), 12, RM:RunId(p), { noElite = true })
		task.wait(0.2)
		return e
	end
	local function slay(e, by)
		e:SetAttribute("LastAttackerUserId", by and p.UserId or nil)
		e:FindFirstChildOfClass("Humanoid").Health = 0
	end
	local function boss(before)
		local e = foe("Boss_SlimeKing")
		if before then before(e) end
		slay(e, true)
		task.wait(0.4)
	end
	rs.Heat, rs.WeaponId = 0, "Katana"
	local function hurt() hum.Health = hum.MaxHealth CB:ApplyDamageToPlayer(p, 5, nil, true) task.wait(0.1) end
	feat("BossUnhurt", function() boss(hurt) end, function() boss() end)
	feat("BossSwift", nil, function() boss() end)
	feat("BossCommon", function() boss() end, function() rs.WeaponId = "RustySword" boss() end)
	feat("Heat", function() rs.Heat = 4 boss() end, function() rs.Heat = 5 boss() end)
	rs.Heat = 0
	task.wait(3.2) -- (the bosses above count too)
	feat("Harvest", function() local l = {} for i = 1, 7 do l[i] = foe("Slime") end for _, e in l do slay(e, true) end task.wait(3.2) end,
		function() local l = {} for i = 1, 8 do l[i] = foe("Slime") end for _, e in l do slay(e, true) end task.wait(0.3) end)
	feat("Traps", function() book().N.Traps = 19 local e = foe("Slime") slay(e, true) task.wait(0.3) end, function() local e = foe("Slime") e:SetAttribute("ByTheRoom", true) slay(e, true) task.wait(0.3) end)

	-- told by the others
	feat("OwnShade", function() FS:Shade(p, false, false) end, function() FS:Shade(p, true, false) end)
	feat("FriendShade", function() FS:Shade(p, true, false) end, function() FS:Shade(p, false, true) end)
	book().Met = {}
	feat("Met", function() for i, w in Strangers.LIST do if i > 1 then FS:Stranger(p, w.Id) FS:Stranger(p, w.Id) end end end, function() FS:Stranger(p, Strangers.LIST[1].Id) end)
	feat("Kept", function() for _ = 1, 4 do FS:Promise(p, true) end end, function() FS:Promise(p, true) end)
	feat("Broken", function() FS:Promise(p, true) end, function() FS:Promise(p, false) end)
	feat("Raise", function() for _ = 1, 9 do FS:Raised(p) end end, function() FS:Raised(p) end)
	book().Combos = {}
	local all = {}
	for id in Bonds.COMBOS do table.insert(all, id) end
	feat("Combos", function() for i = 2, #all do FS:Combo(p, all[i]) end FS:Combo(p, all[2]) end, function() FS:Combo(p, all[1]) end)
	feat("Raider", function() for _ = 1, 4 do FS:Raid(p, true) end end, function() FS:Raid(p, true) end)
	feat("Defender", function() FS:Raid(p, true) end, function() FS:Raid(p, false) end)
	local coop = RM.IsCoop
	feat("PartyWin", function() SE.RunWon:Fire(p) end, function() RM.IsCoop = function() return true end SE.RunWon:Fire(p) end)
	RM.IsCoop = coop
	for _, f in Feats.LIST do if not tried[f.Id] then check(false, f.Id .. " was not tried") end end

	-- titles
	book().Done.Foes = nil
	FS:Wear(p, "Foes")
	check(FS:TitleFor(p) == nil, "no title without the feat")
	FS:Wear(p, "BossUnhurt")
	check(hum.DisplayName:find(", the Unscathed", 1, true) ~= nil, "worn: " .. hum.DisplayName)
	FS:Wear(p, "")
	check(not hum.DisplayName:find("Unscathed"), "taken off: " .. hum.DisplayName)
	check(pcall(function() return game:GetService("HttpService"):JSONEncode(prof.Feats) end), "the book can be saved")
end
local ok, err = xpcall(run, debug.traceback)
if not ok then check(false, tostring(err)) end
pcall(function() RM:EndRun(p, "Quit") end)
task.wait(1)
conn:Disconnect()
check(#errors == 0, "no errors or warnings " .. table.concat(errors, " | "))
table.insert(lines, bad == 0 and "ALL RIGHT" or bad .. " BAD")
workspace:SetAttribute("FeatLog", table.concat(lines, "\n"))
workspace:SetAttribute("FeatDone", true)
