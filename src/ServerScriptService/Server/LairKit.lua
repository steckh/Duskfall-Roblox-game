--!strict
-- LairKit
-- The building kit behind the six boss lairs (LairDesigns): rooms, ramps and
-- the props the heroes and the fight left behind. A lair is drawn on a plan in
-- its own coordinates (x east, z south, the spawn looking north along -Z), and
-- the kit places everything relative to the lair's origin.
--
-- Rooms are plain rectangles with 4-stud walls OUTSIDE the rectangle, so two
-- rooms 4 studs apart share one wall and nothing overlaps. What makes them read
-- as caves and halls is the trim: a function called for every solid stretch of
-- wall, which leans boulders, spires or pilasters against it.

local CollectionService = game:GetService("CollectionService")

local LairKit = {}

local Kit = {}
Kit.__index = Kit

export type Style = { [string]: any }

local WALL = 4 -- wall thickness
local rad = math.rad

LairKit.GOLD = { Material = Enum.Material.Metal, Color = Color3.fromRGB(226, 178, 74) }
LairKit.BRASS = { Material = Enum.Material.Metal, Color = Color3.fromRGB(190, 150, 80) }
LairKit.IRON = { Material = Enum.Material.Metal, Color = Color3.fromRGB(62, 62, 70) }
LairKit.STEEL = { Material = Enum.Material.Metal, Color = Color3.fromRGB(156, 160, 172) }
LairKit.OAK = { Material = Enum.Material.Wood, Color = Color3.fromRGB(96, 66, 42) }
LairKit.PLANK = { Material = Enum.Material.WoodPlanks, Color = Color3.fromRGB(116, 82, 52) }
LairKit.ROPE = { Material = Enum.Material.Fabric, Color = Color3.fromRGB(150, 126, 88) }
LairKit.SOOT = { Material = Enum.Material.Slate, Color = Color3.fromRGB(20, 17, 18) }
-- the heroes' own colours: every lair they hold flies the same banner
LairKit.HERO_CLOTH = Color3.fromRGB(46, 62, 118)

local GOLD, BRASS, IRON, STEEL, OAK, PLANK, ROPE, SOOT =
	LairKit.GOLD, LairKit.BRASS, LairKit.IRON, LairKit.STEEL, LairKit.OAK, LairKit.PLANK, LairKit.ROPE, LairKit.SOOT

-- decor the hero walks through
local function soft(extra)
	local t: Style = { CanCollide = false }
	if extra then for k, v in extra do t[k] = v end end
	return t
end
LairKit.soft = soft

local function glow(color: Color3): Style
	return { Material = Enum.Material.Neon, Color = color, CanCollide = false, CastShadow = false }
end
LairKit.glow = glow

local function shade(c: Color3, k: number): Color3
	return k >= 0 and c:Lerp(Color3.new(0, 0, 0), k) or c:Lerp(Color3.new(1, 1, 1), -k)
end
LairKit.shade = shade

-- the same style, darker (or lighter for a negative k)
local function tone(style: Style, k: number): Style
	local t = table.clone(style)
	t.Color = shade(style.Color, k)
	return t
end
LairKit.tone = tone

function LairKit.new(model: Model, origin: CFrame, seed: number)
	return setmetatable({ m = model, o = origin, seed = seed, k = 1 }, Kit)
end

-- a number in [a, b]; seeded, so a lair looks the same on every server
function Kit:rnd(a: number, b: number): number
	self.seed = (self.seed * 16807) % 2147483647
	return a + (b - a) * (self.seed / 2147483647)
end

-- run a builder in a frame of its own, `k` times its drawn size
function Kit:scaled(cf: CFrame, k: number, build: (any, CFrame) -> ())
	local o, was = self.o, self.k
	self.o, self.k = o * cf, k
	build(self, CFrame.identity)
	self.o, self.k = o, was
end

-- ===== parts =================================================================

-- extra.Light = { color, range, brightness }, extra.Fire = { color, second, size },
-- extra.Class = another part class, extra.Oval = draw it as a squashed ball
function Kit:box(name: string, style: Style, size: Vector3, cf: CFrame, extra: Style?): BasePart
	local p = Instance.new((extra and extra.Class) or "Part") :: BasePart
	p.Name = name
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	local k = self.k
	p.Size = size * k
	p.CFrame = self.o * (k == 1 and cf or cf.Rotation + cf.Position * k)
	for key, v in style do (p :: any)[key] = v end
	if extra then
		for key, v in extra do
			if key ~= "Light" and key ~= "Fire" and key ~= "Class" and key ~= "Oval" then (p :: any)[key] = v end
		end
		if extra.Light then
			local l = Instance.new("PointLight")
			l.Color = extra.Light[1]; l.Range = extra.Light[2]; l.Brightness = extra.Light[3] or 1.5
			l.Shadows = false
			l.Parent = p
		end
		if extra.Fire then
			local f = Instance.new("Fire")
			f.Color = extra.Fire[1]; f.SecondaryColor = extra.Fire[2]; f.Size = extra.Fire[3] or 5; f.Heat = 7
			f.Parent = p
		end
		if extra.Oval then
			local mesh = Instance.new("SpecialMesh")
			mesh.MeshType = Enum.MeshType.Sphere
			mesh.Parent = p
		end
	end
	p.Parent = self.m
	return p
end

-- an upright round part, `h` tall and `d` across, centred on cf
function Kit:cyl(name: string, style: Style, h: number, d: number, cf: CFrame, extra: Style?): BasePart
	local t = extra and table.clone(extra) or {}
	t.Shape = Enum.PartType.Cylinder
	return self:box(name, style, Vector3.new(h, d, d), cf * CFrame.Angles(0, 0, rad(90)), t)
end

function Kit:ball(name: string, style: Style, d: number, cf: CFrame, extra: Style?): BasePart
	local t = extra and table.clone(extra) or {}
	t.Shape = Enum.PartType.Ball
	return self:box(name, style, Vector3.new(d, d, d), cf, t)
end

-- a squashed ball. The part's own box is a poor fit to bump into, so the shape
-- is soft and a hidden core inside it does the blocking when `solid` is set.
function Kit:oval(name: string, style: Style, size: Vector3, cf: CFrame, solid: boolean?): BasePart
	if solid then
		self:box(name .. "Core", style, size * 0.7, cf, { Transparency = 1, CastShadow = false })
	end
	return self:box(name, style, size, cf, { CanCollide = false, Oval = true })
end

-- a round bar from a to b
function Kit:rod(name: string, style: Style, a: Vector3, b: Vector3, d: number, extra: Style?): BasePart
	local t = extra and table.clone(extra) or {}
	t.Shape = Enum.PartType.Cylinder
	return self:box(name, style, Vector3.new((b - a).Magnitude, d, d),
		CFrame.lookAt((a + b) / 2, b) * CFrame.Angles(0, rad(90), 0), t)
end

function Kit:wedge(name: string, style: Style, size: Vector3, cf: CFrame, extra: Style?): BasePart
	local t = extra and table.clone(extra) or {}
	t.Class = "WedgePart"
	return self:box(name, style, size, cf, t)
end

-- a spot on the ground at (x, y, z) looking at (tx, tz)
function LairKit.face(x: number, y: number, z: number, tx: number, tz: number): CFrame
	return CFrame.lookAt(Vector3.new(x, y, z), Vector3.new(tx, y, tz))
end

-- ===== rooms =================================================================

-- how far to turn so that -Z points into the room from each wall
local INWARD = { N = 180, S = 0, W = -90, E = 90 }

-- One room. r = { x0, x1, z0, z1, y, h, floor, wall, roof?, trim?, deep?,
--   N, S, W, E = nil (whole wall) | false (none) | { openings..., span = {a, b} },
--   cut = { nw, ne, sw, se } (corners walled off on the diagonal) }
-- An opening is { from, to, height, sill? }, measured along the wall; heights
-- are from the room's floor. Without a sill it is a doorway and gets a floor.
function Kit:room(r)
	local x0, x1, z0, z1, y, h = r.x0, r.x1, r.z0, r.z1, r.y, r.h
	local deep = r.deep or WALL
	if r.floor then
		self:box("Floor", r.floor, Vector3.new(x1 - x0, deep, z1 - z0), CFrame.new((x0 + x1) / 2, y - deep / 2, (z0 + z1) / 2))
	end
	if r.roof then
		-- a hair short of the outer faces, or its edge would flicker in a taller room next door
		self:box("Roof", r.roof, Vector3.new(x1 - x0 + WALL * 2 - 0.1, WALL, z1 - z0 + WALL * 2 - 0.1),
			CFrame.new((x0 + x1) / 2, y + h + WALL / 2, (z0 + z1) / 2))
	end
	local cut = r.cut or {}
	for _, side in { "N", "S", "W", "E" } do
		local spec = r[side]
		if spec == false then continue end
		local alongX = side == "N" or side == "S"
		local a = alongX and x0 - WALL or z0
		local b = alongX and x1 + WALL or z1
		if spec and spec.span then a, b = spec.span[1], spec.span[2] end
		-- where trim may stand: not behind a cut corner
		local ta = alongX and x0 + ((side == "N" and cut.nw or cut.sw) or 0) or z0 + ((side == "W" and cut.nw or cut.ne) or 0)
		local tb = alongX and x1 - ((side == "N" and cut.ne or cut.se) or 0) or z1 - ((side == "W" and cut.sw or cut.se) or 0)
		local face = side == "N" and z0 or side == "S" and z1 or side == "W" and x0 or x1
		local out = (side == "N" or side == "W") and -WALL / 2 or WALL / 2
		local turn = CFrame.Angles(0, rad(INWARD[side]), 0)
		-- a stretch of wall from p to q along it, from height lo to hi
		local function stretch(p: number, q: number, lo: number, hi: number, style: Style, name: string)
			if q - p < 0.05 or hi - lo < 0.05 then return end
			local size = alongX and Vector3.new(q - p, hi - lo, WALL) or Vector3.new(WALL, hi - lo, q - p)
			local mid, my = (p + q) / 2, y + (lo + hi) / 2
			self:box(name, style, size, alongX and CFrame.new(mid, my, face + out) or CFrame.new(face + out, my, mid))
		end
		local function solid(p: number, q: number)
			stretch(p, q, -deep, h, r.wall, "Wall")
			local s, e = math.max(p, ta), math.min(q, tb)
			if r.trim and e - s > 5 then
				local at = alongX and CFrame.new((s + e) / 2, y, face) or CFrame.new(face, y, (s + e) / 2)
				r.trim(self, at * turn, e - s, h)
			end
		end
		local from = a
		for _, op in spec or {} do
			if type(op) == "table" and type(op[3]) == "number" then
				solid(from, op[1])
				local sill = op[4] or 0
				if sill > 0 then
					stretch(op[1], op[2], -deep, sill, r.wall, "Sill")
				else
					stretch(op[1], op[2], -deep, 0, r.sill or r.floor or r.wall, "Threshold")
				end
				stretch(op[1], op[2], op[3], h, r.wall, "Lintel")
				from = op[2]
			end
		end
		solid(from, b)
	end
	-- cut corners
	for key, c in { nw = { x0, z0, 1, 1, -135 }, ne = { x1, z0, -1, 1, 135 }, sw = { x0, z1, 1, -1, -45 }, se = { x1, z1, -1, -1, 45 } } do
		local s = cut[key]
		if s then
			local at = CFrame.new(c[1] + c[3] * s / 2, y, c[2] + c[4] * s / 2) * CFrame.Angles(0, rad(c[5]), 0)
			local len = s * math.sqrt(2)
			self:box("Wall", r.wall, Vector3.new(len + WALL, h + 2, WALL), at * CFrame.new(0, h / 2 - 1, WALL / 2))
			if r.trim then r.trim(self, at, len, h) end
		end
	end
end

-- A sloping passage. ya is the floor at the low-coordinate end (x0 or z0), yb at
-- the other. Walls on both long sides unless r.wall is nil; r.rail gives a low
-- parapet instead (bridges).
function Kit:ramp(r)
	local alongX = r.along == "x"
	local x0, x1, z0, z1 = r.x0, r.x1, r.z0, r.z1
	local run = alongX and x1 - x0 or z1 - z0
	local width = alongX and z1 - z0 or x1 - x0
	local rise = r.yb - r.ya
	local len = math.sqrt(run * run + rise * rise)
	local slope = math.atan2(rise, run)
	local mid = CFrame.new((x0 + x1) / 2, (r.ya + r.yb) / 2, (z0 + z1) / 2)
	local tilt = mid * (alongX and CFrame.Angles(0, 0, slope) or CFrame.Angles(-slope, 0, 0))
	local function slab(name: string, style: Style, w: number, t: number, side: number, up: number, extra: Style?)
		self:box(name, style, alongX and Vector3.new(len, t, w) or Vector3.new(w, t, len),
			tilt * (alongX and CFrame.new(0, up, side) or CFrame.new(side, up, 0)), extra)
	end
	slab("Ramp", r.floor, width, 3, 0, -1.5)
	-- cross battens so the slope reads as a way up
	if r.batten then
		for k = 1, math.floor(len / 5) do
			local d = -len / 2 + k * 5 - 2
			self:box("Batten", r.batten, alongX and Vector3.new(0.6, 0.2, width) or Vector3.new(width, 0.2, 0.6),
				tilt * (alongX and CFrame.new(d, 0.05, 0) or CFrame.new(0, 0.05, d)), soft())
		end
	end
	if r.rail then
		for _, s in { -1, 1 } do slab("Parapet", r.rail, 1.4, 6, s * (width / 2 + 0.7), 0.2) end
	end
	if not r.wall then return end
	local lo, hi = math.min(r.ya, r.yb) - WALL, math.max(r.ya, r.yb) + r.h
	for _, s in { -1, 1 } do
		local size = alongX and Vector3.new(run, hi - lo, WALL) or Vector3.new(WALL, hi - lo, run)
		local off = s * (width / 2 + WALL / 2)
		self:box("Wall", r.wall, size, CFrame.new((x0 + x1) / 2 + (alongX and 0 or off), (lo + hi) / 2, (z0 + z1) / 2 + (alongX and off or 0)))
	end
	if r.roof then
		self:box("Roof", r.roof, alongX and Vector3.new(run, WALL, width + WALL * 2) or Vector3.new(width + WALL * 2, WALL, run),
			CFrame.new((x0 + x1) / 2, hi + WALL / 2, (z0 + z1) / 2))
	end
end

-- a flight of broad steps climbing north from z (its foot) to height `rise`
function Kit:steps(style: Style, x: number, z: number, y: number, width: number, rise: number, n: number, depth: number)
	for k = 1, n do
		local top = rise * k / n
		local d = (n - k + 1) * depth
		self:box("Step", tone(style, (k % 2) * 0.08), Vector3.new(width - k * 0.08, rise / n + 0.4, d),
			CFrame.new(x, y + top - (rise / n + 0.4) / 2, z - n * depth + d / 2))
	end
end

-- ===== ground and wall dressing ==============================================

-- thin patches of another shade laid over a floor, so it isn't one flat slab
function Kit:patches(style: Style, x0: number, x1: number, z0: number, z1: number, y: number, n: number)
	for k = 1, n do
		local sx, sz = self:rnd(7, 16), self:rnd(6, 13)
		self:box("Patch", tone(style, self:rnd(-0.06, 0.16)), Vector3.new(sx, 0.1, sz),
			CFrame.new(self:rnd(x0 + 8, x1 - 8), y + 0.005 * k, self:rnd(z0 + 8, z1 - 8)) * CFrame.Angles(0, rad(self:rnd(0, 90)), 0),
			soft({ CastShadow = false }))
	end
end

-- a burn mark on the ground
function Kit:scorch(x: number, y: number, z: number, d: number)
	self:cyl("Scorch", SOOT, 0.12, d, CFrame.new(x, y + 0.05, z), soft({ CastShadow = false, Transparency = 0.15 }))
	self:cyl("Scorch", SOOT, 0.12, d * 0.5, CFrame.new(x + d * 0.42, y + 0.04, z + d * 0.2), soft({ CastShadow = false, Transparency = 0.35 }))
end

-- a jagged split in the floor, `len` long, running along the frame's Z
function Kit:crack(cf: CFrame, len: number, inner: Color3?)
	local n = 4
	for k = 0, n - 1 do
		local turn = (k % 2 == 0) and 22 or -20
		local w = 1.1 - math.abs(k - 1.5) * 0.35
		local at = cf * CFrame.new((k % 2 == 0) and 0.4 or -0.4, 0.04 + k * 0.01, -len / 2 + (k + 0.5) * len / n) * CFrame.Angles(0, rad(turn), 0)
		self:box("Crack", inner and glow(inner) or SOOT, Vector3.new(w, 0.12, len / n + 1), at, soft({ CastShadow = false }))
	end
end

-- loose stones around a point; only the big ones block the way
function Kit:rubble(style: Style, x: number, y: number, z: number, spread: number, n: number)
	for _ = 1, n do
		local s = self:rnd(0.8, 2.6)
		self:box("Rubble", tone(style, self:rnd(-0.05, 0.2)), Vector3.new(s * 1.3, s, s),
			CFrame.new(x + self:rnd(-spread, spread), y + s * 0.35, z + self:rnd(-spread, spread))
				* CFrame.Angles(self:rnd(0, 3), self:rnd(0, 3), self:rnd(0, 3)), soft())
	end
end

-- a column: whole, or snapped with its drums lying beside it. `fell` is the way
-- they rolled, in degrees from +X toward +Z, for when a doorway must stay clear.
function Kit:pillar(style: Style, x: number, y: number, z: number, h: number, d: number, broken: boolean?, fell: number?)
	self:box("PillarBase", tone(style, 0.12), Vector3.new(d * 1.5, 1.4, d * 1.5), CFrame.new(x, y + 0.7, z))
	if not broken then
		self:cyl("Pillar", style, h, d, CFrame.new(x, y + h / 2, z))
		self:box("Capital", tone(style, 0.08), Vector3.new(d * 1.6, 1.6, d * 1.6), CFrame.new(x, y + h - 0.8, z))
		return
	end
	local stump = h * self:rnd(0.16, 0.3)
	self:cyl("Pillar", style, stump, d, CFrame.new(x, y + stump / 2, z))
	self:wedge("Break", style, Vector3.new(d * 0.68, d * 0.5, d * 0.68), CFrame.new(x, y + stump + d * 0.25, z) * CFrame.Angles(0, self:rnd(0, 6), 0))
	-- the fallen drums, rolled a little way off
	local dir = self:rnd(0, 6.28)
	if fell then dir = rad(fell) end
	for k = 1, 2 do
		local r = d * (0.9 + k * 1.25)
		self:box("Drum", tone(style, 0.06 * k), Vector3.new(d * 1.05, d * 0.94, d * 0.94),
			CFrame.new(x + math.cos(dir) * r, y + d * 0.42, z + math.sin(dir) * r) * CFrame.Angles(0, -dir + self:rnd(-0.4, 0.4), 0),
			{ Shape = Enum.PartType.Cylinder })
	end
end

-- a chain from a to b, its links turned a quarter against each other
function Kit:chain(a: Vector3, b: Vector3, n: number, size: number?)
	local s = size or 0.5
	local along = CFrame.lookAt(a, b)
	local len = (b - a).Magnitude / n
	for k = 0, n - 1 do
		local sag = math.sin((k + 0.5) / n * math.pi) * (b - a).Magnitude * -0.05
		self:box("ChainLink", IRON, Vector3.new(s * (k % 2 == 0 and 1 or 0.35), s * (k % 2 == 0 and 0.35 or 1), len * 1.12),
			along * CFrame.new(0, 0, -(k + 0.5) * len) + Vector3.new(0, sag, 0), soft())
	end
end

-- ===== weapons left standing =================================================

-- a sword driven in point first: cf is where the point is, +Y runs to the hilt
function Kit:sword(cf: CFrame, len: number, grip: Color3?)
	local w = len * 0.09
	self:box("SwordBlade", STEEL, Vector3.new(w, len, w * 0.28), cf * CFrame.new(0, len / 2, 0))
	self:box("SwordGuard", BRASS, Vector3.new(w * 4.2, w * 0.7, w * 0.8), cf * CFrame.new(0, len + w * 0.3, 0), soft())
	self:cyl("SwordGrip", { Material = Enum.Material.Leather, Color = grip or Color3.fromRGB(86, 40, 34) }, len * 0.24, w * 0.7, cf * CFrame.new(0, len * 1.14, 0), soft())
	self:ball("SwordPommel", BRASS, w * 1.1, cf * CFrame.new(0, len * 1.28, 0), soft())
end

function Kit:spear(cf: CFrame, len: number, cloth: Color3?)
	self:cyl("SpearShaft", OAK, len, 0.45, cf * CFrame.new(0, len / 2, 0), soft())
	self:box("SpearCollar", STEEL, Vector3.new(0.8, 1, 0.8), cf * CFrame.new(0, 0.6, 0), soft())
	if cloth then
		self:box("SpearRag", { Material = Enum.Material.Fabric, Color = cloth }, Vector3.new(0.1, 1.6, 2.2), cf * CFrame.new(0, len * 0.8, 1.1), soft())
	end
end

-- ===== the heroes' camp ======================================================

function Kit:banner(cf: CFrame, h: number, cloth: Color3?)
	local c = cloth or LairKit.HERO_CLOTH
	self:cyl("BannerPole", OAK, h, 0.5, cf * CFrame.new(0, h / 2, 0))
	self:box("BannerBar", BRASS, Vector3.new(4.4, 0.35, 0.35), cf * CFrame.new(0, h - 0.6, -0.5), soft())
	self:box("BannerCloth", { Material = Enum.Material.Fabric, Color = c }, Vector3.new(3.8, h * 0.5, 0.15), cf * CFrame.new(0, h * 0.72 - 0.6, -0.55), soft())
	-- the sigil: a small sun over a line, the dusk the heroes are holding back
	self:cyl("BannerSun", GOLD, 0.1, 1.5, cf * CFrame.new(0, h * 0.76, -0.68) * CFrame.Angles(rad(90), 0, 0), soft())
	self:box("BannerLine", GOLD, Vector3.new(2.6, 0.28, 0.08), cf * CFrame.new(0, h * 0.76 - 1.3, -0.68), soft())
end

function Kit:tent(cf: CFrame, cloth: Color3)
	local style = { Material = Enum.Material.Fabric, Color = cloth }
	self:wedge("Tent", style, Vector3.new(9, 6.5, 5), cf * CFrame.new(0, 3.25, -2.5))
	self:wedge("Tent", tone(style, 0.12), Vector3.new(9, 6.5, 5), cf * CFrame.new(0, 3.25, 2.5) * CFrame.Angles(0, rad(180), 0))
	self:rod("TentPole", OAK, (cf * CFrame.new(-5.2, 6.5, 0)).Position, (cf * CFrame.new(5.2, 6.5, 0)).Position, 0.35, soft())
	-- the dark of the way in, and a blanket spilling out of it
	self:wedge("TentMouth", SOOT, Vector3.new(0.2, 4.4, 1.7), cf * CFrame.new(4.55, 2.2, -0.85), soft())
	self:wedge("TentMouth", SOOT, Vector3.new(0.2, 4.4, 1.7), cf * CFrame.new(4.55, 2.2, 0.85) * CFrame.Angles(0, rad(180), 0), soft())
	self:box("Blanket", tone(style, -0.25), Vector3.new(4, 0.3, 2.2), cf * CFrame.new(6, 0.16, 0) * CFrame.Angles(0, rad(8), 0), soft())
end

function Kit:crates(cf: CFrame)
	self:box("Crate", PLANK, Vector3.new(3, 3, 3), cf * CFrame.new(0, 1.5, 0))
	self:box("Crate", tone(PLANK, 0.15), Vector3.new(2.6, 2.6, 2.6), cf * CFrame.new(3, 1.3, 0.4) * CFrame.Angles(0, rad(20), 0))
	self:box("Crate", tone(PLANK, -0.08), Vector3.new(2.2, 2.2, 2.2), cf * CFrame.new(0.5, 4.1, 0.1) * CFrame.Angles(0, rad(-14), 0))
	self:box("CrateBand", IRON, Vector3.new(3.1, 0.3, 3.1), cf * CFrame.new(0, 2.3, 0), soft())
end

function Kit:barrel(x: number, y: number, z: number)
	self:cyl("Barrel", OAK, 3.2, 2.4, CFrame.new(x, y + 1.6, z))
	self:cyl("Hoop", IRON, 0.25, 2.6, CFrame.new(x, y + 0.8, z), soft())
	self:cyl("Hoop", IRON, 0.25, 2.6, CFrame.new(x, y + 2.5, z), soft())
end

-- a lantern on a post; `range` nil leaves it as a glow without a light of its own
function Kit:lantern(cf: CFrame, color: Color3, range: number?, h: number?)
	local tall = h or 8
	self:cyl("LanternPost", OAK, tall, 0.6, cf * CFrame.new(0, tall / 2, 0))
	self:box("LanternArm", OAK, Vector3.new(0.35, 0.35, 2), cf * CFrame.new(0, tall - 0.4, -0.8), soft())
	self:box("LanternCap", IRON, Vector3.new(1.4, 0.25, 1.4), cf * CFrame.new(0, tall - 0.9, -1.6), soft())
	self:box("Lantern", glow(color), Vector3.new(1, 1.4, 1), cf * CFrame.new(0, tall - 1.7, -1.6),
		range and { Light = { color, range, 1.6 } } or nil)
end

-- a lantern on a chain from the ceiling at height `top`, hanging `drop` below it
function Kit:hanging(x: number, top: number, z: number, drop: number, color: Color3, range: number?)
	self:box("LanternChain", IRON, Vector3.new(0.18, drop, 0.18), CFrame.new(x, top - drop / 2, z), soft())
	self:box("LanternCap", IRON, Vector3.new(2.2, 0.4, 2.2), CFrame.new(x, top - drop, z), soft())
	self:box("Lantern", glow(color), Vector3.new(1.5, 2, 1.5), CFrame.new(x, top - drop - 1.2, z),
		range and { Light = { color, range, 1.7 } } or nil)
end

-- a campfire with logs drawn up to it
function Kit:campfire(cf: CFrame, flame: Color3, deep: Color3)
	for k = 0, 5 do
		local a = rad(k * 60)
		self:box("FireStone", { Material = Enum.Material.Cobblestone, Color = Color3.fromRGB(92, 86, 84) }, Vector3.new(1.7, 1.1, 1.2),
			cf * CFrame.new(math.cos(a) * 2.3, 0.4, math.sin(a) * 2.3) * CFrame.Angles(0, -a + rad(90), 0), soft())
	end
	self:box("Embers", glow(flame), Vector3.new(2.4, 0.6, 2.4), cf * CFrame.new(0, 0.4, 0),
		{ Light = { flame, 40, 2.2 }, Fire = { flame, deep, 6 } })
	for _, k in { 20, 140, 260 } do
		local a = rad(k)
		self:box("Log", OAK, Vector3.new(6, 1.6, 1.6), cf * CFrame.new(math.cos(a) * 6.5, 0.8, math.sin(a) * 6.5) * CFrame.Angles(0, -a + rad(90), 0),
			{ Shape = Enum.PartType.Cylinder })
	end
end

-- a stand of racked arms
function Kit:rack(cf: CFrame)
	for _, x in { -2.4, 2.4 } do self:box("RackPost", OAK, Vector3.new(0.4, 5, 0.4), cf * CFrame.new(x, 2.5, 0)) end
	self:box("RackBar", OAK, Vector3.new(5.4, 0.4, 0.5), cf * CFrame.new(0, 4, 0), soft())
	for k = 0, 3 do
		self:box("RackArm", k % 2 == 0 and STEEL or tone(STEEL, 0.3), Vector3.new(0.35, 5.4, 0.2),
			cf * CFrame.new(-1.8 + k * 1.2, 2.7, -0.4) * CFrame.Angles(rad(-8), 0, rad((k % 2) * 4 - 2)), soft())
	end
end

-- ===== the reasons to come here ==============================================

-- The Boss's Hoard: an open chest on a drift of gold. Returns the chest.
function Kit:hoard(cf: CFrame, accent: Color3): BasePart
	local wood = { Material = Enum.Material.Wood, Color = Color3.fromRGB(104, 62, 34) }
	self:oval("GoldDrift", tone(GOLD, 0.12), Vector3.new(19, 4.4, 13), cf * CFrame.new(0, 0.2, 1.5))
	self:oval("GoldDrift", GOLD, Vector3.new(10, 7, 8), cf * CFrame.new(-5, 0.4, 3.4))
	self:oval("GoldDrift", tone(GOLD, 0.06), Vector3.new(9, 6, 8), cf * CFrame.new(6, 0.3, 3))
	local at = cf * CFrame.new(0, 1.2, 0) * CFrame.Angles(rad(-4), 0, rad(3))
	local chest = self:box("HoardChest", wood, Vector3.new(6.4, 3.4, 4), at * CFrame.new(0, 1.7, 0))
	for _, x in { -2.6, 0, 2.6 } do
		self:box("ChestBand", BRASS, Vector3.new(0.5, 3.5, 4.2), at * CFrame.new(x, 1.7, 0), soft())
	end
	self:box("ChestLock", BRASS, Vector3.new(1.2, 1.2, 0.3), at * CFrame.new(0, 2.9, -2.1), soft())
	self:box("ChestLid", wood, Vector3.new(6.5, 0.7, 4.1), at * CFrame.new(0, 5, 2.6) * CFrame.Angles(rad(-68), 0, 0), soft())
	self:box("ChestLidBand", BRASS, Vector3.new(6.6, 0.3, 4.2), at * CFrame.new(0, 5.1, 2.9) * CFrame.Angles(rad(-68), 0, 0), soft())
	self:oval("ChestGold", glow(Color3.fromRGB(255, 196, 74)), Vector3.new(5.6, 2, 3.4), at * CFrame.new(0, 3.4, 0)).CastShadow = false
	-- a lesser chest tipped on its side, and what rolled out of everything
	self:box("SmallChest", tone(wood, 0.2), Vector3.new(3.2, 2, 2.2), cf * CFrame.new(-7.4, 1.6, -1.4) * CFrame.Angles(0, rad(35), rad(28)))
	self:box("SmallBand", BRASS, Vector3.new(0.4, 2.1, 2.3), cf * CFrame.new(-7.4, 1.6, -1.4) * CFrame.Angles(0, rad(35), rad(28)), soft())
	for k = 1, 9 do
		local a = rad(200 + k * 17)
		local d = 6 + (k % 3) * 1.4
		self:cyl("Coin", GOLD, 0.16, 0.9, cf * CFrame.new(math.cos(a) * d, 0.12 + (k % 2) * 0.1, math.sin(a) * d * 0.8) * CFrame.Angles(rad((k % 3) * 9), 0, 0), soft())
	end
	for k, g in { { -3.6, 2.6, -1.4 }, { 5.2, 2.2, 0.2 }, { -5.6, 3, 1.6 }, { 3.9, 2.4, 3.4 } } do
		self:box("Gem", glow(k % 2 == 0 and accent or shade(accent, -0.35)), Vector3.new(0.8, 1.1, 0.8),
			cf * CFrame.new(g[1], g[2], g[3]) * CFrame.Angles(rad(35), rad(k * 50), rad(20)))
	end
	-- a goblet, and a crown nobody will wear again
	self:cyl("Goblet", GOLD, 1.3, 0.9, cf * CFrame.new(7.6, 1.9, -1), soft())
	self:cyl("HoardCrown", GOLD, 0.8, 1.9, cf * CFrame.new(-4.4, 3, 0.2) * CFrame.Angles(rad(16), 0, rad(12)), soft())
	self:ball("HoardLight", { Transparency = 1 }, 0.5, cf * CFrame.new(0, 7, -3), soft({ CastShadow = false, Light = { Color3.fromRGB(255, 205, 110), 30, 2 } }))
	return chest
end

-- A keepsake: a small relic turning over a flat stone. `bits` are its parts,
-- { size, offset, colour, shape?, neon? }. Returns the stone the prompt sits on.
function Kit:keepsake(cf: CFrame, bits: { any }, color: Color3): BasePart
	local stone = self:cyl("KeepsakeStone", { Material = Enum.Material.Slate, Color = Color3.fromRGB(70, 66, 76) }, 1, 2.8, cf * CFrame.new(0, 0.5, 0))
	self:cyl("KeepsakeRing", glow(color), 0.1, 2.2, cf * CFrame.new(0, 1.02, 0), { Transparency = 0.45 })
	local pivot = (self.o * cf * CFrame.new(0, 2.5, 0)).Position
	for i, b in bits do
		local p = self:box("Keepsake", b[5] and glow(b[3]) or { Material = Enum.Material.Metal, Color = b[3] }, b[1],
			cf * CFrame.new(0, 2.5, 0) * b[2], soft({ CastShadow = false, Shape = b[4] or Enum.PartType.Block }))
		-- the client turns the pieces together (Bobber)
		p:SetAttribute("BobKeep", true)
		p:SetAttribute("BobPivot", pivot)
		p:SetAttribute("BobPhase", 0)
		p:SetAttribute("BobAmp", 0.25)
		p:SetAttribute("BobSpeed", 1.6)
		p:SetAttribute("BobSpin", 0.8)
		CollectionService:AddTag(p, "Bob")
		if i == 1 then
			local e = Instance.new("ParticleEmitter")
			e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
			e.Color = ColorSequence.new(color)
			e.LightEmission = 1
			e.Size = NumberSequence.new(0.28, 0)
			e.Rate = 5
			e.Lifetime = NumberRange.new(1.2, 2.2)
			e.Speed = NumberRange.new(0.4, 1.2)
			e.SpreadAngle = Vector2.new(180, 180)
			e.Parent = p
			-- just enough light to give its corner away
			local l = Instance.new("PointLight")
			l.Color = color; l.Range = 12; l.Brightness = 1.2; l.Shadows = false
			l.Parent = p
		end
	end
	return stone
end

-- The trophy plaque: a bronze plate on a lectern, with the boss's name and how
-- it fell floating over it for anyone close. Returns the plate.
function Kit:plaque(cf: CFrame, title: string, story: string, color: Color3): BasePart
	local stone = { Material = Enum.Material.Slate, Color = Color3.fromRGB(64, 60, 70) }
	self:box("PlaqueBase", stone, Vector3.new(5, 0.8, 3), cf * CFrame.new(0, 0.4, 0))
	self:box("PlaquePost", stone, Vector3.new(3, 2.8, 1.4), cf * CFrame.new(0, 2, 0.2))
	local tilt = cf * CFrame.new(0, 3.8, 0) * CFrame.Angles(rad(38), 0, 0)
	self:box("PlaqueFrame", BRASS, Vector3.new(5, 3.2, 0.4), tilt * CFrame.new(0, 0, 0.1), soft())
	local plate = self:box("Plaque", tone(IRON, 0.25), Vector3.new(4.5, 2.7, 0.5), tilt)
	for k = 0, 2 do
		self:box("PlaqueLine", glow(shade(color, 0.15)), Vector3.new(k == 0 and 2.6 or 3.6, 0.16, 0.1), tilt * CFrame.new(0, 0.8 - k * 0.65, -0.27))
	end
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.new(0, 300, 0, 104)
	bb.StudsOffset = Vector3.new(0, 5.4, 0)
	bb.MaxDistance = 42
	bb.Adornee = plate
	bb.Parent = plate
	local function line(text: string, y: number, h: number, size: number, c: Color3, font: Enum.Font)
		local l = Instance.new("TextLabel")
		l.BackgroundTransparency = 1
		l.Position = UDim2.new(0, 0, 0, y)
		l.Size = UDim2.new(1, 0, 0, h)
		l.Font = font
		l.TextSize = size
		l.TextWrapped = true
		l.TextYAlignment = Enum.TextYAlignment.Top
		l.TextColor3 = c
		l.TextStrokeTransparency = 0.35
		l.Text = text
		l.Parent = bb
	end
	line(title, 0, 30, 26, shade(color, -0.4), Enum.Font.Fondamento)
	line(story, 32, 72, 16, Color3.fromRGB(226, 216, 200), Enum.Font.Merriweather)
	return plate
end

return LairKit
