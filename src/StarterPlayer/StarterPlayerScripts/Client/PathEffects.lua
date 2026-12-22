--!strict
-- PathEffects (client)
-- Draws the "Path" effect: everything the heroes' paths do (see Shared/
-- PathAbilities). One effect, many kinds: `d.kind` picks the shape, `d.color`
-- the path's colour. `d.userId` ties an effect to a hero so it moves with them.
--
-- Effects.lua hands in its toolkit (parts, bursts, rings, bolts).

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Perf = require(script.Parent.PerfController)

local TEX_SPARK = "rbxasset://textures/particles/sparkles_main.dds"
local TEX_FIRE = "rbxasset://textures/particles/fire_main.dds"
local TEX_SMOKE = "rbxasset://textures/particles/smoke_main.dds"
local WHITE = Color3.new(1, 1, 1)

return function(kit: any): (any) -> ()
	local quickPart, expandFade, flatRing = kit.quickPart, kit.expandFade, kit.flatRing
	local burst, sparks, smokePuff = kit.burst, kit.sparks, kit.smokePuff
	local bolt, flash, shake, groundBelow = kit.bolt, kit.flash, kit.shake, kit.groundBelow

	local function rootOf(userId: number?): BasePart?
		local plr = userId and Players:GetPlayerByUserId(userId)
		local char = plr and plr.Character
		return char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	end

	-- run `fn(a, t)` every frame for `time` seconds (a = 0..1), then `done`
	local function animate(time: number, fn: (number, number) -> any, done: (() -> ())?)
		local t0 = os.clock()
		local conn: RBXScriptConnection
		conn = RunService.RenderStepped:Connect(function()
			local t = os.clock() - t0
			if t >= time or fn(t / time, t) == false then
				conn:Disconnect()
				if done then done() end
			end
		end)
	end

	local function fade(p: BasePart, time: number)
		TweenService:Create(p, TweenInfo.new(time), { Transparency = 1 }):Play()
		Debris:AddItem(p, time + 0.05)
	end

	-- a steady emitter on a part, stopped after `time`
	local function stream(p: BasePart, time: number, props: any): ParticleEmitter
		local pe = Instance.new("ParticleEmitter")
		pe.LightInfluence = 0
		pe.Rotation = NumberRange.new(0, 360)
		pe.RotSpeed = NumberRange.new(-60, 60)
		pe.SpreadAngle = Vector2.new(20, 20)
		for k, v in props do (pe :: any)[k] = v end
		if Perf.low() then pe.Rate *= 0.5 end
		pe.Parent = p
		task.delay(time, function() if pe.Parent then pe.Enabled = false end end)
		return pe
	end

	local function size(a: number, b: number): NumberSequence
		return NumberSequence.new({ NumberSequenceKeypoint.new(0, a), NumberSequenceKeypoint.new(1, b) })
	end
	local function clear(a: number): NumberSequence
		return NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.2, a), NumberSequenceKeypoint.new(1, 1) })
	end

	-- a shard standing out of the ground that shoots up, waits and sinks
	local function shard(at: Vector3, height: number, width: number, lean: CFrame, color: Color3, mat: Enum.Material, wait: number, trans: number?)
		local cf = CFrame.new(at) * lean
		local p = quickPart({ Size = Vector3.new(width, height, width), CFrame = cf * CFrame.new(0, -height * 0.6, 0), Color = color,
			Material = mat, Transparency = trans or 0, CastShadow = false })
		TweenService:Create(p, TweenInfo.new(0.12, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { CFrame = cf * CFrame.new(0, height * 0.3, 0) }):Play()
		task.delay(wait, function()
			if not p.Parent then return end
			TweenService:Create(p, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { CFrame = cf * CFrame.new(0, -height * 0.8, 0), Transparency = 1 }):Play()
		end)
		Debris:AddItem(p, wait + 0.4)
	end

	-- a flat disc of light with a bright rim; follows a hero when tied to one
	local function disc(at: Vector3, radius: number, time: number, color: Color3, trans: number, userId: number?): BasePart
		local ground = groundBelow(at) + Vector3.new(0, 0.12, 0)
		local base = flatRing(ground, 1, color, trans)
		local rim: { BasePart } = {}
		local n = Perf.low() and 12 or 20
		for i = 1, n do
			rim[i] = quickPart({ Size = Vector3.new(0.18, 0.14, radius * 2 * math.pi / n * 0.7), Color = color:Lerp(WHITE, 0.35), Transparency = 0.15,
				CastShadow = false, CFrame = CFrame.new(ground) })
		end
		TweenService:Create(base, TweenInfo.new(0.25), { Size = Vector3.new(0.12, radius * 2, radius * 2) }):Play()
		animate(time, function(a, t)
			local r = userId and rootOf(userId)
			if r then ground = groundBelow(r.Position) + Vector3.new(0, 0.12, 0) end
			local grow = math.min(1, t / 0.25)
			if userId then base.CFrame = CFrame.new(ground) * CFrame.Angles(0, 0, math.rad(90)) end
			for i, p in rim do
				local ang = i / n * math.pi * 2 + t * 0.35
				p.CFrame = CFrame.new(ground) * CFrame.Angles(0, ang, 0) * CFrame.new(radius * grow, 0.08, 0)
			end
			return nil
		end, function()
			fade(base, 0.4)
			for _, p in rim do fade(p, 0.4) end
		end)
		Debris:AddItem(base, time + 1)
		for _, p in rim do Debris:AddItem(p, time + 1) end
		return base
	end

	-- an invisible slab over a circle that particles rise from
	local function field(at: Vector3, radius: number, time: number, userId: number?): BasePart
		local g = groundBelow(at)
		local p = quickPart({ Size = Vector3.new(radius * 1.5, 0.4, radius * 1.5), CFrame = CFrame.new(g + Vector3.new(0, 0.4, 0)), Transparency = 1, CastShadow = false })
		if userId then
			animate(time, function()
				local r = rootOf(userId)
				if r then p.CFrame = CFrame.new(groundBelow(r.Position) + Vector3.new(0, 0.4, 0)) end
				return nil
			end)
		end
		Debris:AddItem(p, time + 2)
		return p
	end

	-- the four crossed blades, bombs and arrows that fall from above
	local function falling(at: Vector3, shape: string, color: Color3, time: number, height: number): BasePart
		local top = CFrame.new(at + Vector3.new(0, height, 0))
		local p: BasePart
		if shape == "bomb" then
			p = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(1.7, 1.7, 1.7), CFrame = top, Color = Color3.fromRGB(40, 38, 44), Material = Enum.Material.Metal, CastShadow = false })
		elseif shape == "arrow" then
			p = quickPart({ Size = Vector3.new(0.16, 3.4, 0.16), CFrame = top, Color = color:Lerp(WHITE, 0.3), CastShadow = false })
		elseif shape == "ice" then
			p = quickPart({ Size = Vector3.new(0.5, 2.2, 0.5), CFrame = top * CFrame.Angles(0, math.random() * 3, 0), Color = color, Material = Enum.Material.Glass, Transparency = 0.15, CastShadow = false })
		else
			p = quickPart({ Size = Vector3.new(0.9, 8, 0.25), CFrame = top, Color = color:Lerp(WHITE, 0.45), CastShadow = false })
			local guard = quickPart({ Size = Vector3.new(3, 0.45, 0.5), CFrame = top * CFrame.new(0, 3.2, 0), Color = color, CastShadow = false })
			TweenService:Create(guard, TweenInfo.new(time, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { CFrame = CFrame.new(at + Vector3.new(0, 5.6, 0)) }):Play()
			task.delay(time + 0.45, fade, guard, 0.3)
			Debris:AddItem(guard, time + 1)
		end
		local rest = shape == "bomb" and 0.6 or p.Size.Y * 0.3
		TweenService:Create(p, TweenInfo.new(time, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { CFrame = p.CFrame.Rotation + at + Vector3.new(0, rest, 0) }):Play()
		return p
	end

	local FLAVOUR: { [string]: Color3 } = {
		holy = Color3.fromRGB(255, 226, 140), hex = Color3.fromRGB(170, 60, 210), fire = Color3.fromRGB(255, 110, 40),
		poison = Color3.fromRGB(140, 215, 70), dark = Color3.fromRGB(60, 30, 95),
	}

	local K: { [string]: (any, Vector3, Color3) -> () } = {}

	function K.pose(d, _at, _c)
		local r = rootOf(d.userId)
		if r and r.Parent then kit.playAbility(r.Parent, d.pose) end
	end

	-- a ring that opens out from the feet
	function K.nova(d, at, c)
		local r = d.radius or 12
		local g = groundBelow(at) + Vector3.new(0, 0.25, 0)
		expandFade(flatRing(g, 2, c, 0.25), Vector3.new(0.05, r * 2, r * 2), 0.4)
		expandFade(flatRing(g + Vector3.new(0, 0.1, 0), 1, WHITE, 0.4), Vector3.new(0.05, r * 1.4, r * 1.4), 0.3)
		sparks(at + Vector3.new(0, 1, 0), 24, c, r * 1.6)
		flash(at, c, r * 1.3, 0.35)
	end

	function K.blast(d, at, c)
		local r = d.radius or 10
		local ball = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(2, 2, 2), Position = at + Vector3.new(0, 1, 0), Color = WHITE, Transparency = 0.1, CastShadow = false })
		expandFade(ball, Vector3.new(r, r, r) * 1.1, 0.22)
		local shell = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(2, 2, 2), Position = at + Vector3.new(0, 1, 0), Color = c, Transparency = 0.35, CastShadow = false })
		expandFade(shell, Vector3.new(r, r, r) * 1.7, 0.35)
		expandFade(flatRing(groundBelow(at) + Vector3.new(0, 0.2, 0), 2, c, 0.2), Vector3.new(0.05, r * 2, r * 2), 0.4)
		burst(at + Vector3.new(0, 1, 0), 18, { Texture = TEX_FIRE, Color = ColorSequence.new(WHITE, c), LightEmission = 1, Size = size(r * 0.25, 0),
			Lifetime = NumberRange.new(0.3, 0.6), Speed = NumberRange.new(r, r * 2) })
		smokePuff(at + Vector3.new(0, 1, 0), 8, Color3.fromRGB(50, 45, 50), r * 0.16)
		flash(at, c, r * 1.8, 0.35)
		shake(at, 0.9, r * 2)
	end

	-- cracked ground: slabs thrown up in a ring
	function K.quake(d, at, c)
		local r = d.radius or 12
		local g = groundBelow(at)
		local n = Perf.low() and 8 or 14
		for i = 1, n do
			local ang = i / n * math.pi * 2 + math.random() * 0.3
			local out = r * (0.45 + math.random() * 0.5)
			shard(g + Vector3.new(math.cos(ang) * out, 0, math.sin(ang) * out), 1.6 + math.random() * 2, 1.2 + math.random(),
				CFrame.Angles(0, -ang, math.rad(-28)), Color3.fromRGB(92, 82, 76), Enum.Material.Slate, 0.45)
		end
		expandFade(flatRing(g + Vector3.new(0, 0.2, 0), 2, c, 0.15), Vector3.new(0.05, r * 2, r * 2), 0.45)
		smokePuff(g + Vector3.new(0, 1, 0), 14, Color3.fromRGB(120, 105, 92), r * 0.14)
		flash(at, c, r * 1.4, 0.3)
		shake(at, 1.2, r * 2)
	end

	function K.spikes(d, at, c)
		local r = d.radius or 8
		local g = groundBelow(at)
		local n = math.clamp(math.floor(r * 1.6), 5, Perf.low() and 9 or 18)
		for i = 1, n do
			local ang = i / n * math.pi * 2 + math.random() * 0.4
			local out = r * (0.25 + math.random() * 0.7)
			shard(g + Vector3.new(math.cos(ang) * out, 0, math.sin(ang) * out), 2 + math.random() * r * 0.3, 0.7,
				CFrame.Angles(0, -ang, math.rad(-20)) * CFrame.Angles(0, math.rad(45), 0), c:Lerp(WHITE, math.random() * 0.5), Enum.Material.Glass, 0.7, 0.1)
		end
		K.nova({ radius = r }, at, c)
	end

	-- something tearing along the ground from `cframe` to `to`
	function K.line(d, at, c)
		local to = d.to :: Vector3
		local dir = to - at
		local len = dir.Magnitude
		if len < 1 then return end
		dir = dir.Unit
		local side = dir:Cross(Vector3.yAxis)
		local w = (d.width or 6) * 0.5
		local steps = math.clamp(math.floor(len / 2.6), 3, Perf.low() and 7 or 14)
		for i = 1, steps do
			task.delay(i * 0.02, function()
				local p = groundBelow(at + dir * (len * i / steps))
				if d.flavour == "ice" or d.flavour == "bone" or d.flavour == "rock" then
					for _ = 1, 2 do
						local off = side * ((math.random() - 0.5) * 2 * w * 0.7)
						local rock = d.flavour == "rock"
						shard(p + off, 2.2 + math.random() * 2.4, rock and 1.3 or 0.65,
							CFrame.Angles(math.rad(math.random(-22, 22)), math.random() * 3, math.rad(math.random(-22, 22))),
							rock and Color3.fromRGB(96, 84, 74) or d.flavour == "bone" and Color3.fromRGB(226, 218, 190) or c:Lerp(WHITE, 0.3),
							rock and Enum.Material.Slate or d.flavour == "bone" and Enum.Material.Sandstone or Enum.Material.Glass, 0.6)
					end
					if i % 3 == 0 then sparks(p + Vector3.new(0, 1, 0), 5, c, 10) end
				else
					smokePuff(p + Vector3.new(0, 0.8, 0), 3, d.flavour == "wind" and c:Lerp(WHITE, 0.4) or Color3.fromRGB(150, 135, 115), 1.1)
				end
			end)
		end
		for s = -1, 1, 2 do
			local a, b = at + side * (s * w), to + side * (s * w)
			local streak = quickPart({ Size = Vector3.new(0.25, 0.25, len), CFrame = CFrame.lookAt(a:Lerp(b, 0.5), b), Color = c, Transparency = 0.25, CastShadow = false })
			expandFade(streak, Vector3.new(0.05, 0.05, len), 0.4)
		end
	end

	function K.beam(d, at, c)
		local to = d.to :: Vector3
		local len = (to - at).Magnitude
		if len < 0.5 then return end
		local cf, w = CFrame.lookAt(at:Lerp(to, 0.5), to), d.width or 0.8
		expandFade(quickPart({ Size = Vector3.new(w * 0.5, w * 0.5, len), CFrame = cf, Color = WHITE, Transparency = 0, CastShadow = false }), Vector3.new(0.05, 0.05, len), 0.25)
		expandFade(quickPart({ Size = Vector3.new(w * 1.4, w * 1.4, len), CFrame = cf, Color = c, Transparency = 0.45, CastShadow = false }), Vector3.new(0.2, 0.2, len), 0.4)
		sparks(to, 12, c, 14)
		flash(at, c, 12, 0.2)
	end

	-- lightning, or a soft thread of soul light, between two points
	function K.zap(d, at, c)
		local to = d.to
		if d.toUser then
			local r = rootOf(d.toUser)
			to = r and r.Position
		end
		if not to then return end
		bolt(at, to, c, d.soft and 0.14 or 0.24, d.soft and 3 or 5, d.soft and 0.8 or 2.2, d.soft and 0.35 or 0.18)
		sparks(d.soft and at or to, 5, c, 9)
	end

	function K.pillar(d, at, c)
		local r = math.min(d.radius or 6, 8)
		local g = groundBelow(at)
		for i, k in { 1, 0.55 } do
			local p = quickPart({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(34, r * k, r * k), CFrame = CFrame.new(g + Vector3.new(0, 17, 0)) * CFrame.Angles(0, 0, math.rad(90)),
				Color = i == 1 and c or WHITE, Transparency = i == 1 and 0.6 or 0.45, CastShadow = false })
			expandFade(p, Vector3.new(34, 0.3, 0.3), 0.7)
		end
		K.nova(d, at, c)
	end

	function K.dome(d, at, c)
		local r, time = d.radius or 14, d.time or 5
		local p = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(2, 2, 2), Position = groundBelow(at), Color = c, Material = Enum.Material.ForceField, Transparency = 0.1, CastShadow = false })
		TweenService:Create(p, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Size = Vector3.new(r, r, r) * 2 }):Play()
		task.delay(time, fade, p, 0.4)
		Debris:AddItem(p, time + 1)
		disc(at, r, time, c, 0.8)
		stream(field(at, r, time), time, { Texture = TEX_SPARK, Color = ColorSequence.new(WHITE, c), LightEmission = 1, Size = size(0.45, 0),
			Lifetime = NumberRange.new(1.2, 2), Rate = 22, Speed = NumberRange.new(2, 4) })
	end

	function K.zone(d, at, c)
		local r, time = d.radius or 12, d.time or 4
		local col = FLAVOUR[d.flavour or ""] or c
		disc(at, r, time, col, d.flavour == "dark" and 0.35 or 0.72, d.userId)
		local f = field(at, r, time, d.userId)
		if d.flavour == "fire" then
			stream(f, time, { Texture = TEX_FIRE, Color = ColorSequence.new(Color3.fromRGB(255, 220, 120), col), LightEmission = 1, Size = size(2.6, 0.4),
				Transparency = clear(0.25), Lifetime = NumberRange.new(0.6, 1), Rate = 60, Speed = NumberRange.new(4, 8) })
		elseif d.flavour == "poison" or d.flavour == "dark" or d.flavour == "hex" then
			stream(f, time, { Texture = TEX_SMOKE, Color = ColorSequence.new(col, col:Lerp(Color3.new(), 0.5)), LightEmission = d.flavour == "dark" and 0 or 0.3,
				Size = size(3, 5), Transparency = clear(0.55), Lifetime = NumberRange.new(1, 1.8), Rate = 26, Speed = NumberRange.new(1, 2.5) })
		end
		if d.flavour ~= "dark" then
			stream(f, time, { Texture = TEX_SPARK, Color = ColorSequence.new(WHITE, col), LightEmission = 1, Size = size(0.4, 0),
				Lifetime = NumberRange.new(0.8, 1.5), Rate = 24, Speed = NumberRange.new(2, 5) })
		end
	end

	-- arrows or ice hammering a circle
	function K.rain(d, at, c)
		local r, time = d.radius or 14, d.time or 4
		disc(at, r, time, c, 0.85)
		local g = groundBelow(at)
		local last, gap = 0, Perf.low() and 0.09 or 0.04
		animate(time, function(_, t)
			if t - last < gap then return nil end
			last = t
			local ang, out = math.random() * math.pi * 2, math.sqrt(math.random()) * r
			local spot = g + Vector3.new(math.cos(ang) * out, 0, math.sin(ang) * out)
			local p = falling(spot, d.shape or "arrow", c, 0.22, 24)
			task.delay(0.24, function()
				if d.shape == "ice" then sparks(spot + Vector3.new(0, 0.4, 0), 2, c, 7) end
				fade(p, 0.35)
			end)
			return nil
		end)
		if d.shape == "ice" then
			stream(field(at, r, time), time, { Texture = TEX_SMOKE, Color = ColorSequence.new(WHITE, c), Size = size(3, 6), Transparency = clear(0.7),
				Lifetime = NumberRange.new(1, 1.6), Rate = 18, Speed = NumberRange.new(2, 5), SpreadAngle = Vector2.new(80, 80) })
		end
	end

	function K.fall(d, at, c)
		local time, r = d.time or 0.25, d.radius or 6
		local g = groundBelow(at)
		local p = falling(g, d.shape or "sword", c, time, 26)
		task.delay(time, function()
			if d.shape == "bomb" then
				p:Destroy()
				K.blast({ radius = r }, g, c)
			else
				expandFade(flatRing(g + Vector3.new(0, 0.2, 0), 1, c, 0.2), Vector3.new(0.05, r * 2, r * 2), 0.3)
				sparks(g + Vector3.new(0, 1, 0), 10, c, 16)
				shake(g, 0.35, r * 2)
				task.delay(0.45, fade, p, 0.3)
			end
		end)
		Debris:AddItem(p, time + 1.2)
	end

	function K.lob(d, at, c)
		local to, time = d.to :: Vector3, d.time or 0.6
		local p = quickPart({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(1.6, 0.8, 0.8), Position = at, Color = Color3.fromRGB(190, 50, 40), Material = Enum.Material.SmoothPlastic, CastShadow = false })
		stream(p, time, { Texture = TEX_SPARK, Color = ColorSequence.new(WHITE, c), LightEmission = 1, Size = size(0.5, 0), Lifetime = NumberRange.new(0.15, 0.3), Rate = 50, Speed = NumberRange.new(3, 6) })
		animate(time, function(a, t)
			p.CFrame = CFrame.new(at:Lerp(to, a) + Vector3.new(0, math.sin(a * math.pi) * 7, 0)) * CFrame.Angles(t * 9, 0, t * 5)
			return nil
		end, function() Debris:AddItem(p, 0.1) end)
	end

	function K.orb(d, at, c)
		local to, time = d.to :: Vector3, d.time or 3
		local core = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(3, 3, 3), Position = at, Color = c:Lerp(WHITE, 0.6), Transparency = 0.05, CastShadow = false })
		local shell = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(5, 5, 5), Position = at, Color = c, Material = Enum.Material.ForceField, Transparency = 0, CastShadow = false })
		if not Perf.low() then
			local l = Instance.new("PointLight")
			l.Color, l.Range, l.Brightness, l.Parent = c, 20, 3, core
		end
		stream(core, time, { Texture = TEX_SPARK, Color = ColorSequence.new(WHITE, c), LightEmission = 1, Size = size(0.6, 0), SpreadAngle = Vector2.new(180, 180),
			Lifetime = NumberRange.new(0.2, 0.4), Rate = 40, Speed = NumberRange.new(8, 14) })
		animate(time, function(a, t)
			local p = at:Lerp(to, a) + Vector3.new(0, math.sin(t * 3) * 0.5, 0)
			core.Position, shell.Position = p, p
			local s = 5 + math.sin(t * 20) * 0.5
			shell.Size = Vector3.new(s, s, s)
			return nil
		end, function()
			K.nova({ radius = 8 }, core.Position, c)
			core:Destroy()
			shell:Destroy()
		end)
		Debris:AddItem(core, time + 0.5)
		Debris:AddItem(shell, time + 0.5)
	end

	-- a hole in the air with streaks falling into it
	function K.vortex(d, at, c)
		local r, time = d.radius or 16, d.time or 3
		local mid = groundBelow(at) + Vector3.new(0, 4, 0)
		local core = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(1, 1, 1), Position = mid, Color = Color3.fromRGB(12, 6, 20), Material = Enum.Material.SmoothPlastic, CastShadow = false })
		TweenService:Create(core, TweenInfo.new(time), { Size = Vector3.new(6, 6, 6) }):Play()
		local streaks = {}
		for i = 1, Perf.low() and 8 or 16 do
			streaks[i] = quickPart({ Size = Vector3.new(0.22, 0.22, 3), Color = i % 3 == 0 and WHITE or c, Transparency = 0.2, CastShadow = false, Position = mid })
		end
		animate(time, function(_, t)
			for i, s in streaks do
				local k = (t * 0.9 + i / #streaks) % 1
				local ang = i * 2.4 + t * 4 + k * 3
				local out = r * (1 - k)
				local p = mid + Vector3.new(math.cos(ang) * out, math.sin(i * 5) * 3 * (1 - k), math.sin(ang) * out)
				s.CFrame = CFrame.lookAt(p, mid)
				s.Transparency = 0.8 - k * 0.7
			end
			return nil
		end, function()
			for _, s in streaks do s:Destroy() end
			core:Destroy()
		end)
		Debris:AddItem(core, time + 0.5)
		for _, s in streaks do Debris:AddItem(s, time + 0.5) end
	end

	function K.twister(d, at, c)
		local to, time, r = d.to :: Vector3, d.time or 4, d.radius or 10
		local rings = {}
		for i = 1, 7 do
			rings[i] = quickPart({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.5, 2 + i * r * 0.17, 2 + i * r * 0.17), Color = c:Lerp(WHITE, 0.3), Material = Enum.Material.ForceField, Transparency = 0, CastShadow = false, Position = at })
		end
		local dust = quickPart({ Size = Vector3.new(4, 0.4, 4), Position = at, Transparency = 1, CastShadow = false })
		stream(dust, time, { Texture = TEX_SMOKE, Color = ColorSequence.new(c:Lerp(WHITE, 0.4)), Size = size(2, 5), Transparency = clear(0.5), SpreadAngle = Vector2.new(70, 70),
			Lifetime = NumberRange.new(0.5, 0.9), Rate = 40, Speed = NumberRange.new(8, 14) })
		animate(time, function(a, t)
			local g = groundBelow(at:Lerp(to, math.min(1, a * 1.02)))
			dust.Position = g + Vector3.new(0, 0.5, 0)
			for i, p in rings do
				local sway = Vector3.new(math.sin(t * 5 + i * 0.7), 0, math.cos(t * 5 + i * 0.7)) * i * 0.16
				p.CFrame = CFrame.new(g + Vector3.new(0, i * 1.9 - 1, 0) + sway) * CFrame.Angles(math.rad(math.sin(t * 8 + i) * 9), t * 12, math.rad(90))
			end
			return nil
		end, function()
			for _, p in rings do fade(p, 0.25) end
		end)
		Debris:AddItem(dust, time + 1)
		for _, p in rings do Debris:AddItem(p, time + 0.6) end
	end

	-- light that clings to a hero while a skill lasts
	function K.aura(d, _at, c)
		local r, time = rootOf(d.userId), d.time or 3
		if not r then return end
		local p = quickPart({ Size = Vector3.new(3, 5, 3), CFrame = r.CFrame, Transparency = 1, CastShadow = false })
		if d.flavour == "smoke" then
			stream(p, time, { Texture = TEX_SMOKE, Color = ColorSequence.new(c, Color3.fromRGB(30, 22, 44)), Size = size(1.6, 3.4), Transparency = clear(0.45),
				Lifetime = NumberRange.new(0.5, 0.9), Rate = 34, Speed = NumberRange.new(1, 3) })
		else
			stream(p, time, { Texture = TEX_SPARK, Color = ColorSequence.new(WHITE, c), LightEmission = 1, Size = size(0.45, 0),
				Lifetime = NumberRange.new(0.5, 1), Rate = 26, Speed = NumberRange.new(3, 6) })
		end
		local bits = {}
		if d.flavour == "ice" then
			for i = 1, 5 do bits[i] = quickPart({ Size = Vector3.new(0.5, 1.7, 0.5), Color = c:Lerp(WHITE, 0.4), Material = Enum.Material.Glass, Transparency = 0.1, CastShadow = false, Position = r.Position }) end
		end
		animate(time, function(_, t)
			if not r.Parent then return false end
			p.CFrame = r.CFrame
			for i, b in bits do
				b.CFrame = CFrame.new(r.Position) * CFrame.Angles(0, t * 2 + i * math.pi * 2 / #bits, 0) * CFrame.new(3, math.sin(t * 2 + i) * 0.5, 0) * CFrame.Angles(0, 0, math.rad(14))
			end
			return nil
		end, function() for _, b in bits do fade(b, 0.25) end end)
		Debris:AddItem(p, time + 1.2)
		for _, b in bits do Debris:AddItem(b, time + 0.6) end
	end

	-- a shell round the hero while a ward holds
	function K.ward(d, _at, c)
		local r = rootOf(d.userId)
		if not r then return end
		local time = math.min(d.time or 5, 10)
		local col = d.color and c or Color3.fromRGB(170, 210, 255)
		local p = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(9, 9, 9), Position = r.Position, Color = col, Material = Enum.Material.ForceField, Transparency = 0.4, CastShadow = false })
		TweenService:Create(p, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Size = Vector3.new(6.6, 7.4, 6.6) }):Play()
		animate(time, function()
			if not r.Parent then return false end
			p.Position = r.Position
			return nil
		end, function() fade(p, 0.3) end)
		Debris:AddItem(p, time + 0.6)
	end

	-- blades sweeping round the hero
	function K.spin(d, at, c)
		local time, reach = d.time or 3, d.radius or 10
		local blades = {}
		for i = 1, 4 do
			blades[i] = quickPart({ Size = Vector3.new(reach * 0.5, 0.12, 0.7), Color = i % 2 == 0 and WHITE or c, Transparency = 0.25, CastShadow = false, Position = at })
		end
		animate(time, function(_, t)
			local r = rootOf(d.userId)
			local mid = r and r.Position or at
			for i, b in blades do
				b.CFrame = CFrame.new(mid + Vector3.new(0, (i % 2) * 0.8 - 0.2, 0)) * CFrame.Angles(0, -t * 13 + i * math.pi / 2, 0) * CFrame.new(reach * 0.68, 0, 0)
			end
			return nil
		end, function() for _, b in blades do fade(b, 0.2) end end)
		for _, b in blades do Debris:AddItem(b, time + 0.5) end
	end

	-- spears of light circling the hero
	function K.orbit(d, at, c)
		local time, reach, n = d.time or 6, d.radius or 9, d.count or 6
		local spears = {}
		for i = 1, n do
			spears[i] = quickPart({ Size = Vector3.new(0.28, 0.28, 5), Color = c:Lerp(WHITE, 0.4), Transparency = 0.1, CastShadow = false, Position = at })
		end
		animate(time, function(_, t)
			local r = rootOf(d.userId)
			local mid = r and r.Position or at
			local out = reach * math.min(1, t / 0.4)
			for i, s in spears do
				s.CFrame = CFrame.new(mid + Vector3.new(0, 0.6 + math.sin(t * 3 + i) * 0.3, 0)) * CFrame.Angles(0, -t * 4 + i * math.pi * 2 / n, 0) * CFrame.new(out, 0, 0)
			end
			return nil
		end, function() for _, s in spears do s:Destroy() end end)
		for _, s in spears do Debris:AddItem(s, time + 0.3) end
	end

	function K.slash(d, at, c)
		local w = d.wide and 15 or 9
		for i = -1, 1, 2 do
			local p = quickPart({ Size = Vector3.new(1, 0.16, 0.6), CFrame = CFrame.new(at + Vector3.new(0, 1, 0)) * CFrame.Angles(0, math.random() * 0.5, math.rad(i * (d.wide and 8 or 38))),
				Color = i == 1 and c or WHITE, Transparency = 0.05, CastShadow = false })
			expandFade(p, Vector3.new(w, 0.05, 0.2), 0.28)
		end
		sparks(at + Vector3.new(0, 1, 0), 14, c, 18)
		flash(at, c, 12, 0.2)
	end

	function K.smoke(d, at, c)
		local r = d.radius or 5
		smokePuff(at, math.floor(8 + r * 1.5), Color3.fromRGB(38, 30, 52), 0.8 + r * 0.16)
		sparks(at, 10, c, 10)
	end

	-- a banner on a pole, standing in a circle of its colour
	function K.banner(d, at, c)
		local time = d.time or 8
		local g = groundBelow(at)
		disc(at, d.radius or 14, time, c, 0.8)
		local parts = {
			quickPart({ Size = Vector3.new(0.35, 11, 0.35), CFrame = CFrame.new(g + Vector3.new(0, 5.5, 0)), Color = Color3.fromRGB(96, 72, 48), Material = Enum.Material.Wood }),
			quickPart({ Size = Vector3.new(4.4, 0.3, 0.3), CFrame = CFrame.new(g + Vector3.new(0, 10.4, 0)), Color = Color3.fromRGB(200, 160, 80), Material = Enum.Material.Metal }),
			quickPart({ Size = Vector3.new(3.8, 5.6, 0.12), CFrame = CFrame.new(g + Vector3.new(0, 7.5, 0.1)), Color = c:Lerp(Color3.new(), 0.25), Material = Enum.Material.Fabric }),
			quickPart({ Size = Vector3.new(1.5, 1.5, 0.16), CFrame = CFrame.new(g + Vector3.new(0, 7.9, 0.1)) * CFrame.Angles(0, 0, math.rad(45)), Color = c:Lerp(WHITE, 0.5) }),
		}
		local cloth = parts[3].CFrame
		animate(time, function(_, t)
			parts[3].CFrame = cloth * CFrame.new(0, 2.8, 0) * CFrame.Angles(math.rad(math.sin(t * 2.2) * 5), 0, 0) * CFrame.new(0, -2.8, 0)
			return nil
		end, function() for _, p in parts do fade(p, 0.4) end end)
		for _, p in parts do Debris:AddItem(p, time + 0.6) end
		smokePuff(g + Vector3.new(0, 0.6, 0), 10, Color3.fromRGB(140, 125, 105), 1.3)
		shake(at, 0.6, 14)
	end

	function K.trap(d, at, c)
		local g, time = groundBelow(at), d.time or 12
		local base = flatRing(g + Vector3.new(0, 0.12, 0), 2.6, Color3.fromRGB(60, 58, 64), 0)
		base.Material = Enum.Material.Metal
		local eye = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(0.7, 0.7, 0.7), Position = g + Vector3.new(0, 0.3, 0), Color = c, CastShadow = false })
		animate(time, function(_, t)
			-- gone once it's sprung (see below)
			if not base.Parent then return false end
			eye.Transparency = math.sin(t * 6) > 0 and 0 or 0.7
			return nil
		end, function()
			if base.Parent then fade(base, 0.2) end
			fade(eye, 0.2)
		end)
		Debris:AddItem(base, time + 0.4)
		Debris:AddItem(eye, time + 0.4)
		kit.traps[g] = base
	end

	function K.tower(d, at, c)
		local g, time = groundBelow(at), d.time or 10
		local parts = {}
		for i = 0, 5 do
			table.insert(parts, quickPart({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.9, 2.2 - i * 0.22, 2.2 - i * 0.22), CFrame = CFrame.new(g + Vector3.new(0, 0.5 + i, 0)) * CFrame.Angles(0, 0, math.rad(90)),
				Color = i % 2 == 0 and Color3.fromRGB(70, 74, 84) or Color3.fromRGB(176, 120, 66), Material = Enum.Material.Metal }))
		end
		local ball = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(1.8, 1.8, 1.8), Position = g + Vector3.new(0, 6.8, 0), Color = c, CastShadow = false })
		stream(ball, time, { Texture = TEX_SPARK, Color = ColorSequence.new(WHITE, c), LightEmission = 1, Size = size(0.5, 0), SpreadAngle = Vector2.new(180, 180),
			Lifetime = NumberRange.new(0.2, 0.4), Rate = 24, Speed = NumberRange.new(5, 9) })
		table.insert(parts, ball)
		for _, p in parts do
			task.delay(time, fade, p, 0.4)
			Debris:AddItem(p, time + 0.6)
		end
		smokePuff(g + Vector3.new(0, 0.6, 0), 8, Color3.fromRGB(140, 125, 105), 1.2)
	end

	return function(d: any)
		local fn = K[d.kind or ""]
		if not fn then return end
		local at = d.cframe and d.cframe.Position or Vector3.zero
		-- a sprung trap: the first burst on its spot takes it away
		if d.kind == "blast" or d.kind == "spikes" then
			for g, base in kit.traps do
				if not base.Parent then
					kit.traps[g] = nil
				elseif (Vector3.new(g.X, 0, g.Z) - Vector3.new(at.X, 0, at.Z)).Magnitude < 1.5 then
					base:Destroy()
					kit.traps[g] = nil
				end
			end
		end
		fn(d, at, d.color or Color3.fromRGB(190, 200, 255))
	end
end
