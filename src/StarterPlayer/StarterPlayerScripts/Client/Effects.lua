--!strict
-- Effects
-- Spawns short-lived cosmetic visuals for attacks and abilities. These are purely
-- client-side eye-candy driven by the PlayEffect remote (FireAllClients), so they
-- never affect gameplay. Swap in your own VFX/meshes here freely.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")
local Debris = game:GetService("Debris")
local RunService = game:GetService("RunService")

local Effects = {}
local Perf = require(script.Parent.PerfController)
local FxKit = require(script.Parent.FxKit)
local Tex = FxKit.Tex
local FAR_FX = 260 -- effects further than this from the camera aren't drawn

-- Everything that moves by hand shares one RenderStepped connection, open only
-- while something is moving. A job runs each frame until it returns false.
local jobs: { () -> any } = {}
local jobConn: RBXScriptConnection? = nil
local function runJobs()
	local i = 1
	while i <= #jobs do
		local ok, res = pcall(jobs[i])
		if not ok then warn("[Effects] " .. tostring(res)) end
		if not ok or res == false then
			-- the last job takes its place
			jobs[i] = jobs[#jobs]
			jobs[#jobs] = nil
		else
			i += 1
		end
	end
	if #jobs == 0 and jobConn then
		jobConn:Disconnect()
		jobConn = nil
	end
end
local function onFrame(job: () -> any)
	table.insert(jobs, job)
	if not jobConn then jobConn = RunService.RenderStepped:Connect(runJobs) end
end

-- Parts that end in expandFade or recycle go back here for the next effect.
-- They wait unseen, far above the world. Parts given to Debris never do.
local POOL_MAX = 96
local PARKED = CFrame.new(0, 6000, 0)
local PART_COLOR = Color3.fromRGB(163, 162, 165)
local PART_SIZE = Vector3.new(4, 1, 2)
local pool: { Part } = {}

local function quickPart(props): BasePart
	local p = table.remove(pool)
	while p and not p.Parent do p = table.remove(pool) end
	if p then
		-- forget the last effect: every property an effect may set
		p.Shape = props.Shape or Enum.PartType.Block
		p.Size = props.Size or PART_SIZE
		p.CFrame = CFrame.identity
		p.Color = PART_COLOR
		p.Transparency = 0
		p.CastShadow = true
	else
		p = Instance.new("Part")
	end
	local part = p :: Part
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Material = Enum.Material.Neon
	for k, v in props do
		(part :: any)[k] = v
	end
	if part.CastShadow and Perf.low() then part.CastShadow = false end
	if not part.Parent then part.Parent = Workspace end
	return part
end

-- after `time`, the part is free for another effect. The caller must let go
-- of it by then; `tween` is stopped so it can't move the part's next life.
local function recycle(part: BasePart, time: number, tween: Tween?)
	task.delay(time, function()
		if tween then tween:Cancel() end
		if not part.Parent or FxKit.give(part) then return end
		if #pool >= POOL_MAX then part:Destroy() return end
		part:ClearAllChildren()
		part.Transparency = 1
		part.CFrame = PARKED
		table.insert(pool, part :: Part)
	end)
end

local function expandFade(part: BasePart, targetSize: Vector3, time: number)
	local tween = TweenService:Create(part, TweenInfo.new(time, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = targetSize, Transparency = 1,
	})
	tween:Play()
	recycle(part, time + 0.1, tween)
end

local ctx
local function swing(d)
	-- the attacker's own client already animated this swing; everyone else
	-- plays it on that player's character (EquipmentController)
	local Players = game:GetService("Players")
	if not d.userId or d.userId == Players.LocalPlayer.UserId then return end
	local plr = Players:GetPlayerByUserId(d.userId)
	if plr and plr.Character and ctx and ctx.playSwingFor then
		ctx.playSwingFor(plr.Character)
	end
end

local function roll(d)
	-- the roller's own client already played it
	local Players = game:GetService("Players")
	if not d.userId or d.userId == Players.LocalPlayer.UserId then return end
	local plr = Players:GetPlayerByUserId(d.userId)
	if plr and plr.Character and ctx and ctx.playRollFor then
		ctx.playRollFor(plr.Character)
	end
end

local Players = game:GetService("Players")
-- a short camera shake, stronger the closer the player is
local function shake(at: Vector3, strength: number, radius: number)
	local cam = Workspace.CurrentCamera
	local char = Players.LocalPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not cam or not root then return end
	if Players.LocalPlayer:GetAttribute("OptShake") == false then return end
	local k = math.clamp(1 - (root.Position - at).Magnitude / (radius * 2.5), 0, 1) * strength
	if k <= 0 then return end
	local t0 = os.clock()
	onFrame(function(): any
		local a = (os.clock() - t0) / 0.4
		if a >= 1 then return false end
		local amp = k * (1 - a)
		cam.CFrame = cam.CFrame * CFrame.Angles(
			math.rad((math.random() - 0.5) * 2.4 * amp), math.rad((math.random() - 0.5) * 2.4 * amp), 0)
		return nil
	end)
end

-- ===== class abilities =====================================================
-- Each ability plays a whole-body move on the caster (EquipmentController) and
-- draws its effect in the caster's class colour.
local PlayersS = game:GetService("Players")

local TEX_SPARK = "rbxasset://textures/particles/sparkles_main.dds"
local TEX_FIRE = Tex.flame
local TEX_SMOKE = Tex.smoke

local function casterOf(d): (Model?, BasePart?)
	local plr = d.userId and PlayersS:GetPlayerByUserId(d.userId)
	local char = plr and plr.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	return char, root
end

-- the class colour, lifted if it's too dark to glow
local function tintOf(d, fallback: Color3): Color3
	local c = d.color or fallback
	local lum = 0.3 * c.R + 0.59 * c.G + 0.11 * c.B
	if lum < 0.4 then c = c:Lerp(Color3.fromRGB(170, 130, 255), 0.55) end
	return c
end

-- a point in the world to hang particles or a light on: cheaper than a part
local function pointAt(at: Vector3): Attachment
	local a = Instance.new("Attachment")
	a.Name = "FxPoint"
	a.Parent = Workspace.Terrain
	a.WorldPosition = at
	return a
end

-- a one-shot particle burst from a hidden point
local function burst(at: Vector3, count: number, props)
	local anchor = pointAt(at)
	local pe = Instance.new("ParticleEmitter")
	pe.Rate = 0
	pe.LightInfluence = 0
	pe.Rotation = NumberRange.new(0, 360)
	pe.RotSpeed = NumberRange.new(-120, 120)
	pe.SpreadAngle = Vector2.new(180, 180)
	for k, v in props do (pe :: any)[k] = v end
	FxKit.dress(pe)
	pe.Parent = anchor
	if Perf.low() then count = math.ceil(count * 0.5) end
	pe:Emit(count)
	Debris:AddItem(anchor, math.max(2.5, pe.Lifetime.Max + 0.1))
	return pe
end

-- a picture on the ground, by default a ring of dust and pushed air; it grows and
-- fades like any part (see FxKit.plate)
local function flatRing(at: Vector3, size: number, color: Color3, transparency: number, pic: string?): BasePart
	return FxKit.plate(pic or "shock", at, size, color, transparency)
end

local function flash(at: Vector3, color: Color3, range: number, time: number)
	if Perf.low() then return end -- dynamic lights are the costliest thing on phones
	local holder = pointAt(at)
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = range
	light.Brightness = 4
	light.Parent = holder
	TweenService:Create(light, TweenInfo.new(time), { Brightness = 0 }):Play()
	Debris:AddItem(holder, time + 0.1)
end

-- the heroes are left out of the ground checks; the list is re-read ten times a
-- second at most, as some effects ask for the ground every frame
local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Exclude
local groundListAt = -math.huge
local function groundBelow(at: Vector3): Vector3
	local now = os.clock()
	if now - groundListAt > 0.1 then
		groundListAt = now
		local chars = {}
		for _, p in PlayersS:GetPlayers() do if p.Character then table.insert(chars, p.Character) end end
		groundParams.FilterDescendantsInstances = chars
	end
	local hit = Workspace:Raycast(at + Vector3.new(0, 4, 0), Vector3.new(0, -30, 0), groundParams)
	return hit and hit.Position or (at - Vector3.new(0, 3, 0))
end

-- a mark left on the ground: it opens, stays `hold` seconds and fades
local HEIGHT = { scorch = 0.05, cracks = 0.07, frost = 0.09, magma = 0.12, rune = 0.15, swirl = 0.18 } -- which lies on which
local function mark(pic: string, ground: Vector3, size: number, hold: number, fadeTime: number, color: Color3?, transparency: number?): BasePart
	local p = FxKit.plate(pic, ground + Vector3.new(0, (HEIGHT[pic] or 0.1) + math.random() * 0.02, 0), size * 0.35, color, transparency)
	TweenService:Create(p, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = Vector3.new(0.05, size, size) }):Play()
	task.delay(hold, function()
		if not p.Parent then return end
		local out = TweenService:Create(p, TweenInfo.new(fadeTime, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Transparency = 1 })
		out:Play()
		recycle(p, fadeTime + 0.05, out)
	end)
	return p
end

local function sizes(a: number, b: number): NumberSequence
	return NumberSequence.new({ NumberSequenceKeypoint.new(0, a), NumberSequenceKeypoint.new(1, b) })
end

-- a blast: rolling fire that turns to smoke. Without `fire`, a burst of
-- glowing smoke in the caster's colour instead
local function boom(at: Vector3, radius: number, color: Color3, fire: boolean?)
	local n = math.clamp(math.ceil(radius / 2.2), 3, 8)
	burst(at, 1, { Texture = Tex.glow, Color = ColorSequence.new(Color3.new(1, 1, 1):Lerp(color, 0.35)), LightEmission = 1, ZOffset = 1,
		Size = sizes(math.min(10, radius * 0.9), 2), Lifetime = NumberRange.new(0.18), Speed = NumberRange.new(0), Transparency = NumberSequence.new(0.1, 1) })
	if fire then
		burst(at, n, { Texture = Tex.fireball, LightEmission = 0.2, Brightness = 1.6,
			Size = sizes(math.min(9, radius * 0.75), math.min(10, radius * 1.15)), Lifetime = NumberRange.new(0.7, 1.05),
			Speed = NumberRange.new(radius * 0.6, radius * 2), Drag = 4, RotSpeed = NumberRange.new(-25, 25), Acceleration = Vector3.new(0, 5, 0) })
	else
		burst(at, n + 2, { Texture = Tex.smoke, Color = ColorSequence.new(color:Lerp(Color3.new(1, 1, 1), 0.3), color:Lerp(Color3.new(0, 0, 0), 0.35)), LightEmission = 0.3, Brightness = 1.5,
			Size = sizes(math.min(6, radius * 0.35), math.min(7, radius * 0.8)), Lifetime = NumberRange.new(0.45, 0.75),
			Speed = NumberRange.new(radius * 0.8, radius * 2.4), Drag = 4, Transparency = NumberSequence.new(0.1, 0.7) })
	end
end

-- hot specks that fly out and fall
local function embers(at: Vector3, count: number, speed: number)
	burst(at, count, { Texture = Tex.ember, LightEmission = 1, Brightness = 3, Orientation = Enum.ParticleOrientation.VelocityParallel,
		Rotation = NumberRange.new(0), RotSpeed = NumberRange.new(0), Size = sizes(0.9, 0.1), Lifetime = NumberRange.new(0.5, 1.2),
		Speed = NumberRange.new(speed * 0.4, speed), Acceleration = Vector3.new(0, -45, 0), SpreadAngle = Vector2.new(75, 75),
		EmissionDirection = Enum.NormalId.Top })
end

-- broken stone thrown out of the ground: it flies, lands, lies there and sinks
local function chunks(ground: Vector3, count: number, speed: number, size: number, props: { [string]: any })
	if Perf.low() then count = math.ceil(count * 0.5) end
	local parts: { BasePart }, spots: { CFrame }, moves = {}, {}, {}
	for i = 1, count do
		local s = size * (0.5 + math.random() * 0.9)
		local p = FxKit.shape("Rock", Vector3.new(s, s * (0.6 + math.random() * 0.4), s * (0.7 + math.random() * 0.4)), props)
		if not p then return end
		local ang, out = (i + math.random()) / count * math.pi * 2, speed * (0.35 + math.random() * 0.5)
		parts[i] = p
		moves[i] = { v = Vector3.new(math.cos(ang) * out, speed * (0.8 + math.random() * 0.6), math.sin(ang) * out),
			spin = Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * 22, half = s * 0.25, rest = nil :: CFrame? }
		p.CFrame = CFrame.new(ground)
	end
	local t0 = os.clock()
	onFrame(function(): any
		local t = os.clock() - t0
		if t > 1.9 then
			for _, p in parts do recycle(p, 0) end
			return false
		end
		local sink = math.max(0, t - 1.4) * 2 * size
		for i, m in moves do
			local at = m.rest
			if not at then
				local p = ground + m.v * t + Vector3.new(0, -45 * t * t, 0)
				at = CFrame.new(p) * CFrame.Angles(m.spin.X * t, m.spin.Y * t, m.spin.Z * t)
				if p.Y <= ground.Y + m.half and t > 0.1 then
					at = CFrame.new(p.X, ground.Y + m.half, p.Z) * (at :: CFrame).Rotation
					m.rest = at
				end
			end
			spots[i] = (at :: CFrame) - Vector3.new(0, sink, 0)
		end
		Workspace:BulkMoveTo(parts, spots, Enum.BulkMoveMode.FireCFrameChanged)
		return nil
	end)
end

local STONE = { Material = Enum.Material.Slate, Color = Color3.fromRGB(74, 65, 58) }

-- a slash plate lying flat, its arc bulging forward
local SLASH_FLAT = CFrame.Angles(0, math.rad(90), 0) * CFrame.Angles(0, 0, math.rad(90))

-- Whirlwind: two turns with the weapon out; torn wind circles the hero, widening,
-- and dust leaves the ground with each of the two hits
local function whirlwind(d)
	local char, root = casterOf(d)
	if char and ctx and ctx.playAbilityFor then ctx.playAbilityFor(char, "Whirlwind") end
	local origin = root and root.Position or (d.cframe and d.cframe.Position)
	if not origin then return end
	local color = tintOf(d, Color3.fromRGB(210, 235, 255))
	-- blade sweeps: two crescents chasing each other round the hero
	local cuts = {}
	for i = 1, 2 do cuts[i] = FxKit.plate("slash", origin, 18, i == 1 and Color3.new(1, 1, 1) or color, 0) end
	-- the wind, in layers that turn at their own pace
	local layers = {}
	for i = 1, Perf.low() and 2 or 4 do
		layers[i] = { part = FxKit.plate("swirl", origin, 6, i % 2 == 0 and color or color:Lerp(Color3.new(1, 1, 1), 0.6), 0.2),
			h = -2.4 + i * 0.95, turn = 9 + i * 2.5, wide = 15 + (i % 3) * 5, a0 = i * 1.7 }
	end
	local t0 = os.clock()
	onFrame(function(): any
		local a = (os.clock() - t0) / 0.8
		local center = root and root.Parent and root.Position or origin
		if a >= 1 then
			for _, l in layers do recycle(l.part, 0) end
			for _, c in cuts do recycle(c, 0) end
			return false
		end
		for i, c in cuts do
			local w = 16 + a * 10
			c.Size = Vector3.new(0.05, w, w)
			c.CFrame = CFrame.new(center + Vector3.new(0, 0.6 - i * 0.5, 0)) * CFrame.Angles(math.rad(i * 10 - 15), -a * 13 + i * math.pi, 0) * CFrame.new(0, 0, -w * 0.275) * SLASH_FLAT
			c.Transparency = math.max(0, a * 1.6 - 0.6)
		end
		for i, l in layers do
			local w = 7 + (l.wide * 1.5 - 7) * (1 - (1 - a) * (1 - a))
			l.part.Size = Vector3.new(0.05, w, w)
			l.part.CFrame = CFrame.new(center + Vector3.new(0, l.h + a * 1.2, 0)) * CFrame.Angles(math.rad(4 * (i % 2 * 2 - 1)), l.a0 + a * l.turn, 0) * CFrame.Angles(0, 0, math.rad(90))
			l.part.Transparency = 0.15 + 0.85 * a * a
		end
		return nil
	end)
	-- the two hits: a ring of air over the ground and kicked-up dust
	for pulse = 0, 1 do
		task.delay(0.1 + pulse * 0.28, function()
			local center = root and root.Parent and root.Position or origin
			local ground = groundBelow(center)
			local ring = flatRing(ground + Vector3.new(0, 0.15, 0), 4, color, 0.35)
			expandFade(ring, Vector3.new(0.05, 32, 32), 0.45)
			burst(ground + Vector3.new(0, 0.5, 0), 14, {
				Texture = TEX_SMOKE, Color = ColorSequence.new(Color3.fromRGB(150, 138, 124)), LightInfluence = 0.7,
				Size = sizes(1.5, 4), Transparency = NumberSequence.new(0.35, 0.8),
				Lifetime = NumberRange.new(0.5, 0.9), Speed = NumberRange.new(16, 26), Drag = 2,
				SpreadAngle = Vector2.new(5, 180), EmissionDirection = Enum.NormalId.Front, Acceleration = Vector3.new(0, 4, 0),
			})
			flash(center, color, 18, 0.3)
			if pulse == 1 then shake(center, 0.35, 16) end
		end)
	end
end

-- a ball of cracked crust and molten rock, burning as it goes; falls from
-- `start` to `dest` in `time`, then calls `done`
local function lavaFall(start: Vector3, dest: Vector3, across: number, time: number, done: () -> ())
	local rock = FxKit.shape("LavaBall", across) or quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.one * across,
		Material = Enum.Material.CrackedLava, Color = Color3.fromRGB(255, 120, 40), CastShadow = false })
	rock.Position = start
	local low = Perf.low()
	local function trail(props): ()
		local pe = Instance.new("ParticleEmitter")
		pe.LightInfluence = 0
		pe.Rotation = NumberRange.new(0, 360)
		for k, v in props do (pe :: any)[k] = v end
		FxKit.dress(pe)
		pe.Parent = rock
	end
	trail({ Texture = Tex.fireball, LightEmission = 0.1, Brightness = 1.2, Size = sizes(math.min(10, across * 1.1), across * 0.4),
		Lifetime = NumberRange.new(0.3, 0.5), Rate = low and 70 or 140, Speed = NumberRange.new(1, 4), RotSpeed = NumberRange.new(-60, 60) })
	trail({ Texture = Tex.ember, LightEmission = 1, Brightness = 3, Size = sizes(0.8, 0.1), Orientation = Enum.ParticleOrientation.VelocityParallel,
		Rotation = NumberRange.new(0), Lifetime = NumberRange.new(0.3, 0.7), Rate = low and 30 or 80, Speed = NumberRange.new(4, 14), SpreadAngle = Vector2.new(180, 180) })
	if not low then
		local light = Instance.new("PointLight")
		light.Color, light.Range, light.Brightness = Color3.fromRGB(255, 130, 50), across * 6, 5
		light.Parent = rock
	end
	local spin = CFrame.Angles(math.random() * 6, math.random() * 6, 0)
	local t0 = os.clock()
	onFrame(function(): any
		local a = math.min(1, (os.clock() - t0) / time)
		if a >= 1 or not rock.Parent then
			recycle(rock, 0)
			done()
			return false
		end
		rock.CFrame = CFrame.new(start:Lerp(dest, a * a)) * CFrame.Angles(a * 5, a * 3, 0) * spin
		return nil
	end)
end

-- Meteor: the caster lifts a small ball of lava overhead and hurls it skyward; a
-- burning circle marks the spot, and a great one falls onto it: fire, flying
-- stone, burnt ground and lava that cools in its cracks
local function meteor(d)
	local cf = d.cframe
	if not cf then return end
	local char, root = casterOf(d)
	if char and ctx and ctx.playAbilityFor then ctx.playAbilityFor(char, "Meteor") end
	local fire = Color3.fromRGB(255, 140, 50)
	local color = fire:Lerp(tintOf(d, fire), 0.45)
	local ground = groundBelow(cf.Position)

	-- the circle, turning as it fills with heat
	local rune = FxKit.plate("rune", ground + Vector3.new(0, 0.12, 0), 6, color, 0.7)
	local heat = FxKit.plate("magma", ground + Vector3.new(0, 0.16, 0), 6, nil, 1)
	local flat = CFrame.Angles(0, 0, math.rad(90))
	TweenService:Create(rune, TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Size = Vector3.new(0.05, 28, 28), Transparency = 0 }):Play()
	TweenService:Create(rune, TweenInfo.new(0.6, Enum.EasingStyle.Linear), { CFrame = CFrame.new(ground + Vector3.new(0, 0.12, 0)) * CFrame.Angles(0, 1.4, 0) * flat }):Play()
	TweenService:Create(heat, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Size = Vector3.new(0.05, 22, 22), Transparency = 0.35 }):Play()

	-- the ball in the caster's raised hands
	if root then
		local orb = FxKit.shape("LavaBall", 0.4)
		if orb then
			if not Perf.low() then
				local light = Instance.new("PointLight"); light.Color = fire; light.Range = 14; light.Brightness = 3; light.Parent = orb
			end
			local pe = Instance.new("ParticleEmitter")
			pe.Texture = Tex.flame
			pe.LightEmission, pe.LightInfluence, pe.Brightness = 1, 0, 2
			pe.Size, pe.Lifetime, pe.Rate = sizes(1.5, 0.5), NumberRange.new(0.2, 0.32), 26
			pe.Speed, pe.EmissionDirection = NumberRange.new(2, 4), Enum.NormalId.Top
			FxKit.dress(pe)
			pe.Parent = orb
			local t0, size = os.clock(), orb.Size.Y
			onFrame(function(): any
				local a = os.clock() - t0
				if not root.Parent or not orb.Parent or a > 0.62 then recycle(orb, 0) return false end
				local rise = math.max(0, a - 0.42)
				local s = a < 0.3 and size + (2.4 - size) * math.sin(a / 0.3 * math.pi / 2) or 2.4 - rise * 6
				orb.Size = Vector3.one * math.max(0.3, s)
				orb.CFrame = CFrame.new(root.Position + Vector3.new(0, 4.2 + rise * rise * 650, 0)) * CFrame.Angles(a * 4, a * 7, 0)
				return nil
			end)
		end
	end

	-- the meteor: from high above, a little behind the target, falling in
	local dir = d.from and Vector3.new(cf.Position.X - d.from.X, 0, cf.Position.Z - d.from.Z) or Vector3.zero
	dir = dir.Magnitude > 0.1 and dir.Unit or Vector3.xAxis
	task.delay(0.3, function()
		local dest = ground + Vector3.new(0, 1.5, 0)
		lavaFall(ground - dir * 22 + Vector3.new(0, 60, 0), dest, 7, 0.3, function()
			recycle(rune, 0)
			recycle(heat, 0)
			boom(dest + Vector3.new(0, 1.5, 0), 11, fire, true)
			expandFade(flatRing(ground + Vector3.new(0, 0.3, 0), 6, Color3.fromRGB(255, 190, 120), 0.1), Vector3.new(0.05, 44, 44), 0.5)
			embers(dest, 40, 55)
			burst(dest, 10, {
				Texture = TEX_SMOKE, Color = ColorSequence.new(Color3.fromRGB(74, 64, 58), Color3.fromRGB(40, 36, 34)),
				Size = sizes(3, 7), Transparency = NumberSequence.new(0.2, 0.7), LightInfluence = 0.6,
				Lifetime = NumberRange.new(1.4, 2.2), Speed = NumberRange.new(10, 20), Drag = 2.5, Acceleration = Vector3.new(0, 6, 0),
			})
			mark("scorch", ground, 27, 3.2, 2, nil, 0.18)
			mark("cracks", ground, 21, 3.2, 2)
			mark("magma", ground, 23, 1.2, 2.6)
			chunks(ground, 12, 32, 1.7, { Material = Enum.Material.Basalt, Color = Color3.fromRGB(62, 50, 45) })
			-- the ground burns on a while
			burst(ground + Vector3.new(0, 1.2, 0), 10, { Texture = TEX_FIRE, LightEmission = 1, Brightness = 2, Size = sizes(2.6, 1),
				Lifetime = NumberRange.new(0.8, 1.5), Speed = NumberRange.new(5, 14), Drag = 5, SpreadAngle = Vector2.new(8, 180), EmissionDirection = Enum.NormalId.Front,
				Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.6, 0.2), NumberSequenceKeypoint.new(1, 1) }) })
			flash(dest + Vector3.new(0, 2, 0), fire, 40, 0.8)
			shake(dest, 1, 18)
		end)
	end)
end

-- the look of the hero at `at`: their own body's shapes in light
local function ghostAt(char: Model, root: BasePart, at: Vector3, look: Vector3, color: Color3, transparency: number, life: number)
	local flatLook = Vector3.new(look.X, 0, look.Z)
	local base = CFrame.new(at) * CFrame.lookAt(Vector3.zero, flatLook.Magnitude > 0.01 and flatLook or Vector3.zAxis)
	local body = char:FindFirstChild("HeroBody") or char
	for _, p in body:GetDescendants() do
		if p:IsA("MeshPart") and p.Transparency < 1 then
			local g = p:Clone()
			g:ClearAllChildren()
			g.Name = "FxGhost"
			g.Anchored, g.CanCollide, g.CanQuery, g.CanTouch, g.CastShadow = true, false, false, false, false
			g.TextureID, g.Material, g.Color = "", Enum.Material.Neon, color
			g.Transparency = 0.45 + transparency * 0.6
			g.CFrame = base * root.CFrame:ToObjectSpace(p.CFrame)
			g.Parent = Workspace
			TweenService:Create(g, TweenInfo.new(life, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Transparency = 1 }):Play()
			Debris:AddItem(g, life + 0.05)
		end
	end
end

-- Dash: the hero lunges; a streak of light and a row of fading afterimages
-- mark the path, and a slash opens where they land
local function dash(d)
	local char, root = casterOf(d)
	if char and ctx and ctx.playAbilityFor then ctx.playAbilityFor(char, "Dash") end
	local from, to = d.from, d.to
	if not from and d.cframe then from = d.cframe.Position end
	if not from then return end
	to = to or from + (d.cframe and d.cframe.LookVector or Vector3.zAxis) * 28
	local color = tintOf(d, Color3.fromRGB(160, 120, 255))
	local path = to - from
	local len = path.Magnitude
	if len < 0.5 then return end

	-- the streak: torn air along the way they went
	FxKit.strip("streak", from + Vector3.new(0, 0.3, 0), to + Vector3.new(0, 0.3, 0), color, 5, 0.45)
	FxKit.strip("streak", from + Vector3.new(0, 0.6, 0), to + Vector3.new(0, 0.6, 0), Color3.new(1, 1, 1), 2, 0.3)

	-- afterimages of the hero along the path
	if char and root then
		local n = Perf.low() and 1 or 3
		for i = 1, n do ghostAt(char, root, from + path * (i / (n + 1)), path, color, 0.1 + i * 0.1, 0.3 + i * 0.07) end
	end

	-- puffs where they left and arrived, and a slash at the end
	for _, at in { from, to } do
		local ground = groundBelow(at)
		burst(ground + Vector3.new(0, 0.5, 0), 10, {
			Texture = TEX_SMOKE, Color = ColorSequence.new(Color3.fromRGB(140, 130, 120)),
			Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 3) }),
			Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 1) }),
			Lifetime = NumberRange.new(0.4, 0.6), Speed = NumberRange.new(8, 14),
		})
	end
	burst(to + Vector3.new(0, 1, 0), 18, {
		Texture = TEX_SPARK, Color = ColorSequence.new(Color3.new(1, 1, 1), color), LightEmission = 1,
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 0) }),
		Lifetime = NumberRange.new(0.3, 0.5), Speed = NumberRange.new(12, 20),
	})
	flash(to, color, 16, 0.3)
	if root and ctx and ctx.spawnArc then
		task.delay(0.1, function()
			ctx.spawnArc(root, { from = -80, to = 80, tilt = 12 }, 0.16, ColorSequence.new(color, Color3.new(1, 1, 1)), Color3.new(1, 1, 1))
		end)
	end
end

-- ===== the other seven class abilities =====================================
local function smokePuff(at: Vector3, count: number, color: Color3, size: number)
	burst(at, count, {
		Texture = TEX_SMOKE, Color = ColorSequence.new(color),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, size), NumberSequenceKeypoint.new(1, size * 2.6) }),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 1) }),
		Lifetime = NumberRange.new(0.45, 0.8), Speed = NumberRange.new(6, 12),
	})
end

local function sparks(at: Vector3, count: number, color: Color3, speed: number)
	burst(at, count, {
		Texture = TEX_SPARK, Color = ColorSequence.new(Color3.new(1, 1, 1), color), LightEmission = 1,
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 0) }),
		Lifetime = NumberRange.new(0.25, 0.5), Speed = NumberRange.new(speed * 0.6, speed),
	})
end

-- lightning between two points: one picture for the core, one for the light about it
local function bolt(a: Vector3, b: Vector3, color: Color3, width: number, _segs: number, _jitter: number, life: number)
	local wide = math.clamp((b - a).Magnitude * 0.2, 1.2, 9) * math.clamp(width / 0.4, 0.55, 1.3)
	FxKit.strip("bolt", a, b, Color3.new(1, 1, 1), wide, life)
	FxKit.strip("bolt", a, b, color, wide * 1.35, life * 1.25, 0.15)
end

-- Shadowstep: the hero dissolves into smoke, leaving a ghost, and steps out
-- of a second cloud behind the target, blade first
local function shadowstep(d)
	local char, root = casterOf(d)
	if char and ctx and ctx.playAbilityFor then ctx.playAbilityFor(char, "Shadowstep") end
	local from, to = d.from, d.to
	if not from or not to then return end
	local color = tintOf(d, Color3.fromRGB(150, 90, 230))
	local dark = Color3.fromRGB(40, 20, 60)
	if char and root then ghostAt(char, root, from, to - from, color, 0.3, 0.5) end
	smokePuff(groundBelow(from) + Vector3.new(0, 1.8, 0), 14, dark, 2)
	smokePuff(groundBelow(to) + Vector3.new(0, 1.8, 0), 14, dark, 2)
	mark("swirl", groundBelow(to), 11, 0.1, 0.5, color, 0.2)
	sparks(to + Vector3.new(0, 2, 0), 14, color, 14)
	-- a faint thread of shadow between the two
	FxKit.strip("streak", from + Vector3.new(0, 1, 0), to + Vector3.new(0, 1, 0), color, 3, 0.35)
	flash(to, color, 14, 0.35)
	if root and ctx and ctx.spawnArc then
		task.delay(0.12, function()
			ctx.spawnArc(root, { from = 60, to = -60, tilt = -70 }, 0.14, ColorSequence.new(color, Color3.new(1, 1, 1)), Color3.new(1, 1, 1))
		end)
	end
end

-- Frost Nova: the hands slam down and a ring of ice spikes bursts out of the
-- ground, with a sheet of frost and a cold mist
local function frostNova(d)
	local char, root = casterOf(d)
	-- the Awakened echo bursts again without a second slam
	if char and ctx and ctx.playAbilityFor and not d.echo then ctx.playAbilityFor(char, "FrostNova") end
	local at = (root and root.Position) or (d.cframe and d.cframe.Position)
	if not at then return end
	local ice = Color3.fromRGB(170, 225, 255)
	local deep = Color3.fromRGB(80, 160, 230)
	task.delay(0.28, function()
		local ground = groundBelow(at)
		-- frost creeps over the stone, and the cold goes out in a ring
		mark("frost", ground, 31, 1.9, 1.4)
		if not d.echo then mark("frost", ground, 20, 1.6, 1.2, nil, 0.25) end
		expandFade(flatRing(ground + Vector3.new(0, 0.3, 0), 4, Color3.fromRGB(200, 235, 255), 0.1), Vector3.new(0.05, 38, 38), 0.45)
		-- spikes in two rings, rising fast and sinking slowly
		local low = Perf.low()
		for r = 1, 2 do
			local count = r == 1 and (low and 6 or 9) or (low and 9 or 15)
			local radius = r == 1 and 6.5 or 12.5
			for i = 1, count do
				local ang = (i + r * 0.5) / count * math.pi * 2 + math.random() * 0.25
				local h = (r == 1 and 5.5 or 3.8) + math.random() * 2
				local w = h * (0.28 + math.random() * 0.14)
				local base = ground + Vector3.new(math.cos(ang) * radius, -0.2, math.sin(ang) * radius)
				-- they lean outward, away from the hands that called them
				local lean = CFrame.new(base) * CFrame.Angles(0, -ang, 0) * CFrame.Angles(0, 0, math.rad(-8 - math.random() * 22)) * CFrame.Angles(0, math.random() * 6, 0)
				local spike = FxKit.shape("Spike", Vector3.new(w, 0.2, w), { Material = Enum.Material.Ice, MaterialVariant = "",
					Color = i % 3 == 0 and Color3.fromRGB(165, 215, 250) or Color3.fromRGB(90, 160, 225), Transparency = 0.12 })
				-- the light inside it
				local core = not low and i % 2 == 1 and FxKit.shape("Spike", Vector3.new(w, 0.2, w) * 0.6, { Material = Enum.Material.Neon, MaterialVariant = "", Color = deep, Transparency = 0.55 }) or nil
				for _, p in { spike, core } :: { BasePart? } do
					if not p then continue end
					local k = p == core and 0.8 or 1
					p.CFrame = lean
					local up = TweenInfo.new(0.13, Enum.EasingStyle.Back, Enum.EasingDirection.Out, 0, false, (r - 1) * 0.07)
					TweenService:Create(p, up, { Size = Vector3.new(w * k, h * k, w * k), CFrame = lean * CFrame.new(0, h * k * 0.45, 0) }):Play()
					task.delay(1.2 + math.random() * 0.4, function()
						if not p.Parent then return end
						local down = TweenService:Create(p, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
							Size = Vector3.new(w * 0.5, 0.2, w * 0.5), CFrame = lean, Transparency = 1 })
						down:Play()
						recycle(p, 0.65, down)
					end)
				end
			end
		end
		local mist = burst(ground + Vector3.new(0, 0.8, 0), 14, {
			Texture = TEX_SMOKE, Color = ColorSequence.new(Color3.fromRGB(150, 190, 225)),
			Size = sizes(2, 5), Transparency = NumberSequence.new(0.45, 0.85), Drag = 1.5,
			Lifetime = NumberRange.new(0.9, 1.5), Speed = NumberRange.new(14, 24), SpreadAngle = Vector2.new(6, 180), EmissionDirection = Enum.NormalId.Front,
		})
		sparks(ground + Vector3.new(0, 2, 0), 24, ice, 22)
		mist.LightInfluence = 1
		flash(ground + Vector3.new(0, 3, 0), ice, 20, 0.35)
		shake(at, 0.5, 18)
	end)
end

-- Skullsplitter Leap: dust at take-off, then the crash: a crater, cracks,
-- flying rock and a shockwave
local function leap(d)
	local char, root = casterOf(d)
	local from, to = d.from, d.to
	if not from or not to then return end
	local dist = Vector3.new(to.X - from.X, 0, to.Z - from.Z).Magnitude
	if char and ctx and ctx.playAbilityFor then ctx.playAbilityFor(char, "Leap", dist) end
	local color = tintOf(d, Color3.fromRGB(230, 90, 60))
	smokePuff(groundBelow(from) + Vector3.new(0, 0.6, 0), 12, Color3.fromRGB(140, 125, 110), 1.2)
	task.delay(0.42, function()
		local ground = groundBelow(to)
		local reach = d.wide and 38 or 28
		expandFade(flatRing(ground + Vector3.new(0, 0.25, 0), 3, color, 0.1), Vector3.new(0.05, reach, reach), 0.4)
		expandFade(flatRing(ground + Vector3.new(0, 0.5, 0), 4, Color3.fromRGB(170, 152, 130), 0.2), Vector3.new(0.05, reach * 0.8, reach * 0.8), 0.65)
		-- the ground gives way: a broken bowl, its rim of slabs, a glow deep in it
		mark("cracks", ground, reach * 0.85, 2.2, 1.6)
		mark("magma", ground, reach * 0.5, 0.15, 0.9, color:Lerp(Color3.new(1, 1, 1), 0.4), 0.15)
		local slabs = Perf.low() and 5 or 9
		for i = 1, slabs do
			local ang = i / slabs * math.pi * 2 + math.random() * 0.4
			local out, h = 4 + math.random() * 1.8, 2 + math.random() * 1.6
			local cf = CFrame.new(ground + Vector3.new(math.cos(ang) * out, 0, math.sin(ang) * out)) * CFrame.Angles(0, -ang, 0) * CFrame.Angles(0, 0, math.rad(-38 - math.random() * 18))
			local slab = FxKit.shape("Rock", Vector3.new(1, h * 1.3, 2.4 + math.random()), STONE)
			if slab then
				slab.CFrame = cf * CFrame.new(0, -h, 0)
				TweenService:Create(slab, TweenInfo.new(0.1, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { CFrame = cf * CFrame.new(0, h * 0.2, 0) }):Play()
				task.delay(1.8 + math.random() * 0.4, function()
					if not slab.Parent then return end
					local down = TweenService:Create(slab, TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { CFrame = cf * CFrame.new(0, -h, 0) })
					down:Play()
					recycle(slab, 0.75, down)
				end)
			end
		end
		chunks(ground, 9, 30, 1.3, STONE)
		smokePuff(ground + Vector3.new(0, 1, 0), 22, Color3.fromRGB(150, 135, 115), 2)
		sparks(ground + Vector3.new(0, 1.5, 0), 20, color, 24)
		flash(ground + Vector3.new(0, 3, 0), color, 26, 0.4)
		shake(to, 0.9, 20)
	end)
end

-- Thousand Cuts: five quick spear streaks, then a long final thrust
local function flurry(d)
	local char, root = casterOf(d)
	if char and ctx and ctx.playAbilityFor then ctx.playAbilityFor(char, "Flurry") end
	if not root then return end
	local color = tintOf(d, Color3.fromRGB(120, 200, 255))
	for i = 1, 6 do
		task.delay(0.05 + (i - 1) * 0.1, function()
			if not root.Parent then return end
			local last = i == 6
			local len = last and 15 or 12
			local off = last and Vector3.zero or Vector3.new((math.random() - 0.5) * 2.4, (math.random() - 0.5) * 1.6, 0)
			local cf = root.CFrame * CFrame.new(off + Vector3.new(0.6, 0.6, -2 - len / 2))
			local w = last and 3.4 or 1.8
			local a, b = (cf * CFrame.new(0, 0, len / 2)).Position, (cf * CFrame.new(0, 0, -len * 0.6)).Position
			FxKit.strip("streak", a, b, Color3.new(1, 1, 1), w, last and 0.32 or 0.16)
			FxKit.strip("streak", a, b, color, w * 1.8, last and 0.4 or 0.2, 0.2)
			local tip = (root.CFrame * CFrame.new(off + Vector3.new(0.6, 0.6, -2 - len))).Position
			sparks(tip, last and 16 or 4, color, last and 22 or 10)
			if last then
				local ring = FxKit.plate("shock", tip, 3, color, 0.1)
				ring.CFrame = CFrame.lookAt(tip, tip + root.CFrame.LookVector) * CFrame.Angles(0, math.rad(-90), 0)
				expandFade(ring, Vector3.new(0.05, 11, 11), 0.3)
				flash(tip, color, 16, 0.3)
				shake(tip, 0.35, 12)
			end
		end)
	end
end

-- Fan the Hammer: a muzzle flash and smoke for each of six shots
local function fan(d)
	local char, root = casterOf(d)
	if char and ctx and ctx.playAbilityFor then ctx.playAbilityFor(char, "Fan") end
	if not root then return end
	local color = Color3.fromRGB(255, 200, 110)
	for i = 1, 6 do
		task.delay((i - 1) * 0.06, function()
			if not root.Parent then return end
			local ang = math.rad(-30 + (i - 1) * 12)
			local muzzle = root.CFrame * CFrame.new(1, 0.9, -3.2)
			local dirCf = CFrame.lookAt(muzzle.Position, muzzle.Position + (root.CFrame * CFrame.Angles(0, -ang, 0)).LookVector)
			local mouth = dirCf.Position
			burst(mouth, 2, { Texture = Tex.fireball, LightEmission = 0.7, Brightness = 3, Size = sizes(1.6, 2.6), Lifetime = NumberRange.new(0.16, 0.24),
				Speed = NumberRange.new(0, 2) })
			burst(mouth, 1, { Texture = Tex.glow, Color = ColorSequence.new(color), LightEmission = 1, Size = sizes(3.4, 1), Lifetime = NumberRange.new(0.08), Speed = NumberRange.new(0) })
			FxKit.strip("streak", mouth, (dirCf * CFrame.new(0, 0, -9)).Position, color, 1.3, 0.1)
			smokePuff(muzzle.Position, 3, Color3.fromRGB(180, 175, 165), 0.6)
			flash(muzzle.Position, color, 12, 0.08)
		end)
	end
	shake(root.Position, 0.25, 8)
end

-- Soul Harvest: a full-circle sweep in deathly green, with the ground ring
-- pulling inward
local function soulHarvest(d)
	local char, root = casterOf(d)
	if char and ctx and ctx.playAbilityFor then ctx.playAbilityFor(char, "SoulHarvest") end
	if not root then return end
	local color = Color3.fromRGB(120, 255, 170)
	local dark = Color3.fromRGB(30, 60, 45)
	task.delay(0.13, function()
		if not root.Parent or not ctx or not ctx.spawnArc then return end
		ctx.spawnArc(root, { from = 180, to = -180, tilt = 4 }, 0.38, ColorSequence.new(color, dark), Color3.new(1, 1, 1))
	end)
	task.delay(0.3, function()
		if not root.Parent then return end
		local ground = groundBelow(root.Position)
		-- the ring closes inward: the pull
		local ring = flatRing(ground + Vector3.new(0, 0.3, 0), 30, Color3.fromRGB(90, 230, 150), 0.1, "swirl")
		TweenService:Create(ring, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			Size = Vector3.new(0.05, 4, 4), Transparency = 0.7, CFrame = ring.CFrame * CFrame.Angles(2.6, 0, 0),
		}):Play()
		recycle(ring, 0.38)
		mark("scorch", ground, 30, 0.5, 1, Color3.fromRGB(120, 255, 180), 0.1)
		mark("rune", ground, 20, 0.35, 0.7, color, 0.25)
		burst(ground + Vector3.new(0, 1.5, 0), 24, {
			Texture = TEX_SMOKE, Color = ColorSequence.new(dark, Color3.fromRGB(10, 20, 15)),
			Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 2.5), NumberSequenceKeypoint.new(1, 1) }),
			Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.4), NumberSequenceKeypoint.new(1, 1) }),
			Lifetime = NumberRange.new(0.5, 0.8), Speed = NumberRange.new(12, 18),
		})
		flash(ground + Vector3.new(0, 3, 0), color, 22, 0.4)
		shake(root.Position, 0.4, 15)
	end)
end

-- the reaped souls: green wisps fly from the struck to the reaper
local function souls(d)
	local _, root = casterOf(d)
	local pts = d.points
	if not root or type(pts) ~= "table" then return end
	local color = Color3.fromRGB(140, 255, 180)
	for i, p in pts do
		if typeof(p) == "Vector3" then
			local wisp = quickPart({ Size = Vector3.new(0.9, 0.9, 0.9), Transparency = 1, CastShadow = false, Position = p + Vector3.new(0, 2, 0) })
			-- a face in the mist
			local face = Instance.new("ParticleEmitter")
			face.Texture, face.Color = Tex.wisp, ColorSequence.new(color)
			face.LightEmission, face.LightInfluence, face.Brightness = 1, 0, 2
			face.Size, face.Lifetime, face.Speed = NumberSequence.new(2.6, 1.6), NumberRange.new(0.8), NumberRange.new(0)
			face.Rate, face.LockedToPart = 0, true
			face.Parent = wisp
			face:Emit(1)
			local a0 = Instance.new("Attachment"); a0.Position = Vector3.new(0, 0.4, 0); a0.Parent = wisp
			local a1 = Instance.new("Attachment"); a1.Position = Vector3.new(0, -0.4, 0); a1.Parent = wisp
			local trail = Instance.new("Trail")
			trail.Attachment0, trail.Attachment1 = a0, a1
			trail.Texture, trail.TextureMode = Tex.streak, Enum.TextureMode.Stretch
			trail.Color = ColorSequence.new(color, Color3.fromRGB(30, 90, 60))
			trail.Transparency = NumberSequence.new(0.2, 1)
			trail.Lifetime = 0.3
			trail.LightEmission = 1
			trail.Parent = wisp
			local start = wisp.Position
			local side = Vector3.new(math.random() - 0.5, 0.6, math.random() - 0.5) * 8
			local t0 = os.clock() + i * 0.03
			onFrame(function(): any
				local a = (os.clock() - t0) / 0.5
				if a < 0 then return nil end
				if a >= 1 or not root.Parent then
					wisp:Destroy()
					return false
				end
				local target = root.Position + Vector3.new(0, 1, 0)
				local mid = (start + target) / 2 + side
				local s = a * a
				wisp.Position = (start:Lerp(mid, s)):Lerp(mid:Lerp(target, s), s)
				return nil
			end)
			Debris:AddItem(wisp, 1)
		end
	end
	task.delay(0.5, function()
		if not root.Parent then return end
		sparks(root.Position, 16, color, 8)
		flash(root.Position, color, 12, 0.4)
	end)
end

-- Thunderstorm: the sky darkens over the hero; strikes arrive as Lightning
local function storm(d)
	local char, root = casterOf(d)
	if char and ctx and ctx.playAbilityFor then ctx.playAbilityFor(char, "Storm") end
	if not root then return end
	local color = tintOf(d, Color3.fromRGB(140, 190, 255))
	local center = root.Position + Vector3.new(0, 20, 0)
	local stay = 1.4 + (d.strikes or 6) * 0.16
	burst(center, 20, { Texture = TEX_SMOKE, Color = ColorSequence.new(Color3.fromRGB(62, 66, 84), Color3.fromRGB(34, 36, 48)), LightInfluence = 0.3,
		Size = sizes(5, 6.7), Lifetime = NumberRange.new(stay, stay + 0.5), Speed = NumberRange.new(10, 44), Drag = 3.5, SpreadAngle = Vector2.new(6, 180), EmissionDirection = Enum.NormalId.Front,
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(0.15, 0.05), NumberSequenceKeypoint.new(1, 0.3) }),
		RotSpeed = NumberRange.new(-12, 12) })
	-- light runs through the clouds
	for i = 1, Perf.low() and 3 or 7 do
		task.delay(0.25 + i * stay / 9, function()
			local a = math.random() * 6.28
			local p = center + Vector3.new(math.cos(a) * 9, math.random() * 2 - 1, math.sin(a) * 9)
			FxKit.strip("bolt", p, center + Vector3.new(math.cos(a + 2) * 6, 0, math.sin(a + 2) * 6), color, 3, 0.2)
			burst(p, 1, { Texture = Tex.glow, Color = ColorSequence.new(color), LightEmission = 1, Size = sizes(9, 9), Lifetime = NumberRange.new(0.14), Speed = NumberRange.new(0), Transparency = NumberSequence.new(0.45, 1) })
		end)
	end
	-- the raised hands crackle
	burst(root.Position + Vector3.new(0, 4, 0), 18, {
		Texture = TEX_SPARK, Color = ColorSequence.new(Color3.new(1, 1, 1), color), LightEmission = 1,
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.4), NumberSequenceKeypoint.new(1, 0) }),
		Lifetime = NumberRange.new(0.2, 0.4), Speed = NumberRange.new(6, 12),
	})
	bolt(root.Position + Vector3.new(0, 4.5, 0), center, color, 0.3, 4, 1.5, 0.25)
end

-- one lightning strike from the sky
local function lightning(d)
	local cf = d.cframe
	if not cf then return end
	local color = Color3.fromRGB(150, 200, 255)
	local ground = groundBelow(cf.Position)
	bolt(ground + Vector3.new(math.random(-3, 3), 38, math.random(-3, 3)), ground, color, 0.5, 7, 3, 0.28)
	local ring = flatRing(ground + Vector3.new(0, 0.25, 0), 2, Color3.new(1, 1, 1), 0.1)
	expandFade(ring, Vector3.new(0.05, 11, 11), 0.3)
	mark("scorch", ground, 8, 1, 1.2)
	mark("magma", ground, 7, 0.05, 0.55, color, 0)
	burst(ground + Vector3.new(0, 1, 0), 1, { Texture = Tex.glow, Color = ColorSequence.new(color), LightEmission = 1, Size = sizes(8, 3), Lifetime = NumberRange.new(0.16), Speed = NumberRange.new(0) })
	smokePuff(ground + Vector3.new(0, 0.8, 0), 4, Color3.fromRGB(110, 112, 125), 1)
	sparks(ground + Vector3.new(0, 1, 0), 16, color, 20)
	flash(ground + Vector3.new(0, 4, 0), color, 30, 0.25)
	shake(ground, 0.35, 14)
end

-- a smaller meteor after the first (Meteor, Awakened)
local function meteorite(d)
	local cf = d.cframe
	if not cf then return end
	local ground = groundBelow(cf.Position)
	local color = Color3.fromRGB(255, 140, 60)
	lavaFall(ground + Vector3.new(math.random(-6, 6), 34, math.random(-6, 6)), ground + Vector3.new(0, 1, 0), 3, 0.3, function()
		boom(ground + Vector3.new(0, 1.5, 0), 5.5, color, true)
		expandFade(flatRing(ground + Vector3.new(0, 0.25, 0), 2, Color3.fromRGB(255, 190, 120), 0.2), Vector3.new(0.05, 17, 17), 0.4)
		mark("scorch", ground, 12, 1.4, 1.4)
		mark("magma", ground, 9, 0.4, 1.4)
		chunks(ground, 5, 22, 0.9, { Material = Enum.Material.Basalt, Color = Color3.fromRGB(62, 50, 45) })
		embers(ground + Vector3.new(0, 1, 0), 12, 32)
		smokePuff(ground + Vector3.new(0, 1, 0), 5, Color3.fromRGB(80, 68, 60), 1.4)
		flash(ground + Vector3.new(0, 3, 0), color, 18, 0.3)
		shake(ground, 0.45, 14)
	end)
end

-- a Soul Geode shatters into shards that fly to the miner
local function geodeMined(d)
	local cf = d.cframe
	if not cf then return end
	local _, root = casterOf(d)
	local glow = Color3.fromRGB(150, 230, 255)
	flash(cf.Position, glow, 26, 0.6)
	sparks(cf.Position, 30, glow, 16)
	local ring = flatRing(groundBelow(cf.Position) + Vector3.new(0, 0.3, 0), 2, glow, 0.3)
	expandFade(ring, Vector3.new(0.05, 18, 18), 0.6)
	for i = 1, 7 do
		local shard = quickPart({ Size = Vector3.new(0.35, 0.9, 0.35), Color = glow, Transparency = 0.1, CastShadow = false,
			CFrame = cf * CFrame.Angles(math.random() * 6, math.random() * 6, 0) })
		local side = Vector3.new(math.random() - 0.5, 0.8, math.random() - 0.5) * 7
		local start = shard.Position
		local t0 = os.clock() + i * 0.04
		onFrame(function(): any
			local a = (os.clock() - t0) / 0.7
			if a < 0 then return nil end
			local target = root and root.Parent and (root.Position + Vector3.new(0, 1, 0)) or start
			if a >= 1 then shard:Destroy(); return false end
			local mid = (start + target) / 2 + side
			local s = a * a
			shard.CFrame = CFrame.new((start:Lerp(mid, s)):Lerp(mid:Lerp(target, s), s)) * CFrame.Angles(a * 9, a * 7, 0)
			return nil
		end)
		Debris:AddItem(shard, 1.2)
	end
	if root then
		task.delay(0.75, function()
			if root.Parent then
				sparks(root.Position, 20, glow, 8)
				flash(root.Position, glow, 14, 0.5)
			end
		end)
	end
end

-- Last Stand: a burst of gold light as the hero refuses to fall (and the
-- Phoenix Feather: the same, in fire, with flames climbing)
local function lastStand(d)
	local _, root = casterOf(d)
	local at = (root and root.Position) or (d.cframe and d.cframe.Position)
	if not at then return end
	local gold = d.phoenix and Color3.fromRGB(255, 120, 40) or Color3.fromRGB(255, 215, 120)
	local foot = groundBelow(at)
	if d.phoenix then
		burst(foot + Vector3.new(0, 1.5, 0), 22, { Texture = TEX_FIRE, LightEmission = 1, Brightness = 2, Size = sizes(3.2, 1.4), Lifetime = NumberRange.new(0.6, 1.1),
			Speed = NumberRange.new(4, 12), Acceleration = Vector3.new(0, 10, 0), Drag = 1.5, SpreadAngle = Vector2.new(60, 60), EmissionDirection = Enum.NormalId.Top })
		embers(at, 24, 30)
		mark("magma", foot, 16, 0.4, 1.2)
	else
		FxKit.strip("streak", foot, foot + Vector3.new(0, 26, 0), gold, 8, 0.8)
		mark("rune", foot, 16, 0.5, 0.9, gold, 0.1)
	end
	boom(at, 7, gold, d.phoenix)
	local ring = flatRing(groundBelow(at) + Vector3.new(0, 0.3, 0), 3, gold, 0.2)
	expandFade(ring, Vector3.new(0.05, 22, 22), 0.5)
	sparks(at, 26, gold, 14)
	flash(at, gold, 22, 0.8)
end

-- level up: a column of gold light and sparks rising around the hero
local function levelUp(d)
	local _, root = casterOf(d)
	local at = (root and root.Position) or (d.cframe and d.cframe.Position)
	if not at then return end
	local gold = Color3.fromRGB(255, 215, 120)
	local foot = groundBelow(at)
	FxKit.strip("streak", foot, foot + Vector3.new(0, 18, 0), gold, 6, 0.8)
	mark("rune", foot, 10, 0.3, 0.7, gold, 0.1)
	local ring = flatRing(foot + Vector3.new(0, 0.3, 0), 2, gold, 0.15)
	expandFade(ring, Vector3.new(0.05, 12, 12), 0.6)
	for i = 1, 8 do
		local a = i / 8 * math.pi * 2
		local p = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(0.5, 0.5, 0.5), Color = gold, CastShadow = false,
			Position = foot + Vector3.new(math.cos(a) * 2.2, 0.5, math.sin(a) * 2.2) })
		TweenService:Create(p, TweenInfo.new(0.9, Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
			{ Position = foot + Vector3.new(math.cos(a + 1.4) * 1.2, 8, math.sin(a + 1.4) * 1.2), Transparency = 1 }):Play()
		Debris:AddItem(p, 1)
	end
	flash(at, gold, 16, 0.6)
end

-- ===== weapon effects ======================================================
-- particles on an enemy while a status lasts
local STATUS_LOOK = {
	bleed = { tex = TEX_SPARK, c0 = Color3.fromRGB(255, 70, 80), c1 = Color3.fromRGB(120, 0, 10), rate = 14, accel = Vector3.new(0, -30, 0), size = 0.35, speed = 3 },
	burn = { tex = TEX_FIRE, c0 = Color3.new(1, 1, 1), c1 = Color3.fromRGB(255, 190, 150), rate = 22, accel = Vector3.new(0, 8, 0), size = 1.6, speed = 2, light = true },
	chill = { tex = TEX_SPARK, c0 = Color3.fromRGB(230, 250, 255), c1 = Color3.fromRGB(120, 200, 255), rate = 16, accel = Vector3.new(0, -4, 0), size = 0.5, speed = 1.5 },
	hobble = { tex = TEX_SPARK, c0 = Color3.fromRGB(190, 255, 200), c1 = Color3.fromRGB(80, 180, 100), rate = 8, accel = Vector3.new(0, -6, 0), size = 0.4, speed = 1 },
	poison = { tex = TEX_SMOKE, c0 = Color3.fromRGB(190, 235, 90), c1 = Color3.fromRGB(70, 130, 30), rate = 10, accel = Vector3.new(0, 4, 0), size = 0.9, speed = 1.5 },
	mark = { tex = TEX_SPARK, c0 = Color3.fromRGB(255, 120, 230), c1 = Color3.fromRGB(150, 30, 160), rate = 12, accel = Vector3.new(0, 7, 0), size = 0.55, speed = 1.5 },
	lit = { tex = TEX_SPARK, c0 = Color3.fromRGB(255, 246, 210), c1 = Color3.fromRGB(255, 176, 70), rate = 9, accel = Vector3.new(0, 5, 0), size = 0.5, speed = 1.2 },
	rally = { tex = TEX_SPARK, c0 = Color3.fromRGB(255, 200, 120), c1 = Color3.fromRGB(255, 90, 40), rate = 10, accel = Vector3.new(0, 9, 0), size = 0.6, speed = 1.5 },
	stun = { tex = TEX_SPARK, c0 = Color3.fromRGB(255, 240, 150), c1 = Color3.fromRGB(255, 200, 60), rate = 0, size = 0.6, speed = 0 },
}
-- the emitter each foe wears now, by status: hitting it again only extends it
type Worn = { pe: ParticleEmitter, light: PointLight?, token: number }
local worn: { [Instance]: { [string]: Worn } } = {}

local function endStatus(root: Instance, kind: string, w: Worn, token: number)
	if w.token ~= token then return end -- it was put on again since
	local byKind = worn[root]
	if byKind and byKind[kind] == w then
		byKind[kind] = nil
		if next(byKind) == nil then worn[root] = nil end
	end
	if w.light then w.light:Destroy() end
	w.pe.Enabled = false
	Debris:AddItem(w.pe, 1)
end

local function status(d)
	local enemy = d.target
	local root = enemy and enemy:IsA("Model") and enemy.PrimaryPart
	local look = STATUS_LOOK[d.kind or ""]
	if not root or not look then return end
	local dur = math.clamp(d.time or 1, 0.3, 4)
	local name = "Status_" .. d.kind
	local byKind = worn[root]
	local w = byKind and byKind[d.kind]
	if w and w.pe.Parent == root then
		w.token += 1
		task.delay(dur, endStatus, root, d.kind, w, w.token)
		return
	end
	local old = root:FindFirstChild(name)
	if old then old:Destroy() end
	if d.kind == "stun" then
		-- three stars circling above the head
		local holder = Instance.new("Folder"); holder.Name = name; holder.Parent = root
		local stars = {}
		for i = 1, 3 do
			local s = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(0.45, 0.45, 0.45), Color = look.c0, CastShadow = false, Position = root.Position })
			s.Parent = holder
			stars[i] = s
		end
		local t0 = os.clock()
		onFrame(function(): any
			local a = os.clock() - t0
			if a > dur or not root.Parent or not holder.Parent then
				holder:Destroy()
				return false
			end
			local top = root.Position + Vector3.new(0, (root.Size.Y / 2) + 2.6, 0)
			for i, s in stars do
				local ang = a * 7 + i * math.pi * 2 / 3
				s.Position = top + Vector3.new(math.cos(ang) * 1.1, math.sin(a * 9 + i) * 0.12, math.sin(ang) * 1.1)
			end
			return nil
		end)
		return
	end
	local pe = Instance.new("ParticleEmitter")
	pe.Name = name
	pe.Texture = look.tex
	pe.Color = ColorSequence.new(look.c0, look.c1)
	pe.LightEmission = d.kind == "bleed" and 0.2 or 1
	pe.LightInfluence = 0
	pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, look.size), NumberSequenceKeypoint.new(1, look.size * 0.2) })
	pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(1, 1) })
	pe.Lifetime = NumberRange.new(0.4, 0.8)
	pe.Rate = Perf.low() and look.rate * 0.5 or look.rate
	pe.Speed = NumberRange.new(look.speed * 0.5, look.speed)
	pe.SpreadAngle = Vector2.new(180, 180)
	pe.Acceleration = look.accel
	pe.Shape = Enum.ParticleEmitterShape.Box
	FxKit.dress(pe)
	pe.Parent = root
	local light: PointLight? = nil
	if look.light and not Perf.low() then
		local l = Instance.new("PointLight"); l.Name = name .. "Light"; l.Color = look.c1; l.Range = 8; l.Brightness = 1.2; l.Parent = root
		light = l
	end
	local new: Worn = { pe = pe, light = light, token = 0 }
	local kinds = worn[root] or {}
	kinds[d.kind] = new
	worn[root] = kinds
	task.delay(dur, endStatus, root, d.kind, new, 0)
end

-- chain lightning: jagged bolts between the struck enemies
local function chainBolt(d)
	local pts = d.points
	if type(pts) ~= "table" or #pts < 2 then return end
	local color = Color3.fromRGB(150, 210, 255)
	for i = 1, #pts - 1 do
		local a, b = pts[i] + Vector3.new(0, 1.5, 0), pts[i + 1] + Vector3.new(0, 1.5, 0)
		bolt(a, b, color, 0.3, 4, 2, 0.24)
		burst(b, 6, {
			Texture = TEX_SPARK, Color = ColorSequence.new(Color3.new(1, 1, 1), color), LightEmission = 1,
			Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.4), NumberSequenceKeypoint.new(1, 0) }),
			Lifetime = NumberRange.new(0.15, 0.3), Speed = NumberRange.new(8, 14),
		})
	end
	flash(pts[1], color, 14, 0.2)
end

-- cleave: the third heavy blow throws a crescent shockwave along the ground
local function cleave(d)
	local cf = d.cframe
	if not cf then return end
	local range = d.range or 9
	local ground = groundBelow(cf.Position)
	local color = Color3.fromRGB(255, 150, 90)
	local w = range * 1.5
	local flatLook = Vector3.new(cf.LookVector.X, 0, cf.LookVector.Z)
	local aim = CFrame.lookAt(ground, ground + (flatLook.Magnitude > 0.01 and flatLook or Vector3.zAxis))
	local wave = FxKit.plate("slash", ground, w, color, 0)
	wave.CFrame = aim * CFrame.new(0, 0.5, -range * 0.2) * SLASH_FLAT
	TweenService:Create(wave, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		CFrame = aim * CFrame.new(0, 0.5, -range * 0.9) * SLASH_FLAT, Size = Vector3.new(0.05, w * 1.5, w * 1.5), Transparency = 1,
	}):Play()
	recycle(wave, 0.35)
	mark("cracks", ground + aim.LookVector * range * 0.6, range * 0.9, 0.7, 0.8)
	burst(ground + cf.LookVector * range * 0.5 + Vector3.new(0, 0.5, 0), 12, {
		Texture = TEX_SMOKE, Color = ColorSequence.new(Color3.fromRGB(140, 125, 110)),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.2), NumberSequenceKeypoint.new(1, 3.5) }),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 1) }),
		Lifetime = NumberRange.new(0.4, 0.7), Speed = NumberRange.new(6, 12),
	})
	shake(cf.Position, 0.3, 12)
end

local function explosion(d)
	local cf = d.cframe
	if not cf then return end
	boom(cf.Position, 7, Color3.fromRGB(255, 120, 60), true)
	embers(cf.Position, 10, 28)
	mark("scorch", groundBelow(cf.Position), 11, 1, 1.2)
end

-- ===== boss moves =====
local Players = game:GetService("Players")


-- where a slam will land: a faint disc whose bright core fills out to the edge
local function slamWarn(d)
	local cf, r, t = d.cframe, d.radius or 16, d.time or 1
	if not cf then return end
	local at = cf.Position
	local edge = FxKit.plate("danger", at + Vector3.new(0, 0.12, 0), r * 2, Color3.fromRGB(255, 80, 50), 0.3)
	local fill = FxKit.plate("danger", at + Vector3.new(0, 0.18, 0), 1, Color3.fromRGB(255, 150, 80), 0.35)
	local grow = TweenService:Create(fill, TweenInfo.new(t, Enum.EasingStyle.Linear), { Size = Vector3.new(0.05, r * 2, r * 2) })
	grow:Play()
	recycle(edge, t)
	recycle(fill, t, grow)
end

local function slamImpact(d)
	local cf, r = d.cframe, d.radius or 16
	if not cf then return end
	local ground = cf.Position
	expandFade(flatRing(ground + Vector3.new(0, 0.3, 0), r * 0.6, Color3.fromRGB(255, 205, 150), 0.05), Vector3.new(0.05, r * 2.3, r * 2.3), 0.45)
	mark("cracks", ground, r * 1.9, 1.4, 1.2)
	chunks(ground, 8, 28, 1.5, STONE)
	burst(ground + Vector3.new(0, 1, 0), 16, { Texture = TEX_SMOKE, Color = ColorSequence.new(Color3.fromRGB(150, 134, 116)), LightInfluence = 0.8,
		Size = sizes(2.5, 6), Transparency = NumberSequence.new(0.25, 0.8), Lifetime = NumberRange.new(0.7, 1.2), Speed = NumberRange.new(r * 1.6, r * 2.6),
		Drag = 2.5, SpreadAngle = Vector2.new(8, 180), EmissionDirection = Enum.NormalId.Front })
	shake(cf.Position, 1, r)
end

local function bossEnrage(d)
	local cf = d.cframe
	if not cf then return end
	local red = Color3.fromRGB(255, 70, 40)
	boom(cf.Position, 14, red)
	expandFade(flatRing(groundBelow(cf.Position) + Vector3.new(0, 0.3, 0), 4, red, 0), Vector3.new(0.05, 46, 46), 0.6)
	embers(cf.Position, 30, 45)
	shake(cf.Position, 0.6, 30)
end

-- a build set bonus unlocked: a ring of its colour rises off the hero
local function setBonus(d)
	local char = game:GetService("Players").LocalPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then return end
	local color = d.color or Color3.fromRGB(255, 200, 90)
	local ground = root.Position - Vector3.new(0, 2.8, 0)
	for i = 0, 2 do
		task.delay(i * 0.12, function()
			expandFade(flatRing(ground + Vector3.new(0, i * 0.8, 0), 3, color, 0, i == 0 and "rune" or "shock"), Vector3.new(0.05, 16, 16), 0.7)
		end)
	end
	if Perf.low() then return end
	local glow = Instance.new("PointLight")
	glow.Color = color
	glow.Brightness = 3
	glow.Range = 18
	glow.Parent = root
	game:GetService("TweenService"):Create(glow, TweenInfo.new(1.2), { Brightness = 0 }):Play()
	game:GetService("Debris"):AddItem(glow, 1.3)
end

-- a charge lane: a long marker on the ground that fills toward the far end
local function lineWarn(d)
	local cf, len, w, t = d.cframe, d.length or 20, d.width or 5, d.time or 0.6
	if not cf then return end
	local base = cf * CFrame.new(0, 0.12, 0)
	local edge = FxKit.lane(base, w, len, Color3.fromRGB(255, 80, 50), 0.3)
	local fill = FxKit.lane(base * CFrame.new(0, 0.06, len / 2), w * 0.9, 0.2, Color3.fromRGB(255, 150, 80), 0.35)
	local grow = TweenService:Create(fill, TweenInfo.new(t, Enum.EasingStyle.Linear), {
		Size = Vector3.new(0.05, len, w * 0.9), CFrame = base * CFrame.new(0, 0.06, 0) * FxKit.ALONG,
	})
	grow:Play()
	recycle(edge, t + 0.05)
	recycle(fill, t + 0.05, grow)
end

-- a blink: a burst of shadowy motes where it vanished or reappeared
local function blink(d)
	local cf = d.cframe
	if not cf then return end
	local color = d.color or Color3.fromRGB(160, 120, 255)
	smokePuff(cf.Position + Vector3.new(0, 2.5, 0), 8, color:Lerp(Color3.new(), 0.6), 1.8)
	mark("swirl", groundBelow(cf.Position), 9, 0.05, 0.5, color, 0.1)
	for i = 1, 8 do
		local a = i / 8 * math.pi * 2
		local mote = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(0.7, 0.7, 0.7),
			CFrame = cf * CFrame.new(math.cos(a) * 1.5, 1 + (i % 3), math.sin(a) * 1.5),
			Color = color:Lerp(Color3.new(0, 0, 0), 0.4), Transparency = 0.2, CastShadow = false })
		TweenService:Create(mote, TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			CFrame = mote.CFrame * CFrame.new(math.cos(a) * 3, 2.5, math.sin(a) * 3), Transparency = 1,
		}):Play()
		Debris:AddItem(mote, 0.55)
	end
end

-- a summoning circle: a glyph ring on the ground and a column of light
local function summon(d)
	local cf = d.cframe
	if not cf then return end
	local color = d.color or Color3.fromRGB(120, 255, 160)
	local g = cf.Position
	mark("rune", g, 8, 0.6, 0.5, color, 0)
	FxKit.strip("streak", g, g + Vector3.new(0, 12, 0), color, 4, 0.7)
	smokePuff(g + Vector3.new(0, 0.8, 0), 4, color:Lerp(Color3.new(), 0.55), 1)
end

-- a boulder drops out of the dark onto its marked ring
local function rockFall(d)
	local cf, r = d.cframe, d.radius or 7
	if not cf then return end
	local rock: BasePart = FxKit.shape("Rock", Vector3.new(r * 0.85, r * 0.75, r * 0.8), STONE)
		or quickPart({ Size = Vector3.one * r * 0.75, Material = Enum.Material.Slate, Color = STONE.Color })
	rock.CFrame = cf * CFrame.new(0, 40, 0) * CFrame.Angles(0, math.random() * 6, 0)
	TweenService:Create(rock, TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
		{ CFrame = cf * CFrame.new(0, r * 0.3, 0) }):Play()
	task.delay(0.22, function()
		slamImpact({ cframe = cf, radius = r })
		TweenService:Create(rock, TweenInfo.new(0.8), { Transparency = 1, Size = rock.Size * 0.7 }):Play()
		Debris:AddItem(rock, 0.85)
	end)
end

-- an AoE weapon's attack: a shockwave ring out to its reach and a flash at the hands
local function pulse(d)
	local cf = d.cframe
	if not cf then return end
	local col = d.color or Color3.fromRGB(190, 150, 255)
	if d.flavour == "fire" then col = Color3.fromRGB(255, 120, 50)
	elseif d.flavour == "storm" then col = Color3.fromRGB(150, 205, 255)
	elseif d.flavour == "frost" then col = Color3.fromRGB(175, 230, 255) end
	local r = math.clamp(d.radius or 12, 4, 40)
	local ground = groundBelow(cf.Position)
	local ring = flatRing(ground + Vector3.new(0, 0.25, 0), 2, col, 0.05)
	expandFade(ring, Vector3.new(0.05, r * 2, r * 2), 0.35)
	local ring2 = flatRing(ground + Vector3.new(0, 0.3, 0), 1.5, Color3.new(1, 1, 1), 0.3)
	expandFade(ring2, Vector3.new(0.05, r * 1.3, r * 1.3), 0.25)
	local hands = (cf * CFrame.new(0, 1, -1.5)).Position
	burst(hands, 1, { Texture = Tex.glow, Color = ColorSequence.new(col), LightEmission = 1, Size = sizes(2, 7), Lifetime = NumberRange.new(0.22), Speed = NumberRange.new(0), Transparency = NumberSequence.new(0, 1) })
	if d.flavour == "fire" then
		burst(ground + Vector3.new(0, 1, 0), 8, { Texture = TEX_FIRE, LightEmission = 1, Size = sizes(2, 1), Lifetime = NumberRange.new(0.3, 0.5), Speed = NumberRange.new(r * 2, r * 3), Drag = 2, SpreadAngle = Vector2.new(4, 180), EmissionDirection = Enum.NormalId.Front })
	elseif d.flavour == "frost" then
		mark("frost", ground, r * 1.7, 0.35, 0.6, nil, 0.25)
	elseif d.flavour == "storm" then
		for i = 1, 3 do
			local a = i * 2.1 + math.random()
			FxKit.strip("bolt", hands, ground + Vector3.new(math.cos(a) * r, 0.5, math.sin(a) * r), col, 2.4, 0.18)
		end
	end
	flash(hands, col, r, 0.3)
end

-- what the heroes' paths do, in one module of their own
local pathFx = require(script.Parent.PathEffects)({
	quickPart = quickPart, expandFade = expandFade, flatRing = flatRing, burst = burst, sparks = sparks,
	smokePuff = smokePuff, bolt = bolt, flash = flash, shake = shake, groundBelow = groundBelow, traps = {},
	onFrame = onFrame, recycle = recycle, mark = mark, boom = boom, chunks = chunks, embers = embers, slashFlat = SLASH_FLAT,
	playAbility = function(char: Model, name: string, dist: number?)
		if ctx and ctx.playAbilityFor then ctx.playAbilityFor(char, name, dist) end
	end,
})

-- and what the Arsenal's auras do, in another
local auraFx = require(script.Parent.AuraEffects)({
	quickPart = quickPart, expandFade = expandFade, flatRing = flatRing, burst = burst, bolt = bolt, flash = flash,
	groundBelow = groundBelow, onFrame = onFrame, recycle = recycle, slashFlat = SLASH_FLAT,
})

local handlers: { [string]: (any) -> () } = {
	Path = pathFx,
	Aura = auraFx,
	Pulse = pulse,
	LineWarn = lineWarn,
	Blink = blink,
	Summon = summon,
	RockFall = rockFall,
	SetBonus = setBonus,
	SlamWarn = slamWarn,
	SlamImpact = slamImpact,
	BossEnrage = bossEnrage,
	Swing = swing,
	Roll = roll,
	Whirlwind = whirlwind,
	Meteor = meteor,
	Dash = dash,
	Shadowstep = shadowstep,
	FrostNova = frostNova,
	Leap = leap,
	Flurry = flurry,
	Fan = fan,
	SoulHarvest = soulHarvest,
	Souls = souls,
	Storm = storm,
	Lightning = lightning,
	Meteorite = meteorite,
	GeodeMined = geodeMined,
	LastStand = lastStand,
	LevelUp = levelUp,
	Phoenix = function(d) d.phoenix = true; lastStand(d) end,
	Explosion = explosion,
	Status = status,
	Chain = chainBolt,
	Cleave = cleave,
}
-- and the moves of the depths' own foes, in another
for name, fn in require(script.Parent.FoeEffects)({
	quickPart = quickPart, expandFade = expandFade, recycle = recycle, onFrame = onFrame,
	sparks = sparks, smokePuff = smokePuff, flash = flash, chunks = chunks, mark = mark, embers = embers, burst = burst,
}) do
	handlers[name] = fn
end
-- and two friends' abilities meeting on one foe
for name, fn in require(script.Parent.BondEffects)({
	sparks = sparks, flash = flash, boom = boom, chunks = chunks, mark = mark, embers = embers, burst = burst, groundBelow = groundBelow,
	sound = function(sfx: string, at: Vector3, vol: number, speed: number)
		if ctx and ctx.audio then ctx.audio:Play(sfx, at, vol, speed) end
	end,
}) do
	handlers[name] = fn
end
-- and the hazards of fight rooms
for name, fn in require(script.Parent.HazardEffects)({
	quickPart = quickPart, expandFade = expandFade, recycle = recycle, onFrame = onFrame,
	sparks = sparks, smokePuff = smokePuff, flash = flash, shake = shake,
	boom = boom, chunks = chunks, mark = mark, embers = embers, burst = burst,
	sound = function(sfx: string, at: Vector3, vol: number, speed: number)
		if ctx and ctx.audio then ctx.audio:Play(sfx, at, vol, speed) end
	end,
}) do
	handlers[name] = fn
end

-- where an effect happens, from whichever field it carries
local PLACES = { "cframe", "position", "at", "origin", "from", "pos" }
local function whereOf(d): Vector3?
	for _, k in PLACES do
		local v = d[k]
		if typeof(v) == "CFrame" then return v.Position end
		if typeof(v) == "Vector3" then return v end
	end
	return nil
end

function Effects:Handle(d)
	local fn = handlers[d.name]
	-- other players' fights (each in an arena far away) aren't worth drawing
	local cam = Workspace.CurrentCamera
	local at = whereOf(d)
	if fn and cam and at and (at - cam.CFrame.Position).Magnitude > FAR_FX then return end
	if fn then
		local ok, err = pcall(fn, d)
		if not ok then warn("[Effects] " .. tostring(err)) end
	end
end

function Effects:Init(c)
	ctx = c
end

return Effects
