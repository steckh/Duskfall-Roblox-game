--!strict
-- HazardEffects (client)
-- Draws the hazards of fight rooms (server: Hazards). What stands in the room is
-- built by the server; here are the warnings and the blows. Every warning marks
-- the exact ground it will hit and fills up as the time runs out, brightly
-- enough to read where there is no light, and has a sound of its own.
--
-- Effects.lua hands in its toolkit; it also skips anything too far to see.

local Perf = require(script.Parent.PerfController)
local FxKit = require(script.Parent.FxKit)

local WARN = Color3.fromRGB(255, 80, 50)
local HOT = Color3.fromRGB(255, 130, 70)
local SHADE = Color3.fromRGB(16, 12, 14)
local ROCK = Color3.fromRGB(96, 86, 80)
local SMOKE = Color3.fromRGB(70, 62, 60)
local SONG = Color3.fromRGB(255, 130, 210)
local SAFE = Color3.fromRGB(110, 255, 190)
local ICE = Color3.fromRGB(190, 232, 255)
local AMBER = Color3.fromRGB(255, 170, 60)

return function(kit: any): { [string]: (any) -> () }
	local quickPart, expandFade, recycle, onFrame = kit.quickPart, kit.expandFade, kit.recycle, kit.onFrame
	local sparks, smokePuff, flash, shake, sound = kit.sparks, kit.smokePuff, kit.flash, kit.shake, kit.sound
	local FX: { [string]: (any) -> () } = {}

	-- how often each hazard was stopped: a warning from before that ends at once
	local stops: { [number]: number } = {}
	function FX.HazardStop(d)
		if d.hid then stops[d.hid] = (stops[d.hid] or 0) + 1 end
	end

	-- `step(a)` every frame while a goes from 0 to 1, then the parts are put away
	-- and `done` is called, unless the hazard was stopped
	local function run(d, time: number, parts: { BasePart }, step: (number) -> (), done: (() -> ())?)
		local t0, stop = os.clock(), stops[d.hid]
		onFrame(function(): any
			local a = (os.clock() - t0) / time
			if a >= 1 or stops[d.hid] ~= stop then
				for _, p in parts do recycle(p, 0) end
				if done and stops[d.hid] == stop then done() end
				return false
			end
			step(a)
			return nil
		end)
	end

	local function disc(at: Vector3, radius: number, lift: number, color: Color3?, t: number, pic: string?): BasePart
		return FxKit.plate(pic or "danger", at + Vector3.new(0, lift + 0.05, 0), radius * 2, color, t)
	end
	local function rockOf(size: Vector3, color: Color3, material: Enum.Material, t: number): BasePart
		return FxKit.shape("Rock", size, { Color = color, Material = material, MaterialVariant = "", Transparency = t })
			or quickPart({ Size = size, Color = color, Material = material, Transparency = t, CastShadow = false })
	end
	local function widen(p: BasePart, radius: number)
		p.Size = Vector3.new(0.12, radius * 2, radius * 2)
	end
	local function ring(at: Vector3, from: number, to: number, color: Color3, time: number)
		expandFade(disc(at, from, 0.4, color, 0, "shock"), Vector3.new(0.12, to * 2, to * 2), time)
	end

	-- ===== loose ceiling: a shadow in a glowing rim, then the rock =====
	function FX.CeilingWarn(d)
		local at, r, time = d.cframe.Position, d.radius or 6, d.time or 1.2
		local rim = disc(at, r, 0.1, WARN, 0.35)
		local shade = disc(at, 1, 0.18, SHADE, 0, "glow")
		local rock = rockOf(Vector3.new(r * 1.05, r * 0.85, r * 0.95), ROCK, Enum.Material.Slate, 1)
		rock.CFrame = CFrame.new(at + Vector3.new(0, 34, 0))
		sound("Block", at, 0.7, 0.6)
		local shed = 0
		run(d, time, { rim, shade, rock }, function(a)
			-- the rim that is left gets thinner until the shadow fills it
			widen(shade, 1 + (r * 1.2 - 1) * a)
			-- grit comes down first
			if a >= shed then
				shed += Perf.low() and 0.5 or 0.25
				smokePuff(at + Vector3.new(0, 9, 0), 2, SMOKE, 0.7)
			end
			local fall = math.clamp((a - 0.72) / 0.28, 0, 1)
			if fall > 0 then
				rock.Transparency = 0
				rock.CFrame = CFrame.new(at + Vector3.new(0, 34 - 32 * fall * fall, 0)) * CFrame.Angles(fall * 2, fall * 3, 0)
			end
		end, function()
			ring(at, r * 0.4, r * 1.1, HOT, 0.35)
			smokePuff(at + Vector3.new(0, 1, 0), 10, ROCK, 2.2)
			kit.mark("cracks", at, r * 1.9, 0.9, 1)
			kit.chunks(at, 6, 24, r * 0.22, { Color = ROCK, Material = Enum.Material.Slate, MaterialVariant = "" })
			shake(at, 0.7, r)
			sound("Slam", at, 0.8, 1.1)
		end)
	end

	-- ===== what falls in a boss's hall and stays: slime, webs, the night =====
	local SKINS: { [string]: any } = {
		slime = { pic = "puddle", color = Color3.fromRGB(120, 214, 96), clear = 0.12, fall = "Slam", pitch = 1.7 },
		webs = { pic = "web", color = Color3.fromRGB(236, 238, 248), clear = 0, fall = "Whoosh", pitch = 0.8 },
		night = { pic = "puddle", color = Color3.fromRGB(46, 24, 74), clear = 0, fall = "Magic", pitch = 0.5 },
	}
	function FX.Mire(d)
		local skin = SKINS[d.skin]
		if not skin then return end
		local at, r, time = d.cframe.Position, d.radius or 7, d.time or 1.2
		local rim = disc(at, r, 0.1, WARN, 0.35)
		local parts = { rim }
		-- a web comes down flat and turning, slime as a drop, the night out of the ground
		local thing: BasePart
		if d.skin == "slime" then
			thing = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.one * r * 0.55, Color = skin.color, Material = Enum.Material.Glass, Transparency = 1, CastShadow = false })
		else
			thing = disc(at, d.skin == "webs" and r or 1, 0.2, skin.color, d.skin == "webs" and 1 or 0.2, skin.pic)
		end
		table.insert(parts, thing)
		local flat = thing.CFrame - thing.CFrame.Position
		local turn = math.random() * 6.28
		sound(skin.fall, at, 0.5, skin.pitch)
		run(d, time, parts, function(a)
			if d.skin == "night" then
				widen(thing, 1 + (r - 1) * a)
				return
			end
			local fall = math.clamp((a - 0.35) / 0.65, 0, 1)
			if fall <= 0 then return end
			thing.Transparency = 0.1
			local up = at + Vector3.new(0, 0.2 + 26 * (1 - fall * fall), 0)
			thing.CFrame = CFrame.new(up) * CFrame.Angles(0, turn + fall * 1.2, 0) * flat
		end, function()
			local lies = disc(at, r, 0.14, skin.color, skin.clear, skin.pic)
			local edge = disc(at, r, 0.08, skin.color, 0.55, "shock")
			lies.CFrame = CFrame.Angles(0, turn + 1.2, 0) * (lies.CFrame - lies.CFrame.Position) + lies.CFrame.Position
			if d.skin == "slime" then
				kit.chunks(at, 5, 18, r * 0.12, { Color = skin.color, Material = Enum.Material.Glass, MaterialVariant = "" })
			end
			smokePuff(at + Vector3.new(0, 0.6, 0), 4, skin.color, 1.6)
			local soft = d.skin == "night" and 0.4 or 0
			run(d, d.stay or 7, { lies, edge }, function(a)
				-- it thins out at the end, so nobody is held by what they can't see
				local gone = math.clamp((a - 0.85) / 0.15, 0, 1)
				lies.Transparency = skin.clear + (0.75 - skin.clear) * gone
				edge.Transparency = 0.55 + 0.35 * gone
				if soft > 0 then widen(lies, r * (1 + 0.03 * math.sin(a * 40))) end
			end)
		end)
	end
	-- a boss at half health: what the hall hid comes up out of the ground
	function FX.HallWakes(d)
		for _, at in d.spots or {} do
			ring(at, 1, 6, HOT, 0.5)
			smokePuff(at + Vector3.new(0, 1, 0), 10, ROCK, 2)
		end
		shake(d.cframe.Position, 1, 60)
		sound("Slam", d.cframe.Position, 1, 0.6)
	end

	-- ===== powder kegs =====
	function FX.KegFuse(d)
		local at, r, time = d.cframe.Position, d.radius or 9, d.time or 0.9
		local rim, fill = disc(at, r, 0.1, WARN, 0.6), disc(at, 1, 0.18, HOT, 0.45)
		local top = at + Vector3.new(0, (d.tall or 3.8) + 0.6, 0)
		sound("Whoosh", at, 1, 1.7)
		local beat = 0
		run(d, time, { rim, fill }, function(a)
			widen(fill, 1 + (r - 1) * a)
			-- the wick spits, harder and harder
			if a >= beat then
				kit.burst(top, 1, { Texture = FxKit.Tex.glow, Color = ColorSequence.new(AMBER), LightEmission = 1, Brightness = 2,
					Size = NumberSequence.new(1.6 + a * 2.4, 0.4), Lifetime = NumberRange.new(0.14), Speed = NumberRange.new(0) })
				kit.burst(top, 2, { Texture = FxKit.Tex.flame, LightEmission = 0.6, Size = NumberSequence.new(1 + a * 1.4, 0.3),
					Lifetime = NumberRange.new(0.2, 0.32), Speed = NumberRange.new(1, 3) })
				beat += Perf.low() and 0.2 or 0.09
				sparks(top, 5, AMBER, 10)
			end
		end)
	end
	function FX.KegBlast(d)
		local at, r = d.cframe.Position, d.radius or 9
		kit.boom(at + Vector3.new(0, 2, 0), r, HOT, true)
		kit.mark("scorch", at, r * 1.8, 1.6, 1.4, nil, 0.15)
		kit.embers(at + Vector3.new(0, 1, 0), 16, r * 3.4)
		kit.chunks(at, 6, 30, 0.9, { Color = Color3.fromRGB(96, 62, 38), Material = Enum.Material.Wood, MaterialVariant = "" })
		ring(at, 2, r, WARN, 0.4)
		task.delay(0.25, smokePuff, at + Vector3.new(0, 2, 0), 14, SMOKE, 2.6) -- (after the fire, not over it)
		sparks(at + Vector3.new(0, 2, 0), 18, AMBER, 34)
		flash(at + Vector3.new(0, 4, 0), HOT, 30, 0.4)
		shake(at, 1, r)
		sound("Slam", at, 1.1, 0.9)
	end
	-- kegs and crystals left over when the fight is won fall apart
	function FX.HazardGone(d)
		for _, at in d.spots or {} do smokePuff(at + Vector3.new(0, 2, 0), 5, SMOKE, 1.4) end
	end

	-- ===== runaway cart: the lane lights up from the end it comes from =====
	function FX.CartBell(d)
		local lane, len, wide, time = d.cframe, d.length or 60, d.width or 6.8, d.time or 1.5
		local s = lane:PointToObjectSpace(d.from).Z > 0 and 1 or -1
		local edge = FxKit.lane(lane * CFrame.new(0, 0.44, 0), wide, len, WARN, 0.3)
		local fill = FxKit.lane(lane, wide * 0.9, 0.2, HOT, 0.35)
		local rails = {}
		for i, x in { -1.7, 1.7 } do
			rails[i] = quickPart({ Size = Vector3.new(0.4, 0.12, len), CFrame = lane * CFrame.new(x, 0.74, 0), Color = AMBER, CastShadow = false })
		end
		local rung = 0
		run(d, time, { edge, fill, rails[1], rails[2] }, function(a)
			local l = math.max(0.2, len * a)
			fill.Size = Vector3.new(0.05, l, wide * 0.9)
			fill.CFrame = lane * CFrame.new(0, 0.5, s * (len - l) / 2) * FxKit.ALONG
			for i, x in { -1.7, 1.7 } do
				rails[i].CFrame = lane * CFrame.new(x + (math.random() - 0.5) * 0.25, 0.74 + math.random() * 0.2 * a, 0)
			end
			if a >= rung then
				rung += 0.25
				sound("Chime", d.from, 1.2, 1.35)
				sparks(d.from + Vector3.new(0, 1, 0), 4, AMBER, 12)
			end
		end)
	end
	function FX.CartRun(d)
		local cart, from, to, time = d.cart, d.from, d.to, d.time or 1.5
		if not cart or not cart.Parent or not from or not to then return end
		sound("Roar", from.Position, 0.5, 1.6)
		-- (its hid is left out: a cart on its way rolls to the end, whatever happens)
		local t0, spit = os.clock(), 0
		onFrame(function(): any
			if not cart.Parent then return false end
			local a = math.min(1, (os.clock() - t0) / time)
			local at = from:Lerp(to, a)
			cart:PivotTo(at * CFrame.new(0, math.random() * 0.12, 0) * CFrame.Angles(0, 0, (math.random() - 0.5) * 0.05))
			if a >= spit then
				spit += Perf.low() and 0.25 or 0.1
				sparks(at.Position, 5, AMBER, 16)
			end
			if a < 1 then return nil end
			cart:PivotTo(to)
			shake(to.Position, 0.5, 12)
			smokePuff(to.Position, 6, SMOKE, 1.6)
			sound("Block", to.Position, 1.2, 0.7)
			return false
		end)
	end

	-- ===== singing crystals: a ring, with safe ground in the middle =====
	function FX.CrystalHum(d)
		local at, inner, outer, time = d.cframe.Position, d.inner or 5, d.outer or 13, d.time or 1.1
		local rim, fill = disc(at, outer, 0.1, SONG, 0.7), disc(at, inner, 0.18, SONG, 0.5)
		local safe = disc(at, inner, 0.28, SAFE, 0, "rune")
		local halo = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.one * 2, CFrame = CFrame.new(at + Vector3.new(0, 3, 0)),
			Color = SONG, Transparency = 0.5, CastShadow = false })
		local note = 0
		run(d, time, { rim, fill, safe, halo }, function(a)
			widen(fill, inner + (outer - inner) * a)
			halo.Size = Vector3.one * (3 + math.sin(a * 40) * 0.6 + a * 2)
			if a >= note then
				note += 0.3
				sound("Chime", at, 1, 0.9 + a) -- it climbs
			end
		end)
	end
	function FX.CrystalBurst(d)
		local at, inner, outer = d.cframe.Position, d.inner or 5, d.outer or 13
		ring(at, inner, outer, SONG, 0.35)
		-- shards fly out from the edge of the safe ground
		local n = Perf.low() and 6 or 12
		for i = 1, n do
			local a = i / n * math.pi * 2
			local out = Vector3.new(math.cos(a), 0, math.sin(a))
			local p = FxKit.shape("Spike", Vector3.new(0.8, 2.4, 0.8), { Color = SONG, Material = Enum.Material.Neon, MaterialVariant = "" })
				or quickPart({ Size = Vector3.new(0.5, 2, 0.5), CastShadow = false, Color = SONG })
			local t0 = os.clock()
			onFrame(function(): any
				local k = (os.clock() - t0) / 0.3
				if k >= 1 then recycle(p, 0) return false end
				local pos = at + out * (inner + (outer - inner) * k) + Vector3.new(0, 1.6 + math.sin(k * math.pi) * 1.5, 0)
				p.CFrame = CFrame.lookAt(pos, pos + out) * CFrame.Angles(math.rad(-90), 0, 0)
				p.Transparency = k * 0.7
				return nil
			end)
		end
		flash(at + Vector3.new(0, 4, 0), SONG, 26, 0.35)
		shake(at, 0.5, outer)
		sound("Magic", at, 1.1, 1.3)
	end

	-- ===== thin ice (its cracks are parts of the server's) =====
	function FX.IceCrack(d)
		local at = d.cframe.Position
		local late = (d.stage or 1) >= 2
		sound("Block", at, late and 1.2 or 0.8, late and 2 or 1.6)
		sparks(at + Vector3.new(0, 0.4, 0), late and 8 or 4, late and WARN or ICE, 8)
		if late then ring(at, 2, d.radius or 5.5, WARN, 0.35) end
	end
	function FX.IceBreak(d)
		local at, r = d.cframe.Position, d.radius or 5.5
		ring(at, r * 0.5, r * 1.15, ICE, 0.35)
		local n = Perf.low() and 5 or 9
		for i = 1, n do
			local a = i / n * math.pi * 2
			local out = Vector3.new(math.cos(a), 0, math.sin(a)) * r * 0.7
			local p = rockOf(Vector3.new(1.9, 0.6, 2.3), ICE:Lerp(Color3.fromRGB(90, 160, 225), 0.6), Enum.Material.Ice, 0)
			local t0 = os.clock()
			onFrame(function(): any
				local k = (os.clock() - t0) / 0.55
				if k >= 1 then recycle(p, 0) return false end
				p.CFrame = CFrame.new(at + out * (0.6 + k * 0.6) + Vector3.new(0, 0.3 + math.sin(k * math.pi) * 3, 0)) * CFrame.Angles(k * 5, a, k * 3)
				p.Transparency = k * k
				return nil
			end)
		end
		sparks(at + Vector3.new(0, 1, 0), 12, ICE, 18)
		shake(at, 0.5, r)
		sound("Crit", at, 1, 0.7)
	end

	-- ===== lava vents: one event for a whole group =====
	function FX.Vents(d)
		local r, glow, jet = d.radius or 4.5, d.glow or 1, d.jet or 1
		local rims, fills, all = {}, {}, {}
		for i, at in d.spots or {} do
			rims[i], fills[i] = disc(at, r, 0.16, WARN, 0.25), disc(at, 1, 0.24, nil, 0, "magma")
			table.insert(all, rims[i])
			table.insert(all, fills[i])
		end
		if #all == 0 then return end
		local here = d.cframe.Position
		sound("Magic", here, 0.6, 0.6)
		local columns: { BasePart } = {}
		for i in fills do
			-- a jet of fire out of the ground, as wide as its ring
			local mouth = quickPart({ Size = Vector3.new(r * 1.1, 0.2, r * 1.1), CFrame = CFrame.new(d.spots[i] + Vector3.new(0, 0.3, 0)), Transparency = 1, CastShadow = false })
			for k = 1, 2 do
				local pe = Instance.new("ParticleEmitter")
				pe.Texture = k == 1 and FxKit.Tex.flame or FxKit.Tex.ember
				pe.LightInfluence, pe.LightEmission, pe.Brightness = 0, k == 1 and 0.6 or 1, k == 1 and 1.5 or 3
				pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, k == 1 and r * 0.9 or 0.9), NumberSequenceKeypoint.new(1, k == 1 and r * 0.4 or 0.1) })
				pe.Lifetime, pe.Speed = NumberRange.new(0.4, 0.6), NumberRange.new(16, k == 1 and 26 or 38)
				pe.EmissionDirection, pe.SpreadAngle = Enum.NormalId.Top, Vector2.new(k * 5, k * 5)
				if k == 2 then pe.Orientation = Enum.ParticleOrientation.VelocityParallel; pe.Acceleration = Vector3.new(0, -40, 0) end
				pe.Rate, pe.Enabled = (k == 1 and 34 or 22) * (Perf.low() and 0.45 or 1), false
				FxKit.dress(pe)
				pe.Parent = mouth
			end
			columns[i] = mouth
			table.insert(all, columns[i])
		end
		local up, spit = false, 0
		run(d, glow + jet, all, function(a)
			local t = a * (glow + jet)
			if t < glow then
				for _, f in fills do widen(f, 1 + (r - 1) * t / glow) end
				return
			end
			if not up then
				up = true
				sound("Roar", here, 0.6, 1.5)
				for _, c in columns do for _, pe in c:GetChildren() do (pe :: ParticleEmitter).Enabled = true end end
			end
			-- up at once; the last of it falls back as the time runs out
			local k = (t - glow) / jet
			if k > 0.75 and up then
				for _, c in columns do for _, pe in c:GetChildren() do (pe :: ParticleEmitter).Enabled = false end end
			end
			if k >= spit then
				spit += Perf.low() and 0.5 or 0.25
				for _, at in d.spots do sparks(at + Vector3.new(0, 2, 0), 6, AMBER, 26) end
			end
		end)
	end

	-- ===== the flood: a bell, and a ring of light on every raft =====
	function FX.FloodBell(d)
		local r, time, here = d.radius or 4.6, d.time or 2.6, d.cframe.Position
		local rings = {}
		for i, at in d.spots or {} do rings[i] = disc(at, r * 1.45, 0.7, SAFE, 0.1, "rune") end
		for i = 0, 2 do task.delay(i * 0.55, function() sound("Chime", here, 1, 0.55) end) end
		sound("Whoosh", here, 0.8, 0.5)
		run(d, time, rings, function(a)
			for i, p in rings do
				p.Transparency = 0.35 - 0.3 * math.sin(a * time * 9)
				-- (they rise with the raft)
				p.CFrame = p.CFrame.Rotation + d.spots[i] + Vector3.new(0, 0.7 + a * 1.9, 0)
			end
		end)
	end

	return FX
end
