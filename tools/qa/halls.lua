-- Duskfall QA: a boss's hall wakes at half health (Studio only; not part of the
-- game). Every boss in turn: nothing before half, then the right hazard and its
-- word, a while of it, and nothing left once the boss is dead. Set QAStore, put
-- this into a Script in ServerScriptService. HallBosses "Boss_Lich,Boss_Tide"
-- narrows it, HallHold N stays N seconds in each woken hall to be looked at (the
-- hero can't die). Results: HallNow, HallLog, HallDone.
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local SSS = game.ServerScriptService.Server
local Shared = game.ReplicatedStorage.Shared
local RM, DS, CB, HZ, ES = require(SSS.RunManager), require(SSS.DataService), require(SSS.CombatService), require(SSS.Hazards), require(SSS.EnemyService)
local Rules, Enemies = require(Shared.Hazards), require(Shared.Enemies)
local CS = game:GetService("CollectionService")
local lines, bad, errors = {}, 0, {}
local function log(s) table.insert(lines, s); workspace:SetAttribute("HallLog", table.concat(lines, "\n")) end
local function check(ok, what) if not ok then bad += 1 end log((ok and "ok   " or "FAIL ") .. what) end
local function untilTrue(s, f) local t = os.clock() repeat task.wait(0.1) until f() or os.clock() - t > s return f() end
game:GetService("LogService").MessageOut:Connect(function(m, k)
	if (k == Enum.MessageType.MessageError or k == Enum.MessageType.MessageWarning and m:find("Hazards")) and #errors < 8 then table.insert(errors, m) end
end)
local p = game.Players:GetPlayers()[1]
while not DS:Get(p) or not p.Character do task.wait(0.2) end
local prof = DS:Get(p)
prof.TutorialDone, prof.HeroPicked, prof.SeenIntro, prof.SavedRun, prof.BestFloor = true, true, true, nil, 40
local FLOOR = { Boss_SlimeKing = 5, Boss_BoneLord = 10, Boss_SpiderQueen = 15, Boss_BruteChieftain = 15, Boss_Archmage = 20, Boss_Lich = 20,
	Boss_DuskWyrm = 25, Boss_Titan = 25, Boss_Nightmare = 30, Boss_Foreman = 35, Boss_Tide = 40 }
local hurts = 0
local struck = HZ.Hurt
HZ.Hurt = function(self, ...) local r = struck(self, ...) if r then hurts += 1 end return r end
local HOLD = workspace:GetAttribute("HallHold")
local want = workspace:GetAttribute("HallBosses")
local list = want and want:split(",") or { "Boss_SlimeKing", "Boss_BoneLord", "Boss_SpiderQueen", "Boss_BruteChieftain", "Boss_Archmage", "Boss_Lich",
	"Boss_DuskWyrm", "Boss_Titan", "Boss_Nightmare", "Boss_Foreman", "Boss_Tide" }
for _, id in list do
	local floor, kind = FLOOR[id], Rules.HALLS[id].Kind
	RM:StartRun(p, "Warrior")
	local rs
	repeat task.wait(0.1); rs = RM:GetRunState(p) until rs and rs.Floor_
	task.wait(0.5)
	local seed = 1000
	while Enemies.bossForFloor(floor, seed) ~= id do seed += 1 end
	rs.Seed, rs.Floor, rs.Group.AdvancingUntil = seed, floor - 1, 0
	RM:AdvanceFloor(p)
	untilTrue(15, function() return rs.Floor == floor and rs.Floor_ ~= nil end)
	task.wait(1)
	local room = rs.Floor_.rooms[rs.Floor_.exitRoomId]
	for _, r in rs.Floor_.rooms do if not r.isExit then r.entered, r.cleared = true, true end end
	p.Character:PivotTo(CFrame.new(room.center + Vector3.new(0, 4, 16)))
	local boss
	untilTrue(8, function()
		for _, e in CS:GetTagged("Enemy") do if e:GetAttribute("IsBoss") then boss = e end end
		return boss ~= nil
	end)
	if not boss then check(false, id .. ": no boss"); RM:EndRun(p, "Quit"); task.wait(2) continue end
	task.wait(1)
	local h = HZ:Active(p)
	check(boss:GetAttribute("EnemyId") == id and (kind == "flood") == (h ~= nil), id .. ": quiet until half" .. (kind == "flood" and " (but for its flood)" or ""))
	local hidden = room.hazardSet and #room.hazardSet.items or 0
	local hum = boss:FindFirstChildOfClass("Humanoid")
	hum.Health = hum.MaxHealth * 0.48
	local woke = untilTrue(4, function() h = HZ:Active(p) return h ~= nil and (kind ~= "flood" or h.fast ~= nil) end)
	check(woke and (h.id == kind or kind == "cart" and h.id == "kegs"), ("%s: wakes with %s (%s, %d things)"):format(id, kind, h and h.id or "nothing", hidden))
	workspace:SetAttribute("HallNow", id)
	hurts = 0
	local t, low = os.clock(), 0
	while os.clock() - t < (HOLD or 9) do
		task.wait(0.1)
		local me = p.Character:FindFirstChildOfClass("Humanoid")
		if me then low = math.max(low, 1 - me.Health / me.MaxHealth); me.Health = me.MaxHealth end
		if hum.Health > 0 then hum.Health = math.max(hum.Health, hum.MaxHealth * 0.4) end
	end
	log(("     %d hits from the hall, the worst tenth of a second cost %.0f%%"):format(hurts, low * 100))
	if (kind == "kegs" or kind == "crystals") and h and h.set.items[1] then
		local item = h.set.items[1]
		ES:GetEnemiesNear(item.at, 5)
		boss.PrimaryPart.Anchored = true
		boss:PivotTo(CFrame.new(item.at + Vector3.new(kind == "kegs" and 4 or 8, boss.PrimaryPart.Size.Y / 2 + 1, 0)))
		local before = hum.Health
		HZ:Struck(item.model, { attacker = p })
		task.wait(1.6)
		check(hum.Health < before, ("%s: %s cost the boss %.1f%%"):format(id, kind, (before - hum.Health) / hum.MaxHealth * 100))
		boss.PrimaryPart.Anchored = false
	end
	for _ = 1, 12 do
		if room.cleared then break end
		for _, e in CS:GetTagged("Enemy") do if not e:GetAttribute("Hazard") then CB:ApplyDamageToEnemy(e, 1e8, { attacker = p }) end end
		task.wait(0.5)
	end
	task.wait(0.5)
	check(room.cleared and HZ:Active(p) == nil and HZ:Props() == 0, id .. ": over with the fight")
	RM:EndRun(p, "Quit")
	task.wait(1.5)
end
log("ERRORS: " .. (#errors > 0 and table.concat(errors, "\n") or "none"))
log(bad == 0 and "ALL RIGHT" or bad .. " WRONG")
workspace:SetAttribute("HallDone", true)
