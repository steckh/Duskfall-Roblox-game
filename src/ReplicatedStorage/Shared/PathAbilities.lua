--!strict
-- PathAbilities
-- The two abilities of each path (see Shared/Paths): a skill on R and a
-- mastery on T. Abilities.lua merges them into its table.
--
-- They're built from a small set of server helpers on `ctx` (AbilityService)
-- and drawn by one effect, "Path", whose `kind` picks the shape (Client/
-- PathEffects) in the path's colour. `pose` is the hero's body move.
--
-- Damage is in multiples of the hero's power (kit.power): the starting
-- abilities do about 2 to 3 of it to a group every 6 to 9 seconds. A skill
-- does a little more on a longer cooldown, a mastery much more, or it does
-- something no other ability does.

local Paths = require(script.Parent.Paths)

return function(kit: any): { [string]: any }
	local power, landing, inCone, face = kit.power, kit.landingSpot, kit.inCone, kit.face
	local out: { [string]: any } = {}

	local function add(id: string, name: string, glyph: string, cooldown: number, mana: number, text: string, run: (any) -> ())
		local path = Paths.ByAbility[id]
		out[id] = { Id = id, Name = name, Glyph = glyph, Cooldown = cooldown, ManaCost = mana, Description = text,
			Path = path and path.Id or nil, Color = path and path.Color or nil, Execute = run }
	end

	-- one foe, with everything `hit` can do to it
	local function strike(ctx: any, e: Model, at: Vector3, amount: number, o: any)
		if amount > 0 then ctx.damage(e, amount, at, { knockback = o.kb or 10, crit = o.crit }) end
		if o.stun then ctx.stun(e, o.stun) end
		if o.slow then ctx.slow(e, o.slow[1], o.slow[2]) end
		if o.bleed then ctx.dot(e, amount * o.bleed, 3, "bleed") end
		if o.burn then ctx.dot(e, amount * o.burn, 3, "burn") end
		if o.poison then ctx.dot(e, amount * o.poison, 4, "poison") end
		if o.mark then ctx.mark(e, o.mark[1], o.mark[2]) end
	end

	-- hit everything round a point; opts: kb, stun, slow {frac, dur}, bleed, burn (shares of the hit), mark {bonus, dur}, crit
	local function hit(ctx: any, at: Vector3, radius: number, amount: number, opts: any?): number
		local o = opts or {}
		local n = 0
		for _, e in ctx.enemiesNear(at, radius) do
			n += 1
			strike(ctx, e, at, amount, o)
		end
		return n
	end

	-- hit everything along a line once
	local function hitLine(ctx: any, from: Vector3, dir: Vector3, len: number, width: number, amount: number, opts: any?): { Model }
		local o = opts or {}
		local seen: { Model } = {}
		for _, e in ctx.enemiesNear(from + dir * len / 2, len / 2 + width + 4) do
			local r = e.PrimaryPart
			if r then
				local to = Vector3.new(r.Position.X - from.X, 0, r.Position.Z - from.Z)
				local along = to:Dot(dir)
				if along > -3 and along < len + 3 and (to - dir * along).Magnitude <= width then
					table.insert(seen, e)
					ctx.damage(e, amount, from, { knockback = o.kb or 10, crit = o.crit })
					if o.stun then ctx.stun(e, o.stun) end
					if o.slow then ctx.slow(e, o.slow[1], o.slow[2]) end
					if o.bleed then ctx.dot(e, amount * o.bleed, 3, "bleed") end
				end
			end
		end
		return seen
	end

	local function turned(dir: Vector3, deg: number): Vector3
		return (CFrame.Angles(0, math.rad(deg), 0) * CFrame.new(dir)).Position
	end

	-- ===== Warrior: Paladin =====
	add("HolyLight", "Holy Light", "heartplus", 12, 35,
		"Light falls on you: heal yourself and nearby friends for 18% health, and sear the foes around you.", function(ctx)
		ctx.pose("Storm")
		ctx.fx("pillar", ctx.root.Position, { radius = 14 })
		ctx.after(0.25, function()
			for _, h in ctx.allies(24) do ctx.healHero(h, 0.18) end
			hit(ctx, ctx.root.Position, 14, power(ctx) * 1.6, { burn = 0.4 })
		end)
	end)
	add("Consecration", "Consecration", "star", 26, 55,
		"Bless the ground for 7s: foes on it burn, friends on it heal 2.5% health a second and take 15% less damage.", function(ctx)
		local at = ctx.root.Position
		ctx.pose("FrostNova")
		ctx.fx("zone", at, { radius = 16, time = 7, flavour = "holy" })
		ctx.every(7, 0.5, function()
			hit(ctx, at, 16, power(ctx) * 0.5, { kb = 0 })
			for _, h in ctx.allies(16, at) do
				ctx.healHero(h, 0.0125)
				ctx.buffHero(h, "Consecration", { DamageReductionPct = { add = 0.15 } }, 0.9)
			end
		end)
	end)
	-- ===== Warrior: Knight =====
	add("ShieldCharge", "Shield Charge", "shield", 9, 30,
		"Charge behind your shield: foes in the way are stunned, and you gain a ward worth 20% health for 5s.", function(ctx)
		local dir, from = ctx.aim(), ctx.root.Position
		local to = ctx.reach(from, dir, 24)
		ctx.pose("Dash")
		ctx.fx("line", from, { to = to, width = 7, flavour = "dust" })
		ctx.moveTo(to, dir)
		hitLine(ctx, from, dir, (to - from).Magnitude, 7, power(ctx) * 1.8, { stun = 1.4, kb = 30 })
		ctx.wardHero(ctx.me, 0.2, 5)
	end)
	add("Bulwark", "Bulwark Banner", "tower", 28, 50,
		"Plant your banner for 8s: friends near it take 30% less damage, and foes near it are slowed by half.", function(ctx)
		local at = ctx.root.Position
		ctx.pose("FrostNova")
		ctx.fx("banner", at, { radius = 18, time = 8 })
		hit(ctx, at, 18, power(ctx) * 2, { kb = 35 })
		for _, h in ctx.allies(18, at) do ctx.wardHero(h, 0.15, 8) end
		ctx.every(8, 0.5, function()
			hit(ctx, at, 18, 0, { slow = { 0.5, 0.9 } })
			for _, h in ctx.allies(18, at) do ctx.buffHero(h, "Bulwark", { DamageReductionPct = { add = 0.3 } }, 0.9) end
		end)
	end)
	-- ===== Warrior: Warlord =====
	add("WarCry", "War Cry", "crown", 16, 30,
		"Roar: you and nearby friends deal 25% more damage and attack 15% faster for 7s. Close foes are staggered.", function(ctx)
		ctx.pose("Storm")
		ctx.fx("nova", ctx.root.Position, { radius = 18 })
		hit(ctx, ctx.root.Position, 12, power(ctx) * 0.8, { stun = 0.8, kb = 20 })
		for _, h in ctx.allies(30) do
			ctx.buffHero(h, "WarCry", { DamageMult = { mult = 1.25 }, AttackSpeedMult = { mult = 1.15 } }, 7)
			ctx.fx("aura", h.root.Position, { time = 7, userId = h.player.UserId })
		end
	end)
	add("SwordRain", "Rain of Swords", "sword", 24, 55,
		"Point where you want them: eight great swords fall there one after another and split the ground.", function(ctx)
		local dir = ctx.aim()
		face(ctx, dir)
		ctx.pose("Meteor")
		local aim = landing(ctx, dir, 8, 30, 18)
		for i = 1, 8 do
			local a, r = math.random() * math.pi * 2, i == 1 and 0 or 2 + math.random() * 9
			local spot = aim + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
			ctx.after(0.2 + i * 0.16, function()
				ctx.fx("fall", spot, { shape = "sword", time = 0.22, radius = 7 })
				ctx.after(0.22, function() hit(ctx, spot, 7, power(ctx) * 1.5, { kb = 12, stun = i == 8 and 1 or nil }) end)
			end)
		end
	end)

	-- ===== Mage: Arcanist =====
	add("ArcaneBarrage", "Arcane Barrage", "rune", 9, 40,
		"Loose nine bolts of raw magic in a quick weaving stream. Each passes through one foe.", function(ctx)
		ctx.pose("Fan")
		for i = 1, 9 do
			ctx.after(0.06 * i, function()
				local dir = turned(ctx.aim(), math.sin(i * 1.4) * 9)
				ctx.shoot(dir, power(ctx) * 0.75, { pierce = 1, speed = 120, range = 70, color = ctx.color, style = "orb", size = 1.1 })
			end)
		end
	end)
	add("Singularity", "Singularity", "orb", 24, 65,
		"Open a hole in the air that drags foes in for 3s, then collapses in one enormous blast.", function(ctx)
		local dir = ctx.aim()
		face(ctx, dir)
		ctx.pose("Meteor")
		local at = landing(ctx, dir, 8, 28, 18)
		ctx.fx("vortex", at, { radius = 20, time = 3 })
		ctx.every(3, 0.3, function()
			for _, e in ctx.enemiesNear(at, 20) do ctx.damage(e, power(ctx) * 0.2, at, { knockback = -32 }) end
		end)
		ctx.after(3.1, function()
			ctx.fx("blast", at, { radius = 16 })
			hit(ctx, at, 16, power(ctx) * 5, { kb = 45 })
		end)
	end)
	-- ===== Mage: Necromancer =====
	add("RaiseDead", "Raise Dead", "skull", 18, 45,
		"Three skeletons claw out of the ground and fight for you for 14s.", function(ctx)
		ctx.pose("FrostNova")
		for i = 1, 3 do
			local at = ctx.root.Position + turned(ctx.root.CFrame.LookVector, (i - 2) * 60) * 6
			ctx.fx("spikes", at, { radius = 3 })
			ctx.summon("Skeleton", at, { life = 14, damage = power(ctx) * 0.6 })
		end
	end)
	add("BoneColossus", "Bone Colossus", "crown", 34, 70,
		"A wave of bone tears forward, and a colossus rises at the end of it to fight for you for 16s.", function(ctx)
		local dir, from = ctx.aim(), ctx.root.Position
		face(ctx, dir)
		ctx.pose("FrostNova")
		local to = ctx.reach(from, dir, 26)
		ctx.fx("line", from, { to = to, width = 7, flavour = "bone" })
		ctx.after(0.2, function() hitLine(ctx, from, dir, (to - from).Magnitude, 8, power(ctx) * 2.5, { stun = 1 }) end)
		ctx.after(0.5, function()
			ctx.fx("blast", to, { radius = 10 })
			ctx.summon("Colossus", to, { life = 16, damage = power(ctx) * 2.2 })
		end)
	end)
	-- ===== Mage: Warlock =====
	add("Hex", "Hex of Ruin", "eye", 10, 35,
		"Curse the foes where you aim: they wither, and take 25% more damage from everyone for 6s.", function(ctx)
		local dir = ctx.aim()
		face(ctx, dir)
		ctx.pose("Meteor")
		local at = landing(ctx, dir, 6, 32, 18)
		ctx.fx("zone", at, { radius = 13, time = 1.2, flavour = "hex" })
		ctx.after(0.25, function() hit(ctx, at, 13, power(ctx) * 1.3, { mark = { 0.25, 6 }, burn = 1.6, kb = 0 }) end)
	end)
	add("Hellgate", "Hellgate", "burst", 30, 70,
		"Tear open a burning gate for 6s. It scorches foes around it, and two imps climb out to fight for you.", function(ctx)
		local dir = ctx.aim()
		face(ctx, dir)
		ctx.pose("Storm")
		local at = landing(ctx, dir, 8, 26, 16)
		ctx.fx("zone", at, { radius = 14, time = 6, flavour = "fire" })
		ctx.fx("pillar", at, { radius = 6 })
		for i = 1, 2 do
			ctx.summon("Imp", at + Vector3.new(i == 1 and 3 or -3, 0, 0), { life = 14, damage = power(ctx) * 0.6 })
		end
		ctx.every(6, 0.5, function() hit(ctx, at, 14, power(ctx) * 0.55, { burn = 0.5, kb = 0 }) end)
	end)
	-- ===== Mage: Lifeweaver =====
	add("MendingWave", "Mending Wave", "heart", 12, 40,
		"A wave of life: you and nearby friends heal 20% health and gain a ward worth 10% for 6s.", function(ctx)
		ctx.pose("Storm")
		ctx.fx("nova", ctx.root.Position, { radius = 24 })
		for _, h in ctx.allies(28) do
			ctx.healHero(h, 0.2)
			ctx.wardHero(h, 0.1, 6)
			ctx.fx("aura", h.root.Position, { time = 1.5, userId = h.player.UserId })
		end
		hit(ctx, ctx.root.Position, 14, power(ctx) * 1.2, { kb = 25 })
	end)
	add("Sanctuary", "Sanctuary", "ward", 32, 65,
		"Raise a dome of light for 7s. Friends inside heal 3% health a second; foes inside are slowed and burned by it.", function(ctx)
		local at = ctx.root.Position
		ctx.pose("Storm")
		ctx.fx("dome", at, { radius = 17, time = 7 })
		ctx.every(7, 0.5, function()
			for _, h in ctx.allies(17, at) do ctx.healHero(h, 0.015) end
			hit(ctx, at, 17, power(ctx) * 0.4, { slow = { 0.45, 0.9 }, kb = 0 })
		end)
	end)

	-- ===== Ranger: Beastmaster =====
	add("CallWolf", "Call of the Wild", "claw", 20, 40,
		"A great wolf answers your whistle and hunts beside you for 18s.", function(ctx)
		ctx.pose("Storm")
		local at = ctx.root.Position + ctx.root.CFrame.RightVector * 6
		ctx.fx("nova", at, { radius = 6 })
		ctx.summon("Wolf", at, { life = 18, damage = power(ctx) * 1 })
	end)
	add("WildHunt", "The Wild Hunt", "fang", 32, 60,
		"Four spirit wolves burst out ahead of you, bowling foes over, then hunt with you for 9s. The pack makes you 15% faster.", function(ctx)
		local dir, from = ctx.aim(), ctx.root.Position
		face(ctx, dir)
		ctx.pose("Storm")
		local to = ctx.reach(from, dir, 26)
		ctx.fx("line", from, { to = to, width = 9, flavour = "dust" })
		hitLine(ctx, from, dir, (to - from).Magnitude, 9, power(ctx) * 2, { stun = 1, kb = 30 })
		for i = 1, 4 do
			local at = from + dir * 8 + turned(dir, 90) * ((i - 2.5) * 4)
			ctx.summon("Wolf", at, { life = 9, damage = power(ctx) * 0.7, scale = 0.8 })
		end
		ctx.buffHero(ctx.me, "WildHunt", { MoveSpeedMult = { mult = 1.15 } }, 9)
	end)
	-- ===== Ranger: Sharpshooter =====
	add("HeartPiercer", "Heartpiercer", "arrow", 9, 35,
		"Draw deep and loose one heavy arrow through everything in its path. Always a critical hit.", function(ctx)
		local dir, from = ctx.aim(), ctx.root.Position
		face(ctx, dir)
		ctx.pose("Meteor")
		ctx.after(0.3, function()
			from = ctx.root.Position
			local to = ctx.reach(from, dir, 75)
			ctx.fx("beam", from + Vector3.new(0, 1.5, 0), { to = to + Vector3.new(0, 1.5, 0), width = 1.2 })
			hitLine(ctx, from, dir, (to - from).Magnitude, 4.5, power(ctx) * 3.2, { crit = true, kb = 30 })
		end)
	end)
	add("ArrowStorm", "Arrow Storm", "arrows", 24, 55,
		"Fill the sky: arrows hammer the ground where you aim for 4s, slowing everything under them.", function(ctx)
		local dir = ctx.aim()
		face(ctx, dir)
		ctx.pose("Storm")
		local at = landing(ctx, dir, 10, 36, 22)
		ctx.fx("rain", at, { radius = 15, time = 4, shape = "arrow" })
		ctx.every(4, 0.33, function() hit(ctx, at, 15, power(ctx) * 0.6, { slow = { 0.35, 1 }, kb = 0 }) end)
	end)
	-- ===== Ranger: Trapper =====
	-- a trap waits armed, then goes off under the first foe near it
	local function trap(ctx: any, at: Vector3, reach: number, life: number, boom: () -> ())
		ctx.fx("trap", at, { radius = reach, time = life })
		local done = false
		ctx.every(life, 0.15, function()
			if not done and #ctx.enemiesNear(at, reach) > 0 then
				done = true
				boom()
				return true
			end
			return nil
		end)
	end
	add("SnareTrap", "Snare Trap", "spikes", 8, 25,
		"Throw a snare where you aim. The first foe to step on it springs it: everything near is held for 2s and bleeds.", function(ctx)
		local dir = ctx.aim()
		face(ctx, dir)
		ctx.pose("Meteor")
		local at = landing(ctx, dir, 6, 26, 14)
		ctx.after(0.25, function()
			trap(ctx, at, 6, 14, function()
				ctx.fx("spikes", at, { radius = 10 })
				hit(ctx, at, 10, power(ctx) * 2, { stun = 2, bleed = 0.8, slow = { 0.5, 4 }, kb = 0 })
			end)
		end)
	end)
	add("Minefield", "Minefield", "bomb", 26, 55,
		"Scatter six mines around you for 15s. Each blows up when a foe comes close.", function(ctx)
		ctx.pose("Whirlwind")
		local c = ctx.root.Position
		for i = 1, 6 do
			local at = c + turned(Vector3.zAxis, i * 60) * (9 + (i % 2) * 4)
			trap(ctx, at, 5.5, 15, function()
				ctx.fx("blast", at, { radius = 9 })
				hit(ctx, at, 9, power(ctx) * 2.6, { kb = 35, burn = 0.3 })
			end)
		end
	end)

	-- ===== Assassin: Shadowdancer =====
	add("SmokeVeil", "Smoke Veil", "ghost", 14, 30,
		"Vanish into smoke: nothing can touch you for 1.5s, and you deal 30% more damage and run faster for 4s.", function(ctx)
		ctx.pose("Shadowstep")
		ctx.fx("smoke", ctx.root.Position, { radius = 10 })
		ctx.evade(1.5)
		ctx.buffHero(ctx.me, "SmokeVeil", { DamageMult = { mult = 1.3 }, MoveSpeedMult = { mult = 1.2 } }, 4)
		hit(ctx, ctx.root.Position, 11, power(ctx) * 0.8, { stun = 1.2, kb = 0 })
	end)
	add("ShadowClones", "Shadow Clones", "twin", 28, 55,
		"Three shades split from you and strike whatever you fight for 12s.", function(ctx)
		ctx.pose("Shadowstep")
		for i = 1, 3 do
			local at = ctx.root.Position + turned(ctx.root.CFrame.LookVector, i * 120) * 5
			ctx.fx("smoke", at, { radius = 4 })
			ctx.summon("Shade", at, { life = 12, damage = power(ctx) * 0.95 })
		end
	end)
	-- ===== Assassin: Venomblade =====
	add("PoisonFlask", "Poison Flask", "flask", 10, 30,
		"Shatter a flask where you aim. The cloud poisons and slows everything in it for 5s.", function(ctx)
		local dir = ctx.aim()
		face(ctx, dir)
		ctx.pose("Meteor")
		local at = landing(ctx, dir, 6, 28, 16)
		ctx.after(0.25, function()
			ctx.fx("zone", at, { radius = 12, time = 5, flavour = "poison" })
			ctx.every(5, 0.5, function() hit(ctx, at, 12, power(ctx) * 0.4, { poison = 0.6, slow = { 0.3, 0.9 }, kb = 0 }) end)
		end)
	end)
	add("ToxicBloom", "Toxic Bloom", "drop", 24, 50,
		"Venom bursts from every foe near you: a heavy poison that spreads again from each of them.", function(ctx)
		ctx.pose("Whirlwind")
		local at = ctx.root.Position
		ctx.fx("nova", at, { radius = 20 })
		local p = power(ctx)
		for i, e in ctx.enemiesNear(at, 20) do
			ctx.damage(e, p * 1.6, at, { knockback = 0 })
			ctx.dot(e, p * 3, 5, "poison")
			if i <= 6 and e.PrimaryPart then
				local spot = e.PrimaryPart.Position
				ctx.after(0.5, function()
					ctx.fx("blast", spot, { radius = 7 })
					hit(ctx, spot, 7, p * 0.8, { kb = 0 })
				end)
			end
		end
	end)
	-- ===== Assassin: Nightblade =====
	add("DeathMark", "Death Mark", "target", 9, 25,
		"Throw three knives where you aim. Whatever they strike bleeds and takes 35% more damage for 6s.", function(ctx)
		local dir, from = ctx.aim(), ctx.root.Position
		face(ctx, dir)
		ctx.pose("Fan")
		local to = ctx.reach(from, dir, 38)
		ctx.fx("beam", from + Vector3.new(0, 1, 0), { to = to + Vector3.new(0, 1, 0), width = 0.6 })
		for _, e in hitLine(ctx, from, dir, (to - from).Magnitude, 5, power(ctx) * 1.4, { bleed = 0.8 }) do ctx.mark(e, 0.35, 6) end
	end)
	add("Execution", "Execution", "dagger", 20, 50,
		"Step through the dark to the weakest foe near you and strike. The lower its health, the harder it lands. A kill gives the skill back.", function(ctx)
		local here = ctx.root.Position
		local best, low = nil, math.huge
		for _, e in ctx.enemiesNear(here, 34) do
			local h = e:FindFirstChildOfClass("Humanoid")
			if h and h.Health / h.MaxHealth < low and ctx.canSee(e) then best, low = e, h.Health / h.MaxHealth end
		end
		if not best or not best.PrimaryPart then
			ctx.refund("No one in reach.")
			return
		end
		local ep = best.PrimaryPart.Position
		local away = Vector3.new(ep.X - here.X, 0, ep.Z - here.Z)
		away = away.Magnitude > 0.1 and away.Unit or Vector3.zAxis
		local spot = ctx.reach(Vector3.new(ep.X, here.Y, ep.Z), away, 3.5)
		ctx.pose("Shadowstep")
		ctx.fx("smoke", here, { radius = 4 })
		ctx.moveTo(spot, -away)
		ctx.evade(0.4)
		ctx.after(0.15, function()
			local h = best:FindFirstChildOfClass("Humanoid")
			if not h or h.Health <= 0 then return end
			local missing = 1 - h.Health / h.MaxHealth
			ctx.fx("slash", ep, {})
			ctx.damage(best, power(ctx) * (4 + 6 * missing), spot, { crit = true })
			if h.Health <= 0 then ctx.ready() end
		end)
	end)

	-- ===== Frostweaver: Cryomancer =====
	add("IceLance", "Ice Lance", "arrow", 8, 30,
		"A spear of ice flies through everything in a line, freezing each foe for 1s.", function(ctx)
		local dir = ctx.aim()
		face(ctx, dir)
		ctx.pose("Meteor")
		ctx.after(0.2, function()
			local from = ctx.root.Position
			local to = ctx.reach(from, dir, 55)
			ctx.fx("line", from, { to = to, width = 5, flavour = "ice" })
			hitLine(ctx, from, dir, (to - from).Magnitude, 5, power(ctx) * 2.6, { stun = 1, slow = { 0.4, 3 } })
		end)
	end)
	add("Blizzard", "Blizzard", "star", 26, 60,
		"Winter falls where you aim for 6s: shards strike without pause and foes can barely walk.", function(ctx)
		local dir = ctx.aim()
		face(ctx, dir)
		ctx.pose("Storm")
		local at = landing(ctx, dir, 8, 32, 18)
		ctx.fx("rain", at, { radius = 17, time = 6, shape = "ice" })
		ctx.every(6, 0.4, function() hit(ctx, at, 17, power(ctx) * 0.55, { slow = { 0.6, 1.2 }, kb = 0 }) end)
	end)
	-- ===== Frostweaver: Glacier Warden =====
	add("IceArmor", "Ice Armor", "plate", 15, 35,
		"Grow a shell of ice worth 25% health for 8s. Foes that come close are chilled and cut by it.", function(ctx)
		ctx.pose("FrostNova")
		ctx.wardHero(ctx.me, 0.25, 8)
		ctx.fx("aura", ctx.root.Position, { time = 8, userId = ctx.player.UserId, flavour = "ice" })
		ctx.every(8, 0.8, function()
			hit(ctx, ctx.root.Position, 9, power(ctx) * 0.45, { slow = { 0.4, 1.2 }, kb = 0 })
		end)
	end)
	add("Avalanche", "Avalanche", "burst", 24, 60,
		"Send three walls of ice rolling out in front of you, each one wider. The last freezes everything it buries.", function(ctx)
		local dir, from = ctx.aim(), ctx.root.Position
		face(ctx, dir)
		ctx.pose("FrostNova")
		for i = 1, 3 do
			ctx.after(0.15 + i * 0.28, function()
				local at = ctx.reach(from, dir, i * 10)
				ctx.fx("spikes", at, { radius = 6 + i * 2 })
				hit(ctx, at, 7 + i * 2, power(ctx) * (1.2 + i * 0.4), { slow = { 0.5, 3 }, stun = i == 3 and 2 or nil, kb = 25 })
			end)
		end
	end)
	-- ===== Frostweaver: Wintercaller =====
	add("FrostWisps", "Frost Wisps", "orb", 18, 40,
		"Two winter spirits circle you for 15s, hurling shards of ice at your foes.", function(ctx)
		ctx.pose("Storm")
		for i = 1, 2 do
			local at = ctx.root.Position + ctx.root.CFrame.RightVector * (i == 1 and 5 or -5)
			ctx.fx("nova", at, { radius = 4 })
			ctx.summon("FrostWisp", at, { life = 15, damage = power(ctx) * 0.75 })
		end
	end)
	add("IceGolem", "Heart of Winter", "tower", 34, 70,
		"The cold takes shape: an ice golem fights for you for 18s, and freezes everything around it as it wakes.", function(ctx)
		local dir = ctx.aim()
		face(ctx, dir)
		ctx.pose("FrostNova")
		local at = ctx.reach(ctx.root.Position, dir, 9)
		ctx.fx("spikes", at, { radius = 13 })
		hit(ctx, at, 14, power(ctx) * 2, { stun = 1.8, slow = { 0.5, 4 } })
		ctx.summon("IceGolem", at, { life = 18, damage = power(ctx) * 2 })
	end)

	-- ===== Berserker: Ravager =====
	add("BloodRage", "Blood Rage", "drop", 14, 20,
		"Pay 10% of your health to deal 35% more damage and attack 25% faster for 7s.", function(ctx)
		ctx.pose("Storm")
		ctx.payHealth(0.1)
		ctx.fx("nova", ctx.root.Position, { radius = 8 })
		ctx.fx("aura", ctx.root.Position, { time = 7, userId = ctx.player.UserId })
		ctx.buffHero(ctx.me, "BloodRage", { DamageMult = { mult = 1.35 }, AttackSpeedMult = { mult = 1.25 } }, 7)
	end)
	add("Carnage", "Carnage", "axe", 22, 50,
		"Spin through the fight for 3s, cutting everything near you. Each foe cut bleeds and gives back 0.5% health.", function(ctx)
		ctx.fx("spin", ctx.root.Position, { radius = 13, time = 3, userId = ctx.player.UserId })
		ctx.every(3, 0.3, function(i: number)
			if i % 3 == 1 then ctx.pose("Whirlwind") end
			local n = hit(ctx, ctx.root.Position, 13, power(ctx) * 0.75, { bleed = 0.4, kb = 0 })
			if n > 0 then ctx.healHero(ctx.me, math.min(0.015, n * 0.005)) end
		end)
	end)
	-- ===== Berserker: Jarl =====
	add("WarHorn", "Horn of the North", "bat", 18, 35,
		"Sound the horn: you and nearby friends gain a ward worth 15% health and deal 20% more damage for 7s.", function(ctx)
		ctx.pose("Storm")
		ctx.fx("nova", ctx.root.Position, { radius = 26 })
		hit(ctx, ctx.root.Position, 14, power(ctx) * 0.8, { slow = { 0.4, 3 }, kb = 25 })
		for _, h in ctx.allies(30) do
			ctx.wardHero(h, 0.15, 7)
			ctx.buffHero(h, "WarHorn", { DamageMult = { mult = 1.2 } }, 7)
			ctx.fx("aura", h.root.Position, { time = 7, userId = h.player.UserId })
		end
	end)
	add("Ancestors", "Hall of Ancestors", "helm", 32, 65,
		"Three dead warriors of your line step out of the mist and fight beside you for 12s.", function(ctx)
		ctx.pose("FrostNova")
		for i = 1, 3 do
			local at = ctx.root.Position + turned(ctx.root.CFrame.LookVector, (i - 2) * 55) * 6
			ctx.fx("pillar", at, { radius = 3 })
			ctx.summon("Ancestor", at, { life = 12, damage = power(ctx) * 1.1 })
		end
	end)
	-- ===== Berserker: Earthshaker =====
	add("Fissure", "Fissure", "hammer", 9, 35,
		"Split the ground in a long line, throwing foes up and stunning them for 1.2s.", function(ctx)
		local dir, from = ctx.aim(), ctx.root.Position
		face(ctx, dir)
		ctx.pose("FrostNova")
		ctx.after(0.25, function()
			local to = ctx.reach(from, dir, 34)
			ctx.fx("line", from, { to = to, width = 7, flavour = "rock" })
			hitLine(ctx, from, dir, (to - from).Magnitude, 7, power(ctx) * 2.6, { stun = 1.2, kb = 20 })
		end)
	end)
	add("Worldbreaker", "Worldbreaker", "burst", 26, 60,
		"Strike the earth three times. Each quake reaches farther than the last and knocks everything back.", function(ctx)
		for i = 1, 3 do
			ctx.after((i - 1) * 0.55, function()
				ctx.pose("FrostNova")
				ctx.after(0.25, function()
					local r = 9 + i * 5
					ctx.fx("quake", ctx.root.Position, { radius = r })
					hit(ctx, ctx.root.Position, r, power(ctx) * (1.4 + i * 0.5), { stun = 0.8, kb = 40 })
				end)
			end)
		end
	end)

	-- ===== Warrior: Duelist =====
	add("Riposte", "Riposte", "shield", 8, 20,
		"Raise your guard for 1.2s. The next hit does nothing to you, and you answer with a wide critical thrust.", function(ctx)
		ctx.fx("aura", ctx.root.Position, { time = 1.2, userId = ctx.player.UserId })
		ctx.counter(1.2, function(from: Vector3?)
			local root = ctx.root
			local to = from and Vector3.new(from.X - root.Position.X, 0, from.Z - root.Position.Z) or Vector3.zero
			local dir = to.Magnitude > 0.5 and to.Unit or ctx.aim()
			face(ctx, dir)
			ctx.pose("Dash")
			ctx.fx("slash", root.Position + dir * 5, {})
			for _, e in inCone(ctx, root.Position, dir, 18, 50) do
				ctx.damage(e, power(ctx) * 3.5, root.Position, { crit = true, knockback = 25 })
				ctx.stun(e, 1)
			end
		end)
	end)
	add("PerfectLunge", "Perfect Lunge", "sword", 18, 45,
		"Three lunges, one after another, each toward where you aim. Every one is a critical hit.", function(ctx)
		for i = 1, 3 do
			ctx.after((i - 1) * 0.32, function()
				local dir, from = ctx.aim(), ctx.root.Position
				local to = ctx.reach(from, dir, 18)
				ctx.pose("Dash")
				ctx.evade(0.25)
				ctx.moveTo(to, dir)
				ctx.fx("beam", from, { to = to, width = 0.8 })
				hitLine(ctx, from, dir, (to - from).Magnitude + 5, 6, power(ctx) * 1.7, { crit = true, kb = 8 })
			end)
		end
	end)
	-- ===== Assassin: Bladedancer =====
	add("BladeDance", "Blade Dance", "wing", 14, 35,
		"Dance for 5s: you move 20% faster, dodge 20% more often, and your blades cut everything beside you.", function(ctx)
		ctx.pose("Whirlwind")
		ctx.buffHero(ctx.me, "BladeDance", { MoveSpeedMult = { mult = 1.2 }, DodgeChance = { add = 0.2 } }, 5)
		ctx.fx("spin", ctx.root.Position, { radius = 10, time = 5, userId = ctx.player.UserId })
		ctx.every(5, 0.5, function() hit(ctx, ctx.root.Position, 10, power(ctx) * 0.6, { kb = 4 }) end)
	end)
	add("PhantomBlades", "Phantom Blades", "twin", 20, 50,
		"Two waves of seven spectral blades fan out ahead of you, passing through everything.", function(ctx)
		ctx.pose("Flurry")
		for wave = 0, 1 do
			ctx.after(0.1 + wave * 0.35, function()
				local dir = ctx.aim()
				face(ctx, dir)
				ctx.fx("slash", ctx.root.Position + dir * 4, {})
				for i = -3, 3 do
					ctx.shoot(turned(dir, i * 11 + wave * 5), power(ctx) * 1.1, { pierce = 5, speed = 110, range = 48, color = ctx.color })
				end
			end)
		end
	end)

	-- ===== Gunslinger: Outlaw =====
	add("DeadMansHand", "Dead Man's Hand", "dice", 9, 30,
		"Five aimed shots in a blink, straight down the line. The fifth always hits critically and goes through everyone.", function(ctx)
		local dir = ctx.aim()
		face(ctx, dir)
		ctx.pose("Fan")
		for i = 1, 4 do
			ctx.after(i * 0.07, function()
				ctx.shoot(turned(ctx.aim(), (i - 2.5) * 1.5), power(ctx) * 0.8, { pierce = 1, speed = 190, range = 75, color = ctx.color })
			end)
		end
		ctx.after(0.42, function()
			local d, from = ctx.aim(), ctx.root.Position
			local to = ctx.reach(from, d, 70)
			ctx.fx("beam", from + Vector3.new(0, 1.5, 0), { to = to + Vector3.new(0, 1.5, 0), width = 0.9 })
			hitLine(ctx, from, d, (to - from).Magnitude, 4, power(ctx) * 1.8, { crit = true, kb = 25 })
		end)
	end)
	add("HighNoon", "High Noon", "target", 26, 60,
		"Take your time. After 1.2s, everything you can see ahead of you is shot at once.", function(ctx)
		local dir = ctx.aim()
		face(ctx, dir)
		ctx.pose("Meteor")
		ctx.buffHero(ctx.me, "HighNoon", { MoveSpeedMult = { mult = 0.55 } }, 1.2)
		ctx.fx("aura", ctx.root.Position, { time = 1.2, userId = ctx.player.UserId })
		ctx.after(1.2, function()
			local from = ctx.root.Position
			dir = ctx.aim()
			ctx.pose("Fan")
			local n = 0
			for _, e in inCone(ctx, from, dir, 60, 40) do
				if n < 8 and e.PrimaryPart and ctx.canSee(e) then
					n += 1
					ctx.fx("beam", from + Vector3.new(0, 1.5, 0), { to = e.PrimaryPart.Position, width = 0.5 })
					ctx.damage(e, power(ctx) * 5.5, from, { crit = true, knockback = 20 })
				end
			end
		end)
	end)
	-- ===== Gunslinger: Engineer =====
	add("SentryTurret", "Sentry Turret", "cannon", 18, 40,
		"Set down a turret that fires at foes in sight for 16s.", function(ctx)
		local dir = ctx.aim()
		face(ctx, dir)
		ctx.pose("FrostNova")
		local at = ctx.reach(ctx.root.Position, dir, 5)
		ctx.fx("nova", at, { radius = 5 })
		ctx.summon("Turret", at, { life = 16, damage = power(ctx) * 0.55 })
	end)
	add("TeslaTower", "Tesla Tower", "bolt", 30, 65,
		"Raise a coil for 12s. Every second it strikes the nearest foe with lightning that jumps to three more.", function(ctx)
		local dir = ctx.aim()
		face(ctx, dir)
		ctx.pose("FrostNova")
		local at = ctx.reach(ctx.root.Position, dir, 6)
		ctx.fx("tower", at, { time = 12 })
		ctx.every(12, 1, function()
			local best, d = nil, 26
			for _, e in ctx.enemiesNear(at, 26) do
				local r = e.PrimaryPart
				if r and (r.Position - at).Magnitude < d then best, d = e, (r.Position - at).Magnitude end
			end
			if best and best.PrimaryPart then
				ctx.fx("zap", at + Vector3.new(0, 6, 0), { to = best.PrimaryPart.Position })
				ctx.damage(best, power(ctx) * 1.1 * ctx.summonPower, at, { knockback = 0 })
				ctx.stun(best, 0.4)
				ctx.chain(best, power(ctx) * 1.1 * ctx.summonPower, 3)
			end
		end)
	end)
	-- ===== Gunslinger: Demolitionist =====
	add("Dynamite", "Dynamite", "bomb", 8, 30,
		"Toss a bundle where you aim. A short fuse, then a blast that throws everything back and burns.", function(ctx)
		local dir = ctx.aim()
		face(ctx, dir)
		ctx.pose("Meteor")
		local at = landing(ctx, dir, 6, 32, 18)
		ctx.fx("lob", ctx.root.Position + Vector3.new(0, 2, 0), { to = at, time = 0.6 })
		ctx.after(0.7, function()
			ctx.fx("blast", at, { radius = 13 })
			hit(ctx, at, 13, power(ctx) * 3, { kb = 45, burn = 0.35 })
		end)
	end)
	add("CarpetBomb", "Carpet Bomb", "burst", 26, 60,
		"Seven bombs fall in a line ahead of you, one after another.", function(ctx)
		local dir, from = ctx.aim(), ctx.root.Position
		face(ctx, dir)
		ctx.pose("Storm")
		for i = 1, 7 do
			ctx.after(0.2 + i * 0.14, function()
				local at = ctx.reach(from, dir, 4 + i * 6)
				ctx.fx("fall", at, { shape = "bomb", time = 0.25, radius = 10 })
				ctx.after(0.25, function() hit(ctx, at, 10, power(ctx) * 1.7, { kb = 25, burn = 0.3 }) end)
			end)
		end
	end)

	-- ===== Reaper: Soulbinder =====
	add("SoulDrain", "Soul Drain", "heartdrop", 11, 35,
		"Pull at the souls around you for 2s. Every foe held feeds you 0.6% health at a time.", function(ctx)
		ctx.pose("Storm")
		ctx.every(2, 0.4, function()
			local foes = ctx.enemiesNear(ctx.root.Position, 18)
			local n = 0
			for i, e in foes do
				if i <= 6 and e.PrimaryPart then
					n += 1
					ctx.fx("zap", e.PrimaryPart.Position, { toUser = ctx.player.UserId, soft = true })
					ctx.damage(e, power(ctx) * 0.65, ctx.root.Position, { knockback = -8 })
					ctx.slow(e, 0.4, 0.8)
				end
			end
			if n > 0 then ctx.healHero(ctx.me, n * 0.006) end
		end)
	end)
	add("SpectralLegion", "Spectral Legion", "ghost", 32, 65,
		"Four lost souls answer the scythe and tear at your foes for 12s.", function(ctx)
		ctx.pose("SoulHarvest")
		for i = 1, 4 do
			local at = ctx.root.Position + turned(Vector3.zAxis, i * 90) * 6
			ctx.fx("smoke", at, { radius = 3 })
			ctx.summon("Spirit", at, { life = 12, damage = power(ctx) * 0.75 })
		end
	end)
	-- ===== Reaper: Executioner =====
	add("GrimCleave", "Grim Cleave", "axe", 9, 35,
		"One heavy sweep ahead of you. Foes below 30% health die to it outright; bosses take double instead.", function(ctx)
		local dir = ctx.aim()
		face(ctx, dir)
		ctx.pose("SoulHarvest")
		ctx.after(0.25, function()
			local from = ctx.root.Position
			ctx.fx("slash", from + dir * 6, { wide = true })
			for _, e in inCone(ctx, from, dir, 18, 70) do
				local h = e:FindFirstChildOfClass("Humanoid")
				local amount = power(ctx) * 2.3
				local sure = false
				if h and h.Health / h.MaxHealth < 0.3 then
					sure = not e:GetAttribute("IsBoss")
					amount = sure and math.max(amount, h.Health * 3) or amount * 2
				end
				ctx.damage(e, amount, from, { knockback = 15, sure = sure })
			end
		end)
	end)
	add("Doom", "Doom", "hourglass", 24, 55,
		"Sentence the foes around you. After 3s the blade falls on each of them, harder the more they were hurt since.", function(ctx)
		ctx.pose("Storm")
		local at = ctx.root.Position
		ctx.fx("nova", at, { radius = 22 })
		local marked = {}
		for i, e in ctx.enemiesNear(at, 22) do
			local h = e:FindFirstChildOfClass("Humanoid")
			if h and i <= 10 then
				table.insert(marked, { e = e, h = h, was = h.Health })
				ctx.mark(e, 0.1, 3)
			end
		end
		ctx.after(3, function()
			for _, m in marked do
				local r = m.e.PrimaryPart
				if m.e.Parent and r and m.h.Health > 0 then
					ctx.fx("fall", r.Position, { shape = "sword", time = 0.15, radius = 4 })
					local hurt = math.max(0, m.was - m.h.Health)
					ctx.damage(m.e, power(ctx) * 3 + math.min(hurt * 0.4, power(ctx) * 8), r.Position, { crit = false, knockback = 0 })
				end
			end
		end)
	end)
	-- ===== Reaper: Phantom =====
	add("WraithForm", "Wraith Form", "ghost", 15, 35,
		"Become a ghost for 2.5s: nothing can touch you, you run 35% faster, and foes you pass through are cut.", function(ctx)
		ctx.pose("Shadowstep")
		ctx.evade(2.5)
		ctx.buffHero(ctx.me, "WraithForm", { MoveSpeedMult = { mult = 1.35 } }, 2.5)
		ctx.fx("aura", ctx.root.Position, { time = 2.5, userId = ctx.player.UserId, flavour = "smoke" })
		ctx.every(2.5, 0.25, function() hit(ctx, ctx.root.Position, 7, power(ctx) * 0.5, { kb = 0, slow = { 0.3, 1 } }) end)
	end)
	add("Nightfall", "Nightfall", "eye", 28, 60,
		"Darkness spreads around you for 6s and follows you. Foes in it are slowed, and take 20% more damage.", function(ctx)
		ctx.pose("Storm")
		ctx.fx("zone", ctx.root.Position, { radius = 17, time = 6, flavour = "dark", userId = ctx.player.UserId })
		ctx.every(6, 0.5, function()
			hit(ctx, ctx.root.Position, 17, power(ctx) * 0.6, { slow = { 0.45, 0.9 }, mark = { 0.2, 1 }, kb = 0 })
		end)
	end)

	-- ===== Tempest: Stormcaller =====
	add("BallLightning", "Ball Lightning", "orb", 10, 40,
		"Send a slow ball of lightning drifting ahead. It shocks everything it passes for 3.5s.", function(ctx)
		local dir = ctx.aim()
		face(ctx, dir)
		ctx.pose("Meteor")
		local from = ctx.root.Position + Vector3.new(0, 1, 0)
		local to = ctx.reach(from, dir, 42)
		local len = (to - from).Magnitude
		ctx.fx("orb", from, { to = to, time = 3.5 })
		ctx.every(3.5, 0.35, function(i: number)
			local at = from + dir * len * math.min(1, i * 0.1)
			for k, e in ctx.enemiesNear(at, 12) do
				if k <= 4 and e.PrimaryPart then
					ctx.fx("zap", at, { to = e.PrimaryPart.Position })
					ctx.damage(e, power(ctx) * 0.55, at, { knockback = 0 })
				end
			end
		end)
	end)
	add("EyeOfTheStorm", "Eye of the Storm", "bolt", 28, 65,
		"The storm follows you for 7s, striking a foe near you with lightning three times a second.", function(ctx)
		ctx.pose("Storm")
		ctx.fx("aura", ctx.root.Position, { time = 7, userId = ctx.player.UserId })
		ctx.every(7, 0.33, function()
			local foes = ctx.enemiesNear(ctx.root.Position, 26)
			local e = #foes > 0 and foes[math.random(1, #foes)] or nil
			if e and e.PrimaryPart then
				ctx.playEffect("Lightning", CFrame.new(e.PrimaryPart.Position))
				ctx.damage(e, power(ctx) * 0.95, e.PrimaryPart.Position, { knockback = 0 })
			end
		end)
	end)
	-- ===== Tempest: Windwalker =====
	add("GaleBurst", "Gale Burst", "wing", 8, 25,
		"Ride a gust forward, throwing foes aside, and run 25% faster for 4s.", function(ctx)
		local dir, from = ctx.aim(), ctx.root.Position
		local to = ctx.reach(from, dir, 26)
		ctx.pose("Dash")
		ctx.evade(0.3)
		ctx.fx("line", from, { to = to, width = 8, flavour = "wind" })
		ctx.moveTo(to, dir)
		hitLine(ctx, from, dir, (to - from).Magnitude, 8, power(ctx) * 1.8, { kb = 50 })
		ctx.buffHero(ctx.me, "GaleBurst", { MoveSpeedMult = { mult = 1.25 } }, 4)
	end)
	add("Cyclone", "Cyclone", "burst", 24, 60,
		"A twister tears away from you for 4s, dragging foes along inside it.", function(ctx)
		local dir = ctx.aim()
		face(ctx, dir)
		ctx.pose("Whirlwind")
		local from = ctx.root.Position
		local to = ctx.reach(from, dir, 34)
		local len = (to - from).Magnitude
		ctx.fx("twister", from, { to = to, time = 4, radius = 12 })
		ctx.every(4, 0.33, function(i: number)
			local at = from + dir * len * math.min(1, i / 12)
			for _, e in ctx.enemiesNear(at, 13) do ctx.damage(e, power(ctx) * 0.65, at, { knockback = -26 }) end
		end)
	end)
	-- ===== Tempest: Thunderlord =====
	add("StaticField", "Static Field", "ward", 13, 35,
		"Charge the air around you for 5s. Foes close to you are shocked again and again, and now and then stunned.", function(ctx)
		ctx.pose("Storm")
		ctx.wardHero(ctx.me, 0.12, 5)
		ctx.fx("aura", ctx.root.Position, { time = 5, userId = ctx.player.UserId })
		ctx.every(5, 0.5, function(i: number)
			for k, e in ctx.enemiesNear(ctx.root.Position, 13) do
				if k <= 6 and e.PrimaryPart then
					ctx.fx("zap", ctx.root.Position, { to = e.PrimaryPart.Position })
					ctx.damage(e, power(ctx) * 0.5, ctx.root.Position, { knockback = 0 })
					if i % 4 == 0 then ctx.stun(e, 0.8) end
				end
			end
		end)
	end)
	add("Thunderfall", "Thunderfall", "fist", 22, 55,
		"Leap into the clouds and come down as a thunderbolt, stunning everything for 1.5s. Lightning keeps striking where you land.", function(ctx)
		local dir = ctx.aim()
		local from = ctx.root.Position
		local at = landing(ctx, dir, 6, 28, 18)
		ctx.evade(0.6)
		ctx.playEffect("Leap", CFrame.lookAt(at, at + dir), { from = from, to = at, wide = true })
		ctx.moveTo(at, dir)
		ctx.after(0.42, function()
			ctx.playEffect("Lightning", CFrame.new(at))
			ctx.fx("quake", at, { radius = 17 })
			hit(ctx, at, 17, power(ctx) * 3.6, { stun = 1.5, kb = 40 })
		end)
		for i = 1, 5 do
			ctx.after(0.7 + i * 0.25, function()
				local spot = at + turned(Vector3.zAxis, math.random() * 360) * (math.random() * 13)
				ctx.playEffect("Lightning", CFrame.new(spot))
				hit(ctx, spot, 6, power(ctx) * 0.9, { kb = 0 })
			end)
		end
	end)

	-- ===== Lamplighter =====
	-- (the lamps are Server/Lamps: a lamp has `at` and `radius`)
	-- Like `hit`, for a move that goes off in several places: a foe that stands in
	-- two of them takes only `again` of the hit the second time. `seen` keeps count.
	local function hitOnce(ctx: any, seen: { [Model]: boolean }, at: Vector3, radius: number, amount: number, again: number, opts: any)
		for _, e in ctx.enemiesNear(at, radius) do
			if not seen[e] then
				seen[e] = true
				strike(ctx, e, at, amount, opts)
			elseif again > 0 then
				ctx.damage(e, amount * again, at, { knockback = 0 })
			end
		end
	end

	-- ===== Lamplighter: Beacon =====
	add("Lampguard", "Lampguard", "ward", 14, 35,
		"Your lamps flare: every hero in their light gets a ward worth 15% health for 6s, and foes are thrown back. Plants a lamp if none is lit.", function(ctx)
		ctx.pose("Storm")
		if #ctx.lamps:Of(ctx.player) == 0 then ctx.lamps:Plant(ctx.player, ctx.runState, ctx.root.Position) end
		ctx.after(0.25, function()
			local warded: { [Player]: boolean } = { [ctx.player] = true }
			local seen: { [Model]: boolean } = {}
			ctx.wardHero(ctx.me, 0.15, 6)
			for _, l in ctx.lamps:Of(ctx.player) do
				ctx.fx("nova", l.at, { radius = l.radius })
				hitOnce(ctx, seen, l.at, l.radius, power(ctx) * 1.3, 0, { kb = 34 })
				for _, h in ctx.allies(l.radius, l.at) do
					if not warded[h.player] then
						warded[h.player] = true
						ctx.wardHero(h, 0.15, 6)
					end
				end
			end
		end)
	end)
	add("GreatBeacon", "Great Beacon", "tower", 30, 60,
		"Raise a great light for 8s. Friends near it get a ward worth 15% health and take 15% less damage, on top of what a lamp gives. Foes near it are slowed by a third.", function(ctx)
		local at = ctx.root.Position
		ctx.pose("FrostNova")
		ctx.after(0.28, function()
			ctx.lamps:Plant(ctx.player, ctx.runState, at, { great = true, radius = 20, life = 8 })
			ctx.fx("pillar", at, { radius = 20 })
			hit(ctx, at, 20, power(ctx) * 2, { kb = 34 })
			for _, h in ctx.allies(20, at) do ctx.wardHero(h, 0.15, 8) end
			ctx.every(8, 0.5, function()
				hit(ctx, at, 20, 0, { slow = { 0.33, 0.9 } })
				for _, h in ctx.allies(20, at) do ctx.buffHero(h, "GreatBeacon", { LightGuard = { add = 0.15 } }, 0.9) end
			end)
		end)
	end)
	-- ===== Lamplighter: Wildfire =====
	add("OilAndSpark", "Oil and Spark", "flame", 9, 35,
		"Fire runs along the ground where you aim, and from you to each of your lamps, burning every foe on the way.", function(ctx)
		local dir, from = ctx.aim(), ctx.root.Position
		face(ctx, dir)
		ctx.pose("Dash")
		local ends = { ctx.reach(from, dir, 24) }
		for _, l in ctx.lamps:Of(ctx.player) do
			if (l.at - from).Magnitude < 70 then table.insert(ends, Vector3.new(l.at.X, from.Y, l.at.Z)) end
		end
		local seen: { [Model]: boolean } = {}
		for _, to in ends do
			local way = (to - from) * Vector3.new(1, 0, 1)
			local len = way.Magnitude
			if len > 2 then
				local along = way.Unit
				ctx.fx("line", from, { to = to, width = 7, flavour = "fire" })
				for _, e in ctx.enemiesNear(from + along * len / 2, len / 2 + 9) do
					local r = e.PrimaryPart
					local off = r and (r.Position - from) * Vector3.new(1, 0, 1) or nil
					local far = off and off:Dot(along) or -100
					if off and not seen[e] and far > -3 and far < len + 3 and (off - along * far).Magnitude <= 6 then
						seen[e] = true
						strike(ctx, e, from, power(ctx) * 2.2, { kb = 10, burn = 0.5 })
					end
				end
			end
		end
	end)
	add("EveryFlame", "Every Flame at Once", "burst", 24, 60,
		"Every lamp of yours bursts into a ring of fire, and so does the ground around you. The lamps stay lit.", function(ctx)
		ctx.pose("Meteor")
		local spots: { any } = { { at = ctx.root.Position, radius = 12 } }
		for _, l in ctx.lamps:Of(ctx.player) do table.insert(spots, { at = l.at, radius = l.radius }) end
		local seen: { [Model]: boolean } = {}
		for i, s in spots do
			ctx.after(0.3 + i * 0.1, function()
				ctx.fx("blast", s.at, { radius = s.radius * 0.8 })
				ctx.fx("nova", s.at, { radius = s.radius })
				hitOnce(ctx, seen, s.at, s.radius, power(ctx) * 3.8, 0.35, { kb = 26, burn = 0.4 })
			end)
		end
	end)
	-- ===== Lamplighter: Snuffer =====
	add("SnuffOut", "Snuff Out", "ghost", 8, 30,
		"Put out the lamp with the most foes in its light: the dark falls in on them for a heavy hit. With no lamp lit, a weaker hit around you.", function(ctx)
		ctx.pose("FrostNova")
		ctx.after(0.25, function()
			local best, most = nil, -1
			for _, l in ctx.lamps:Of(ctx.player) do
				local n = #ctx.enemiesNear(l.at, l.radius)
				if n > most then best, most = l, n end
			end
			local at = best and best.at or ctx.root.Position
			local radius = best and best.radius or 12
			if best then ctx.lamps:PutOut(best) end
			ctx.fx("zone", at, { radius = radius, time = 0.8, flavour = "dark" })
			ctx.fx("blast", at, { radius = radius * 0.7 })
			hit(ctx, at, radius, power(ctx) * (best and 3.4 or 1.8), { kb = -20, stun = best and 0.6 or nil })
		end)
	end)
	add("LightsOut", "Lights Out", "skull", 26, 60,
		"Every lamp of yours goes out with a hard hit and the dark closes in. For 5s foes near you take 20% more damage, and you and your friends have +35% critical chance.", function(ctx)
		ctx.pose("Storm")
		ctx.after(0.35, function()
			local here = ctx.root.Position
			local seen: { [Model]: boolean } = {}
			ctx.fx("zone", here, { radius = 26, time = 5, flavour = "dark" })
			hitOnce(ctx, seen, here, 26, power(ctx) * 2.2, 0, { kb = 0, stun = 1, mark = { 0.2, 5 } })
			for _, l in ctx.lamps:Of(ctx.player) do
				ctx.lamps:PutOut(l)
				ctx.fx("blast", l.at, { radius = l.radius * 0.7 })
				hitOnce(ctx, seen, l.at, l.radius, power(ctx) * 2.2, 0.7, { kb = 0, stun = 1, mark = { 0.2, 5 } })
			end
			for _, h in ctx.allies(40) do ctx.buffHero(h, "LightsOut", { CritChanceAdd = { add = 0.35 } }, 5) end
		end)
	end)

	-- ===== Hollow: Beast =====
	-- (the hunger is Server/Hunger; every hit below feeds it like any other)
	add("Maul", "Maul", "claw", 9, 30,
		"Tear into what is in front of you: five rakes in a second, each one bleeding. Seven while you are changed.", function(ctx)
		local n = ctx.hunger:Changed(ctx.player) and 7 or 5
		ctx.pose("Maul")
		for i = 1, n do
			ctx.after(0.06 + (i - 1) * 0.14, function()
				local dir, from = ctx.aim(), ctx.root.Position
				ctx.fx("slash", from + dir * 5, { rake = true, side = i % 2 == 0 and 1 or -1 })
				for _, e in inCone(ctx, from, dir, 12, 55) do
					strike(ctx, e, from, power(ctx) * 0.62, { kb = 3, bleed = 0.35 })
				end
			end)
		end
	end)
	add("OffTheChain", "Off the Chain", "skull", 32, 60,
		"A roar that stuns what is near, and it is out at once, hungry or not. If you are changed already, you stay so 5s longer.", function(ctx)
		ctx.pose("Change")
		local at = ctx.root.Position
		ctx.fx("nova", at, { radius = 19 })
		ctx.fx("quake", at, { radius = 13 })
		hit(ctx, at, 19, power(ctx) * 2.6, { stun = 1.3, kb = 26 })
		if not ctx.hunger:Change(ctx.player) then ctx.hunger:Longer(ctx.player, 5) end
	end)
	-- ===== Hollow: Warden =====
	add("Leash", "Leash", "arrow", 11, 35,
		"Black chains drag every foe within 20 studs to you and hold them for a second. You gain a ward worth 14% health for 5s.", function(ctx)
		ctx.pose("FrostNova")
		local at = ctx.root.Position
		ctx.fx("nova", at, { radius = 20 })
		for i, e in ctx.enemiesNear(at, 20) do
			if i <= 8 and e.PrimaryPart then ctx.fx("zap", e.PrimaryPart.Position, { toUser = ctx.player.UserId, soft = true }) end
			strike(ctx, e, at, power(ctx) * 1.5, { kb = -44 })
		end
		-- (held once they are here: a stunned foe can't be dragged)
		ctx.after(0.35, function() hit(ctx, ctx.root.Position, 14, 0, { stun = 1 }) end)
		ctx.wardHero(ctx.me, 0.14, 5)
	end)
	add("BlackGround", "Black Ground", "ward", 28, 55,
		"The dark in you spreads over the ground for 8s. Foes on it are slowed by 40% and hurt, you and your friends take 20% less damage.", function(ctx)
		ctx.pose("Storm")
		local at = ctx.root.Position
		ctx.fx("zone", at, { radius = 17, time = 8, flavour = "dark" })
		hit(ctx, at, 17, power(ctx) * 1.6, { kb = 0 })
		ctx.every(8, 0.5, function()
			hit(ctx, at, 17, power(ctx) * 0.28, { slow = { 0.4, 0.9 }, kb = 0 })
			for _, h in ctx.allies(17, at) do ctx.buffHero(h, "BlackGround", { LightGuard = { add = 0.2 } }, 0.9) end
		end)
	end)
	-- ===== Hollow: Swarm =====
	add("Scatter", "Scatter", "ghost", 14, 35,
		"Fall apart into three shadows that go for your foes for 8s. For a second there is nothing left of you to hit.", function(ctx)
		ctx.pose("Shadowstep")
		ctx.evade(1)
		local at = ctx.root.Position
		ctx.fx("smoke", at, { radius = 7 })
		hit(ctx, at, 11, power(ctx) * 1.2, { kb = 18 })
		for i = 1, 3 do
			ctx.summon("Shade", at + turned(ctx.root.CFrame.LookVector, (i - 2) * 100) * 5, { life = 8, damage = power(ctx) * 0.55, scale = 0.72 })
		end
	end)
	add("ManyMouths", "Many Mouths", "twin", 32, 65,
		"Six shadows pour out of you and fight for 9s. Then each of them bursts, wherever it is.", function(ctx)
		ctx.pose("Storm")
		local at = ctx.root.Position
		ctx.fx("smoke", at, { radius = 9 })
		local out = {}
		for i = 1, 6 do
			local m = ctx.summon("Shade", at + turned(Vector3.zAxis, i * 60) * 6, { life = 10, damage = power(ctx) * 0.6, scale = 0.72 })
			if m then table.insert(out, m) end
		end
		ctx.after(9, function()
			local seen: { [Model]: boolean } = {}
			for _, m in out do
				local r = m.Parent and m.PrimaryPart
				if r then
					ctx.fx("blast", r.Position, { radius = 8 })
					hitOnce(ctx, seen, r.Position, 9, power(ctx) * 2, 0.4, { kb = 14 })
					m:Destroy()
				end
			end
		end)
	end)

	return out
end
