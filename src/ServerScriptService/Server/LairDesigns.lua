--!strict
-- LairDesigns
-- The six boss lairs, one per ten floors of depth. Each is the slain boss's own
-- hall, with rooms off it, and the heroes' camp moving in around the body.
--
-- The plan is the same promise every time, laid out differently: from the
-- spawn (looking north, -Z) you see the body, the dais behind it and the
-- portal. Heroes, Soul Tree, store and portal stand in the hall; forge and
-- smith have a room of their own; the hoard is through a passage; there is a
-- high place to look back from, and a nook that has to be found.
--
-- Every design returns where things go, in the lair's own coordinates:
--   spawn, portal, shrine, board (the leaderboard's centre), stations by kind,
--   air (where its ambient particles live), and the hoard, keepsake and plaque
--   parts for LairService to put prompts on.

local LairKit = require(script.Parent.LairKit)
local LairLore = require(script.Parent.LairLore)
local LairRemains = require(script.Parent.LairRemains)

local V, CF, ANG = Vector3.new, CFrame.new, CFrame.Angles
local rgb = Color3.fromRGB
local rad = math.rad
local face, soft, glow, tone = LairKit.face, LairKit.soft, LairKit.glow, LairKit.tone
local OAK, PLANK, IRON, BRASS, GOLD = LairKit.OAK, LairKit.PLANK, LairKit.IRON, LairKit.BRASS, LairKit.GOLD

local LairDesigns = {}

-- ===== shared pieces =========================================================

-- wall trim: leaning boulders, `lo`..`hi` of the wall's height
local function boulders(style, lo: number, hi: number)
	return function(K, at: CFrame, len: number, h: number)
		local n = math.max(1, math.floor(len / 13))
		local w = len / n
		for k = 1, n do
			local tall = h * K:rnd(lo, hi)
			local x = -len / 2 + (k - 0.5) * w
			K:box("Boulder", tone(style, K:rnd(-0.06, 0.16)), V(w * K:rnd(0.86, 1), tall, K:rnd(5, 8)),
				at * CF(x, tall / 2 - 1, K:rnd(0.6, 2)) * ANG(rad(K:rnd(-5, 5)), rad(K:rnd(-14, 14)), rad(K:rnd(-5, 5))))
			-- a lower one tumbled against its foot
			if w > 8 then
				local s = K:rnd(4, 7)
				K:box("Boulder", tone(style, K:rnd(0, 0.2)), V(s * 1.2, s, s),
					at * CF(x + w * K:rnd(-0.28, 0.28), s * 0.22, K:rnd(0.4, 1.2)) * ANG(K:rnd(0, 3), K:rnd(0, 3), K:rnd(0, 3)))
			end
		end
	end
end

-- wall trim: square piers with a cap, evenly spaced
local function piers(style, gap: number, w: number)
	return function(K, at: CFrame, len: number, h: number)
		local n = math.max(1, math.floor(len / gap))
		for k = 1, n do
			local x = -len / 2 + (k - 0.5) * len / n
			K:box("Pier", style, V(w, h, 2.4), at * CF(x, h / 2, -0.6))
			K:box("PierFoot", tone(style, 0.14), V(w + 1.2, 2, 3.4), at * CF(x, 1, -0.6))
		end
	end
end

-- the plaque and keepsakes come from the lore, so their words live in one place
local function plaque(K, band: number, at: CFrame): BasePart
	local l = LairLore.Lairs[band]
	return K:plaque(at, l.title, l.story, l.color)
end
local function keepsakes(K, band: number, spots: { CFrame }): { BasePart }
	local out = {}
	for i, at in spots do
		local k = LairLore.Lairs[band].keeps[i]
		out[i] = K:keepsake(at, k.bits, k.color)
	end
	return out
end

-- a timber doorway: two posts and a lintel across `width`, facing along Z
local function timbers(K, at: CFrame, width: number, h: number)
	for _, s in { -1, 1 } do
		K:box("Timber", OAK, V(1.3, h, 1.3), at * CF(s * (width / 2 - 0.65), h / 2, 0))
	end
	K:box("Timber", tone(OAK, 0.1), V(width + 1.6, 1.5, 1.6), at * CF(0, h - 0.7, 0), soft())
end

-- mine track from a to b
local function track(K, a: Vector3, b: Vector3)
	local len = (b - a).Magnitude
	local at = CFrame.lookAt((a + b) / 2, b)
	for _, x in { -1.6, 1.6 } do K:box("Rail", IRON, V(0.35, 0.4, len), at * CF(x, 0.35, 0), soft()) end
	for k = 1, math.floor(len / 5) do
		K:box("Tie", tone(OAK, 0.2), V(5, 0.3, 1), at * CF(0, 0.12, len / 2 - k * 5 + 2.5), soft())
	end
end

-- a mine cart, wheels on the ground, with something heaped in it
local function cart(K, at: CFrame, load)
	K:box("Cart", { Material = Enum.Material.CorrodedMetal, Color = rgb(116, 84, 62) }, V(4.4, 3, 6), at * CF(0, 2.5, 0))
	K:box("CartRim", IRON, V(4.8, 0.4, 6.4), at * CF(0, 4.1, 0), soft())
	for k = 0, 3 do
		K:cyl("CartWheel", IRON, 0.5, 1.7, at * CF(k < 2 and -2 or 2, 0.85, k % 2 == 0 and -1.9 or 1.9) * ANG(0, 0, rad(90)), soft())
	end
	K:oval("CartLoad", load, V(4, 2.4, 5.6), at * CF(0, 4.2, 0))
end

-- ===== 1. Lantern Hollow: the Bone Lord's ossuary, dug by his miners =========
LairDesigns[1] = function(K)
	local ROCK = { Material = Enum.Material.Rock, Color = rgb(94, 84, 76) }
	local WALL = { Material = Enum.Material.Slate, Color = rgb(70, 62, 58) }
	local GROUND = { Material = Enum.Material.Slate, Color = rgb(98, 88, 78) }
	local ROOF = { Material = Enum.Material.Rock, Color = rgb(54, 48, 46) }
	local BONE = { Material = Enum.Material.Limestone, Color = rgb(206, 198, 174) }
	local warm = rgb(255, 190, 110)
	local trim = boulders(ROCK, 0.5, 0.96)

	-- the ossuary hall
	K:room({ x0 = -46, x1 = 46, z0 = -50, z1 = 40, y = 0, h = 38, floor = GROUND, wall = WALL, roof = ROOF, trim = trim,
		cut = { ne = 18, se = 14, sw = 8 }, W = { { -46, -30, 26, 12 }, { 14, 30, 14 } }, E = { { 4, 18, 14 } } })
	K:patches(GROUND, -40, 40, -26, 36, 0, 7)
	-- the dais and the bone seat, split down the middle
	K:steps(BONE, 0, -28, 0, 30, 3.6, 3, 2.2)
	K:box("Dais", BONE, V(44, 3.6, 15.4), CF(0, 1.8, -42.3))
	for _, s in { -1, 1 } do
		K:box("SeatHalf", tone(BONE, 0.1), V(4.4, 5, 5), CF(3.4 * s, 5.8, -43.5) * ANG(0, rad(8 * s), rad(-9 * s)))
		K:box("SeatBack", tone(BONE, 0.18), V(4.2, 15, 1.6), CF(4.6 * s, 11, -46.4) * ANG(rad(-4), 0, rad(-14 * s)))
		for k = 0, 2 do
			K:rod("SeatRib", BONE, V(6 * s, 7 + k * 3.4, -46), V((12 - k) * s, 12 + k * 3.6, -43.6), 0.9, soft())
		end
		K:lantern(face(18 * s, 3.6, -38, 0, 0), warm, nil, 7)
	end
	K:scaled(CF(-3, 0, -13) * ANG(0, rad(10), 0), 1.2, LairRemains.BoneLord)
	-- ossuary columns: skulls set in the stone, half of them down
	for k, p in { { -30, -30, true }, { 32, -30, false }, { -27, 24, false }, { 32, 6, true, 150 } } do
		K:pillar(tone(BONE, 0.22), p[1], 0, p[2], 38, 5, p[3], p[4])
		if not p[3] then
			for s = 0, 3 do
				local a = rad(s * 90 + k * 20)
				K:oval("ColumnSkull", BONE, V(1.8, 2, 1.8), CF(p[1] + math.cos(a) * 2.4, 6 + s % 2 * 7, p[2] + math.sin(a) * 2.4))
			end
		end
	end
	K:scorch(14, 0, 0, 9) K:scorch(-22, 0, -20, 7)
	K:crack(CF(6, 0, 2) * ANG(0, rad(40), 0), 17)
	K:crack(CF(-16, 0, 10) * ANG(0, rad(-65), 0), 13)
	K:rubble(ROCK, 36, 0, -34, 6, 9)
	K:rubble(BONE, -20, 0, -30, 5, 8)
	-- what the miners left holding up the roof, and the heroes' lanterns on it
	for _, z in { -16, 12 } do
		K:box("RoofBeam", OAK, V(92, 2, 2.2), CF(0, 36, z), soft())
		for _, x in { -24, 24 } do K:hanging(x, 35, z, 13, warm, 46) end
	end
	-- the camp has moved in either side of the way through
	K:campfire(CF(17, 0, 30), rgb(255, 160, 70), rgb(200, 60, 20))
	K:tent(CF(-38, 0, 33) * ANG(0, rad(28), 0), rgb(140, 62, 46))
	K:banner(face(-9, 0, -25, 0, 20), 13)
	K:banner(face(13, 0, -26, 0, 20), 13)
	K:crates(CF(40, 0, 22) * ANG(0, rad(16), 0))

	-- east: the old workshop, forge and smith
	K:room({ x0 = 50, x1 = 96, z0 = -16, z1 = 34, y = 0, h = 22, floor = GROUND, wall = WALL, roof = ROOF, trim = trim,
		cut = { se = 12 }, W = false, N = { { 66, 80, 14 } } })
	timbers(K, CF(48, 0, 11) * ANG(0, rad(90), 0), 14, 14)
	K:patches(GROUND, 52, 94, -14, 32, 0, 3)
	track(K, V(73, 0, -14), V(73, 0, 14))
	cart(K, CF(73, 0, 8), BONE)
	K:hanging(73, 22, 18, 6, warm, 40)
	K:rack(face(92, 0, 14, 60, 12))
	K:barrel(54, 0, -11) K:barrel(57.4, 0, -12)
	K:crates(CF(58, 0, 29))
	-- down the tracks to where he kept it all
	K:ramp({ x0 = 66, x1 = 80, z0 = -46, z1 = -20, along = "z", ya = -7, yb = 0, h = 16, floor = GROUND, wall = WALL, roof = ROOF })
	timbers(K, CF(73, 0, -18), 14, 14)
	timbers(K, CF(73, -7, -47), 14, 14)
	track(K, V(73, -7, -46), V(73, 0, -20))
	K:room({ x0 = 54, x1 = 98, z0 = -96, z1 = -50, y = -7, h = 24, floor = tone(GROUND, 0.12), wall = WALL, roof = ROOF, trim = trim,
		cut = { ne = 12, nw = 8 }, S = { { 66, 80, 14 } }, W = { { -78, -66, 12 } } })
	local hoard = K:hoard(face(78, -7, -84, 73, -50), rgb(255, 170, 90))
	K:pillar(tone(BONE, 0.22), 62, -7, -88, 24, 4)
	K:pillar(tone(BONE, 0.22), 92, -7, -72, 24, 4, true, 135)
	K:lantern(face(63, -7, -56, 76, -70), warm, 34)
	for k = 0, 3 do
		K:oval("SkullShelf", BONE, V(2.2, 2.4, 2.4), CF(95.2, -2 + (k % 2) * 3.2, -64 + k * 2.4))
	end
	-- a cell off the hoard, with sacking hung across the way in
	K:room({ x0 = 30, x1 = 50, z0 = -82, z1 = -62, y = -7, h = 13, floor = tone(GROUND, 0.2), wall = WALL, roof = ROOF, trim = trim, E = false })
	for k = 0, 2 do
		K:box("Sacking", { Material = Enum.Material.Fabric, Color = rgb(104, 88, 62) }, V(0.2, 9.4 - (k % 2) * 1.8, 3.8),
			CF(53, 0.4 + (k % 2) * 0.9, -76 + k * 4) * ANG(0, rad((k - 1) * 9), rad(3)), soft())
	end
	K:box("CellCot", PLANK, V(4, 1, 8), CF(35, -5.6, -75))
	K:box("CellBlanket", { Material = Enum.Material.Fabric, Color = rgb(92, 74, 66) }, V(4.1, 0.3, 5), CF(35, -5, -74), soft())

	-- west: up the miners' ramp to a gallery with a window on the hall
	K:room({ x0 = -68, x1 = -50, z0 = 12, z1 = 32, y = 0, h = 28, floor = GROUND, wall = WALL, roof = ROOF, E = false, N = false })
	timbers(K, CF(-48, 0, 22) * ANG(0, rad(90), 0), 16, 14)
	K:ramp({ x0 = -68, x1 = -54, z0 = -24, z1 = 12, along = "z", ya = 12, yb = 0, h = 16, floor = GROUND, wall = WALL, roof = ROOF, batten = OAK })
	K:hanging(-60, 28, 21, 13, warm, 34)
	K:barrel(-64.6, 0, 28)
	K:room({ x0 = -98, x1 = -50, z0 = -70, z1 = -28, y = 12, h = 18, floor = GROUND, wall = WALL, roof = ROOF, trim = trim,
		cut = { nw = 14, sw = 10 }, S = { { -68, -54, 14 } }, E = { span = { -70, -54 } } })
	K:box("LookoutRail", OAK, V(0.6, 0.6, 16), CF(-48, 15.2, -38), soft())
	for k = 0, 4 do K:box("LookoutPost", OAK, V(0.6, 3, 0.6), CF(-48, 13.5, -45.6 + k * 3.8)) end
	K:tent(CF(-86, 12, -36) * ANG(0, rad(-14), 0), rgb(72, 96, 74))
	K:tent(CF(-60, 12, -63) * ANG(0, rad(186), 0), rgb(122, 100, 60))
	K:lantern(face(-73, 12, -50, -60, -40), warm, 40)
	K:crates(CF(-93, 12, -50) * ANG(0, rad(80), 0))
	K:box("MapTable", PLANK, V(6, 0.5, 4), CF(-76, 14.8, -40))
	K:box("MapTrestle", OAK, V(5, 2.6, 2.4), CF(-76, 13.3, -40))
	K:box("Map", { Material = Enum.Material.Fabric, Color = rgb(206, 188, 146) }, V(4, 0.1, 2.8), CF(-76, 15.1, -40) * ANG(0, rad(7), 0), soft())

	return {
		spawn = CF(0, 3, 28), portal = face(27, 0, -9, 4, 26), shrine = face(-82, 12, -61, -74, -46),
		board = face(-39.6, 7.6, -9, -12, 6), trophies = CF(-27, 0, 18),
		stations = {
			hero = face(-34, 0, 5, 0, 14), soultree = face(34, 0, 26, 0, 20), store = face(-20, 0, 33, 0, 14),
			forge = face(88, 0, -7, 74, 8), smith = face(82, 0, 24, 73, 10),
		},
		air = { CF(0, 0.5, 0), V(84, 1, 80) },
		hoard = hoard,
		plaque = plaque(K, 1, face(15, 0, -20, 2, 20)),
		keeps = keepsakes(K, 1, { CF(17.5, 3.6, -46), CF(35, -7, -66), CF(-90, 12, -61) }),
	}
end

-- ===== 2. Frostspire Refuge: the Lich's frozen nave ==========================
LairDesigns[2] = function(K)
	local ICE = { Material = Enum.Material.Ice, Color = rgb(150, 204, 236) }
	local GLACIER = { Material = Enum.Material.Glacier, Color = rgb(176, 212, 234) }
	local WALL = { Material = Enum.Material.Glacier, Color = rgb(116, 154, 186) }
	local GROUND = { Material = Enum.Material.Snow, Color = rgb(206, 222, 236) }
	local MARBLE = { Material = Enum.Material.Marble, Color = rgb(206, 220, 232) }
	local ROOF = { Material = Enum.Material.Glacier, Color = rgb(74, 104, 134) }
	local cold, warm = rgb(140, 214, 255), rgb(255, 190, 120)

	-- wall trim: crystal spires leaning out of the ice
	local function spires(K2, at: CFrame, len: number, h: number)
		local n = math.max(1, math.floor(len / 8))
		for k = 1, n do
			local tall = h * K2:rnd(0.35, 0.95)
			local w = K2:rnd(4.4, 6.6)
			K2:box("Spire", tone(k % 2 == 0 and ICE or GLACIER, K2:rnd(-0.05, 0.14)), V(w, tall, w),
				at * CF(-len / 2 + (k - 0.5) * len / n, tall / 2 - 1.5, 1.8) * ANG(rad(K2:rnd(-6, 2)), rad(K2:rnd(20, 70)), rad(K2:rnd(-5, 5))))
		end
	end
	local function icicles(x0: number, x1: number, z0: number, z1: number, top: number, n: number)
		for _ = 1, n do
			local l = K:rnd(4, 11)
			K:box("Icicle", ICE, V(1.3, l, 1.3), CF(K:rnd(x0, x1), top - l / 2, K:rnd(z0, z1)) * ANG(0, rad(45), 0), soft())
			K:box("IcicleTip", ICE, V(0.6, l * 0.6, 0.6), CF(K:rnd(x0, x1), top - l * 0.3, K:rnd(z0, z1)) * ANG(0, rad(45), 0), soft())
		end
	end

	-- the nave
	K:room({ x0 = -40, x1 = 40, z0 = -60, z1 = 44, y = 0, h = 46, floor = GROUND, wall = WALL, roof = ROOF, trim = spires,
		cut = { nw = 14, ne = 14, sw = 12 }, N = { { -14, 14, 34 } }, E = { { -34, -20, 14 }, { 24, 36, 14 } }, W = { { -36, -22, 14 } } })
	K:cyl("FrozenPool", ICE, 0.3, 46, CF(0, 0.05, -28))
	K:cyl("PoolInlay", MARBLE, 0.3, 50, CF(0, 0, -28))
	K:patches({ Material = Enum.Material.Ice, Color = rgb(178, 212, 236) }, -36, 36, 2, 42, 0, 6)
	icicles(-34, 34, -54, 38, 46, 9)
	K:scaled(CF(-2, 0.2, -30) * ANG(0, rad(8), 0), 1.3, LairRemains.Lich)
	-- the columns that held the roof; the fight went through two of them
	for _, p in { { -25, -46, false }, { 25, -46, true, 100 }, { -25, 4, true }, { 26, 24, false } } do
		K:pillar(MARBLE, p[1], 0, p[2], 46, 5, p[3], p[4])
	end
	K:crack(CF(12, 0.1, -16) * ANG(0, rad(-34), 0), 20, rgb(60, 110, 150))
	K:crack(CF(-15, 0.1, -20) * ANG(0, rad(48), 0), 17, rgb(60, 110, 150))
	K:scorch(6, 0.1, -4, 8)
	K:rubble(MARBLE, 27, 0, -36, 5, 8)
	K:banner(face(-14, 0, -8, 0, 30), 13)
	K:banner(face(14, 0, -8, 0, 30), 13)
	-- cold fire in the old braziers, warm lanterns where the heroes sleep
	for _, p in { { -32, -52 }, { 32, -52 }, { -32, 34 }, { 33, -8 } } do
		K:cyl("Brazier", IRON, 5, 2.4, CF(p[1], 2.5, p[2]))
		K:cyl("BrazierBowl", IRON, 1, 4.6, CF(p[1], 5.2, p[2]), soft())
		K:box("ColdFire", glow(cold), V(2, 1.6, 2), CF(p[1], 6.2, p[2]) * ANG(0, rad(45), 0),
			{ Light = { cold, 46, 1.7 }, Fire = { rgb(150, 230, 255), rgb(60, 120, 255), 5 } })
	end

	-- north: a long rise to the frozen throne
	K:ramp({ x0 = -14, x1 = 14, z0 = -90, z1 = -64, along = "z", ya = 9, yb = 0, h = 26, floor = MARBLE, wall = WALL, roof = ROOF })
	K:box("Runner", { Material = Enum.Material.Fabric, Color = rgb(54, 104, 90) }, V(7, 0.12, 27.4), CF(0, 4.56, -77) * ANG(math.atan2(9, 26), 0, 0), soft())
	K:room({ x0 = -36, x1 = 36, z0 = -128, z1 = -94, y = 9, h = 32, floor = MARBLE, wall = WALL, roof = ROOF, trim = spires,
		cut = { nw = 16, ne = 16 }, S = { { -14, 14, 26 } } })
	K:steps(ICE, 0, -110, 9, 20, 2.4, 2, 2)
	K:box("ThroneDais", ICE, V(24, 2.4, 11), CF(0, 10.2, -119.5))
	K:box("IceSeat", GLACIER, V(8, 5, 5), CF(0, 13.9, -120))
	for k = -2, 2 do
		K:box("IceBack", tone(ICE, math.abs(k) * 0.05), V(2.4, 20 - math.abs(k) * 4, 2.4), CF(k * 2.4, 20 - math.abs(k) * 2, -123) * ANG(rad(-4), rad(45), rad(k * -4)))
	end
	for _, s in { -1, 1 } do
		K:box("ThroneGlow", glow(cold), V(1.6, 5, 1.6), CF(15 * s, 14, -122) * ANG(0, rad(45), rad(8 * s)), s > 0 and { Light = { cold, 50, 1.8 } } or nil)
	end
	K:rubble(ICE, -22, 9, -104, 5, 7)

	-- west: the refuge itself, the one warm room
	K:room({ x0 = -92, x1 = -44, z0 = -46, z1 = 10, y = 0, h = 24, floor = tone(GROUND, 0.12), wall = WALL, roof = ROOF, trim = spires,
		cut = { sw = 12, se = 10 }, E = false, W = { { -20, -8, 12 } } })
	K:campfire(CF(-64, 0, -20), rgb(255, 160, 70), rgb(200, 60, 20))
	K:tent(CF(-54, 0, 2) * ANG(0, rad(12), 0), rgb(150, 70, 52))
	K:tent(CF(-72, 0, 3) * ANG(0, rad(-8), 0), rgb(64, 84, 130))
	K:tent(CF(-60, 0, -40) * ANG(0, rad(184), 0), rgb(96, 110, 84))
	K:lantern(face(-78, 0, -20, -64, -20), warm, 36)
	K:crates(CF(-49, 0, -14) * ANG(0, rad(12), 0))
	K:barrel(-48.6, 0, -8.6)
	-- behind an ice curtain at the back, the cell of whoever had it before
	K:room({ x0 = -112, x1 = -96, z0 = -26, z1 = -2, y = 0, h = 14, floor = GROUND, wall = WALL, roof = ROOF, trim = spires, E = false })
	for k = 0, 4 do
		K:box("IceCurtain", ICE, V(1.3, 7.5 - (k % 2) * 3, 1.3), CF(-95, 8.4 + (k % 2) * 1.6, -19 + k * 2.6) * ANG(0, rad(45), 0), soft({ Transparency = 0.25 }))
	end
	K:box("FrozenDesk", tone(OAK, -0.3), V(3, 3, 7), CF(-108.6, 1.5, -7) * ANG(0, rad(6), 0))
	K:box("DeskGlow", glow(cold), V(0.8, 0.8, 0.8), CF(-108.6, 3.5, -6) * ANG(rad(45), rad(45), 0), { Light = { cold, 22, 1.4 } })

	-- east: up through the ice to a ledge over the open sky
	K:ramp({ x0 = 44, x1 = 70, z0 = -34, z1 = -20, along = "x", ya = 0, yb = 9, h = 15, floor = GLACIER, wall = WALL, roof = ROOF })
	K:room({ x0 = 74, x1 = 108, z0 = -48, z1 = 4, y = 9, h = 22, floor = GROUND, wall = WALL, roof = ROOF, trim = spires,
		cut = { ne = 8 }, W = { { -34, -20, 14 } }, S = { { 82, 96, 14 } }, E = { { -36, -6, 17, 3 } } })
	for k = 0, 4 do -- the lights outside, hung in the dark past the ledge
		K:box("Aurora", glow(({ rgb(90, 230, 190), rgb(110, 190, 255), rgb(150, 130, 255) })[k % 3 + 1]), V(0.6, 30 + (k % 2) * 14, 17),
			CF(150 + (k % 2) * 9, 30 + (k % 3) * 5, -52 + k * 17) * ANG(rad((k % 2) * 8 - 4), rad(k * 13 - 26), 0), { Transparency = 0.72 })
	end
	K:box("LedgeBench", ICE, V(3, 1.8, 12), CF(100, 9.9, -21))
	K:lantern(face(79, 9, -5, 92, -16), warm, 36)
	K:banner(face(105, 9, -40, 90, -24), 12)
	-- and round by the south stair to what he hoarded
	K:ramp({ x0 = 82, x1 = 96, z0 = 8, z1 = 34, along = "z", ya = 9, yb = 0, h = 15, floor = GLACIER, wall = WALL, roof = ROOF })
	K:room({ x0 = 60, x1 = 108, z0 = 38, z1 = 76, y = 0, h = 24, floor = GROUND, wall = WALL, roof = ROOF, trim = spires,
		cut = { se = 12, sw = 10 }, N = { { 62, 74, 13 }, { 82, 96, 14 } } })
	K:room({ x0 = 44, x1 = 76, z0 = 22, z1 = 34, y = 0, h = 15, floor = GROUND, wall = WALL, roof = ROOF, W = false,
		S = { span = { 44, 60 } }, E = false })
	K:box("Wall", WALL, V(4, 19, 12), CF(76, 5.5, 28))
	local hoard = K:hoard(face(86, 0, 66, 78, 40), rgb(120, 220, 255))
	K:pillar(MARBLE, 70, 0, 66, 24, 4)
	K:box("HoardGlow", glow(cold), V(1.4, 4, 1.4), CF(103, 2, 46) * ANG(0, rad(45), rad(6)), { Light = { cold, 40, 1.6 } })

	return {
		spawn = CF(0, 3, 32), portal = face(22, 0, -9, 4, 26), shrine = face(-24, 9, -112, 0, -96),
		board = face(-33, 7.6, 4, -8, 18), trophies = CF(11.5, 0, 39.5),
		stations = {
			hero = face(-26, 0, 24, 0, 18), soultree = face(32, 0, 16, 0, 20), store = face(-31, 0, -14, 0, 6),
			forge = face(-82, 0, -36, -64, -20), smith = face(-84, 0, -1, -66, -16),
		},
		air = { CF(0, 38, -10), V(76, 1, 96) },
		hoard = hoard,
		plaque = plaque(K, 2, face(7, 0.1, -12, 2, 24)),
		keeps = keepsakes(K, 2, { CF(103, 9, 0), CF(28, 9, -114), CF(-108, 0, -20) }),
	}
end

-- ===== 3. Ember Sanctum: obsidian halls either side of a lava river ==========
LairDesigns[3] = function(K)
	local OBSIDIAN = { Material = Enum.Material.Basalt, Color = rgb(52, 44, 54) }
	local WALL = { Material = Enum.Material.Slate, Color = rgb(58, 48, 54) }
	local GROUND = { Material = Enum.Material.Basalt, Color = rgb(70, 58, 62) }
	local ROOF = { Material = Enum.Material.Basalt, Color = rgb(38, 32, 38) }
	local LAVA = { Material = Enum.Material.CrackedLava, Color = rgb(255, 96, 34) }
	local fire, deep = rgb(255, 120, 50), rgb(170, 30, 16)
	local trim = piers(OBSIDIAN, 15, 4)
	local rough = boulders(OBSIDIAN, 0.4, 0.9)

	-- a lit rune on a wall or pier
	local function rune(at: CFrame)
		K:box("Rune", glow(fire), V(1, 3.4, 0.3), at, soft())
		K:box("Rune", glow(fire), V(2.4, 0.6, 0.3), at * CF(0, 0.6, 0) * ANG(0, 0, rad(32)), soft())
	end
	-- lava you can see but not step into: a kerb runs along both banks
	local function kerb(x0: number, x1: number, z: number)
		K:box("Kerb", OBSIDIAN, V(x1 - x0, 2.2, 1.6), CF((x0 + x1) / 2, 0.9, z))
	end

	-- the hall, its floor cut in two by the river
	K:room({ x0 = -52, x1 = 52, z0 = -64, z1 = 44, y = 0, h = 44, wall = WALL, roof = ROOF, trim = trim,
		cut = { se = 20, sw = 14 }, W = { { -56, -42, 14 }, { 14, 28, 14 } }, E = { { -56, -42, 14 }, { 4, 20, 25, 10 } } })
	K:box("Floor", GROUND, V(104, 4, 58), CF(0, -2, 15))
	K:box("Floor", tone(GROUND, 0.1), V(104, 4, 38), CF(0, -2, -45))
	K:box("Lava", LAVA, V(104, 3, 12), CF(0, -2.1, -20))
	for _, b in { { -8, 8 }, { -45, -33 }, { 33, 45 } } do
		K:box("Bridge", tone(OBSIDIAN, -0.12), V(b[2] - b[1], 1.2, 12), CF((b[1] + b[2]) / 2, -0.6, -20))
	end
	for _, z in { -14.8, -25.2 } do kerb(-33, -8, z) kerb(8, 33, z) end
	for _, x in { -20, 20 } do
		K:box("LavaFlame", glow(fire), V(3, 0.3, 3), CF(x, -0.5, -20), { Fire = { fire, deep, 6 } })
		-- hung over the river, so the light falls on both banks
		K:ball("LavaLight", { Transparency = 1 }, 0.5, CF(x, 9, -24), soft({ CastShadow = false, Light = { rgb(255, 140, 76), 60, 2.2 } }))
	end
	K:patches(GROUND, -46, 46, -12, 42, 0, 7)
	-- two rows of piers down the south hall, one of them through the floor
	for _, p in { { -26, -6, false }, { 45, 22, true, 230 }, { -37, 33, true, 330 }, { -30, -34, false }, { 30, -34, false } } do
		K:pillar(OBSIDIAN, p[1], 0, p[2], 44, 5.4, p[3], p[4])
	end
	rune(CF(-26, 12, -3.1)) rune(CF(-30, 14, -31.1)) rune(CF(30, 14, -31.1))
	-- it came down across the far bank, and the bank did not survive it
	K:cyl("Crater", tone(ROOF, 0.2), 0.4, 50, CF(0, 0.02, -46), soft())
	K:scaled(CF(0, 0.1, -48) * ANG(0, rad(-6), 0), 1.35, LairRemains.Nightmare)
	K:crack(CF(-20, 0.2, -34) * ANG(0, rad(35), 0), 18, fire)
	K:crack(CF(19, 0.2, -33) * ANG(0, rad(-42), 0), 15, fire)
	K:crack(CF(7, 0, 4) * ANG(0, rad(18), 0), 19)
	K:scorch(-10, 0, -6, 10) K:scorch(16, 0, 10, 8)
	K:rubble(OBSIDIAN, -36, 0, -58, 5, 8)
	for _, p in { { -46, 9.5 }, { 14, 40 }, { 46, -12 }, { -38, -52 }, { 36, -56 } } do
		K:cyl("Brazier", IRON, 4, 2.2, CF(p[1], 2, p[2]))
		K:cyl("BrazierBowl", IRON, 1, 4.6, CF(p[1], 4.4, p[2]), soft())
		K:box("Coals", glow(fire), V(2.4, 0.8, 2.4), CF(p[1], 5, p[2]), { Light = { rgb(255, 160, 90), 44, 1.8 }, Fire = { fire, deep, 6 } })
	end
	K:banner(face(-18, 0, -11, 0, 30), 14)
	K:banner(face(19, 0, -11, 0, 30), 14)
	K:crates(CF(24, 0, 38) * ANG(0, rad(-12), 0))
	-- the seat it slept over, behind the body
	K:box("SleeperSlab", tone(OBSIDIAN, 0.25), V(22, 8, 3), CF(0, 4, -62.4))
	for k = -2, 2 do K:wedge("SleeperSpike", tone(OBSIDIAN, 0.2), V(3.4, 16 - math.abs(k) * 3, 2.4), CF(k * 4.4, 15.6 - math.abs(k) * 1.5, -62.4), soft()) end

	-- north-east: up to a gallery over the hall
	K:room({ x0 = 56, x1 = 74, z0 = -58, z1 = -38, y = 0, h = 26, floor = GROUND, wall = WALL, roof = ROOF, trim = rough, W = false, S = false })
	K:ramp({ x0 = 60, x1 = 74, z0 = -38, z1 = -4, along = "z", ya = 0, yb = 10, h = 16, floor = GROUND, wall = WALL, roof = ROOF })
	K:box("Coals", glow(fire), V(1.6, 1.6, 1.6), CF(71, 1, -55) * ANG(rad(30), rad(40), 0), { Light = { fire, 36, 1.6 } })
	K:room({ x0 = 56, x1 = 92, z0 = 0, z1 = 50, y = 10, h = 20, floor = GROUND, wall = WALL, roof = ROOF, trim = rough,
		W = { span = { 44, 50 } }, N = { { 60, 74, 14 } }, E = { { 32, 42, 12 } } })
	K:box("GalleryRail", IRON, V(0.6, 0.6, 16), CF(54, 13, 12), soft())
	for k = 0, 4 do K:box("GalleryPost", IRON, V(0.7, 3, 0.7), CF(54, 11.5, 4.6 + k * 3.7)) end
	K:tent(CF(66, 10, 42) * ANG(0, rad(10), 0), rgb(150, 74, 44))
	K:tent(CF(84, 10, 10) * ANG(0, rad(98), 0), rgb(70, 74, 108))
	K:lantern(face(73, 10, 26, 64, 18), rgb(255, 180, 110), 50)
	K:crates(CF(87, 10, 24) * ANG(0, rad(80), 0))
	-- a vent in the rock behind the gallery, just wide enough
	K:room({ x0 = 96, x1 = 112, z0 = 28, z1 = 46, y = 10, h = 13, floor = GROUND, wall = WALL, roof = ROOF, trim = rough, W = false })
	K:box("Vent", LAVA, V(3, 0.3, 8), CF(110, 10.1, 33) * ANG(0, rad(8), 0), soft())

	-- north-west: down to the hoard, which it slept on
	K:ramp({ x0 = -78, x1 = -56, z0 = -56, z1 = -42, along = "x", ya = -6, yb = 0, h = 15, floor = GROUND, wall = WALL, roof = ROOF })
	K:room({ x0 = -112, x1 = -82, z0 = -72, z1 = -24, y = -6, h = 24, floor = GROUND, wall = WALL, roof = ROOF, trim = rough,
		cut = { nw = 10, ne = 8 }, E = { { -56, -42, 14 } }, S = { { -106, -92, 14 } } })
	local hoard = K:hoard(face(-98, -6, -61, -90, -44), rgb(255, 120, 60))
	K:box("LavaSeep", LAVA, V(7, 0.4, 10), CF(-109, -5.9, -42) * ANG(0, rad(10), 0), soft({ Light = { fire, 40, 1.8 } }))
	K:chain(V(-104, 16, -52), V(-96, 5, -50), 7, 0.9)
	-- west: forge and smith, on heat that costs nothing
	K:ramp({ x0 = -106, x1 = -92, z0 = -20, z1 = 4, along = "z", ya = -6, yb = 0, h = 15, floor = GROUND, wall = WALL, roof = ROOF })
	K:room({ x0 = -112, x1 = -72, z0 = 8, z1 = 48, y = 0, h = 24, floor = GROUND, wall = WALL, roof = ROOF, trim = rough,
		cut = { sw = 10 }, N = { { -106, -92, 14 } }, E = { { 14, 28, 14 } } })
	K:room({ x0 = -68, x1 = -56, z0 = 14, z1 = 28, y = 0, h = 15, floor = GROUND, wall = WALL, roof = ROOF, W = false, E = false })
	K:box("ForgeChannel", LAVA, V(26, 0.4, 3), CF(-88, 0.05, 45.6), soft({ Light = { fire, 40, 1.8 } }))
	K:rack(face(-88, 0, 45, -90, 30))
	K:barrel(-76, 0, 11.6) K:barrel(-79.4, 0, 11.2)
	K:lantern(face(-86, 0, 12, -90, 26), rgb(255, 180, 110), 50)

	return {
		spawn = CF(0, 3, 30), portal = face(28, 0, -4, 4, 26), shrine = face(86, 10, 44, 72, 26),
		board = face(-44.6, 7.6, -1, -16, 12), trophies = CF(22, 0, 33.5) * ANG(0, rad(30), 0),
		stations = {
			hero = face(-31, 0, 11, 0, 20), soultree = face(32, 0, 25, 0, 20), store = face(-20, 0, 38, 0, 20),
			forge = face(-104, 0, 36, -88, 24), smith = face(-80, 0, 37, -90, 22),
		},
		air = { CF(0, 0.5, 0), V(92, 1, 90) },
		hoard = hoard,
		plaque = plaque(K, 3, face(15, 0, -9, 2, 24)),
		keeps = keepsakes(K, 3, { CF(43, 0, -59), CF(105, 10, 42), CF(-86, -6, -29) }),
	}
end

-- ===== 4. Sunken Grove: a drowned cave the Titan sat down in =================
LairDesigns[4] = function(K)
	local ROCK = { Material = Enum.Material.Rock, Color = rgb(74, 88, 82) }
	local WALL = { Material = Enum.Material.Slate, Color = rgb(52, 66, 62) }
	local BED = { Material = Enum.Material.Mud, Color = rgb(64, 60, 48) }
	local MOSS = { Material = Enum.Material.Grass, Color = rgb(72, 112, 66) }
	local ROOF = { Material = Enum.Material.Rock, Color = rgb(40, 52, 50) }
	local WATER = { Material = Enum.Material.Glass, Color = rgb(44, 124, 122), Transparency = 0.4 }
	local STALK = { Material = Enum.Material.SmoothPlastic, Color = rgb(214, 206, 186) }
	local teal, violet = rgb(110, 255, 220), rgb(176, 150, 255)
	local trim = boulders(ROCK, 0.45, 0.95)
	local W0 = -1.4 -- the bed: shallow enough to wade, one easy step off any bank

	-- a round bank of moss, its top at y (a hair apart where two overlap)
	local function isle(x: number, z: number, d: number, y: number)
		K:cyl("Bank", MOSS, 3, d, CF(x, y - 1.5, z))
		K:cyl("BankMud", tone(BED, 0.1), 2.4, d + 2.4, CF(x, y - 1.9, z))
	end
	-- a mushroom the size of a tree
	local function shroom(x: number, y: number, z: number, h: number, w: number, c: Color3, light: boolean?)
		local at = CF(x, y, z) * ANG(rad(K:rnd(-4, 4)), 0, rad(K:rnd(-4, 4)))
		K:cyl("Stalk", STALK, h, w * 0.17, at * CF(0, h / 2 - 1, 0))
		K:cyl("StalkFoot", tone(STALK, 0.12), 2, w * 0.27, at * CF(0, 0, 0))
		K:oval("Cap", { Material = Enum.Material.SmoothPlastic, Color = c:Lerp(rgb(30, 60, 70), 0.45) }, V(w, w * 0.44, w), at * CF(0, h, 0))
		K:cyl("Gills", glow(c), 0.4, w * 0.8, at * CF(0, h - w * 0.06, 0), light and { Light = { c, 46, 1.7 } } or nil)
	end
	local function sprouts(x: number, y: number, z: number, c: Color3)
		for k = 0, 2 do
			local h = 1.2 + k * 0.7
			K:cyl("Sprout", STALK, h, 0.4, CF(x + k * 1.3 - 1.3, y + h / 2, z + (k % 2) * 1.1), soft())
			K:oval("SproutCap", glow(c), V(1.5, 0.7, 1.5), CF(x + k * 1.3 - 1.3, y + h, z + (k % 2) * 1.1)).CastShadow = false
		end
	end
	local function reeds(x: number, z: number, n: number)
		for k = 1, n do
			local h = K:rnd(3, 6.4)
			K:box("Reed", { Material = Enum.Material.Grass, Color = rgb(104, 128, 66) }, V(0.3, h, 0.3),
				CF(x + K:rnd(-2.6, 2.6), W0 + h / 2, z + K:rnd(-2.6, 2.6)) * ANG(rad(K:rnd(-9, 9)), 0, rad(K:rnd(-9, 9))), soft())
		end
	end

	-- the cavern
	K:room({ x0 = -56, x1 = 48, z0 = -62, z1 = 46, y = W0, h = 46, floor = BED, wall = WALL, roof = ROOF, trim = trim,
		cut = { nw = 20, ne = 14, sw = 16 }, E = { { -36, -22, 15 }, { 30, 44, 15 } }, W = { { -20, -4, 15 } } })
	K:box("Water", WATER, V(104, 0.8, 108), CF(-4, -0.9, -8), soft({ CastShadow = false }))
	isle(0, 28, 46, 0) isle(-20, 24, 24, 0.05) isle(20, 18, 24, 0.1)
	isle(-26, -4, 20, 0) isle(24, -9, 23, 0.02) isle(34, 20, 17, 0.04) isle(-43, 12, 21, 0.03)
	isle(11, -19, 13, 0.06)
	-- stepping stones between the banks
	for _, p in { { -10, 1 }, { -16, -2 }, { 10, 2 }, { 16, -2 }, { -34, 4 }, { 41, 28 } } do
		K:cyl("Stone", ROCK, 2.4, 5.4, CF(p[1], -0.8, p[2]))
	end
	K:scaled(CF(-4, W0, -44) * ANG(0, rad(6), 0), 1.15, LairRemains.Titan)
	-- it brought part of the roof down with it
	for k, s in { { -38, 0, -34, 12 }, { 26, 0, -48, 14 }, { 34, 0, -40, 8 }, { -30, 0, -50, 9 } } do
		K:box("FallenRock", tone(ROCK, k * 0.04), V(s[4], s[4] * 0.8, s[4] * 0.9), CF(s[1], W0 + s[4] * 0.2, s[3]) * ANG(rad(k * 23), rad(k * 41), rad(k * 17)))
	end
	shroom(-46, W0, -18 + 48, 27, 24, teal, true)
	shroom(42, W0, 2, 24, 20, violet, true)
	shroom(-38, W0, -52 + 26, 20, 17, violet)
	shroom(38, W0, -54, 32, 26, teal, true)
	shroom(-22, W0, -56, 25, 18, teal)
	shroom(6, W0, 42.5, 26, 18, violet)
	for _, p in { { -8, 0, 41, 1 }, { 17, 0, 27, 2 }, { -29, 0.05, 17, 1 }, { 32, 0, -14, 2 }, { -32, 0, -9, 1 }, { 9, 0.06, -22, 2 } } do
		sprouts(p[1], p[2], p[3], p[4] == 1 and teal or violet)
	end
	reeds(-14, 6, 5) reeds(12, 5, 5) reeds(-36, -8, 4) reeds(14, -14, 4) reeds(32, 9, 4) reeds(-33, 25, 4)
	-- roots through the roof, and light down one of them
	for k, r in { { -14, 6, 14 }, { 20, -30, 20 }, { -34, -10, 17 }, { 30, 26, 12 } } do
		K:rod("Root", { Material = Enum.Material.Wood, Color = rgb(70, 58, 42) }, V(r[1], 45, r[2]), V(r[1] + 4 - k * 2, 45 - r[3], r[2] + 5), 1.8, soft())
	end
	K:oval("SporeLight", glow(teal), V(5, 1.4, 5), CF(-2, 43, 6)).CastShadow = false
	K:ball("SporeLamp", { Transparency = 1 }, 0.5, CF(-2, 30, 8), soft({ CastShadow = false, Light = { rgb(190, 255, 220), 60, 1.2 } }))
	K:ball("HeartLight", { Transparency = 1 }, 0.5, CF(-4, 15, -14), soft({ CastShadow = false, Light = { rgb(170, 240, 220), 46, 1.4 } }))
	K:banner(face(14, 0.06, -20, 6, 24), 13)
	K:lantern(face(13, 0, 38, 0, 28), rgb(255, 196, 120), 30)
	K:crates(CF(-13, 0, 40) * ANG(0, rad(24), 0))

	-- north-east: a root tunnel up to the canopy ledge
	K:ramp({ x0 = 52, x1 = 80, z0 = -36, z1 = -22, along = "x", ya = W0, yb = 9, h = 15, floor = tone(BED, -0.1), wall = WALL, roof = ROOF, batten = OAK })
	K:room({ x0 = 84, x1 = 112, z0 = -62, z1 = -8, y = 9, h = 26, floor = MOSS, wall = WALL, roof = ROOF, trim = trim,
		cut = { ne = 12, se = 8 }, W = { { -36, -22, 15 } }, S = { { 88, 102, 14 } } })
	shroom(104, 9, -20, 15, 14, teal, true)
	shroom(90, 9, -57, 19, 15, violet, true)
	sprouts(106, 9, -40, teal) sprouts(88, 9, -14, violet)
	K:box("SpringPool", WATER, V(12, 0.3, 9), CF(104, 9.1, -46) * ANG(0, rad(14), 0), soft({ CastShadow = false }))
	-- south-east: dry ground, so the camp is here
	K:ramp({ x0 = 88, x1 = 102, z0 = -4, z1 = 24, along = "z", ya = 9, yb = 0, h = 15, floor = tone(BED, -0.1), wall = WALL, roof = ROOF, batten = OAK })
	K:room({ x0 = 66, x1 = 112, z0 = 28, z1 = 74, y = 0, h = 24, floor = MOSS, wall = WALL, roof = ROOF, trim = trim,
		cut = { se = 14, sw = 10 }, N = { { 88, 102, 14 } }, W = { { 30, 44, 14 } } })
	K:ramp({ x0 = 52, x1 = 62, z0 = 30, z1 = 44, along = "x", ya = W0, yb = 0, h = 15, floor = tone(BED, -0.1), wall = WALL, roof = ROOF })
	K:campfire(CF(84, 0, 48), rgb(255, 170, 80), rgb(200, 70, 20))
	K:tent(CF(74, 0, 60) * ANG(0, rad(-35), 0), rgb(94, 110, 70))
	K:tent(CF(90, 0, 67) * ANG(0, rad(6), 0), rgb(142, 82, 52))
	K:rack(face(108, 0, 47, 90, 46))
	K:barrel(71, 0, 48) K:barrel(70, 0, 51.4)
	sprouts(107, 0, 33, teal)

	-- west: a flooded channel to the grotto where everything it took washed up
	K:ramp({ x0 = -78, x1 = -60, z0 = -19, z1 = -5, along = "x", ya = W0, yb = W0, h = 15, floor = BED, wall = WALL, roof = ROOF })
	K:box("Water", WATER, V(22, 0.8, 14), CF(-69, -0.9, -12), soft({ CastShadow = false }))
	K:room({ x0 = -112, x1 = -82, z0 = -40, z1 = 14, y = W0, h = 26, floor = BED, wall = WALL, roof = ROOF, trim = trim,
		cut = { sw = 12 }, E = { { -19, -5, 15 } }, N = { { -108, -96, 13 } } })
	K:box("Water", WATER, V(30, 0.8, 54), CF(-97, -0.9, -13), soft({ CastShadow = false }))
	isle(-99, 0, 23, 0) isle(-91, -28, 13, 0.03)
	local hoard = K:hoard(face(-100, 0, 1, -84, -10), teal)
	shroom(-88, W0, 8, 14, 11, teal, true)
	shroom(-91, 0, -30, 12, 10, violet, true)
	reeds(-86, -22, 5) reeds(-106, -14, 4)
	-- a dry shelf behind the reeds at the back
	K:room({ x0 = -110, x1 = -90, z0 = -62, z1 = -44, y = W0, h = 14, floor = BED, wall = WALL, roof = ROOF, trim = trim, S = false })
	reeds(-104, -44, 4)
	K:box("Shelf", MOSS, V(20, 1.4, 9), CF(-100, W0 + 0.7, -57.5))

	return {
		spawn = CF(0, 3, 30), portal = face(24, 0, -9, 4, 24), shrine = face(98, 9, -54, 96, -34),
		board = face(-44, 7.6, 11, 0, 14), trophies = CF(13, 0, 35),
		stations = {
			hero = face(-20, 0, 27, 0, 20), soultree = face(-26, 0, -4, -4, 14), store = face(33, 0, 20, 4, 20),
			forge = face(101, 0, 61, 88, 50), smith = face(81.5, 0, 35.5, 85, 47),
		},
		air = { CF(0, 4, 0), V(90, 8, 80) },
		hoard = hoard,
		plaque = plaque(K, 4, face(9, 0.06, -17, 2, 16)),
		keeps = keepsakes(K, 4, { CF(-48, W0, -30), CF(-96, 0, -58), CF(107, 9, -29) }),
	}
end

-- ===== 5. Starfall Reach: the Archmage's observatory, adrift =================
LairDesigns[5] = function(K)
	local MARBLE = { Material = Enum.Material.Marble, Color = rgb(196, 190, 214) }
	local WALL = { Material = Enum.Material.Marble, Color = rgb(150, 144, 176) }
	local DARKSTONE = { Material = Enum.Material.Slate, Color = rgb(62, 56, 84) }
	local FLOOR = { Material = Enum.Material.Marble, Color = rgb(132, 126, 160) }
	local ROCK = { Material = Enum.Material.Rock, Color = rgb(54, 50, 70) }
	local violet, blue, gold = rgb(186, 150, 255), rgb(130, 200, 255), rgb(255, 214, 140)
	local trim = piers(MARBLE, 13, 3.4)

	-- a star lamp on a brass stand
	local function star(x: number, y: number, z: number, range: number?)
		K:cyl("Stand", BRASS, 7, 0.6, CF(x, y + 3.5, z))
		K:cyl("StandFoot", BRASS, 0.5, 2.4, CF(x, y + 0.25, z), soft())
		K:ball("Star", glow(rgb(224, 214, 255)), 1.9, CF(x, y + 7.8, z), range and { Light = { rgb(206, 194, 255), range, 1.7 } } or nil)
	end
	-- the torn rock under a platform, tapering into the dark
	local function underside(x: number, y: number, z: number, w: number, d: number)
		for k = 0, 2 do
			K:box("Underside", tone(ROCK, k * 0.14), V(w * (0.94 - k * 0.27), 9, d * (0.94 - k * 0.27)),
				CF(x + (k % 2) * 3, y - 8.4 - k * 8, z - (k % 2) * 2) * ANG(0, rad(k * 11), 0), soft())
		end
	end
	-- a line inlaid in the floor
	local function inlay(x0: number, z0: number, x1: number, z1: number, c: Color3)
		local a, b = V(x0, 0.06, z0), V(x1, 0.06, z1)
		K:box("Inlay", glow(c), V(0.35, 0.1, (b - a).Magnitude), CFrame.lookAt((a + b) / 2, b), { Transparency = 0.35 })
	end

	-- the great hall: windows onto nothing, and most of the dome gone
	K:room({ x0 = -42, x1 = 42, z0 = -48, z1 = 40, y = 0, h = 32, floor = FLOOR, wall = WALL, trim = trim,
		N = { { -36, -20, 24, 3 }, { -7, 7, 24 }, { 20, 36, 24, 3 } }, S = { { -34, -14, 24, 3 }, { 14, 34, 24, 3 } },
		W = { { -36, -22, 15 }, { -17, -9, 24, 16 }, { 22, 36, 15 } }, E = { { -42, -28, 15 }, { -14, 4, 24, 3 }, { 14, 32, 24, 3 } } })
	underside(0, 0, -4, 84, 88)
	K:box("Cornice", tone(MARBLE, 0.1), V(94, 2, 2), CF(0, 33, -50), soft())
	K:box("Cornice", tone(MARBLE, 0.1), V(94, 2, 2), CF(0, 33, 42), soft())
	-- the dome's ribs; two of them stop in mid air
	for k = 0, 5 do
		local a = rad(k * 60 + 30)
		local function on(t: number): Vector3
			local r = 44 * math.cos(t)
			return V(math.cos(a) * r, 32 + 26 * math.sin(t), -4 + math.sin(a) * r)
		end
		for s = 0, (k == 1 or k == 4) and 0 or 2 do
			K:rod("DomeRib", s % 2 == 0 and MARBLE or tone(MARBLE, 0.08), on(s * rad(29)), on((s + 1) * rad(29)), 2.2 - s * 0.3, soft())
		end
	end
	K:cyl("DomeRing", BRASS, 1.2, 9, CF(0, 58, -4), soft())
	-- his map of the sky, set into the floor
	K:cyl("StarMap", DARKSTONE, 0.3, 52, CF(0, 0, -14))
	K:cyl("StarMapRim", BRASS, 0.3, 54, CF(0, -0.05, -14))
	local pts = { { -16, 0 }, { -6, -7 }, { 4, -1 }, { 15, -8 }, { 19, -20 }, { 8, -30 }, { -8, -34 }, { -19, -24 }, { -11, -16 } }
	for k, p in pts do
		local q = pts[k % #pts + 1]
		inlay(p[1], p[2], q[1], q[2], k % 2 == 0 and violet or blue)
		K:cyl("MapStar", glow(gold), 0.3, 1.5, CF(p[1], 0.06, p[2]))
	end
	K:scaled(CF(-2, 0.1, -24) * ANG(0, rad(14), 0), 1.25, LairRemains.Archmage)
	K:pillar(MARBLE, -28, 0, -40, 32, 4.6)
	K:pillar(MARBLE, 28, 0, -21, 32, 4.6, true)
	K:pillar(MARBLE, 30, 0, 12, 32, 4.6, true, 170)
	K:scorch(9, 0.1, 4, 9) K:scorch(-24, 0, -22, 8)
	K:crack(CF(14, 0.12, -12) * ANG(0, rad(50), 0), 22, violet)
	K:crack(CF(-12, 0.05, 12) * ANG(0, rad(-30), 0), 13)
	K:rubble(MARBLE, 32, 0, -38, 5, 8)
	star(-38, 0, 38, 48) star(38, 0, 37, 48) star(-37, 0, -45, 48) star(37, 0, -24, 48)
	K:banner(face(-14, 0, -44, 0, 30), 14)
	K:banner(face(14, 0, -44, 0, 30), 14)
	K:crates(CF(-14, 0, 36) * ANG(0, rad(10), 0))

	-- north: over the bridge to the great lens
	K:ramp({ x0 = -7, x1 = 7, z0 = -78, z1 = -52, along = "z", ya = 6, yb = 0, h = 4, floor = MARBLE, rail = tone(MARBLE, 0.1) })
	K:room({ x0 = -26, x1 = 26, z0 = -116, z1 = -82, y = 6, h = 3.2, floor = FLOOR, wall = MARBLE, S = { { -7, 7, 9 } }, cut = { nw = 9, ne = 9 } })
	underside(0, 6, -99, 52, 34)
	K:cyl("LensDais", MARBLE, 1.2, 26, CF(0, 6.4, -101))
	K:box("LensMount", BRASS, V(6, 9, 6), CF(0, 11, -104))
	local scope = CF(0, 20, -104) * ANG(0, rad(24), 0) * ANG(rad(36), 0, 0)
	K:cyl("Telescope", BRASS, 26, 6, scope * ANG(rad(90), 0, 0), soft())
	K:cyl("TelescopeHood", tone(BRASS, 0.15), 6, 7.6, scope * CF(0, 0, -13) * ANG(rad(90), 0, 0), soft())
	K:cyl("TelescopeGlass", glow(blue), 0.4, 6.4, scope * CF(0, 0, -16.1) * ANG(rad(90), 0, 0), { Light = { blue, 40, 1.6 } })
	K:cyl("Eyepiece", tone(BRASS, 0.2), 4, 2.6, scope * CF(0, 0, 14.6) * ANG(rad(90), 0, 0), soft())
	star(-20, 6, -87, 44) star(20, 6, -87, nil)

	-- east: his vault of a library
	K:ramp({ x0 = 46, x1 = 70, z0 = -42, z1 = -28, along = "x", ya = 0, yb = -6, h = 4, floor = MARBLE, rail = tone(MARBLE, 0.1) })
	K:room({ x0 = 74, x1 = 110, z0 = -58, z1 = -12, y = -6, h = 22, floor = DARKSTONE, wall = WALL, roof = DARKSTONE, trim = trim,
		cut = { ne = 10 }, W = { { -42, -28, 14 } }, S = { { 84, 96, 13 } } })
	underside(92, -6, -35, 40, 48)
	local hoard = K:hoard(face(94, -6, -46, 78, -34), violet)
	for k = 0, 2 do -- shelves, books and the gaps where the best ones were
		local z = -30 + k * 7
		K:box("Shelf", OAK, V(2, 11, 6), CF(105.6, -0.5, z))
		for r = 0, 2 do
			K:box("Books", { Material = Enum.Material.Fabric, Color = ({ rgb(112, 52, 60), rgb(56, 74, 120), rgb(74, 96, 72) })[(k + r) % 3 + 1] }, V(1.2, 2, 4.6 - (r + k) % 2 * 1.6),
				CF(104.4, -3 + r * 3.1, z + ((r + k) % 2) * 0.6), soft())
		end
	end
	star(79, -6, -53, 40)
	-- a study below the vault he told nobody about
	K:room({ x0 = 80, x1 = 100, z0 = -8, z1 = 12, y = -6, h = 13, floor = DARKSTONE, wall = WALL, roof = DARKSTONE, N = false })
	underside(90, -6, 2, 26, 22)
	K:box("StudyDesk", OAK, V(8, 3, 3.4), CF(94, -4.5, 9) * ANG(0, rad(5), 0))
	K:box("StudyLamp", glow(gold), V(0.8, 1, 0.8), CF(97, -2.4, 9), { Light = { gold, 24, 1.5 } })

	-- west: up to the tower platform, forge and smith under the open sky
	K:ramp({ x0 = -72, x1 = -46, z0 = -36, z1 = -22, along = "x", ya = 7, yb = 0, h = 4, floor = MARBLE, rail = tone(MARBLE, 0.1) })
	K:room({ x0 = -110, x1 = -76, z0 = -52, z1 = -10, y = 7, h = 3.2, floor = FLOOR, wall = MARBLE,
		cut = { nw = 9 }, E = { { -36, -22, 9 } }, S = { { -100, -86, 9 } } })
	underside(-93, 7, -31, 34, 42)
	star(-80, 7, -48, 46)
	K:rack(face(-92, 7, -48.5, -92, -30))
	K:crates(CF(-81, 7, -15) * ANG(0, rad(-10), 0))
	-- and down to a scrap of somebody's garden that came along with the rock
	K:ramp({ x0 = -100, x1 = -86, z0 = -6, z1 = 18, along = "z", ya = 7, yb = 0, h = 4, floor = MARBLE, rail = tone(MARBLE, 0.1) })
	K:room({ x0 = -110, x1 = -70, z0 = 22, z1 = 62, y = 0, h = 3.2, floor = { Material = Enum.Material.Grass, Color = rgb(84, 100, 104) }, wall = tone(ROCK, -0.2),
		cut = { sw = 9, se = 9 }, N = { { -100, -86, 9 } }, E = { { 22, 36, 9 } } })
	underside(-90, 0, 42, 40, 40)
	K:ramp({ x0 = -66, x1 = -46, z0 = 22, z1 = 36, along = "x", ya = 0, yb = 0, h = 4, floor = MARBLE, rail = tone(MARBLE, 0.1) })
	K:campfire(CF(-90, 0, 42), rgb(255, 170, 90), rgb(170, 70, 200))
	K:tent(CF(-78, 0, 54) * ANG(0, rad(150), 0), rgb(88, 72, 130))
	K:tent(CF(-101, 0, 35) * ANG(0, rad(20), 0), rgb(130, 96, 60))
	for k = 0, 2 do -- a tree that went on flowering
		K:rod("StarTree", { Material = Enum.Material.Wood, Color = rgb(96, 84, 112) }, V(-76, k * 4.4, 45 + k * 0.7), V(-76 + (k - 1) * 0.8, k * 4.4 + 5, 45.7 + k * 0.7), 2 - k * 0.45, k > 0 and soft() or nil)
		K:oval("Blossom", { Material = Enum.Material.Grass, Color = ({ rgb(186, 150, 226), rgb(160, 130, 210), rgb(206, 178, 236) })[k + 1] }, V(11 - k * 2, 5, 11 - k * 2), CF(-78 + k * 2.4, 12 + k * 2.8, 46 + (k % 2) * 3))
	end

	-- out in the dark: rune rings, loose rock, near stars
	for k, r in { { 122, 30, 12 }, { 146, -8, -16 } } do
		local at = CF(0, r[2], -10) * ANG(rad(r[3]), rad(k * 40), 0)
		for i = 1, 22 do
			if i % 4 ~= 0 then
				local a = i / 22 * math.pi * 2
				K:box("RuneArc", glow(k == 1 and violet or blue), V(r[1] * 0.2, 0.7, 0.7), at * CF(math.cos(a) * r[1], 0, math.sin(a) * r[1]) * ANG(0, -a + rad(90), 0), { Transparency = 0.2 })
			end
		end
	end
	for k = 1, 16 do
		local a, d = K:rnd(0, 6.28), K:rnd(132, 190)
		K:ball("FarStar", glow(k % 3 == 0 and gold or blue), K:rnd(1, 2.6), CF(math.cos(a) * d, K:rnd(-20, 90), math.sin(a) * d))
	end
	for k = 1, 5 do
		local a = rad(k * 72 + 20)
		K:box("DriftRock", tone(ROCK, -0.1), V(12, 9, 10), CF(math.cos(a) * 128, -4 + k * 7, -20 + math.sin(a) * 118) * ANG(k, k * 2, k * 3), soft())
	end

	return {
		spawn = CF(0, 3, 28), portal = face(25.5, 0, -3, 4, 24), shrine = face(-19, 6, -108, 0, -84),
		board = face(-36.6, 7.6, 1, -10, 14), trophies = CF(11.5, 0, 35.5),
		stations = {
			hero = face(-26, 0, 17, 0, 18), soultree = face(28, 0, 27, 0, 18), store = face(-29, 0, -13, 0, 4),
			forge = face(-103, 7, -36, -88, -28), smith = face(-104, 7, -16, -88, -26),
		},
		air = { CF(0, 14, 0), V(120, 40, 120) },
		hoard = hoard,
		plaque = plaque(K, 5, face(16, 0.1, -2, 2, 22)),
		keeps = keepsakes(K, 5, { CF(-105, 0, 54), CF(12, 6, -112), CF(86, -6, 7) }),
	}
end

-- ===== 6. The Hollow Throne: a court of bone under a red moon ================
LairDesigns[6] = function(K)
	local BONE = { Material = Enum.Material.Limestone, Color = rgb(212, 202, 180) }
	local ASH = { Material = Enum.Material.Ground, Color = rgb(74, 64, 66) }
	local COURT = { Material = Enum.Material.Limestone, Color = rgb(126, 114, 110) }
	local WALL = { Material = Enum.Material.Rock, Color = rgb(64, 52, 56) }
	local ROCK = { Material = Enum.Material.Rock, Color = rgb(84, 68, 72) }
	local ROOF = { Material = Enum.Material.Rock, Color = rgb(46, 38, 42) }
	local red, deep, warm = rgb(255, 74, 60), rgb(90, 0, 10), rgb(255, 180, 110)
	local trim = boulders(ROCK, 0.55, 1.05)

	-- a bone rib arching over a passage, `w` wide
	local function arch(at: CFrame, w: number, h: number)
		for _, s in { -1, 1 } do
			local a, b, c = (at * CF(w / 2 * s, 0, 0)).Position, (at * CF(w * 0.56 * s, h * 0.6, 0)).Position, (at * CF(w * 0.12 * s, h, 0)).Position
			K:rod("ArchRib", BONE, a, b, 1.6)
			K:rod("ArchRib", tone(BONE, 0.08), b, c, 1.2, soft())
		end
	end
	local function brazier(x: number, y: number, z: number, light: boolean?)
		K:box("Brazier", IRON, V(2.4, 4, 2.4), CF(x, y + 2, z) * ANG(0, rad(45), 0))
		K:cyl("BrazierBowl", IRON, 1, 4.2, CF(x, y + 4.4, z), soft())
		K:box("RedFlame", glow(red), V(1.8, 1.2, 1.8), CF(x, y + 5.2, z), { Fire = { red, deep, 6 }, Light = light and { rgb(255, 150, 116), 48, 1.7 } or nil })
	end

	-- the court, open to the sky, and the dais across its north end
	K:room({ x0 = -44, x1 = 44, z0 = -40, z1 = 44, y = 0, h = 42, floor = ASH, wall = WALL, trim = trim,
		cut = { sw = 14 }, N = false, E = { { -30, -16, 14 }, { 26, 40, 14 } }, W = { { 6, 22, 14 } } })
	K:room({ x0 = -44, x1 = 44, z0 = -74, z1 = -40, y = 6, h = 32, deep = 10, floor = COURT, wall = WALL, trim = trim,
		cut = { nw = 14, ne = 16 }, S = false, W = { { -60, -46, 14 } } })
	K:box("CourtFloor", COURT, V(46, 0.3, 74), CF(0, 0, 5))
	K:patches(COURT, -22, 22, -26, 42, 0.12, 7)
	K:steps(BONE, 0, -28.5, 0, 34, 6, 5, 2.3)
	-- the colonnade: two rows of great bones, a few brought down
	for k = 0, 4 do
		for _, s in { -1, 1 } do
			local down = (k == 2 and s == 1) or (k == 3 and s == -1)
			K:pillar(BONE, 28 * s, 0, -30 + k * 16.5, 30, 4.2, down)
			if not down then
				K:rod("Vault", tone(BONE, 0.06), V(28 * s, 29, -30 + k * 16.5), V(14 * s, 38, -30 + k * 16.5), 1.7, soft())
			end
		end
	end
	-- the black pool, still as a floor (and it is one)
	K:cyl("PoolRim", BONE, 0.5, 21, CF(0, 0.15, -8))
	K:cyl("Pool", { Material = Enum.Material.SmoothPlastic, Color = rgb(12, 6, 10), Reflectance = 0.35 }, 0.5, 18.6, CF(0, 0.2, -8))
	K:scaled(CF(0, 6, -58), 1.15, LairRemains.BruteChieftain)
	brazier(-20, 6, -45, true) brazier(20, 6, -45, true)
	brazier(-17, 0, 40, true) brazier(38, 0, 6, true)
	K:scorch(12, 0.15, 14, 9) K:scorch(-10, 6, -44, 8)
	K:crack(CF(-10, 0.16, 12) * ANG(0, rad(28), 0), 20)
	K:crack(CF(10, 6, -47) * ANG(0, rad(-60), 0), 14, rgb(150, 24, 24))
	K:rubble(BONE, 32, 0, -10, 4, 8)
	K:rubble(ROCK, -34, 6, -66, 5, 7)
	K:banner(face(-21, 0, -26, 0, 20), 14)
	K:banner(face(21, 0, -26, 0, 20), 14)
	-- the moon, low and close over the wall behind him
	K:ball("Moon", glow(rgb(224, 52, 48)), 58, CF(34, 72, -122))
	K:ball("MoonLight", { Transparency = 1 }, 0.5, CF(8, 30, -40), soft({ CastShadow = false, Light = { rgb(255, 110, 100), 60, 1.6 } }))

	-- north-west: down a tunnel of ribs to his trophy pit
	K:ramp({ x0 = -76, x1 = -48, z0 = -60, z1 = -46, along = "x", ya = -4, yb = 6, h = 15, floor = ASH, wall = WALL, roof = ROOF })
	for k = 0, 2 do arch(CF(-54 - k * 8, 3.8 - k * 2.86, -53) * ANG(0, rad(90), 0), 13.4, 13) end
	K:room({ x0 = -112, x1 = -80, z0 = -80, z1 = -34, y = -4, h = 24, floor = ASH, wall = WALL, roof = ROOF, trim = trim,
		cut = { nw = 12 }, E = { { -60, -46, 14 } }, S = { { -104, -92, 13 } } })
	local hoard = K:hoard(face(-98, -4, -69, -88, -52), rgb(255, 90, 80))
	brazier(-84, -4, -74, true)
	for k = 0, 2 do -- shields of heroes who came before, hung up as trophies
		K:cyl("TrophyShield", { Material = Enum.Material.Wood, Color = ({ rgb(120, 50, 44), rgb(56, 74, 120), rgb(88, 92, 70) })[k + 1] }, 0.5, 4.4,
			CF(-108, 4 + (k % 2) * 3, -58 + k * 6) * ANG(0, 0, rad(90)), soft())
		K:cyl("ShieldBoss", BRASS, 0.7, 1.4, CF(-107.8, 4 + (k % 2) * 3, -58 + k * 6) * ANG(0, 0, rad(90)), soft())
	end
	-- the hole he threw the losers in
	K:room({ x0 = -110, x1 = -90, z0 = -30, z1 = -12, y = -4, h = 13, floor = tone(ASH, 0.15), wall = WALL, roof = ROOF, trim = trim, N = false })
	for k = 0, 3 do
		K:rod("OldBone", BONE, V(-107 + k * 4, -3.6, -14 - k % 2 * 3), V(-104 + k * 4, -3.5, -17 + k % 2 * 2), 0.7, soft())
	end

	-- west: a side chapel, the quiet place
	K:room({ x0 = -82, x1 = -48, z0 = -8, z1 = 36, y = 0, h = 24, floor = COURT, wall = WALL, roof = ROOF, trim = trim, cut = { sw = 10, nw = 10 }, E = false })
	arch(CF(-51, 0, 14) * ANG(0, rad(90), 0), 15.4, 13)
	K:box("Altar", BONE, V(4, 4, 9), CF(-69, 2, 14))
	K:box("AltarCloth", { Material = Enum.Material.Fabric, Color = rgb(110, 24, 32) }, V(4.2, 0.2, 5), CF(-69, 4.1, 14), soft())
	for k = 0, 4 do
		K:cyl("Candle", { Material = Enum.Material.SmoothPlastic, Color = rgb(226, 216, 190) }, 1 + (k % 3) * 0.5, 0.5, CF(-69 + (k % 2) * 0.8, 4.6 + (k % 3) * 0.25, 10.8 + k * 1.6), soft())
	end
	K:box("CandleGlow", glow(warm), V(0.4, 0.7, 0.4), CF(-69, 6.2, 14), { Light = { warm, 38, 1.7 } })
	for _, z in { 0, 28 } do K:box("Pew", OAK, V(3, 1.8, 11), CF(-60, 0.9, z)) end

	-- east: up to the ramparts, out in the moonlight
	K:ramp({ x0 = 48, x1 = 74, z0 = -30, z1 = -16, along = "x", ya = 0, yb = 9, h = 15, floor = ASH, wall = WALL, roof = ROOF })
	arch(CF(52, 1.3, -23) * ANG(0, rad(90), 0), 13.4, 13)
	K:room({ x0 = 78, x1 = 110, z0 = -52, z1 = -6, y = 9, h = 20, floor = COURT, wall = WALL, trim = trim,
		W = { { -30, -16, 14 } }, S = { { 84, 98, 14 } }, N = { { 82, 106, 20, 3.4 } }, E = { { -46, -14, 20, 3.4 } } })
	for k = 0, 3 do K:box("Merlon", tone(WALL, -0.1), V(4.2, 2.6, 3), CF(112, 13.6, -42 + k * 8)) end
	brazier(82, 9, -46, true)
	K:banner(face(106, 9, -11, 94, -28), 13)
	K:rack(face(81, 9, -36, 96, -36))
	-- south-east: the camp, with forge and smith
	K:ramp({ x0 = 84, x1 = 98, z0 = -2, z1 = 24, along = "z", ya = 9, yb = 0, h = 15, floor = ASH, wall = WALL, roof = ROOF })
	K:room({ x0 = 68, x1 = 112, z0 = 28, z1 = 74, y = 0, h = 24, floor = ASH, wall = WALL, roof = ROOF, trim = trim,
		cut = { se = 14, sw = 10 }, N = { { 84, 98, 14 } }, W = { { 28, 40, 14 } } })
	K:room({ x0 = 48, x1 = 64, z0 = 26, z1 = 40, y = 0, h = 15, floor = ASH, wall = WALL, roof = ROOF, W = false, E = false })
	K:campfire(CF(86, 0, 48), rgb(255, 170, 80), rgb(200, 60, 20))
	K:tent(CF(76, 0, 61) * ANG(0, rad(-30), 0), rgb(112, 58, 50))
	K:tent(CF(92, 0, 67) * ANG(0, rad(5), 0), rgb(78, 82, 104))
	K:lantern(face(72, 0, 45, 84, 46), warm, 34)
	K:crates(CF(108, 0, 49) * ANG(0, rad(85), 0))

	return {
		spawn = CF(0, 3, 30), portal = face(20, 0, -8, 4, 24), shrine = face(-59, 0, 14, -48, 14),
		board = face(-18, 7.6, -20, -2, 24), trophies = CF(16, 0, 38),
		stations = {
			hero = face(-19, 0, 24, 0, 22), soultree = face(19, 0, 21, 0, 18), store = face(-36.4, 0, -7, -10, 6),
			forge = face(101, 0, 57, 88, 49), smith = face(80, 0, 34, 86, 46),
		},
		air = { CF(0, 30, 0), V(84, 1, 100) },
		hoard = hoard,
		plaque = plaque(K, 6, face(12, 0.15, -25, 2, 16)),
		keeps = keepsakes(K, 6, { CF(105, 9, -47), CF(-106, -4, -21), CF(-75.5, 0, 14) }),
	}
end

return LairDesigns
