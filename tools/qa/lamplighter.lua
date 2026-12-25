-- Duskfall QA: the Lamplighter (Studio only; not part of the game). Solo, about
-- three minutes. Set the workspace attribute QAStore before Play, then put this
-- in a Script in ServerScriptService. LampOnly "data,lamps,paths,weapons,shade"
-- narrows it. Results: workspace attribute LampLog (LampDone at the end); the
-- last line is ALL RIGHT or the number that went wrong.
--   data     cost, rows in every table, an old profile, the drop list
--   lamps    planting, the limit, who the light helps and hinders, how it ends
--   paths    all six path abilities and the three callings
--   weapons  the ten lanterns: a model, a blow, an aura
--   shade    a fallen Lamplighter's shade swings and stands lamps
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local SSS = game.ServerScriptService.Server
local Shared = game.ReplicatedStorage.Shared
local CollectionService = game:GetService("CollectionService")
local RM, DS, ES, CS = require(SSS.RunManager), require(SSS.DataService), require(SSS.EnemyService), require(SSS.CombatService)
local AS, PS, WA, Lamps = require(SSS.AbilityService), require(SSS.PathService), require(SSS.WeaponAuras), require(SSS.Lamps)
local Meta = require(SSS.MetaService)
local Weapons, Models, Lanterns = require(Shared.Weapons), require(Shared.WeaponModels), require(Shared.Lanterns)
local Classes, Abilities, Paths = require(Shared.Classes), require(Shared.Abilities), require(Shared.Paths)
local Shades, Camps, Gear, SkillTree = require(Shared.Shades), require(Shared.Camps), require(Shared.Gear), require(Shared.SkillTree)
local Monetization = require(Shared.Monetization)
local HERO = "Lamplighter"
local TUNE = Lamps.TUNE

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
local function log(s) table.insert(lines, s); workspace:SetAttribute("LampLog", table.concat(lines, "\n")) end
local function check(what, ok, got)
	if not ok then bad += 1 end
	log((ok and "ok   " or "BAD  ") .. what .. (got ~= nil and "  (" .. tostring(got) .. ")" or ""))
	return ok
end
workspace:SetAttribute("LampDone", nil)
local only = workspace:GetAttribute("LampOnly")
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
local function away(home: CFrame) rootOf().CFrame = home + Vector3.new(0, 0, 40) end

-- ===== data =====
local function data()
	local c = Classes[HERO]
	check("costs 1000 Echoes and isn't sold", c.UnlockCost == 1000 and not Monetization.isGated(HERO), c.UnlockCost)
	prof.UnlockedClasses[HERO] = nil
	local had = prof.Echoes
	prof.Echoes = 999
	Meta:UnlockClass(p, HERO)
	check("999 Echoes are not enough", not prof.UnlockedClasses[HERO] and prof.Echoes == 999)
	prof.Echoes = 1500
	Meta:UnlockClass(p, HERO)
	check("1000 unlock the hero", prof.UnlockedClasses[HERO] == true and prof.Echoes == 500, prof.Echoes)
	prof.Echoes = had

	local place = nil
	for i, k in Classes.getOrdered() do if k.Id == HERO then place = i end end
	check("in the list of ten heroes", place ~= nil and #Classes.getOrdered() == 10, place)
	local sum = 0
	for _, n in SkillTree.defaultLevels(HERO) do sum += n end
	check("100 points of its own", sum == 100, sum)
	check("ability and starter exist", Abilities[c.Ability] ~= nil and Weapons[c.StartingWeapon] ~= nil)
	check("a shade knows its move", Shades.POWERS[c.Ability] ~= nil)
	check("three paths", #(Paths.ByClass[HERO] or {}) == 3)
	for _, path in Paths.ByClass[HERO] or {} do
		check(path.Id .. " has both abilities", Abilities[path.Skill] ~= nil and Abilities[path.Mastery] ~= nil)
	end

	-- a profile from before this hero: no levels, no bag, nothing
	prof.SkillLevels[HERO], prof.SkillPoints[HERO], prof.EquippedWeapon[HERO], prof.Inventory[HERO] = nil, nil, nil, nil
	prof.Soul.Paths[HERO], prof.Soul.Ability[HERO] = nil, nil
	if prof.HeroLook then prof.HeroLook[HERO] = nil end
	local rs = begin(nil)
	check("an old profile starts a run", rs ~= nil and rs.WeaponId == c.StartingWeapon, rs and rs.WeaponId)
	if rs then
		check("health and armor", near(rs.DerivedStats.MaxHealth, 182, 40), ("%d health, %.1f armor"):format(rs.DerivedStats.MaxHealth, rs.DerivedStats.Armor))
	end
	stop()

	-- what it can find
	local found, wrong = {}, {}
	for rank = 1, 4 do
		for _ = 1, 60 do
			local id = Weapons.classDropId(HERO, rank)
			local w = id and Weapons[id]
			if not w or w.Starter or w.Premium or w.Relic then table.insert(wrong, tostring(id)) else found[id] = true end
		end
	end
	local lanterns, own = 0, 0
	for id, w in Lanterns do
		if Weapons.familyOf(id) ~= "Lantern" then table.insert(wrong, id .. " family") end
		if not w.Starter and not w.Relic then
			own += 1
			if found[id] then lanterns += 1 end
		end
	end
	check("every lantern drops at its rarity, nothing else does", #wrong == 0 and lanterns == own, ("%d of %d; %s"):format(lanterns, own, table.concat(wrong, ", ")))
	for id in Weapons :: any do
		if type(id) == "string" and id:find("^Gen_Lantern") then check("no made-up lantern", false, id) end
	end
end

-- ===== lamps =====
local function lamps()
	local rs = begin(nil)
	if not check("a run starts", rs ~= nil) then return end
	local home = rootOf().CFrame
	local plain = rs.Modifiers.DamageMult
	cast(rs)
	local mine = Lamps:Of(p)
	check("the ability stands a lamp at the hero's feet", #mine == 1 and (mine[1].at - rootOf().Position).Magnitude < 6, #mine)
	if #mine == 0 then stop() return end
	local part = mine[1].part
	check("it gets in nobody's way", not part.CanCollide and not part.CanQuery and not part.CanTouch and part.Anchored)

	-- the hero
	task.wait(0.7)
	check("in the light: +12% damage, 10% less taken", near(rs.Modifiers.DamageMult / plain, TUNE.HeroDamage) and near(rs.Modifiers.LightGuard or 0, TUNE.HeroGuard),
		("x%.3f, %.2f"):format(rs.Modifiers.DamageMult / plain, rs.Modifiers.LightGuard or 0))
	away(home)
	task.wait(1.8)
	check("out of it: nothing", near(rs.Modifiers.DamageMult, plain, 0.001) and near(rs.Modifiers.LightGuard or 0, 0), ("x%.3f"):format(rs.Modifiers.DamageMult / plain))
	rootOf().CFrame = home
	cast(rs)
	check("a second lamp", #Lamps:Of(p) == 2, #Lamps:Of(p))
	task.wait(0.8)
	check("two lamps do what one does", near(rs.Modifiers.DamageMult / plain, TUNE.HeroDamage) and near(rs.Modifiers.LightGuard or 0, TUNE.HeroGuard),
		("x%.3f"):format(rs.Modifiers.DamageMult / plain))
	local first = Lamps:Of(p)[1]
	cast(rs)
	check("a third puts the first out", #Lamps:Of(p) == 2 and first.part.Parent == nil, #Lamps:Of(p))

	-- a hit on the hero (the Stable Lantern's aura would give some of it back)
	local hum = humOf()
	rs.WeaponId = "FerryLamp"
	local function hurt(): number
		shield(false)
		hum.Health = hum.MaxHealth
		local before = hum.Health
		CS:ApplyDamageToPlayer(p, 60, nil)
		local lost = before - hum.Health
		shield(true)
		hum.Health = hum.MaxHealth
		return lost
	end
	local inside = hurt()
	away(home)
	task.wait(1.8)
	local outside = hurt()
	check("the same blow hurts 10% less in the light", outside > 0 and near(inside / outside, 1 - TUNE.HeroGuard, 0.02), ("%.1f and %.1f"):format(inside, outside))
	rootOf().CFrame = home

	-- foes
	local foe = foeAt(home.Position + home.LookVector * 9)
	local far = foeAt(home.Position + Vector3.new(0, 0, 60))
	task.wait(0.8)
	if foe and far then
		check("a foe in the light hits 12% weaker and is 15% slower", near(Lamps:Dim(foe), 1 - TUNE.FoeDamage) and near(Lamps:Pace(foe), 1 - TUNE.FoeSlow))
		check("one outside doesn't", Lamps:Dim(far) == 1 and Lamps:Pace(far) == 1)
		foe:SetAttribute("IsBoss", true)
		check("a boss feels half of it", near(Lamps:Dim(foe), 1 - TUNE.FoeDamage * TUNE.BossShare) and near(Lamps:Pace(foe), 1 - TUNE.FoeSlow * TUNE.BossShare))
		foe:SetAttribute("IsBoss", nil)
		foe:PivotTo(CFrame.new(home.Position + Vector3.new(0, 0, 60)))
		task.wait(1.6)
		check("it wears off outside", Lamps:Dim(foe) == 1)
	else
		check("foes to try it on", false)
	end
	clearFoes()
	-- how fast a real one walks
	local walker = foeAt(home.Position + home.LookVector * 11, nil, false)
	if walker then
		local slowest, base = math.huge, walker:GetAttribute("BaseSpeed") or walker:GetAttribute("WalkSpeed")
		for _ = 1, 20 do
			local h = walker:FindFirstChildOfClass("Humanoid")
			if h and h.WalkSpeed > 0 then slowest = math.min(slowest, h.WalkSpeed) end
			task.wait(0.1)
		end
		log(("      a skeleton walks at %.1f in the light (its own speed: %s)"):format(slowest, tostring(base)))
	end
	clearFoes()

	-- how it ends
	Lamps:ClearFor(p)
	cast(rs)
	local t = os.clock()
	ES:SetOwnerFrozen(p.UserId, true)
	task.wait(3)
	ES:SetOwnerFrozen(p.UserId, false)
	check("burns out by itself", untilTrue(TUNE.Life + 6, function() return #Lamps:Of(p) == 0 end), ("%.1f s"):format(os.clock() - t))
	check("...after 12 s, not counting a boon being picked", near(os.clock() - t, TUNE.Life + 3, 1.5))
	cast(rs)
	local floor = rs.Floor_
	rs.Floor_ = nil
	check("none can be stood between floors", Lamps:Plant(p, rs, rootOf().Position) == nil)
	rs.Floor_ = floor
	RM:AdvanceFloor(p)
	task.wait(1.5)
	check("gone on the next floor", #Lamps:Of(p) == 0, #Lamps:Of(p))
	shield(true)
	rs.AbilityRank = 3
	for _ = 1, 4 do cast(rs) end
	check("awakened: three stand", #Lamps:Of(p) == 3, #Lamps:Of(p))
	stop()
	check("gone when the run ends", #Lamps:Of(p) == 0 and #CollectionService:GetTagged("PlantedLamp") == 0)
end

-- ===== paths =====
local function paths()
	for _, path in Paths.ByClass[HERO] do
		local rs = begin(path.Id)
		if not check(path.Id .. ": a run starts", rs ~= nil) then stop() continue end
		check(path.Id .. ": both abilities are there", (rs.ExtraAbilities or {})[1] == path.Skill and (rs.ExtraAbilities or {})[2] == path.Mastery)
		local home = rootOf().CFrame
		local hum = humOf()
		-- foes in a row in front; what each loses while `fn` runs
		local function harm(fn: () -> (), secs: number?): (number, number)
			clearFoes()
			local foes = {}
			for i = -1, 1 do
				local e, h = foeAt(home.Position + home.LookVector * 8 + home.RightVector * i * 4)
				if e and h then table.insert(foes, h) end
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
			return all / rs.DerivedStats.Damage, hit
		end
		Lamps:ClearFor(p)

		if path.Id == "Beacon" then
			-- (mending: up to a tenth of the health a floor, whatever the time)
			cast(rs)
			hum.Health = hum.MaxHealth * 0.4
			local from = hum.Health
			task.wait(5)
			local got = (hum.Health - from) / hum.MaxHealth
			check("Beacon: the light mends slowly", got > 0.012 and got < 0.04, ("%.1f%% in 5 s"):format(got * 100))
			rs.Modifiers.LampMend = 0.2
			hum.Health = hum.MaxHealth * 0.4
			local t = os.clock()
			while os.clock() - t < 6 do
				if #Lamps:Of(p) == 0 then cast(rs) end
				task.wait(0.5)
			end
			local most = (hum.Health - from) / hum.MaxHealth
			check("...and stops at a tenth a floor", got + most <= TUNE.MendCap + 0.015, ("%.1f%%"):format((got + most) * 100))
			Lamps:ClearFor(p)
			rs.Ward = nil
			local blows, hit = harm(function() cast(rs, 2) end)
			check("Lampguard: stands a lamp, wards, and strikes", #Lamps:Of(p) == 1 and rs.Ward ~= nil and hit == 3, ("%.1f blows, %d lamps"):format(blows, #Lamps:Of(p)))
			rs.Ward = nil
			blows, hit = harm(function() cast(rs, 3) end)
			local great = nil
			for _, l in Lamps:Of(p) do if l.great then great = l end end
			check("Great Beacon: a great light and a ward", great ~= nil and great.radius == 20 and rs.Ward ~= nil and hit == 3, ("%.1f blows"):format(blows))
			check("...with a stronger guard in it", (rs.Modifiers.LightGuard or 0) > 0.2, rs.Modifiers.LightGuard)
			check("...that ends in 8 s", untilTrue(10, function() return great == nil or great.part.Parent == nil end))
		elseif path.Id == "Wildfire" then
			check("Wildfire: hits can burn", (rs.Modifiers.BurnChance or 0) >= 0.08)
			cast(rs)
			local blows, hit = harm(function() end, 3.2)
			check("Wildfire: foes in the light burn", hit == 3, ("%.2f blows a foe in 3 s"):format(blows / 3))
			Lamps:ClearFor(p)
			blows, hit = harm(function() cast(rs, 2) end)
			check("Oil and Spark: burns what is ahead, lamp or not", hit == 3, ("%.1f blows"):format(blows))
			blows, hit = harm(function() cast(rs, 3) end, 1.2)
			local alone = blows
			check("Every Flame: a ring round the hero", hit == 3, ("%.1f blows"):format(blows))
			cast(rs)
			cast(rs)
			blows, hit = harm(function() cast(rs, 3) end, 1.2)
			check("...and one from every lamp, which stays lit", blows > alone * 1.3 and #Lamps:Of(p) == 2, ("%.1f blows, %d lamps"):format(blows, #Lamps:Of(p)))
		else
			task.wait(1.2)
			local dark = rs.Modifiers.DamageMult
			cast(rs)
			task.wait(1.6)
			local lit = rs.Modifiers.DamageMult
			check("Snuffer: +15% away from the light", near(dark / lit, 1.15 / TUNE.HeroDamage, 0.02), ("x%.3f"):format(dark / lit))
			Lamps:ClearFor(p)
			task.wait(1.2)
			local weak, hit = harm(function() cast(rs, 2) end)
			check("Snuff Out: a weak hit with no lamp", hit == 3, ("%.1f blows"):format(weak))
			cast(rs)
			local strong = harm(function() cast(rs, 2) end)
			check("...a heavy one with a lamp, which goes out", strong > weak * 1.4 and #Lamps:Of(p) == 0, ("%.1f blows"):format(strong))
			cast(rs)
			cast(rs)
			local blows
			blows, hit = harm(function() cast(rs, 3) end, 1)
			check("Lights Out: every lamp goes out, everyone is hit", #Lamps:Of(p) == 0 and hit == 3, ("%.1f blows"):format(blows))
			local marked = 0
			for _, e in CollectionService:GetTagged("Enemy") do
				if near(e:GetAttribute("MarkBonus") or 0, 0.2) then marked += 1 end
			end
			check("...foes are marked and crits come easily", marked == 3 and (rs.Modifiers.CritChanceAdd or 0) >= 0.35, marked)
			check("...for 5 s", untilTrue(6, function() return (rs.Modifiers.CritChanceAdd or 0) < 0.35 end))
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
	for id, w in Lanterns do
		n += 1
		local ok, m = pcall(Models.build, id, 3.2)
		if not ok then table.insert(wrong, id .. ": " .. tostring(m)) continue end
		local hang, flame = m:FindFirstChild("Hang", true), m:FindFirstChild("Flame", true)
		if not hang or not hang:FindFirstChildOfClass("Weld") or not flame then table.insert(wrong, id .. " doesn't hang or glow") end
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
			local trait = Weapons.traitOf(id)
			if trait and trait.kind == "lit" and not near(foe:GetAttribute("MarkBonus") or 0, trait.power, 0.001) then
				table.insert(wrong, id .. " doesn't light its foe")
			end
		end
	end
	check("ten lanterns", n == 10, n)
	check("each builds, hangs, hits and has its aura", #wrong == 0, table.concat(wrong, "; "))
	clearFoes()
	stop()
end

-- ===== its shade =====
local function shade()
	prof.UnlockedClasses.Warrior = true
	prof.Shade = { class = HERO, look = "M:Own", gear = "", weapon = "StableLantern", floor = 6, gold = 500, at = os.time() }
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
		check("shade: it swings and stands its lamp", blows > 0 and casts > 0, ("%d blows, %d casts"):format(blows, casts))
		check("shade: its lamps are no real ones", #CollectionService:GetTagged("PlantedLamp") == 0)
	end
	prof.Shade = nil
	stop()
end

for _, part in { { "data", data }, { "lamps", lamps }, { "paths", paths }, { "weapons", weapons }, { "shade", shade } } do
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
workspace:SetAttribute("LampDone", true)
