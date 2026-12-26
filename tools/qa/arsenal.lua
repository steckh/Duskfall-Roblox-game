-- Duskfall QA: the 120 weapons of Shared/Arsenal and their auras (Studio only;
-- not part of the game). Set the workspace attribute QAStore to a name of your
-- own, paste this into a Script in ServerScriptService, press Play. Takes about
-- three minutes. Results: workspace attribute ArsenalLog (ArsenalDone at the end).
--   data    counts, names, damage a second against the older weapons, texts
--   models  builds every one: how many parts, how big, no two alike
--   fights  minutes of a standard fight for each weapon in a moment, on a clock of
--           its own: what share of the hero's damage its aura is worth. All in
--           one frame, high above the floor, with stand-ins for foes
--   live    equips each in turn, hits and kills real foes with real attacks
--   shots   the auras that shoot, wait or burn the ground, for real
-- ArsenalOnly "data,fights" runs just those. Delete the Script before saving.
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local SSS = game.ServerScriptService.Server
local Shared = game.ReplicatedStorage.Shared
local CollectionService = game:GetService("CollectionService")
local RM, DS, ES, CS = require(SSS.RunManager), require(SSS.DataService), require(SSS.EnemyService), require(SSS.CombatService)
local WA, PS, PathS, AS = require(SSS.WeaponAuras), require(SSS.ProjectileService), require(SSS.PathService), require(SSS.AbilityService)
local Events = require(SSS.ServerEvents)
local Weapons, Arsenal, Models = require(Shared.Weapons), require(Shared.Arsenal), require(Shared.WeaponModels)
local FX, GameConfig = require(Shared.WeaponAuraFX), require(Shared.GameConfig)

local lines, bad = {}, 0
local function log(s) table.insert(lines, s); workspace:SetAttribute("ArsenalLog", table.concat(lines, "\n")) end
local function check(name: string, ok: any, got: any?)
	if not ok then bad += 1 end
	log((ok and "ok    " or "WRONG ") .. name .. ((not ok and got ~= nil) and ("  got " .. tostring(got)) or ""))
end
-- one line for a whole list: the names of those that failed
local function none(name: string, list: { string })
	check(name, #list == 0, table.concat(list, "; "))
end
game:GetService("LogService").MessageOut:Connect(function(msg, kind)
	if msg:find("ContentId", 1, true) then return end -- (pictures of the tester's own avatar)
	if kind == Enum.MessageType.MessageError and not msg:find("TexturePack") then bad += 1 log("ERROR " .. msg:sub(1, 220)) end
end)
workspace:SetAttribute("ArsenalDone", nil)

local TIERS = { "Common", "Uncommon", "Rare", "Epic", "Legendary" }
local WANT = { Common = 19, Uncommon = 24, Rare = 29, Epic = 29, Legendary = 19 }
-- what an aura may be worth, as a share of the hero's damage a second
local BUDGET = { Common = 0.05, Uncommon = 0.08, Rare = 0.12, Epic = 0.17, Legendary = 0.28 }
-- how long EquipmentController makes each family
local LENGTH = { Sword = 3.3, Mace = 3.2, Axe = 3.6, Dagger = 2, Spear = 6.6, Scythe = 5.6, Staff = 5.6, Wand = 2, Bow = 4.4, Crossbow = 3, Gun = 2, Tome = 0.72, Lantern = 3.2, Claw = 1.9 }
-- the kinds the older Epic and Legendary weapons share
local OLD_KINDS = { siphon = true, wounded = true, star = true, quake = true, rift = true, zap = true, scorch = true, rime = true, gale = true, echo = true, aegis = true, fortune = true }

local ids: { string } = {}
for id in Arsenal.WEAPONS do table.insert(ids, id) end
table.sort(ids, function(a, b)
	local ra, rb = table.find(TIERS, Weapons[a].Rarity) :: number, table.find(TIERS, Weapons[b].Rarity) :: number
	if ra ~= rb then return ra < rb end
	return a < b
end)

-- ===== data =====
local function data()
	check("120 weapons", #ids == 120, #ids)
	local byTier, byFamily, byKind = {}, {}, {}
	local names, auraNames, texts = {}, {}, {}
	local wrong, dps = {}, {}
	for id, w in Weapons :: any do
		if type(w) ~= "table" or not w.Rarity or not w.Damage then continue end
		if names[w.Name] then table.insert(wrong, "two called " .. w.Name) end
		names[w.Name] = id
	end
	for _, id in ids do
		local w, a = Weapons[id], Weapons.auraOf(id)
		local fam = Weapons.familyOf(id)
		byTier[w.Rarity] = (byTier[w.Rarity] or 0) + 1
		byFamily[fam] = (byFamily[fam] or 0) + 1
		-- (the lanterns are all there are of their family: not extra, and one is the starter)
		if w.Id ~= id or (w.Starter == true) ~= (id == "StableLantern" or id == "CellarHooks") or w.Premium or (w.Extra == true) ~= (fam ~= "Lantern" and fam ~= "Claw") or (w.Rarity == "Legendary") ~= (w.Relic == true) then table.insert(wrong, id .. " flags") end
		if table.find(Weapons.PREMIUM, id) then table.insert(wrong, id .. " is sold") end
		if not Weapons.traitOf(id) then table.insert(wrong, id .. " has no trait") end
		if not a then table.insert(wrong, id .. " has no aura") continue end
		byKind[a.kind] = (byKind[a.kind] or 0) + 1
		if a.Tier ~= w.Rarity then table.insert(wrong, id .. " aura tier") end
		if auraNames[a.Name] or texts[a.Text] then table.insert(wrong, id .. " shares its aura") end
		auraNames[a.Name], texts[a.Text] = true, true
		if a.Text == "" or a.Text:find("[{}]") or a.Text:find("nil") then table.insert(wrong, id .. " text: " .. a.Text) end
		if not (FX.STYLES :: any)[a.Fx] then table.insert(wrong, id .. " particles " .. tostring(a.Fx)) end
	end
	for _, t in TIERS do check(("%d %s"):format(WANT[t], t), byTier[t] == WANT[t], byTier[t]) end
	for fam in LENGTH do
		if fam == "Lantern" or fam == "Claw" then check("10 of " .. fam, byFamily[fam] == 10, byFamily[fam]) continue end
		check("8 or 9 of " .. fam, byFamily[fam] == 8 or byFamily[fam] == 9, byFamily[fam])
	end
	none("every entry is sound", wrong)
	-- every hero, with every weapon they can find: damage a second on one foe. No
	-- weapon falls a sixth behind the middle of its rarity or runs a third ahead,
	-- and none is weaker than the middle of the rarity below. A burst that hits all
	-- around is worth two thirds as much on one foe.
	for _, class in require(Shared.Classes).getOrdered() do
		local b, by = class.BaseStats, {}
		for id, w in Weapons :: any do
			if type(w) ~= "table" or not w.Rarity or not w.Damage or w.Starter or w.Premium then continue end
			if not table.find(Weapons.CLASS_FAMILIES[class.Id], Weapons.familyOf(id)) then continue end
			local v = (w.Damage + b.Damage) * (1 + b.CritChance * (b.CritMult - 1)) * b.AttackSpeed / w.Cooldown
			if w.Type == "AoE" then v *= 1.5 end
			local tier = (w.Rarity == "Legendary" and not w.Relic) and 4 or table.find(TIERS, w.Rarity) :: number
			by[tier] = by[tier] or {}
			table.insert(by[tier], { v, id })
		end
		local below, row = 0, {}
		for tier = 1, 5 do
			local list = by[tier] or {}
			if #list == 0 then continue end
			table.sort(list, function(x, y) return x[1] < y[1] end)
			local mid = list[math.ceil(#list / 2)][1]
			table.insert(row, ("%.0f (%.0f-%.0f)"):format(mid, list[1][1], list[#list][1]))
			for _, e in list do
				if e[1] < mid * 0.8 or e[1] > mid * 1.35 or e[1] < below then table.insert(dps, ("%s %s %.0f"):format(class.Id, e[2], e[1])) end
			end
			below = mid
		end
		log(("      %-12s %s"):format(class.Id, table.concat(row, "  ")))
	end
	none("no weapon far ahead of its rarity, or behind it", dps)
	local kinds, fresh = 0, 0
	for k, n in byKind do
		kinds += 1
		if not OLD_KINDS[k] then fresh += 1 end
		if n > 6 then check("no more than 6 auras of a kind", false, k .. " " .. n) end
	end
	check("20 new kinds of aura or more", fresh >= 20, fresh)
	log(("      %d kinds, %d of them new"):format(kinds, fresh))
	-- every floor can still find something for every family
	local empty = {}
	for fam in LENGTH do
		for _, t in TIERS do
			local any = false
			for id in Arsenal.WEAPONS do any = any or (Weapons.familyOf(id) == fam and Weapons[id].Rarity == t) end
			if not any then table.insert(empty, fam .. " " .. t) end
		end
	end
	if #empty > 0 then log("      no new one of: " .. table.concat(empty, ", ")) end
end

-- ===== models =====
local function models()
	local wrong, seen = {}, {}
	local most, mostId = 0, ""
	for i, id in ids do
		local fam = Weapons.familyOf(id)
		local len = LENGTH[fam]
		local ok, m = pcall(Models.build, id, len)
		if not ok then table.insert(wrong, id .. ": " .. tostring(m)) continue end
		if not (Models.LOOKS :: any)[id] then table.insert(wrong, id .. " has no look of its own") end
		local n, shape = 0, {}
		for _, d in m:GetDescendants() do
			if d:IsA("BasePart") and d ~= m.PrimaryPart then
				n += 1
				table.insert(shape, ("%s %.2f %.2f %.2f"):format(d.Name, d.Size.X / len, d.Size.Y / len, d.Size.Z / len))
				if d.CanCollide or d.CanQuery or d.Anchored then table.insert(wrong, id .. " " .. d.Name .. " gets in the way") end
				-- a sword is a sword, not a slab
				if fam == "Sword" and d.Name == "Blade" and math.min(d.Size.X, d.Size.Y) > len * 0.17 then table.insert(wrong, id .. " is a slab") end
			end
		end
		if n > most then most, mostId = n, id end
		if n < 5 or n > (Weapons.familyOf(id) == "Claw" and 36 or 22) then table.insert(wrong, ("%s has %d parts"):format(id, n)) end
		local size = m:GetExtentsSize()
		local long = math.max(size.X, size.Y, size.Z) / len
		if long > 1.5 then table.insert(wrong, ("%s is %.2f of its length"):format(id, long)) end
		table.sort(shape)
		local key = table.concat(shape, ",")
		if seen[key] then table.insert(wrong, id .. " looks like " .. seen[key]) end
		seen[key] = id
		local fine, err = pcall(FX.onWeapon, m, Weapons.auraOf(id), false)
		if not fine then table.insert(wrong, id .. " aura look: " .. tostring(err)) end
		m:Destroy()
		if i % 20 == 0 then task.wait() end
	end
	none("every model builds, 5 to 22 parts (a claw 36), a fair size, no two alike", wrong)
	log(("      the most parts: %s, %d"):format(mostId, most))
end

-- ===== a run to stand in =====
local p = game.Players:GetPlayers()[1] or game.Players.PlayerAdded:Wait()
while not DS:Get(p) or not p.Character do task.wait(0.2) end
local prof = DS:Get(p)
prof.TutorialDone, prof.HeroPicked, prof.SeenIntro = true, true, true
if RM:GetRunState(p) then RM:EndRun(p, "Quit") task.wait(1) end
prof.SavedRun = nil

local function begin(classId: string)
	RM:StartRun(p, classId)
	local t = os.clock()
	while not (RM:GetRunState(p) and RM:GetRunState(p).Floor_) and os.clock() - t < 12 do task.wait(0.1) end
	task.wait(1)
	return RM:GetRunState(p)
end
local function heroRoot(): BasePart return p.Character:FindFirstChild("HumanoidRootPart") end
local function heroHum(): Humanoid return p.Character:FindFirstChildOfClass("Humanoid") end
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

-- a function of a service swapped for the length of a test
local swapped: { { any } } = {}
local function swap(t: any, name: string, fn: any)
	table.insert(swapped, { t, name, t[name] })
	t[name] = fn
end
local function putBack()
	for i = #swapped, 1, -1 do swapped[i][1][swapped[i][2]] = swapped[i][3] end
	table.clear(swapped)
end

-- ===== fights =====
-- 144 seconds: twelve against three foes, six against one, over and over. The
-- hero hits one foe at a time, which lasts three seconds of plain hits; rolls
-- every four seconds and is on the move about half the time; every tenth hit is
-- a crit; and is hurt for 8% of max health every three seconds.
local LENGTH_OF_FIGHT = 144

local function standIn(health: number): Model
	local m = Instance.new("Model")
	m.Name = "Slime"
	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = Vector3.new(2, 2, 2)
	root.Anchored = true
	root.CanCollide = false
	root.Parent = m
	m.PrimaryPart = root
	local hum = Instance.new("Humanoid")
	hum.MaxHealth = health
	hum.Health = health
	hum.Parent = m
	m.Parent = workspace.Enemies
	CollectionService:AddTag(m, "Enemy")
	return m
end

local function fight(id: string, rs: any, base: Vector3): any
	local w, a = Weapons[id], Weapons.auraOf(id)
	local stats = rs.DerivedStats
	local root, hum = heroRoot(), heroHum()
	local cd = w.Cooldown / stats.AttackSpeed
	local plain = (w.Damage + stats.Damage) * stats.DamageMult * GameConfig.GlobalDamageMultiplier / cd -- a second
	local ranged = w.Type == "Ranged"
	-- where the foes stand round the hero (one who burns the ground they left
	-- lets them come closer)
	local at = { { 6, 0 }, { -4, 6 }, { 5, -6 } }
	if ranged then at = a.kind == "trail" and { { 9, 0 }, { 11, 9 }, { 12, -7 } } or { { 22, 0 }, { 25, 10 }, { 27, -7 } } end

	local now, t0 = 1000, 1000
	local later: { { at: number, fn: () -> () } } = {}
	local out = { base = 0, extra = 0, taken = 0, saved = 0, heal = 0, mana = 0, shaved = 0, acts = 0, unclean = 0, bigHeal = 0 }
	local ward, wardUntil = 0, 0
	local foes: { any } = {}
	local corners = { { 0, 0 }, { 12, 0 }, { 12, 12 }, { 0, 12 } }
	local function spot(t: number): Vector3
		local k = (t - t0) // 4
		local u = math.min(1, ((t - t0) % 4) / 0.45)
		local c0, c1 = corners[k % 4 + 1], corners[(k + 1) % 4 + 1]
		return base + Vector3.new(c0[1] + (c1[1] - c0[1]) * u, 0, c0[2] + (c1[2] - c0[2]) * u)
	end
	local function place()
		root.CFrame = CFrame.new(spot(now))
		root.AssemblyLinearVelocity = (now - t0) % 4 < 1.9 and Vector3.new(16, 0, 0) or Vector3.zero
		local behind = spot(math.max(t0, now - 1.2)) -- foes are a little late
		local turn = CFrame.Angles(0, ((now - t0) // 4) * 1.9, 0)
		for _, f in foes do f.root.CFrame = CFrame.new(behind + turn * Vector3.new(f.at[1], 0, f.at[2])) end
	end

	swap(WA, "Clock", function() return now end)
	swap(WA, "After", function(delay: number, fn: () -> ()) table.insert(later, { at = now + delay, fn = fn }) end)
	swap(CS, "PlayNear", function() out.acts += 1 end)
	swap(CS, "Slow", function(e: Model, frac: number) e:SetAttribute("Slowed", frac) end)
	swap(CS, "Stun", function() out.acts += 1 end)
	swap(CS, "Sustain", function(_, _, heal: number)
		out.heal += heal / hum.MaxHealth
		out.bigHeal = math.max(out.bigHeal, heal / hum.MaxHealth)
	end)
	swap(CS, "ApplyDamageToEnemy", function(_, e: Model, amount: number, opts: any)
		local h = e:FindFirstChildOfClass("Humanoid")
		if not h or h.Health <= 0 then return end
		if not opts.sig or not opts.aura or not opts.dot or opts.weaponId then out.unclean += 1 end
		out.extra += amount
	end)
	swap(PathS, "Ward", function(_, _, frac: number, dur: number)
		ward, wardUntil = math.max(frac, now < wardUntil and ward or 0), now + dur
	end)
	swap(AS, "Shave", function(_, _, secs: number) out.shaved += secs end)
	swap(RM, "PushHUD", function() end)
	swap(PS, "FirePlayerProjectile", function(_, o: any)
		-- every foe along the line, nearest first, until it has gone through enough
		if not o.proc or o.weaponId then out.unclean += 1 end
		local dir = Vector3.new(o.direction.X, 0, o.direction.Z).Unit
		local line = {}
		for _, f in foes do
			local rel = (f.root.Position - o.origin) * Vector3.new(1, 0, 1)
			local along = rel:Dot(dir)
			if f.model ~= o.skip and f.hum.Health > 0 and along > 0 and along <= o.range and (rel - dir * along).Magnitude <= 3 then table.insert(line, along) end
		end
		out.extra += o.damage * math.min(#line, o.pierce + 1)
	end)

	rs.WeaponId = id
	rs.WindReadyAt = nil
	local gold, mana, health = rs.Gold, rs.Mana, hum.Health
	hum.Health = hum.MaxHealth * 0.9
	WA:Step(p) -- the aura starts its timers here
	local nextHit, nextTick, nextRoll, nextHurt, hits = now + 0.3, now, now + 4, now + 1.5, 0
	while now < t0 + LENGTH_OF_FIGHT do
		local want = (now - t0) % 18 < 12 and 3 or 1
		for i = #foes, 1, -1 do
			if foes[i].hum.Health <= 0 or i > want then
				foes[i].model:Destroy()
				table.remove(foes, i)
			end
		end
		while #foes < want do
			local free = nil
			for _, spotOf in at do
				local used = false
				for _, f in foes do used = used or f.at == spotOf end
				if not used then free = spotOf break end
			end
			local m = standIn(plain * 3 * (want == 1 and 3 or 1))
			table.insert(foes, { model = m, root = m.PrimaryPart, hum = m:FindFirstChildOfClass("Humanoid"), at = free })
		end
		place()
		for i = #later, 1, -1 do
			if later[i].at <= now then table.remove(later, i).fn() end
		end
		if now >= nextTick then nextTick += 0.5 WA:Step(p) end
		if now >= nextRoll then nextRoll += 4 WA:OnRoll(p) end
		if now >= nextHurt then
			nextHurt += 3
			local hurt = 0.08
			out.taken += hurt
			if now < wardUntil then
				local soaked = math.min(ward, hurt)
				ward -= soaked
				hurt -= soaked
				out.saved += soaked
			end
			if hurt > 0.005 then
				hum.Health -= hurt * hum.MaxHealth
				-- (a hit on a shielded hero wakes no ward, so the test's shield is off for it)
				for _, c in p.Character:GetChildren() do if c:IsA("ForceField") then c:Destroy() end end
				local before = hum.Health
				Events.PlayerDamaged:Fire(p, hurt * hum.MaxHealth)
				out.saved += (hum.Health - before) / hum.MaxHealth
			end
			if hum.Health < hum.MaxHealth * 0.25 then hum.Health = hum.MaxHealth * 0.9 end
		end
		if now >= nextHit then
			nextHit += cd
			hits += 1
			local crit = hits % 10 == 0
			local amount = plain * cd * (crit and 1.5 or 1)
			local foe = foes[1]
			rs.Mana = 0
			out.base += amount
			-- (first, by itself: a shot it lets fly adds to out.extra too)
			local dealt = WA:OnHit(p, foe.model, foe.hum, amount, id, { isCrit = crit and not ranged })
			out.extra += dealt - amount
			out.mana += rs.Mana
			foe.hum.Health -= plain * cd
			if foe.hum.Health <= 0.01 then
				foe.hum.Health = 0
				WA:OnKill(p, foe.model, nil)
			end
		end
		now += 0.05
	end
	for _, f in foes do f.model:Destroy() end
	rs.Gold, rs.Mana, hum.Health = gold, mana, health
	putBack()
	-- a tenth of a point of mana a second, or half a second off every skill in
	-- one, is taken to be worth as much as 5% more damage
	out.share = out.extra / out.base + (out.saved + out.heal) / out.taken
		+ out.mana / LENGTH_OF_FIGHT / 10 * 0.5 + out.shaved / LENGTH_OF_FIGHT * 0.5
	return out
end

local function fights()
	local rs = begin("Warrior")
	if not rs then check("a run starts", false) return end
	local wrong, tellings, worth = {}, {}, {}
	for _, id in ids do
		local w, a = Weapons[id], Weapons.auraOf(id)
		local root = heroRoot()
		local home, held = root.CFrame, rs.WeaponId
		shield(false)
		root.Anchored = true
		local ok, out = pcall(fight, id, rs, home.Position + Vector3.new(0, 1500, 0))
		putBack()
		rs.WeaponId = held
		root.AssemblyLinearVelocity = Vector3.zero
		root.CFrame = home
		root.Anchored = false
		shield(true)
		if not ok then
			table.insert(wrong, id .. ": " .. tostring(out))
		else
			local k = out.share / BUDGET[w.Rarity]
			table.insert(tellings, ("      %-20s %-9s %-9s %4.1f%%  x%.2f"):format(id, w.Rarity, a.kind, out.share * 100, k))
			if out.unclean > 0 then table.insert(wrong, id .. " deals damage that isn't marked as an aura's") end
			if out.bigHeal > 0.0211 then table.insert(wrong, id .. " heals too much a kill") end
			if k < 0.55 or k > 1.6 then table.insert(wrong, ("%s is worth %.1f%%, not %.0f%%"):format(id, out.share * 100, BUDGET[w.Rarity] * 100)) end
			worth[a.kind] = math.max(worth[a.kind] or 0, out.share)
		end
		clearFoes()
		task.wait()
	end
	none("every aura is worth about what its rarity should be", wrong)
	local idle = {}
	for k, v in worth do if v <= 0.01 then table.insert(idle, k) end end
	none("every kind of aura does something", idle)
	log(table.concat(tellings, "\n"))
end

-- ===== real foes =====
-- a way the hero can see 14 studs along
local function openWay(): Vector3
	local from = heroRoot().Position
	for i = 0, 15 do
		local d = Vector3.new(math.cos(i * math.pi / 8), 0, math.sin(i * math.pi / 8))
		if ES:HasLineOfSight(from + Vector3.new(0, 1, 0), from + d * 14) and ES:HasLineOfSight(from + Vector3.new(0, -1, 0), from + d * 14) then return d end
	end
	return Vector3.xAxis
end
local function foeAt(at: Vector3, health: number): (Model?, Humanoid?)
	local e = ES:Spawn("Skeleton", at, 5, RM:RunId(p), { noElite = true })
	if not e then return nil, nil end
	-- worth nothing, so no level comes up in the middle of the test
	e:SetAttribute("XPValue", 0)
	e:SetAttribute("GoldValue", 0)
	e:PivotTo(CFrame.new(at))
	;(e.PrimaryPart :: BasePart).Anchored = true
	local hum = e:FindFirstChildOfClass("Humanoid") :: Humanoid
	hum.MaxHealth = health
	hum.Health = health
	return e, hum
end
local function untilTrue(secs: number, fn: () -> any): boolean
	local t = os.clock()
	while os.clock() - t < secs do
		if fn() then return true end
		task.wait()
	end
	return fn() and true or false
end
local function attack(dir: Vector3)
	CS:ClearPlayer(p) -- no waiting for the last swing
	CS:HandlePlayerAttack(p, dir)
end

local function live()
	local rs = begin("Warrior")
	if not rs then check("a run starts", false) return end
	shield(true)
	ES:SetOwnerFrozen(RM:RunId(p), true)
	local dir = openWay()
	local wrong = {}
	for _, id in ids do
		clearFoes()
		RM:EquipWeapon(p, id)
		local from = heroRoot().Position
		local side = Vector3.new(-dir.Z, 0, dir.X)
		local one, hum1 = foeAt(from + dir * 5, 1e6)
		local two, hum2 = foeAt(from + dir * 5 + side * 7, 1e6)
		if not one or not hum1 or not two or not hum2 then table.insert(wrong, "no foe to hit") break end
		if rs.WeaponId ~= id or p.Character:GetAttribute("WeaponId") ~= id then table.insert(wrong, id .. " isn't in hand") end
		attack(dir)
		if not untilTrue(1.2, function() return hum1.Health < 1e6 end) then table.insert(wrong, id .. " doesn't hit") continue end
		CS:Dodge(p, dir)
		Events.PlayerDamaged:Fire(p, 5)
		hum1.Health = 1
		attack(dir)
		if not untilTrue(1.2, function() return hum1.Health <= 0 end) then table.insert(wrong, id .. " doesn't kill") end
		task.wait(0.1)
	end
	none("each hits and kills with real attacks", wrong)
	clearFoes()
end

-- for each of these: two foes that can take it, attacks until the aura has struck
local SHOTS = { "ReedCutter", "ChalkWand", "Hailcaller", "Pepperbox", "Nightjar", "Longsight", "AddersTooth", "Thistlecrown", "MillstoneMaul", "SaltmarshTrident", "CandlewickSaber", "Gleaner" }
local function shots()
	local rs = begin("Warrior")
	if not rs then check("a run starts", false) return end
	shield(true)
	ES:SetOwnerFrozen(RM:RunId(p), true)
	local dir = openWay()
	local real = CS.ApplyDamageToEnemy
	for _, id in SHOTS do
		clearFoes()
		RM:EquipWeapon(p, id)
		local a = Weapons.auraOf(id)
		local struck, unclean, first = 0, 0, true
		CS.ApplyDamageToEnemy = function(self, e, amount, opts)
			if opts and opts.aura then
				struck += 1
				if not opts.sig or opts.weaponId then unclean += 1 end
			end
			return real(self, e, amount, opts)
		end
		local from = heroRoot().Position
		local side = Vector3.new(-dir.Z, 0, dir.X)
		local foes = {}
		local function fill()
			for i, at in { from + dir * 4, from + dir * 5 + side * 4 } do
				local h = foes[i]
				if not h or h.Health <= 0 or not h.Parent then
					local _, hum = foeAt(at, 1e6)
					foes[i] = hum
				end
			end
		end
		local ok, err = pcall(function()
			return untilTrue(a.every and a.every + 3 or 5, function()
				fill()
				attack(dir)
				if a.kind == "thorns" then Events.PlayerDamaged:Fire(p, 5) end
				if a.kind == "trail" and first then CS:Dodge(p, dir) end
				-- those that need a death get one
				if a.kind == "corpse" or a.kind == "patch" or a.kind == "bell" then foes[1].Health = 1 end
				first = false
				task.wait(0.15)
				return struck > 0
			end)
		end)
		CS.ApplyDamageToEnemy = real
		check(("%s (%s) strikes for real"):format(a.Name, a.kind), ok and struck > 0 and unclean == 0, ok and struck or err)
	end
	clearFoes()
	task.wait(0.3)

	-- a nest or a thief is hurt but never dragged, and nobody counts it as a foe
	RM:EquipWeapon(p, "Bargehook")
	local from = heroRoot().Position
	local e, hum = foeAt(from + dir * 5, 1e6)
	local prop = foeAt(from + dir * 8, 1e6)
	if e and hum and prop then
		prop:SetAttribute("Prop", true)
		local knock: number? = nil
		CS.ApplyDamageToEnemy = function(self, foe, amount, opts)
			if foe == prop and opts and opts.aura then knock = opts.knockback end
			return real(self, foe, amount, opts)
		end
		-- the weapon starts with its aura still to come round, and only crits pull
		local pulled = untilTrue(8, function()
			WA:OnHit(p, e, hum, 10, "Bargehook", { isCrit = true })
			task.wait(0.1)
			return knock ~= nil
		end)
		CS.ApplyDamageToEnemy = real
		check("a nest isn't dragged about", pulled and knock == 0, knock)
	end

	-- foes and runs that are gone by the time an aura gets round to them
	local broke = {}
	for _, id in ids do
		RM:EquipWeapon(p, id)
		local ghost, h = foeAt(from + dir * 5, 100)
		if ghost and h then
			local ok, err = pcall(function()
				WA:OnHit(p, ghost, h, 10, id, { isCrit = true })
				WA:OnKill(p, ghost, nil)
				WA:OnRoll(p)
				ghost:Destroy()
				WA:Step(p)
				WA:OnHit(p, ghost, h, 10, id, { isCrit = true })
				WA:OnKill(p, ghost, nil)
				WA:Step(p)
			end)
			if not ok then table.insert(broke, id .. ": " .. tostring(err)) end
		end
	end
	RM:EndRun(p, "Quit")
	WA:OnRoll(p)
	WA:Step(p)
	task.wait(1.5) -- whatever was still to come has come by now
	none("no aura minds a foe or a run that is gone", broke)
end

local only = workspace:GetAttribute("ArsenalOnly")
local began = os.clock()
for _, t in { { "data", data }, { "models", models }, { "fights", fights }, { "live", live }, { "shots", shots } } do
	local name, fn = t[1] :: string, t[2] :: any
	if only and not string.find("," .. only .. ",", "," .. name .. ",", 1, true) then continue end
	log("== " .. name)
	local ok, err = pcall(fn)
	putBack()
	if not ok then bad += 1 log("TEST ERROR " .. name .. ": " .. tostring(err)) end
	if RM:GetRunState(p) then
		ES:SetOwnerFrozen(RM:RunId(p), false)
		RM:EndRun(p, "Quit")
		task.wait(1)
	end
	prof.SavedRun = nil
end
log(("%.0f seconds"):format(os.clock() - began))
log(bad == 0 and "ALL RIGHT" or bad .. " BAD")
workspace:SetAttribute("ArsenalDone", true)
