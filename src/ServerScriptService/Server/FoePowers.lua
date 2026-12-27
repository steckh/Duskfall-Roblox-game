--!strict
-- FoePowers
-- The moves and tricks of the five depths' own foes, beside EnemyMoves and by
-- the same rules: each one shows on the ground or in a wind-up before it lands,
-- so a hero who reads it can step out of the way, and a stun calls it off.
--
--   bomb        lights its fuse beside a hero and bursts, taking itself along
--   lob         throws something heavy onto a marked spot
--   burrow      digs under and comes up on a marked spot
--   erupt       the same, then spits a fan of bolts
--   guard       a shield that turns most of a blow from the front; its bash drops it
--   rally       a drum beat that hurries the foes around it
--   hook        a line that drags in whoever stands on it
--   ambush      sits as a chest until somebody comes close
--   mend        heals another foe while the link holds
--   thrust      a long marked stab
--   roll        rolls down a marked lane and once more off the wall
--   beam        a slow sweeping ray
--   combo       three marked swings
--   latch       jumps on a hero and drains them until they roll
--   mirror      two false copies that pay nothing and go when it goes
--   boulder     a stomp up close, a thrown rock from afar
--   stalk       hard to see until it pounces
--   barrier     a shell of ice that soaks hits until it breaks
--   breath      a marked cone of fire
--   onslaught   a charge from afar, two swings up close
--   shockwave   a wave that runs down a marked lane
--   lure        a light that draws heroes in, then a bite round itself
--   voltage     three strokes of lightning, each where a hero stands
--   surge       a broad wave of water that carries heroes along
--   plunge      a heavy marked jump that leaves brine where it lands
--   riftstrike  behind the hero in a blink, then three swings
--   trail, spores   patches on the ground, left behind while walking or at death
--
-- A room only opens once all its foes are dead, so whatever a move does to a
-- foe's body, settle() puts it right after the move, even after an error: on its
-- feet, above ground, loose, in sight and able to be hit.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Net = require(ReplicatedStorage.Shared.Net)
local Util = require(ReplicatedStorage.Shared.Util)

local FoePowers = {}
local services
local enemyService
local kit: any -- EnemyMoves' own helpers and moves, handed over in Init

-- seconds between two uses of a move
FoePowers.COOLDOWN = {
	bomb = 1.5, lob = 4.5, burrow = 7, erupt = 7, guard = 4, rally = 9, hook = 6, ambush = 4.5,
	mend = 8, thrust = 4, roll = 7, beam = 7, combo = 5, latch = 8, mirror = 12, boulder = 5,
	stalk = 6, barrier = 6, breath = 6, onslaught = 5.5, shockwave = 6, riftstrike = 6,
	lure = 8, voltage = 6, surge = 6, plunge = 7,
}
-- these open with their move instead of waiting a few seconds for the first:
-- most need some distance, which they only have on the way in
FoePowers.OPENS = {
	bomb = true, lob = true, burrow = true, hook = true, ambush = true, thrust = true,
	roll = true, latch = true, stalk = true, onslaught = true,
	lure = true, plunge = true, surge = true,
}

type Mind = { [string]: any }
-- what each foe with a trick is up to; gone with its body
local minds: { [Model]: Mind } = {}
-- the foe on each hero's back: one at a time
local held: { [Player]: Model } = {}

function FoePowers:Init(s, es, helpers)
	services = s
	enemyService = es
	kit = helpers
end

-- ===== helpers =============================================================

local FLAT = Vector3.new(1, 0, 1)
local UP2 = Vector3.new(0, 2, 0)

local function stunned(model: Model): boolean
	return os.clock() < ((model:GetAttribute("StunnedUntil") :: number?) or 0)
end

-- alive, and neither stunned nor waiting for a hero to pick a boon
local function able(model: Model, hum: Humanoid): boolean
	return kit.alive(model, hum) and not stunned(model)
end

-- the first floors give more time to step away
local function ease(model: Model): number
	local floor = (model:GetAttribute("Floor") :: number?) or 1
	return floor <= 3 and 1.3 or (floor <= 6 and 1.15 or 1)
end

-- wait `secs`, looking up ten times a second; false when the move is off
local function hold(model: Model, hum: Humanoid, secs: number): boolean
	local untilT = os.clock() + secs
	repeat
		if not able(model, hum) then return false end
		task.wait(math.clamp(untilT - os.clock(), 0, 0.1))
	until os.clock() >= untilT
	return able(model, hum)
end

-- the same, with the body's wind-up timed so that its strike lands at the end
local function tell(model: Model, hum: Humanoid, secs: number): boolean
	local lead = math.min(secs, GameConfig.FoeWindup((model:GetAttribute("Floor") :: number?) or 1))
	if not hold(model, hum, secs - lead) then return false end
	kit.attackSeq(model)
	return hold(model, hum, lead)
end

local function plant(root: BasePart, hum: Humanoid)
	hum:MoveTo(root.Position)
	hum.WalkSpeed = 0
end

-- the flat way from the foe to a hero, and how far that is
local function toward(root: BasePart, troot: BasePart): (Vector3, number)
	local d = (troot.Position - root.Position) * FLAT
	if d.Magnitude >= 0.1 then return d.Unit, d.Magnitude end
	local look = root.CFrame.LookVector * FLAT
	return look.Magnitude > 0.1 and look.Unit or Vector3.zAxis, 0
end

local function face(model: Model, root: BasePart, dir: Vector3)
	model:PivotTo(CFrame.lookAt(root.Position, root.Position + dir))
end

local function onGround(root: BasePart, def, at: Vector3): Vector3
	return Vector3.new(at.X, kit.groundY(root, def), at.Z)
end

local function warnRing(at: Vector3, radius: number, secs: number)
	kit.effect({ name = "SlamWarn", cframe = CFrame.new(at), radius = radius, time = secs })
end

local function warnLane(from: Vector3, to: Vector3, width: number, secs: number)
	kit.effect({ name = "LineWarn", cframe = CFrame.lookAt((from + to) / 2, to), length = (to - from).Magnitude, width = width, time = secs })
end

-- the blow a ring warned of
local function land(at: Vector3, radius: number, damage: number)
	kit.effect({ name = "SlamImpact", cframe = CFrame.new(at), radius = radius })
	kit.hitPlayersNear(at + UP2, radius, damage, at)
end

-- the heroes on a strip `width` wide that runs from `from` along the flat `dir`
local function onStrip(from: Vector3, dir: Vector3, length: number, width: number, fn: (Player, number) -> ())
	for _, player in Players:GetPlayers() do
		local proot = Util.getRoot(player.Character)
		if not proot then continue end
		local rel = proot.Position - from
		local along = rel.X * dir.X + rel.Z * dir.Z
		local side = math.abs(rel.X * dir.Z - rel.Z * dir.X)
		if along >= -1 and along <= length and side <= width / 2 and math.abs(rel.Y) < 9 then fn(player, along) end
	end
end

local function hurt(player: Player, amount: number, from: Vector3): boolean
	return services.CombatService:ApplyDamageToPlayer(player, amount, from) == true
end

-- a foe that hides goes without its name tag as well
local function named(model: Model, hum: Humanoid, on: boolean)
	hum.DisplayDistanceType = on and Enum.HumanoidDisplayDistanceType.Viewer or Enum.HumanoidDisplayDistanceType.None
	local body = model.PrimaryPart
	local plate = body and body:FindFirstChild("EliteTag") :: BillboardGui?
	if plate then plate.Enabled = on end
end

-- marks the client reads (EnemyAnimator, FoeEffects) that only last for a move
local MARKS = { "Buried", "Rolling", "Latched", "Beaming", "Mending", "Fuse", "Fading" }

-- whatever a move did, the foe stands, walks, shows and can be hit again
local function settle(model: Model, def, root: BasePart, hum: Humanoid)
	for player, foe in held do
		if foe == model then held[player] = nil end
	end
	local mind = minds[model]
	if mind then
		if model:GetAttribute("Buried") and mind.surface then model:PivotTo(mind.surface) end
		mind.buried = 0
	end
	for _, mark in MARKS do
		if model:GetAttribute(mark) ~= nil then model:SetAttribute(mark, nil) end
	end
	-- (a dead one lies still for its collapse)
	if not model.Parent or model:GetAttribute("Dead") then return end
	if def.Behavior == "guard" then model:SetAttribute("Guard", true) end
	named(model, hum, not model:GetAttribute("Hiding"))
	root.Anchored = false
	root.CanCollide = true
	hum.WalkSpeed = def.MoveSpeed * ((model:GetAttribute("SpeedMult") :: number?) or 1)
		* (1 - ((model:GetAttribute("Slowed") :: number?) or 0))
end

-- ===== patches on the ground ===============================================
-- Poison, spores, frost and fire. Only a row here: clients draw them (effect
-- "Patch"). One loop looks at all of them twice a second while there are any.

type Patch = { at: Vector3, radius: number, armed: number, ends: number, hurt: number, chill: { number }?,
	run: number?, floor: number, room: number? }
local patches: { Patch } = {}
local patching = false
local PATCH_TICK = 0.5
local PATCHES = 16      -- in one room at most
local LOOSE_PATCHES = 9 -- of those, how many foes may leave by walking

local function patchTick()
	local now = os.clock()
	for i = #patches, 1, -1 do
		if now >= patches[i].ends then table.remove(patches, i) end
	end
	if #patches == 0 then return end
	for _, player in Players:GetPlayers() do
		local rs = services.RunManager:GetRunState(player)
		local proot = Util.getRoot(player.Character)
		if not rs or not rs.Alive or rs.Downed or not proot then continue end
		local run = services.RunManager:RunId(player)
		local away = services.CampRaids:Active(player)
		-- standing in several is no worse than standing in the worst of them
		local worst: Patch? = nil
		for _, q in patches do
			-- (on a raid the guards are of the camp's floor, not the hero's)
			if q.run == run and (q.floor == rs.Floor or away) and now >= q.armed
				and Util.flatDistance(q.at, proot.Position) <= q.radius and math.abs(q.at.Y - proot.Position.Y) < 8
				and (not worst or q.hurt > worst.hurt) then
				worst = q
			end
		end
		if worst and not enemyService:IsOwnerFrozen(run) and hurt(player, worst.hurt, worst.at) and worst.chill then
			services.RunManager:Chill(player, worst.chill[1], worst.chill[2])
		end
	end
end

-- leave one at `at`; def.Trick says what kind. It does nothing for the first
-- `arm` seconds, while the client draws it in. `loose` for one left by walking.
local function leavePatch(model: Model, def, at: Vector3, arm: number, loose: boolean?)
	local T = def.Trick
	local run, room = model:GetAttribute("RunOwnerUserId") :: number?, model:GetAttribute("RoomId") :: number?
	local n = 0
	for _, q in patches do
		if q.run == run and q.room == room then n += 1 end
	end
	if n >= (loose and LOOSE_PATCHES or PATCHES) then return end
	local now = os.clock()
	local life = arm + T.life
	-- (a bomb's own radius is that of its blast)
	local radius = T.patchRadius or T.radius
	table.insert(patches, {
		at = at, radius = radius, armed = now + arm, ends = now + life, chill = T.chill,
		hurt = ((model:GetAttribute("Damage") :: number?) or def.Damage) * T.hurt,
		run = run, floor = (model:GetAttribute("Floor") :: number?) or 1, room = room,
	})
	kit.effect({ name = "Patch", cframe = CFrame.new(at), radius = radius, arm = arm, time = life, kind = T.patch })
	if patching then return end
	patching = true
	task.spawn(function()
		while #patches > 0 do
			task.wait(PATCH_TICK)
			local ok, err = pcall(patchTick)
			if not ok then warn("[FoePowers] patches: " .. tostring(err)) end
		end
		patching = false
	end)
end

-- patches lying about, and foes remembered (tests)
function FoePowers.counts(): (number, number)
	local n = 0
	for _ in minds do n += 1 end
	return #patches, n
end

-- ===== the moves ===========================================================
-- Each returns true when it used the foe's turn, false before it did anything.

type Move = (Model, any, BasePart, Humanoid, number, BasePart, number) -> boolean
local Moves: { [string]: Move } = {}

-- a marked ring, then the blow; returns whether it was struck
local function strikeAt(model: Model, hum: Humanoid, at: Vector3, radius: number, secs: number, damage: number): boolean
	warnRing(at, radius, secs)
	if not tell(model, hum, secs) then return false end
	land(at, radius, damage)
	return true
end

function Moves.bomb(model, def, root, hum, damage, troot, dist)
	local T = def.Trick or {}
	if dist > 8 then return false end
	local radius = T.radius or 9
	plant(root, hum)
	model:SetAttribute("Fuse", true)
	local at = onGround(root, def, root.Position)
	local secs = 0.95 * ease(model)
	warnRing(at, radius, secs)
	-- stunned or killed in time, it never goes off
	if not hold(model, hum, secs) then return true end
	kit.effect({ name = "Explosion", cframe = CFrame.new(at + UP2) })
	land(at, radius, damage * 1.4)
	-- its friends should have stood back
	for _, other in enemyService:GetEnemiesNear(root.Position, radius) do
		if other ~= model and not other:GetAttribute("Prop") then
			services.CombatService:ApplyDamageToEnemy(other, damage * 2, {})
		end
	end
	hum.Health = 0
	return true
end

-- something heavy, thrown so that it lands on `spot` in `secs`. It lands even if
-- the thrower dies meanwhile: it is in the air, and its mark is on the ground.
local function throwAt(model: Model, def, root: BasePart, damage: number, spot: Vector3, radius: number, secs: number)
	local T = def.Trick or {}
	warnRing(spot, radius, secs)
	kit.effect({ name = "Lob", cframe = CFrame.new(root.Position + Vector3.new(0, def.Size.Y * 0.4, 0)), goal = spot,
		time = secs, size = radius * 0.45, look = T.look or "rock" })
	local run = model:GetAttribute("RunOwnerUserId") :: number?
	task.delay(secs, function()
		if enemyService:IsOwnerFrozen(run) then return end
		land(spot, radius, damage)
		if T.patch and model.Parent then leavePatch(model, def, spot, 0.4) end
	end)
end

function Moves.lob(model, def, root, hum, damage, troot, dist)
	local T = def.Trick or {}
	if dist < 8 or dist > 42 then return false end
	plant(root, hum)
	face(model, root, (toward(root, troot)))
	if not tell(model, hum, 0.5) or not troot.Parent then return true end
	local secs = 1.1 * ease(model)
	for i = 1, T.count or 1 do
		local at = troot.Position
		-- the first where the hero stands, any other where they might step to
		if i > 1 then
			local a = math.random() * math.pi * 2
			at += Vector3.new(math.cos(a) * 9, 0, math.sin(a) * 9)
		end
		local spot = kit.clearTo(root.Position, Vector3.new(at.X, root.Position.Y, at.Z), 2)
		throwAt(model, def, root, damage * 1.1, onGround(root, def, spot), T.radius or 6.5, secs + (i - 1) * 0.25)
	end
	hold(model, hum, 0.6)
	return true
end

function Moves.boulder(model, def, root, hum, damage, troot, dist)
	if kit.moves.stomp(model, def, root, hum, damage, troot, dist) then return true end
	return dist >= 12 and Moves.lob(model, def, root, hum, damage, troot, dist)
end

-- Under the ground and up on a marked spot. The body really goes down, so it
-- needs nothing from the client, and it comes up again whatever happens: every
-- wait in here runs its course, frozen or not. Returns whether it struck.
local function dig(model: Model, def, root: BasePart, hum: Humanoid, damage: number, troot: BasePart): boolean
	plant(root, hum)
	kit.effect({ name = "Burrow", cframe = CFrame.new(onGround(root, def, root.Position)), radius = def.Size.X, time = 0.5 })
	if not tell(model, hum, 0.55 * ease(model)) then return false end
	local mind = minds[model]
	local from = root.Position
	mind.surface = model:GetPivot()
	mind.buried = os.clock() + 4 -- it can be hit again after this at the latest
	named(model, hum, false)
	model:SetAttribute("Buried", true)
	root.Anchored = true
	model:PivotTo(mind.surface - Vector3.new(0, def.Size.Y + 2, 0))
	task.wait(0.5)
	if not model.Parent or hum.Health <= 0 then return false end
	-- up where the hero is now, or before the wall between them
	local want = troot.Parent and Vector3.new(troot.Position.X, from.Y, troot.Position.Z) or from
	local spot: Vector3 = kit.clearTo(from, want, def.Size.X / 2 + 1.5)
	if not kit.hasFloor(spot, def.Size.Y / 2) then spot = from end
	local floorY = from.Y - def.Size.Y / 2
	local ground = Vector3.new(spot.X, floorY, spot.Z)
	local radius = def.Size.X / 2 + 5
	local secs = 0.9 * ease(model)
	kit.effect({ name = "Burrow", cframe = CFrame.new(from.X, floorY, from.Z), goal = ground, radius = def.Size.X, time = secs })
	warnRing(ground, radius, secs)
	task.wait(secs)
	if not model.Parent or hum.Health <= 0 then return false end
	local look = troot.Parent and (troot.Position - spot) * FLAT or Vector3.zero
	mind.surface = look.Magnitude > 0.5 and CFrame.lookAt(spot, spot + look) or CFrame.new(spot)
	model:PivotTo(mind.surface)
	mind.buried = 0
	model:SetAttribute("Buried", nil)
	named(model, hum, true)
	root.Anchored = false
	if not able(model, hum) then return false end
	land(ground, radius, damage * 1.2)
	return true
end

function Moves.burrow(model, def, root, hum, damage, troot, dist)
	if dist < 7 or dist > 45 then return false end
	if dig(model, def, root, hum, damage, troot) then hold(model, hum, 0.5) end
	return true
end

function Moves.erupt(model, def, root, hum, damage, troot, dist)
	if dist > 45 then return false end
	if not dig(model, def, root, hum, damage, troot) or not hold(model, hum, 0.3) or not troot.Parent then return true end
	kit.moves.fan(model, def, root, hum, damage, troot, 0)
	hold(model, hum, 0.4)
	return true
end

function Moves.guard(model, def, root, hum, damage, troot, dist)
	if dist > def.AttackRange + 5 then return false end
	plant(root, hum)
	local dir = toward(root, troot)
	face(model, root, dir)
	-- the shield is down from the wind-up until it has gathered itself again
	model:SetAttribute("Guard", false)
	strikeAt(model, hum, onGround(root, def, root.Position + dir * (def.Size.Z / 2 + 3.5)), 6, 0.75 * ease(model), damage * 1.2)
	hold(model, hum, 1)
	return true
end

local DRUM = Color3.fromRGB(255, 120, 60)
function Moves.rally(model, def, root, hum, damage, troot, dist)
	local band = {}
	local now = os.clock()
	for _, e in enemyService:GetEnemiesNear(root.Position, 28) do
		if e ~= model and e:GetAttribute("RoomId") == model:GetAttribute("RoomId")
			and not e:GetAttribute("IsBoss") and not e:GetAttribute("Prop")
			and ((e:GetAttribute("RalliedUntil") :: number?) or 0) < now + 1 then
			table.insert(band, e)
		end
	end
	if #band == 0 then return false end -- nobody to drum for
	plant(root, hum)
	for _ = 1, 2 do
		kit.effect({ name = "Pulse", cframe = CFrame.new(root.Position), radius = 9, color = DRUM })
		if not tell(model, hum, 0.5 * ease(model)) then return true end
	end
	kit.effect({ name = "Pulse", cframe = CFrame.new(root.Position), radius = 28, color = DRUM })
	for _, e in band do
		local eroot = e.PrimaryPart
		if e.Parent and eroot and not e:GetAttribute("Dead") then
			-- (it wears off by itself: EnemyService compares the time)
			e:SetAttribute("RalliedUntil", os.clock() + 6)
			kit.effect({ name = "Status", cframe = eroot.CFrame, target = e, kind = "rally", time = 4 })
		end
	end
	return true
end

function Moves.hook(model, def, root, hum, damage, troot, dist)
	if dist < 9 or dist > 27 then return false end
	local dir = toward(root, troot)
	local from = root.Position
	local to: Vector3 = kit.clearTo(from, from + dir * 30, 1)
	local length = (to - from).Magnitude
	if length < 8 then return false end
	plant(root, hum)
	face(model, root, dir)
	local secs = 0.8 * ease(model)
	warnLane(onGround(root, def, from), onGround(root, def, to), 4, secs)
	if not tell(model, hum, secs) then return true end
	kit.effect({ name = "Lash", cframe = CFrame.lookAt(from, to), length = length, width = 1, time = 0.35, color = def.Color })
	local best: Player?, bestAlong = nil, math.huge
	onStrip(from, dir, length, 5, function(player, along)
		if along < bestAlong then best, bestAlong = player, along end
	end)
	if best and hurt(best, damage * 0.6, from) then
		-- a hero moves their own body, so it is their client that is pulled
		local spot = from + dir * math.min(bestAlong, def.Size.Z / 2 + 4)
		Net:Get(Net.Names.PlayEffect):FireClient(best, { name = "Drag", cframe = CFrame.new(spot), time = 0.35 })
	end
	hold(model, hum, 0.5)
	return true
end

-- a marked jump at a hero; where it came down, or nil when it was called off
local function pounce(model: Model, def, root: BasePart, hum: Humanoid, troot: BasePart, radius: number, secs: number): Vector3?
	local goal: Vector3 = kit.clearTo(root.Position, Vector3.new(troot.Position.X, root.Position.Y, troot.Position.Z), def.Size.X / 2 + 1)
	local ground = onGround(root, def, goal)
	plant(root, hum)
	warnRing(ground, radius, secs)
	if not tell(model, hum, secs - 0.35) then return nil end
	kit.glide(model, root, goal, 0.35, 6)
	if not able(model, hum) then return nil end
	return ground
end

function Moves.ambush(model, def, root, hum, damage, troot, dist)
	if dist < 6 or dist > 24 then return false end
	local radius = def.Size.X / 2 + 4
	local at = pounce(model, def, root, hum, troot, radius, 0.8 * ease(model))
	if at then
		land(at, radius, damage * 1.25)
		hold(model, hum, 0.5)
	end
	return true
end

local HEAL = Color3.fromRGB(120, 230, 130)
function Moves.mend(model, def, root, hum, damage, troot, dist)
	local best: Model?, worst = nil, 0.8 -- of their health: a scratch isn't worth it
	for _, e in enemyService:GetEnemiesNear(root.Position, 40) do
		local h = e:FindFirstChildOfClass("Humanoid")
		local eroot = e.PrimaryPart
		if e == model or not h or not eroot or e:GetAttribute("Prop") or e:GetAttribute("IsBoss")
			or e:GetAttribute("RoomId") ~= model:GetAttribute("RoomId") then continue end
		local frac = h.Health / h.MaxHealth
		if frac < worst and enemyService:HasLineOfSight(root.Position, eroot.Position) then best, worst = e, frac end
	end
	if not best then return false end
	local foe = best :: Model
	plant(root, hum)
	kit.attackSeq(model)
	model:SetAttribute("Mending", true) -- the client drops the link when this goes
	local secs = 1.4 * ease(model)
	kit.effect({ name = "Mend", cframe = root.CFrame, foe = model, target = foe, time = secs })
	if not hold(model, hum, secs) then return true end
	local h = foe:FindFirstChildOfClass("Humanoid")
	local at = foe.PrimaryPart
	if foe.Parent and at and h and h.Health > 0 then
		h.Health = math.min(h.MaxHealth, h.Health + h.MaxHealth * 0.25)
		kit.effect({ name = "Pulse", cframe = at.CFrame, radius = 6, color = HEAL })
	end
	return true
end

function Moves.thrust(model, def, root, hum, damage, troot, dist)
	if dist > 17 then return false end
	local dir = toward(root, troot)
	local from = root.Position
	local to: Vector3 = kit.clearTo(from, from + dir * 19, 0.5)
	local length = (to - from).Magnitude
	if length < 3 then return false end
	plant(root, hum)
	face(model, root, dir)
	local secs = 0.7 * ease(model)
	warnLane(onGround(root, def, from), onGround(root, def, to), 4.5, secs)
	if not tell(model, hum, secs) then return true end
	kit.effect({ name = "Lash", cframe = CFrame.lookAt(from, to), length = length, width = 1.6, time = 0.2, color = Color3.fromRGB(240, 232, 210) })
	onStrip(from, dir, length, 5, function(player) hurt(player, damage * 1.25, from) end)
	hold(model, hum, 0.6)
	return true
end

function Moves.roll(model, def, root, hum, damage, troot, dist)
	if dist < 8 or dist > 40 then return false end
	local dir = toward(root, troot)
	local from = root.Position
	local reach = 38
	local margin = def.Size.X / 2 + 1
	local first: Vector3 = kit.clearTo(from, from + dir * reach, margin)
	local length = (first - from).Magnitude
	if length < 7 then return false end
	local legs = { first }
	if length < reach - 1 then
		-- there is a wall: off it at the angle it came in at
		local hit = kit.cast(from, dir * (reach + margin))
		local n = hit and hit.Normal * FLAT or Vector3.zero
		if n.Magnitude > 0.1 then
			n = n.Unit
			local back = dir - n * (2 * dir:Dot(n))
			local second: Vector3 = kit.clearTo(first, first + back * math.max(14, reach - length), margin)
			if (second - first).Magnitude > 4 then table.insert(legs, second) end
		end
	end
	plant(root, hum)
	face(model, root, dir)
	model:SetAttribute("Rolling", true)
	local secs = 0.85 * ease(model)
	local at = from
	for i, to in legs do
		warnLane(onGround(root, def, at), onGround(root, def, to), def.Size.X + 2, secs + (i - 1) * 0.4)
		at = to
	end
	if not hold(model, hum, secs) then return true end
	local hit = {}
	for _, to in legs do
		if not able(model, hum) then break end
		kit.glide(model, root, to, math.max(0.05, (to - root.Position).Magnitude / 48), 0, function(pos)
			kit.hitPlayersNear(pos, def.Size.X / 2 + 1, damage * 1.3, pos, hit)
		end)
	end
	if not model.Parent then return true end
	model:SetAttribute("Rolling", nil)
	-- dizzy: the moment to hit it
	plant(root, hum)
	hold(model, hum, 1)
	return true
end

function Moves.beam(model, def, root, hum, damage, troot, dist)
	if dist > 38 then return false end
	plant(root, hum)
	local dir = toward(root, troot)
	face(model, root, dir)
	local eye = root.Position
	local side = math.random() < 0.5 and 1 or -1
	local span = math.rad(75) * side
	local start = math.atan2(dir.Z, dir.X) - span * 0.55 -- it starts beside the hero and comes to them
	local length, secs, warnFor = 40, 2.2, 0.9 * ease(model)
	model:SetAttribute("Beaming", true) -- the client drops the ray when this goes
	kit.effect({ name = "Beam", cframe = CFrame.new(eye), start = start, span = span, length = length,
		warn = warnFor, time = secs, foe = model, color = def.Color })
	if not hold(model, hum, warnFor) then return true end
	kit.attackSeq(model)
	local struck: { [Player]: number } = {}
	local t0 = os.clock()
	while os.clock() - t0 < secs do
		task.wait(0.1)
		if not able(model, hum) then return true end
		local now = os.clock()
		local a = start + span * math.min(1, (now - t0) / secs)
		local ray = Vector3.new(math.cos(a), 0, math.sin(a))
		local wall = kit.cast(eye, ray * length)
		onStrip(eye, ray, wall and wall.Distance or length, 3.4, function(player)
			if now - (struck[player] or 0) < 0.7 then return end
			struck[player] = now
			hurt(player, damage * 0.7, eye)
		end)
	end
	model:SetAttribute("Beaming", nil)
	hold(model, hum, 0.4)
	return true
end

-- `count` swings in a row, each marked, each a step nearer
local function swings(model: Model, def, root: BasePart, hum: Humanoid, damage: number, troot: BasePart, count: number)
	for i = 1, count do
		if not able(model, hum) or not troot.Parent then return end
		local dir, dist = toward(root, troot)
		local reach = def.Size.Z / 2 + 3.5
		plant(root, hum)
		face(model, root, dir)
		if dist > reach + 1 then
			local to: Vector3 = kit.clearTo(root.Position, root.Position + dir * math.min(6, dist - reach), def.Size.X / 2 + 1)
			if (to - root.Position).Magnitude > 1 then kit.glide(model, root, to, 0.18, 0) end
		end
		if not strikeAt(model, hum, onGround(root, def, root.Position + dir * reach), 6, (i == 1 and 0.7 or 0.5) * ease(model), damage) then return end
	end
end

function Moves.combo(model, def, root, hum, damage, troot, dist)
	if dist > 14 then return false end
	swings(model, def, root, hum, damage * 0.8, troot, 3)
	hold(model, hum, 0.8)
	return true
end

function Moves.onslaught(model, def, root, hum, damage, troot, dist)
	if kit.moves.charge(model, def, root, hum, damage, troot, dist) then return true end
	if dist > 13 then return false end
	swings(model, def, root, hum, damage, troot, 2)
	hold(model, hum, 0.6)
	return true
end

function Moves.riftstrike(model, def, root, hum, damage, troot, dist)
	if dist > 42 then return false end
	if dist > 9 then
		model:SetAttribute("Fading", true)
		if not hold(model, hum, 0.3) or not troot.Parent then return true end
		kit.blinkNear(model, def, root, troot, 8, true)
		model:SetAttribute("Fading", nil)
	end
	swings(model, def, root, hum, damage * 0.75, troot, 3)
	hold(model, hum, 0.7)
	return true
end

-- jumps on a hero's back; a roll throws it off, and it lets go by itself
local LATCH_TIME = 3
function Moves.latch(model, def, root, hum, damage, troot, dist)
	if dist < 6 or dist > 22 then return false end
	local at = pounce(model, def, root, hum, troot, 5, 0.8 * ease(model))
	if not at then return true end
	local prey: Player? = nil
	for _, player in Players:GetPlayers() do
		local proot = Util.getRoot(player.Character)
		if proot and not held[player] and Util.flatDistance(proot.Position, at) <= 5 and math.abs(proot.Position.Y - at.Y) < 9
			and hurt(player, damage * 0.5, at) then
			prey = player
			break
		end
	end
	if not prey then
		kit.effect({ name = "SlamImpact", cframe = CFrame.new(at), radius = 3 })
		hold(model, hum, 0.7)
		return true
	end
	local player = prey :: Player
	local restY = root.Position.Y
	local t0 = os.clock()
	local bite = t0 + 0.5
	held[player] = model
	model:SetAttribute("Latched", player.UserId) -- the client holds the body to the hero's back
	root.Anchored = true
	root.CanCollide = false -- or it would push the hero along
	local last = root.Position
	Net:Get(Net.Names.CombatFeedback):FireClient(player, { kind = "ward", text = "ROLL TO SHAKE IT OFF", position = last })
	while os.clock() - t0 < LATCH_TIME do
		task.wait(0.1)
		local rs = services.RunManager:GetRunState(player)
		local proot = Util.getRoot(player.Character)
		if not able(model, hum) or not rs or not rs.Alive or rs.Downed or not proot
			or services.CombatService:LastRoll(player) > t0 or (proot.Position - last).Magnitude > 30 then break end
		last = proot.Position
		model:PivotTo(proot.CFrame * CFrame.new(0, 0.4, 1.4))
		if os.clock() >= bite then
			bite += 0.5
			if hurt(player, damage * 0.3, last) and hum.Health > 0 then
				hum.Health = math.min(hum.MaxHealth, hum.Health + hum.MaxHealth * 0.04)
			end
		end
	end
	held[player] = nil
	if not model.Parent or model:GetAttribute("Dead") then return true end
	model:SetAttribute("Latched", nil)
	-- it drops a few steps away and needs a moment
	local flat = Vector3.new(last.X, restY, last.Z)
	local a = math.random() * math.pi * 2
	local spot: Vector3 = kit.clearTo(flat, flat + Vector3.new(math.cos(a) * 8, 0, math.sin(a) * 8), 2)
	model:PivotTo(CFrame.new(spot))
	root.CanCollide = true
	root.Anchored = false
	hold(model, hum, 1.1)
	return true
end

function Moves.mirror(model, def, root, hum, damage, troot, dist)
	if dist > 45 or kit.minionsAlive(model) > 0 then return false end
	plant(root, hum)
	kit.attackSeq(model)
	model:SetAttribute("Fading", true)
	if not hold(model, hum, 0.5) or not troot.Parent then return true end
	local from = root.Position
	-- it steps aside first, so nobody can tell which one stood there
	kit.blinkNear(model, def, root, troot, 14)
	model:SetAttribute("Fading", nil)
	local gy = kit.groundY(root, def)
	for i = 1, 2 do
		if not model.Parent or hum.Health <= 0 then break end
		local a = math.random() * math.pi * 2
		local spot: Vector3 = kit.clearTo(from, from + Vector3.new(math.cos(a) * 5 * i, 0, math.sin(a) * 5 * i), 2)
		local copy = enemyService:SpawnMinion(model, "MirrorImage", Vector3.new(spot.X, gy, spot.Z))
		if copy then
			copy:SetAttribute("Copy", true)
			copy:SetAttribute("Brood", true) -- no pay and no kill, like a nest's foes
		end
	end
	return true
end

-- a stalker shows itself for at least `secs`
local function reveal(model: Model, hum: Humanoid, secs: number)
	local mind = minds[model]
	if mind then mind.shownUntil = math.max(mind.shownUntil, os.clock() + secs) end
	if model:GetAttribute("Veiled") then
		model:SetAttribute("Veiled", nil)
		named(model, hum, true)
	end
end

function Moves.stalk(model, def, root, hum, damage, troot, dist)
	if dist < 7 or dist > 24 then return false end
	reveal(model, hum, 5)
	local radius = def.Size.X / 2 + 4.5
	local at = pounce(model, def, root, hum, troot, radius, 0.85)
	if at then
		land(at, radius, damage * 1.3)
		hold(model, hum, 0.6)
	end
	return true
end

local ICE = Color3.fromRGB(176, 226, 255)
-- a shell worth `share` of the foe's health
local function raiseIce(model: Model, def, root: BasePart, hum: Humanoid, share: number)
	local mind = minds[model]
	if mind.shell then mind.shell:Destroy() end
	local shell = Instance.new("Part")
	shell.Name = "IceShell"
	shell.Size = def.Size * 1.3
	shell.Color = ICE
	shell.Material = Enum.Material.Ice
	shell.Transparency = 0.5
	shell.CanCollide = false
	shell.CanQuery = false
	shell.CanTouch = false
	shell.CastShadow = false
	shell.Massless = true
	shell.CFrame = root.CFrame
	local round = Instance.new("SpecialMesh")
	round.MeshType = Enum.MeshType.Sphere
	round.Parent = shell
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = root
	weld.Part1 = shell
	weld.Parent = shell
	shell.Parent = model
	mind.shell = shell
	mind.iceFull = hum.MaxHealth * share
	mind.ice = mind.iceFull
end

function Moves.barrier(model, def, root, hum, damage, troot, dist)
	local mind = minds[model]
	if mind.ice > 0 or os.clock() < mind.iceAt then
		return kit.moves.stomp(model, def, root, hum, damage, troot, dist)
	end
	plant(root, hum)
	kit.effect({ name = "Summon", cframe = CFrame.new(onGround(root, def, root.Position)), color = ICE })
	if not tell(model, hum, 1.4) then return true end -- a stun keeps it bare
	raiseIce(model, def, root, hum, 0.3)
	return true
end

function Moves.breath(model, def, root, hum, damage, troot, dist)
	local radius, half = 20, math.rad(30)
	if dist > radius - 3 then return false end
	plant(root, hum)
	local dir = toward(root, troot)
	face(model, root, dir)
	local from = root.Position
	local ground = onGround(root, def, from)
	local at = CFrame.lookAt(ground, ground + dir)
	local secs = 0.9 * ease(model)
	kit.effect({ name = "ConeWarn", cframe = at, radius = radius, half = half, time = secs })
	if not tell(model, hum, secs) then return true end
	kit.effect({ name = "Breath", cframe = at + Vector3.new(0, def.Size.Y * 0.6, 0), radius = radius, half = half, time = 1 })
	for _ = 1, 3 do
		for _, player in Players:GetPlayers() do
			local proot = Util.getRoot(player.Character)
			if not proot or math.abs(proot.Position.Y - from.Y) > 9 then continue end
			local d = (proot.Position - from) * FLAT
			if d.Magnitude <= radius and (d.Magnitude < 3 or d.Unit:Dot(dir) >= math.cos(half))
				and enemyService:HasLineOfSight(from, proot.Position) then
				hurt(player, damage * 0.5, from)
			end
		end
		if not hold(model, hum, 0.35) then return true end
	end
	hold(model, hum, 0.4)
	return true
end

-- a wave down a marked lane. `T`: width, speed, look ("water" or rock) and how
-- far it carries whoever it hits
local function wave(model: Model, def, root: BasePart, hum: Humanoid, damage: number, troot: BasePart, dist: number, T: any): boolean
	if dist > 38 then return false end
	local dir = toward(root, troot)
	local from = root.Position
	local to: Vector3 = kit.clearTo(from, from + dir * 42, 0.5)
	local length = (to - from).Magnitude
	if length < 6 then return false end
	plant(root, hum)
	face(model, root, dir)
	local secs, width, speed = 1.05 * ease(model), T.width or 7, T.speed or 48
	local ground = onGround(root, def, from)
	warnLane(ground, onGround(root, def, to), width, secs)
	if not tell(model, hum, secs) then return true end
	kit.effect({ name = "Wave", cframe = CFrame.lookAt(ground, ground + dir), length = length, width = width, time = length / speed, look = T.look })
	local struck: { [Player]: boolean } = {}
	local t0 = os.clock()
	local front = 0
	repeat
		local behind = front - 5
		front = (os.clock() - t0) * speed + 3
		onStrip(from, dir, length, width + 1, function(player, along)
			if struck[player] or along < behind or along > front then return end
			struck[player] = true
			if hurt(player, damage * 1.3, from) and T.carry then
				Net:Get(Net.Names.PlayEffect):FireClient(player, { name = "Drag", cframe = CFrame.new(from + dir * (along + T.carry)), time = 0.45 })
			end
		end)
		task.wait(0.1)
	until front >= length or not kit.alive(model, hum)
	hold(model, hum, 0.7)
	return true
end

function Moves.shockwave(model, def, root, hum, damage, troot, dist)
	return wave(model, def, root, hum, damage, troot, dist, {})
end

function Moves.surge(model, def, root, hum, damage, troot, dist)
	return wave(model, def, root, hum, damage, troot, dist, { width = 13, speed = 34, look = "water", carry = 10 })
end

-- Its light flares and heroes nearby feel it pull. The pull is slower than any
-- hero walks: turning away is enough.
function Moves.lure(model, def, root, hum, damage, troot, dist)
	if dist > 24 then return false end
	plant(root, hum)
	face(model, root, (toward(root, troot)))
	local at, radius, secs = onGround(root, def, root.Position), 8, 1.7 * ease(model)
	kit.effect({ name = "Lure", cframe = CFrame.new(root.Position + Vector3.new(0, def.Size.Y * 0.6, 0)), foe = model, radius = 26, time = secs, color = def.Color })
	for _, player in services.RunManager:MembersOf(model:GetAttribute("RunOwnerUserId")) do
		local proot = Util.getRoot(player.Character)
		if proot and Util.flatDistance(proot.Position, root.Position) <= 26 then
			Net:Get(Net.Names.PlayEffect):FireClient(player, { name = "Pull", cframe = CFrame.new(at), foe = model, time = secs, speed = 10 })
		end
	end
	if not strikeAt(model, hum, at, radius, secs, damage * 1.5) then return true end
	hold(model, hum, 0.8)
	return true
end

function Moves.voltage(model, def, root, hum, damage, troot, dist)
	if dist > 32 then return false end
	plant(root, hum)
	face(model, root, (toward(root, troot)))
	if not tell(model, hum, 0.5) then return true end
	local run = model:GetAttribute("RunOwnerUserId") :: number?
	for _ = 1, 3 do
		if not able(model, hum) or not troot.Parent then return true end
		local spot = onGround(root, def, kit.clearTo(root.Position, Vector3.new(troot.Position.X, root.Position.Y, troot.Position.Z), 1))
		local secs = 0.8 * ease(model)
		warnRing(spot, 5.5, secs)
		task.delay(secs, function()
			if not model.Parent or hum.Health <= 0 or enemyService:IsOwnerFrozen(run) then return end
			kit.effect({ name = "Lightning", cframe = CFrame.new(spot + UP2) })
			kit.hitPlayersNear(spot + UP2, 5.5, damage, spot)
		end)
		if not hold(model, hum, 0.55) then return true end
	end
	hold(model, hum, 0.6)
	return true
end

function Moves.plunge(model, def, root, hum, damage, troot, dist)
	local T = def.Trick
	if dist < 7 or dist > 34 then return false end
	local ground = pounce(model, def, root, hum, troot, T.radius, 1.25 * ease(model))
	if not ground then return true end
	land(ground, T.radius, damage * 1.4)
	kit.effect({ name = "Splash", cframe = CFrame.new(ground), radius = T.radius })
	leavePatch(model, def, ground, 0.5)
	hold(model, hum, 0.9)
	return true
end

-- the same moves, made safe: an error only costs the foe its turn
FoePowers.Moves = {} :: { [string]: Move }
for kind, fn in Moves do
	FoePowers.Moves[kind] = function(model, def, root, hum, damage, troot, dist): boolean
		local ok, used = pcall(fn, model, def, root, hum, damage, troot, dist)
		if not ok then warn(("[FoePowers] %s: %s"):format(kind, tostring(used))) end
		if not ok or used then settle(model, def, root, hum) end
		return not ok or used == true
	end
end

-- ===== between moves =======================================================

-- a foe has come into the world (EnemyService:Spawn); `minion` when another made it
function FoePowers.begin(model: Model, def, minion: boolean)
	local kind = def.Behavior or ""
	local root = model.PrimaryPart
	local hum = model:FindFirstChildOfClass("Humanoid")
	if not (Moves[kind] or kind == "trail" or kind == "spores") or not root or not hum then return end
	local now = os.clock()
	minds[model] = {
		kind = kind, since = now, full = hum.Health, buried = 0,
		dropAt = 0, dropPos = root.Position, ice = 0, iceAt = 0,
		lookAt = now + 1, upAt = 0, shownUntil = now + 1.5, veiledAt = 0,
	}
	model.Destroying:Once(function() minds[model] = nil end)
	if kind == "guard" then
		model:SetAttribute("Guard", true)
	elseif kind == "barrier" then
		-- (a sleeper wakes when it loses health, so it lies there without)
		if model:GetAttribute("Goal") ~= "asleep" then raiseIce(model, def, root, hum, 0.4) end
	elseif kind == "ambush" and not minion and not model:GetAttribute("Goal") then
		model:SetAttribute("Hiding", true)
		named(model, hum, false)
	end
end

-- every other foe of its room is dead, or sits still as a chest itself
local function lastOne(model: Model): boolean
	local room, run = model:GetAttribute("RoomId"), model:GetAttribute("RunOwnerUserId")
	if not room then return false end
	for _, e in CollectionService:GetTagged("Enemy") do
		if e ~= model and e:GetAttribute("RoomId") == room and e:GetAttribute("RunOwnerUserId") == run
			and not e:GetAttribute("Dead") and not e:GetAttribute("Hiding") then
			local h = e:FindFirstChildOfClass("Humanoid")
			if h and h.Health > 0 then return false end
		end
	end
	return true
end

-- how far the nearest hero of its run is
local function nearestHero(model: Model, root: BasePart): number
	local _, near = enemyService:_nearestPlayer(root.Position, model:GetAttribute("RunOwnerUserId"))
	return near and Util.flatDistance(root.Position, near.Position) or math.huge
end

-- Called on a foe's every thought, before it looks for a hero. True when it is
-- to stand still for now.
function FoePowers.think(model: Model, def, root: BasePart, hum: Humanoid): boolean
	local mind = minds[model]
	if not mind then return false end
	local now = os.clock()
	if mind.kind == "trail" then
		-- a patch where it was, every few steps
		if now >= mind.dropAt and Util.flatDistance(root.Position, mind.dropPos) >= 4.5 then
			mind.dropAt = now + 0.7
			mind.dropPos = root.Position
			leavePatch(model, def, onGround(root, def, root.Position), 0.6, true)
		end
	elseif mind.kind == "ambush" then
		if not model:GetAttribute("Hiding") then return now < mind.upAt end
		local wake = hum.Health < mind.full or now - mind.since > 60 or nearestHero(model, root) <= 13
		-- nobody should have to search the room for the last foe
		if not wake and now >= mind.lookAt then
			mind.lookAt = now + 1
			wake = lastOne(model)
		end
		if wake then
			-- it rattles open first: time to step back
			mind.upAt = now + 0.7
			model:SetAttribute("Hiding", nil)
			named(model, hum, true)
			kit.attackSeq(model)
			kit.effect({ name = "Burrow", cframe = CFrame.new(onGround(root, def, root.Position)), radius = def.Size.X, time = 0.5 })
		end
		return true
	elseif mind.kind == "stalk" then
		-- out of sight for up to 7 seconds at a time, and never with a hero on it
		local gap = nearestHero(model, root)
		if model:GetAttribute("Veiled") then
			if gap < 9 or now - mind.veiledAt > 7 then reveal(model, hum, 2.5) end
		elseif gap >= 11 and gap < math.huge and now >= mind.shownUntil then
			mind.veiledAt = now
			model:SetAttribute("Veiled", true)
			named(model, hum, false)
		end
	end
	return false
end

-- A blow is about to land for `amount` (CombatService): how much of it gets
-- through, and a word for the hero when something stopped it.
function FoePowers.soak(model: Model, amount: number, opts): (number, string?)
	local mind = minds[model]
	if not mind then return amount, nil end
	if os.clock() < mind.buried and not opts.dot then return 0, "UNDERGROUND" end
	if opts.sure then return amount, nil end -- a finishing blow that nothing turns aside
	local kind = mind.kind
	if kind == "stalk" then
		local hum = model:FindFirstChildOfClass("Humanoid")
		if hum then reveal(model, hum, 2.5) end -- a hit shows where it is
	elseif kind == "guard" then
		local root = model.PrimaryPart
		if not root or opts.dot or not model:GetAttribute("Guard") or stunned(model) then return amount, nil end
		local from: Vector3? = opts.knockFrom
		if not from and opts.attacker then
			local proot = Util.getRoot(opts.attacker.Character)
			from = proot and proot.Position
		end
		if not from then return amount, nil end
		local d = (from - root.Position) * FLAT
		local look = root.CFrame.LookVector * FLAT
		-- the front 130 degrees. A quarter still gets through, so nobody is ever
		-- stuck with one they can't get behind
		if d.Magnitude > 0.1 and look.Magnitude > 0.1 and d.Unit:Dot(look.Unit) >= 0.42 then return amount * 0.25, "BLOCKED" end
	elseif kind == "barrier" and mind.ice > 0 and amount > 0 then
		if amount < mind.ice then
			mind.ice -= amount
			if mind.shell then mind.shell.Transparency = 0.5 + 0.35 * (1 - mind.ice / mind.iceFull) end
			return 0, "ICE"
		end
		-- it breaks, and what is left of the blow goes through
		local rest = amount - mind.ice
		mind.ice = 0
		mind.iceAt = os.clock() + 12
		if mind.shell then
			mind.shell:Destroy()
			mind.shell = nil
		end
		local root = model.PrimaryPart
		if root then kit.effect({ name = "Shatter", cframe = root.CFrame, radius = root.Size.Y / 2, color = ICE }) end
		services.CombatService.Stun(model, 0.8)
		return rest, nil
	end
	return amount, nil
end

-- it died (EnemyService, before its room hears of it)
function FoePowers.died(model: Model, def)
	local mind = minds[model]
	local root = model.PrimaryPart
	minds[model] = nil
	if not mind or not root then return end
	if model:GetAttribute("Buried") and mind.surface then model:PivotTo(mind.surface) end
	for _, mark in { "Veiled", "Hiding", "Buried" } do model:SetAttribute(mark, nil) end
	if mind.shell then mind.shell:Destroy() end
	local kind = mind.kind
	if kind == "spores" then
		leavePatch(model, def, onGround(root, def, root.Position), 0.9)
	elseif kind == "bomb" and def.Trick and def.Trick.patch then
		leavePatch(model, def, onGround(root, def, root.Position), 0.6)
	elseif kind == "mirror" then
		local id = model:GetAttribute("UID")
		for _, e in CollectionService:GetTagged("Enemy") do
			if e:GetAttribute("SummonerUID") == id and e:GetAttribute("Copy") then
				local h = e:FindFirstChildOfClass("Humanoid")
				if h then h.Health = 0 end
			end
		end
	end
end

return FoePowers
