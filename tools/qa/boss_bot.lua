-- Duskfall QA: how hard each boss floor is for a hero who got there the usual
-- way (Studio only; not part of the game). bot_client.lua does the fighting;
-- the hero is mended whenever they get low, and what they lost is counted in
-- whole health bars. The bot stands close and dodges some of what is marked, so
-- read the numbers against each other, not as a player's.
-- For each floor the hero gets the level, weapon, gear and permanent upgrades
-- of someone who came down to it (KIT below).
-- Set QAStore, put bot_client into PlayerScripts and this into a Script in
-- ServerScriptService. BossClasses "Warrior,Mage", BossFloors "5,10", BossLimit
-- seconds a fight, BossNaked true: no gear or upgrades. BossRooms 3: three
-- ordinary rooms of the floor below the boss instead. Results: BossLog, BossDone.
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local SSS = game.ServerScriptService.Server
local Shared = game.ReplicatedStorage.Shared
local RM, DS, CB = require(SSS.RunManager), require(SSS.DataService), require(SSS.CombatService)
local Gear, MetaShop, Weapons = require(Shared.Gear), require(Shared.MetaShop), require(Shared.Weapons)
local CS = game:GetService("CollectionService")
-- meta: part of the permanent upgrades; pieces of gear, their least rank, plus; weapon rank
local KIT = {
	[5] = { level = 4, meta = 0, pieces = 1, rank = 1, plus = 0, weapon = 1 },
	[10] = { level = 8, meta = 0.15, pieces = 3, rank = 2, plus = 0, weapon = 1 },
	[15] = { level = 12, meta = 0.25, pieces = 5, rank = 2, plus = 1, weapon = 2 },
	[20] = { level = 16, meta = 0.35, pieces = 5, rank = 3, plus = 1, weapon = 2 },
	[25] = { level = 20, meta = 0.45, pieces = 5, rank = 3, plus = 2, weapon = 3 },
	[30] = { level = 24, meta = 0.55, pieces = 5, rank = 4, plus = 2, weapon = 3 },
	[35] = { level = 28, meta = 0.65, pieces = 5, rank = 4, plus = 3, weapon = 4 },
	[40] = { level = 32, meta = 0.75, pieces = 5, rank = 4, plus = 4, weapon = 4 },
	[45] = { level = 35, meta = 0.85, pieces = 5, rank = 4, plus = 5, weapon = 4 },
}
local lines = {}
local function log(s) table.insert(lines, s); workspace:SetAttribute("BossLog", table.concat(lines, "\n")) end
workspace:SetAttribute("BossDone", nil)
local p = game.Players:GetPlayers()[1]
while not DS:Get(p) or not p.Character do task.wait(0.2) end
local prof = DS:Get(p)
prof.TutorialDone, prof.HeroPicked, prof.SeenIntro, prof.SavedRun = true, true, true, nil
local function hum() return p.Character and p.Character:FindFirstChildOfClass("Humanoid") end
local function mine(e) return e:GetAttribute("RunOwnerUserId") == RM:RunId(p) end
local function boss()
	for _, e in CS:GetTagged("Enemy") do if e:GetAttribute("IsBoss") and mine(e) then return e end end
	return nil
end
-- who took how much: the foe nearest to where each blow came from
local hurtBy, felled = {}, {}
local struck = CB.ApplyDamageToPlayer
CB.ApplyDamageToPlayer = function(self, who, amount, from, ...)
	local h = hum()
	local before = h and h.Health or 0
	local out = table.pack(struck(self, who, amount, from, ...))
	local name, best = from and "?" or "ground", 14
	for _, e in from and CS:GetTagged("Enemy") or {} do
		local d = e.PrimaryPart and (e.PrimaryPart.Position - from).Magnitude or 99
		if d < best then name, best = e:GetAttribute("EnemyId") .. (e:GetAttribute("Elite") and "*" or ""), d end
	end
	if h and before > h.Health then hurtBy[name] = (hurtBy[name] or 0) + (before - h.Health) / h.MaxHealth end
	return table.unpack(out, 1, out.n)
end
local function most(t, times: number): string
	local list = {}
	for id, v in t do table.insert(list, { id, v * times }) end
	table.sort(list, function(a, b) return a[2] > b[2] end)
	local out = {}
	for i = 1, math.min(6, #list) do table.insert(out, ("%s %.1f"):format(list[i][1], list[i][2])) end
	return table.concat(out, ", ")
end
CS:GetInstanceRemovedSignal("Enemy"):Connect(function(e)
	local id = e:GetAttribute("EnemyId") or "?"
	felled[id] = (felled[id] or 0) + 1
end)
local ROOMS = workspace:GetAttribute("BossRooms") or 0
-- BossSquads "always" or "never": the rooms with a squad (FoeSquads), or without one
local SQUADS = workspace:GetAttribute("BossSquads")
if SQUADS then
	local FS = require(SSS.FoeSquads)
	local pick = FS.Pick
	FS.Pick = function(floor, count, rng)
		if SQUADS == "never" then pick(floor, count, rng) return nil end
		return pick(floor, count, rng, true)
	end
end
local LIMIT, NAKED = workspace:GetAttribute("BossLimit") or 45, workspace:GetAttribute("BossNaked") == true
for _, classId in (workspace:GetAttribute("BossClasses") or "Warrior,Mage"):split(",") do
	prof.UnlockedClasses[classId] = true
	workspace:SetAttribute("BotClass", classId)
	for _, f in (workspace:GetAttribute("BossFloors") or "5,10,15,20,25,30"):split(",") do
		local floor = tonumber(f) :: number
		local kit = KIT[floor]
		prof.SavedRun, prof.MetaLevels = nil, {}
		prof.Gear = { Stash = {}, Equip = { [classId] = {} }, NextId = 100 }
		local rng = Random.new(floor * 31)
		if not NAKED then
			for _, up in MetaShop.getOrdered() do
				if up.Id ~= "StartLevel" then prof.MetaLevels[up.Id] = math.floor(up.MaxLevel * kit.meta) end
			end
			for i = 1, kit.pieces do
				local slot = Gear.SLOTS[i]
				local it = Gear.roll(rng, floor, kit.rank, slot)
				it.id, it.plus = "qa" .. i, kit.plus
				table.insert(prof.Gear.Stash, it)
				prof.Gear.Equip[classId][slot] = it.id
			end
		end
		RM:StartRun(p, classId)
		local rs = nil
		repeat task.wait(0.1); rs = RM:GetRunState(p) until rs and rs.Floor_
		task.wait(1.5)
		if floor > 5 then RM:EquipWeapon(p, Weapons.classDropId(classId, kit.weapon) or rs.WeaponId) end
		while rs.Level < kit.level do
			local at = rs.Level
			RM:_awardXP(p, rs, rs.XPToNext - rs.XP)
			task.wait(0.4)
			local t = os.clock()
			while require(SSS.UpgradeService):IsChoosing(p) and os.clock() - t < 6 do task.wait(0.1) end
			if rs.Level == at then break end
		end
		if ROOMS > 0 then floor -= 1 end
		rs.Floor, rs.Group.AdvancingUntil = floor - 1, 0
		RM:AdvanceFloor(p)
		local t = os.clock()
		while (rs.Floor ~= floor or not rs.Floor_) and os.clock() - t < 15 do task.wait(0.1) end
		task.wait(1)
		if ROOMS > 0 then
			local done, secs, lost, worst, n, kills = 0, 0, 0, 0, 0, rs.Kills or 0
			table.clear(hurtBy); table.clear(felled)
			for _, r in rs.Floor_.rooms do
				if done >= ROOMS or r.isExit or r.entered or r.cleared or (r.roomType and r.roomType ~= "combat" and r.roomType ~= "fight" and r.roomType ~= "normal") then continue end
				local h = hum()
				h.Health = h.MaxHealth
				local last = h.Health
				p.Character:PivotTo(CFrame.new(r.center + Vector3.new(0, 4, 0)))
				local t1 = os.clock()
				while not r.entered and os.clock() - t1 < 4 do task.wait(0.05) end
				t1 = os.clock()
				while not r.cleared and os.clock() - t1 < LIMIT do
					task.wait(0.03)
					h = hum()
					if not h or h.Health <= 0 then break end
					if h.Health < last then lost += (last - h.Health) / h.MaxHealth; worst = math.max(worst, (last - h.Health) / h.MaxHealth) end
					if h.Health < h.MaxHealth * 0.6 then h.Health = h.MaxHealth end
					last = h.Health
				end
				secs += os.clock() - t1
				done += 1
				if not r.cleared then
					n += 1
					for _, e in CS:GetTagged("Enemy") do if mine(e) then CB:ApplyDamageToEnemy(e, 1e7, { attacker = p }) end end
					task.wait(1)
				end
			end
			log(("%s f%d %d rooms (%d not finished) L%d %s hp %.0f: %.0fs and %.1f bars a room, worst %.0f%%, %d kills"):format(classId, floor, done, n, rs.Level, rs.WeaponId,
				hum() and hum().MaxHealth or 0, secs / math.max(1, done), lost / math.max(1, done), worst * 100, (rs.Kills or 0) - kills))
			log("   hurt by: " .. most(hurtBy, 1) .. "; felled: " .. most(felled, 1))
			if RM:GetRunState(p) then RM:EndRun(p, "Quit") end
			task.wait(3)
			continue
		end
		local room = rs.Floor_.rooms[rs.Floor_.exitRoomId]
		for _, r in rs.Floor_.rooms do if not r.isExit then r.entered, r.cleared = true, true end end
		local h = hum()
		h.Health = h.MaxHealth
		p.Character:PivotTo(CFrame.new(room.center + Vector3.new(0, 4, 16)))
		t = os.clock()
		while not boss() and os.clock() - t < 8 do task.wait(0.1) end
		local b = boss()
		local lost, last, worst, extra, near, ticks = 0, h.Health, 0, 0, 0, 0
		local bh = b and b:FindFirstChildOfClass("Humanoid")
		-- BossHalf: only the second half, with its hall awake
		local from = 1
		if bh and workspace:GetAttribute("BossHalf") then
			from = 0.499
			bh.Health = bh.MaxHealth * from
		end
		table.clear(hurtBy)
		t = os.clock()
		while bh and b.Parent and bh.Health > 0 and os.clock() - t < LIMIT do
			task.wait(0.03)
			h = hum()
			if not h or h.Health <= 0 then break end
			ticks += 1
			if b.PrimaryPart and (b.PrimaryPart.Position - h.RootPart.Position).Magnitude < 14 then near += 1 end
			if h.Health < last then
				local part = (last - h.Health) / h.MaxHealth
				lost += part
				worst = math.max(worst, part)
			elseif h.Health > last then
				extra += (h.Health - last) / h.MaxHealth
			end
			if h.Health < h.MaxHealth * 0.6 then h.Health = h.MaxHealth end
			last = h.Health
		end
		local secs = os.clock() - t
		local left = bh and b.Parent and bh.Health / bh.MaxHealth or 0
		local whole = secs / math.max(0.05, from - left)
		log(("%s f%d %s L%d %s hp %.0f: %.0fs (whole %.0fs), lost %.1f bars (whole %.1f, healed %.1f), worst %.0f%%, boss hp %.0f, close %.0f%%, dps %.0f"):format(classId, floor, b and b:GetAttribute("EnemyId") or "none",
			rs.Level, rs.WeaponId, h and h.MaxHealth or 0, secs, whole, lost, lost * whole / math.max(secs, 0.1), extra, worst * 100, bh and bh.MaxHealth or 0, near / math.max(1, ticks) * 100, bh and bh.MaxHealth * (from - left) / math.max(secs, 0.1) or 0))
		log("   hurt by: " .. most(hurtBy, 1))
		if RM:GetRunState(p) then RM:EndRun(p, "Quit") end
		task.wait(3)
		if hum() and hum().Health <= 0 then task.wait(4) end
	end
end
workspace:SetAttribute("BossDone", true)
