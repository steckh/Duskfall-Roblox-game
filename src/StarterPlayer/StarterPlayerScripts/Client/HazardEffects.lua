--!strict
-- HazardEffects (client)
-- Draws the hazards of fight rooms (server: Hazards). What stands in the room is
-- built by the server; here are the warnings and the blows. Every warning marks
-- the exact ground it will hit and fills up as the time runs out, brightly
-- enough to read where there is no light, and has a sound of its own.
--
-- Effects.lua hands in its toolkit; it also skips anything too far to see.

local Perf = require(script.Parent.PerfController)

local WARN = Color3.fromRGB(255, 80, 50)
local HOT = Color3.fromRGB(255, 130, 70)
local SHADE = Color3.fromRGB(16, 12, 14)
local ROCK = Color3.fromRGB(96, 86, 80)
local SMOKE = Color3.fromRGB(70, 62, 60)
local SONG = Color3.fromRGB(255, 130, 210)
local SAFE = Color3.fromRGB(110, 255, 190)
local ICE = Color3.fromRGB(190, 232, 255)
local AMBER = Color3.fromRGB(255, 170, 60)
local LAVA = Color3.fromRGB(255, 110, 40)
local LAY = CFrame.Angles(0, 0, math.rad(90)) -- a cylinder's axis is its X: this lays it flat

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

	local function disc(at: Vector3, radius: number, lift: number, color: Color3, t: number): BasePart
		return quickPart({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.12, radius * 2, radius * 2),
			CFrame = CFrame.new(at + Vector3.new(0, lift, 0)) * LAY, Color = color, Transparency = t, CastShadow = false })
	end
	local function widen(p: BasePart, radius: number)
		p.Size = Vector3.new(0.12, radius * 2, radius * 2)
	end
	local function ring(at: Vector3, from: number, to: number, color: Color3, time: number)
		expandFade(disc(at, from, 0.4, color, 0.2), Vector3.new(0.12, to * 2, to * 2), time)
	end

	-- ===== loose ceiling: a shadow in a glowing rim, then the rock =====
	function FX.CeilingWarn(d)
		local at, r, time = d.cframe.Position, d.radius or 6, d.time or 1.2
		local rim = disc(at, r, 0.1, WARN, 0.35)
		local shade = disc(at, 1, 0.18, SHADE, 0.1)
		shade.Material = Enum.Material.SmoothPlastic
		local rock = quickPart({ Size = Vector3.new(r * 0.9, r * 0.7, r * 0.8), CFrame = CFrame.new(at + Vector3.new(0, 34, 0)),
			Color = ROCK, Material = Enum.Material.Slate, Transparency = 1, CastShadow = false })
		sound("Block", at, 0.7, 0.6)
		local shed = 0
		run(d, time, { rim, shade, rock }, function(a)
			-- the rim that is left gets thinner until the shadow fills it
			widen(shade, 1 + (r - 1.4) * a)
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
			shake(at, 0.7, r)
			sound("Slam", at, 0.8, 1.1)
		end)
	end

	-- ===== powder kegs =====
	function FX.KegFuse(d)
		local at, r, time = d.cframe.Position, d.radius or 9, d.time or 0.9
		local rim, fill = disc(at, r, 0.1, WARN, 0.6), disc(at, 1, 0.18, HOT, 0.45)
		local top = at + Vector3.new(0, (d.tall or 3.8) + 0.6, 0)
		local wick = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.one, CFrame = CFrame.new(top), Color = AMBER, CastShadow = false })
		sound("Whoosh", at, 1, 1.7)
		local beat = 0
		run(d, time, { rim, fill, wick }, function(a)
			widen(fill, 1 + (r - 1) * a)
			-- it blinks, faster and faster
			local on = math.floor(a * a * 14) % 2 == 0
			wick.Size = Vector3.one * (on and 1.7 or 0.9)
			wick.Color = on and Color3.new(1, 1, 0.8) or WARN
			if a >= beat then
				beat += Perf.low() and 0.34 or 0.17
				sparks(top, 5, AMBER, 10)
			end
		end)
	end
	function FX.KegBlast(d)
		local at, r = d.cframe.Position, d.radius or 9
		local ball = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.one * 3, CFrame = CFrame.new(at + Vector3.new(0, 2, 0)),
			Color = HOT, Transparency = 0.15, CastShadow = false })
		expandFade(ball, Vector3.one * r * 1.7, 0.35)
		ring(at, 2, r, WARN, 0.4)
		smokePuff(at + Vector3.new(0, 2, 0), 14, SMOKE, 2.6)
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
		local edge = quickPart({ Size = Vector3.new(wide, 0.08, len), CFrame = lane * CFrame.new(0, 0.4, 0),
			Color = WARN, Transparency = 0.7, CastShadow = false })
		local fill = quickPart({ Size = Vector3.new(wide * 0.9, 0.1, 0.2), CFrame = lane, Color = HOT, Transparency = 0.5, CastShadow = false })
		local rails = {}
		for i, x in { -1.7, 1.7 } do
			rails[i] = quickPart({ Size = Vector3.new(0.4, 0.12, len), CFrame = lane * CFrame.new(x, 0.74, 0), Color = AMBER, CastShadow = false })
		end
		local rung = 0
		run(d, time, { edge, fill, rails[1], rails[2] }, function(a)
			local l = math.max(0.2, len * a)
			fill.Size = Vector3.new(wide * 0.9, 0.1, l)
			fill.CFrame = lane * CFrame.new(0, 0.44, s * (len - l) / 2)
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
		local safe = disc(at, inner, 0.28, SAFE, 0.25)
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
			local p = quickPart({ Size = Vector3.new(0.5, 0.5, 2), CastShadow = false, Color = SONG })
			local t0 = os.clock()
			onFrame(function(): any
				local k = (os.clock() - t0) / 0.3
				if k >= 1 then recycle(p, 0) return false end
				local pos = at + out * (inner + (outer - inner) * k) + Vector3.new(0, 1.6 + math.sin(k * math.pi) * 1.5, 0)
				p.CFrame = CFrame.lookAt(pos, pos + out)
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
			local p = quickPart({ Size = Vector3.new(1.4, 0.3, 1.8), Color = ICE, Material = Enum.Material.Ice, CastShadow = false })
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
			rims[i], fills[i] = disc(at, r, 0.16, WARN, 0.6), disc(at, 1, 0.24, LAVA, 0.3)
			table.insert(all, rims[i])
			table.insert(all, fills[i])
		end
		if #all == 0 then return end
		local here = d.cframe.Position
		sound("Magic", here, 0.6, 0.6)
		local columns: { BasePart } = {}
		for i in fills do
			columns[i] = quickPart({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.2, r, r), Color = LAVA, Transparency = 1, CastShadow = false })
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
			end
			-- up at once, down again in the last quarter
			local k = (t - glow) / jet
			local tall = 15 * math.min(1, k * 8) * math.min(1, (1 - k) * 4)
			for i, c in columns do
				c.Transparency = 0.25
				c.Size = Vector3.new(math.max(0.2, tall), r * 1.5, r * 1.5)
				c.CFrame = CFrame.new(d.spots[i] + Vector3.new(0, tall / 2, 0)) * LAY
			end
			if k >= spit then
				spit += Perf.low() and 0.5 or 0.25
				for _, at in d.spots do sparks(at + Vector3.new(0, 2, 0), 6, AMBER, 26) end
			end
		end)
	end

	return FX
end
