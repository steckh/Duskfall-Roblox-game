-- Duskfall QA: bugs that were mended once and must stay mended (Studio only; not
-- part of the game). Put it into ServerScriptService while playing with the
-- workspace attribute QAStore set, and read the workspace attribute MendsLog.
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local SSS = game.ServerScriptService.Server
local RM, DS, US = require(SSS.RunManager), require(SSS.DataService), require(SSS.UpgradeService)
local CombatService, ES = require(SSS.CombatService), require(SSS.EnemyService)
local EnemyMoves, PathService = require(SSS.EnemyMoves), require(SSS.PathService)
local ProjectileService, AuraKinds = require(SSS.ProjectileService), require(SSS.AuraKinds)
local FoePowers = require(SSS.FoePowers)
local Enemies = require(game.ReplicatedStorage.Shared.Enemies)
local p = game.Players:GetPlayers()[1] or game.Players.PlayerAdded:Wait()
while not DS:Get(p) or not p.Character do task.wait(0.2) end
local prof = DS:Get(p)
prof.TutorialDone, prof.HeroPicked, prof.SeenIntro = true, true, true
local lines, bad = {}, 0
local function check(ok, what)
	if not ok then bad += 1 end
	table.insert(lines, (ok and "ok   " or "BAD  ") .. what)
	workspace:SetAttribute("MendsLog", table.concat(lines, "\n"))
end
local function near(a, b) return math.abs(a - b) < 0.001 end
local function start(opts)
	RM:StartRun(p, "Warrior", 4242, nil, opts)
	local t = os.clock()
	repeat task.wait(0.1) until (RM:GetRunState(p) and RM:GetRunState(p).Floor_) or os.clock() - t > 15
	task.wait(1.5)
	local rs = RM:GetRunState(p)
	rs.XPToNext = math.huge
	return rs
end
local function bare() -- no spawn shield in the way
	for _, c in p.Character:GetChildren() do if c:IsA("ForceField") then c:Destroy() end end
	task.wait(0.6)
end
local function foe(id, at)
	local e = ES:Spawn(id, at, 1, RM:RunId(p), { noElite = true })
	e.Humanoid.WalkSpeed = 0
	return e
end
local function clearFoes()
	for _, e in workspace.Enemies:GetChildren() do e:Destroy() end
	task.wait()
end

local function run()
	local rs = start()
	local root = p.Character.HumanoidRootPart
	local hum = p.Character.Humanoid
	rs.Modifiers.DodgeChance = 0

	-- a solo hero picking a boon can't be hurt; one who isn't, can
	bare()
	local before = hum.Health
	CombatService:ApplyDamageToPlayer(p, 10, root.Position + Vector3.new(5, 0, 0))
	check(hum.Health < before, "a blow hurts a hero who isn't picking")
	bare()
	US:Offer(p, rs)
	task.wait(0.2)
	before = hum.Health
	check(US:IsChoosing(p), "a boon is on offer")
	for _ = 1, 5 do CombatService:ApplyDamageToPlayer(p, 10, root.Position + Vector3.new(5, 0, 0)) task.wait(0.15) end
	check(hum.Health >= before, "nothing hurts a solo hero who is picking a boon")
	US:Clear(p)
	ES:SetOwnerFrozen(RM:RunId(p), false)
	hum.WalkSpeed = 16

	-- a boon taken under a buff is worth what it says
	rs.Modifiers.DamageMult = 1
	PathService:Buff(p, "QA", { DamageMult = { mult = 1.35 }, DodgeChance = { add = 0.2 } }, 1)
	check(near(rs.Modifiers.DamageMult, 1.35), "the buff raises damage")
	US:Grant(p, rs, "GlassCannon")
	local m = rs.Modifiers
	local full = m.DamageMult
	rs.Modifiers.DodgeChance += 0
	task.wait(2)
	local up = require(game.ReplicatedStorage.Shared.Upgrades).GlassCannon
	local clean = { Modifiers = table.clone(m), UpgradeStacks = {} }
	clean.Modifiers.DamageMult = 1
	pcall(up.Apply, clean)
	check(near(m.DamageMult, clean.Modifiers.DamageMult), ("Glass Cannon under a buff leaves x%.3f, taken without one x%.3f"):format(m.DamageMult, clean.Modifiers.DamageMult))
	check(near(full, clean.Modifiers.DamageMult * 1.35), "and the buff counts on top while it lasts")
	check(near(m.DodgeChance, 0), "the dodge it lent is gone again")
	m.DodgeChance = 0.2
	PathService:Buff(p, "QA", { DodgeChance = { add = 0.2 } }, 1)
	US:Grant(p, rs, "SwiftFeet")
	task.wait(2)
	check(m.DodgeChance >= 0.2, ("a dodge boon under a dance never lowers dodge (%.2f)"):format(m.DodgeChance))
	m.DodgeChance = 0

	-- a summoner killed mid-call raises nobody
	clearFoes()
	local at = root.Position + root.CFrame.LookVector * 14
	local caller = foe("Skeleton", at)
	task.spawn(function() EnemyMoves.try("summon", caller, Enemies.Skeleton, caller.PrimaryPart, caller.Humanoid, 1, root, 14) end)
	task.wait(0.75)
	caller.Humanoid.Health = 0
	task.wait(1)
	local n = 0
	for _, e in workspace.Enemies:GetChildren() do if not e:GetAttribute("Dead") then n += 1 end end
	check(n == 0, "a summoner killed mid-call raises nobody (" .. n .. ")")

	-- a corpse stops no arrow
	clearFoes()
	local dir = root.CFrame.LookVector
	local front, back = foe("Skeleton", root.Position + dir * 8), foe("Skeleton", root.Position + dir * 15)
	task.wait(0.2)
	front.PrimaryPart.Anchored, back.PrimaryPart.Anchored = true, true
	front:PivotTo(CFrame.new(root.Position + dir * 8))
	back:PivotTo(CFrame.new(root.Position + dir * 15))
	front.Humanoid.Health = 0
	task.wait(0.15)
	local hp = back.Humanoid.Health
	check(front.Parent ~= nil and front:GetAttribute("Dead") == true, "the front foe lies dead")
	ProjectileService:FirePlayerProjectile({ owner = p, origin = root.Position, direction = dir, speed = 120, damage = 5, range = 40, pierce = 0 })
	task.wait(0.4)
	check(back.Humanoid.Health < hp, "an arrow flies over the corpse and hits the foe behind")

	-- a foe killed mid-dash stops where it is
	clearFoes()
	local runner = foe("Skeleton", root.Position + dir * 30)
	task.wait(0.3)
	task.spawn(function() EnemyMoves.try("charge", runner, Enemies.Skeleton, runner.PrimaryPart, runner.Humanoid, 5, root, 30) end)
	local t = os.clock()
	local from = runner:GetPivot().Position
	repeat task.wait() until (runner:GetPivot().Position - from).Magnitude > 2 or os.clock() - t > 3
	local dashed = (runner:GetPivot().Position - from).Magnitude > 2
	runner.Humanoid.Health = 0
	task.wait(0.05)
	local fell = runner:GetPivot().Position
	task.wait(0.4)
	check(dashed and (runner.Parent == nil or (runner:GetPivot().Position - fell).Magnitude < 1.5), "a foe killed mid-dash stops there" .. (dashed and "" or " (it never dashed)"))

	-- a finishing blow goes through a raised shield
	clearFoes()
	local sure = FoePowers.soak
	local guard
	for id, def in Enemies do
		if type(def) == "table" and def.Behavior == "guard" then guard = id break end
	end
	if guard then
		local g = foe(guard, root.Position + dir * 8)
		task.wait(0.3)
		g:PivotTo(CFrame.lookAt(g:GetPivot().Position, root.Position))
		g:SetAttribute("Guard", true)
		check(sure(g, 100, { knockFrom = root.Position, attacker = p }) < 100, guard .. " turns a blow from the front")
		check(sure(g, 100, { knockFrom = root.Position, attacker = p, sure = true }) == 100, "but not a finishing one")
	else
		check(false, "no foe with a shield found")
	end

	-- venom that has run out starts again from one
	local dummy = foe("Skeleton", root.Position + dir * 12)
	local c = { notes = {}, aura = { count = 4, time = 0.3 } }
	for _ = 1, 4 do AuraKinds.HIT.venom(c, dummy, dummy.Humanoid, 10) end
	check(c.notes[dummy].n == 4, "four hits, four stacks of venom")
	task.wait(0.5)
	AuraKinds.HIT.venom(c, dummy, dummy.Humanoid, 10)
	check(c.notes[dummy].n == 1, "after it ran out a hit starts again from one")

	-- a chill doesn't come back with a saved run
	clearFoes()
	rs.ChilledUntil, rs.Chill, rs.WindReadyAt = os.clock() + 9999, 0.45, os.clock() + 9999
	RM:SaveRunOnLeave(p)
	local saved = RM:GetSavedRun(p)
	check(saved ~= nil and saved.ChilledUntil == nil and saved.Chill == nil and saved.WindReadyAt == nil, "a chill isn't saved with a run")
	if saved then
		saved.ChilledUntil, saved.Chill = os.clock() + 9999, 0.45 -- as in a save from before
		task.wait(1)
		p:LoadCharacter()
		task.wait(2)
		RM:ResumeRun(p)
		task.wait(3)
		local now = RM:GetRunState(p)
		check(now ~= nil and now.ChilledUntil == nil, "an old save that holds one is mended")
	end
	rs = RM:GetRunState(p)
	hum = p.Character.Humanoid

	-- a boon choice open as the run is saved and picked up: still owed, even when
	-- the hero leaves again while the floor is being built
	US:Offer(p, rs)
	RM:SaveRunOnLeave(p)
	check(RM:GetSavedRun(p).OwedBoons == 1, "the open choice is saved")
	check(hum.JumpHeight > 7, "the hero can jump after a run that ended with a choice open")
	task.wait(1)
	task.spawn(function() RM:ResumeRun(p) end)
	local t0 = os.clock()
	repeat task.wait() until RM:GetRunState(p) or os.clock() - t0 > 5
	RM:SaveRunOnLeave(p)
	local again = RM:GetSavedRun(p)
	check(again ~= nil and again.OwedBoons == 1, "and kept when they leave while the floor is built")
	task.wait(2)

	-- the pit leads back to the saved run, never over it
	if again then
		again.Gold = 4321
		require(SSS.Hub):StartFromEntry(p)
		task.wait(3)
		rs = RM:GetRunState(p)
		check(rs ~= nil and rs.Gold == 4321, "the castle's pit picks the saved run up")
	end

	-- a quest for runs with a boss beaten
	local quest = { active = true, completed = false, progress = 0, claimed = false }
	prof.QuestProgress.Conqueror_2 = quest
	RM:EndRun(p, "Quit")
	task.wait(1.5)
	check(quest.progress == 0, "a run without a boss doesn't count for Champion")
	rs = start()
	rs.BossFloorCleared = 1
	RM:EndRun(p, "Quit")
	task.wait(1.5)
	check(quest.progress == 1, "a run with a boss beaten does")

	-- the Weekly Descent leaves no shade
	local ShadeService, CampService = require(SSS.ShadeService), require(SSS.CampService)
	prof.Shade = nil
	rs = start()
	rs.Floor, rs.Contest = 9, "QA"
	check(ShadeService:Remember(p, rs) == nil and prof.Shade == nil, "a death in the Weekly Descent leaves no shade")
	rs.Contest = nil
	-- the yard leaves no camp and fills no Codex
	rs.Practice = true
	check(CampService:RecordOf(p) == nil, "the yard leaves no camp to raid")
	prof.Codex = prof.Codex or {}
	local id = "FirstWolf"
	RM:EquipWeapon(p, id)
	check(not (prof.Codex.Weapons and prof.Codex.Weapons[id]), "a weapon lent in the yard isn't in the Codex")
	rs.Practice = nil

	-- the Hollow's skill, given to another hero, still feeds and lets go
	local Hunger = require(SSS.Hunger)
	rs.AbilityId = "LetItOut"
	rs.Hunger = 100
	check(Hunger:Full(p), "the Warrior's hunger fills with Let It Out")
	Hunger:Change(p)
	task.wait(0.3)
	check(Hunger:Changed(p) and p.Character:GetAttribute("Beast") == true, "and lets the monster out")
	workspace:SetAttribute("MendsBeast", true)
	task.wait(workspace:GetAttribute("MendsHold") or 0)

	-- a closing server pays out a run that can't be kept
	local echoes = prof.Echoes
	rs.Downed = true
	rs.Kills, rs.Floor = 20, 6
	RM:CleanupPlayer(p)
	check(RM:GetRunState(p) == nil and RM:GetSavedRun(p) == nil and prof.Echoes > echoes, ("a run that can't be kept pays out (%d Echoes)"):format(prof.Echoes - echoes))
end
local ok, err = xpcall(run, debug.traceback)
if not ok then check(false, tostring(err)) end
pcall(function() RM:EndRun(p, "Quit") end)
table.insert(lines, bad == 0 and "ALL RIGHT" or bad .. " BAD")
workspace:SetAttribute("MendsLog", table.concat(lines, "\n"))
workspace:SetAttribute("MendsDone", true)
