--!strict
-- LairRemains
-- The bosses, after. Each builder lays out one slain boss as the centrepiece of
-- its lair: several times larger than life, in that boss's own colours, and
-- plainly finished (toppled, pinned, its crown off). `at` is on the ground
-- where the body lies; +Z points at whoever is walking up to it.

local LairKit = require(script.Parent.LairKit)

local LairRemains = {}

local rad = math.rad
local soft, glow, tone, shade = LairKit.soft, LairKit.glow, LairKit.tone, LairKit.shade
local GOLD, IRON, OAK = LairKit.GOLD, LairKit.IRON, LairKit.OAK
local DARK = { Material = Enum.Material.SmoothPlastic, Color = Color3.fromRGB(12, 10, 14) }

local function at(cf: CFrame, x: number, y: number, z: number): Vector3
	return (cf * CFrame.new(x, y, z)).Position
end

-- a knocked-off crown: a band and its points, a few of them snapped away
local function crown(K, cf: CFrame, d: number, points: number, missing: { number })
	K:cyl("CrownBand", tone(GOLD, 0.12), d * 0.16, d, cf * CFrame.new(0, d * 0.08, 0), soft())
	K:cyl("CrownHollow", DARK, d * 0.17, d * 0.84, cf * CFrame.new(0, d * 0.085, 0), soft())
	for k = 1, points do
		if table.find(missing, k) then continue end
		local a = k / points * math.pi * 2
		K:box("CrownPoint", GOLD, Vector3.new(d * 0.13, d * 0.46, d * 0.09),
			cf * CFrame.Angles(0, a, 0) * CFrame.new(0, d * 0.34, -d * 0.45) * CFrame.Angles(rad(8), 0, 0), soft())
	end
end

-- an iron stake with a chain running up to the body
local function pin(K, cf: CFrame, x: number, z: number, to: Vector3)
	K:cyl("Stake", IRON, 3, 0.9, cf * CFrame.new(x, 1.2, z) * CFrame.Angles(rad(8), 0, rad(x > 0 and -14 or 14)))
	K:chain(at(cf, x, 2.3, z), to, 6, 0.7)
end

-- ===== the Bone Lord: a giant skeleton on its back, skull rolled free ========
function LairRemains.BoneLord(K, cf: CFrame)
	local bone = { Material = Enum.Material.Limestone, Color = Color3.fromRGB(230, 225, 200) }
	local old = tone(bone, 0.18)
	for k = 0, 8 do
		K:box("Vertebra", k % 2 == 0 and bone or old, Vector3.new(2.4, 1.7, 1.7), cf * CFrame.new(math.sin(k) * 0.25, 0.9, -9 + k * 1.9) * CFrame.Angles(0, rad((k % 3 - 1) * 9), 0))
	end
	-- the rib cage arches up off the floor; two ribs are snapped short
	for k = 0, 5 do
		local z = -6 + k * 2.1
		local w = 4.2 + math.sin(k / 5 * math.pi) * 1.8
		for _, s in { -1, 1 } do
			local a, b, c, d = at(cf, 0.8 * s, 1.2, z), at(cf, w * s, 2.4, z + 0.3), at(cf, (w + 0.3) * s, 5.6, z + 0.9), at(cf, 1.5 * s, 8, z + 1.3)
			K:rod("Rib", bone, a, b, 0.95)
			K:rod("Rib", bone, b, c, 0.85)
			if not ((k == 1 and s == 1) or (k == 4 and s == -1)) then K:rod("Rib", old, c, d, 0.7, soft()) end
		end
	end
	K:box("Sternum", old, Vector3.new(2.6, 0.8, 10), cf * CFrame.new(0.2, 8, 0.4) * CFrame.Angles(rad(2), 0, rad(6)), soft())
	K:oval("Pelvis", bone, Vector3.new(9, 3, 4.6), cf * CFrame.new(0, 1.3, -11.2), true)
	for _, s in { -1, 1 } do
		K:rod("Thigh", bone, at(cf, 2.8 * s, 1.4, -12), at(cf, 9 * s, 1, -10 + s * 2), 1.5)
		K:ball("Knee", old, 2, cf * CFrame.new(9 * s, 1, -10 + s * 2))
		K:rod("Shin", old, at(cf, 9 * s, 1, -10 + s * 2), at(cf, 15 * s, 0.8, -5 + s * 3), 1.2)
	end
	-- one arm flung out toward the way in, the hand still closing
	K:rod("UpperArm", bone, at(cf, -5.5, 3, 6), at(cf, -11, 1, 9), 1.3)
	K:ball("Elbow", old, 1.8, cf * CFrame.new(-11, 1, 9))
	K:rod("Forearm", bone, at(cf, -11, 1, 9), at(cf, -14, 0.8, 16), 1.1)
	for k = 0, 3 do
		K:rod("Finger", old, at(cf, -14, 0.8, 16), at(cf, -16.4 + k * 1.5, 0.5, 18.6 + (k % 2) * 0.7), 0.5, soft())
	end
	K:rod("UpperArm", bone, at(cf, 5.5, 3, 6), at(cf, 12, 0.8, 4), 1.3)
	K:rod("BrokenArm", old, at(cf, 14, 0.7, 8), at(cf, 17, 0.7, 1.5), 1.1)
	-- the skull, rolled onto its cheek with the jaw beside it
	local s = cf * CFrame.new(2.5, 3.2, 14.5) * CFrame.Angles(rad(10), rad(198), rad(20))
	K:oval("Skull", bone, Vector3.new(7.4, 6.8, 8.2), s, true)
	K:box("Cheekbones", bone, Vector3.new(5.6, 2.6, 3.4), s * CFrame.new(0, -1.9, -2.6), soft())
	K:box("Brow", old, Vector3.new(6, 1, 1.2), s * CFrame.new(0, 1, -3.7), soft())
	for _, x in { -1.6, 1.6 } do
		K:ball("Socket", DARK, 2.1, s * CFrame.new(x, -0.3, -3.5), soft())
	end
	K:wedge("NoseHole", DARK, Vector3.new(0.9, 1.1, 0.5), s * CFrame.new(0, -1.7, -4.2), soft())
	for k = 0, 4 do
		K:box("Tooth", old, Vector3.new(0.7, 1, 0.5), s * CFrame.new(-1.8 + k * 0.9, -3.4, -4), soft())
	end
	local jaw = cf * CFrame.new(-4, 0.8, 14) * CFrame.Angles(0, rad(150), rad(4))
	K:box("Jaw", old, Vector3.new(5, 1.3, 1.3), jaw * CFrame.new(0, 0, -2), soft())
	for _, x in { -2.2, 2.2 } do K:box("Jaw", old, Vector3.new(1, 1.5, 4), jaw * CFrame.new(x, 0.1, 0), soft()) end
	crown(K, cf * CFrame.new(9.5, 0.9, 14) * CFrame.Angles(rad(-22), 0, rad(16)), 5.6, 9, { 2, 3, 7 })
	-- the blade that ended it, driven through the ribs into the floor
	K:sword(cf * CFrame.new(1, 0.4, 1.5) * CFrame.Angles(rad(-9), rad(20), rad(7)), 17)
	pin(K, cf, -9, -3, at(cf, -5, 4.6, -2))
	pin(K, cf, 9.5, -1, at(cf, 5.6, 4.4, 2))
end

-- ===== the Lich: caught by its own cold, kneeling and split open =============
function LairRemains.Lich(K, cf: CFrame)
	local robe = { Material = Enum.Material.Fabric, Color = Color3.fromRGB(44, 86, 72) }
	local trim = { Material = Enum.Material.Fabric, Color = Color3.fromRGB(120, 200, 160) }
	local skin = { Material = Enum.Material.Limestone, Color = Color3.fromRGB(196, 216, 200) }
	local ice = { Material = Enum.Material.Ice, Color = Color3.fromRGB(158, 214, 244), Transparency = 0.3 }
	-- the whole figure leans hard to one side, held up by the ice that killed it
	local b = cf * CFrame.new(0, -1.3, 0) * CFrame.Angles(rad(6), 0, rad(-17))
	K:cyl("RobeHem", robe, 3, 15, b * CFrame.new(0, 1, 0))
	K:cyl("RobeTrim", trim, 0.5, 15.3, b * CFrame.new(0, 2.3, 0), soft())
	K:cyl("Robe", tone(robe, 0.1), 4, 11.5, b * CFrame.new(0, 4.2, 0))
	K:cyl("Robe", robe, 4.5, 8.4, b * CFrame.new(0, 8, 0))
	K:box("Chest", tone(robe, 0.15), Vector3.new(8, 6, 5), b * CFrame.new(0, 12.4, 0) * CFrame.Angles(rad(10), 0, 0))
	for k = 0, 3 do
		K:box("BareRib", skin, Vector3.new(5 - k * 0.5, 0.5, 0.6), b * CFrame.new(0, 14 - k * 1.1, 2.75 - k * 0.12) * CFrame.Angles(0, 0, rad((k % 2) * 6 - 3)), soft())
	end
	for _, s in { -1, 1 } do
		K:oval("Mantle", trim, Vector3.new(5, 3, 5), b * CFrame.new(4.4 * s, 15.4, 0.4) * CFrame.Angles(0, 0, rad(-24 * s)))
		for k = 0, 1 do
			K:box("RobeStrip", tone(trim, 0.35), Vector3.new(1.1, 8 - k * 2, 0.25), b * CFrame.new((1.6 + k * 1.8) * s, 5.6 + k, 5.4 - k * 0.6) * CFrame.Angles(rad(-20), 0, rad(3 * s)), soft())
		end
	end
	-- the head hangs forward; the light has gone out of it
	local h = b * CFrame.new(0, 17.4, 3) * CFrame.Angles(rad(34), rad(180), 0)
	K:oval("Skull", skin, Vector3.new(4.6, 5.4, 5), h)
	K:box("SkullJaw", tone(skin, 0.12), Vector3.new(3, 1.6, 2.6), h * CFrame.new(0, -2.6, -0.9), soft())
	for _, x in { -1, 1 } do K:ball("Socket", DARK, 1.4, h * CFrame.new(x, -0.2, -2.1), soft()) end
	-- one hand frozen reaching for the shattered phylactery, one trapped
	K:rod("Arm", robe, at(b, -5, 14.6, 1), at(b, -9, 9.5, 6), 2.4)
	K:rod("Forearm", skin, at(b, -9, 9.5, 6), at(b, -9.4, 5.6, 11), 0.9, soft())
	for k = 0, 3 do K:rod("Finger", skin, at(b, -9.4, 5.6, 11), at(b, -11 + k * 1.1, 3.6, 12.6 + (k % 2) * 0.6), 0.4, soft()) end
	K:rod("Arm", robe, at(b, 5, 14.6, 1), at(b, 9.5, 8, 0), 2.4)
	-- the ice: great blades of it, up through the robe
	for _, s in {
		{ 9, 7, 1, 5, 17, 5, 8, -14 }, { 12.5, 4, 5, 4, 11, 4, -14, -26 }, { -6.5, 5, -5, 5, 14, 5, -12, 18 },
		{ 5, 8, -6, 4.4, 20, 4.4, -10, -10 }, { -10, 3, 2, 3.4, 9, 3.4, 10, 26 }, { 14.5, 2.4, -2, 3, 7, 3, 0, -34 },
	} do
		K:box("IceBlade", ice, Vector3.new(s[4], s[5], s[6]), cf * CFrame.new(s[1], s[2], s[3]) * CFrame.Angles(rad(s[7]), rad(s[1] * 11), rad(s[8])))
	end
	K:cyl("IceSkin", ice, 1.2, 25, cf * CFrame.new(1, 0.1, 1), soft())
	-- the phylactery, broken on the floor before it
	local p = cf * CFrame.new(-8, 0, 15)
	K:box("PhylacteryFoot", GOLD, Vector3.new(3.4, 0.6, 3.4), p * CFrame.new(0, 0.3, 0) * CFrame.Angles(0, rad(30), 0), soft())
	for k = 0, 5 do
		local a = rad(k * 60 + 10)
		K:box("PhylacteryShard", { Material = Enum.Material.Glass, Color = Color3.fromRGB(120, 200, 160), Transparency = 0.2 },
			Vector3.new(0.3, 2.4 - (k % 3) * 0.6, 1.4), p * CFrame.new(math.cos(a) * 1.7, 1, math.sin(a) * 1.7) * CFrame.Angles(rad(22), -a, rad(18)), soft())
	end
	K:ball("PhylacteryEmber", glow(Color3.fromRGB(110, 190, 150)), 0.9, p * CFrame.new(0, 0.9, 0), { Transparency = 0.3, Light = { Color3.fromRGB(120, 220, 170), 18, 1.2 } })
	crown(K, cf * CFrame.new(6, 0.6, 14) * CFrame.Angles(rad(14), 0, rad(-20)), 4.6, 8, { 1, 5 })
	-- three heroes' spears went in before the cold did
	K:spear(b * CFrame.new(2, 10, 2) * CFrame.Angles(rad(48), 0, rad(-20)), 13, LairKit.HERO_CLOTH)
	K:spear(b * CFrame.new(-2.5, 7, 3) * CFrame.Angles(rad(62), 0, rad(16)), 12)
	K:spear(b * CFrame.new(1, 12.5, -2) * CFrame.Angles(rad(-46), 0, rad(8)), 13)
end

-- ===== the Nightmare: a horned carcass going cold on the obsidian ============
function LairRemains.Nightmare(K, cf: CFrame)
	local hide = { Material = Enum.Material.Basalt, Color = Color3.fromRGB(74, 44, 104) }
	local horn = { Material = Enum.Material.Slate, Color = Color3.fromRGB(44, 40, 40) }
	local web = { Material = Enum.Material.Fabric, Color = Color3.fromRGB(88, 52, 118), Transparency = 0.08 }
	local ember = Color3.fromRGB(255, 104, 44)
	K:oval("Body", hide, Vector3.new(21, 12, 17), cf * CFrame.new(0, 3.6, -5) * CFrame.Angles(0, 0, rad(5)), true)
	K:oval("Haunch", tone(hide, 0.15), Vector3.new(15, 9, 13), cf * CFrame.new(2, 2.8, -14), true)
	K:oval("Shoulders", tone(hide, -0.05), Vector3.new(18, 9.5, 10), cf * CFrame.new(-0.5, 4, 3), true)
	K:oval("Neck", hide, Vector3.new(8, 6.6, 10), cf * CFrame.new(-1, 3, 9) * CFrame.Angles(rad(12), 0, 0), true)
	-- the spine stands up in blades
	for k = 0, 6 do
		K:wedge("SpineBlade", horn, Vector3.new(0.9, 3.8 - math.abs(k - 3) * 0.5, 3), cf * CFrame.new((k % 2) * 0.6, 9.4 - math.abs(k - 2.5) * 0.9, 4 - k * 3), soft())
	end
	-- the last of its fire showing through the hide
	for _, c in { { -5, 8, 0, 7, 24, 40 }, { 4, 8.6, -5, 8, -30, -28 }, { -3, 9.2, -8, 6, 60, 14 }, { 7, 6.4, 1, 5, 10, -52 }, { -7.4, 6.4, -7, 5, -20, 50 } } do
		K:box("EmberCrack", glow(ember), Vector3.new(0.5, 0.4, c[4]), cf * CFrame.new(c[1], c[2], c[3]) * CFrame.Angles(0, rad(c[5]), rad(c[6])), { Transparency = 0.15 })
	end
	-- head: a long wedge of a skull, chin on the floor, jaw broken open
	local h = cf * CFrame.new(-2, 2.9, 16) * CFrame.Angles(rad(4), rad(188), rad(-9))
	K:box("Head", hide, Vector3.new(7, 5, 6), h * CFrame.new(0, 0.4, 0))
	K:wedge("Snout", tone(hide, 0.1), Vector3.new(5.6, 3.6, 6), h * CFrame.new(0, 0, -5.6))
	K:box("Jaw", tone(hide, 0.25), Vector3.new(4.8, 1.1, 7), h * CFrame.new(1, -2.3, -4.6) * CFrame.Angles(rad(-5), rad(-12), 0), soft())
	for k = 0, 5 do
		K:wedge("Fang", { Material = Enum.Material.Limestone, Color = Color3.fromRGB(214, 200, 180) }, Vector3.new(0.5, 1.5, 0.6),
			h * CFrame.new(k % 2 == 0 and -2.5 or 2.5, -2, -3.6 - math.floor(k / 2) * 1.9) * CFrame.Angles(rad(180), 0, 0), soft())
	end
	for _, x in { -2.2, 2.2 } do
		K:oval("DeadEye", { Material = Enum.Material.Glass, Color = Color3.fromRGB(120, 112, 120) }, Vector3.new(1.6, 1, 1.4), h * CFrame.new(x, 1.8, -3) * CFrame.Angles(rad(-20), 0, 0))
		local s = x > 0 and 1 or -1
		-- horns sweep back in three lengths; one is snapped
		K:rod("Horn", horn, at(h, 2.6 * s, 2.6, 1), at(h, 6 * s, 5.4, 2), 2)
		K:rod("Horn", horn, at(h, 6 * s, 5.4, 2), at(h, 8.4 * s, 9, 0.4), 1.5, soft())
		if s < 0 then K:rod("Horn", tone(horn, -0.15), at(h, 8.4 * s, 9, 0.4), at(h, 8.2 * s, 12.6, -2.6), 0.9, soft()) end
	end
	K:rod("SnappedHorn", tone(horn, -0.15), at(cf, -10, 0.6, 20), at(cf, -13.4, 0.6, 17.4), 0.9, soft())
	-- wings: spars with torn hide between, one crumpled, one still half raised
	for _, s in { -1, 1 } do
		local root = at(cf, 7 * s, 7, 0)
		local tips = { at(cf, 25 * s, 1, 8), at(cf, 27 * s, 0.8, -3), at(cf, 22 * s, 0.8, -13) }
		local elbow = s < 0 and at(cf, -15, 17, -4) or at(cf, 14, 7, -1)
		K:rod("WingArm", horn, root, elbow, 1.5, soft())
		for k, tip in tips do
			K:rod("WingSpar", horn, elbow, tip, 0.8, soft())
			local mid = (elbow + tip) / 2
			K:box("WingHide", tone(web, k * 0.07), Vector3.new(7.4 - k * 0.7, 0.2, (tip - elbow).Magnitude * 0.86),
				CFrame.lookAt(mid, tip) * CFrame.new((k == 3 and 1.6 or -1.6) * s, -0.4, 0) * CFrame.Angles(0, rad(4 * s), rad(12 * s)), soft())
		end
	end
	-- forelegs stretched out, claws dug into the stone
	for _, s in { -1, 1 } do
		K:rod("Foreleg", hide, at(cf, 7.4 * s, 3, 5), at(cf, 11 * s, 1.4, 12), 3)
		K:rod("Foreleg", tone(hide, 0.12), at(cf, 11 * s, 1.4, 12), at(cf, 9.4 * s, 0.9, 18), 2.1)
		for k = -1, 1 do
			K:rod("Claw", horn, at(cf, 9.4 * s + k * 0.8, 0.9, 18), at(cf, 9.4 * s + k * 1.5, 0.2, 20.6), 0.6, soft())
		end
	end
	for k, t in { { 6, -20, 10, -25 }, { -2, -20, -7, -26 }, { 10, -25, 17, -25 } } do
		K:rod("Tail", tone(hide, k * 0.06), at(cf, t[1], 1.4 - k * 0.2, t[2]), at(cf, t[3], 0.8, t[4]), 2.2 - k * 0.4, soft())
	end
	crown(K, cf * CFrame.new(6.5, 0.8, 21.5) * CFrame.Angles(rad(-18), 0, rad(-14)), 5.4, 9, { 4, 5, 8 })
	K:sword(h * CFrame.new(0.4, -1.4, -0.6) * CFrame.Angles(rad(12), rad(90), rad(6)), 15)
	K:spear(cf * CFrame.new(5, 7.4, -3) * CFrame.Angles(rad(20), 0, rad(-28)), 12, LairKit.HERO_CLOTH)
	K:spear(cf * CFrame.new(-6, 7, -8) * CFrame.Angles(rad(-14), 0, rad(30)), 12)
	pin(K, cf, 15, 6, at(cf, 7, 6.8, 2))
	pin(K, cf, -15, 4, at(cf, -7, 6.8, 1))
	pin(K, cf, 12, -19, at(cf, 6, 5.4, -14))
end

-- ===== the Stone Titan: sat down in the flood and never got up ===============
function LairRemains.Titan(K, cf: CFrame)
	local rock = { Material = Enum.Material.Rock, Color = Color3.fromRGB(130, 130, 140) }
	local seam = { Material = Enum.Material.Slate, Color = Color3.fromRGB(92, 94, 104) }
	local moss = { Material = Enum.Material.Grass, Color = Color3.fromRGB(72, 104, 62) }
	local teal = Color3.fromRGB(110, 255, 220)
	local b = cf * CFrame.Angles(rad(-14), rad(8), rad(9))
	K:box("Hips", seam, Vector3.new(16, 8, 12), b * CFrame.new(0, 2, 0))
	K:box("Belly", rock, Vector3.new(17, 7, 13), b * CFrame.new(0, 8.6, 0) * CFrame.Angles(0, rad(7), 0))
	K:box("Chest", rock, Vector3.new(23, 10, 14), b * CFrame.new(0, 16, -0.6) * CFrame.Angles(0, rad(-5), 0))
	K:box("ChestPlate", tone(rock, -0.08), Vector3.new(8, 8, 2.4), b * CFrame.new(-7, 16.4, 6.6) * CFrame.Angles(0, rad(8), rad(5)))
	K:box("ChestPlate", tone(rock, 0.1), Vector3.new(7, 7, 2.2), b * CFrame.new(7.4, 15.4, 6.4) * CFrame.Angles(0, rad(-9), rad(-8)))
	-- the hollow where its heart burned
	K:cyl("HeartHollow", DARK, 1, 6.4, b * CFrame.new(0, 15.6, 6.4) * CFrame.Angles(rad(90), 0, 0), soft())
	for k = 0, 4 do
		local a = rad(k * 72)
		K:box("HeartShard", { Material = Enum.Material.Glass, Color = Color3.fromRGB(70, 140, 130) }, Vector3.new(0.9, 2.6, 0.7),
			b * CFrame.new(math.cos(a) * 1.7, 15.6 + math.sin(a) * 1.7, 7) * CFrame.Angles(0, 0, a - rad(90)), soft())
	end
	K:ball("HeartEmber", glow(teal), 0.9, b * CFrame.new(0, 15.6, 7.2), { Transparency = 0.25, Light = { teal, 26, 1.4 } })
	-- shoulders; the left arm gone, the right braced in the water
	K:box("Shoulder", tone(rock, 0.06), Vector3.new(10, 9, 10), b * CFrame.new(15, 18.6, 0) * CFrame.Angles(rad(10), rad(14), rad(-12)))
	K:box("Shoulder", tone(rock, 0.14), Vector3.new(8, 7, 9), b * CFrame.new(-14.4, 18, 0) * CFrame.Angles(rad(-12), rad(8), rad(24)))
	K:rod("UpperArm", seam, at(cf, 16, 15, 1), at(cf, 20, 8, 6), 6)
	K:box("Forearm", rock, Vector3.new(8, 13, 8), cf * CFrame.new(20.6, 3.4, 9) * CFrame.Angles(rad(-20), rad(12), rad(6)))
	for k = 0, 3 do
		K:box("Finger", tone(rock, 0.05 * k), Vector3.new(1.8, 1.8, 5), cf * CFrame.new(17.6 + k * 2.1, 0.4, 14.6 + (k % 2) * 0.6) * CFrame.Angles(rad(12), rad(-8 + k * 5), 0))
	end
	-- the lost arm: a fist standing up out of the water by itself
	local f = cf * CFrame.new(-19, 0, 10) * CFrame.Angles(rad(8), rad(30), rad(-14))
	K:cyl("LostWrist", seam, 8, 5, f * CFrame.new(0, 2, 0))
	K:box("LostPalm", rock, Vector3.new(7, 6, 4.4), f * CFrame.new(0, 8.4, 0))
	for k = 0, 3 do
		K:box("LostFinger", tone(rock, 0.06 * (k % 2)), Vector3.new(1.5, 4.6 - (k % 3) * 0.7, 1.7), f * CFrame.new(-2.7 + k * 1.8, 12.8, 0.9) * CFrame.Angles(rad(24 + k * 5), 0, 0), soft())
	end
	-- legs, knees above the water
	for _, s in { -1, 1 } do
		K:box("Knee", tone(rock, s * 0.05), Vector3.new(8, 8, 9), cf * CFrame.new(7 * s, 1.6, 10) * CFrame.Angles(rad(28), rad(9 * s), rad(5 * s)))
		K:box("Foot", seam, Vector3.new(7, 4, 9), cf * CFrame.new(8.4 * s, -0.4, 19) * CFrame.Angles(rad(-8), rad(14 * s), 0))
	end
	-- the head, down off its neck and looking at the door
	local h = cf * CFrame.new(-6.5, 2.8, 25) * CFrame.Angles(rad(8), rad(164), rad(-19))
	K:box("Head", rock, Vector3.new(8.6, 7.6, 7.6), h)
	K:box("Brow", tone(rock, 0.14), Vector3.new(9.4, 1.9, 2.4), h * CFrame.new(0, 1.4, -3.5))
	K:box("Chin", seam, Vector3.new(6.4, 2.2, 2.4), h * CFrame.new(0, -3, -3.2))
	for _, x in { -2.2, 2.2 } do K:box("EyeSlit", DARK, Vector3.new(2.2, 0.8, 0.5), h * CFrame.new(x, -0.1, -3.75), soft()) end
	K:crack(h * CFrame.new(2.6, 3.9, 0) * CFrame.Angles(0, rad(20), 0), 7)
	for k = 0, 3 do
		K:wedge("StoneCrown", GOLD, Vector3.new(1.2, 3 - (k % 2) * 1.2, 1.2), h * CFrame.new(-3.1 + k * 2, 5, -1.6), soft())
	end
	-- the grove has started on it already
	K:oval("Moss", moss, Vector3.new(16, 1.6, 10), b * CFrame.new(-2, 21.2, -1))
	K:oval("Moss", moss, Vector3.new(8, 1.4, 8), b * CFrame.new(15, 23.2, 0) * CFrame.Angles(rad(10), 0, rad(-12)))
	K:oval("Moss", moss, Vector3.new(6, 1, 5), h * CFrame.new(-1, 3.9, 1))
	for k, m in { { -5, 22, 0, 3.4 }, { -1.6, 22, -2, 2.2 }, { 2.4, 22, 1, 2.8 }, { 14, 24, 1, 2.4 }, { 16.6, 23.6, -1, 1.8 } } do
		K:cyl("ShroomStalk", { Material = Enum.Material.SmoothPlastic, Color = Color3.fromRGB(214, 206, 186) }, m[4], m[4] * 0.25, b * CFrame.new(m[1], m[2] + m[4] / 2 - 0.4, m[3]), soft())
		K:oval("ShroomCap", glow(k % 2 == 0 and teal or Color3.fromRGB(80, 196, 180)), Vector3.new(m[4], m[4] * 0.45, m[4]), b * CFrame.new(m[1], m[2] + m[4] - 0.4, m[3])).CastShadow = false
	end
	-- the pick that found the heart, and the ropes that brought it down
	local pick = b * CFrame.new(3, 17, 8) * CFrame.Angles(rad(58), 0, rad(24))
	K:cyl("PickHaft", OAK, 11, 0.8, pick * CFrame.new(0, 5, 0), soft())
	K:wedge("PickHead", LairKit.STEEL, Vector3.new(0.9, 1.1, 4.4), pick * CFrame.new(0, 0.4, 2) * CFrame.Angles(0, rad(180), 0), soft())
	K:wedge("PickHead", LairKit.STEEL, Vector3.new(0.9, 1.1, 4.4), pick * CFrame.new(0, 0.4, -2), soft())
	K:rod("Rope", LairKit.ROPE, at(b, 12, 21, 4), at(cf, 27, -1, 20), 0.4, soft())
	K:rod("Rope", LairKit.ROPE, at(b, -11, 21, 4), at(cf, -26, -1, 22), 0.4, soft())
end

-- ===== the Archmage: face down across his own star map =======================
function LairRemains.Archmage(K, cf: CFrame)
	local robe = { Material = Enum.Material.Fabric, Color = Color3.fromRGB(86, 44, 140) }
	local lining = { Material = Enum.Material.Fabric, Color = Color3.fromRGB(170, 90, 255) }
	local skin = { Material = Enum.Material.SmoothPlastic, Color = Color3.fromRGB(176, 160, 188) }
	local violet = Color3.fromRGB(196, 140, 255)
	-- robes spread flat behind him, body toward the way in
	for _, f in { { 0, 0, -9, 13, 2.2, 14 }, { -5, 24, -9, 9, 1.6, 13 }, { 5.4, -20, -8, 9, 1.8, 13 } } do
		K:oval("RobeSpread", tone(robe, f[1] == 0 and 0 or 0.12), Vector3.new(f[4], f[5], f[6]), cf * CFrame.new(f[1], 0.5, f[3]) * CFrame.Angles(0, rad(f[2]), 0))
	end
	K:oval("RobeHem", lining, Vector3.new(19, 0.7, 5), cf * CFrame.new(0, 0.3, -14.5))
	K:oval("Hips", robe, Vector3.new(9, 5, 9), cf * CFrame.new(0, 1.7, -4), true)
	K:oval("Back", tone(robe, -0.06), Vector3.new(11, 6, 11), cf * CFrame.new(0, 2.2, 3) * CFrame.Angles(0, rad(6), 0), true)
	for _, s in { -1, 1 } do
		K:oval("Mantle", { Material = Enum.Material.Fabric, Color = Color3.fromRGB(212, 176, 96) }, Vector3.new(5.6, 2.6, 6), cf * CFrame.new(4.6 * s, 3.4, 5.4) * CFrame.Angles(0, rad(10 * s), rad(-20 * s)))
		K:box("Stole", lining, Vector3.new(1.3, 0.25, 13), cf * CFrame.new(2 * s, 4.7, -2) * CFrame.Angles(rad(-9), rad(3 * s), 0), soft())
	end
	-- hood and what's left of the face
	K:oval("Hood", tone(robe, 0.2), Vector3.new(6, 5.4, 6.4), cf * CFrame.new(-0.6, 2.4, 9.6), true)
	K:oval("Face", skin, Vector3.new(3.8, 3.2, 3), cf * CFrame.new(-1.2, 1.6, 11.8) * CFrame.Angles(0, rad(-16), 0))
	K:wedge("Beard", { Material = Enum.Material.Fabric, Color = Color3.fromRGB(206, 200, 214) }, Vector3.new(2.6, 0.7, 5), cf * CFrame.new(-2.4, 0.4, 14.6) * CFrame.Angles(0, rad(-20), 0), soft())
	-- arms thrown out, one hand short of the staff
	K:rod("Sleeve", robe, at(cf, 5, 2.6, 6), at(cf, 11, 1.4, 10), 3.2)
	K:rod("Hand", skin, at(cf, 11, 1.2, 10), at(cf, 13.6, 0.7, 12), 1.2, soft())
	K:rod("Sleeve", robe, at(cf, -5, 2.6, 6), at(cf, -12, 1.3, 5), 3.2)
	for k = 0, 3 do
		K:rod("Finger", skin, at(cf, 13.6, 0.7, 12), at(cf, 15 + k * 0.4, 0.4, 14.4 - k * 0.9), 0.45, soft())
		K:rod("Finger", skin, at(cf, -12, 0.9, 5), at(cf, -14.8, 0.4, 6.4 - k), 0.45, soft())
	end
	-- the staff, in two pieces
	K:rod("Staff", LairKit.BRASS, at(cf, 14, 0.6, 17), at(cf, 22, 0.6, 9), 0.9)
	K:rod("Staff", LairKit.BRASS, at(cf, 9, 0.6, 21), at(cf, 1, 0.6, 24), 0.9)
	-- the orb he looked through: half a shell still standing, the rest adrift
	local o = cf * CFrame.new(-13, 0, 17)
	K:cyl("OrbCradle", LairKit.BRASS, 1.2, 6, o * CFrame.new(0, 0.6, 0))
	for k = 0, 4 do
		local a = rad(k * 44 + 150)
		K:box("OrbShell", { Material = Enum.Material.Glass, Color = violet, Transparency = 0.25 }, Vector3.new(0.4, 5.4 - (k % 2) * 1.6, 2.9),
			o * CFrame.Angles(0, -a, 0) * CFrame.new(3, 3.4, 0) * CFrame.Angles(0, 0, rad(-14)), soft())
	end
	K:ball("OrbEmber", glow(violet), 1.2, o * CFrame.new(0, 3, 0), { Transparency = 0.2, Light = { violet, 32, 1.8 } })
	for k = 0, 7 do
		local a = rad(k * 45 + 12)
		K:box("OrbShard", { Material = Enum.Material.Glass, Color = shade(violet, (k % 3) * 0.12), Transparency = 0.15 }, Vector3.new(0.35, 1.8 - (k % 3) * 0.4, 1.1),
			o * CFrame.new(math.cos(a) * (4.6 + k % 3), 4 + (k % 4) * 1.7, math.sin(a) * (4.6 + k % 3)) * CFrame.Angles(a, a * 2, a * 3), soft())
	end
	crown(K, cf * CFrame.new(2.4, 0.5, 17.4) * CFrame.Angles(rad(10), 0, rad(8)), 4.4, 8, { 2, 6 })
	K:sword(cf * CFrame.new(0.6, 1, 2.4) * CFrame.Angles(rad(-12), rad(35), rad(-8)), 15)
	K:spear(cf * CFrame.new(-2, 3.4, -3) * CFrame.Angles(rad(-24), 0, rad(18)), 12, LairKit.HERO_CLOTH)
	pin(K, cf, 10, -4, at(cf, 4.4, 3.4, -2))
	pin(K, cf, -10, -2, at(cf, -4.6, 3.6, 0))
end

-- ===== the Brute Chieftain: dead in a throne that was never his ==============
function LairRemains.BruteChieftain(K, cf: CFrame)
	local hide = { Material = Enum.Material.Sand, Color = Color3.fromRGB(142, 66, 54) }
	local fur = { Material = Enum.Material.Fabric, Color = Color3.fromRGB(74, 50, 38) }
	local horn = { Material = Enum.Material.Slate, Color = Color3.fromRGB(40, 36, 34) }
	local bone = { Material = Enum.Material.Limestone, Color = Color3.fromRGB(222, 212, 190) }
	-- the throne: black stone and somebody else's bones
	local black = { Material = Enum.Material.Basalt, Color = Color3.fromRGB(34, 28, 32) }
	K:box("ThroneBase", black, Vector3.new(20, 1.2, 14), cf * CFrame.new(0, 0.6, -5))
	K:box("ThroneSeat", black, Vector3.new(14, 4.4, 8), cf * CFrame.new(0, 3.2, -6))
	K:box("ThroneBack", black, Vector3.new(14, 22, 2.4), cf * CFrame.new(0, 12, -10.6) * CFrame.Angles(rad(4), 0, 0))
	for _, s in { -1, 1 } do
		K:box("ThroneArm", black, Vector3.new(2, 3.4, 8), cf * CFrame.new(7.8 * s, 6, -6))
		for k = 0, 3 do
			K:rod("ThroneRib", tone(bone, 0.05 * k), at(cf, (6 + k * 0.6) * s, 6 + k * 5, -10.4), at(cf, (12 + k * 1.2) * s, 13 + k * 5.4, -8.6), 1.1 - k * 0.12, soft())
		end
		K:oval("ThroneSkull", bone, Vector3.new(2.8, 2.8, 3), cf * CFrame.new(7.8 * s, 9, -3.4))
	end
	-- he slid down in it and tipped to one side
	local b = cf * CFrame.new(0, 0, -3) * CFrame.Angles(rad(-9), 0, rad(-11))
	K:oval("Belly", hide, Vector3.new(13, 11, 11), b * CFrame.new(0, 9, 0), true)
	K:oval("Chest", tone(hide, 0.05), Vector3.new(14.5, 10, 10), b * CFrame.new(0, 14.6, -1), true)
	K:cyl("Belt", { Material = Enum.Material.Leather, Color = Color3.fromRGB(70, 44, 30) }, 1.6, 12, b * CFrame.new(0, 5.8, 0), soft())
	K:cyl("BeltPlate", LairKit.BRASS, 0.6, 3.2, b * CFrame.new(0, 5.8, 6) * CFrame.Angles(rad(90), 0, 0), soft())
	K:oval("FurMantle", fur, Vector3.new(17, 5, 11), b * CFrame.new(0, 18.4, -1.6))
	for _, s in { -1, 1 } do
		K:rod("Thigh", hide, at(cf, 3.6 * s, 5, 0), at(cf, 6.6 * s, 4.6, 7.4), 4.4)
		K:rod("Shin", tone(hide, 0.1), at(cf, 6.6 * s, 4.6, 7.4), at(cf, 7.8 * s, 1, 10.4), 3.4)
		K:box("Boot", fur, Vector3.new(4, 2.4, 6), cf * CFrame.new(8 * s, 1.2, 11.6) * CFrame.Angles(0, rad(-12 * s), 0))
	end
	-- one arm over the side with the knuckles on the floor, one across his belly
	K:rod("Arm", hide, at(b, 7, 16.4, 0), at(cf, 13, 8, 1), 4)
	K:rod("Arm", tone(hide, 0.08), at(cf, 13, 8, 1), at(cf, 13.6, 2.2, 5), 3.4)
	K:oval("Fist", hide, Vector3.new(4.4, 3, 4.6), cf * CFrame.new(13.8, 1.5, 6.4))
	K:rod("Arm", hide, at(b, -7, 16.4, 0), at(b, -9, 9.6, 4.6), 4)
	K:rod("Arm", tone(hide, 0.08), at(b, -9, 9.6, 4.6), at(b, -1.6, 8, 6.6), 3.2, soft())
	-- the head on his shoulder, horns, tusks, and the mine cart he wore for a crown
	local h = b * CFrame.new(2.6, 20.2, 2.4) * CFrame.Angles(rad(24), rad(172), rad(26))
	K:oval("Head", hide, Vector3.new(6.4, 6, 6.4), h, true)
	K:box("Jaw", tone(hide, 0.14), Vector3.new(5, 2, 3.4), h * CFrame.new(0, -2.3, -1.9), soft())
	for _, s in { -1, 1 } do
		K:wedge("Tusk", bone, Vector3.new(0.7, 2.2, 0.8), h * CFrame.new(1.8 * s, -0.7, -3.5), soft())
		K:box("ShutEye", DARK, Vector3.new(1.3, 0.25, 0.4), h * CFrame.new(1.4 * s, 0.7, -3) * CFrame.Angles(0, 0, rad(-12 * s)), soft())
		K:rod("Horn", horn, at(h, 2.8 * s, 1.6, 0), at(h, 6 * s, 3, -0.6), 1.5, soft())
		K:rod("Horn", horn, at(h, 6 * s, 3, -0.6), at(h, 7 * s, 6.2, -1.6), 0.9, soft())
	end
	local cart = h * CFrame.new(0.4, 4.4, 0.4) * CFrame.Angles(rad(188), 0, rad(10))
	K:box("CartCrown", { Material = Enum.Material.CorrodedMetal, Color = Color3.fromRGB(120, 86, 62) }, Vector3.new(6.4, 3.4, 5), cart, soft())
	K:box("CartRim", IRON, Vector3.new(6.9, 0.5, 5.5), cart * CFrame.new(0, 1.7, 0), soft())
	for k = 0, 3 do
		K:cyl("CartWheel", IRON, 0.4, 1.8, cart * CFrame.new(k % 2 == 0 and -2 or 2, -2.2, k < 2 and -2.6 or 2.6) * CFrame.Angles(rad(90), 0, 0), soft())
	end
	-- what it took: spears, a sword, and chains to be sure of it
	K:spear(b * CFrame.new(-3, 13, 4) * CFrame.Angles(rad(66), 0, rad(18)), 14, LairKit.HERO_CLOTH)
	K:spear(b * CFrame.new(3.4, 10.6, 5) * CFrame.Angles(rad(72), 0, rad(-14)), 13)
	K:spear(b * CFrame.new(-1, 8.4, 5.4) * CFrame.Angles(rad(58), 0, rad(4)), 13)
	K:sword(b * CFrame.new(0.6, 14.4, 2) * CFrame.Angles(rad(78), rad(20), 0), 11)
	K:chain(at(cf, -9, 9, -4), at(cf, 9, 12.6, 2.6), 9, 0.9)
	K:chain(at(cf, -9, 7, -2), at(cf, 9.4, 7.4, 2.8), 9, 0.9)
	-- his club, broken over someone's shield
	local club = cf * CFrame.new(-15, 1.4, 9) * CFrame.Angles(0, rad(-32), rad(4))
	K:box("Club", OAK, Vector3.new(9, 2.6, 2.6), club, { Shape = Enum.PartType.Cylinder })
	K:cyl("ClubHoop", IRON, 0.7, 3, club * CFrame.new(-3, 0, 0) * CFrame.Angles(0, 0, rad(90)), soft())
	K:cyl("ClubHoop", IRON, 0.7, 3, club * CFrame.new(-0.6, 0, 0) * CFrame.Angles(0, 0, rad(90)), soft())
	K:rod("ClubHaft", tone(OAK, 0.2), at(cf, -9, 0.5, 14), at(cf, -14, 0.5, 15.6), 1, soft())
end

return LairRemains
