--!strict
-- PathEffects (client)
-- Draws the "Path" effect: everything the heroes' paths do (see Shared/
-- PathAbilities). One effect, many kinds: `d.kind` picks the shape, `d.color`
-- the path's colour. `d.userId` ties an effect to a hero so it moves with them.
--
-- Effects.lua hands in its toolkit (parts, bursts, rings, bolts).

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local Perf = require(script.Parent.PerfController)

local TEX_SPARK = "rbxasset://textures/particles/sparkles_main.dds"
local FxKit = require(script.Parent.FxKit)
local Tex = FxKit.Tex
local TEX_FIRE = Tex.flame
local TEX_SMOKE = Tex.smoke
local WHITE = Color3.new(1, 1, 1)

return function(kit: any): (any) -> ()
	local quickPart, expandFade, flatRing = kit.quickPart, kit.expandFade, kit.flatRing
	local burst, sparks, smokePuff = kit.burst, kit.sparks, kit.smokePuff
	local bolt, flash, shake, groundBelow = kit.bolt, kit.flash, kit.shake, kit.groundBelow
	local mark, boom, chunks, embers = kit.mark, kit.boom, kit.chunks, kit.embers
	local SLASH_FLAT: CFrame = kit.slashFlat
	local FLAT = CFrame.Angles(0, 0, math.rad(90))

	local function rootOf(userId: number?): BasePart?
		local plr = userId and Players:GetPlayerByUserId(userId)
		local char = plr and plr.Character
		return char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	end

	-- run `fn(a, t)` every frame for `time` seconds (a = 0..1), then `done`
	local function animate(time: number, fn: (number, number) -> any, done: (() -> ())?)
		local t0 = os.clock()
		kit.onFrame(function(): any
			local t = os.clock() - t0
			if t >= time or fn(t / time, t) == false then
				if done then done() end
				return false
			end
			return nil
		end)
	end

	local function fade(p: BasePart, time: number)
		local out = TweenService:Create(p, TweenInfo.new(time), { Transparency = 1 })
		out:Play()
		FxKit.put(p, time + 0.05, out)
	end

	-- a steady emitter on a part, stopped after `time`
	local function stream(p: BasePart, time: number, props: any): ParticleEmitter
		local pe = Instance.new("ParticleEmitter")
		pe.LightInfluence = 0
		pe.Rotation = NumberRange.new(0, 360)
		pe.RotSpeed = NumberRange.new(-60, 60)
		pe.SpreadAngle = Vector2.new(20, 20)
		for k, v in props do (pe :: any)[k] = v end
		FxKit.dress(pe)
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
	type Look = { Material: Enum.Material, MaterialVariant: string, Color: Color3, Transparency: number }
	local function shard(at: Vector3, height: number, width: number, lean: CFrame, look: Look, wait: number, slab: boolean?)
		local cf = CFrame.new(at) * lean
		local p = FxKit.shape(slab and "Rock" or "Spike", slab and Vector3.new(width * 0.8, height * 1.2, width * 1.7) or Vector3.new(width * 1.7, height * 1.35, width * 1.7), look :: any)
			or quickPart({ Size = Vector3.new(width, height, width), Color = look.Color, Material = look.Material, CastShadow = false })
		p.CFrame = cf * CFrame.new(0, -height * 0.6, 0)
		TweenService:Create(p, TweenInfo.new(0.12, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { CFrame = cf * CFrame.new(0, height * 0.35, 0) }):Play()
		task.delay(wait, function()
			if not p.Parent then return end
			local sink = TweenService:Create(p, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { CFrame = cf * CFrame.new(0, -height * 0.9, 0) })
			sink:Play()
			kit.recycle(p, 0.4, sink)
		end)
	end
	local STONE: Look = { Material = Enum.Material.Slate, MaterialVariant = "", Color = Color3.fromRGB(74, 65, 58), Transparency = 0 }
	local BONE: Look = { Material = Enum.Material.Sandstone, MaterialVariant = "", Color = Color3.fromRGB(232, 222, 196), Transparency = 0 }
	local DEEP_ICE = Color3.fromRGB(70, 145, 220) -- (torchlight turns pale ice cream-white)
	local function iceOf(c: Color3): Look
		return { Material = Enum.Material.Ice, MaterialVariant = "", Color = c:Lerp(DEEP_ICE, 0.35 + math.random() * 0.4), Transparency = 0.12 }
	end

	-- a circle on the ground with a picture in it, slowly turning; follows a hero
	-- when tied to one
	local function disc(at: Vector3, radius: number, time: number, color: Color3, trans: number, userId: number?, pic: string?): BasePart
		local ground = groundBelow(at) + Vector3.new(0, 0.1, 0)
		local rune = FxKit.plate(pic or "rune", ground, 1, color, trans)
		local a0, last = math.random() * 6, 0
		animate(time, function(_, t)
			local r = userId and rootOf(userId)
			if r then ground = groundBelow(r.Position) + Vector3.new(0, 0.1, 0) end
			-- it only turns when it follows someone or a frame in three
			if t > 0.3 and not userId and t - last < 0.05 then return nil end
			last = t
			local k = math.min(1, t / 0.25)
			local w = radius * 2.08 * (1 - (1 - k) * (1 - k))
			if t < 0.35 then rune.Size = Vector3.new(0.05, math.max(0.1, w), math.max(0.1, w)) end
			rune.CFrame = CFrame.new(ground) * CFrame.Angles(0, a0 + t * 0.3, 0) * FLAT
			return nil
		end, function() fade(rune, 0.4) end)
		return rune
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

	-- blades, bombs, arrows and ice that fall from above, point first
	local function falling(at: Vector3, shape: string, color: Color3, time: number, height: number): BasePart
		local p: BasePart?
		local point = CFrame.Angles(math.pi, math.random() * 6, 0)
		local rest = 0.6
		if shape == "bomb" then
			p = FxKit.shape("Keg", 2.6)
			point, rest = CFrame.Angles(0.5, math.random() * 6, 0.4), 1.2
		elseif shape == "arrow" then
			p = FxKit.shape("Arrow", 3.4)
			point, rest = CFrame.Angles(math.rad(180 + math.random(-10, 10)), math.random() * 6, 0), 1.2
		elseif shape == "ice" then
			p = FxKit.shape("Spike", Vector3.new(0.9, 3, 0.9), iceOf(color))
			rest = 1
		else
			p = FxKit.shape("Sword", 11)
			point, rest = CFrame.Angles(math.pi, 0, 0), 4.2
			FxKit.strip("streak", at, at + Vector3.new(0, height, 0), color, 6, time + 0.45)
		end
		local part = p or quickPart({ Size = Vector3.new(0.4, 3, 0.4), Color = color, CastShadow = false })
		part.CFrame = CFrame.new(at + Vector3.new(0, height, 0)) * point
		TweenService:Create(part, TweenInfo.new(time, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { CFrame = CFrame.new(at + Vector3.new(0, rest, 0)) * point }):Play()
		return part
	end

	local FLAVOUR: { [string]: Color3 } = {
		holy = Color3.fromRGB(255, 226, 140), hex = Color3.fromRGB(170, 60, 210), fire = Color3.fromRGB(255, 110, 40),
		poison = Color3.fromRGB(140, 215, 70), dark = Color3.fromRGB(60, 30, 95),
	}

	local K: { [string]: (any, Vector3, Color3) -> () } = {}

	function K.pose(d, _at, _c)
		local r = rootOf(d.userId)
		if r and r.Parent then kit.playAbility(r.Parent, d.pose, d.dist) end
	end

	-- a ring that opens out from the feet
	function K.nova(d, at, c)
		local r = d.radius or 12
		local g = groundBelow(at) + Vector3.new(0, 0.25, 0)
		expandFade(flatRing(g, 2, c, 0), Vector3.new(0.05, r * 2.1, r * 2.1), 0.45)
		expandFade(flatRing(g + Vector3.new(0, 0.1, 0), 1, c:Lerp(WHITE, 0.6), 0.1, "swirl"), Vector3.new(0.05, r * 1.6, r * 1.6), 0.35)
		sparks(at + Vector3.new(0, 1, 0), 24, c, r * 1.6)
		flash(at, c, r * 1.3, 0.35)
	end

	function K.blast(d, at, c)
		local r = d.radius or 10
		local g = groundBelow(at)
		-- warm colours burn; the rest burst in their own
		local fire = c.R > 0.8 and c.R > c.B * 1.6 and c.G < 0.75
		boom(at + Vector3.new(0, 1.5, 0), r, c, fire)
		expandFade(flatRing(g + Vector3.new(0, 0.2, 0), 2, c:Lerp(WHITE, 0.25), 0), Vector3.new(0.05, r * 2.1, r * 2.1), 0.4)
		mark("scorch", g, r * 1.7, 0.9, 1.2)
		mark("magma", g, r * 1.3, 0.15, 0.8, not fire and c or nil, 0.1)
		embers(at + Vector3.new(0, 1, 0), fire and 14 or 0, r * 3)
		smokePuff(at + Vector3.new(0, 1, 0), 5, Color3.fromRGB(58, 52, 54), math.min(3, r * 0.2))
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
				CFrame.Angles(0, -ang, math.rad(-28)), STONE, 0.6, true)
		end
		mark("cracks", g, r * 2, 0.9, 1)
		mark("magma", g, r * 1.3, 0.1, 0.7, c:Lerp(WHITE, 0.3), 0.2)
		chunks(g, 7, 26, 1.2, STONE)
		expandFade(flatRing(g + Vector3.new(0, 0.2, 0), 2, c, 0.1), Vector3.new(0.05, r * 2.1, r * 2.1), 0.45)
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
				CFrame.Angles(0, -ang, math.rad(-20)) * CFrame.Angles(0, math.random() * 6, 0), iceOf(c), 0.8)
		end
		mark("frost", g, r * 2, 0.7, 0.8, c:Lerp(WHITE, 0.6))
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
		local w = d.width or 6 -- to each side, as PathAbilities.hitLine has it
		local steps = math.clamp(math.floor(len / 2.6), 3, Perf.low() and 7 or 14)
		for i = 1, steps do
			task.delay(i * 0.02, function()
				local p = groundBelow(at + dir * (len * i / steps))
				if d.flavour == "ice" or d.flavour == "bone" or d.flavour == "rock" then
					for _ = 1, 2 do
						local off = side * ((math.random() - 0.5) * 2 * w * 0.7)
						local rock = d.flavour == "rock"
						shard(p + off, 2.2 + math.random() * 2.4, rock and 1.5 or 0.75,
							CFrame.Angles(math.rad(math.random(-22, 22)), math.random() * 3, math.rad(math.random(-22, 22))),
							rock and STONE or d.flavour == "bone" and BONE or iceOf(c), 0.6, rock)
					end
					if i % 2 == 0 then mark(d.flavour == "ice" and "frost" or "cracks", p, w * 2.6, 0.6, 0.7) end
					if i % 3 == 0 then smokePuff(p + Vector3.new(0, 1, 0), 3, d.flavour == "ice" and Color3.fromRGB(205, 228, 245) or Color3.fromRGB(140, 126, 110), 1.2) end
				elseif d.flavour == "fire" then
					if i % 2 == 0 then
						mark("scorch", p, w * 2.8, 0.8, 1)
						mark("magma", p, w * 2.2, 0.25, 0.8)
					end
					burst(p + Vector3.new(0, 1.2, 0), 4, { Texture = TEX_FIRE, LightEmission = 1, Brightness = 2,
						Size = size(3, 1.2), Lifetime = NumberRange.new(0.4, 0.9), Speed = NumberRange.new(2, 5), Acceleration = Vector3.new(0, 6, 0) })
				else
					if d.flavour == "wind" and i % 2 == 0 then mark("swirl", p + Vector3.new(0, 0.6, 0), w * 2.6, 0.05, 0.4, c:Lerp(WHITE, 0.5), 0.1) end
					smokePuff(p + Vector3.new(0, 0.8, 0), 3, d.flavour == "wind" and c:Lerp(WHITE, 0.4) or Color3.fromRGB(150, 135, 115), 1.1)
				end
			end)
		end
		for s = -1, 1, 2 do
			local a, b = at + side * (s * w), to + side * (s * w)
			FxKit.strip("streak", a, b, c, 2, 0.4, 0.1)
		end
	end

	function K.beam(d, at, c)
		local to = d.to :: Vector3
		local len = (to - at).Magnitude
		if len < 0.5 then return end
		local w = d.width or 0.8
		FxKit.strip("streak", at, to, WHITE, w * 2.2, 0.28)
		FxKit.strip("streak", at, to, c, w * 4.5, 0.42)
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
		FxKit.strip("streak", g, g + Vector3.new(0, 34, 0), c, r * 2.4, 0.75)
		FxKit.strip("streak", g, g + Vector3.new(0, 34, 0), WHITE, r * 1.1, 0.55)
		mark("rune", g, r * 2.6, 0.4, 0.7, c, 0)
		K.nova(d, at, c)
	end

	function K.dome(d, at, c)
		local r, time = d.radius or 14, d.time or 5
		local p = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(2, 2, 2), Position = groundBelow(at), Color = c, Material = Enum.Material.ForceField, Transparency = 0.1, CastShadow = false })
		TweenService:Create(p, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Size = Vector3.new(r, r, r) * 2 }):Play()
		task.delay(time, fade, p, 0.4)
		Debris:AddItem(p, time + 1)
		disc(at, r, time, c, 0.25)
		stream(field(at, r, time), time, { Texture = TEX_SPARK, Color = ColorSequence.new(WHITE, c), LightEmission = 1, Size = size(0.45, 0),
			Lifetime = NumberRange.new(1.2, 2), Rate = 22, Speed = NumberRange.new(2, 4) })
	end

	function K.zone(d, at, c)
		local r, time = d.radius or 12, d.time or 4
		local col = FLAVOUR[d.flavour or ""] or c
		local dark, fire = d.flavour == "dark", d.flavour == "fire"
		if dark or fire or d.flavour == "poison" then
			-- the ground itself spoils: burnt, molten, or wet with it
			disc(at, r * 1.05, time, dark and Color3.fromRGB(150, 110, 210) or d.flavour == "poison" and Color3.fromRGB(120, 190, 60) or WHITE, 0, d.userId, "scorch")
		end
		if fire then disc(at, r * 0.95, time, WHITE, 0.1, d.userId, "magma")
		else disc(at, r, time, dark and Color3.fromRGB(150, 90, 230) or col, dark and 0.35 or 0.2, d.userId, dark and "swirl" or nil) end
		local f = field(at, r, time, d.userId)
		if d.flavour == "fire" then
			stream(f, time, { Texture = TEX_FIRE, LightEmission = 1, Brightness = 2, Size = size(3, 1.4),
				Transparency = clear(0), Lifetime = NumberRange.new(0.6, 1), Rate = 60, Speed = NumberRange.new(4, 8) })
		elseif d.flavour == "poison" or d.flavour == "dark" or d.flavour == "hex" then
			stream(f, time, { Texture = TEX_SMOKE, Color = ColorSequence.new(col, col:Lerp(Color3.new(), 0.5)), LightEmission = d.flavour == "dark" and 0 or 0.3,
				Size = size(3, 5), Transparency = clear(0.3), Lifetime = NumberRange.new(1, 1.8), Rate = 26, Speed = NumberRange.new(1, 2.5) })
		end
		if d.flavour ~= "dark" then
			stream(f, time, { Texture = TEX_SPARK, Color = ColorSequence.new(WHITE, col), LightEmission = 1, Size = size(0.4, 0),
				Lifetime = NumberRange.new(0.8, 1.5), Rate = 24, Speed = NumberRange.new(2, 5) })
		end
	end

	-- arrows or ice hammering a circle
	function K.rain(d, at, c)
		local r, time = d.radius or 14, d.time or 4
		disc(at, r, time, c, 0.35)
		local g = groundBelow(at)
		if d.shape == "ice" then disc(at, r, time, WHITE, 0.15, nil, "frost") end
		local last, gap = 0, Perf.low() and 0.09 or 0.04
		animate(time, function(_, t)
			if t - last < gap then return nil end
			last = t
			local ang, out = math.random() * math.pi * 2, math.sqrt(math.random()) * r
			local spot = g + Vector3.new(math.cos(ang) * out, 0, math.sin(ang) * out)
			local p = falling(spot, d.shape or "arrow", c, 0.22, 24)
			task.delay(0.24, function()
				if d.shape == "ice" then smokePuff(spot + Vector3.new(0, 0.4, 0), 1, Color3.fromRGB(215, 235, 250), 0.9) end
				-- same fade, but the part is used again: dozens fall a second
				expandFade(p, p.Size, 0.35)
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
				kit.recycle(p, 0)
				K.blast({ radius = r }, g, c)
			else
				expandFade(flatRing(g + Vector3.new(0, 0.2, 0), 1, c, 0), Vector3.new(0.05, r * 2.1, r * 2.1), 0.35)
				mark("cracks", g, r * 1.6, 0.6, 0.7)
				mark("rune", g, r * 1.7, 0.2, 0.6, c, 0.1)
				smokePuff(g + Vector3.new(0, 0.8, 0), 5, Color3.fromRGB(150, 136, 118), 1.3)
				sparks(g + Vector3.new(0, 1, 0), 10, c, 16)
				shake(g, 0.35, r * 2)
				task.delay(0.45, fade, p, 0.3)
			end
		end)
	end

	function K.lob(d, at, c)
		local to, time = d.to :: Vector3, d.time or 0.6
		local p = FxKit.shape("Keg", 1.9) or quickPart({ Size = Vector3.new(1, 1.6, 1), Color = Color3.fromRGB(110, 70, 40), Material = Enum.Material.Wood, CastShadow = false })
		p.Position = at
		stream(p, time, { Texture = TEX_SPARK, Color = ColorSequence.new(WHITE, c), LightEmission = 1, Size = size(0.5, 0), Lifetime = NumberRange.new(0.15, 0.3), Rate = 50, Speed = NumberRange.new(3, 6) })
		animate(time, function(a, t)
			p.CFrame = CFrame.new(at:Lerp(to, a) + Vector3.new(0, math.sin(a * math.pi) * 7, 0)) * CFrame.Angles(t * 9, 0, t * 5)
			return nil
		end, function() kit.recycle(p, 0) end)
	end

	function K.orb(d, at, c)
		local to, time = d.to :: Vector3, d.time or 3
		local core = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(3, 3, 3), Position = at, Color = c:Lerp(WHITE, 0.6), Transparency = 0.05, CastShadow = false })
		local shell = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(5, 5, 5), Position = at, Color = c, Material = Enum.Material.ForceField, Transparency = 0, CastShadow = false })
		stream(core, time, { Texture = TEX_SMOKE, Color = ColorSequence.new(c:Lerp(WHITE, 0.4), c), LightEmission = 0.8, Size = size(3, 1.6), SpreadAngle = Vector2.new(180, 180),
			Transparency = clear(0.3), Lifetime = NumberRange.new(0.4, 0.7), Rate = 24, Speed = NumberRange.new(1, 3) })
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
		local swirls = {}
		for i = 1, Perf.low() and 2 or 3 do swirls[i] = FxKit.plate("swirl", mid, r * (2.2 - i * 0.45), i == 2 and c:Lerp(WHITE, 0.5) or c, 0.1) end
		mark("scorch", mid - Vector3.new(0, 4, 0), r * 1.7, time, 0.6, Color3.fromRGB(150, 110, 210))
		stream(core, time, { Texture = TEX_SMOKE, Color = ColorSequence.new(c:Lerp(Color3.new(), 0.5), Color3.fromRGB(16, 8, 26)), Size = size(3, 4), Transparency = clear(0.3),
			SpreadAngle = Vector2.new(180, 180), Lifetime = NumberRange.new(0.5, 0.9), Rate = 26, Speed = NumberRange.new(2, 5) })
		animate(time, function(_, t)
			-- drawn in and down, turning faster toward the middle
			for i, w in swirls do
				w.CFrame = CFrame.new(mid + Vector3.new(0, i * 1.1 - 3, 0)) * CFrame.Angles(math.rad(6 * i - 10), t * (3 + i * 2.5), 0) * FLAT
			end
			return nil
		end, function()
			for _, w in swirls do fade(w, 0.3) end
			core:Destroy()
		end)
		Debris:AddItem(core, time + 0.5)
	end

	function K.twister(d, at, c)
		local to, time, r = d.to :: Vector3, d.time or 4, d.radius or 10
		local rings = {}
		for i = 1, 7 do
			rings[i] = FxKit.plate("swirl", at, 3.5 + i * r * 0.24, c:Lerp(WHITE, 0.25 + i % 2 * 0.4), 0.05)
		end
		local dust = quickPart({ Size = Vector3.new(4, 0.4, 4), Position = at, Transparency = 1, CastShadow = false })
		stream(dust, time, { Texture = TEX_SMOKE, Color = ColorSequence.new(c:Lerp(WHITE, 0.4)), Size = size(2, 5), Transparency = clear(0.4), SpreadAngle = Vector2.new(38, 38), LightInfluence = 0.5,
			Lifetime = NumberRange.new(0.7, 1.1), Rate = 46, Speed = NumberRange.new(10, 18) })
		animate(time, function(a, t)
			local g = groundBelow(at:Lerp(to, math.min(1, a * 1.02)))
			dust.Position = g + Vector3.new(0, 0.5, 0)
			for i, p in rings do
				local sway = Vector3.new(math.sin(t * 5 + i * 0.7), 0, math.cos(t * 5 + i * 0.7)) * i * 0.16
				p.CFrame = CFrame.new(g + Vector3.new(0, i * 1.9 - 1, 0) + sway) * CFrame.Angles(math.rad(math.sin(t * 8 + i) * 9), t * (15 - i), math.rad(90))
			end
			return nil
		end, function()
			for _, p in rings do fade(p, 0.25) end
		end)
		Debris:AddItem(dust, time + 1)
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
			for i = 1, 5 do
				bits[i] = FxKit.shape("Spike", Vector3.new(0.8, 2.2, 0.8), iceOf(c)) or quickPart({ Size = Vector3.new(0.5, 1.7, 0.5), Color = c, CastShadow = false })
			end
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
		local half = reach * 1.08 / 0.98
		for i = 1, 3 do blades[i] = FxKit.plate("slash", at, half * 2, i == 2 and c:Lerp(WHITE, 0.7) or c, 0) end
		local wind = FxKit.plate("swirl", at, reach * 2, c:Lerp(WHITE, 0.4), 0.45)
		animate(time, function(_, t)
			local r = rootOf(d.userId)
			local mid = r and r.Position or at
			for i, b in blades do
				-- the arc's own middle lies on the hero
				b.CFrame = CFrame.new(mid + Vector3.new(0, (i % 2) * 0.7 - 0.2, 0)) * CFrame.Angles(0, -t * 13 + i * math.pi * 2 / 3, 0) * CFrame.new(0, 0, -half * 0.55 ) * SLASH_FLAT
			end
			wind.CFrame = CFrame.new(mid - Vector3.new(0, 1.6, 0)) * CFrame.Angles(0, -t * 9, 0) * FLAT
			return nil
		end, function()
			for _, b in blades do fade(b, 0.2) end
			fade(wind, 0.25)
		end)
	end

	-- three cuts side by side, one for each claw
	local function rake(d, at, c)
		local r = rootOf(d.userId)
		local dir = r and r.CFrame.LookVector or Vector3.zAxis
		local side = d.side or 0
		local face = CFrame.lookAt(at + Vector3.new(0, 1.2, 0), at + Vector3.new(0, 1.2, 0) + dir)
		for _, s in side == 0 and { -1, 1 } or { side } do
			for i = -1, 1 do
				local p = FxKit.plate("slash", at, 6, i == 0 and c:Lerp(WHITE, 0.75) or c, 0)
				p.CFrame = face * CFrame.new(0, 0, 1.6) * CFrame.Angles(0, 0, math.rad(s * 52)) * CFrame.new(0, i * 0.85, 0) * SLASH_FLAT
				expandFade(p, Vector3.new(0.05, 9.5 - math.abs(i) * 1.6, 9.5 - math.abs(i) * 1.6), 0.24)
			end
		end
		sparks(at + Vector3.new(0, 1, 0), 9, c, 16)
		flash(at, c, 9, 0.16)
	end

	function K.slash(d, at, c)
		if d.rake then rake(d, at, c) return end
		local w = d.wide and 15 or 9
		for i = -1, 1, 2 do
			local p = FxKit.plate("slash", at, w * 0.7, i == 1 and c or c:Lerp(WHITE, 0.75), 0)
			p.CFrame = CFrame.new(at + Vector3.new(0, 1, 0)) * CFrame.Angles(0, math.random() * 6, 0) * CFrame.Angles(0, 0, math.rad(i * (d.wide and 8 or 38))) * SLASH_FLAT
			expandFade(p, Vector3.new(0.05, w * 1.25, w * 1.25), 0.3)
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
		disc(at, d.radius or 14, time, c, 0.25)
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
		local base = quickPart({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.18, 2.6, 2.6), CFrame = CFrame.new(g + Vector3.new(0, 0.12, 0)) * FLAT,
			Color = Color3.fromRGB(60, 58, 64), Material = Enum.Material.Metal, CastShadow = false })
		mark("rune", g, 4.5, 0.4, 0.8, c, 0.2)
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
