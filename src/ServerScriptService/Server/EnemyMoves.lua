--!strict
-- EnemyMoves
-- Special moves on top of the basic chase-and-hit AI. Every move is
-- telegraphed (a ground marker or a wind-up) so a player who reads it can
-- step out of the way.
--
-- Regular enemies get one move from their def's Behavior:
--   charge  dashes along a marked lane
--   leap    jumps onto a marked spot
--   stomp   pounds a marked ring around itself
--   fan     looses a spread of three bolts
--   blink   vanishes and reappears out of reach
--   summon  raises skeletons (at most three at a time)
--   split   bursts into two Slimelets on death (handled by EnemyService)
--   shade   a fallen hero's own ability (def.Power, see Shared/Shades)
-- and the ones of the five depths' own foes, which live in FoePowers. def.Trick
-- holds the numbers of a move where they differ from its usual ones.
--
-- Bosses get a signature move (Boss[id]) that EnemyService alternates with
-- their slam or volley.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Util = require(ReplicatedStorage.Shared.Util)
local Net = require(ReplicatedStorage.Shared.Net)
local Shades = require(ReplicatedStorage.Shared.Shades)
local FoePowers = require(script.Parent.FoePowers)

local EnemyMoves = {}
local services
local enemyService

-- cooldown between uses of each move, seconds
EnemyMoves.COOLDOWN = {
	charge = 6, leap = 5, stomp = 7, fan = 4.5, blink = 5, summon = 10, shade = 6,
}
for kind, secs in FoePowers.COOLDOWN do EnemyMoves.COOLDOWN[kind] = secs end
-- gap closers and the like open with their move on the approach
EnemyMoves.OPENS = { charge = true, leap = true }
for kind in FoePowers.OPENS do EnemyMoves.OPENS[kind] = true end

local toolkit: { [string]: any } = {} -- what FoePowers borrows from here
function EnemyMoves:Init(s, es)
	services = s
	enemyService = es
	FoePowers:Init(s, es, toolkit)
end

local function effectAll(payload)
	enemyService:EffectNear(payload)
end

local function alive(model: Model, hum: Humanoid): boolean
	return model.Parent ~= nil and hum.Health > 0
		and os.clock() >= ((model:GetAttribute("StunnedUntil") :: number?) or 0) -- dazed, or falling apart
		and not enemyService:IsOwnerFrozen(model:GetAttribute("RunOwnerUserId"))
end

local function attackSeq(model: Model)
	model:SetAttribute("AttackSeq", ((model:GetAttribute("AttackSeq") :: number?) or 0) + 1)
end

local function groundY(root: BasePart, def): number
	return root.Position.Y - def.Size.Y / 2
end

-- the farthest point toward `to` that is clear of walls (keeps `margin` off them)
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
local function refreshFilter()
	local list: { Instance } = {}
	for _, name in { "Enemies", "Orbs" } do
		local f = workspace:FindFirstChild(name)
		if f then table.insert(list, f) end
	end
	for _, plr in Players:GetPlayers() do
		if plr.Character then table.insert(list, plr.Character) end
	end
	rayParams.FilterDescendantsInstances = list
end

local function clearTo(from: Vector3, to: Vector3, margin: number): Vector3
	refreshFilter()
	local delta = to - from
	if delta.Magnitude < 0.1 then return from end
	local hit = workspace:Raycast(from, delta, rayParams)
	if hit then
		local back = math.max(0, (hit.Position - from).Magnitude - margin)
		return from + delta.Unit * back
	end
	return to
end

-- the first thing in the way of a ray, heroes and foes aside
local function cast(from: Vector3, delta: Vector3): RaycastResult?
	refreshFilter()
	return workspace:Raycast(from, delta, rayParams)
end

-- there is floor under this point (so blinks never land in a pit or a wall)
local function hasFloor(pos: Vector3, half: number?): boolean -- (`half`: of a tall body's height)
	refreshFilter()
	return workspace:Raycast(pos + Vector3.new(0, 4, 0), Vector3.new(0, -math.max(14, (half or 0) + 8), 0), rayParams) ~= nil
end

local function hitPlayersNear(center: Vector3, radius: number, amount: number, from: Vector3, already: { [Player]: boolean }?)
	for _, player in Players:GetPlayers() do
		if already and already[player] then continue end
		local proot = Util.getRoot(player.Character)
		if proot and Util.flatDistance(proot.Position, center) <= radius
			and math.abs(proot.Position.Y - center.Y) < 9 then
			services.CombatService:ApplyDamageToPlayer(player, amount, from)
			if already then already[player] = true end
		end
	end
end

-- move an anchored body smoothly from its pivot to `goal` (with an optional arc)
local function glide(model: Model, root: BasePart, goal: Vector3, time: number, arc: number, onStep: ((Vector3) -> ())?)
	local start = model:GetPivot()
	local startPos = start.Position
	local look = Vector3.new(goal.X - startPos.X, 0, goal.Z - startPos.Z)
	local rot = look.Magnitude > 0.1 and CFrame.lookAt(Vector3.zero, look) or start.Rotation
	root.Anchored = true
	local t = 0
	while t < time do
		local dt = task.wait()
		t += dt
		-- (a foe killed on the way stops there and hurts nobody)
		if not model.Parent or model:GetAttribute("Dead") then return end
		local a = math.min(t / time, 1)
		local pos = startPos:Lerp(goal, a) + Vector3.new(0, math.sin(a * math.pi) * arc, 0)
		model:PivotTo(CFrame.new(pos) * rot)
		if onStep then onStep(pos) end
	end
	if model.Parent and not model:GetAttribute("Dead") then
		root.Anchored = false
	end
end

-- ===== the moves ===========================================================

-- each returns true when it used the enemy's turn
local Moves = {}

-- walk again after being rooted for a wind-up
local function unroot(model, def, hum)
	if not model.Parent then return end
	-- (as fast as it is now: a chill or a boss's rage goes on through its own move)
	hum.WalkSpeed = def.MoveSpeed * ((model:GetAttribute("SpeedMult") :: number?) or 1)
		* (def.IsBoss and model:GetAttribute("Enraged") and 1.3 or 1) * (1 - ((model:GetAttribute("Slowed") :: number?) or 0))
end

function Moves.charge(model, def, root, hum, damage, troot, dist): boolean
	if dist < 10 or dist > 42 then return false end
	local from = root.Position
	local flat = Vector3.new(troot.Position.X - from.X, 0, troot.Position.Z - from.Z)
	if flat.Magnitude < 1 then return false end
	local goal = clearTo(from, from + flat.Unit * math.min(dist + 10, 40), def.Size.Z / 2 + 1)
	local length = (goal - from).Magnitude
	if length < 8 then return false end
	hum:MoveTo(from)
	hum.WalkSpeed = 0
	local mid = (from + goal) / 2
	local gy = groundY(root, def)
	effectAll({ name = "LineWarn", cframe = CFrame.lookAt(Vector3.new(mid.X, gy, mid.Z), Vector3.new(goal.X, gy, goal.Z)),
		length = length, width = def.Size.X + 3, time = 0.65 })
	task.wait(0.4)
	if not alive(model, hum) then unroot(model, def, hum) return true end
	attackSeq(model)
	task.wait(0.25)
	if not alive(model, hum) then unroot(model, def, hum) return true end
	local hit = {}
	glide(model, root, goal, length / 75, 0, function(pos)
		hitPlayersNear(pos, def.Size.X / 2 + 1.5, damage * 1.3, pos, hit) -- (the marked lane)
	end)
	task.wait(0.35)
	unroot(model, def, hum)
	return true
end

function Moves.leap(model, def, root, hum, damage, troot, dist): boolean
	if dist < 9 or dist > 30 then return false end
	local gy = groundY(root, def)
	local landing = Vector3.new(troot.Position.X, root.Position.Y, troot.Position.Z)
	landing = clearTo(root.Position, landing, def.Size.X / 2 + 1)
	local radius = def.Size.X / 2 + 5
	hum:MoveTo(root.Position)
	hum.WalkSpeed = 0
	effectAll({ name = "SlamWarn", cframe = CFrame.new(landing.X, gy, landing.Z), radius = radius, time = 0.7 })
	attackSeq(model)
	task.wait(0.35)
	if not alive(model, hum) then unroot(model, def, hum) return true end
	glide(model, root, landing, 0.4, 7)
	if not alive(model, hum) then unroot(model, def, hum) return true end
	effectAll({ name = "SlamImpact", cframe = CFrame.new(landing.X, gy, landing.Z), radius = radius })
	hitPlayersNear(Vector3.new(landing.X, gy + 2, landing.Z), radius, damage * 1.2, landing)
	task.wait(0.4)
	unroot(model, def, hum)
	return true
end

-- a ring around the body, landing after `warn` seconds; shared with bosses
local function stompAt(model, def, root, hum, damage, center: Vector3, radius: number, warn: number, mult: number)
	effectAll({ name = "SlamWarn", cframe = CFrame.new(center), radius = radius, time = warn })
	task.wait(math.max(0, warn - 0.4))
	if not alive(model, hum) then return end
	attackSeq(model)
	task.wait(math.min(0.4, warn))
	if not alive(model, hum) then return end
	effectAll({ name = "SlamImpact", cframe = CFrame.new(center), radius = radius })
	hitPlayersNear(center + Vector3.new(0, 2, 0), radius, damage * mult, center)
end

function Moves.stomp(model, def, root, hum, damage, troot, dist): boolean
	local radius = def.Size.X + 6
	if dist > radius - 1 then return false end
	hum:MoveTo(root.Position)
	hum.WalkSpeed = 0
	local p = root.Position
	stompAt(model, def, root, hum, damage, Vector3.new(p.X, groundY(root, def), p.Z), radius, 0.95, 1.35)
	task.wait(0.3)
	unroot(model, def, hum)
	return true
end

-- a fan of bolts aimed at the target; shared with bosses
local function fanAt(model, def, root, damage, troot, count: number, spread: number, mult: number, speed: number?, color: Color3?)
	local T = def.Trick or {}
	local aim = (troot.Position - root.Position) * Vector3.new(1, 0, 1)
	if aim.Magnitude < 0.1 then return end
	local base = CFrame.lookAt(Vector3.zero, aim)
	for i = 1, count do
		local a = count == 1 and 0 or math.rad(-spread / 2 + spread * (i - 1) / (count - 1))
		services.ProjectileService:FireEnemyProjectile({ by = root,
			origin = root.Position + Vector3.new(0, def.Size.Y * 0.2, 0),
			direction = (base * CFrame.Angles(0, a, 0)).LookVector,
			speed = speed or 62, range = (T.range or def.AttackRange) + 15, damage = damage * mult,
			color = color or def.Color:Lerp(Color3.new(1, 1, 1), 0.3), style = def.Shot, chill = T.chill,
		})
	end
end

function Moves.fan(model, def, root, hum, damage, troot, dist): boolean
	local T = def.Trick or {}
	if dist > (T.range or def.AttackRange) then return false end
	attackSeq(model)
	task.wait(0.4)
	if not alive(model, hum) or not troot.Parent then return true end
	fanAt(model, def, root, damage, troot, T.count or 3, T.spread or 34, T.mult or 0.8)
	return true
end

-- reappear `near` studs from the target, somewhere with floor and line of sight
local function blinkNear(model: Model, def, root: BasePart, troot: BasePart, near: number, behind: boolean?): boolean
	local tp = troot.Position
	for attempt = 1, 8 do
		local ang
		if behind then
			local look = troot.CFrame.LookVector
			ang = math.atan2(-look.Z, -look.X) + (math.random() - 0.5) * 0.8
		else
			ang = math.random() * math.pi * 2
		end
		local want = Vector3.new(tp.X + math.cos(ang) * near, root.Position.Y, tp.Z + math.sin(ang) * near)
		local spot = clearTo(Vector3.new(tp.X, root.Position.Y, tp.Z), want, def.Size.X / 2 + 1.5)
		if (spot - Vector3.new(tp.X, spot.Y, tp.Z)).Magnitude >= near * 0.6 and hasFloor(spot, def.Size.Y / 2) then
			local gy = groundY(root, def)
			effectAll({ name = "Blink", cframe = CFrame.new(root.Position.X, gy, root.Position.Z), color = def.Color })
			model:PivotTo(CFrame.lookAt(spot, Vector3.new(tp.X, spot.Y, tp.Z)))
			root.AssemblyLinearVelocity = Vector3.zero
			effectAll({ name = "Blink", cframe = CFrame.new(spot.X, gy, spot.Z), color = def.Color })
			return true
		end
		if attempt == 8 then break end
	end
	return false
end

function Moves.blink(model, def, root, hum, damage, troot, dist): boolean
	-- blink away when the hero closes in; casters also reposition now and then
	local tooClose = dist < math.min(12, def.AttackRange * 0.4)
	if not tooClose and math.random() > 0.3 then return false end
	model:SetAttribute("Fading", true)
	task.wait(0.25)
	if alive(model, hum) then blinkNear(model, def, root, troot, math.clamp(def.AttackRange * 0.55, 16, 28)) end
	model:SetAttribute("Fading", false) -- (a foe that was frozen meanwhile must not stay faint)
	return true
end

-- raise `count` minions around a point; they belong to the caster's room
local function raise(model: Model, def, root: BasePart, minionId: string, count: number)
	local gy = groundY(root, def)
	for i = 1, count do
		local a = (i / count) * math.pi * 2 + math.random()
		local want = root.Position + Vector3.new(math.cos(a) * 6, 0, math.sin(a) * 6)
		local spot = clearTo(root.Position, want, 2)
		effectAll({ name = "Summon", cframe = CFrame.new(spot.X, gy, spot.Z), color = def.Color })
		task.delay(0.6, function()
			-- (killed in the meantime: its call dies with it)
			if model.Parent and not model:GetAttribute("Dead") then
				enemyService:SpawnMinion(model, minionId, Vector3.new(spot.X, gy + 1, spot.Z))
			end
		end)
	end
end

local function minionsAlive(model: Model): number
	local n = 0
	local id = model:GetAttribute("UID")
	for _, e in (workspace:FindFirstChild("Enemies") :: Folder):GetChildren() do
		if e:GetAttribute("SummonerUID") == id and not e:GetAttribute("Dead") then n += 1 end
	end
	return n
end

local MOST_CALLS = 3
function Moves.summon(model, def, root, hum, damage, troot, dist): boolean
	-- (a few times, not for ever: whoever hides behind the dead must run out of them)
	local calls = (model:GetAttribute("Calls") :: number?) or 0
	if calls >= MOST_CALLS or minionsAlive(model) >= 3 or dist > 70 then return false end
	model:SetAttribute("Calls", calls + 1)
	attackSeq(model)
	task.wait(0.5)
	if not alive(model, hum) then return true end
	local floor = (model:GetAttribute("Floor") :: number?) or 1
	local T = def.Trick or {}
	raise(model, def, root, T.calls or (floor >= 12 and "Ghoul" or "Skeleton"), T.count or 2)
	return true
end

-- ===== a fallen hero's ability =============================================
-- The hero's own move, slowed down and marked on the ground like any foe's.
-- Each returns false when the situation doesn't fit.

local Power = {}

-- rooted, the ring goes off around the shade itself
local function around(radius: number, warn: number, mult: number)
	return function(model, def, root, hum, damage, troot, dist): boolean
		if dist > radius - 1 then return false end
		hum:MoveTo(root.Position)
		hum.WalkSpeed = 0
		local p = root.Position
		stompAt(model, def, root, hum, damage, Vector3.new(p.X, groundY(root, def), p.Z), radius, warn, mult)
		task.wait(0.35)
		unroot(model, def, hum)
		return true
	end
end
Power.Whirlwind = around(11, 0.9, 1.2)
Power.SoulHarvest = around(13, 1.05, 1.3)

-- rooted, `count` marks land one after another where the hero stands
local function onto(count: number, radius: number, warn: number, mult: number)
	return function(model, def, root, hum, damage, troot, dist): boolean
		if dist > 45 then return false end
		hum:MoveTo(root.Position)
		hum.WalkSpeed = 0
		for _ = 1, count do
			if not alive(model, hum) or not troot.Parent then break end
			local p = troot.Position
			stompAt(model, def, root, hum, damage, Vector3.new(p.X, groundY(root, def), p.Z), radius, warn, mult)
		end
		task.wait(0.35)
		unroot(model, def, hum)
		return true
	end
end
Power.Meteor = onto(1, 10, 1.1, 1.4)
Power.Thunderstorm = onto(3, 6.5, 0.7, 0.8)

-- one way up close, another from afar
local function either(near, far)
	return function(model, def, root, hum, damage, troot, dist): boolean
		return near(model, def, root, hum, damage, troot, dist) or far(model, def, root, hum, damage, troot, dist)
	end
end
Power.FrostNova = either(around(14, 1.1, 1.1), onto(1, 9, 1.1, 1.1))
Power.Waylight = either(around(12, 1.05, 1), onto(1, 9, 1.1, 1)) -- a lamp stood down hard
Power.Leap = either(around(9.5, 0.85, 1.2), Moves.leap)
Power.LetItOut = either(around(9, 0.8, 1.1), Moves.leap) -- the Hollow's pounce

-- a volley: `count` shots over `spread` degrees
local function volley(count: number, spread: number, mult: number)
	return function(model, def, root, hum, damage, troot, dist): boolean
		if dist > def.AttackRange then return false end
		hum:MoveTo(root.Position)
		attackSeq(model)
		task.wait(0.45)
		if not alive(model, hum) or not troot.Parent then return true end
		fanAt(model, def, root, damage, troot, count, spread, mult)
		return true
	end
end
Power.FanTheHammer = volley(6, 50, 0.6)
local arrows = volley(5, 44, 0.7)
-- the Ranger slips away first, when the hero is close
function Power.Dash(model, def, root, hum, damage, troot, dist): boolean
	if dist < 14 then blinkNear(model, def, root, troot, 22) end
	return arrows(model, def, root, hum, damage, troot, math.min(dist, def.AttackRange))
end

-- behind the hero, then a marked cut
function Power.Shadowstep(model, def, root, hum, damage, troot, dist): boolean
	if dist > 45 then return false end
	model:SetAttribute("Fading", true)
	task.wait(0.3)
	if not alive(model, hum) or not troot.Parent then
		model:SetAttribute("Fading", false)
		return true
	end
	blinkNear(model, def, root, troot, 5, true)
	model:SetAttribute("Fading", false)
	hum.WalkSpeed = 0
	local p = root.Position
	stompAt(model, def, root, hum, damage, Vector3.new(p.X, groundY(root, def), p.Z), 8, 0.7, 1.2)
	task.wait(0.4)
	unroot(model, def, hum)
	return true
end

function Moves.shade(model, def, root, hum, damage, troot, dist): boolean
	local fn = (Power :: any)[def.Power] or Power.Whirlwind
	-- the client plays the ability's own body move while this is set
	model:SetAttribute("ShadeCast", Shades.POWERS[def.Power])
	local ok, used = pcall(fn, model, def, root, hum, damage, troot, dist)
	model:SetAttribute("ShadeCast", nil)
	if not ok then
		warn("[EnemyMoves] shade: " .. tostring(used))
		unroot(model, def, hum)
	end
	return ok and used == true
end

-- the depths' own moves join these, and may use them
for name, tool in {
	effect = effectAll, alive = alive, attackSeq = attackSeq, groundY = groundY, clearTo = clearTo, cast = cast,
	hasFloor = hasFloor, hitPlayersNear = hitPlayersNear, glide = glide, blinkNear = blinkNear,
	minionsAlive = minionsAlive, moves = Moves,
} :: { [string]: any } do
	toolkit[name] = tool
end
for kind, fn in FoePowers.Moves do (Moves :: any)[kind] = fn end

function EnemyMoves.try(kind: string, model, def, root, hum, damage, troot, dist): boolean
	local fn = (Moves :: any)[kind]
	if not fn then return false end
	return fn(model, def, root, hum, damage, troot, dist)
end

-- ===== boss signatures =====================================================

local Boss = {}

local function bossBanner(model: Model, text: string)
	local owner = model:GetAttribute("RunOwnerUserId")
	for _, plr in services.RunManager:MembersOf(owner) do
		Net:Get(Net.Names.Notify):FireClient(plr, { text = text, rarity = "Epic" })
	end
end

-- a ring of bolts in every direction
local function nova(model, def, root, damage, count: number, offset: number)
	for i = 1, count do
		local a = (i / count) * math.pi * 2 + offset
		services.ProjectileService:FireEnemyProjectile({ by = root,
			origin = root.Position + Vector3.new(0, def.Size.Y * 0.1, 0),
			direction = Vector3.new(math.cos(a), 0, math.sin(a)),
			speed = 42, range = 80, damage = damage * 0.55,
			color = def.Color:Lerp(Color3.new(1, 1, 1), 0.4),
		})
	end
end

-- `count` more of a boss's brood, as long as there is room for them
local MOST_BROOD = 7
local function brood(model, def, root, minionId: string, count: number): boolean
	count = math.min(count, MOST_BROOD - minionsAlive(model))
	if count > 0 then raise(model, def, root, minionId, count) end
	return count > 0
end

function Boss.Boss_SlimeKing(model, def, root, hum, damage, troot)
	-- (its hall is full of them: it does the work itself)
	if minionsAlive(model) >= MOST_BROOD - 1 then return Moves.leap(model, def, root, hum, damage, troot, math.clamp(Util.flatDistance(root.Position, troot.Position), 9, 30)) end
	bossBanner(model, "The Slime King spawns its brood!")
	attackSeq(model)
	task.wait(0.5)
	if not alive(model, hum) then return end
	brood(model, def, root, "Slimelet", model:GetAttribute("Enraged") and 5 or 3)
end

function Boss.Boss_BoneLord(model, def, root, hum, damage, troot)
	if minionsAlive(model) >= MOST_BROOD - 1 then -- (enough of them: a ring of bone shards instead)
		attackSeq(model)
		task.wait(0.6)
		if alive(model, hum) then nova(model, def, root, damage, 14, 0) end
		return
	end
	bossBanner(model, "The Bone Lord raises the dead!")
	attackSeq(model)
	task.wait(0.6)
	if not alive(model, hum) then return end
	brood(model, def, root, "Skeleton", model:GetAttribute("Enraged") and 4 or 3)
end

function Boss.Boss_SpiderQueen(model, def, root, hum, damage, troot)
	Moves.leap(model, def, root, hum, damage * 1.1, troot, math.clamp(Util.flatDistance(root.Position, troot.Position), 9, 30))
	if not alive(model, hum) then return end
	brood(model, def, root, "Spider", 2)
end

function Boss.Boss_BruteChieftain(model, def, root, hum, damage, troot)
	local times = model:GetAttribute("Enraged") and 3 or 1
	for _ = 1, times do
		if not alive(model, hum) or not troot.Parent then return end
		local d = Util.flatDistance(root.Position, troot.Position)
		if d >= 10 then
			Moves.charge(model, def, root, hum, damage, troot, math.min(d, 42))
		else
			Moves.stomp(model, def, root, hum, damage, troot, 0)
		end
		task.wait(0.2)
	end
end

function Boss.Boss_Lich(model, def, root, hum, damage, troot)
	attackSeq(model)
	effectAll({ name = "Summon", cframe = CFrame.new(root.Position.X, groundY(root, def), root.Position.Z), color = def.Color })
	task.wait(0.7)
	if not alive(model, hum) then return end
	nova(model, def, root, damage, 16, 0)
	if model:GetAttribute("Enraged") then
		task.wait(0.6)
		if not alive(model, hum) then return end
		nova(model, def, root, damage, 16, math.pi / 16)
	end
end

function Boss.Boss_Archmage(model, def, root, hum, damage, troot)
	model:SetAttribute("Fading", true)
	task.wait(0.3)
	if not alive(model, hum) then model:SetAttribute("Fading", false) return end
	blinkNear(model, def, root, troot, 26)
	model:SetAttribute("Fading", false)
	attackSeq(model)
	task.wait(0.5)
	if not alive(model, hum) then return end
	nova(model, def, root, damage, model:GetAttribute("Enraged") and 18 or 12, math.random() * math.pi)
end

local ROCK_FALLS = 0.22 -- as long as Effects shows a rock on its way
function Boss.Boss_Titan(model, def, root, hum, damage, troot)
	bossBanner(model, "The cavern ceiling gives way!")
	attackSeq(model)
	local gy = groundY(root, def)
	local spots = {}
	local n = model:GetAttribute("Enraged") and 7 or 5
	for i = 1, n do
		local tp = troot.Position
		local r = i == 1 and 0 or math.random() * 16
		local a = math.random() * math.pi * 2
		local spot = Vector3.new(tp.X + math.cos(a) * r, gy, tp.Z + math.sin(a) * r)
		table.insert(spots, spot)
		effectAll({ name = "SlamWarn", cframe = CFrame.new(spot), radius = 7, time = 1.2 })
	end
	task.wait(1.2 - ROCK_FALLS)
	if not alive(model, hum) then return end
	for _, spot in spots do effectAll({ name = "RockFall", cframe = CFrame.new(spot), radius = 7 }) end
	task.wait(ROCK_FALLS)
	if not alive(model, hum) then return end
	local struck = {} -- (one rock each, however many rings cross)
	for _, spot in spots do hitPlayersNear(spot + Vector3.new(0, 2, 0), 7, damage * 1.1, spot + Vector3.new(0, 20, 0), struck) end
end

function Boss.Boss_DuskWyrm(model, def, root, hum, damage, troot)
	-- breath: a sweeping stream of fire across the hero's position
	hum.WalkSpeed = 0
	attackSeq(model)
	task.wait(0.5)
	local aim = (troot.Position - root.Position) * Vector3.new(1, 0, 1)
	if aim.Magnitude < 0.1 or not alive(model, hum) then unroot(model, def, hum) return end
	local base = CFrame.lookAt(Vector3.zero, aim)
	local shots = model:GetAttribute("Enraged") and 20 or 14
	local sweep = math.random() < 0.5 and 1 or -1
	for i = 1, shots do
		if not alive(model, hum) then break end
		local a = math.rad(sweep * (-32 + 64 * (i - 1) / (shots - 1)))
		services.ProjectileService:FireEnemyProjectile({ by = root,
			origin = root.Position + Vector3.new(0, def.Size.Y * 0.25, 0),
			direction = (base * CFrame.Angles(0, a, 0)).LookVector,
			speed = 68, range = 70, damage = damage * 0.34, -- (close by, several of them land)
			color = Color3.fromRGB(255, 130, 40),
		})
		task.wait(0.07)
	end
	unroot(model, def, hum)
end

function Boss.Boss_Nightmare(model, def, root, hum, damage, troot)
	model:SetAttribute("Fading", true)
	task.wait(0.35)
	if not alive(model, hum) then model:SetAttribute("Fading", false) return end
	blinkNear(model, def, root, troot, def.Size.X / 2 + 6, true)
	model:SetAttribute("Fading", false)
	hum.WalkSpeed = 0
	local p = root.Position
	stompAt(model, def, root, hum, damage, Vector3.new(p.X, groundY(root, def), p.Z), def.Size.X + 6, 0.75, 1.3)
	unroot(model, def, hum)
end

-- waves in a fan of lanes from the boss: `angles` in degrees off its aim. A
-- hero is struck once, however many lanes cross them.
local function fanWaves(model, def, root, hum, damage, aim: Vector3, angles: { number }, T: any): boolean
	local gy = groundY(root, def)
	local from = Vector3.new(root.Position.X, gy, root.Position.Z)
	local base = CFrame.lookAt(Vector3.zero, aim)
	local lanes = {}
	for _, a in angles do
		local dir = (base * CFrame.Angles(0, math.rad(a), 0)).LookVector
		local to = clearTo(root.Position, root.Position + dir * T.length, 0.5)
		local length = (to - root.Position).Magnitude
		if length < 8 then continue end
		table.insert(lanes, { dir = dir, length = length })
		effectAll({ name = "LineWarn", cframe = CFrame.lookAt(from + dir * length / 2, from + dir * length), length = length, width = T.width, time = T.warn })
	end
	task.wait(T.warn - 0.45)
	if not alive(model, hum) then return false end
	attackSeq(model)
	task.wait(0.45)
	if not alive(model, hum) then return false end
	for _, l in lanes do
		effectAll({ name = "Wave", cframe = CFrame.lookAt(from, from + l.dir), length = l.length, width = T.width, time = l.length / T.speed, look = T.look })
	end
	local struck: { [Player]: boolean } = {}
	local t0, front = os.clock(), 0
	repeat
		local behind = front - 5
		front = (os.clock() - t0) * T.speed + 3
		for _, player in services.RunManager:MembersOf(model:GetAttribute("RunOwnerUserId")) do
			local proot = Util.getRoot(player.Character)
			if struck[player] or not proot or math.abs(proot.Position.Y - gy) > 10 then continue end
			local rel = proot.Position - from
			for _, l in lanes do
				local along = rel.X * l.dir.X + rel.Z * l.dir.Z
				local side = math.abs(rel.X * l.dir.Z - rel.Z * l.dir.X)
				if side > T.width / 2 + 0.5 or along < behind or along > front or along > l.length then continue end
				struck[player] = true
				if services.CombatService:ApplyDamageToPlayer(player, damage * 1.2, from) and T.carry then
					Net:Get(Net.Names.PlayEffect):FireClient(player, { name = "Drag", cframe = CFrame.new(from + l.dir * (along + T.carry)), time = 0.45 })
				end
				break
			end
		end
		task.wait(0.1)
	until front >= T.length or not alive(model, hum)
	return true
end

local function nextTurn(model: Model): number
	local n = ((model:GetAttribute("Turn") :: number?) or 0) + 1
	model:SetAttribute("Turn", n)
	return n
end

local function flatAim(root: BasePart, troot: BasePart): Vector3
	local aim = (troot.Position - root.Position) * Vector3.new(1, 0, 1)
	return aim.Magnitude > 0.1 and aim or root.CFrame.LookVector * Vector3.new(1, 0, 1)
end

-- He calls a shift, or has them dig: seams break open in a fan before him, and
-- once he is hurt a second row where the first left room.
function Boss.Boss_Foreman(model, def, root, hum, damage, troot)
	local angry = model:GetAttribute("Enraged")
	if nextTurn(model) % 2 == 1 and minionsAlive(model) < 3 then
		bossBanner(model, "The Foreman blows his whistle: back to work!")
		attackSeq(model)
		task.wait(0.6)
		if not alive(model, hum) then return end
		raise(model, def, root, "PitHand", angry and 4 or 3)
		return
	end
	hum.WalkSpeed = 0
	local aim = flatAim(root, troot)
	local T = { width = 8, length = 54, speed = 62, warn = 1.25 }
	if fanWaves(model, def, root, hum, damage, aim, { -36, 0, 36 }, T) and angry then
		fanWaves(model, def, root, hum, damage, flatAim(root, troot), { -54, -18, 18, 54 }, T)
	end
	unroot(model, def, hum)
end

-- It breathes in, and everything slides toward it; or it breathes out.
function Boss.Boss_Tide(model, def, root, hum, damage, troot)
	local angry = model:GetAttribute("Enraged")
	hum.WalkSpeed = 0
	if nextTurn(model) % 2 == 1 then
		bossBanner(model, "The Tide Below draws breath!")
		local p = root.Position
		local at = Vector3.new(p.X, groundY(root, def), p.Z)
		local secs = 2.1
		effectAll({ name = "Lure", cframe = CFrame.new(p), foe = model, radius = 44, time = secs, color = def.Color })
		for _, player in services.RunManager:MembersOf(model:GetAttribute("RunOwnerUserId")) do
			local proot = Util.getRoot(player.Character)
			if proot and Util.flatDistance(proot.Position, p) <= 46 then
				Net:Get(Net.Names.PlayEffect):FireClient(player, { name = "Pull", cframe = CFrame.new(at), foe = model, time = secs, speed = angry and 13 or 11 })
			end
		end
		stompAt(model, def, root, hum, damage, at, 19, secs, 1.5)
	else
		local T = { width = 11, length = 60, speed = 34, warn = 1.35, look = "water", carry = 9 }
		if fanWaves(model, def, root, hum, damage, flatAim(root, troot), { -40, 0, 40 }, T) and angry then
			fanWaves(model, def, root, hum, damage, flatAim(root, troot), { -60, -20, 20, 60 }, T)
		end
	end
	unroot(model, def, hum)
end

function EnemyMoves.hasSignature(bossId: string): boolean
	return (Boss :: any)[bossId] ~= nil
end

function EnemyMoves.signature(bossId: string, model, def, root, hum, damage, troot)
	local fn = (Boss :: any)[bossId]
	if fn then fn(model, def, root, hum, damage, troot) end
end

return EnemyMoves
