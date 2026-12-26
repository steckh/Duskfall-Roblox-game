--!strict
-- EnemyAnimator (client)
-- Procedural animation for the generated enemy meshes. The server hangs each
-- mesh off its hitbox on a Motor6D ("VisualJoint"); this sets that joint's
-- Transform every frame, so it is purely visual and costs the server nothing.
--
-- Reads, from each enemy model:
--   movement (replicated position)  -> gait for its body type
--   AttackSeq attribute (+1 per attack) -> wind-up, strike, recover
--   HitSeq attribute (+1 per hit)       -> flinch
--   Dead attribute                      -> collapse and dissolve
--   Fading, Veiled, Buried, Copy        -> how much of it shows
--   Hiding, Rolling, Latched            -> still as a chest, a spinning ball, on a hero's back
-- and plays an emerge when an enemy first appears.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")

local GameConfig = require(game:GetService("ReplicatedStorage").Shared.GameConfig)
local HeroBody = require(script.Parent.HeroBody) -- for what the camera sees

local EnemyAnimator = {}

-- how each enemy moves; anything not listed walks on two legs
local GAIT: { [string]: string } = {
	Slime = "hop", Slimelet = "hop", Boss_SlimeKing = "hop",
	Bat = "flap", Imp = "flap",
	Wraith = "float", Banshee = "float", Wisp = "float", Boss_Nightmare = "float",
	Spider = "quad", Hellhound = "quad", Crystalback = "quad", Boss_SpiderQueen = "quad",
	Brute = "heavy", Golem = "heavy", Troll = "heavy", Abomination = "heavy",
	Boss_Titan = "heavy", Boss_BruteChieftain = "heavy",
	-- the five depths' own
	PowderRat = "quad", CaveCrawler = "crawl", Tunneler = "quad", Mimic = "hop",
	ShardSpider = "quad", GeodeBeetle = "scuttle", PrismWatcher = "float", GemLeech = "crawl",
	MirrorWisp = "float", MirrorImage = "float",
	FrostWolf = "quad", Yeti = "heavy", Rimeghast = "float", SnowStalker = "quad",
	MagmaCrab = "crab", EmberDrake = "quad", LavaSerpent = "sway", ForgeBrute = "heavy",
	Duskcaller = "float", Duskling = "flap",
	BrineCrawler = "scuttle", LureFish = "quad", BilgeEel = "sway", TideCaller = "float", OldDiver = "heavy",
	Boss_Foreman = "heavy", Boss_Tide = "sway",
	Shade = "hero", -- arms and legs are EquipmentController's
}

local BOSS_WINDUP = 0.45 -- must match EnemyService (other foes: GameConfig.FoeWindup)
local STRIKE, RECOVER = 0.1, 0.25
local FLINCH = 0.2
local EMERGE = 0.45
local DEATH = 0.7

type State = {
	model: Model,
	root: BasePart,
	joint: Motor6D,
	rest: CFrame,          -- joint.C0 at registration
	restInv: CFrame,
	changed: boolean,      -- an attribute changed since the last step
	conn: RBXScriptConnection?,
	slot: number,          -- spreads the foes posed at a lower rate over the frames
	wait: number,          -- time since the last pose
	ghost: number,         -- how far the mesh is ghosted out: mid-blink, veiled, underground
	hiding: boolean?,      -- a chest, for now
	rolling: boolean?,
	latched: Player?,      -- the hero whose back it is on
	h: number,             -- hitbox height
	reach: number,         -- hitbox depth/width, scales lunges
	gait: string,
	ranged: boolean,
	boss: boolean,
	windup: number,        -- seconds from the start of an attack to its blow
	seed: number,
	phase: number,
	move: number,          -- 0..1 smoothed movement amount
	lastPos: Vector3,
	lastLook: Vector3,
	bank: number,
	born: number,
	attackSeq: number,
	attackAt: number?,
	hitSeq: number,
	hitAt: number?,
	deadAt: number?,
	telegraph: Highlight?,
	glow: Highlight?,      -- a shade's: a foe shows one highlight, so the warning colours this
	parts: { BasePart },
	warned: boolean?,
	glowColor: Color3?,
}

local states: { [Model]: State } = {}

local function register(model: Model)
	if states[model] or not model:IsA("Model") then return end
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart?
	local joint = root and root:FindFirstChild("VisualJoint") :: Motor6D?
	if not root or not joint then return end
	local id = (model:GetAttribute("EnemyId") :: string?) or ""
	local parts = {}
	local vis = model:FindFirstChild("Visual")
	if vis then
		for _, d in vis:GetDescendants() do
			if d:IsA("BasePart") then table.insert(parts, d) end
		end
	end
	local st: State = {
		model = model, root = root, joint = joint, rest = joint.C0, restInv = joint.C0:Inverse(),
		changed = true, ghost = 0, slot = math.random(0, 3), wait = 0,
		h = root.Size.Y, reach = math.max(root.Size.X, root.Size.Z),
		gait = GAIT[id] or "walk",
		ranged = model:GetAttribute("Ranged") == true,
		boss = model:GetAttribute("IsBoss") == true,
		windup = model:GetAttribute("IsBoss") and BOSS_WINDUP or GameConfig.FoeWindup((model:GetAttribute("Floor") :: number?) or 1),
		seed = math.random() * 100,
		phase = 0, move = 0,
		lastPos = root.Position, lastLook = root.CFrame.LookVector, bank = 0,
		born = os.clock(),
		attackSeq = (model:GetAttribute("AttackSeq") :: number?) or 0,
		hitSeq = (model:GetAttribute("HitSeq") :: number?) or 0,
		parts = parts,
	}
	-- step() reads the attributes only after one has changed
	st.conn = model.AttributeChanged:Connect(function() st.changed = true end)
	states[model] = st
end

local function unregister(model: Model, st: State)
	states[model] = nil
	if st.conn then st.conn:Disconnect() end
end

-- rotation `r` about the feet (body space), so leans pivot on the ground
local function aboutFeet(h: number, r: CFrame): CFrame
	return CFrame.new(0, -h / 2, 0) * r * CFrame.new(0, h / 2, 0)
end

local function easeOut(t: number): number return 1 - (1 - t) * (1 - t) end
local function easeIn(t: number): number return t * t end

-- body-space pose for this frame
local function pose(st: State, now: number, dt: number): CFrame
	local h = st.h
	local root = st.root

	-- movement: smoothed horizontal speed and turn rate
	local pos = root.Position
	local v = (pos - st.lastPos) * Vector3.new(1, 0, 1)
	st.lastPos = pos
	local speed = dt > 0 and v.Magnitude / dt or 0
	local target = math.clamp(speed / 10, 0, 1)
	st.move += (target - st.move) * math.min(1, dt * 8)
	local look = root.CFrame.LookVector
	local turn = st.lastLook:Cross(look).Y / math.max(dt, 1 / 240)
	st.lastLook = look
	st.bank += (math.clamp(turn * 0.08, -0.5, 0.5) - st.bank) * math.min(1, dt * 6)

	local m = st.move
	local t = now + st.seed
	local cf = CFrame.identity

	-- on a hero's back: held there, whatever the hitbox is doing
	local prey = st.latched and st.latched.Character
	local back = prey and prey:FindFirstChild("HumanoidRootPart") :: BasePart?
	if back and not st.deadAt then
		return root.CFrame:ToObjectSpace(back.CFrame * CFrame.new(0, 0.5, 1.2))
			* CFrame.Angles(math.rad(-20 + math.sin(t * 16) * 9), 0, math.rad(math.sin(t * 11) * 6))
	end
	-- a chest keeps still, but for a small shudder now and then: look twice
	if st.hiding then
		st.born = 0 -- (it doesn't climb out of the ground either)
		local k = t % 7
		return k < 0.35 and CFrame.Angles(0, 0, math.rad(math.sin(k * 60) * 1.6)) or cf
	end

	if st.rolling then
		st.phase += dt * (9 + 12 * m)
		cf = CFrame.Angles(-st.phase % (2 * math.pi), 0, 0)
	elseif st.gait == "hop" then
		st.phase += dt * (4 + 4 * m)
		local hop = math.abs(math.sin(st.phase)) * m
		local wobble = math.sin(t * 3) * (1 - m)
		cf = CFrame.new(0, hop * 0.35 * h, 0)
			* aboutFeet(h, CFrame.Angles(math.rad(-10 * hop), 0, math.rad(4 * wobble)))
	elseif st.gait == "flap" then
		st.phase += dt * 14
		local hover = math.sin(t * 2.2) * 0.12 * h + math.sin(st.phase) * 0.05 * h
		cf = CFrame.new(0, hover, 0)
			* CFrame.Angles(math.rad(-14 * m), 0, st.bank + math.rad(math.sin(t * 1.7) * 5))
	elseif st.gait == "float" then
		local hover = math.sin(t * 1.5) * 0.1 * h
		cf = CFrame.new(0, hover, 0)
			* CFrame.Angles(math.rad(-8 * m), 0, st.bank * 0.6 + math.rad(math.sin(t * 1.1) * 4))
	elseif st.gait == "quad" then
		st.phase += dt * (6 + 10 * m)
		local bob = math.abs(math.sin(st.phase)) * 0.04 * h * m
		local idle = math.sin(t * 2) * 0.01 * h * (1 - m)
		cf = CFrame.new(0, bob + idle, 0)
			* CFrame.Angles(math.rad(math.sin(st.phase * 2) * 3 * m), 0, st.bank * 0.4)
	elseif st.gait == "crawl" then
		-- low to the ground, the body winding from side to side
		st.phase += dt * (3 + 9 * m)
		local wind = math.sin(st.phase) * (0.35 + 0.65 * m)
		cf = CFrame.new(wind * 0.08 * st.reach, math.abs(math.cos(st.phase)) * 0.03 * h * m, 0)
			* CFrame.Angles(0, math.rad(wind * 13) + st.bank * 0.5, math.rad(math.cos(st.phase) * 5 * m))
	elseif st.gait == "scuttle" or st.gait == "crab" then
		-- many quick short steps; a crab takes them sideways
		st.phase += dt * (8 + 14 * m)
		cf = CFrame.new(0, math.abs(math.sin(st.phase)) * 0.03 * h * m + math.sin(t * 1.8) * 0.012 * h * (1 - m), 0)
			* CFrame.Angles(0, st.gait == "crab" and math.rad(72) * m or 0, math.rad(math.sin(st.phase) * 4 * m))
	elseif st.gait == "sway" then
		-- a coil that glides along while the neck weaves
		local weave = math.sin(t * 2.4)
		cf = CFrame.new(0, 0.02 * h * math.sin(t * 4.8), 0)
			* aboutFeet(h, CFrame.Angles(math.rad(-7 * m), math.rad(weave * 9) + st.bank * 0.5, math.rad(weave * 5)))
	elseif st.gait == "heavy" then
		st.phase += dt * (2.5 + 4 * m)
		local step = math.sin(st.phase)
		local stomp = (1 - math.abs(step)) * 0.05 * h * m
		local breathe = math.sin(t * 1.4) * 0.012 * h * (1 - m)
		cf = CFrame.new(0, -stomp + breathe, 0)
			* aboutFeet(h, CFrame.Angles(math.rad(-6 * m), 0, math.rad(step * 7 * m)))
	elseif st.gait == "hero" then
		st.phase += dt * (4 + 8 * m)
		cf = CFrame.new(0, math.abs(math.sin(st.phase)) * 0.025 * h * m, 0) * CFrame.Angles(0, 0, st.bank * 0.3)
	else -- walk
		st.phase += dt * (3 + 7 * m)
		local step = math.sin(st.phase)
		local bob = math.abs(step) * 0.06 * h * m
		local breathe = math.sin(t * 2) * 0.012 * h * (1 - m)
		cf = CFrame.new(0, bob + breathe, 0)
			* aboutFeet(h, CFrame.Angles(math.rad(-8 * m), math.rad(step * 4 * m), math.rad(step * 5 * m)))
	end

	-- emerge: rise out of the ground (flyers drop in from above)
	local age = now - st.born
	local emerge = st.boss and EMERGE * 2.6 or EMERGE
	if age < emerge then
		local k = 1 - easeOut(age / emerge)
		local fly = st.gait == "flap" or st.gait == "float"
		cf = CFrame.new(0, (fly and 1 or -0.7) * h * k, 0) * cf
	elseif st.boss and age < emerge + 0.9 then
		-- a boss rears up and roars once it has risen
		local r = math.sin(math.pi * (age - emerge) / 0.9)
		local j = math.sin(now * 48) * r
		cf = cf * CFrame.new(0, r * 0.08 * h, 0)
			* aboutFeet(h, CFrame.Angles(math.rad(16 * r), math.rad(j * 2), math.rad(j * 1.5)))
	end

	-- attack: lean back through the wind-up, snap forward, settle
	if st.attackAt then
		local w = st.windup
		local a = now - st.attackAt
		local back, fwd = 0, 0
		if a < w then
			back = easeIn(a / w)
		elseif a < w + STRIKE then
			fwd = easeOut((a - w) / STRIKE)
		elseif a < w + STRIKE + RECOVER then
			fwd = 1 - easeOut((a - w - STRIKE) / RECOVER)
		else
			st.attackAt = nil
		end
		-- a tremble that builds through the wind-up: the tell to roll
		if back > 0 then
			local j = math.sin(now * 55 + st.seed) * back * back
			cf = cf * CFrame.Angles(0, math.rad(j * (st.boss and 2.5 or 3.5)), math.rad(j * 2))
		end
		if st.gait == "hero" then
			-- the swing itself is the hero's own
			cf = cf * CFrame.new(0, 0, back * 0.1 * st.reach - fwd * 0.25 * st.reach)
		elseif st.ranged then
			-- casters rear up and recoil instead of lunging
			cf = cf * CFrame.new(0, back * 0.06 * h, back * 0.05 * st.reach - fwd * 0.05 * st.reach)
				* aboutFeet(h, CFrame.Angles(math.rad(back * 10 - fwd * 6), 0, 0))
		elseif st.gait == "hop" then
			cf = cf * CFrame.new(0, fwd * 0.35 * h - back * 0.08 * h, -fwd * 0.35 * st.reach)
				* aboutFeet(h, CFrame.Angles(math.rad(back * 8 - fwd * 14), 0, 0))
		else
			cf = cf * CFrame.new(0, 0, back * 0.08 * st.reach - fwd * 0.3 * st.reach)
				* aboutFeet(h, CFrame.Angles(math.rad(back * 14 - fwd * 22), 0, 0))
		end
	end

	-- flinch away from the hit
	if st.hitAt then
		local a = (now - st.hitAt) / FLINCH
		if a >= 1 then
			st.hitAt = nil
		else
			local k = (1 - a) * (1 - a)
			cf = cf * CFrame.new(0, 0, k * 0.1 * st.reach) * aboutFeet(h, CFrame.Angles(math.rad(12 * k), 0, 0))
		end
	end

	-- death: topple over and sink while dissolving
	if st.deadAt then
		local a = math.min(1, (now - st.deadAt) / (st.boss and DEATH * 2 or DEATH))
		local k = easeIn(a)
		local fly = st.gait == "flap" or st.gait == "float"
		if fly then
			cf = CFrame.new(0, -k * h * 0.8, 0) * cf * CFrame.Angles(k * 2, 0, k * 3)
		else
			local side = st.seed > 50 and 1 or -1
			cf = CFrame.new(0, -k * 0.35 * h, 0) * cf * aboutFeet(h, CFrame.Angles(math.rad(-15 * easeOut(a)), 0, math.rad(80 * side * easeOut(a))))
		end
		for _, p in st.parts do p.LocalTransparencyModifier = math.clamp((a - 0.35) / 0.65, 0, 1) end
		if st.glow and a > 0.5 then st.glow.Enabled = false end
	end

	return cf
end

-- ===== hit and death bursts (every client sees them) =====
local Debris = game:GetService("Debris")
local TweenService = game:GetService("TweenService")
local SPARK = "rbxasset://textures/particles/sparkles_main.dds"
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"

local function anchorAt(pos: Vector3, life: number): Part
	local a = Instance.new("Part")
	a.Anchored = true; a.CanCollide = false; a.CanQuery = false; a.CanTouch = false
	a.Transparency = 1; a.Size = Vector3.one * 0.2
	a.CFrame = CFrame.new(pos)
	a.Parent = workspace
	Debris:AddItem(a, life)
	return a
end

local function emitter(host: Instance, tex: string, color: Color3, size: number, speed: NumberRange,
	life: NumberRange, light: number): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Texture = tex
	e.Color = ColorSequence.new(color)
	e.LightEmission = light
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, size), NumberSequenceKeypoint.new(1, 0) })
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(1, 1) })
	e.Speed = speed
	e.Lifetime = life
	e.SpreadAngle = Vector2.new(180, 180)
	e.Rate = 0
	e.Parent = host
	return e
end

-- Hit sparks come many a second in a crowd, so a few are kept and used in turn.
-- (Sparks already in the air stay where they are when their host moves on.)
type Spark = { host: Part, star: Part, sparks: ParticleEmitter }
local MAX_SPARKS = 40
local STAR_TIME = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local sparkPool: { Spark } = {}
local sparkNext = 0

local function newSpark(): Spark
	local a = Instance.new("Part")
	a.Name = "HitSpark"
	a.Anchored = true; a.CanCollide = false; a.CanQuery = false; a.CanTouch = false; a.CastShadow = false
	a.Transparency = 1; a.Size = Vector3.one * 0.2
	local star = Instance.new("Part")
	star.Anchored = true; star.CanCollide = false; star.CanQuery = false; star.CanTouch = false
	star.Shape = Enum.PartType.Ball; star.Material = Enum.Material.Neon
	star.Color = Color3.fromRGB(255, 236, 200); star.CastShadow = false
	star.Transparency = 1
	star.Parent = a
	local e = emitter(a, SPARK, Color3.fromRGB(255, 220, 160), 0.35, NumberRange.new(10, 20), NumberRange.new(0.15, 0.3), 1)
	a.Parent = workspace
	return { host = a, star = star, sparks = e }
end

-- a quick white-hot spark where the blow landed, on the side facing the camera
local function hitSpark(st: State)
	local cam = workspace.CurrentCamera
	local c = st.root.Position + Vector3.new(0, st.h * 0.1, 0)
	local toCam = cam and (cam.CFrame.Position - c) or Vector3.zero
	if toCam.Magnitude > 0.1 then c += toCam.Unit * st.reach * 0.45 end
	sparkNext = sparkNext % MAX_SPARKS + 1
	local s = sparkPool[sparkNext]
	if not s or not s.host.Parent or not s.star.Parent then
		s = newSpark()
		sparkPool[sparkNext] = s
	end
	s.host.CFrame = CFrame.new(c)
	s.star.CFrame = CFrame.new(c)
	s.star.Size = Vector3.one * 0.6
	s.star.Transparency = 0
	TweenService:Create(s.star, STAR_TIME, { Size = Vector3.one * (st.boss and 3 or 1.9), Transparency = 1 }):Play()
	s.sparks:Emit(st.boss and 12 or 7)
end

-- death: a puff of smoke and the soul rising out of the body
local function deathBurst(st: State)
	local base = st.root.Position
	local tint = (st.model:GetAttribute("Tint") :: Color3?) or st.root.Color
	local a = anchorAt(base, 2.5)
	emitter(a, SMOKE, Color3.fromRGB(40, 34, 40), st.h * 0.9, NumberRange.new(2, 5), NumberRange.new(0.6, 1), 0):Emit(st.boss and 30 or 12)
	emitter(a, SPARK, tint:Lerp(Color3.new(1, 1, 1), 0.4), 0.45, NumberRange.new(4, 9), NumberRange.new(0.4, 0.8), 1):Emit(st.boss and 40 or 14)
	local wisp = emitter(a, SPARK, Color3.fromRGB(190, 220, 255), 0.7, NumberRange.new(4, 6), NumberRange.new(0.9, 1.4), 1)
	wisp.SpreadAngle = Vector2.new(12, 12)
	wisp.EmissionDirection = Enum.NormalId.Top
	wisp:Emit(st.boss and 10 or 4)
end

-- one outline per foe, made at its first attack and switched on and off after
local function setTelegraph(st: State, on: boolean)
	if st.glow then
		if st.warned ~= on then
			st.warned = on
			st.glow.OutlineColor = on and Color3.fromRGB(255, 120, 60) or st.glowColor :: Color3
		end
		return
	end
	local hl = st.telegraph
	if hl then
		if hl.Enabled ~= on then hl.Enabled = on end
	elseif on then
		hl = Instance.new("Highlight")
		hl.Name = "Telegraph"
		hl.FillTransparency = 1
		hl.OutlineColor = Color3.fromRGB(255, 120, 60)
		hl.OutlineTransparency = 0.1
		hl.DepthMode = Enum.HighlightDepthMode.Occluded
		hl.Parent = st.model
		st.telegraph = hl
	end
end

local Perf = require(script.Parent.PerfController)
local FAR_ANIM = 240   -- beyond this enemies hold still (another player's arena)
local HALF_RATE = 90   -- on low devices, beyond this pose every other frame
local frame = 0

-- what the server has told since the last look: attacks, hits, death, a blink
local function readAttributes(st: State, now: number, seen: boolean)
	local model = st.model
	local aSeq = (model:GetAttribute("AttackSeq") :: number?) or 0
	if aSeq ~= st.attackSeq then
		st.attackSeq = aSeq
		st.attackAt = now
	end
	local hSeq = (model:GetAttribute("HitSeq") :: number?) or 0
	if hSeq ~= st.hitSeq then
		st.hitSeq = hSeq
		st.hitAt = now
		if seen then pcall(hitSpark, st) end
	end
	if not st.deadAt and model:GetAttribute("Dead") == true then
		st.deadAt = now
		st.attackAt = nil
		pcall(deathBurst, st)
	end
	st.hiding = model:GetAttribute("Hiding") == true
	st.rolling = model:GetAttribute("Rolling") == true
	local on = model:GetAttribute("Latched") :: number?
	st.latched = on and Players:GetPlayerByUserId(on) or nil
	-- a blinking enemy ghosts out while it vanishes and reappears; a stalker is
	-- hard to see, a false copy a little thin, and one underground not there
	local ghost = 0
	if model:GetAttribute("Buried") then ghost = 1
	elseif model:GetAttribute("Veiled") then ghost = 0.88
	elseif model:GetAttribute("Fading") == true then ghost = 0.85
	elseif model:GetAttribute("Copy") then ghost = 0.3 end
	if ghost ~= st.ghost then
		st.ghost = ghost
		local vis = model:FindFirstChild("Visual")
		for _, d in (vis or model):GetDescendants() do
			if d:IsA("BasePart") then d.LocalTransparencyModifier = ghost end
		end
	end
end

local function step(dt: number)
	local now = os.clock()
	frame += 1
	local view = HeroBody.view()
	local low = Perf.low()
	for model, st in states do
		if not model.Parent or not st.joint.Parent then
			unregister(model, st)
			continue
		end
		st.wait += dt
		local every, seen = 1, true
		if view then
			local at = st.root.Position
			local d = (at - view.cf.Position).Magnitude
			if d > FAR_ANIM then continue end
			-- out of sight: now and then is enough (its shadow may still show)
			seen = HeroBody.sees(view, at, st.h + st.reach + 8)
			if not seen then every = 4 elseif low and d > HALF_RATE then every = 2 end
		end
		if st.changed then
			st.changed = false
			readAttributes(st, now, seen)
		end
		-- outline the enemy while it winds up, so attacks can be read and dodged
		local w = st.windup
		setTelegraph(st, st.attackAt ~= nil and now - st.attackAt < w and not st.deadAt)
		if (frame + st.slot) % every ~= 0 then continue end

		local since = st.wait
		st.wait = 0
		-- the pose is in hitbox space; express it in the joint's own frame
		st.joint.Transform = st.restInv * pose(st, now, since) * st.rest
	end
end

-- a body made on this client (ShadeBody) is ready to be moved
function EnemyAnimator.adopt(model: Model, glow: Highlight?)
	register(model)
	local st = states[model]
	if st and glow then
		st.glow, st.glowColor = glow, glow.OutlineColor
	end
end

-- the joint may stream in well after the tag: ask until it is there
local function await(model: Model)
	local t0 = os.clock()
	repeat
		task.wait(os.clock() - t0 < 1 and 0.1 or 0.3)
		register(model)
	until states[model] or not model.Parent or os.clock() - t0 > 20
end

function EnemyAnimator:Init()
	for _, m in CollectionService:GetTagged("Enemy") do register(m :: Model) end
	CollectionService:GetInstanceAddedSignal("Enemy"):Connect(function(m)
		task.defer(register, m :: Model)
		task.spawn(await, m :: Model)
	end)
	-- the heroes' allies move like the foes whose rigs they wear
	for _, m in CollectionService:GetTagged("Ally") do register(m :: Model) end
	CollectionService:GetInstanceAddedSignal("Ally"):Connect(function(m)
		task.defer(register, m :: Model)
		task.spawn(await, m :: Model)
	end)
	RunService.PreSimulation:Connect(step)
end

return EnemyAnimator
