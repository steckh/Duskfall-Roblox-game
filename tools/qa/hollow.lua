-- Duskfall QA: the Hollow (Studio only; not part of the game). Solo, about two
-- minutes. Set the workspace attribute QAStore before Play, then put this
-- in a Script in ServerScriptService. HollowOnly "data,change,paths,weapons,shade"
-- narrows it. Results: workspace attribute HollowLog (HollowDone at the end); the
-- last line is ALL RIGHT or the number that went wrong.
--   data     cost, rows in every table, an old profile, the drop list
--   change   the hunger fills, what letting it out is worth, how it ends
--   paths    all six path abilities and the three callings
--   weapons  the ten claws: a model, a blow, an aura
--   shade    a fallen Hollow's shade fights with their pounce
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local SSS = game.ServerScriptService.Server
local Shared = game.ReplicatedStorage.Shared
local CollectionService = game:GetService("CollectionService")
local RM, DS, ES, CS = require(SSS.RunManager), require(SSS.DataService), require(SSS.EnemyService), require(SSS.CombatService)
local AS, PS, WA, Hunger = require(SSS.AbilityService), require(SSS.PathService), require(SSS.WeaponAuras), require(SSS.Hunger)
local Meta = require(SSS.MetaService)
local Weapons, Models, Claws = require(Shared.Weapons), require(Shared.WeaponModels), require(Shared.Claws)
local Classes, Abilities, Paths = require(Shared.Classes), require(Shared.Abilities), require(Shared.Paths)
local Shades, Camps, Gear, SkillTree = require(Shared.Shades), require(Shared.Camps), require(Shared.Gear), require(Shared.SkillTree)
local Monetization = require(Shared.Monetization)
local HERO = "Hollow"
local TUNE = Hunger.TUNE

local errors, seen = {}, {}
game:GetService("LogService").MessageOut:Connect(function(msg, kind)
	if msg:find("ContentId", 1, true) then return end -- (pictures of the tester's own avatar)
	if kind ~= Enum.MessageType.MessageError and kind ~= Enum.MessageType.MessageWarning then return end
	local key = msg:sub(1, 200)
	if not seen[key] then
		seen[key] = true
		table.insert(errors, (kind == Enum.MessageType.MessageError and "E: " or "W: ") .. key)
	end
end)
local lines, bad = {}, 0
local function log(s) table.insert(lines, s); workspace:SetAttribute("HollowLog", table.concat(lines, "\n")) end
local function check(what, ok, got)
	if not ok then bad += 1 end
	log((ok and "ok   " or "BAD  ") .. what .. (got ~= nil and "  (" .. tostring(got) .. ")" or ""))
	return ok
end
workspace:SetAttribute("HollowDone", nil)
local only = workspace:GetAttribute("HollowOnly")
local function wanted(part: string): boolean return only == nil or table.find(only:split(","), part) ~= nil end

local p = game.Players:GetPlayers()[1] or game.Players.PlayerAdded:Wait()
while not DS:Get(p) or not p.Character do task.wait(0.2) end
local prof = DS:Get(p)
prof.TutorialDone, prof.HeroPicked, prof.SeenIntro = true, true, true
prof.Soul = prof.Soul or { Shards = 0, Nodes = {}, Ability = {}, Paths = {}, Bosses = {} }
prof.Soul.Paths, prof.Soul.Ability = prof.Soul.Paths or {}, prof.Soul.Ability or {}
if RM:GetRunState(p) then RM:EndRun(p, "Quit") task.wait(1) end
prof.SavedRun = nil

local function near(a: number, b: number, by: number?): boolean return math.abs(a - b) <= (by or 0.01) end
local function untilTrue(secs: number, fn: () -> any): boolean
	local t = os.clock()
	while os.clock() - t < secs do
		if fn() then return true end
		task.wait(0.1)
	end
	return fn() and true or false
end
local function rootOf(): BasePart return p.Character:FindFirstChild("HumanoidRootPart") end
local function humOf(): Humanoid return p.Character:FindFirstChildOfClass("Humanoid") end
local function shield(on: boolean)
	local old = p.Character:FindFirstChild("QAShield")
	if old and not on then old:Destroy() end
	if on and not old then
		local ff = Instance.new("ForceField")
		ff.Name = "QAShield"
		ff.Visible = false
		ff.Parent = p.Character
	end
end
local function clearFoes()
	for _, e in CollectionService:GetTagged("Enemy") do e:Destroy() end
end
-- a foe that stands where it is put
local function foeAt(at: Vector3, health: number?, still: boolean?): (Model?, Humanoid?)
	local e = ES:Spawn("Skeleton", at, 1, RM:RunId(p), { noElite = true })
	if not e then return nil, nil end
	e:SetAttribute("XPValue", 0)
	local h = e:FindFirstChildOfClass("Humanoid") :: Humanoid
	h.MaxHealth = health or 100000
	h.Health = h.MaxHealth
	if still ~= false and e.PrimaryPart then e.PrimaryPart.Anchored = true end
	return e, h
end

-- a run as the hero, with a path (or none) learned to mastery
local function begin(pathId: string?): any
	prof.UnlockedClasses[HERO] = true
	prof.Soul.Paths[HERO] = pathId and { Active = pathId, Steps = { [pathId] = 3 } } or nil
	RM:StartRun(p, HERO, 4242)
	if not untilTrue(12, function() return RM:GetRunState(p) and RM:GetRunState(p).Floor_ end) then return nil end
	task.wait(1)
	local rs = RM:GetRunState(p)
	rs.XPToNext = 1e9 -- a level-up would stop everything
	rs.Modifiers.DodgeChance = 0
	shield(true)
	clearFoes()
	return rs
end
local function stop()
	if RM:GetRunState(p) then RM:EndRun(p, "Quit") end
	task.wait(1.2)
end
local function cast(rs, slot: number?)
	AS:Clear(p)
	rs.Mana = 1000
	local ok, err = pcall(function() AS:HandleRequest(p, rootOf().CFrame.LookVector, slot or 1) end)
	if not ok then table.insert(errors, "E: cast " .. tostring(err)) end
	task.wait(0.45)
end

-- foes in a row in front; what each loses while `fn` runs, in the hero's own damage
local home: CFrame
local function harm(rs, fn: () -> (), secs: number?, ahead: number?): (number, number, { Model })
	clearFoes()
	rootOf().CFrame = home
	task.wait(0.15)
	local foes, list = {}, {}
	for i = -1, 1 do
		local e, h = foeAt(home.Position + home.LookVector * (ahead or 8) + home.RightVector * i * 4)
		if e and h then table.insert(foes, h) table.insert(list, e) end
	end
	task.wait(0.2)
	fn()
	task.wait(secs or 0.8)
	local all, hit = 0, 0
	for _, h in foes do
		local lost = h.MaxHealth - h.Health
		all += lost
		if lost > 0 then hit += 1 end
	end
	return all / rs.DerivedStats.Damage, hit, list
end
local function calm(rs) -- back to normal, and empty
	if rs.BeastUntil then rs.BeastUntil = 0 untilTrue(1, function() return rs.BeastUntil == nil end) end
	untilTrue(1.5, function() return near(rs.Modifiers.LightGuard or 0, 0) end)
	rs.Hunger = 0
end

-- ===== data =====
local function data()
	local c = Classes[HERO]
	check("costs 1500 Echoes and isn't sold", c.UnlockCost == 1500 and not Monetization.isGated(HERO), c.UnlockCost)
	prof.UnlockedClasses[HERO] = nil
	local had = prof.Echoes
	prof.Echoes = 1499
	Meta:UnlockClass(p, HERO)
	check("1499 Echoes are not enough", not prof.UnlockedClasses[HERO] and prof.Echoes == 1499)
	prof.Echoes = 2000
	Meta:UnlockClass(p, HERO)
	check("1500 unlock the hero", prof.UnlockedClasses[HERO] == true and prof.Echoes == 500, prof.Echoes)
	prof.Echoes = had
	local place = nil
	for i, k in Classes.getOrdered() do if k.Id == HERO then place = i end end
	check("in the list of eleven heroes", place ~= nil and #Classes.getOrdered() == 11, place)
	local sum = 0
	for _, n in SkillTree.defaultLevels(HERO) do sum += n end
	check("100 points of its own", sum == 100, sum)
	check("ability and starter exist", Abilities[c.Ability] ~= nil and Weapons[c.StartingWeapon] ~= nil)
	check("a shade knows its move", Shades.POWERS[c.Ability] ~= nil)
	check("three paths", #(Paths.ByClass[HERO] or {}) == 3)
	local ids = {}
	for classId, list in Paths.ByClass do
		for _, path in list do
			if ids[path.Id] then check("no two paths share an id", false, path.Id) end
			ids[path.Id] = classId
		end
	end
	local Bonds = require(Shared.Bonds)
	for _, path in Paths.ByClass[HERO] or {} do
		check(path.Id .. " has both abilities", Abilities[path.Skill] ~= nil and Abilities[path.Mastery] ~= nil)
		check(path.Id .. "'s can combine with a friend's", Bonds.ELEMENT[path.Skill] ~= nil and Bonds.ELEMENT[path.Mastery] ~= nil)
	end
	prof.SkillLevels[HERO], prof.SkillPoints[HERO], prof.EquippedWeapon[HERO], prof.Inventory[HERO] = nil, nil, nil, nil
	prof.Soul.Paths[HERO], prof.Soul.Ability[HERO] = nil, nil
	if prof.HeroLook then prof.HeroLook[HERO] = nil end
	local rs = begin(nil)
	check("an old profile starts a run", rs ~= nil and rs.WeaponId == c.StartingWeapon, rs and rs.WeaponId)
	if rs then log(("      %d health, %.1f armor"):format(rs.DerivedStats.MaxHealth, rs.DerivedStats.Armor)) end
	stop()
	local found, wrong = {}, {}
	for rank = 1, 4 do
		for _ = 1, 60 do
			local id = Weapons.classDropId(HERO, rank)
			local w = id and Weapons[id]
			if not w or w.Starter or w.Premium or w.Relic then table.insert(wrong, tostring(id)) else found[id] = true end
		end
	end
	local got, own = 0, 0
	for id, w in Claws do
		if Weapons.familyOf(id) ~= "Claw" then table.insert(wrong, id .. " family") end
		if not w.Starter and not w.Relic then
			own += 1
			if found[id] then got += 1 end
		end
	end
	check("every pair of claws drops, nothing else does", #wrong == 0 and got == own, ("%d of %d; %s"):format(got, own, table.concat(wrong, ", ")))
	for id in Weapons :: any do
		if type(id) == "string" and id:find("^Gen_Claw") then check("no made-up claws", false, id) end
	end
end

-- ===== letting it out =====
local function change()
	local rs = begin(nil)
	if not check("a run starts", rs ~= nil) then return end
	home = rootOf().CFrame
	task.wait(0.5)
	check("the screen is told: hunger 0", p:GetAttribute("Hunger") == 0 and p:GetAttribute("BeastEnds") == nil, p:GetAttribute("Hunger"))
	-- it fills by fighting
	clearFoes()
	foeAt(home.Position + home.LookVector * 5)
	local swings = 0
	while Hunger:Of(p) < 50 and swings < 80 do
		CS:HandlePlayerAttack(p, home.LookVector)
		swings += 1
		task.wait(0.42)
	end
	check("swings fill it", Hunger:Of(p) >= 50, ("half full after %d swings at one foe"):format(swings))
	rs.Hunger = 40
	local blows, hit = harm(rs, function() cast(rs) end)
	check("not full: a lunge and a rake", hit == 3 and not Hunger:Changed(p), ("%.1f blows"):format(blows))
	check("...that feeds it, three foes at most", Hunger:Of(p) > 40 and Hunger:Of(p) < 55, ("%.1f"):format(Hunger:Of(p)))
	local off = (rootOf().Position - home.Position) * Vector3.new(1, 0, 1)
	check("...and stops short of them", off.Magnitude < 8, ("moved %.1f"):format(off.Magnitude))
	clearFoes()
	rs.Hunger = 0
	rootOf().CFrame = home
	cast(rs)
	log(("      with nobody there it carries %.1f studs"):format(((rootOf().Position - home.Position) * Vector3.new(1, 0, 1)).Magnitude))
	-- full
	local plain, speed, atk = rs.Modifiers.DamageMult, rs.DerivedStats.MoveSpeed, rs.DerivedStats.AttackSpeed
	rs.Hunger = 100
	local mana
	blows, hit = harm(rs, function() cast(rs) mana = rs.Mana end, 0.3, 6)
	check("full: out it comes, with a blow to all around", Hunger:Changed(p) and hit == 3, ("%.1f blows"):format(blows))
	check("...for no mana, and the skill is ready again", mana >= 100, mana)
	check("...everyone sees it", p.Character:GetAttribute("Beast") == true and (p:GetAttribute("BeastEnds") or 0) > workspace:GetServerTimeNow())
	check("+35% damage, 20% less taken, faster", near(rs.Modifiers.DamageMult / plain, TUNE.Damage) and near(rs.Modifiers.LightGuard or 0, TUNE.Guard)
		and rs.DerivedStats.MoveSpeed > speed and rs.DerivedStats.AttackSpeed > atk,
		("x%.2f, speed %.1f to %.1f"):format(rs.Modifiers.DamageMult / plain, speed, rs.DerivedStats.MoveSpeed))
	local t = os.clock()
	blows, hit = harm(rs, function() cast(rs) end, 1, 10)
	check("changed: a pounce", hit == 3 and Hunger:Changed(p), ("%.1f blows"):format(blows))
	check("hunger doesn't fill meanwhile", rs.Hunger == 100)
	check("it goes back in by itself", untilTrue(12, function() return p.Character:GetAttribute("Beast") == nil end), ("%.1f s more"):format(os.clock() - t))
	task.wait(1)
	check("...and leaves nothing behind", near(rs.Modifiers.DamageMult, plain, 0.001) and near(rs.Modifiers.LightGuard or 0, 0) and near(rs.DerivedStats.MoveSpeed, speed, 0.01) and rs.Hunger == 0)
	-- a boon being picked stops the clock
	rs.Hunger = 100
	cast(rs)
	t = os.clock()
	ES:SetOwnerFrozen(p.UserId, true)
	task.wait(3)
	ES:SetOwnerFrozen(p.UserId, false)
	untilTrue(14, function() return rs.BeastUntil == nil end)
	check("8 s, not counting a boon being picked", near(os.clock() - t, TUNE.Time + 3, 1.5), ("%.1f"):format(os.clock() - t))
	rs.AbilityRank = 3
	rs.Hunger = 100
	cast(rs)
	check("awakened: 2 s longer", rs.BeastUntil ~= nil and rs.BeastUntil - os.clock() > TUNE.Time + 1)
	RM:AdvanceFloor(p)
	task.wait(2)
	check("lasts over a stair", RM:GetRunState(p) == rs)
	stop()
	check("gone when the run ends", p:GetAttribute("Hunger") == nil and (p.Character == nil or p.Character:GetAttribute("Beast") == nil))
end

-- ===== paths =====
local function paths()
	for _, path in Paths.ByClass[HERO] do
		local rs = begin(path.Id)
		if not check(path.Id .. ": a run starts", rs ~= nil) then stop() continue end
		check(path.Id .. ": both abilities are there", (rs.ExtraAbilities or {})[1] == path.Skill and (rs.ExtraAbilities or {})[2] == path.Mastery)
		home = rootOf().CFrame
		task.wait(0.4)
		local function kill(n: number)
			for i = 1, n do
				local e = foeAt(home.Position + home.LookVector * 9 + home.RightVector * (i - 3) * 3, 1)
				if e then CS:ApplyDamageToEnemy(e, 50, { attacker = p }) end
			end
		end
		if path.Id == "Beast" then
			local blows, hit = harm(rs, function() cast(rs, 2) end, 1.2, 6)
			check("Maul: five bleeding rakes", hit >= 2, ("%.1f blows"):format(blows))
			calm(rs)
			local more, _ = harm(rs, function() Hunger:Change(p) cast(rs, 2) end, 1.2, 6)
			check("...more of them while changed", more > blows * 1.4, ("%.1f blows"):format(more))
			calm(rs)
			clearFoes()
			Hunger:Change(p)
			local before = rs.BeastUntil
			kill(9)
			check("Not Yet: kills keep it out, 6 s at most", near(rs.BeastUntil - before, 6, 0.1), rs.BeastUntil - before)
			calm(rs)
			blows, hit = harm(rs, function() cast(rs, 3) end)
			check("Off the Chain: out at once, hungry or not", Hunger:Changed(p) and hit == 3, ("%.1f blows"):format(blows))
			before = rs.BeastUntil
			cast(rs, 3)
			check("...5 s more if it is out", near(rs.BeastUntil - before, 5, 0.1), rs.BeastUntil - before)
		elseif path.Id == "Jailer" then
			Hunger:Change(p)
			task.wait(0.3)
			check("Short Leash: 32% less taken while changed", near(rs.Modifiers.LightGuard or 0, TUNE.Guard + 0.12), rs.Modifiers.LightGuard)
			rs.BeastUntil = 0
			task.wait(0.6)
			check("...and a third of the hunger is left", near(rs.Hunger, 33, 1), rs.Hunger)
			calm(rs)
			rs.Ward = nil
			clearFoes()
			local e = foeAt(home.Position + home.LookVector * 18, nil, false)
			task.wait(0.2)
			local was = e and (e.PrimaryPart.Position - home.Position).Magnitude or 0
			cast(rs, 2)
			local now = e and e.PrimaryPart and (e.PrimaryPart.Position - rootOf().Position).Magnitude or 99
			check("Leash: drags them in, and a ward", now < was - 5 and rs.Ward ~= nil, ("%.1f to %.1f studs"):format(was, now))
			local blows, hit = harm(rs, function() cast(rs, 3) end, 2)
			check("Black Ground: hurts, slows and guards", hit == 3 and near(rs.Modifiers.LightGuard or 0, 0.2), ("%.1f blows in 2 s, guard %.2f"):format(blows, rs.Modifiers.LightGuard or 0))
			check("...for 8 s", untilTrue(10, function() return near(rs.Modifiers.LightGuard or 0, 0) end))
		else
			Hunger:Change(p)
			task.wait(0.3)
			check("Loose Ends: two shadows when it comes out", PS:Allies(p) == 2, PS:Allies(p))
			rs.Modifiers.HungerSplit = 1
			clearFoes()
			kill(1)
			check("...and one from a kill", PS:Allies(p) == 3, PS:Allies(p))
			rs.Modifiers.HungerSplit = 0.12
			calm(rs)
			check("...for 8 s", untilTrue(10, function() return PS:Allies(p) == 0 end), PS:Allies(p))
			local blows, hit = harm(rs, function() cast(rs, 2) end, 4)
			check("Scatter: three shadows that fight", hit == 3 and PS:Allies(p) == 3, ("%.1f blows in 4 s"):format(blows))
			untilTrue(6, function() return PS:Allies(p) == 0 end)
			blows, hit = harm(rs, function() cast(rs, 3) end, 8)
			check("Many Mouths: six of them", PS:Allies(p) == 6, ("%d, %.1f blows in 8 s"):format(PS:Allies(p), blows))
			local h = {}
			for _, e in CollectionService:GetTagged("Enemy") do h[e] = e:FindFirstChildOfClass("Humanoid").Health end
			task.wait(1.6)
			local burst = 0
			for e, was in h do
				local hum = e:FindFirstChildOfClass("Humanoid")
				if hum then burst += was - hum.Health end
			end
			check("...that burst at the end", PS:Allies(p) == 0 and burst > 0, ("%.1f blows"):format(burst / rs.DerivedStats.Damage))
		end
		stop()
	end
	prof.Soul.Paths[HERO] = nil
end

-- ===== weapons =====
local function weapons()
	local rs = begin(nil)
	if not check("weapons: a run starts", rs ~= nil) then return end
	local home = rootOf().CFrame
	local wrong, n = {}, 0
	for id, w in Claws do
		n += 1
		local ok, m = pcall(Models.build, id, 1.9)
		if not ok then table.insert(wrong, id .. ": " .. tostring(m)) continue end
		if not m:FindFirstChild("Grip") or not m:FindFirstChild("Tip") then table.insert(wrong, id .. " has no grip or no point") end
		m:Destroy()
		if not Weapons.auraOf(id) or not Weapons.traitOf(id) then table.insert(wrong, id .. " has no aura or trait") end

		RM:EquipWeapon(p, id)
		clearFoes()
		local foe, h = foeAt(home.Position + home.LookVector * 6)
		foeAt(home.Position + home.LookVector * 7 + home.RightVector * 3)
		WA:Step(p)
		task.wait(0.15)
		if foe and h then
			local tellAura, err = pcall(function()
				WA:Step(p)
				WA:OnHit(p, foe, h, 10, id, { isCrit = true })
				WA:OnKill(p, foe, nil)
			end)
			if not tellAura then table.insert(wrong, id .. " aura: " .. tostring(err)) end
			-- a real swing
			local before = h.Health
			for _ = 1, 4 do
				CS:HandlePlayerAttack(p, home.LookVector)
				task.wait(w.Cooldown + 0.05)
			end
			if h.Health >= before then table.insert(wrong, id .. " doesn't hit") end
		end
	end
	check("ten pairs", n == 10, n)
	check("each builds, hits and has its aura", #wrong == 0, table.concat(wrong, "; "))
	clearFoes()
	stop()
end

-- ===== its shade =====
local function shade()
	prof.UnlockedClasses.Warrior = true
	prof.Shade = { class = HERO, look = "M:Own", gear = "", weapon = "CellarHooks", floor = 6, gold = 500, at = os.time() }
	RM:StartRun(p, "Warrior", 4242)
	untilTrue(12, function() return RM:GetRunState(p) and RM:GetRunState(p).Floor_ end)
	local rs = RM:GetRunState(p)
	if not check("shade: a run starts", rs ~= nil) then return end
	rs.XPToNext = 1e9
	rs.Modifiers.DodgeChance = 0
	rs.Floor = 5
	RM:AdvanceFloor(p)
	untilTrue(8, function() return rs.Floor_ and rs.Floor == 6 end)
	task.wait(1)
	local room = nil
	for _, r in rs.Floor_.rooms do if r.shade then room = r end end
	if not check("shade: it waits on floor 6", room ~= nil) then stop() return end
	rootOf().CFrame = CFrame.new(room.center + Vector3.new(0, 4, 22))
	task.wait(1)
	local it = nil
	for _, e in CollectionService:GetTagged("Enemy") do
		if e:GetAttribute("RunOwnerUserId") == RM:RunId(p) then
			if e:GetAttribute("ShadeRoom") then it = e else e:Destroy() end
		end
	end
	if check("shade: it comes", it ~= nil) then
		local blows, casts = 0, 0
		it:GetAttributeChangedSignal("AttackSeq"):Connect(function()
			if it:GetAttribute("ShadeCast") then casts += 1 else blows += 1 end
		end)
		local hum = humOf()
		for _ = 1, 60 do
			task.wait(0.2)
			if hum.Health < hum.MaxHealth * 0.6 then hum.Health = hum.MaxHealth end
		end
		check("shade: it swings and pounces", blows > 0 and casts > 0, ("%d blows, %d casts"):format(blows, casts))
	end
	prof.Shade = nil
	stop()
end

for _, part in { { "data", data }, { "change", change }, { "paths", paths }, { "weapons", weapons }, { "shade", shade } } do
	if not wanted(part[1] :: string) then continue end
	log("== " .. (part[1] :: string))
	local ok, err = pcall(part[2] :: any)
	if not ok then
		check(part[1] .. " ran to the end", false, err)
		pcall(stop)
	end
end
check("no errors or warnings", #errors == 0, #errors > 0 and table.concat(errors, "\n") or nil)
log(bad == 0 and "ALL RIGHT" or bad .. " BAD")
workspace:SetAttribute("HollowDone", true)
