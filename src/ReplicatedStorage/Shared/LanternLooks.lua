--!strict
-- LanternLooks
-- What the Lamplighter's lanterns look like (Shared/Lanterns), for Shared/
-- WeaponModels, which calls this with its kit. Positions and sizes are fractions
-- of the weapon's length, as everywhere there.
--
-- The handle stands along Y with the grip at the bottom, like any weapon. From
-- its tip hangs everything else: an invisible part "Hang" is welded there, and
-- the chain and the lantern are welded to that. Turning the one weld swings
-- the lantern (Client/LanternSwing). As built it is thrown a little to one side,
-- the way it lies on the ground or shows in the bag.
--
-- A lantern is drawn from its top, y = 0, down to its foot: +Y is away from the
-- handle. Each has a neon part "Flame", which the small light sits in.

return function(kit: any): any
	local add, rod, ball, diamond, spike, rz = kit.add, kit.rod, kit.ball, kit.diamond, kit.spike, kit.rz

	local rgb = Color3.fromRGB
	local v3 = Vector3.new
	local at = CFrame.new
	local MAT = Enum.Material
	local NEON, METAL, GLASS, SMOOTH, WOODEN = MAT.Neon, MAT.Metal, MAT.Glass, MAT.SmoothPlastic, MAT.Wood
	local IRON, BRASS, LEATHER = rgb(72, 74, 84), rgb(178, 134, 70), rgb(62, 42, 34)

	local TIP = -0.1 -- where the chain hangs from; the grip is below it

	-- a round slab across the lantern, from y0 to y1
	local function drum(b: any, name: string, y0: number, y1: number, d: number, color: Color3, mat: any)
		rod(b, name, v3(0, y0, 0), v3(0, y1, 0), d, color, mat)
	end
	-- `n` upright bars on a circle
	local function bars(b: any, n: number, r: number, y0: number, y1: number, d: number, color: Color3)
		for i = 1, n do
			local a = math.rad(i / n * 360 + 45)
			local x, z = math.cos(a) * r, math.sin(a) * r
			rod(b, "Bar", v3(x, y0, z), v3(x, y1, z), d, color, METAL)
		end
	end
	-- glass one can see the flame through
	local function pane(b: any, name: string, size: Vector3, color: Color3, cf: CFrame, shape: any)
		add(b, name, size, color, GLASS, cf, shape).Transparency = 0.45
	end

	local L: { [string]: (any, any, any) -> () } = {}

	-- square, four posts, a stepped roof
	function L.box(b, k, y)
		add(b, "Cap", v3(0.08, 0.035, 0.08), k.metal, METAL, at(0, y + 0.018, 0))
		add(b, "Roof", v3(0.17, 0.03, 0.17), k.metal, METAL, at(0, y + 0.05, 0))
		pane(b, "Pane", v3(0.125, 0.15, 0.125), k.glass, at(0, y + 0.14, 0), nil)
		add(b, "Flame", v3(0.05, 0.1, 0.05), k.glow, NEON, at(0, y + 0.15, 0))
		bars(b, 4, 0.095, y + 0.06, y + 0.22, 0.018, k.metal)
		add(b, "Foot", v3(0.16, 0.03, 0.16), k.metal, METAL, at(0, y + 0.23, 0))
	end

	-- a storm lantern: a fat chimney of glass between two guards
	function L.storm(b, k, y)
		drum(b, "Cap", y, y + 0.05, 0.09, k.metal, METAL)
		drum(b, "Roof", y + 0.05, y + 0.07, 0.15, k.metal, METAL)
		pane(b, "Chimney", v3(0.14, 0.15, 0.15), k.glass, at(0, y + 0.14, 0) * rz(90), Enum.PartType.Cylinder)
		drum(b, "Flame", y + 0.1, y + 0.2, 0.06, k.glow, NEON)
		for s = -1, 1, 2 do
			rod(b, "Guard", v3(0.05 * s, y + 0.03, 0), v3(0.11 * s, y + 0.12, 0), 0.016, k.trim, METAL)
			rod(b, "Guard", v3(0.11 * s, y + 0.12, 0), v3(0.08 * s, y + 0.23, 0), 0.016, k.trim, METAL)
		end
		drum(b, "Tank", y + 0.21, y + 0.28, 0.17, k.metal, METAL)
	end

	-- an orchard heater: a squat iron pot with a stack and glowing slots
	function L.pot(b, k, y)
		drum(b, "Stack", y, y + 0.12, 0.065, k.metal, METAL)
		drum(b, "Collar", y + 0.1, y + 0.125, 0.11, k.trim, METAL)
		drum(b, "Pot", y + 0.12, y + 0.29, 0.21, k.metal, MAT.CorrodedMetal)
		for i = 0, 3 do
			local a = math.rad(i * 90)
			add(b, i == 0 and "Flame" or "Slot", v3(0.03, 0.09, 0.06), k.glow, NEON, at(math.cos(a) * 0.098, y + 0.2, math.sin(a) * 0.098) * CFrame.Angles(0, -a, 0))
		end
		drum(b, "Foot", y + 0.29, y + 0.31, 0.15, k.trim, METAL)
	end

	-- a straw hive, lit from inside between its coils
	function L.hive(b, k, y)
		local wide = { 0.09, 0.15, 0.19, 0.2 }
		for i, d in wide do
			local y0 = y + 0.02 + (i - 1) * 0.062
			drum(b, "Coil", y0, y0 + 0.048, d, k.metal, MAT.Fabric)
		end
		drum(b, "Flame", y + 0.05, y + 0.25, 0.13, k.glow, NEON)
		drum(b, "Board", y + 0.265, y + 0.285, 0.23, k.trim, WOODEN)
		add(b, "Door", v3(0.05, 0.03, 0.02), rgb(40, 28, 20), SMOOTH, at(0, y + 0.23, 0.1))
		for i = 1, 3 do
			ball(b, "Bee", v3(math.cos(i * 2.1) * 0.13, y + 0.02 + i * 0.05, math.sin(i * 2.1) * 0.13), 0.022, rgb(250, 200, 60), SMOOTH)
		end
	end

	-- one round globe of hot glass on an iron collar
	function L.globe(b, k, y)
		drum(b, "Collar", y, y + 0.045, 0.1, k.metal, METAL)
		add(b, "Globe", v3(0.25, 0.25, 0.25), k.glass, GLASS, at(0, y + 0.15, 0), Enum.PartType.Ball).Transparency = 0.35
		ball(b, "Flame", v3(0, y + 0.16, 0), 0.13, k.glow, NEON)
		ball(b, "Drip", v3(0, y + 0.275, 0), 0.05, k.glass, NEON)
		drum(b, "Band", y + 0.04, y + 0.055, 0.14, k.trim, METAL)
	end

	-- a tall birdcage with the door open and moths about the light
	function L.cage(b, k, y)
		ball(b, "Knob", v3(0, y + 0.01, 0), 0.045, k.trim, METAL)
		drum(b, "Roof", y + 0.03, y + 0.05, 0.11, k.metal, METAL)
		bars(b, 6, 0.08, y + 0.04, y + 0.3, 0.012, k.metal)
		drum(b, "Hoop", y + 0.165, y + 0.18, 0.175, k.trim, METAL)
		ball(b, "Flame", v3(0, y + 0.17, 0), 0.085, k.glow, NEON)
		drum(b, "Foot", y + 0.3, y + 0.32, 0.19, k.metal, METAL)
		for i = 1, 2 do
			local c = at(i == 1 and 0.12 or -0.1, y + (i == 1 and 0.1 or 0.24), i == 1 and 0.05 or -0.07) * CFrame.Angles(0, i, math.rad(20))
			add(b, "Wing", v3(0.05, 0.035, 0.006), k.wing, SMOOTH, c * at(0.024, 0, 0) * CFrame.Angles(0, math.rad(35), 0))
			add(b, "Wing", v3(0.05, 0.035, 0.006), k.wing, SMOOTH, c * at(-0.024, 0, 0) * CFrame.Angles(0, math.rad(-35), 0))
		end
	end

	-- a ship's lamp: heavy, hooded, three bands of green glass
	function L.ship(b, k, y)
		drum(b, "Vent", y, y + 0.03, 0.08, k.trim, METAL)
		drum(b, "Hood", y + 0.03, y + 0.09, 0.21, k.metal, METAL)
		for i = 0, 2 do
			local y0 = y + 0.095 + i * 0.05
			drum(b, i == 1 and "Flame" or "Lens", y0, y0 + 0.04, i == 1 and 0.2 or 0.17, k.glow, NEON)
		end
		bars(b, 4, 0.105, y + 0.08, y + 0.25, 0.022, k.trim)
		drum(b, "Foot", y + 0.245, y + 0.29, 0.22, k.metal, METAL)
		-- the shutter it was signalled with
		add(b, "Shutter", v3(0.02, 0.15, 0.13), k.metal, METAL, at(0.12, y + 0.165, 0))
	end

	-- a grave lamp: a little stone chapel with a cross for a window
	function L.chapel(b, k, y)
		diamond(b, v3(0, y + 0.075, 0), 0.115, 0.15, k.stone, MAT.Slate)
		add(b, "Wall", v3(0.165, 0.18, 0.15), k.stone, MAT.Slate, at(0, y + 0.165, 0))
		for s = -1, 1, 2 do
			add(b, s == 1 and "Flame" or "Window", v3(0.028, 0.12, 0.01), k.glow, NEON, at(0, y + 0.165, 0.076 * s))
			add(b, "Window", v3(0.08, 0.026, 0.01), k.glow, NEON, at(0, y + 0.145, 0.076 * s))
			add(b, "Pillar", v3(0.03, 0.18, 0.17), k.metal, MAT.Slate, at(0.085 * s, y + 0.165, 0))
		end
		add(b, "Step", v3(0.22, 0.03, 0.2), k.metal, MAT.Slate, at(0, y + 0.27, 0))
	end

	-- a small sun in a brass ring
	function L.sun(b, k, y)
		ball(b, "Flame", v3(0, y + 0.18, 0), 0.19, k.glow, NEON)
		for i = 1, 8 do
			local a = i * 45
			local c = at(0, y + 0.18, 0) * rz(a)
			add(b, "Ring", v3(0.112, 0.026, 0.04), k.metal, METAL, c * at(0, 0.135, 0))
			if i == 2 or i == 6 then spike(b, c * at(0, 0.145, 0), 0.05, 0.065, 0.025, k.trim, NEON) end
		end
	end

	-- a house with every window lit
	function L.house(b, k, y)
		add(b, "Chimney", v3(0.04, 0.09, 0.04), k.metal, MAT.Brick, at(0.055, y + 0.05, 0.03))
		diamond(b, v3(0, y + 0.1, 0), 0.15, 0.19, k.roof, MAT.Slate)
		add(b, "Wall", v3(0.19, 0.15, 0.17), k.stone, MAT.WoodPlanks, at(0, y + 0.18, 0))
		add(b, "Flame", v3(0.12, 0.035, 0.178), k.glow, NEON, at(0, y + 0.15, 0))
		add(b, "Window", v3(0.198, 0.05, 0.05), k.glow, NEON, at(0, y + 0.17, 0))
		for s = -1, 1, 2 do add(b, "Window", v3(0.04, 0.045, 0.178), k.glow, NEON, at(0.055 * s, y + 0.215, 0)) end
		add(b, "Door", v3(0.04, 0.07, 0.01), k.roof, WOODEN, at(0, y + 0.22, 0.088))
		add(b, "Yard", v3(0.24, 0.022, 0.23), k.trim, MAT.Grass, at(0, y + 0.265, 0))
	end

	local function build(b: any, look: any)
		local k = table.clone(look)
		k.metal, k.trim = k.metal or IRON, k.trim or k.metal or BRASS
		k.glow = k.glow or rgb(255, 196, 104)
		k.glass = k.glass or k.glow
		-- the handle
		rod(b, "Grip", v3(0, -0.5, 0), v3(0, -0.24, 0), 0.052, k.grip or LEATHER, MAT.Fabric)
		rod(b, "Haft", v3(0, -0.25, 0), v3(0, TIP, 0), 0.036, k.wood or k.metal, k.wood and WOODEN or METAL)
		ball(b, "Pommel", v3(0, -0.5, 0), 0.066, k.trim, METAL)
		ball(b, "Eye", v3(0, TIP, 0), 0.056, k.trim, METAL)
		-- what hangs from it
		local hang = add(b, "Hang", v3(0.01, 0.01, 0.01), k.metal, METAL, at(0, TIP, 0) * rz(-35))
		hang.Transparency = 1
		local h = { model = b.model, root = hang, s = b.s }
		local links, len = k.links or 3, k.chain or 0.17
		for i = 1, links do
			local y = (i - 0.5) / links * len
			add(h, "Link", v3(0.03, len / links * 1.15, 0.011), k.link or k.metal, METAL, at(0, y, 0) * CFrame.Angles(0, math.rad(i % 2 * 90), 0))
		end
		L[k.lamp or "box"](h, k, len)
	end

	local GOLD = rgb(232, 186, 84)
	local LOOKS = {
		StableLantern = { shape = "lantern", lamp = "box", wood = rgb(116, 84, 54), metal = rgb(92, 84, 78), trim = rgb(120, 104, 84), glow = rgb(255, 190, 96) },
		FerryLamp = { shape = "lantern", lamp = "storm", wood = rgb(84, 92, 92), metal = rgb(70, 92, 98), trim = rgb(150, 160, 156), glow = rgb(255, 214, 140), glass = rgb(190, 226, 228), grip = rgb(60, 78, 84) },
		OrchardSmudge = { shape = "lantern", lamp = "pot", wood = rgb(124, 96, 66), metal = rgb(62, 56, 54), trim = rgb(128, 92, 70), glow = rgb(255, 130, 56), len = 1.02 },
		HiveLamp = { shape = "lantern", lamp = "hive", wood = rgb(150, 112, 66), metal = rgb(214, 172, 96), trim = rgb(120, 86, 52), link = BRASS, glow = rgb(255, 206, 90), grip = rgb(110, 78, 40), chain = 0.15, len = 1.02 },
		BlownGlobe = { shape = "lantern", lamp = "globe", metal = rgb(84, 80, 88), trim = rgb(196, 128, 82), glow = rgb(255, 220, 170), glass = rgb(255, 140, 76), grip = rgb(96, 50, 38), links = 4, len = 1.05 },
		MothCage = { shape = "lantern", lamp = "cage", metal = rgb(104, 96, 118), trim = rgb(176, 160, 196), glow = rgb(255, 238, 190), wing = rgb(214, 200, 226), grip = rgb(66, 54, 84), links = 2, chain = 0.12, len = 1.06 },
		WreckersLight = { shape = "lantern", lamp = "ship", metal = rgb(58, 78, 76), trim = rgb(186, 150, 84), glow = rgb(90, 255, 190), grip = rgb(30, 52, 54), link = rgb(112, 118, 110), links = 4, len = 1.09 },
		GraveVigil = { shape = "lantern", lamp = "chapel", metal = rgb(78, 82, 98), trim = rgb(150, 156, 178), stone = rgb(112, 118, 136), glow = rgb(150, 190, 255), grip = rgb(44, 46, 66), len = 1.08 },
		NoonIndoors = { shape = "lantern", lamp = "sun", metal = GOLD, trim = rgb(255, 232, 150), glow = rgb(255, 238, 170), grip = rgb(128, 60, 40), links = 2, chain = 0.12, len = 1.12 },
		LastHouse = { shape = "lantern", lamp = "house", wood = rgb(96, 58, 44), metal = rgb(126, 74, 60), trim = rgb(88, 122, 70), stone = rgb(222, 200, 166), roof = rgb(120, 52, 46), glow = rgb(255, 206, 116),
			link = GOLD, grip = rgb(88, 40, 40), len = 1.12 },
	}

	return { build = build, LOOKS = LOOKS }
end
