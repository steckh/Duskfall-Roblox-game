-- Duskfall QA: how hard each hall of the Boss Rush is (Studio only; not part
-- of the game). bot_client.lua fights; the hero is mended whenever they get
-- low, and what they lost is counted in whole health bars. A bot that dodges
-- little should lose about the same in every hall, and no hall should drag.
-- Set QAStore, put bot_client into PlayerScripts and this into a Script in
-- ServerScriptService. RushClasses "Warrior,Mage". Results: attribute RushLog, RushDone.
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local SSS = game.ServerScriptService.Server
local RM, RC, DS = require(SSS.RunManager), require(SSS.RoomController), require(SSS.DataService)
local Enemies = require(game.ReplicatedStorage.Shared.Enemies)
local CS = game:GetService("CollectionService")
local lines = {}
local function log(s) table.insert(lines, s); workspace:SetAttribute("RushLog", table.concat(lines, "\n")) end
workspace:SetAttribute("RushDone", nil)
local p = game.Players:GetPlayers()[1]
while not DS:Get(p) or not p.Character do task.wait(0.2) end
local prof = DS:Get(p)
prof.TutorialDone, prof.HeroPicked, prof.SeenIntro, prof.BestFloor, prof.SavedRun = true, true, true, 12, nil
local function hum() return p.Character and p.Character:FindFirstChildOfClass("Humanoid") end
local function boss()
	for _, e in CS:GetTagged("Enemy") do
		if e:GetAttribute("IsBoss") and e:GetAttribute("RunOwnerUserId") == RM:RunId(p) then return e end
	end
	return nil
end
local LIMIT = workspace:GetAttribute("RushLimit") or 75
for _, classId in (workspace:GetAttribute("RushClasses") or "Warrior,Mage"):split(",") do
	prof.UnlockedClasses[classId] = true
	workspace:SetAttribute("BotClass", classId)
	RM:StartRun(p, classId, nil, nil, { contest = "rush" })
	task.wait(2)
	for hall = 1, Enemies.rushLength() do
		local rs = RM:GetRunState(p)
		if not rs then log(classId .. ": no run") break end
		local t = os.clock()
		while (not rs.Floor_ or rs.Floor ~= hall * 5) and os.clock() - t < 20 do task.wait(0.1) end
		task.wait(1.5) -- (boons are picked)
		local fd = rs.Floor_
		local room = fd.rooms[fd.exitRoomId]
		local h = hum()
		h.Health = h.MaxHealth
		local lost, last, worst = 0, h.Health, 0
		p.Character:PivotTo(CFrame.new(room.center + Vector3.new(0, 4, 16)))
		t = os.clock()
		while not boss() and os.clock() - t < 6 do task.wait(0.1) end
		local b = boss()
		local id = b and b:GetAttribute("EnemyId") or "none"
		t = os.clock()
		while b and b.Parent and b:FindFirstChildOfClass("Humanoid") and b:FindFirstChildOfClass("Humanoid").Health > 0 and os.clock() - t < LIMIT do
			task.wait(0.03)
			h = hum()
			if not h then break end
			if h.Health < last then lost += (last - h.Health) / h.MaxHealth; worst = math.max(worst, (last - h.Health) / h.MaxHealth) end
			if h.Health < h.MaxHealth * 0.6 then h.Health = h.MaxHealth end
			last = h.Health
		end
		local secs = os.clock() - t
		local bh = b and b.Parent and b:FindFirstChildOfClass("Humanoid")
		local left = bh and bh.Health / bh.MaxHealth or 0
		local n = 0
		for _, k in rs.UpgradeStacks or {} do n += k end
		log(("%s hall %d %s L%d %s boons %d hp %d: %.0fs%s, lost %.1f bars, worst hit %.0f%%"):format(classId, hall, id, rs.Level, rs.WeaponId, n, h and h.MaxHealth or 0,
			secs, left > 0 and (" (%.0f%% left)"):format(left * 100) or "", lost, worst * 100))
		if left > 0 then require(SSS.CombatService):ApplyDamageToEnemy(b, 1e8, { attacker = p }) end
		-- on, however long the way opens
		t = os.clock()
		while RM:GetRunState(p) == rs and rs.Floor == hall * 5 and os.clock() - t < 20 do
			for _, e in CS:GetTagged("Enemy") do
				if e:GetAttribute("RunOwnerUserId") == RM:RunId(p) and e:FindFirstChildOfClass("Humanoid") then e:FindFirstChildOfClass("Humanoid").Health = 0 end
			end
			h = hum()
			if h then h.Health = h.MaxHealth end
			if room.cleared and room.exitDoor then
				p.Character:PivotTo(CFrame.new(room.exitDoor.Position + Vector3.new(0, 1, 0)))
				RC:HandleInteract(p)
			end
			task.wait(0.25)
		end
	end
	if RM:GetRunState(p) then RM:EndRun(p, "Quit") end
	task.wait(3)
end
workspace:SetAttribute("RushDone", true)
