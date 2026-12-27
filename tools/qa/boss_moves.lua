-- Duskfall QA: do the bosses' own moves do what they show (Studio only; not part
-- of the game). Every boss fights a hero who stands still and can't die, in one
-- boss room: its shots must reach them, the ones that vanish must turn up
-- elsewhere, no brood may grow without end, and past floor 40 none may be weaker
-- than the last new one. Then a few small things of the same code: a stunned foe
-- stops its move, a chill outlasts a rooted move, one rock per hero.
-- Set QAStore; put this into a Script in ServerScriptService. MovesOnly
-- "Boss_Lich" narrows it ("none": only the small things). Results: MovesLog, MovesDone. About four minutes.
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local SSS = game.ServerScriptService.Server
local RM, DS, ES, CB = require(SSS.RunManager), require(SSS.DataService), require(SSS.EnemyService), require(SSS.CombatService)
local PS, EM = require(SSS.ProjectileService), require(SSS.EnemyMoves)
local Enemies = require(game.ReplicatedStorage.Shared.Enemies)
local CS = game:GetService("CollectionService")
local lines, bad = {}, 0
workspace:SetAttribute("MovesDone", nil)
local function log(s) table.insert(lines, s) workspace:SetAttribute("MovesLog", table.concat(lines, "\n")) end
local function check(ok, what)
	if not ok then bad += 1 end
	log((ok and "ok   " or "BAD  ") .. what)
end
local p = game.Players:GetPlayers()[1]
while not DS:Get(p) or not p.Character do task.wait(0.2) end
local prof = DS:Get(p)
if RM:GetRunState(p) then RM:EndRun(p, "abandoned") task.wait(1) end
prof.TutorialDone, prof.HeroPicked, prof.SeenIntro, prof.SavedRun = true, true, true, nil

local struck, fire = CB.ApplyDamageToPlayer, PS.FireEnemyProjectile
local shots, shotHits, blows, frame = 0, 0, 0, {}
local pinned: Vector3? = nil
CB.ApplyDamageToPlayer = function(self, who, amount, from, ...)
	blows += 1
	local now = os.clock()
	frame[now] = (frame[now] or 0) + 1
	if from and pinned and Vector3.new(from.X - pinned.X, 0, from.Z - pinned.Z).Magnitude < 3 and math.abs(from.Y - pinned.Y) < 4 then shotHits += 1 end
	return false
end
PS.FireEnemyProjectile = function(self, opts) shots += 1 return fire(self, opts) end

local RANGED = { Boss_Lich = true, Boss_Archmage = true, Boss_DuskWyrm = true }
local VANISH = { Boss_Archmage = true, Boss_Nightmare = true }
local ok, err = xpcall(function()
	RM:StartRun(p, "Warrior")
	local rs
	repeat task.wait(0.1) rs = RM:GetRunState(p) until rs and rs.Floor_
	task.wait(1)
	rs.Floor, rs.Group.AdvancingUntil = 44, 0
	RM:AdvanceFloor(p)
	local t = os.clock()
	while (rs.Floor ~= 45 or not rs.Floor_) and os.clock() - t < 20 do task.wait(0.1) end
	task.wait(1)
	local room = rs.Floor_.rooms[rs.Floor_.exitRoomId]
	for _, r in rs.Floor_.rooms do r.entered = true end -- (nobody but whom we call)
	local root = p.Character.HumanoidRootPart
	local spot = room.center + Vector3.new(0, 4, 18)
	p.Character:PivotTo(CFrame.new(spot))
	task.wait(0.8)
	pinned = root.Position
	root.Anchored = true
	local function clear()
		for _, e in CS:GetTagged("Enemy") do if e:GetAttribute("RunOwnerUserId") == RM:RunId(p) then e:Destroy() end end
	end
	local only = workspace:GetAttribute("MovesOnly")
	for id, def in Enemies do
		if type(def) ~= "table" or not def.IsBoss or only and not only:find(id, 1, true) then continue end
		clear()
		shots, shotHits, blows, frame = 0, 0, 0, {}
		local b = ES:Spawn(id, room.center + Vector3.new(0, 6, -4), 45, RM:RunId(p), { noElite = true })
		b:SetAttribute("RoomId", room.id)
		local hum = b:FindFirstChildOfClass("Humanoid")
		local uid, brood, jumps, last = b:GetAttribute("UID"), 0, 0, b.PrimaryPart.Position
		check(hum.MaxHealth >= Enemies.Boss_Tide.MaxHealth * 2.7 * 2, ("%s has %d health on floor 45"):format(id, hum.MaxHealth))
		t = os.clock()
		while os.clock() - t < (only and 40 or 21) do
			task.wait()
			if os.clock() - t > 9 and hum.Health > hum.MaxHealth * 0.5 then hum.Health = hum.MaxHealth * 0.49 end
			local at, n = b.PrimaryPart.Position, 0
			if (at - last).Magnitude > 6 then jumps += 1 end
			last = at
			for _, e in CS:GetTagged("Enemy") do if e:GetAttribute("SummonerUID") == uid and not e:GetAttribute("Dead") then n += 1 end end
			brood = math.max(brood, n)
		end
		local most = 0
		for _, n in frame do most = math.max(most, n) end
		log(("     %s: %d shots, %d landed, %d blows, %d jumps, brood %d"):format(id, shots, shotHits, blows, jumps, brood))
		if shots > 0 then check(shotHits > 0, id .. ": its shots reach a hero") end
		if RANGED[id] then check(shots > 0, id .. ": it shoots") end
		if VANISH[id] then check(jumps > 0, id .. ": it turns up elsewhere") end
		check(brood <= 9, id .. ": its brood stays small")
		check(blows > 0, id .. ": it can hurt someone who stands still")
	end
	-- a rock each, however many rings cross
	clear()
	do
		local T = Enemies.Boss_Titan
		local b = ES:Spawn("Boss_Titan", room.center + Vector3.new(0, 6, -30), 45, RM:RunId(p), { noElite = true })
		b:SetAttribute("Enraged", true)
		task.wait(1)
		local most = 0
		for _ = 1, 4 do
			local n0 = blows
			frame = {}
			EM.signature("Boss_Titan", b, T, b.PrimaryPart, b:FindFirstChildOfClass("Humanoid"), 10, root)
			for _, n in frame do most = math.max(most, n) end
		end
		check(most == 1, ("the Titan's rocks strike once (%d)"):format(most))
		clear()
		-- stunned as it winds up: no blow. Chilled: still slow after a rooted move
		local gdef = Enemies.Golem
		local g = ES:Spawn("Golem", room.center + Vector3.new(0, 5, 10), 20, RM:RunId(p), { noElite = true })
		task.wait(0.3)
		local gh = g:FindFirstChildOfClass("Humanoid")
		blows = 0
		task.delay(0.5, function() blows = 0 g:SetAttribute("StunnedUntil", os.clock() + 1.5) end)
		EM.try("stomp", g, gdef, g.PrimaryPart, gh, 10, root, 2)
		check(blows == 0, "a foe stunned in its wind-up lands nothing")
		g:SetAttribute("StunnedUntil", 0)
		g:SetAttribute("Slowed", 0.5)
		EM.try("stomp", g, gdef, g.PrimaryPart, gh, 10, root, 2)
		check(gh.WalkSpeed <= gdef.MoveSpeed * 0.5 + 0.1, ("a chill outlasts a stomp (speed %.1f of %.1f)"):format(gh.WalkSpeed, gdef.MoveSpeed))
		clear()
	end
	root.Anchored = false
end, debug.traceback)
CB.ApplyDamageToPlayer, PS.FireEnemyProjectile = struck, fire
if not ok then check(false, tostring(err)) end
if RM:GetRunState(p) then RM:EndRun(p, "abandoned") end
log(bad == 0 and "ALL RIGHT" or bad .. " BAD")
workspace:SetAttribute("MovesDone", true)
