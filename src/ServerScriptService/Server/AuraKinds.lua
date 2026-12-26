--!strict
-- AuraKinds
-- What the auras of Shared/Arsenal do, one entry for each kind (the kinds are
-- listed in Shared/Weapons, above the Aura type). WeaponAuras owns the state
-- and the clock and calls in here:
--   HIT   (c, enemy, hum, amount, opts) -> amount   a weapon hit is about to land
--   KILL  (c, enemy)          a foe fell to the hero, by any means but this aura
--   TICK  (c, root, hum)      twice a second while the hero stands
--   HURT  (c, root, fromPos)  a hit got through to the hero
--   ROLL  (c, root)           the hero rolled
-- `c` is the hero's state (WeaponAuras.State); `kit` is what WeaponAuras lends.
--
-- Whatever has to wait goes through kit.after, which checks that the same run
-- is still on and drops the rest.

local AuraKinds = {}

local kit: any = nil
function AuraKinds.use(k: any)
	kit = k
end

local MAX_ZONES = 4   -- burning or muddy patches one hero can have at a time
local SAME_SWING = 0.07 -- hits closer together than this are one swing

-- ===== shared pieces =====

local function pos(enemy: Model): Vector3?
	local r = enemy.PrimaryPart
	return r and r.Position
end

local function living(enemy: Model?): boolean
	if not enemy or not enemy.Parent then return false end
	local hum = enemy:FindFirstChildOfClass("Humanoid")
	return hum ~= nil and hum.Health > 0
end

-- foes in reach with no wall between, but not the ones asleep in a quiet room:
-- an aura that acts on its own mustn't wake them
local function foes(at: Vector3, radius: number): { Model }
	local list = kit.foesNear(at, radius)
	for i = #list, 1, -1 do
		if list[i]:GetAttribute("Goal") == "asleep" then table.remove(list, i) end
	end
	return list
end

-- `share` of the hero's DPS to one foe
local function strike(c: any, enemy: Model, share: number, look: string?)
	kit.hurt(c.player, enemy, kit.dps(c.rs) * share, look or "aura")
end

-- everything near `at` for `share`; `but` is spared
local function blast(c: any, at: Vector3, radius: number, share: number, but: Model?, look: string?)
	local dmg = kit.dps(c.rs) * share
	for _, e in foes(at, radius) do
		if e ~= but then kit.hurt(c.player, e, dmg, look or "aura") end
	end
end

local function show(c: any, shape: string, at: Vector3, more: { [string]: any }?)
	local d: any = { name = "Aura", shape = shape, cframe = CFrame.new(at), color = c.aura.Color, color2 = c.aura.Color2 }
	if more then for k, v in more do d[k] = v end end
	kit.fx(d)
end

-- true for the first foe a swing hits, so a wide swing counts once
local function newSwing(c: any): boolean
	local now = kit.now()
	if now - c.swungAt < SAME_SWING then return false end
	c.swungAt = now
	return true
end

-- what the hero has done to a foe (stacks and how long they last)
local function noteOf(c: any, enemy: Model): any
	local note = c.notes[enemy]
	if not note then
		note = { n = 0, untilT = 0 }
		c.notes[enemy] = note
	end
	return note
end

-- the foe nearest to `at` other than `but`
local function nearest(at: Vector3, radius: number, but: Model?): Model?
	local best, bestD = nil, math.huge
	for _, e in foes(at, radius) do
		local p = pos(e)
		local d = p and (p - at).Magnitude or math.huge
		if e ~= but and d < bestD then best, bestD = e, d end
	end
	return best
end

-- ground that hurts whoever stands near the line a-b; the oldest goes first
local function layZone(c: any, a: Vector3, b: Vector3)
	local au = c.aura
	if #c.zones >= MAX_ZONES then table.remove(c.zones, 1) end
	table.insert(c.zones, { a = a, b = b, untilT = kit.now() + au.time })
	show(c, "zone", (a + b) / 2, { from = a, to = b, radius = au.radius, time = au.time })
end

local function inZone(z: any, p: Vector3, radius: number): boolean
	local ab = z.b - z.a
	local len2 = ab:Dot(ab)
	local u = len2 > 0.01 and math.clamp((p - z.a):Dot(ab) / len2, 0, 1) or 0
	local off = p - (z.a + ab * u)
	return math.abs(off.Y) < 8 and Vector3.new(off.X, 0, off.Z).Magnitude <= radius
end

-- once a second: each foe on such ground, however many patches overlap there
local function burnZones(c: any)
	local now = kit.now()
	for i = #c.zones, 1, -1 do
		if now > c.zones[i].untilT then table.remove(c.zones, i) end
	end
	if #c.zones == 0 or now < c.burnAt then return end
	c.burnAt = now + 1
	local au = c.aura
	local done: { [Model]: boolean } = {}
	local dmg = kit.dps(c.rs) * au.share
	for _, z in c.zones do
		local mid = (z.a + z.b) / 2
		for _, e in foes(mid, au.radius + (z.b - z.a).Magnitude / 2) do
			local p = pos(e)
			if p and not done[e] and inZone(z, p, au.radius) then
				done[e] = true
				if au.slow then kit.slow(e, au.slow, 1.5) end
				kit.hurt(c.player, e, dmg, au.slow and "aura" or "burn")
			end
		end
	end
end

-- ===== on a hit =====
local HIT: { [string]: (any, Model, Humanoid, number, any) -> number } = {}

function HIT.mark(c, enemy, _hum, amount)
	local now = kit.now()
	if enemy ~= c.marked then
		if living(c.marked) and now < c.markUntil then return amount end
		c.marked = enemy
		show(c, "mark", pos(enemy) or Vector3.zero, { target = enemy, time = c.aura.time })
	end
	c.markUntil = now + c.aura.time
	return amount * (1 + c.aura.bonus)
end

function HIT.venom(c, enemy, _hum, amount)
	local note = noteOf(c, enemy)
	local now = kit.now()
	if now > note.untilT then note.n = 0 end
	note.n = math.min(c.aura.count, note.n + 1)
	note.untilT = now + c.aura.time
	return amount
end

function HIT.sunder(c, enemy, _hum, amount)
	local note = noteOf(c, enemy)
	local now = kit.now()
	if now > note.untilT then note.n = 0 end
	amount *= 1 + c.aura.bonus * note.n
	note.n = math.min(c.aura.count, note.n + 1)
	note.untilT = now + c.aura.time
	return amount
end

function HIT.focus(c, enemy, _hum, amount)
	if not c.charged then return amount end
	c.charged = false
	c.stillAt = kit.now()
	show(c, "burst", pos(enemy) or Vector3.zero, { radius = 5 })
	return amount + kit.dps(c.rs) * c.aura.share
end

function HIT.opener(c, enemy, hum, amount)
	if hum.Health < hum.MaxHealth * 0.99 then return amount end
	show(c, "slash", pos(enemy) or Vector3.zero)
	return amount + kit.dps(c.rs) * c.aura.share
end

function HIT.undertow(c, enemy, _hum, amount, opts)
	local now = kit.now()
	local at = pos(enemy)
	if not opts.isCrit or now < c.readyAt or not at then return amount end
	c.readyAt = now + c.aura.every
	show(c, "pull", at, { radius = c.aura.radius })
	kit.after(c, 0, function()
		local dmg = kit.dps(c.rs) * c.aura.share
		for _, e in foes(at, c.aura.radius) do
			-- by how far they stand, so nobody shoots out the other side; a
			-- nest or a thief is hurt but stays put
			local d = ((pos(e) or at) - at).Magnitude
			kit.hurt(c.player, e, dmg, "aura", at, e:GetAttribute("Prop") and 0 or -math.min(35, d * 4))
		end
	end)
	return amount
end

-- (c.near is counted on the tick, so a hit costs nothing)
function HIT.swarm(c, _enemy, _hum, amount)
	return amount * (1 + c.aura.bonus * math.min(c.near, c.aura.count))
end

function HIT.duel(c, _enemy, _hum, amount)
	return c.near <= 1 and amount * (1 + c.aura.bonus) or amount
end

local function boosted(c, _enemy, _hum, amount): number
	return kit.now() < c.boostUntil and amount * (1 + c.aura.bonus) or amount
end
HIT.roll = boosted
HIT.wind = boosted

function HIT.tempo(c, _enemy, _hum, amount)
	if newSwing(c) then
		local now = kit.now()
		c.n = now - c.streakAt > c.aura.time and 0 or math.min(c.aura.count, c.n + 1)
		c.streakAt = now
	end
	return amount * (1 + c.aura.bonus * c.n)
end

function HIT.bulwark(c, _enemy, _hum, amount)
	if newSwing(c) then
		c.n += 1
		if c.n >= c.aura.count then
			c.n = 0
			kit.ward(c.player, c.aura.share, c.aura.time)
		end
	end
	return amount
end

function HIT.mana(c, _enemy, _hum, amount)
	if newSwing(c) then
		local rs = c.rs
		rs.Mana = math.min(rs.DerivedStats.MaxMana or 100, (rs.Mana or 0) + c.aura.mana)
	end
	return amount
end

function HIT.ricochet(c, enemy, _hum, amount)
	local at = pos(enemy)
	if not at or not newSwing(c) then return amount end
	c.n = math.min(c.aura.count, c.n + 1)
	if c.n < c.aura.count then return amount end
	-- nobody else about: it stays ready
	local other = nearest(at, c.aura.radius, enemy)
	local to = other and pos(other)
	if not to then return amount end
	c.n = 0
	kit.shoot(c, at, to - at, { damage = amount * c.aura.share, range = c.aura.radius + 4, pierce = 0, speed = 110, style = "orb", size = 0.7, skip = enemy })
	return amount
end

function HIT.wave(c, enemy, _hum, amount)
	if not newSwing(c) then return amount end
	c.n += 1
	local root = kit.rootOf(c.player)
	local at = pos(enemy)
	if c.n < c.aura.count or not root or not at then return amount end
	c.n = 0
	kit.shoot(c, root.Position, at - root.Position, { damage = amount * c.aura.share, range = c.aura.radius, pierce = 99, speed = 85, style = "disc", size = 1.5 })
	return amount
end

-- ===== on a kill =====
local KILL: { [string]: (any, Model) -> () } = {}

function KILL.mark(c, enemy)
	if enemy ~= c.marked then return end
	c.marked = nil
	local at = pos(enemy)
	local heir = at and nearest(at, c.aura.radius, enemy)
	if not heir or not at then return end
	c.marked = heir
	c.markUntil = kit.now() + c.aura.time
	show(c, "beam", at, { from = at, to = pos(heir) })
	show(c, "mark", at, { target = heir, time = c.aura.time })
end

function KILL.patch(c, enemy)
	local at = pos(enemy)
	if at then layZone(c, at, at) end
end

function KILL.corpse(c, enemy)
	local at = pos(enemy)
	if not at then return end
	show(c, "burst", at, { radius = c.aura.radius })
	kit.after(c, 0.1, function() blast(c, at, c.aura.radius, c.aura.share, enemy) end)
end

function KILL.bell(c)
	c.n += 1
	if c.n < c.aura.count then return end
	c.n = 0
	kit.after(c, 0.1, function()
		local root = kit.rootOf(c.player)
		if not root then return end
		show(c, "ring", root.Position, { radius = c.aura.radius })
		blast(c, root.Position, c.aura.radius, c.aura.share)
		for _, e in foes(root.Position, c.aura.radius) do kit.stun(e, c.aura.time) end
	end)
end

function KILL.clock(c)
	kit.shave(c.player, c.aura.time)
end

-- ===== on the tick =====
local TICK: { [string]: (any, BasePart, Humanoid) -> () } = {}

-- true when `every` has passed; whoever finds nobody to hit calls stayReady
local function due(c: any): boolean
	local now = kit.now()
	if now < c.readyAt then return false end
	c.readyAt = now + c.aura.every
	return true
end
local function stayReady(c: any)
	c.readyAt = 0
end

function TICK.ghost(c, root)
	if not due(c) then return end
	local list = foes(root.Position, c.aura.radius)
	if #list == 0 then return stayReady(c) end
	-- the nearest first
	local n = math.min(c.aura.count, #list)
	for _ = 1, n do
		local best, bestD = 1, math.huge
		for i, e in list do
			local p = pos(e)
			local d = p and (p - root.Position).Magnitude or math.huge
			if d < bestD then best, bestD = i, d end
		end
		local e = table.remove(list, best) :: Model
		show(c, "slash", pos(e) or root.Position)
		strike(c, e, c.aura.share)
	end
end

function TICK.lance(c, root)
	if not due(c) then return end
	local far, farD = nil, -1
	for _, e in foes(root.Position, c.aura.radius) do
		local p = pos(e)
		local d = p and (p - root.Position).Magnitude or -1
		if d > farD then far, farD = e, d end
	end
	if not far then return stayReady(c) end
	show(c, "beam", root.Position, { from = root.Position, to = pos(far) })
	strike(c, far, c.aura.share)
end

function TICK.arc(c, root)
	if not due(c) then return end
	local list = foes(root.Position, 32)
	local one, two, gap = nil, nil, c.aura.radius
	for i, e in list do
		local p = pos(e)
		for j = i + 1, #list do
			local q = pos(list[j])
			local d = p and q and (p - q).Magnitude or math.huge
			if d <= gap then one, two, gap = e, list[j], d end
		end
	end
	if not one or not two then return stayReady(c) end
	show(c, "beam", root.Position, { from = pos(one), to = pos(two), jagged = true })
	strike(c, one, c.aura.share, "chain")
	strike(c, two, c.aura.share, "chain")
end

function TICK.comet(c, root)
	if not due(c) then return end
	local list = foes(root.Position, c.aura.radius)
	if #list == 0 then return stayReady(c) end
	local e = list[math.random(1, #list)]
	local at = pos(e) or root.Position
	show(c, "comet", at, { time = 0.45, radius = 5 })
	kit.after(c, 0.45, function()
		-- on the foe wherever it has run to, and on any beside it
		local now = living(e) and pos(e) or at
		strike(c, e, c.aura.share)
		blast(c, now, 5, c.aura.share, e)
	end)
end

function TICK.venom(c)
	local now = kit.now()
	if now < c.burnAt then return end
	c.burnAt = now + 1
	for e, note in c.notes do
		if now <= note.untilT and living(e) then strike(c, e, c.aura.share * note.n, "poison") end
	end
end

function TICK.focus(c, root)
	if c.charged then return end
	local now = kit.now()
	if kit.moving(root) then
		c.stillAt = nil
	elseif not c.stillAt then
		c.stillAt = now
	elseif now - c.stillAt >= c.aura.every - 0.05 then -- (ticks aren't exact)
		c.charged = true
		show(c, "ring", root.Position, { radius = 4 })
	end
end

local function countNear(c: any, root: BasePart)
	local n = 0
	for _, e in kit.enemiesNear(root.Position, c.aura.radius) do
		if not e:GetAttribute("Prop") then n += 1 end
	end
	c.near = n
end
TICK.swarm = countNear
TICK.duel = countNear

function TICK.patch(c) burnZones(c) end
function TICK.trail(c) burnZones(c) end

-- kept on the run, not on the drawn weapon, so putting it away and drawing it
-- again doesn't bring the second wind back
local function secondWind(c: any, root: BasePart, hum: Humanoid)
	local now = kit.now()
	if hum.Health <= 0 or hum.Health >= hum.MaxHealth * c.aura.below or now < (c.rs.WindReadyAt or 0) then return end
	c.rs.WindReadyAt = now + c.aura.every
	c.boostUntil = now + c.aura.time
	kit.ward(c.player, c.aura.share, c.aura.time)
	show(c, "ring", root.Position, { radius = 9 })
end
TICK.wind = secondWind

-- ===== when hurt =====
local HURT: { [string]: (any, BasePart, Humanoid) -> () } = {}

function HURT.thorns(c, root)
	local now = kit.now()
	if now < c.readyAt then return end
	c.readyAt = now + c.aura.every
	show(c, "spikes", root.Position, { radius = c.aura.radius })
	kit.after(c, 0, function() blast(c, root.Position, c.aura.radius, c.aura.share) end)
end

function HURT.tempo(c)
	c.n = 0
	c.streakAt = 0
end

HURT.wind = secondWind

-- ===== on a roll =====
local ROLL: { [string]: (any, BasePart) -> () } = {}

function ROLL.roll(c, root)
	c.boostUntil = kit.now() + c.aura.time
	show(c, "ring", root.Position, { radius = 3 })
end

function ROLL.trail(c, root)
	local a = root.Position
	-- the roll is the client's to move, so see where it ended
	kit.after(c, 0.45, function()
		local b = root.Position
		local way = b - a
		-- (a door or a fall in between isn't a roll)
		if way.Magnitude > 30 then b = a end
		layZone(c, a, b)
	end)
end

AuraKinds.HIT = HIT
AuraKinds.KILL = KILL
AuraKinds.TICK = TICK
AuraKinds.HURT = HURT
AuraKinds.ROLL = ROLL
AuraKinds.living = living

return AuraKinds
