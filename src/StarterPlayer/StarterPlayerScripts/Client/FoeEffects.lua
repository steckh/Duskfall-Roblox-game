--!strict
-- FoeEffects (client)
-- Draws what the depths' own foes do (server: FoePowers): thrown rocks, diggers'
-- mounds, rays, breath, waves and patches on the ground. The warnings here are
-- the shapes SlamWarn and LineWarn don't cover.
--
-- Effects.lua hands in its toolkit; it also skips anything too far to see.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")
local Perf = require(script.Parent.PerfController)

local FxKit = require(script.Parent.FxKit)
local TEX_SPARK = "rbxasset://textures/particles/sparkles_main.dds"
local TEX_FIRE = FxKit.Tex.flame
local TEX_SMOKE = FxKit.Tex.smoke
local WHITE = Color3.new(1, 1, 1)
local WARN = Color3.fromRGB(255, 80, 50)
local DIRT = Color3.fromRGB(104, 86, 70)

-- what a thrown thing is made of
local THROWN = {
	rock = { color = Color3.fromRGB(110, 100, 92), mat = Enum.Material.Slate },
	ice = { color = Color3.fromRGB(96, 168, 228), mat = Enum.Material.Ice },
	lava = { color = Color3.fromRGB(255, 110, 40), mat = Enum.Material.CrackedLava },
}
-- patches: the pool's colour and what rises from it
local PATCH = {
	poison = { pic = "puddle", color = Color3.fromRGB(120, 200, 60), tex = TEX_SMOKE, size = 1.4, rate = 5, light = 0.2 },
	spore = { pic = "puddle", color = Color3.fromRGB(190, 200, 90), tex = TEX_SPARK, size = 0.5, rate = 16, light = 0.6 },
	frost = { pic = "frost", color = Color3.fromRGB(160, 220, 255), tex = TEX_SPARK, size = 0.45, rate = 8, light = 1 },
	brine = { pic = "puddle", color = Color3.fromRGB(70, 200, 200), tex = TEX_SPARK, size = 0.45, rate = 9, light = 0.8 },
	fire = { pic = "magma", color = Color3.fromRGB(255, 110, 40), tex = TEX_FIRE, size = 2, rate = 14, light = 1 },
}

return function(kit: any): { [string]: (any) -> () }
	local quickPart, expandFade, recycle, onFrame = kit.quickPart, kit.expandFade, kit.recycle, kit.onFrame
	local smokePuff, sparks = kit.smokePuff, kit.sparks
	local FX: { [string]: (any) -> () } = {}

	local function grow(a: number, b: number): NumberSequence
		return NumberSequence.new({ NumberSequenceKeypoint.new(0, a), NumberSequenceKeypoint.new(1, b) })
	end

	-- lay a bar between two points
	local function span(p: BasePart, a: Vector3, b: Vector3, width: number)
		local len = (b - a).Magnitude
		if len < 0.05 then return end
		p.Size = Vector3.new(width, width, len)
		p.CFrame = CFrame.lookAt(a, b) * CFrame.new(0, 0, -len / 2)
	end

	-- heroes, foes and anything soft let a ray through
	local solid = RaycastParams.new()
	solid.FilterType = Enum.RaycastFilterType.Exclude
	solid.RespectCanCollide = true
	local function skipBodies()
		local list: { Instance } = {}
		local foes = Workspace:FindFirstChild("Enemies")
		if foes then table.insert(list, foes) end
		for _, p in Players:GetPlayers() do
			if p.Character then table.insert(list, p.Character) end
		end
		solid.FilterDescendantsInstances = list
	end

	-- a rock, a lump of ice or lava in a high arc onto its mark
	function FX.Lob(d)
		local from, goal = d.cframe.Position, d.goal
		if typeof(goal) ~= "Vector3" then return end
		local look = THROWN[d.look or "rock"] or THROWN.rock
		local size = math.clamp(d.size or 3, 1.5, 5)
		local lava = d.look == "lava"
		local rock = (lava and FxKit.shape("LavaBall", size) or FxKit.shape("Rock", Vector3.new(1, 0.85, 0.95) * size, { Color = look.color, Material = look.mat, MaterialVariant = "" }))
			or quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.one * size, Color = look.color, Material = look.mat, CastShadow = false })
		rock.CFrame = CFrame.new(from)
		local tail = 0
		local high = 9 + (goal - from).Magnitude * 0.25
		local time = math.max(0.2, d.time or 1)
		local t0 = os.clock()
		onFrame(function(): any
			local a = (os.clock() - t0) / time
			if a >= 1 then
				recycle(rock, 0)
				smokePuff(goal + Vector3.new(0, 0.5, 0), 6, lava and DIRT or look.color:Lerp(DIRT, 0.5), size * 0.5)
				if lava then
					kit.mark("magma", goal, size * 2.6, 0.5, 1.2)
					kit.embers(goal + Vector3.new(0, 0.5, 0), 10, 22)
				else
					kit.mark("cracks", goal, size * 2.4, 0.5, 0.8)
					kit.chunks(goal, 4, 14, size * 0.3, { Color = look.color, Material = look.mat, MaterialVariant = "" })
				end
				return false
			end
			if lava and a >= tail then
				tail = a + (Perf.low() and 0.12 or 0.06)
				kit.burst(rock.Position, 2, { Texture = TEX_FIRE, LightEmission = 0.6, Brightness = 1.4, Size = grow(size * 0.7, size * 0.2),
					Lifetime = NumberRange.new(0.25, 0.4), Speed = NumberRange.new(0, 2) })
			end
			rock.CFrame = CFrame.new(from:Lerp(goal, a) + Vector3.new(0, 4 * high * a * (1 - a), 0)) * CFrame.Angles(a * 9, a * 5, 0)
			return nil
		end)
	end

	-- lumps of earth thrown up where something digs, or all the way to `goal`
	function FX.Burrow(d)
		local from = d.cframe.Position
		local r = math.clamp(d.radius or 4, 2, 8)
		local goal = typeof(d.goal) == "Vector3" and d.goal or nil
		smokePuff(from + Vector3.new(0, 0.6, 0), 8, DIRT, r * 0.35)
		local n = Perf.low() and 4 or 7
		for i = 1, n do
			local a = i / n
			local ang = a * math.pi * 2
			local at = goal and from:Lerp(goal, a) or from + Vector3.new(math.cos(ang) * r * 0.5, 0, math.sin(ang) * r * 0.5)
			task.delay(goal and a * (d.time or 0.8) * 0.85 or 0, function()
				local lump = FxKit.shape("Rock", Vector3.new(0.6, 0.5, 0.55) * r, { Color = DIRT, Material = Enum.Material.Slate, MaterialVariant = "" })
					or quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.one * r * 0.55, Color = DIRT, Material = Enum.Material.Slate, CastShadow = false })
				lump.CFrame = CFrame.new(at - Vector3.new(0, r * 0.3, 0)) * CFrame.Angles(0, ang * 3, 0)
				local up = TweenService:Create(lump, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, true, 0.12),
					{ Position = at + Vector3.new(0, r * 0.12, 0) })
				up:Play()
				recycle(lump, 0.46, up)
			end)
		end
	end

	-- a chain, a wrap or a pike: one bright line, there and gone
	function FX.Lash(d)
		local len, w = d.length or 20, d.width or 1
		local line = quickPart({ Size = Vector3.new(w, w * 0.6, len), CFrame = d.cframe * CFrame.new(0, 0, -len / 2),
			Color = (d.color or WHITE):Lerp(WHITE, 0.3), Transparency = 0.1, CastShadow = false })
		expandFade(line, Vector3.new(w * 0.15, w * 0.15, len), d.time or 0.3)
	end

	-- the local hero is pulled to a spot. Their own body is this client's to move,
	-- as with a roll (InputController); walls still stop it
	function FX.Drag(d)
		local char = Players.LocalPlayer.Character
		local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not root then return end
		local to = (d.cframe.Position - root.Position) * Vector3.new(1, 0, 1)
		if to.Magnitude < 2 or to.Magnitude > 40 then return end
		local time = math.max(0.15, d.time or 0.35)
		local att = Instance.new("Attachment")
		att.Parent = root
		local pull = Instance.new("LinearVelocity")
		pull.Attachment0 = att
		pull.RelativeTo = Enum.ActuatorRelativeTo.World
		pull.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
		pull.PrimaryTangentAxis = Vector3.xAxis
		pull.SecondaryTangentAxis = Vector3.zAxis
		pull.MaxForce = 1e6
		pull.PlaneVelocity = Vector2.new(to.X, to.Z) / time
		pull.Parent = root
		task.delay(time, function()
			pull:Destroy()
			att:Destroy()
		end)
	end

	-- a link between a healer and the foe it mends, for as long as it holds
	function FX.Mend(d)
		local healer, foe = d.foe, d.target
		local a = healer and healer:IsA("Model") and healer.PrimaryPart
		local b = foe and foe:IsA("Model") and foe.PrimaryPart
		if not a or not b then return end
		local link = quickPart({ Color = Color3.fromRGB(120, 230, 130), Transparency = 0.35, CastShadow = false })
		span(link, a.Position, b.Position, 0.5)
		local t0, time = os.clock(), d.time or 1.4
		onFrame(function(): any
			local t = os.clock() - t0
			-- (the mark may reach this client a moment after the effect)
			if t > time or not a.Parent or not b.Parent or (t > 0.4 and not healer:GetAttribute("Mending")) then
				recycle(link, 0)
				return false
			end
			span(link, a.Position, b.Position, 0.35 + 0.2 * math.sin(t * 18))
			return nil
		end)
	end

	-- A ray that sweeps round its foe. First a thin line runs along the whole
	-- sweep, so a hero sees which way it goes, then the ray itself.
	function FX.Beam(d)
		local eye, foe = d.cframe.Position, d.foe
		local color = d.color or Color3.fromRGB(150, 220, 255)
		local warnFor, time, reach = d.warn or 0.9, d.time or 2, d.length or 40
		local ray = quickPart({ Color = color, Transparency = 0.6, CastShadow = false })
		local core = quickPart({ Color = WHITE, Transparency = 1, CastShadow = false })
		skipBodies()
		local t0, dust = os.clock(), 0
		onFrame(function(): any
			local t = os.clock() - t0
			if t > warnFor + time or not foe or not foe.Parent or (t > 0.4 and not foe:GetAttribute("Beaming")) then
				recycle(ray, 0)
				recycle(core, 0)
				return false
			end
			local live = t >= warnFor
			local a = d.start + d.span * (live and (t - warnFor) / time or t / warnFor)
			local dir = Vector3.new(math.cos(a), 0, math.sin(a))
			local hit = Workspace:Raycast(eye, dir * reach, solid)
			local tip = hit and hit.Position or eye + dir * reach
			span(ray, eye, tip, live and 2 + 0.3 * math.sin(t * 40) or 0.25)
			ray.Transparency = live and 0.45 or 0.5
			if live then
				core.Transparency = 0.05
				span(core, eye, tip, 0.7)
				if t > dust then
					dust = t + 0.15
					sparks(tip, 3, color, 10)
				end
			end
			return nil
		end)
	end

	-- the ground a breath will cover, lit row by row from the mouth outward
	function FX.ConeWarn(d)
		local r, half, time = d.radius or 20, d.half or 0.5, d.time or 0.9
		-- its outline at once, and the same shape filling it from the mouth out
		local wide = 2 * math.sin(half) -- (for each stud of length)
		local function slice(len: number, lift: number): CFrame
			return d.cframe * CFrame.new(0, lift, -len / 2) * FxKit.ALONG
		end
		for i, c in { WARN, Color3.fromRGB(255, 150, 80) } do
			local len = i == 1 and r or 1
			local p = FxKit.plate("wedge", d.cframe.Position, 1, c, 0.2 + i * 0.05)
			p.Size, p.CFrame = Vector3.new(0.05, len, len * wide), slice(len, 0.06 + i * 0.06)
			local grow = i == 2 and TweenService:Create(p, TweenInfo.new(time, Enum.EasingStyle.Linear), { Size = Vector3.new(0.05, r, r * wide), CFrame = slice(r, 0.18) }) or nil
			if grow then grow:Play() end
			recycle(p, time + 0.05, grow)
		end
	end

	function FX.Breath(d)
		local r, time = d.radius or 20, d.time or 1
		local mouth = quickPart({ Size = Vector3.new(1.5, 1.5, 0.5), CFrame = d.cframe, Transparency = 1, CastShadow = false })
		local pe = Instance.new("ParticleEmitter")
		pe.Texture = TEX_FIRE
		pe.Color = ColorSequence.new(Color3.fromRGB(255, 220, 120), Color3.fromRGB(255, 80, 30))
		pe.LightEmission = 1
		pe.LightInfluence = 0
		pe.EmissionDirection = Enum.NormalId.Front
		pe.SpreadAngle = Vector2.new(math.deg(d.half or 0.5), 8)
		pe.Size = grow(1.5, 6)
		pe.Transparency = grow(0.1, 1)
		pe.Lifetime = NumberRange.new(0.4, 0.55)
		pe.Speed = NumberRange.new(r * 1.7, r * 2.1)
		pe.Rate = Perf.low() and 45 or 90
		FxKit.dress(pe)
		pe.Parent = mouth
		task.delay(time, function() pe.Enabled = false end)
		recycle(mouth, time + 0.6)
		kit.flash(d.cframe.Position, Color3.fromRGB(255, 130, 50), 24, time)
	end

	local FOAM = Color3.fromRGB(196, 250, 244)
	local SEA = Color3.fromRGB(30, 130, 140)

	-- drops thrown up in a ring, and foam that settles
	function FX.Splash(d)
		local at, r = d.cframe.Position, math.clamp(d.radius or 4, 2, 14)
		local low = Perf.low()
		kit.burst(at + Vector3.new(0, 0.4, 0), low and 8 or 18, { Texture = TEX_SPARK, Color = ColorSequence.new(FOAM, SEA), LightEmission = 0.7,
			Size = grow(0.9, 0.15), Lifetime = NumberRange.new(0.4, 0.75), Speed = NumberRange.new(r * 1.6, r * 3.2),
			SpreadAngle = Vector2.new(48, 48), Acceleration = Vector3.new(0, -46, 0) })
		kit.burst(at + Vector3.new(0, 0.6, 0), low and 3 or 7, { Texture = TEX_SMOKE, Color = ColorSequence.new(FOAM), LightEmission = 0.3,
			Size = grow(r * 0.35, r * 0.7), Transparency = grow(0.55, 1), Lifetime = NumberRange.new(0.4, 0.7), Speed = NumberRange.new(2, r) })
		kit.mark("puddle", at, r * 2, 0.15, 0.9, SEA)
	end

	-- the light of something that wants heroes nearer: rings that shrink onto it
	function FX.Lure(d)
		local foe, color, r, time = d.foe, (d.color or SEA):Lerp(FOAM, 0.45), d.radius or 26, d.time or 1.7
		local body = foe and foe:IsA("Model") and foe.PrimaryPart
		if not body then return end
		local foot = body.Position - Vector3.new(0, body.Size.Y / 2 - 0.35, 0)
		kit.flash(d.cframe.Position, color, 34, time)
		local rings: { BasePart } = {}
		for i = 1, Perf.low() and 2 or 4 do rings[i] = FxKit.plate("swirl", foot + Vector3.new(0, i * 0.03, 0), r * 2, color, 0.5) end
		local t0 = os.clock()
		onFrame(function(): any
			local a = (os.clock() - t0) / time
			if a >= 1 or not body.Parent or foe:GetAttribute("Dead") then
				for _, p in rings do recycle(p, 0) end
				return false
			end
			for i, p in rings do
				local k = (a * 2.4 + i / #rings) % 1 -- 0 wide, 1 at its feet
				local wide = r * 2 * (1 - k) + 2
				p.Size = Vector3.new(0.05, wide, wide)
				p.Transparency = 1 - math.sin(k * math.pi) * 0.75
			end
			return nil
		end)
	end

	-- the local hero slides toward it, slower than they walk. Their own body is
	-- this client's to move; a wall still stops it. One at a time: two together
	-- would be faster than anyone runs
	local pulling: any = nil
	function FX.Pull(d)
		if pulling and os.clock() < pulling.till then return end
		local char = Players.LocalPlayer.Character
		local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not root then return end
		local t0, time, speed, foe = os.clock(), d.time or 1.7, d.speed or 10, d.foe
		local last = t0
		local mine = { till = t0 + time }
		pulling = mine
		local stun = foe and foe:GetAttribute("StunnedUntil")
		onFrame(function(): any
			local now = os.clock()
			local dt = math.min(now - last, 0.05)
			last = now
			if now - t0 > time or not root.Parent or root.Anchored or not foe or not foe.Parent or foe:GetAttribute("Dead")
				or foe:GetAttribute("StunnedUntil") ~= stun then -- (stunned meanwhile: it lets go)
				if pulling == mine then pulling = nil end
				return false
			end
			local to = (d.cframe.Position - root.Position) * Vector3.new(1, 0, 1)
			if to.Magnitude < 4 then return nil end
			skipBodies()
			if not Workspace:Raycast(root.Position, to.Unit * 2.5, solid) then root.CFrame += to.Unit * speed * dt end
			return nil
		end)
	end

	-- a row of shapes across a lane, so a wide one isn't a single stretched
	-- mesh: { shape, x, forward, scale }. Empty if the place lacks the mesh.
	local function rowOf(name: string, w: number, each: number, height: number, props): { any }
		local row = {}
		local n = Perf.low() and 2 or math.max(2, math.ceil(w / each))
		local step = w / n
		for i = 1, n do
			local k = 0.88 + 0.12 * ((i * 7) % 3)
			local p = FxKit.shape(name, Vector3.new(step * 1.35, height * k, height), props)
			if not p then return row end
			table.insert(row, { p, (i - (n + 1) / 2) * step, (i % 2) * 0.8, k })
		end
		return row
	end

	-- the row sinks away and its shapes go back to the pool
	local function dropRow(row: { any }, life: number)
		for _, r in row do
			local p = r[1] :: BasePart
			local sink = TweenService:Create(p, TweenInfo.new(life, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
				CFrame = p.CFrame - Vector3.new(0, p.Size.Y + 1, 0),
			})
			sink:Play()
			FxKit.put(p, life, sink)
		end
	end

	-- a breaking wave: a curl of water with foam on its lip
	local function seaWave(d)
		local len, w, time = d.length or 30, d.width or 12, math.max(0.1, d.time or 1)
		local from = d.cframe
		local low = Perf.low()
		local row = rowOf("Wave", w, 4.4, 5, nil)
		local meshed = #row > 0
		local body = not meshed and quickPart({ Size = Vector3.new(w, 4.6, 2.6), Color = SEA, Material = Enum.Material.Glass, Transparency = 0.3, CFrame = from, CastShadow = false }) or nil
		-- (with the mesh the lip is only where the spray comes from)
		local lip = quickPart({ Size = Vector3.new(w * 0.98, 0.9, 2), Color = FOAM, Material = Enum.Material.SmoothPlastic, Transparency = meshed and 1 or 0.15, CFrame = from, CastShadow = false })
		local spray = Instance.new("ParticleEmitter")
		spray.Texture, spray.LightEmission, spray.LightInfluence = TEX_SMOKE, 0.35, 0.2
		spray.Color = ColorSequence.new(FOAM)
		spray.Size, spray.Transparency = grow(1.4, 3), grow(0.35, 1)
		spray.Lifetime, spray.Rate = NumberRange.new(0.35, 0.6), low and 16 or 44
		spray.Speed, spray.EmissionDirection, spray.Acceleration = NumberRange.new(4, 9), Enum.NormalId.Top, Vector3.new(0, -14, 0)
		FxKit.dress(spray)
		spray.Parent = lip
		local t0 = os.clock()
		onFrame(function(): any
			local a = (os.clock() - t0) / time
			if a >= 1 then
				spray:Destroy()
				FX.Splash({ cframe = from * CFrame.new(0, 0, -len), radius = w * 0.6 })
				if body then expandFade(body, Vector3.new(w, 0.3, 5), 0.3) end
				dropRow(row, 0.35)
				expandFade(lip, Vector3.new(w, 0.3, 6), 0.3)
				return false
			end
			-- it stands up as it leaves and leans into its run
			local up = math.min(1, a * 6)
			local at = from * CFrame.new(0, -1.6 + up * 3.4 + 0.25 * math.sin(a * 22), -len * a)
			if body then body.CFrame = at * CFrame.Angles(math.rad(-24), 0, 0) end
			for i, r in row do
				r[1].CFrame = at * CFrame.new(r[2], (r[4] - 1) * 2.5 + 0.2 * math.sin(a * 18 + i * 2), -r[3]) * CFrame.Angles(math.rad(-6 + 4 * math.sin(a * 14 + i)), 0, 0)
			end
			lip.CFrame = at * CFrame.new(0, 2.1, -1.5) * CFrame.Angles(math.rad(-38), 0, 0)
			return nil
		end)
	end

	-- a ridge of glowing rock that runs down its marked lane
	function FX.Wave(d)
		if d.look == "water" then seaWave(d) return end
		local len, w, time = d.length or 30, d.width or 7, math.max(0.1, d.time or 0.7)
		local from = d.cframe
		-- boulders heaved up side by side, tumbling as they come
		local row = rowOf("Rock", w, 2.8, 3.6, { Color = Color3.fromRGB(96, 74, 66), Material = Enum.Material.Basalt, MaterialVariant = "" })
		local rock = quickPart({ Size = Vector3.new(w, 4, 2.2), Color = Color3.fromRGB(70, 50, 46), Material = Enum.Material.Slate, Transparency = #row > 0 and 1 or 0, CFrame = from, CastShadow = false })
		local flames = Instance.new("ParticleEmitter")
		flames.Texture, flames.LightEmission, flames.LightInfluence, flames.Brightness = TEX_FIRE, 0.6, 0, 1.4
		flames.Size, flames.Lifetime, flames.Rate = grow(3, 1), NumberRange.new(0.3, 0.5), Perf.low() and 14 or 32
		flames.Speed, flames.EmissionDirection = NumberRange.new(3, 7), Enum.NormalId.Top
		FxKit.dress(flames)
		flames.Parent = rock
		local glow = quickPart({ Material = Enum.Material.CrackedLava, Size = Vector3.new(w * 0.92, 2.6, 2.6), Color = Color3.fromRGB(255, 110, 40), Transparency = 0.15, CFrame = from, CastShadow = false })
		local t0, dust = os.clock(), 0
		onFrame(function(): any
			local a = (os.clock() - t0) / time
			if a >= 1 then
				expandFade(rock, Vector3.new(w, 0.4, 3), 0.25)
				dropRow(row, 0.25)
				expandFade(glow, Vector3.new(w, 0.2, 4), 0.25)
				return false
			end
			local at = from * CFrame.new(0, 0.6 + 0.4 * math.sin(a * 30), -len * a) * CFrame.Angles(math.rad(-25), 0, 0)
			rock.CFrame = at
			for i, r in row do
				r[1].CFrame = at * CFrame.new(r[2], 0.3 * math.sin(a * 26 + i * 2), -r[3]) * CFrame.Angles(-a * 9 - i, i * 1.3, 0)
			end
			glow.CFrame = at * CFrame.new(0, -0.9, 0.5)
			if a > dust then
				dust = a + 0.14
				smokePuff(at.Position, 4, DIRT, 1.6)
			end
			return nil
		end)
	end

	-- a shell of ice flies apart
	function FX.Shatter(d)
		local at, r = d.cframe.Position, math.clamp(d.radius or 3, 1.5, 8)
		local color = d.color or Color3.fromRGB(176, 226, 255)
		for i = 1, Perf.low() and 5 or 9 do
			local ang = i * 2.4
			local out = Vector3.new(math.cos(ang), 0.2 + 0.3 * (i % 3), math.sin(ang))
			local size = Vector3.new(0.6, 1.9, 0.6) * (0.7 + (i % 3) * 0.3)
			local shard = FxKit.shape("Spike", size, { Color = color:Lerp(Color3.fromRGB(70, 145, 220), 0.4), Material = Enum.Material.Ice, MaterialVariant = "", Transparency = 0.1 })
				or quickPart({ Size = size, Color = color, Material = Enum.Material.Ice, Transparency = 0.2, CastShadow = false })
			shard.CFrame = CFrame.new(at + out * r * 0.6) * CFrame.Angles(ang, ang * 2, 0)
			local fly = TweenService:Create(shard, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ CFrame = CFrame.new(at + out * r * 2 - Vector3.new(0, r * 0.4, 0)) * CFrame.Angles(ang * 3, ang, 0), Transparency = 1 })
			fly:Play()
			recycle(shard, 0.5, fly)
		end
		sparks(at, 14, color, 16)
		kit.flash(at, color, 14, 0.3)
	end

	-- a pool on the ground: drawn in while it does nothing, gone when it's over.
	-- One part and one emitter each, as a room can hold more than a dozen
	function FX.Patch(d)
		local look = PATCH[d.kind or ""]
		if not look then return end
		local r, arm, time = d.radius or 4, d.arm or 0.5, d.time or 4
		-- (a hair apart in height, or overlapping pools flicker)
		local at = d.cframe.Position + Vector3.new(0, 0.1 + math.random() * 0.06, 0)
		local pool = FxKit.plate(look.pic, at, r * 0.4, look.pic == "puddle" and look.color or nil, 0.8)
		local open = TweenService:Create(pool, TweenInfo.new(arm, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Size = Vector3.new(0.05, r * 2.1, r * 2.1), Transparency = 0.1 })
		open:Play()
		local pe = Instance.new("ParticleEmitter")
		pe.Texture = look.tex
		pe.Color = ColorSequence.new(look.color:Lerp(WHITE, 0.3), look.color)
		pe.LightEmission = look.light
		pe.LightInfluence = 0
		pe.Size = grow(look.size, look.size * 0.3)
		pe.Transparency = grow(0.35, 1)
		pe.Lifetime = NumberRange.new(0.6, 1.1)
		pe.Speed = NumberRange.new(1, 2.5)
		-- the cylinder lies on its side, right end up
		pe.EmissionDirection = Enum.NormalId.Right
		pe.Rate = Perf.low() and look.rate * 0.4 or look.rate
		FxKit.dress(pe)
		pe.Parent = pool
		task.delay(math.max(arm, time - 0.4), function()
			if not pool.Parent then return end
			pe.Enabled = false
			TweenService:Create(pool, TweenInfo.new(0.4), { Transparency = 1 }):Play()
		end)
		task.delay(time + 0.45, function() pe:Destroy() end) -- (the plate is used again)
		recycle(pool, time + 0.5, open)
	end

	return FX
end
