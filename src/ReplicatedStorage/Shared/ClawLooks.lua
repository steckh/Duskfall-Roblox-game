--!strict
-- ClawLooks
-- What the Hollow's claws look like (Shared/Claws), for Shared/WeaponModels,
-- which calls this with its kit. Positions and sizes are fractions of the
-- weapon's length, as everywhere there.
--
-- Like a gun a claw points along -Z: the fist is round the bar "Grip", the
-- forearm runs back along +Z and the blades stand out past the knuckles, one
-- above the other along Y (the thumb is up). The back of the hand is +X and the
-- blades bend toward the palm, -X. The left hand's is turned half over
-- (EquipmentController), which mirrors it.

return function(kit: any): any
	local add, rod, seg, ball = kit.add, kit.rod, kit.seg, kit.ball

	local rgb = Color3.fromRGB
	local v3 = Vector3.new
	local MAT = Enum.Material
	local NEON, METAL, SMOOTH = MAT.Neon, MAT.Metal, MAT.SmoothPlastic
	local IRON, STEEL, LEATHER = rgb(72, 74, 84), rgb(150, 156, 170), rgb(62, 42, 34)

	local GRIP = 0.27 -- the fist's middle
	local KNUCKLE = 0.165

	-- the line a blade follows: `reach` long, standing off by `bow` in the middle
	-- and hooked over by `hook` at the end
	local function line(k: any, y: number, reach: number): { Vector3 }
		local out = {}
		local n = k.steps or 3
		for i = 0, n do
			local s = i / n
			table.insert(out, v3(0.075 + (k.bow or 0.05) * math.sin(math.pi * s) - (k.hook or 0.1) * s * s,
				y * (1 + (k.splay or 0.25) * s), KNUCKLE - reach * s))
		end
		return out
	end

	-- half a point, sloping toward the palm (each hand carries one of these and
	-- everyone near draws it, so a pair is kept to three dozen parts a hand at most)
	local function point(b: any, cf: CFrame, w: number, len: number, t: number, color: Color3, mat: Enum.Material?)
		add(b, "Tip", v3(t, len, w), color, mat, cf * CFrame.new(0, len / 2, 0) * CFrame.Angles(0, math.rad(-90), 0), Enum.PartType.Wedge)
	end

	local function blade(b: any, k: any, y: number, reach: number)
		local pts = line(k, y, reach)
		local n = #pts - 1
		local w0, w1 = k.w or 0.075, k.w1 or 0.04
		for i = 1, n do
			local w = w0 + (w1 - w0) * (i - 0.5) / n
			local color = k.edge and k.steel:Lerp(k.edge, (i - 1) / n * 0.6) or k.steel
			if k.round then
				rod(b, "Blade", pts[i], pts[i + 1], w, color, k.mat or METAL)
			else
				seg(b, "Blade", pts[i], pts[i + 1], w, k.t or 0.022, Vector3.yAxis, color, k.mat or METAL)
			end
		end
		if k.tip == 0 then return end
		local last, before = pts[n + 1], pts[n]
		local up = (last - before).Unit
		local right = Vector3.yAxis:Cross(up).Unit
		point(b, CFrame.fromMatrix(last, right, up, right:Cross(up)), w1, k.tip or 0.09, k.round and w1 * 0.8 or (k.t or 0.022),
			k.tipColor or k.glow or k.edge or k.steel, k.glow and NEON or k.mat or METAL)
	end

	-- what holds it to the hand
	local ON: { [string]: (any, any) -> () } = {}
	-- a round band about the wrist, `at` along the arm
	local function band(b: any, at: number, wide: number, d: number, color: Color3, mat: Enum.Material?, tip: number?)
		local lean = tip or 0
		rod(b, "Strap", v3(0, -lean, at - wide / 2), v3(0, lean, at + wide / 2), d, color, mat or MAT.Leather)
	end
	-- a strap from the cuff over the back of the hand to the bridge
	local function over(b: any, color: Color3, mat: Enum.Material)
		seg(b, "Strap", v3(0.115, 0, 0.44), v3(0.135, 0, 0.27), 0.1, 0.018, Vector3.xAxis, color, mat)
		seg(b, "Strap", v3(0.135, 0, 0.275), v3(0.082, 0, KNUCKLE), 0.1, 0.018, Vector3.xAxis, color, mat)
	end
	-- a buckled leather cuff, and a strap from it over the back of the hand
	function ON.strap(b, k)
		band(b, 0.47, 0.13, 0.225, k.cloth)
		local dark = k.cloth:Lerp(Color3.new(), 0.35)
		band(b, 0.52, 0.028, 0.24, dark)
		over(b, k.cloth, MAT.Leather)
		add(b, "Buckle", v3(0.02, 0.07, 0.045), k.trim, METAL, CFrame.new(0.12, 0, 0.425))
	end
	-- lapped plates up the back of the hand and the forearm
	function ON.plate(b, k)
		for i = 0, 1 do
			-- each lap is a roof of three over the back of the hand
			local at = CFrame.new(0, 0, 0.265 + i * 0.19) * CFrame.Angles(0, math.rad(-5), 0)
			for s = -1, 1 do
				add(b, "Plate", v3(0.022, 0.086 + i * 0.006, 0.215), k.metal, METAL, at * CFrame.Angles(0, 0, math.rad(s * 40)) * CFrame.new(0.116 + i * 0.008, 0, 0))
			end
			add(b, "Rim", v3(0.03, 0.088, 0.018), k.trim, METAL, at * CFrame.new(0.118 + i * 0.008, 0, -0.1))
		end
		band(b, 0.6, 0.035, 0.25, k.trim, METAL)
	end
	-- wrapped in cloth or bark, with a ridge of knots
	function ON.wrap(b, k)
		over(b, k.cloth:Lerp(Color3.new(), 0.25), k.wrapMat or MAT.Fabric)
		for i = 0, 3 do
			band(b, 0.41 + i * 0.058, 0.066, 0.225 + (i % 2) * 0.016, i % 2 == 0 and k.cloth or k.cloth:Lerp(Color3.new(), 0.25), k.wrapMat, (i % 3 - 1) * 0.007)
		end
		ball(b, "Knot", v3(0.13, 0, 0.4), 0.07, k.trim, SMOOTH)
	end
	-- bones laid over the back of the hand
	function ON.bone(b, k)
		for s = -1, 1 do
			rod(b, "Bone", v3(0.13, s * 0.08, 0.16), v3(0.12, s * 0.055, 0.6), 0.055, k.metal, SMOOTH)
			ball(b, "Joint", v3(0.13, s * 0.08, 0.17), 0.085, k.metal, SMOOTH)
		end
		for i = 0, 1 do band(b, 0.43 + i * 0.12, 0.04, 0.235, k.cloth) end
	end

	-- one thing more, for the better pairs
	local EXTRA: { [string]: (any, any) -> () } = {}
	function EXTRA.feathers(b, k)
		for i = -1, 1 do
			seg(b, "Feather", v3(0.13, i * 0.06, 0.42), v3(0.2 - math.abs(i) * 0.02, i * 0.13, 0.7 - math.abs(i) * 0.03), 0.065, 0.012, Vector3.xAxis,
				i % 2 == 0 and k.feather or k.feather:Lerp(Color3.new(1, 1, 1), 0.35), MAT.Fabric)
		end
	end
	function EXTRA.thorns(b, k)
		for i = 0, 2 do
			local side = i % 2 == 0 and 1 or -1
			point(b, CFrame.new(0.09, side * 0.09, 0.42 + i * 0.07) * CFrame.Angles(0, 0, math.rad(side > 0 and -48 or -132)), 0.04, 0.09, 0.02, k.trim, SMOOTH)
		end
	end
	-- a second set of blades, thinner, seen through the first
	function EXTRA.shadow(b, k)
		local g = table.clone(k)
		g.w, g.w1, g.t, g.bow, g.round, g.steel, g.mat, g.steps, g.tip, g.edge = (k.w or 0.075) * 0.6, 0.02, 0.014, (k.bow or 0.05) + 0.1, false, k.glow, NEON, 2, 0, nil
		for i = 1, 3 do blade(b, g, (i - 2) * 0.11, (k.reach or 0.5) * 0.86) end
		for _, p in b.model:GetChildren() do
			if p:IsA("BasePart") and p.Material == NEON and p.Name == "Blade" then p.Transparency = 0.45 end
		end
	end
	-- tails, knotted together behind the wrist
	function EXTRA.tails(b, k)
		local knot = v3(0.17, 0, 0.57)
		for i = -1, 1 do
			rod(b, "Tail", knot, v3(0.15, i * 0.12, 0.72), 0.03, k.tail, SMOOTH)
			rod(b, "Tail", v3(0.13, i * 0.055, 0.36), knot, 0.034, k.tail, SMOOTH)
		end
		ball(b, "Knot", knot, 0.075, k.tail, SMOOTH)
	end
	-- a wolf's brow: two ears and two eyes over the knuckles
	function EXTRA.wolf(b, k)
		add(b, "Muzzle", v3(0.07, 0.15, 0.17), k.metal, METAL, CFrame.new(0.16, 0, 0.2) * CFrame.Angles(0, math.rad(-14), 0))
		for s = -1, 1, 2 do
			point(b, CFrame.new(0.17, s * 0.085, 0.32) * CFrame.Angles(math.rad(s * 18), 0, math.rad(-72)), 0.075, 0.15, 0.04, k.metal, METAL)
			add(b, "Eye", v3(0.02, 0.035, 0.05), k.glow, NEON, CFrame.new(0.2, s * 0.042, 0.23) * CFrame.Angles(0, math.rad(-14), 0))
		end
	end

	local function build(b: any, look: any)
		local k = table.clone(look)
		k.steel = k.steel or STEEL
		k.metal, k.trim, k.cloth = k.metal or IRON, k.trim or IRON, k.cloth or LEATHER
		local n, gap = k.n or 3, k.gap or 0.09
		-- the bar in the fist, and the bridge over the knuckles
		rod(b, "Bar", v3(0, -0.15, GRIP), v3(0, 0.15, GRIP), 0.055, k.cloth, MAT.Fabric)
		add(b, "Grip", v3(0.02, 0.02, 0.02), k.cloth, MAT.Fabric, CFrame.new(0, 0, GRIP)).Transparency = 1
		add(b, "Bridge", v3(0.06, math.max(0.24, n * gap), 0.05), k.trim, METAL, CFrame.new(0.075, 0, KNUCKLE))
		for i = 1, n do
			local mid = math.abs(i - (n + 1) / 2) / math.max(1, (n - 1) / 2)
			blade(b, k, (i - (n + 1) / 2) * gap, (k.reach or 0.5) * (1 - 0.14 * mid))
		end
		ON[k.on or "strap"](b, k)
		if k.extra then EXTRA[k.extra](b, k) end
	end

	local GOLD, BONE = rgb(232, 186, 84), rgb(226, 214, 186)
	local LOOKS = {
		CellarHooks = { shape = "claw", n = 2, steps = 4, gap = 0.13, round = true, w = 0.046, w1 = 0.036, reach = 0.4, bow = 0.09, hook = 0.22, steel = rgb(140, 134, 130), trim = rgb(104, 96, 92), on = "strap", cloth = rgb(92, 66, 46) },
		FarriersRakes = { shape = "claw", n = 4, gap = 0.072, w = 0.05, w1 = 0.03, t = 0.024, reach = 0.4, bow = 0.03, hook = 0.05, steel = rgb(108, 106, 116), edge = rgb(176, 178, 190), trim = rgb(128, 82, 58), on = "strap", cloth = rgb(70, 48, 36) },
		OwlFeet = { shape = "claw", n = 3, gap = 0.1, round = true, w = 0.062, w1 = 0.036, reach = 0.44, bow = 0.12, hook = 0.24, splay = 0.6, steel = rgb(66, 58, 52), mat = SMOOTH, trim = rgb(196, 160, 96), on = "wrap", cloth = rgb(196, 168, 126), extra = "feathers", feather = rgb(168, 134, 92), len = 1.02 },
		BriarGloves = { shape = "claw", n = 3, gap = 0.095, round = true, w = 0.05, w1 = 0.03, reach = 0.46, bow = 0.07, hook = 0.12, splay = 0.8, steel = rgb(88, 70, 52), tipColor = rgb(206, 88, 116), mat = MAT.Wood, trim = rgb(156, 60, 88), on = "wrap", wrapMat = MAT.Grass, cloth = rgb(78, 108, 62), extra = "thorns" },
		SeamRipper = { shape = "claw", n = 3, gap = 0.095, w = 0.06, w1 = 0.028, t = 0.016, reach = 0.6, steps = 1, bow = 0, hook = 0.02, splay = 0.1, tip = 0.14, steel = rgb(160, 166, 182), edge = rgb(222, 226, 236), trim = rgb(196, 62, 78), metal = rgb(150, 156, 176), on = "plate", cloth = rgb(120, 36, 50), len = 1.06 },
		MagpieHands = { shape = "claw", n = 4, gap = 0.075, w = 0.062, w1 = 0.034, t = 0.02, reach = 0.46, bow = 0.07, hook = 0.13, splay = 0.35, steel = rgb(40, 50, 76), edge = rgb(150, 200, 240), trim = rgb(222, 226, 236), metal = rgb(34, 40, 60), on = "wrap", cloth = rgb(36, 40, 56), extra = "feathers", feather = rgb(52, 92, 142), len = 1.04 },
		Gravediggers = { shape = "claw", n = 4, gap = 0.08, w = 0.085, w1 = 0.06, t = 0.034, reach = 0.44, bow = 0.08, hook = 0.12, tip = 0.07, steel = rgb(212, 200, 170), edge = rgb(120, 146, 84), mat = SMOOTH, trim = rgb(86, 78, 68), metal = BONE, on = "bone", cloth = rgb(58, 50, 44), len = 1.1 },
		FourMarks = { shape = "claw", n = 4, gap = 0.08, w = 0.06, w1 = 0.026, t = 0.02, reach = 0.52, bow = 0.05, hook = 0.1, steel = rgb(54, 46, 80), glow = rgb(166, 120, 255), trim = rgb(104, 88, 150), metal = rgb(44, 38, 62), on = "plate", cloth = rgb(40, 34, 58), extra = "shadow", len = 1.08 },
		KingOfRats = { shape = "claw", n = 4, gap = 0.08, w = 0.058, w1 = 0.028, t = 0.022, reach = 0.48, bow = 0.08, hook = 0.16, splay = 0.5, steel = rgb(236, 224, 190), edge = GOLD, mat = SMOOTH, trim = GOLD, metal = rgb(92, 70, 58), on = "plate", cloth = rgb(70, 48, 44), extra = "tails", tail = rgb(206, 150, 140), len = 1.12 },
		FirstWolf = { shape = "claw", n = 4, gap = 0.086, w = 0.082, w1 = 0.04, t = 0.026, reach = 0.56, bow = 0.08, hook = 0.17, splay = 0.35, tip = 0.12, steel = rgb(146, 160, 188), glow = rgb(150, 192, 255), trim = rgb(132, 142, 168), metal = rgb(74, 84, 110), on = "plate", cloth = rgb(54, 60, 84), extra = "wolf", len = 1.16 },
	}

	return { build = build, LOOKS = LOOKS }
end
