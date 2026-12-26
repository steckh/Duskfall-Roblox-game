--!strict
-- Abilities
-- Active abilities triggered on a key (default Q). Server-authoritative.
-- Each ability defines a Cooldown and an Execute that the AbilityService runs.
-- Execute receives a context table built by the server; see AbilityService.

export type AbilityContext = {
	player: Player,
	character: Model,
	root: BasePart,
	runState: any,            -- the active RunState
	damage: (target: Model, amount: number, knockFrom: Vector3?) -> (),
	enemiesNear: (pos: Vector3, radius: number) -> { Model },
	playEffect: (name: string, cframe: CFrame, extra: any?) -> (),
	slow: (enemy: Model, frac: number, dur: number) -> (),
	stun: (enemy: Model, dur: number) -> (),
	bleed: (enemy: Model, total: number, dur: number?) -> (),
	chain: (enemy: Model, amount: number, jumps: number) -> (),
	heal: (frac: number) -> (),
	shoot: (dir: Vector3, damage: number, opts: any?) -> (),
	aim: () -> Vector3,
	reach: (from: Vector3, dir: Vector3, dist: number) -> Vector3, -- as far as the first wall
	rank: number,           -- Soul Tree rank: 3 = Awakened (see SoulTree.AWAKENED)
	after: (t: number, fn: () -> ()) -> (), -- later, if the hero still stands on this floor
	fx: (kind: string, at: Vector3, opts: any?) -> (), -- a shape of Client/PathEffects
	pose: (name: string) -> (),
	lamps: any,             -- Server/Lamps
}

-- Damage lands in step with the caster's animation (EquipmentController plays
-- it on every client): the spin hits twice, the meteor when it lands.

export type Ability = {
	Id: string,
	Name: string,
	Description: string,
	Cooldown: number,
	Execute: (ctx: AbilityContext) -> (),
}

local Weapons = require(script.Parent.Weapons)

-- An ability's base hit: the class's damage plus 60% of the held weapon's,
-- so abilities keep up as weapons improve. (AbilityDamageMult boons apply on top.)
local function power(ctx): number
	local w = Weapons[ctx.runState.WeaponId]
	return (ctx.runState.DerivedStats.Damage or 6) + ((w and w.Damage) or 10) * 0.6
end

-- enemies in a wedge in front of `from` along `dir`
local function inCone(ctx, from: Vector3, dir: Vector3, range: number, halfAngle: number): { Model }
	local out = {}
	local cosA = math.cos(math.rad(halfAngle))
	for _, e in ctx.enemiesNear(from, range) do
		local r = e.PrimaryPart
		if r then
			local to = Vector3.new(r.Position.X - from.X, 0, r.Position.Z - from.Z)
			if to.Magnitude < 1 or to.Unit:Dot(dir) >= cosA then table.insert(out, e) end
		end
	end
	return out
end

-- where a targeted ability lands: always along the aim line. A foe close to
-- that line sets how far (between `minRange` and `maxRange`), else `fallback`
local function landingSpot(ctx, dir: Vector3, minRange: number, maxRange: number, fallback: number): Vector3
	local from = ctx.root.Position
	local best, bestScore = nil, math.huge
	for _, e in inCone(ctx, from, dir, maxRange, 20) do
		local r = e.PrimaryPart
		if r then
			local to = Vector3.new(r.Position.X - from.X, 0, r.Position.Z - from.Z)
			local along = to:Dot(dir)
			local off = (to - dir * along).Magnitude
			local score = along * 0.5 + off * 2
			if score < bestScore then best, bestScore = along, score end
		end
	end
	local dist = best and math.clamp(best, minRange, maxRange) or fallback
	return ctx.reach(from, dir, dist)
end

local function face(ctx, dir: Vector3)
	local p = ctx.root.Position
	ctx.root.CFrame = CFrame.lookAt(p, p + dir)
end

local Abilities: { [string]: Ability } = {
	-- ===== Warrior =====
	Whirlwind = {
		Id = "Whirlwind", Name = "Whirlwind", Cooldown = 6, ManaCost = 30,
		Description = "Spin twice with your weapon out, hitting everything around you twice.",
		Execute = function(ctx)
			ctx.playEffect("Whirlwind", ctx.root.CFrame, { awakened = ctx.rank >= 3 })
			local base = power(ctx) * 1.1
			local root = ctx.root
			local awake = ctx.rank >= 3
			for pulse = 0, awake and 2 or 1 do
				task.delay(0.1 + pulse * 0.28, function()
					if not root.Parent then return end
					for _, enemy in ctx.enemiesNear(root.Position, awake and 19 or 16) do
						ctx.damage(enemy, base, root.Position)
					end
				end)
			end
		end,
	},
	-- ===== Mage =====
	Meteor = {
		Id = "Meteor", Name = "Meteor", Cooldown = 9, ManaCost = 50,
		Description = "Call down a meteor where you aim: a huge blast on landing.",
		Execute = function(ctx)
			local dir = ctx.aim()
			face(ctx, dir)
			local aim = landingSpot(ctx, dir, 6, 30, 18)
			ctx.playEffect("Meteor", CFrame.new(aim), { from = ctx.root.Position })
			local base = power(ctx) * 3
			-- the caster raises it for 0.3s and it falls for 0.3s
			task.delay(0.6, function()
				for _, enemy in ctx.enemiesNear(aim, 14) do
					ctx.damage(enemy, base, aim, { knockback = 35 })
				end
			end)
			-- Awakened: two meteorites follow, each landing near the first
			if ctx.rank >= 3 then
				for i = 1, 2 do
					local a = math.random() * math.pi * 2
					local spot = aim + Vector3.new(math.cos(a), 0, math.sin(a)) * (5 + math.random() * 4)
					task.delay(0.6 + i * 0.25, function()
						ctx.playEffect("Meteorite", CFrame.new(spot))
						task.wait(0.3)
						for _, enemy in ctx.enemiesNear(spot, 8) do
							ctx.damage(enemy, base * 0.45, spot, { knockback = 20 })
						end
					end)
				end
			end
		end,
	},
	-- ===== Ranger =====
	Dash = {
		Id = "Dash", Name = "Dash", Cooldown = 4, ManaCost = 20,
		Description = "Lunge forward, cutting everything along the way.",
		Execute = function(ctx)
			local dir = ctx.aim()
			local from = ctx.root.Position
			local target = ctx.reach(from, dir, 28)
			local len = (target - from).Magnitude
			ctx.playEffect("Dash", ctx.root.CFrame, { from = from, to = target })
			ctx.root.CFrame = CFrame.new(target, target + dir)
			local base = power(ctx) * 1.4
			local hit = {}
			for i = 0, 4 do
				local p = from + dir * (len * i / 4)
				for _, enemy in ctx.enemiesNear(p, 7) do
					if not hit[enemy] then
						hit[enemy] = true
						ctx.damage(enemy, base, p)
						if ctx.rank >= 3 then ctx.stun(enemy, 1) end
					end
				end
			end
		end,
	},
	-- ===== Assassin =====
	Shadowstep = {
		Id = "Shadowstep", Name = "Shadowstep", Cooldown = 5, ManaCost = 25,
		Description = "Vanish and reappear behind the nearest enemy, stabbing for a sure critical hit that bleeds.",
		Execute = function(ctx)
			local from = ctx.root.Position
			local dir = ctx.aim()
			-- the nearest enemy, favouring the one you aim at
			local best, bestScore = nil, math.huge
			for _, e in ctx.enemiesNear(from, 32) do
				local r = e.PrimaryPart
				if r then
					local to = Vector3.new(r.Position.X - from.X, 0, r.Position.Z - from.Z)
					local score = to.Magnitude * (1.6 - math.max(0, to.Magnitude > 0 and to.Unit:Dot(dir) or 1))
					if score < bestScore then best, bestScore = e, score end
				end
			end
			local target, look
			if best and best.PrimaryPart then
				local ep = best.PrimaryPart.Position
				local away = Vector3.new(ep.X - from.X, 0, ep.Z - from.Z)
				away = away.Magnitude > 0.1 and away.Unit or dir
				target = Vector3.new(ep.X, from.Y, ep.Z) + away * 3.5
				look = -away
			else
				target = ctx.reach(from, dir, 16)
				look = dir
			end
			ctx.playEffect("Shadowstep", ctx.root.CFrame, { from = from, to = target })
			ctx.root.CFrame = CFrame.lookAt(target, target + look)
			if best then
				local base = power(ctx) * 4
				task.delay(0.16, function()
					if not best.Parent then return end
					ctx.damage(best, base, target, { crit = true, knockback = 10 })
					ctx.bleed(best, base * 0.6, 3)
				end)
				-- Awakened: then on to the next one
				if ctx.rank >= 3 then
					task.delay(0.5, function()
						local root = ctx.root
						if not root.Parent then return end
						local here = root.Position
						local second, d2 = nil, 20
						for _, e in ctx.enemiesNear(here, 20) do
							local r = e.PrimaryPart
							if e ~= best and r and (r.Position - here).Magnitude < d2 then second, d2 = e, (r.Position - here).Magnitude end
						end
						if not second or not second.PrimaryPart then return end
						local ep = second.PrimaryPart.Position
						local away = Vector3.new(ep.X - here.X, 0, ep.Z - here.Z)
						away = away.Magnitude > 0.1 and away.Unit or Vector3.zAxis
						local spot = Vector3.new(ep.X, here.Y, ep.Z) + away * 3.5
						ctx.playEffect("Shadowstep", root.CFrame, { from = here, to = spot })
						root.CFrame = CFrame.lookAt(spot, spot - away)
						task.wait(0.16)
						if second.Parent then
							ctx.damage(second, base, spot, { crit = true, knockback = 10 })
							ctx.bleed(second, base * 0.6, 3)
						end
					end)
				end
			end
		end,
	},
	-- ===== Frostweaver =====
	FrostNova = {
		Id = "FrostNova", Name = "Frost Nova", Cooldown = 7, ManaCost = 35,
		Description = "Slam the ground: a ring of ice bursts out, freezing enemies for a moment and slowing them 60%.",
		Execute = function(ctx)
			ctx.playEffect("FrostNova", ctx.root.CFrame)
			local base = power(ctx) * 1.4
			local root = ctx.root
			local function nova(mult: number)
				if not root.Parent then return end
				for _, enemy in ctx.enemiesNear(root.Position, 18) do
					ctx.damage(enemy, base * mult, root.Position, { knockback = 12 })
					ctx.stun(enemy, 0.7)
					ctx.slow(enemy, 0.6, 3)
				end
			end
			task.delay(0.28, function() nova(1) end)
			-- Awakened: a second burst a second later
			if ctx.rank >= 3 then
				task.delay(1, function()
					if not root.Parent then return end
					ctx.playEffect("FrostNova", root.CFrame, { echo = true })
					task.wait(0.28)
					nova(0.7)
				end)
			end
		end,
	},
	-- ===== Lamplighter =====
	-- what the light does, how long a lamp burns and how many can stand: Server/Lamps
	Waylight = {
		Id = "Waylight", Name = "Waylight", Cooldown = 7, ManaCost = 30,
		Description = "Stand a lamp at your feet for 12s, two at most. Heroes in its light deal 12% more damage and take 10% less. Foes in it are slower and hit 12% weaker.",
		Execute = function(ctx)
			ctx.pose("PlantLamp")
			local root = ctx.root
			ctx.after(0.25, function()
				local at = root.Position
				ctx.lamps:Plant(ctx.player, ctx.runState, at)
				-- it flares as the wick catches
				ctx.fx("nova", at, { radius = 12 })
				for _, enemy in ctx.enemiesNear(at, 12) do
					ctx.damage(enemy, power(ctx) * 1.5, at, { knockback = 10 })
				end
			end)
		end,
	},
	-- ===== Hollow =====
	-- how the hunger fills, and what letting it out is worth: Server/Hunger
	LetItOut = {
		Id = "LetItOut", Name = "Let It Out", Cooldown = 4.5, ManaCost = 20,
		Description = "Lunge where you aim and rake what is there. Every blow feeds your hunger. Once it is full, this lets it out: for 8s you are the monster, stronger, faster and harder to hurt, and you pounce.",
		Execute = function(ctx)
			local root = ctx.root
			-- full: out it comes, and the next press is a pounce
			if ctx.hunger:Full(ctx.player) and not ctx.hunger:Changed(ctx.player) then
				ctx.pose("Change")
				ctx.hunger:Change(ctx.player)
				for _, enemy in ctx.enemiesNear(root.Position, 13) do
					ctx.damage(enemy, power(ctx) * 1.5, root.Position, { knockback = 34 })
					ctx.stun(enemy, 0.8)
				end
				ctx.refund()
				return
			end
			local dir = ctx.aim()
			local awake = ctx.rank >= 3
			local from = root.Position
			if ctx.hunger:Changed(ctx.player) then
				local target = landingSpot(ctx, dir, 6, 26, 18)
				ctx.playEffect("Leap", CFrame.lookAt(target, target + dir), { from = from, to = target })
				root.CFrame = CFrame.lookAt(target, target + dir)
				task.delay(0.42, function()
					if not root.Parent then return end
					for _, enemy in ctx.enemiesNear(root.Position, 12) do
						ctx.damage(enemy, power(ctx) * 2, root.Position, { knockback = 20 })
						ctx.bleed(enemy, power(ctx) * 0.8, 3)
						if awake then ctx.stun(enemy, 0.7) end
					end
				end)
				return
			end
			-- as far as the first foe in the way, and through nothing
			local reach = landingSpot(ctx, dir, 5, 17, 12)
			local to = ctx.reach(from, dir, math.max(3, (reach - from).Magnitude - 3))
			ctx.pose("Pounce", (to - from).Magnitude)
			ctx.moveTo(to, dir)
			ctx.after(0.16, function()
				ctx.fx("slash", root.Position + dir * 5, { rake = true })
				for _, enemy in inCone(ctx, root.Position, dir, 12, 60) do
					ctx.damage(enemy, power(ctx) * 1.7, root.Position, { knockback = 14 })
					ctx.bleed(enemy, power(ctx) * 0.6, 3)
				end
			end)
		end,
	},
	-- ===== Berserker =====
	Leap = {
		Id = "Leap", Name = "Skullsplitter Leap", Cooldown = 7, ManaCost = 30,
		Description = "Leap where you aim and crash down, smashing everything nearby. Each enemy hit heals you 2% (up to 10%).",
		Execute = function(ctx)
			local dir = ctx.aim()
			local from = ctx.root.Position
			local target = landingSpot(ctx, dir, 6, 24, 18)
			ctx.playEffect("Leap", CFrame.lookAt(target, target + dir), { from = from, to = target, wide = ctx.rank >= 3 })
			ctx.root.CFrame = CFrame.lookAt(target, target + dir)
			local base = power(ctx) * 2.4
			local root = ctx.root
			local awake = ctx.rank >= 3
			task.delay(0.42, function()
				if not root.Parent then return end
				local n = 0
				for _, enemy in ctx.enemiesNear(root.Position, awake and 18 or 13) do
					ctx.damage(enemy, base, root.Position, { knockback = 45 })
					if awake then ctx.stun(enemy, 1) end
					n += 1
				end
				if n > 0 then ctx.heal(math.min(0.1, n * 0.02)) end
			end)
		end,
	},
	-- ===== from the Duelist, now a Warrior path; a Grimoire can still teach it =====
	ThousandCuts = {
		Id = "ThousandCuts", Name = "Thousand Cuts", Cooldown = 6, ManaCost = 25,
		Description = "A blur of five spear thrusts where you aim, then a final lunge that throws enemies back.",
		Execute = function(ctx)
			local dir = ctx.aim()
			face(ctx, dir)
			ctx.playEffect("Flurry", ctx.root.CFrame)
			local p = power(ctx)
			local root = ctx.root
			for i = 1, 6 do
				task.delay(0.05 + (i - 1) * 0.1, function()
					if not root.Parent then return end
					local last = i == 6
					for _, enemy in inCone(ctx, root.Position, dir, last and 15 or 13, last and 35 or 25) do
						ctx.damage(enemy, p * (last and 1.4 or 0.6), root.Position, { knockback = last and 45 or 4 })
						if ctx.rank >= 3 then ctx.bleed(enemy, p * 0.3, 3) end
					end
				end)
			end
		end,
	},
	-- ===== Gunslinger =====
	FanTheHammer = {
		Id = "FanTheHammer", Name = "Fan the Hammer", Cooldown = 5, ManaCost = 25,
		Description = "Empty the cylinder: six quick shots fanned across 60 degrees, each passing through one enemy.",
		Execute = function(ctx)
			local dir = ctx.aim()
			face(ctx, dir)
			ctx.playEffect("Fan", ctx.root.CFrame)
			local base = power(ctx) * 0.8
			local root = ctx.root
			-- Awakened: reload and fan a second cylinder
			local shots = ctx.rank >= 3 and 12 or 6
			if shots > 6 then
				task.delay(0.42, function()
					if root.Parent then ctx.playEffect("Fan", root.CFrame) end
				end)
			end
			for i = 1, shots do
				local k = (i - 1) % 6
				task.delay((i - 1) * 0.06 + (i > 6 and 0.06 or 0), function()
					if not root.Parent then return end
					local ang = math.rad(-30 + k * 12 + (i > 6 and 6 or 0))
					local d = (CFrame.Angles(0, ang, 0) * CFrame.new(dir)).Position
					ctx.shoot(d, base, { pierce = 1, speed = 160, range = 60, color = Color3.fromRGB(255, 210, 120) })
				end)
			end
		end,
	},
	-- ===== Reaper =====
	SoulHarvest = {
		Id = "SoulHarvest", Name = "Soul Harvest", Cooldown = 7, ManaCost = 30,
		Description = "One great sweep of the scythe pulls everything nearby in. Each soul reaped heals you 2% (up to 10%).",
		Execute = function(ctx)
			ctx.playEffect("SoulHarvest", ctx.root.CFrame)
			local base = power(ctx) * 1.8
			local root = ctx.root
			task.delay(0.3, function()
				if not root.Parent then return end
				local n = 0
				local souls = {}
				for _, enemy in ctx.enemiesNear(root.Position, 15) do
					-- a negative knockback pulls toward the reaper
					ctx.damage(enemy, base, root.Position, { knockback = -30 })
					n += 1
					if enemy.PrimaryPart and #souls < 8 then table.insert(souls, enemy.PrimaryPart.Position) end
				end
				if n > 0 then
					-- Awakened: souls heal twice as much and give mana back
					if ctx.rank >= 3 then
						ctx.heal(math.min(0.2, n * 0.04))
						local st = ctx.runState
						st.Mana = math.min(st.DerivedStats.MaxMana or 100, (st.Mana or 0) + 5 * n)
					else
						ctx.heal(math.min(0.1, n * 0.02))
					end
					ctx.playEffect("Souls", root.CFrame, { points = souls })
				end
			end)
		end,
	},
	-- ===== Tempest =====
	Thunderstorm = {
		Id = "Thunderstorm", Name = "Thunderstorm", Cooldown = 9, ManaCost = 45,
		Description = "Call a storm overhead: six lightning strikes fall on enemies around you, each arcing to another.",
		Execute = function(ctx)
			local strikes = ctx.rank >= 3 and 10 or 6
			ctx.playEffect("Storm", ctx.root.CFrame, { strikes = strikes })
			local base = power(ctx) * 1.1
			local root = ctx.root
			for i = 1, strikes do
				task.delay(0.25 + i * 0.16, function()
					if not root.Parent then return end
					local foes = ctx.enemiesNear(root.Position, 28)
					local spot
					if #foes > 0 then
						local e = foes[math.random(1, #foes)]
						spot = e.PrimaryPart and e.PrimaryPart.Position
					end
					if not spot then
						local a = math.random() * math.pi * 2
						spot = root.Position + Vector3.new(math.cos(a), 0, math.sin(a)) * (6 + math.random() * 14)
					end
					ctx.playEffect("Lightning", CFrame.new(spot))
					local first = nil
					for _, enemy in ctx.enemiesNear(spot, 4) do
						ctx.damage(enemy, base, spot, { knockback = 8 })
						first = first or enemy
					end
					if first then ctx.chain(first, base, 1) end
				end)
			end
		end,
	},
}

-- the skills and masteries of the heroes' paths
for id, ability in require(script.Parent.PathAbilities)({ power = power, landingSpot = landingSpot, inCone = inCone, face = face }) do
	Abilities[id] = ability
end

return Abilities
