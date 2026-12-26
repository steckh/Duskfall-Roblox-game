--!strict
-- WeaponModels
-- What every weapon looks like. build(weaponId, length) returns a Model whose
-- PrimaryPart "Root" is an invisible bar; everything else is welded to it, so
-- moving or welding Root moves the whole weapon. Heroes carry these, they lie
-- on the floor as loot and they turn in the weapon bag.
--
-- Which way they stand matches the generated gear (Assets/Gear): upright along
-- Y with the grip at the bottom, except guns and crossbows, whose barrel points
-- along -Z. Wide things (blades, axe heads) spread along X.
--
-- Shared/ArsenalLooks adds more shapes and the looks of the Arsenal's weapons,
-- Shared/LanternLooks the lanterns and Shared/ClawLooks the claws.
--
-- LOOKS has one entry per weapon: `shape` picks the builder, the rest are its
-- options. Entries with `mesh` use the family's generated model when the place
-- has it, tinted, and fall back to the parts. Every position and size below is
-- a fraction of the weapon's length.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Weapons = require(ReplicatedStorage.Shared.Weapons)
local ScytheModel = require(ReplicatedStorage.Shared.ScytheModel)

local WeaponModels = {}

local rgb = Color3.fromRGB
local v3 = Vector3.new
local rad = math.rad
local MAT = Enum.Material
local NEON = MAT.Neon

-- ===== the kit =============================================================

export type Kit = { model: Model, root: BasePart, s: number }

local function dress(p: BasePart)
	p.Anchored = false
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.CastShadow = false
end

local function newKit(length: number, along: string): Kit
	local model = Instance.new("Model")
	model.Name = "Weapon"
	local root = Instance.new("Part")
	root.Name = "Root"
	root.Size = along == "Z" and v3(0.2, 0.2, length) or v3(0.2, length, 0.2)
	root.Transparency = 1
	dress(root)
	root.CFrame = CFrame.new()
	root.Parent = model
	model.PrimaryPart = root
	return { model = model, root = root, s = length }
end

-- one part, placed and sized in fractions of the length
local function add(b: Kit, name: string, size: Vector3, color: Color3, mat: Enum.Material?, cf: CFrame, shape: Enum.PartType?): BasePart
	local s = b.s
	local p = Instance.new("Part")
	p.Name = name
	if shape then p.Shape = shape end
	p.Size = v3(math.max(size.X * s, 0.02), math.max(size.Y * s, 0.02), math.max(size.Z * s, 0.02))
	p.Color = color
	p.Material = mat or MAT.Metal
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	dress(p)
	local at = cf.Rotation + cf.Position * s
	p.CFrame = b.root.CFrame * at
	-- a fixed-offset Weld (not a WeldConstraint), so parts follow Root however
	-- it is moved, in or out of the workspace
	local w = Instance.new("Weld")
	w.Part0 = b.root
	w.Part1 = p
	w.C0 = at
	w.Parent = p
	p.Parent = b.model
	return p
end

local function rz(deg: number): CFrame
	return CFrame.Angles(0, 0, rad(deg))
end

-- a round bar from p0 to p1
local function rod(b: Kit, name: string, p0: Vector3, p1: Vector3, d: number, color: Color3, mat: Enum.Material?)
	local dir = p1 - p0
	if dir.Magnitude < 1e-4 then return end
	local x = dir.Unit
	local up = math.abs(x.Z) > 0.9 and Vector3.yAxis or Vector3.zAxis
	local y = up:Cross(x).Unit
	add(b, name, v3(dir.Magnitude, d, d), color, mat, CFrame.fromMatrix((p0 + p1) / 2, x, y, x:Cross(y)), Enum.PartType.Cylinder)
end

-- a flat bar from p0 to p1: `h` high in the plane that `normal` faces, `d` deep
local function seg(b: Kit, name: string, p0: Vector3, p1: Vector3, h: number, d: number, normal: Vector3, color: Color3, mat: Enum.Material?, off: number?)
	local dir = p1 - p0
	if dir.Magnitude < 1e-4 then return end
	local x = dir.Unit
	local y = normal:Cross(x)
	add(b, name, v3(dir.Magnitude * 1.04 + 0.006, h, d), color, mat, CFrame.fromMatrix((p0 + p1) / 2 + y * (off or 0), x, y, normal))
end

-- a point: base centred on `cf`, tip `len` up its Y axis (two wedges)
local function spike(b: Kit, cf: CFrame, w: number, len: number, t: number, color: Color3, mat: Enum.Material?)
	add(b, "Tip", v3(t, len, w / 2), color, mat, cf * CFrame.new(w / 4, len / 2, 0) * CFrame.Angles(0, rad(-90), 0), Enum.PartType.Wedge)
	add(b, "Tip", v3(t, len, w / 2), color, mat, cf * CFrame.new(-w / 4, len / 2, 0) * CFrame.Angles(0, rad(90), 0), Enum.PartType.Wedge)
end

-- half a point: straight on one side, sloping away on the other (side = 1: +X)
local function fang(b: Kit, cf: CFrame, w: number, len: number, t: number, side: number, color: Color3, mat: Enum.Material?)
	add(b, "Fang", v3(t, len, w), color, mat, cf * CFrame.new(side * w / 2, len / 2, 0) * CFrame.Angles(0, rad(-90 * side), 0), Enum.PartType.Wedge)
end

local function ball(b: Kit, name: string, at: Vector3, d: number, color: Color3, mat: Enum.Material?)
	add(b, name, v3(d, d, d), color, mat, CFrame.new(at), Enum.PartType.Ball)
end

local function diamond(b: Kit, at: Vector3, side: number, t: number, color: Color3, mat: Enum.Material?)
	add(b, "Diamond", v3(side, side, t), color, mat, CFrame.new(at) * rz(45))
end

-- points on a circle in the XY plane, degrees
local function arc(cx: number, cy: number, r: number, a0: number, a1: number, n: number): { Vector3 }
	local out = {}
	for i = 0, n do
		local a = rad(a0 + (a1 - a0) * i / n)
		table.insert(out, v3(cx + r * math.cos(a), cy + r * math.sin(a), 0))
	end
	return out
end

-- a blade along points: width w0 to w1; an edge strip on one side when `edge`
-- is given (side 1: left of travel, -1: right)
local function strip(b: Kit, pts: { Vector3 }, w0: number, w1: number, t: number, color: Color3, mat: Enum.Material?, edge: Color3?, side: number?, edgeMat: Enum.Material?)
	local n = #pts - 1
	for i = 1, n do
		local w = w0 + (w1 - w0) * (i - 0.5) / n
		seg(b, "Blade", pts[i], pts[i + 1], w, t, Vector3.zAxis, color, mat)
		if edge then
			seg(b, "Edge", pts[i], pts[i + 1], math.max(w * 0.22, 0.006), t * 0.7, Vector3.zAxis, edge, edgeMat, (side or 1) * w * 0.5)
		end
	end
end

-- the shapes a look can name that aren't in the builders below
local KIT = {
	add = add, rod = rod, seg = seg, spike = spike, fang = fang, ball = ball, diamond = diamond, arc = arc, strip = strip, rz = rz,
}
local EXTRA = require(ReplicatedStorage.Shared.ArsenalLooks)(KIT)
local LANTERNS = require(ReplicatedStorage.Shared.LanternLooks)(KIT)
local CLAWS = require(ReplicatedStorage.Shared.ClawLooks)(KIT)
local MORE = EXTRA.MORE

-- ===== colours used more than once =========================================
local IRON, STEEL, BRIGHT = rgb(72, 74, 84), rgb(150, 156, 170), rgb(214, 220, 232)
local DARK, GOLD, BRASS = rgb(38, 36, 46), rgb(232, 186, 84), rgb(178, 134, 70)
local WOOD, ASH, EBONY = rgb(98, 68, 44), rgb(148, 118, 84), rgb(44, 32, 34)
local LEATHER, RED, NAVY = rgb(62, 42, 34), rgb(122, 30, 38), rgb(38, 48, 86)
local BONE, RUST = rgb(226, 214, 186), rgb(128, 82, 58)

-- ===== builders: one per kind of weapon ====================================
local BUILD: { [string]: (Kit, any) -> () } = {}

-- swords and daggers. blade: straight | leaf | needle | curved | slab | jag |
-- flame | split | crystal | hook. guard: cross | wing | crescent | disc | none
local function hilted(b: Kit, k: any)
	local h = k.h or 0.19            -- how much of the length is handle
	local w, t = k.w or 0.11, k.t or 0.026
	local steel, edge, metal = k.steel or STEEL, k.edge or BRIGHT, k.metal or IRON
	local mat, glow = k.mat or MAT.Metal, k.glow
	local core, coreMat = glow or k.core or edge, glow and NEON or MAT.Metal
	local gy = -0.5 + h
	local y0 = gy + 0.02
	rod(b, "Grip", v3(0, -0.47, 0), v3(0, gy + 0.01, 0), k.gd or 0.048, k.grip or LEATHER, k.gripMat or MAT.Fabric)
	ball(b, "Pommel", v3(0, -0.475, 0), k.pd or 0.07, k.gem or metal, k.gem and NEON or MAT.Metal)

	local gw = k.gw or 0.28
	local guard = k.guard or "cross"
	if guard == "cross" then
		add(b, "Guard", v3(gw, 0.04, 0.06), metal, MAT.Metal, CFrame.new(0, gy, 0))
	elseif guard == "wing" or guard == "crescent" then
		local tilt = guard == "wing" and 26 or -30
		add(b, "Guard", v3(gw * 0.58, 0.045, 0.055), metal, MAT.Metal, CFrame.new(gw * 0.24, gy + tilt * 0.001, 0) * rz(tilt))
		add(b, "Guard", v3(gw * 0.58, 0.045, 0.055), metal, MAT.Metal, CFrame.new(-gw * 0.24, gy + tilt * 0.001, 0) * rz(-tilt))
	elseif guard == "disc" then
		add(b, "Guard", v3(0.026, gw * 0.55, gw * 0.55), metal, MAT.Metal, CFrame.new(0, gy, 0) * rz(90), Enum.PartType.Cylinder)
	elseif MORE.guard[guard] then
		MORE.guard[guard](b, k, { gw = gw, gy = gy, metal = metal })
	end
	if k.guardGem then ball(b, "Gem", v3(0, gy, 0), 0.075, k.guardGem, NEON) end

	local top = 0.5
	local kind = k.blade or "straight"
	if kind == "straight" then
		local tip = k.tip or 0.13
		local len = top - tip - y0
		add(b, "Blade", v3(w, len, t), steel, mat, CFrame.new(0, y0 + len / 2, 0))
		add(b, "Fuller", v3(w * 0.26, len * 0.94, t * 1.35), core, coreMat, CFrame.new(0, y0 + len * 0.47, 0))
		spike(b, CFrame.new(0, top - tip, 0), w, tip, t, edge, mat)
	elseif kind == "leaf" then
		local mid = y0 + (top - y0) * 0.38
		add(b, "Blade", v3(w * 0.72, mid - y0, t), steel, mat, CFrame.new(0, (y0 + mid) / 2, 0))
		add(b, "Blade", v3(w * 1.2, 0.3 - mid, t), steel, mat, CFrame.new(0, (mid + 0.3) / 2, 0))
		spike(b, CFrame.new(0, mid, 0) * rz(180), w * 1.2, 0.09, t, edge, mat)
		spike(b, CFrame.new(0, 0.3, 0), w * 1.2, 0.2, t, edge, mat)
		add(b, "Fuller", v3(w * 0.2, 0.3 - y0, t * 1.35), core, coreMat, CFrame.new(0, (y0 + 0.3) / 2, 0))
	elseif kind == "needle" then
		add(b, "Blade", v3(w, 0.4 - y0, w), steel, mat, CFrame.new(0, (y0 + 0.4) / 2, 0) * CFrame.Angles(0, rad(45), 0))
		spike(b, CFrame.new(0, 0.4, 0), w * 1.3, 0.1, w * 0.6, edge, mat)
		if glow then add(b, "Glow", v3(w * 0.4, 0.36 - y0, w * 1.5), glow, NEON, CFrame.new(0, (y0 + 0.36) / 2, 0)) end
	elseif kind == "curved" then
		local bend, n = k.bend or 0.1, k.n or 4
		local pts = {}
		for i = 0, n do
			local u = i / n
			table.insert(pts, v3(-bend * u * u, y0 + (0.42 - y0) * u, 0))
		end
		strip(b, pts, w, w * (k.taper or 0.82), t, steel, mat, core, -1, coreMat)
		local lean = math.deg(math.atan2(2 * bend, 0.42 - y0))
		fang(b, CFrame.new(-bend, 0.41, 0) * rz(lean) * CFrame.new(-w * 0.4, 0, 0), w * 0.82, 0.12, t, 1, edge, mat)
	elseif kind == "slab" then
		add(b, "Blade", v3(w, 0.36 - y0, t), steel, mat, CFrame.new(0, (y0 + 0.36) / 2, 0))
		fang(b, CFrame.new(-w / 2, 0.36, 0), w, 0.14, t, 1, steel, mat)
		add(b, "Edge", v3(w * 0.16, 0.36 - y0, t * 0.6), core, coreMat, CFrame.new(w * 0.56, (y0 + 0.36) / 2, 0))
		add(b, "Band", v3(w * 1.1, 0.03, t * 1.5), metal, MAT.Metal, CFrame.new(0, y0 + 0.07, 0))
		add(b, "Band", v3(w * 1.1, 0.03, t * 1.5), metal, MAT.Metal, CFrame.new(0, y0 + 0.16, 0))
	elseif kind == "jag" then
		add(b, "Spine", v3(w * 0.34, 0.42 - y0, t * 1.3), core, coreMat, CFrame.new(0, (y0 + 0.42) / 2, 0))
		for i = 1, 4 do
			local u = (i - 0.5) / 4
			diamond(b, v3(0, y0 + (0.4 - y0) * u, 0), w * (1.02 - 0.3 * u), t, steel, mat)
		end
		spike(b, CFrame.new(0, 0.38, 0), w * 0.7, 0.12, t, edge, mat)
	elseif kind == "flame" then
		local pts = { v3(0, y0, 0) }
		for i = 1, 5 do
			table.insert(pts, v3((i % 2 == 0 and -1 or 1) * w * 0.2, y0 + (0.38 - y0) * i / 5, 0))
		end
		strip(b, pts, w, w * 0.72, t, steel, mat)
		add(b, "Fuller", v3(w * 0.2, 0.36 - y0, t * 1.4), core, coreMat, CFrame.new(0, (y0 + 0.36) / 2, 0))
		spike(b, CFrame.new(w * 0.2, 0.37, 0) * rz(6), w * 0.74, 0.13, t, edge, mat)
	elseif kind == "split" then
		for _, side in { -1, 1 } do
			add(b, "Blade", v3(w * 0.34, 0.34 - y0, t), steel, mat, CFrame.new(side * w * 0.4, (y0 + 0.34) / 2, 0))
			fang(b, CFrame.new(side * w * 0.23, 0.34, 0), w * 0.34, 0.15, t, side, edge, mat)
		end
		add(b, "Core", v3(w * 0.24, 0.42 - y0, t * 0.6), core, coreMat, CFrame.new(0, (y0 + 0.42) / 2, 0))
		add(b, "Band", v3(w * 1.2, 0.025, t * 1.4), metal, MAT.Metal, CFrame.new(0, y0 + 0.2, 0))
	elseif kind == "crystal" then
		add(b, "Blade", v3(w * 0.8, 0.22 - y0, w * 0.45), steel, mat, CFrame.new(0, (y0 + 0.22) / 2, 0))
		spike(b, CFrame.new(0, 0.22, 0), w * 0.8, 0.28, w * 0.45, steel, mat)
		spike(b, CFrame.new(w * 0.35, y0 + 0.04, 0) * rz(-16), w * 0.5, 0.3, w * 0.3, edge, mat)
		spike(b, CFrame.new(-w * 0.35, y0 + 0.02, 0) * rz(18), w * 0.44, 0.22, w * 0.3, edge, mat)
		add(b, "Core", v3(w * 0.2, 0.36 - y0, w * 0.52), core, coreMat, CFrame.new(0, (y0 + 0.36) / 2, 0))
	elseif kind == "hook" then
		-- a reaping hook: up from the fist, over and down on +X
		local r = k.r or 0.2
		local cy = 0.5 - r - w / 2
		add(b, "Blade", v3(w, math.max(cy - y0, 0.02), t), steel, mat, CFrame.new(0, (y0 + cy) / 2, 0))
		strip(b, arc(r, cy, r, 180, 15, 4), w, w * 0.3, t, steel, mat, core, -1, coreMat)
	elseif MORE.blade[kind] then
		MORE.blade[kind](b, k, { w = w, t = t, y0 = y0, steel = steel, edge = edge, metal = metal, mat = mat, core = core, coreMat = coreMat })
	end
end
BUILD.sword = hilted
BUILD.dagger = function(b, k)
	k = table.clone(k)
	k.h = k.h or 0.32
	k.w = k.w or 0.15
	k.t = k.t or 0.045
	k.gd = k.gd or 0.085
	k.pd = k.pd or 0.12
	hilted(b, k)
end

-- a ring blade held by its rim, and a bent throwing blade
BUILD.chakram = function(b, k)
	local r, cy = 0.3, 0.16
	strip(b, arc(0, cy, r, -90, 270, 8), 0.085, 0.085, 0.035, k.steel, k.mat or MAT.Metal)
	for _, a in { 0, 90, 180 } do
		diamond(b, v3((r + 0.05) * math.cos(rad(a)), cy + (r + 0.05) * math.sin(rad(a)), 0), 0.11, 0.03, k.edge, k.glow and NEON or MAT.Metal)
	end
	rod(b, "Grip", v3(0, -0.47, 0), v3(0, cy - r, 0), 0.085, k.grip or LEATHER, MAT.Fabric)
	ball(b, "Gem", v3(0, cy - r, 0), 0.13, k.glow or k.edge, k.glow and NEON or MAT.Metal)
end
BUILD.boomerang = function(b, k)
	strip(b, { v3(0, -0.2, 0), v3(0.02, 0.08, 0), v3(0.12, 0.28, 0), v3(0.42, 0.42, 0) }, 0.17, 0.12, 0.045,
		k.steel, k.mat or MAT.Metal, k.edge, 1)
	rod(b, "Grip", v3(0, -0.48, 0), v3(0, -0.16, 0), 0.1, k.grip or LEATHER, MAT.Fabric)
	ball(b, "Rivet", v3(0.07, 0.19, 0), 0.09, k.metal or BRASS)
	fang(b, CFrame.new(0.42, 0.42, 0) * rz(-65) * CFrame.new(-0.06, 0, 0), 0.12, 0.1, 0.045, 1, k.edge, MAT.Metal)
end

-- head: single | double | bearded | slab | bone | molten
BUILD.axe = function(b, k)
	local steel, edge, metal = k.steel or STEEL, k.edge or BRIGHT, k.metal or IRON
	local mat = k.mat or MAT.Metal
	local em = k.glow and NEON or MAT.Metal
	if k.glow then edge = k.glow end
	rod(b, "Haft", v3(0, -0.49, 0), v3(0, 0.47, 0), k.d or 0.05, k.wood or WOOD, k.woodMat or MAT.Wood)
	rod(b, "Wrap", v3(0, -0.48, 0), v3(0, -0.28, 0), (k.d or 0.05) * 1.25, k.grip or LEATHER, MAT.Fabric)
	ball(b, "Cap", v3(0, 0.47, 0), 0.08, k.gem or metal, k.gem and NEON or MAT.Metal)
	local cy, r = 0.3, k.r or 0.27
	local head = k.head or "single"
	if head == "single" then
		add(b, "Cheek", v3(r * 0.95, 0.15, 0.05), metal, MAT.Metal, CFrame.new(r * 0.42, cy, 0))
		strip(b, arc(-0.02, cy, r, -46, 46, 4), 0.1, 0.1, 0.035, steel, mat, edge, -1, em)
		spike(b, CFrame.new(-0.02, cy, 0) * rz(90), 0.1, 0.15, 0.05, steel, mat)
	elseif head == "double" then
		add(b, "Cheek", v3(r * 1.7, 0.13, 0.05), metal, MAT.Metal, CFrame.new(0, cy, 0))
		strip(b, arc(0, cy, r, -40, 40, 2), 0.11, 0.11, 0.035, steel, mat, edge, -1, em)
		strip(b, arc(0, cy, r, 140, 220, 2), 0.11, 0.11, 0.035, steel, mat, edge, -1, em)
	elseif head == "bearded" or head == "molten" then
		add(b, "Cheek", v3(r * 0.95, 0.12, 0.055), metal, MAT.Metal, CFrame.new(r * 0.42, cy + 0.05, 0))
		strip(b, arc(-0.03, cy + 0.05, r, -72, 34, 4), 0.13, 0.1, 0.04, steel, mat, edge, -1, em)
		if head == "molten" then
			add(b, "Slag", v3(0.12, 0.13, 0.11), metal, MAT.CrackedLava, CFrame.new(-0.06, cy + 0.04, 0) * CFrame.Angles(0.4, 0.5, 0.3))
			add(b, "Slag", v3(0.09, 0.09, 0.09), steel, MAT.Basalt, CFrame.new(0.07, cy + 0.13, 0) * CFrame.Angles(0.8, 0.2, 0.6))
		else
			spike(b, CFrame.new(0, 0.44, 0), 0.07, 0.12, 0.05, steel, mat)
		end
	elseif head == "slab" then
		add(b, "Blade", v3(0.27, 0.32, 0.04), steel, mat, CFrame.new(0.15, cy, 0))
		add(b, "Edge", v3(0.035, 0.34, 0.025), edge, em, CFrame.new(0.295, cy, 0))
		fang(b, CFrame.new(0.015, cy + 0.16, 0), 0.27, 0.09, 0.04, 1, steel, mat)
		add(b, "Rune", v3(0.025, 0.2, 0.052), edge, em, CFrame.new(0.17, cy, 0) * rz(24))
		add(b, "Rune", v3(0.025, 0.12, 0.052), edge, em, CFrame.new(0.2, cy - 0.05, 0) * rz(-40))
		add(b, "Butt", v3(0.09, 0.14, 0.09), metal, MAT.Metal, CFrame.new(-0.05, cy, 0))
	elseif head == "bone" then
		-- a jaw with its teeth for an edge
		add(b, "Cheek", v3(r, 0.1, 0.07), metal, mat, CFrame.new(r * 0.42, cy, 0))
		local pts = arc(-0.02, cy, r, -52, 52, 4)
		strip(b, pts, 0.12, 0.12, 0.06, steel, mat)
		for i = 1, 5 do
			local out = (pts[i] - v3(-0.02, cy, 0)).Unit
			diamond(b, pts[i] + out * 0.065, 0.075, 0.035, edge, mat)
		end
	elseif MORE.axe[head] then
		MORE.axe[head](b, k, { steel = steel, edge = edge, metal = metal, mat = mat, em = em, r = r, cy = cy })
	end
	if k.ribbon then add(b, "Ribbon", v3(0.05, 0.16, 0.008), k.ribbon, MAT.Fabric, CFrame.new(-0.05, 0.08, 0) * rz(-14)) end
end

-- head: flanged | hammer | flail | bell | rock | keystone
BUILD.mace = function(b, k)
	local steel, metal, edge = k.steel or STEEL, k.metal or IRON, k.edge or BRIGHT
	local mat, d = k.mat or MAT.Metal, k.d or 0.055
	local head = k.head or "flanged"
	local top = head == "flail" and 0.2 or 0.44
	rod(b, "Haft", v3(0, -0.49, 0), v3(0, top, 0), d, k.wood or WOOD, k.woodMat or MAT.Wood)
	rod(b, "Wrap", v3(0, -0.48, 0), v3(0, -0.26, 0), d * 1.25, k.grip or LEATHER, MAT.Fabric)
	ball(b, "Pommel", v3(0, -0.485, 0), 0.09, metal)
	if head == "flanged" then
		rod(b, "Core", v3(0, 0.2, 0), v3(0, 0.46, 0), 0.13, metal)
		for i = 0, 3 do
			add(b, "Flange", v3(0.27, 0.2, 0.03), steel, mat, CFrame.new(0, 0.33, 0) * CFrame.Angles(0, rad(45 * i), 0))
		end
		ball(b, "Finial", v3(0, 0.47, 0), 0.08, k.gem or edge, k.gem and NEON or MAT.Metal)
	elseif head == "hammer" then
		add(b, "Head", v3(0.36, 0.19, 0.19), steel, mat, CFrame.new(0, 0.33, 0))
		for _, side in { -1, 1 } do
			add(b, "Face", v3(0.05, 0.23, 0.23), edge, k.edgeMat or MAT.Metal, CFrame.new(side * 0.19, 0.33, 0))
		end
		add(b, "Band", v3(0.08, 0.21, 0.21), metal, MAT.Metal, CFrame.new(0, 0.33, 0))
		spike(b, CFrame.new(0, 0.42, 0), 0.08, 0.08, 0.08, metal)
		if k.gem then
			add(b, "Rune", v3(0.22, 0.05, 0.2), k.gem, NEON, CFrame.new(0, 0.33, 0))
		end
	elseif head == "flail" then
		-- the ball hangs off to the side on a short chain
		local from, to = v3(0, top, 0), v3(0.2, 0.3, 0)
		for i = 1, 3 do
			ball(b, "Link", from:Lerp(to, i / 3) + v3(0, 0.05 * math.sin(i / 3 * math.pi), 0), 0.055, metal)
		end
		local c = v3(0.28, 0.2, 0)
		ball(b, "Ball", c, 0.24, steel, mat)
		for _, dir in { Vector3.xAxis, Vector3.yAxis, Vector3.zAxis, v3(1, 1, 0).Unit, v3(1, -1, 0).Unit } do
			rod(b, "Spike", c - dir * 0.18, c + dir * 0.18, 0.045, edge)
		end
	elseif head == "bell" then
		add(b, "Yoke", v3(0.2, 0.05, 0.06), metal, MAT.Metal, CFrame.new(0, 0.44, 0))
		rod(b, "Bell", v3(0, 0.34, 0), v3(0, 0.43, 0), 0.15, steel, mat)
		rod(b, "Bell", v3(0, 0.24, 0), v3(0, 0.345, 0), 0.22, steel, mat)
		rod(b, "Lip", v3(0, 0.19, 0), v3(0, 0.245, 0), 0.31, edge, mat)
		ball(b, "Clapper", v3(0, 0.17, 0), 0.11, metal)
		add(b, "Crack", v3(0.02, 0.17, 0.225), DARK, MAT.Metal, CFrame.new(0.05, 0.27, 0) * rz(16))
	elseif head == "rock" then
		add(b, "Rock", v3(0.32, 0.26, 0.28), steel, mat, CFrame.new(0, 0.33, 0) * CFrame.Angles(0.25, 0.5, 0.2))
		add(b, "Rock", v3(0.2, 0.2, 0.22), steel, mat, CFrame.new(0.13, 0.38, 0.03) * CFrame.Angles(0.7, 0.2, 0.6))
		add(b, "Rock", v3(0.19, 0.18, 0.2), metal, mat, CFrame.new(-0.13, 0.28, -0.02) * CFrame.Angles(0.3, 0.9, 0.5))
		for i = 1, 3 do
			add(b, "Crack", v3(0.02, 0.17, 0.34), edge, NEON, CFrame.new(-0.1 + 0.08 * i, 0.33, 0) * rz(i * 34 - 60))
		end
		rod(b, "Band", v3(0, 0.12, 0), v3(0, 0.2, 0), 0.1, k.band or IRON)
	elseif head == "keystone" then
		add(b, "Stone", v3(0.24, 0.24, 0.17), steel, mat, CFrame.new(0, 0.34, 0))
		fang(b, CFrame.new(0.12, 0.46, 0) * CFrame.Angles(rad(180), 0, 0), 0.09, 0.24, 0.17, 1, steel, mat)
		fang(b, CFrame.new(-0.12, 0.46, 0) * CFrame.Angles(rad(180), 0, 0), 0.09, 0.24, 0.17, -1, steel, mat)
		add(b, "Cap", v3(0.46, 0.04, 0.2), metal, MAT.Metal, CFrame.new(0, 0.47, 0))
		add(b, "Foot", v3(0.28, 0.04, 0.2), metal, MAT.Metal, CFrame.new(0, 0.21, 0))
		diamond(b, v3(0, 0.34, 0), 0.1, 0.19, edge, NEON)
	elseif MORE.mace[head] then
		MORE.mace[head](b, k, { steel = steel, edge = edge, metal = metal, mat = mat })
	end
end

-- head: leaf | glaive | pike | thorn | bolt | wing | trident
BUILD.spear = function(b, k)
	local steel, edge, metal = k.steel or STEEL, k.edge or BRIGHT, k.metal or IRON
	local mat, em = k.mat or MAT.Metal, k.glow and NEON or MAT.Metal
	if k.glow then edge = k.glow end
	rod(b, "Shaft", v3(0, -0.49, 0), v3(0, 0.36, 0), k.d or 0.022, k.wood or WOOD, k.woodMat or MAT.Wood)
	rod(b, "Wrap", v3(0, -0.27, 0), v3(0, -0.09, 0), 0.028, k.grip or LEATHER, MAT.Fabric)
	rod(b, "Butt", v3(0, -0.5, 0), v3(0, -0.46, 0), 0.03, metal)
	rod(b, "Socket", v3(0, 0.31, 0), v3(0, 0.37, 0), 0.032, metal)
	local head = k.head or "leaf"
	if head == "leaf" then
		add(b, "Blade", v3(0.045, 0.05, 0.014), steel, mat, CFrame.new(0, 0.39, 0))
		spike(b, CFrame.new(0, 0.365, 0) * rz(180), 0.045, 0.03, 0.014, steel, mat)
		spike(b, CFrame.new(0, 0.415, 0), 0.045, 0.085, 0.014, edge, mat)
	elseif head == "glaive" then
		local pts = { v3(0, 0.3, 0), v3(0.008, 0.36, 0), v3(0, 0.41, 0), v3(-0.024, 0.46, 0) }
		strip(b, pts, 0.062, 0.046, 0.014, steel, mat, edge, -1, em)
		fang(b, CFrame.new(-0.024, 0.455, 0) * rz(26) * CFrame.new(-0.022, 0, 0), 0.044, 0.05, 0.014, 1, steel, mat)
		fang(b, CFrame.new(-0.01, 0.33, 0) * rz(80), 0.03, 0.06, 0.012, -1, metal)
	elseif head == "pike" then
		add(b, "Blade", v3(0.02, 0.1, 0.02), steel, mat, CFrame.new(0, 0.4, 0) * CFrame.Angles(0, rad(45), 0))
		spike(b, CFrame.new(0, 0.45, 0), 0.026, 0.05, 0.016, edge, mat)
		add(b, "Lugs", v3(0.1, 0.014, 0.018), metal, MAT.Metal, CFrame.new(0, 0.35, 0))
		spike(b, CFrame.new(0.045, 0.35, 0) * rz(-20), 0.016, 0.045, 0.012, steel, mat)
		spike(b, CFrame.new(-0.045, 0.35, 0) * rz(20), 0.016, 0.045, 0.012, steel, mat)
	elseif head == "thorn" then
		spike(b, CFrame.new(0, 0.35, 0), 0.05, 0.15, 0.02, steel, mat)
		for i = 1, 4 do
			local side = i % 2 == 0 and 1 or -1
			fang(b, CFrame.new(side * 0.008, 0.02 + i * 0.07, 0), 0.026, 0.036, 0.012, side, edge, mat)
		end
		add(b, "Leaf", v3(0.03, 0.03, 0.006), k.leaf or rgb(92, 140, 66), MAT.Fabric, CFrame.new(0.026, 0.325, 0) * rz(35))
	elseif head == "bolt" then
		strip(b, { v3(0, 0.33, 0), v3(0.02, 0.375, 0), v3(-0.016, 0.395, 0), v3(0.006, 0.44, 0) }, 0.03, 0.024, 0.016, edge, em)
		spike(b, CFrame.new(0.006, 0.43, 0), 0.026, 0.07, 0.016, edge, em)
		spike(b, CFrame.new(0.012, 0.34, 0) * rz(-58), 0.024, 0.07, 0.012, steel, mat)
		spike(b, CFrame.new(-0.012, 0.34, 0) * rz(58), 0.024, 0.07, 0.012, steel, mat)
	elseif head == "wing" then
		spike(b, CFrame.new(0, 0.36, 0), 0.036, 0.14, 0.014, steel, mat)
		add(b, "Core", v3(0.008, 0.1, 0.018), edge, em, CFrame.new(0, 0.4, 0))
		for _, side in { -1, 1 } do
			seg(b, "Wing", v3(side * 0.008, 0.34, 0), v3(side * 0.06, 0.375, 0), 0.022, 0.01, Vector3.zAxis, steel, mat)
			seg(b, "Wing", v3(side * 0.06, 0.375, 0), v3(side * 0.075, 0.425, 0), 0.016, 0.01, Vector3.zAxis, edge, em)
		end
	elseif MORE.spear[head] then
		MORE.spear[head](b, k, { steel = steel, edge = edge, metal = metal, mat = mat, em = em })
	end
	if k.ribbon then add(b, "Ribbon", v3(0.028, 0.09, 0.004), k.ribbon, MAT.Fabric, CFrame.new(-0.026, 0.27, 0) * rz(-12)) end
end

BUILD.scythe = function(b, k)
	-- built by its own module, on its own Root; take the parts over
	local built = ScytheModel.build(b.s, k)
	b.model:Destroy()
	b.model = built
	b.root = built.PrimaryPart :: BasePart
	-- what hangs off it (its options are ScytheModel's, plus extraColor)
	if k.extra then MORE.scythe[k.extra](b, k) end
end

-- staves and wands share their heads; a wand's are bigger for its length.
-- head: orb | crystal | ring | crook | totem | branch | storm | moon | geode | star
local function stave(b: Kit, k: any, d: number, H: number)
	local metal, glow = k.metal or IRON, k.glow or k.gem or rgb(150, 200, 255)
	local wood, woodMat = k.wood or WOOD, k.woodMat or MAT.Wood
	local head = k.head or "orb"
	local base = 0.5 - 0.17 * H -- where the head starts
	if head == "crook" or head == "drover" then base = 0.32 end
	if k.kink then
		-- a crooked branch rather than a turned pole
		local m = 0.1
		rod(b, "Shaft", v3(0, -0.49, 0), v3(d * 0.5, -0.1, 0), d, wood, woodMat)
		rod(b, "Shaft", v3(d * 0.5, -0.11, 0), v3(-d * 0.6, m, 0), d, wood, woodMat)
		rod(b, "Shaft", v3(-d * 0.6, m - 0.01, 0), v3(0, base, 0), d * 0.9, wood, woodMat)
	else
		rod(b, "Shaft", v3(0, -0.49, 0), v3(0, base, 0), d, wood, woodMat)
		rod(b, "Cap", v3(0, -0.5, 0), v3(0, -0.47, 0), d * 1.35, metal)
	end
	local w0, w1 = -0.28 - 0.1 * (H - 1), -0.06 - 0.2 * (H - 1)
	-- a crooked shaft leans, and its wrap with it
	local lean = k.kink and d * 0.5 / 0.39 or 0
	rod(b, "Wrap", v3(lean * (w0 + 0.49), w0, 0), v3(lean * (w1 + 0.49), w1, 0), d * 1.25, k.grip or LEATHER, MAT.Fabric)
	local function at(x: number, y: number): Vector3 return v3(x * H, base + y * H, 0) end
	if head == "orb" then
		rod(b, "Collar", at(0, -0.01), at(0, 0.02), d * 1.7, metal)
		ball(b, "Orb", at(0, 0.09), 0.085 * H, glow, k.orbMat or NEON)
		for _, side in { -1, 1 } do
			seg(b, "Prong", at(side * 0.012, 0.015), at(side * 0.062, 0.07), 0.016 * H, 0.016 * H, Vector3.zAxis, metal)
			seg(b, "Prong", at(side * 0.062, 0.07), at(side * 0.046, 0.145), 0.014 * H, 0.014 * H, Vector3.zAxis, metal)
		end
	elseif head == "crystal" then
		rod(b, "Collar", at(0, -0.015), at(0, 0.02), d * 1.8, metal)
		spike(b, CFrame.new(at(0, 0.02)), 0.062 * H, 0.15 * H, 0.05 * H, glow, NEON)
		spike(b, CFrame.new(at(0.012, 0.015)) * rz(-32), 0.042 * H, 0.1 * H, 0.036 * H, k.edge or glow, MAT.Glass)
		spike(b, CFrame.new(at(-0.012, 0.015)) * rz(32), 0.042 * H, 0.1 * H, 0.036 * H, k.edge or glow, MAT.Glass)
	elseif head == "ring" then
		local c = at(0, 0.09)
		strip(b, arc(c.X, c.Y, 0.075 * H, -90, 270, 8), 0.018 * H, 0.018 * H, 0.02 * H, metal)
		ball(b, "Orb", c, 0.06 * H, glow, NEON)
	elseif head == "crook" then
		strip(b, arc(0.07 * H, base, 0.07 * H, 180, -20, 5), d, d * 0.85, d, wood, woodMat)
		local lx, ly = 0.137 * H, base - 0.055 * H
		add(b, "Lantern", v3(0.05 * H, 0.06 * H, 0.05 * H), glow, NEON, CFrame.new(lx, ly - 0.01, 0))
		add(b, "Roof", v3(0.07 * H, 0.014 * H, 0.07 * H), metal, MAT.Metal, CFrame.new(lx, ly + 0.026 * H, 0))
		add(b, "Foot", v3(0.065 * H, 0.012 * H, 0.065 * H), metal, MAT.Metal, CFrame.new(lx, ly - 0.046 * H, 0))
	elseif head == "totem" then
		add(b, "Totem", v3(0.075, 0.05, 0.075), wood, woodMat, CFrame.new(at(0, 0.02)))
		add(b, "Totem", v3(0.095, 0.05, 0.085), metal, MAT.Slate, CFrame.new(at(0, 0.068)))
		for _, side in { -1, 1 } do
			add(b, "Eye", v3(0.018, 0.012, 0.09), glow, NEON, CFrame.new(at(side * 0.024, 0.072)) * rz(side * 18))
			fang(b, CFrame.new(at(side * 0.045, 0.06)), 0.03, 0.06, 0.03, side, metal, MAT.Slate)
		end
		spike(b, CFrame.new(at(0, 0.094)), 0.06, 0.076, 0.05, glow, NEON)
	elseif head == "branch" then
		seg(b, "Twig", at(0, -0.01), at(0.035, 0.06), d * 0.8, d * 0.8, Vector3.zAxis, wood, woodMat)
		seg(b, "Twig", at(0.035, 0.06), at(0.02, 0.14), d * 0.6, d * 0.6, Vector3.zAxis, wood, woodMat)
		seg(b, "Twig", at(0, -0.01), at(-0.05, 0.07), d * 0.7, d * 0.7, Vector3.zAxis, wood, woodMat)
		diamond(b, at(-0.055, 0.09), 0.04 * H, 0.02 * H, glow, NEON)
		diamond(b, at(0.02, 0.145), 0.034 * H, 0.02 * H, glow, NEON)
		diamond(b, at(0.052, 0.075), 0.026 * H, 0.016 * H, k.edge or glow, NEON)
	elseif head == "storm" then
		rod(b, "Collar", at(0, -0.01), at(0, 0.025), d * 2, metal)
		local glass = add(b, "Glass", v3(0.11, 0.11, 0.11) * H, k.edge or glow, MAT.Glass, CFrame.new(at(0, 0.08)), Enum.PartType.Ball)
		glass.Transparency = 0.55
		strip(b, { at(0, 0.035), at(0.018, 0.07), at(-0.014, 0.085), at(0.004, 0.125) }, 0.014 * H, 0.01 * H, 0.012 * H, glow, NEON)
		rod(b, "Cork", at(0, 0.13), at(0, 0.155), d * 1.4, metal)
	elseif head == "moon" then
		local c = at(0.008, 0.088)
		strip(b, arc(c.X, c.Y, 0.066 * H, 230, 470, 6), 0.03 * H, 0.014 * H, 0.02 * H, k.edge or metal, k.edge and NEON or MAT.Metal)
		ball(b, "Orb", c, 0.05 * H, glow, NEON)
		rod(b, "Collar", at(0, -0.01), at(0, 0.02), d * 1.6, metal)
	elseif head == "geode" then
		add(b, "Rock", v3(0.05, 0.13, 0.09) * H, metal, MAT.Slate, CFrame.new(at(-0.036, 0.075)) * rz(10))
		add(b, "Rock", v3(0.045, 0.11, 0.09) * H, metal, MAT.Slate, CFrame.new(at(0.036, 0.065)) * rz(-14))
		spike(b, CFrame.new(at(0, 0.02)), 0.05 * H, 0.14 * H, 0.05 * H, glow, NEON)
		spike(b, CFrame.new(at(0.008, 0.05)) * rz(-20), 0.03 * H, 0.1 * H, 0.03 * H, k.edge or glow, NEON)
	elseif head == "star" then
		diamond(b, at(0, 0.09), 0.055 * H, 0.03 * H, glow, NEON)
		for i = 0, 3 do
			spike(b, CFrame.new(at(0, 0.09)) * rz(i * 90) * CFrame.new(0, 0.022 * H, 0), 0.026 * H, 0.058 * H, 0.018 * H, k.edge or glow, k.edge and MAT.Metal or NEON)
		end
	elseif MORE.stave[head] then
		MORE.stave[head](b, k, { base = base, H = H, p = at, glow = glow, metal = metal, wood = wood, woodMat = woodMat, d = d })
	end
end
BUILD.staff = function(b, k) stave(b, k, k.d or 0.03, 1) end
BUILD.wand = function(b, k) stave(b, k, k.d or 0.055, 1.9) end

-- the bow stands in the YZ plane, its belly forward (-Z) and the string behind.
-- style: long | recurve; tips: none | horn | thorns | star | wing
BUILD.bow = function(b, k)
	local limb, mat = k.limb or WOOD, k.mat or MAT.Wood
	local yc, D = -0.06, k.depth or 0.17
	local x = Vector3.xAxis
	add(b, "Riser", v3(0.042, 0.2, 0.052), k.riser or limb, mat, CFrame.new(0, yc, 0))
	rod(b, "Grip", v3(0, yc - 0.07, 0), v3(0, yc + 0.07, 0), 0.062, k.grip or LEATHER, MAT.Fabric)
	local tips, knees, bends = {}, {}, {}
	for _, side in { 1, -1 } do
		local reach = side == 1 and (0.5 - yc - 0.1) or (yc - 0.1 + 0.5)
		local zs = k.style == "recurve" and { 0, 0.5, 1.02, 0.74 } or { 0, 0.24, 0.62, 1.05 }
		local pts = {}
		for i = 0, 3 do
			table.insert(pts, v3(0, yc + side * (0.09 + (reach + 0.01) * i / 3), zs[i + 1] * D))
		end
		for i = 1, 3 do
			local h = (k.thick or 0.04) * (1.15 - 0.22 * i)
			seg(b, "Limb", pts[i], pts[i + 1], h, 0.05 - 0.008 * i, x, i == 3 and (k.tip or limb) or limb, i == 3 and k.tipMat or mat)
		end
		table.insert(tips, pts[4])
		table.insert(knees, pts[2])
		table.insert(bends, pts[3])
		if k.tips == "horn" then
			seg(b, "Horn", pts[4], pts[4] + v3(0, side * 0.03, -0.07), 0.022, 0.022, x, k.tip or BONE, MAT.SmoothPlastic)
		elseif k.tips == "thorns" then
			add(b, "Thorn", v3(0.014, 0.05, 0.03), k.tip or BONE, mat, CFrame.new(pts[2]) * CFrame.new(0, 0, -0.035) * CFrame.Angles(rad(side * 40), 0, 0), Enum.PartType.Wedge)
			add(b, "Thorn", v3(0.014, 0.045, 0.026), k.tip or BONE, mat, CFrame.new(pts[3]) * CFrame.new(0, 0, -0.03) * CFrame.Angles(rad(side * 60), 0, 0), Enum.PartType.Wedge)
		elseif k.tips == "star" then
			add(b, "Star", v3(0.02, 0.055, 0.055), k.glow or k.tip or GOLD, NEON, CFrame.new(pts[4]) * CFrame.Angles(rad(45), 0, 0))
			add(b, "Star", v3(0.018, 0.038, 0.038), k.glow or k.tip or GOLD, NEON, CFrame.new(pts[2] + v3(0, 0, -0.03)) * CFrame.Angles(rad(45), 0, 0))
		elseif k.tips == "wing" then
			seg(b, "Feather", pts[2], pts[2] + v3(0, side * 0.12, -0.06), 0.034, 0.012, x, k.tip or BRIGHT, MAT.SmoothPlastic)
			seg(b, "Feather", pts[2], pts[2] + v3(0, side * 0.07, -0.08), 0.026, 0.01, x, k.tip or BRIGHT, MAT.SmoothPlastic)
		end
	end
	rod(b, "String", tips[1], tips[2], 0.007, k.glow or k.string or rgb(232, 226, 210), k.glow and NEON or MAT.Fabric)
	if MORE.bow[k.tips] then
		MORE.bow[k.tips](b, k, { tips = tips, knees = knees, bends = bends, yc = yc, x = x })
	elseif k.gem then
		ball(b, "Gem", v3(0, yc + 0.1, -0.02), 0.05, k.gem, NEON)
	end
end

-- barrel along -Z. extra: none | box (a repeater) | coil | spikes
BUILD.crossbow = function(b, k)
	local wood, metal, limb = k.wood or WOOD, k.metal or IRON, k.limb or STEEL
	local em = k.glow and NEON or MAT.Metal
	add(b, "Stock", v3(0.075, 0.085, 0.82), wood, k.mat or MAT.Wood, CFrame.new(0, 0.02, 0.02))
	add(b, "Butt", v3(0.07, 0.17, 0.14), wood, k.mat or MAT.Wood, CFrame.new(0, -0.03, 0.42) * CFrame.Angles(rad(-10), 0, 0))
	add(b, "Grip", v3(0.05, 0.15, 0.06), k.grip or LEATHER, MAT.Fabric, CFrame.new(0, -0.09, 0.22) * CFrame.Angles(rad(-20), 0, 0))
	add(b, "Rail", v3(0.03, 0.02, 0.6), k.glow or metal, em, CFrame.new(0, 0.07, -0.08))
	local spread = k.spread or 0.3
	local y = Vector3.yAxis
	for _, side in { -1, 1 } do
		seg(b, "Limb", v3(side * 0.02, 0.03, -0.38), v3(side * spread * 0.6, 0.03, -0.35), 0.05, 0.045, y, limb, k.limbMat)
		seg(b, "Limb", v3(side * spread * 0.6, 0.03, -0.35), v3(side * spread, 0.03, -0.24), 0.036, 0.036, y, k.tip or limb, k.limbMat)
		rod(b, "String", v3(side * spread, 0.045, -0.24), v3(0, 0.075, -0.02), 0.01, k.glow or rgb(230, 224, 208), k.glow and NEON or MAT.Fabric)
	end
	rod(b, "Bolt", v3(0, 0.09, -0.02), v3(0, 0.09, -0.44), 0.022, k.bolt or ASH, k.glow and NEON or MAT.Wood)
	if k.extra == "box" then
		add(b, "Magazine", v3(0.085, 0.17, 0.26), k.riser or wood, MAT.WoodPlanks, CFrame.new(0, 0.17, -0.04))
		rod(b, "Lever", v3(0.05, 0.05, 0.12), v3(0.05, 0.22, 0.2), 0.024, metal)
	elseif k.extra == "coil" then
		for i = 0, 2 do
			add(b, "Coil", v3(0.03, 0.15, 0.15), k.riser or BRASS, MAT.Metal, CFrame.new(0, 0.04, -0.3 + i * 0.12) * CFrame.Angles(0, rad(90), 0), Enum.PartType.Cylinder)
		end
	elseif k.extra == "spikes" then
		spike(b, CFrame.new(0, 0.02, -0.4) * CFrame.Angles(rad(-90), 0, 0), 0.09, 0.1, 0.03, metal)
	elseif MORE.crossbow[k.extra] then
		MORE.crossbow[k.extra](b, k)
	end
end

-- barrel along -Z. barrel: flint | twin | cannon | revolver | dragon | rifle
BUILD.gun = function(b, k)
	local wood, metal, trim = k.wood or WOOD, k.metal or IRON, k.trim or BRASS
	local mat = k.mat or MAT.Metal
	local kind = k.barrel or "flint"
	local em = k.glow and NEON or MAT.Metal
	add(b, "Grip", v3(0.085, 0.27, 0.12), wood, k.woodMat or MAT.Wood, CFrame.new(0, -0.1, 0.31) * CFrame.Angles(rad(-22), 0, 0))
	add(b, "Pommel", v3(0.1, 0.05, 0.14), trim, MAT.Metal, CFrame.new(0, -0.225, 0.36) * CFrame.Angles(rad(-22), 0, 0))
	add(b, "Frame", v3(0.095, 0.12, 0.3), k.frame or wood, k.frame and MAT.Metal or (k.woodMat or MAT.Wood), CFrame.new(0, 0.04, 0.16))
	add(b, "Hammer", v3(0.03, 0.1, 0.05), trim, MAT.Metal, CFrame.new(0, 0.13, 0.26) * CFrame.Angles(rad(28), 0, 0))
	add(b, "Trigger", v3(0.02, 0.07, 0.1), trim, MAT.Metal, CFrame.new(0, -0.05, 0.16))
	if kind == "flint" or kind == "revolver" then
		rod(b, "Barrel", v3(0, 0.07, 0.05), v3(0, 0.07, -0.48), 0.085, metal, mat)
		rod(b, "Muzzle", v3(0, 0.07, -0.44), v3(0, 0.07, -0.5), 0.115, k.glow or trim, em)
		rod(b, "Band", v3(0, 0.07, -0.16), v3(0, 0.07, -0.2), 0.105, trim)
		if kind == "revolver" then
			rod(b, "Drum", v3(0, 0.05, 0.12), v3(0, 0.05, -0.06), 0.17, k.drum or metal, mat)
			add(b, "Sight", v3(0.02, 0.035, 0.04), trim, MAT.Metal, CFrame.new(0, 0.135, -0.44))
			add(b, "Inlay", v3(0.1, 0.03, 0.2), k.glow or trim, em, CFrame.new(0, 0.05, 0.19))
		else
			add(b, "ForeStock", v3(0.07, 0.05, 0.3), wood, k.woodMat or MAT.Wood, CFrame.new(0, 0.01, -0.12))
		end
	elseif kind == "twin" then
		for _, side in { -1, 1 } do
			rod(b, "Barrel", v3(side * 0.045, 0.07, 0.05), v3(side * 0.045, 0.07, -0.48), 0.082, metal, mat)
			rod(b, "Muzzle", v3(side * 0.045, 0.07, -0.45), v3(side * 0.045, 0.07, -0.5), 0.1, k.glow or trim, em)
		end
		add(b, "Band", v3(0.19, 0.1, 0.05), trim, MAT.Metal, CFrame.new(0, 0.07, -0.16))
		add(b, "ForeStock", v3(0.13, 0.05, 0.26), wood, k.woodMat or MAT.Wood, CFrame.new(0, 0.01, -0.1))
	elseif kind == "cannon" then
		rod(b, "Barrel", v3(0, 0.08, 0.12), v3(0, 0.08, -0.34), 0.2, metal, mat)
		rod(b, "Bell", v3(0, 0.08, -0.32), v3(0, 0.08, -0.44), 0.26, metal, mat)
		rod(b, "Muzzle", v3(0, 0.08, -0.43), v3(0, 0.08, -0.5), 0.31, k.glow or trim, em)
		rod(b, "Bore", v3(0, 0.08, -0.45), v3(0, 0.08, -0.505), 0.2, DARK)
		rod(b, "Band", v3(0, 0.08, -0.04), v3(0, 0.08, -0.1), 0.23, trim)
	elseif kind == "dragon" then
		rod(b, "Barrel", v3(0, 0.07, 0.05), v3(0, 0.07, -0.34), 0.11, metal, mat)
		add(b, "Jaw", v3(0.15, 0.07, 0.2), trim, mat, CFrame.new(0, 0.14, -0.39) * CFrame.Angles(rad(14), 0, 0))
		add(b, "Jaw", v3(0.13, 0.05, 0.18), trim, mat, CFrame.new(0, 0, -0.38) * CFrame.Angles(rad(-14), 0, 0))
		ball(b, "Fire", v3(0, 0.07, -0.41), 0.11, k.glow or rgb(255, 140, 50), NEON)
		for _, side in { -1, 1 } do
			add(b, "Eye", v3(0.02, 0.025, 0.035), k.glow or rgb(255, 140, 50), NEON, CFrame.new(side * 0.075, 0.17, -0.34))
			add(b, "Horn", v3(0.03, 0.035, 0.16), k.horn or BONE, MAT.SmoothPlastic, CFrame.new(side * 0.055, 0.175, -0.24) * CFrame.Angles(rad(-24), rad(side * 10), 0))
		end
	elseif MORE.gun[kind] then
		MORE.gun[kind](b, k, { metal = metal, trim = trim, mat = mat, em = em, wood = wood })
	end
end

-- a book standing upright: covers in the XY plane, spine on -X.
-- extras: clasp, a sigil (cross | eye | moon | flame | gem), loose pages
BUILD.tome = function(b, k)
	local cover, mat, trim = k.cover or rgb(92, 62, 44), k.mat or MAT.Leather, k.trim or BRASS
	local glow = k.glow
	local w = 0.72
	for _, side in { -1, 1 } do
		add(b, "Cover", v3(w, 0.98, 0.045), cover, mat, CFrame.new(0, 0, side * 0.1))
	end
	add(b, "Pages", v3(w * 0.94, 0.9, 0.16), k.pages or rgb(222, 208, 176), MAT.SmoothPlastic, CFrame.new(0.01, 0, 0))
	add(b, "Spine", v3(0.05, 0.98, 0.245), k.spine or trim, k.spine and mat or MAT.Metal, CFrame.new(-w / 2, 0, 0))
	if k.corners ~= false then
		for _, y in { -0.44, 0.44 } do
			add(b, "Corner", v3(0.12, 0.12, 0.26), trim, MAT.Metal, CFrame.new(w / 2 - 0.05, y, 0))
		end
	end
	if k.clasp then add(b, "Clasp", v3(0.1, 0.12, 0.27), k.clasp, MAT.Metal, CFrame.new(w / 2 - 0.02, 0, 0)) end
	local sig, front = k.sigil, v3(0.02, 0, 0)
	local c, cm = glow or trim, glow and NEON or MAT.Metal
	if sig == "cross" then
		add(b, "Sigil", v3(0.07, 0.46, 0.26), c, cm, CFrame.new(front))
		add(b, "Sigil", v3(0.3, 0.07, 0.26), c, cm, CFrame.new(front + v3(0, 0.08, 0)))
	elseif sig == "eye" then
		add(b, "Sigil", v3(0.3, 0.3, 0.255), trim, MAT.Metal, CFrame.new(front) * rz(45))
		add(b, "Sigil", v3(0.27, 0.14, 0.14), c, cm, CFrame.new(front) * CFrame.Angles(0, rad(90), 0), Enum.PartType.Cylinder)
	elseif sig == "moon" then
		strip(b, arc(front.X, 0, 0.17, 70, 290, 5), 0.07, 0.05, 0.26, c, cm)
	elseif sig == "flame" then
		spike(b, CFrame.new(front + v3(0, -0.12, 0)), 0.2, 0.34, 0.26, c, cm)
		spike(b, CFrame.new(front + v3(0.07, -0.14, 0)) * rz(-22), 0.12, 0.22, 0.255, c, cm)
	elseif sig == "gem" then
		add(b, "Sigil", v3(0.22, 0.22, 0.27), c, cm, CFrame.new(front) * rz(45))
	elseif MORE.tome[sig] then
		MORE.tome[sig](b, k, { c = c, cm = cm, trim = trim })
	end
	if k.loose then
		for i = 1, 2 do
			add(b, "Page", v3(0.34, 0.42, 0.012), k.loose, glow and NEON or MAT.SmoothPlastic,
				CFrame.new(0.2 + i * 0.13, 0.3 - i * 0.16, 0.02 * i) * CFrame.Angles(0.1 * i, 0.3 * i, -0.35 * i))
		end
	end
	if k.straps then
		for _, y in { -0.26, 0.26 } do
			add(b, "Strap", v3(w * 1.03, 0.07, 0.265), k.straps, MAT.Fabric, CFrame.new(0, y, 0))
		end
	end
end

-- ===== the looks ===========================================================
-- len scales the whole weapon against its family's usual length
local LOOKS: { [string]: any } = {
	-- ---- swords ----
	RustySword = { shape = "sword", mesh = true, tint = rgb(168, 128, 104), blade = "slab", steel = RUST, edge = rgb(160, 120, 96), w = 0.09, mat = MAT.CorrodedMetal },
	Sword = { shape = "sword", mesh = true, blade = "straight", guard = "cross", steel = STEEL },
	Rapier = { shape = "sword", blade = "needle", w = 0.028, guard = "disc", gw = 0.34, metal = BRASS, steel = rgb(206, 210, 224), grip = NAVY, len = 1.06 },
	Katana = { shape = "sword", blade = "curved", w = 0.062, t = 0.02, bend = 0.07, guard = "disc", gw = 0.2, h = 0.25, steel = rgb(206, 214, 226),
		edge = Color3.new(1, 1, 1), metal = DARK, grip = RED, len = 1.05 },
	Claymore = { shape = "sword", blade = "straight", w = 0.14, guard = "crescent", gw = 0.38, h = 0.23, steel = rgb(160, 164, 178), metal = rgb(96, 60, 58),
		glow = rgb(214, 44, 56), grip = RED, len = 1.24 },
	Spellblade = { shape = "sword", blade = "split", w = 0.15, guard = "wing", steel = rgb(196, 168, 222), metal = rgb(98, 62, 130), glow = rgb(255, 120, 210),
		gem = rgb(255, 150, 220), grip = NAVY },
	FrostNova = { shape = "sword", blade = "crystal", w = 0.13, guard = "crescent", steel = rgb(150, 214, 245), edge = rgb(214, 244, 255), mat = MAT.Glacier,
		metal = rgb(92, 130, 160), glow = rgb(190, 242, 255), grip = NAVY },
	SunforgedBlade = { shape = "sword", blade = "leaf", w = 0.12, guard = "wing", gw = 0.36, steel = rgb(246, 214, 140), edge = rgb(255, 244, 206), metal = GOLD,
		glow = rgb(255, 214, 110), guardGem = rgb(255, 244, 190), grip = rgb(126, 74, 34), len = 1.06 },
	Dawnbreaker = { shape = "sword", blade = "flame", w = 0.14, guard = "wing", gw = 0.44, steel = rgb(255, 226, 164), edge = rgb(255, 246, 216), metal = GOLD,
		glow = rgb(255, 150, 60), gem = rgb(255, 190, 90), guardGem = rgb(255, 230, 150), grip = rgb(110, 50, 30), len = 1.14 },

	-- ---- axes ----
	ChippedAxe = { shape = "axe", mesh = true, tint = rgb(176, 140, 112), head = "single", r = 0.22, steel = RUST, edge = rgb(150, 116, 96), mat = MAT.CorrodedMetal },
	Gen_Axe_1 = { shape = "axe", head = "single", steel = STEEL, metal = IRON },
	Greataxe = { shape = "axe", head = "double", r = 0.31, steel = rgb(126, 128, 140), metal = rgb(74, 58, 48), wood = EBONY, len = 1.2 },
	Hewer = { shape = "axe", head = "double", r = 0.25, steel = rgb(154, 142, 124), edge = rgb(224, 214, 194), metal = BRASS, wood = ASH, ribbon = rgb(170, 110, 50) },
	Gen_Axe_3 = { shape = "axe", head = "bearded", steel = rgb(96, 104, 128), glow = rgb(110, 176, 255), metal = DARK, wood = EBONY },
	Stormcleaver = { shape = "axe", head = "slab", steel = rgb(86, 104, 130), glow = rgb(150, 212, 255), metal = IRON, wood = rgb(66, 58, 70), len = 1.08 },
	Gen_Axe_4 = { shape = "axe", head = "bearded", r = 0.3, steel = rgb(214, 208, 190), edge = Color3.new(1, 1, 1), metal = GOLD, wood = rgb(92, 40, 40),
		gem = rgb(255, 230, 150), ribbon = RED, len = 1.12 },
	Slagjaw = { shape = "axe", head = "molten", r = 0.31, steel = rgb(52, 44, 46), mat = MAT.Basalt, glow = rgb(255, 122, 40), metal = rgb(80, 40, 28), wood = rgb(48, 36, 34),
		gem = rgb(255, 170, 70), len = 1.16 },
	WyrmboneAxe = { shape = "axe", head = "bone", r = 0.32, steel = BONE, edge = Color3.new(1, 1, 1), metal = rgb(190, 172, 140), mat = MAT.SmoothPlastic, wood = rgb(206, 190, 160),
		woodMat = MAT.SmoothPlastic, grip = RED, gem = rgb(220, 50, 60), len = 1.16 },
	Gorefeast = { shape = "axe", head = "bone", r = 0.36, steel = rgb(120, 20, 32), edge = rgb(255, 72, 84), metal = rgb(60, 14, 22), wood = rgb(38, 18, 24),
		grip = rgb(160, 30, 44), gem = rgb(255, 60, 80), ribbon = rgb(150, 24, 38), len = 1.26 },

	-- ---- daggers ----
	WornDagger = { shape = "dagger", mesh = true, tint = rgb(170, 140, 120), blade = "straight", steel = RUST, mat = MAT.CorrodedMetal },
	Gen_Dagger_1 = { shape = "dagger", blade = "straight", steel = STEEL, guard = "cross" },
	Daggers = { shape = "dagger", mesh = true, blade = "leaf", steel = rgb(170, 206, 210), guard = "crescent" },
	GutterNeedle = { shape = "dagger", blade = "needle", w = 0.05, guard = "disc", gw = 0.3, steel = rgb(140, 146, 136), edge = rgb(206, 214, 200), metal = DARK, len = 1.14 },
	Boomerang = { shape = "boomerang", steel = rgb(110, 160, 90), edge = rgb(226, 244, 210), metal = BRASS, len = 1.1 },
	HarrowHooks = { shape = "dagger", blade = "hook", w = 0.1, r = 0.2, steel = rgb(150, 120, 92), edge = rgb(240, 214, 176), metal = BRASS, guard = "none", len = 1.2 },
	Chakram = { shape = "chakram", steel = rgb(232, 178, 96), edge = rgb(255, 236, 190), grip = rgb(60, 110, 104), glow = rgb(160, 250, 220), len = 1.1 },
	Briarfang = { shape = "dagger", blade = "jag", w = 0.17, steel = rgb(78, 118, 58), edge = rgb(196, 226, 130), mat = MAT.WoodPlanks, metal = rgb(70, 52, 36),
		glow = rgb(214, 60, 70), guard = "crescent", grip = rgb(58, 70, 40), len = 1.15 },
	Cinderkiss = { shape = "dagger", blade = "flame", w = 0.16, steel = rgb(74, 50, 48), edge = rgb(255, 196, 110), glow = rgb(255, 120, 40), metal = DARK, guard = "wing",
		gem = rgb(255, 150, 60), grip = rgb(96, 34, 28), len = 1.12 },
	NightglassFangs = { shape = "dagger", blade = "crystal", w = 0.16, steel = rgb(36, 26, 56), edge = rgb(110, 76, 190), mat = MAT.Glass, glow = rgb(190, 120, 255), metal = DARK,
		guard = "none", grip = rgb(46, 34, 66), len = 1.18 },
	Whisperfang = { shape = "dagger", blade = "curved", w = 0.12, bend = 0.2, taper = 0.6, steel = rgb(244, 226, 160), edge = Color3.new(1, 1, 1), metal = GOLD, glow = rgb(160, 255, 224),
		guard = "wing", gem = rgb(170, 255, 226), grip = rgb(66, 58, 86), len = 1.3 },
	Moonreaver = { shape = "chakram", steel = rgb(190, 220, 244), edge = rgb(236, 248, 255), grip = NAVY, glow = rgb(190, 226, 255), len = 1.3 },

	-- ---- maces ----
	CrackedMace = { shape = "mace", mesh = true, tint = rgb(170, 146, 128), head = "flanged", steel = RUST, mat = MAT.CorrodedMetal },
	Gen_Mace_1 = { shape = "mace", head = "flanged", steel = STEEL },
	Gen_Mace_2 = { shape = "mace", head = "flanged", steel = rgb(180, 150, 104), metal = rgb(96, 70, 44), wood = ASH, edge = rgb(240, 214, 160) },
	Knell = { shape = "mace", head = "bell", steel = rgb(176, 136, 66), edge = rgb(214, 176, 100), metal = rgb(70, 60, 54), wood = EBONY, len = 1.1 },
	Warhammer = { shape = "mace", mesh = true, head = "hammer", steel = rgb(110, 108, 116), edge = rgb(170, 170, 180), len = 1.12 },
	Flail = { shape = "mace", head = "flail", steel = rgb(84, 80, 92), edge = rgb(190, 190, 204), metal = rgb(120, 116, 128), len = 1.08 },
	Gen_Mace_4 = { shape = "mace", head = "hammer", steel = rgb(120, 98, 80), edge = rgb(230, 196, 130), metal = GOLD, gem = rgb(255, 186, 96), wood = rgb(70, 38, 30), len = 1.16 },
	Vowstone = { shape = "mace", head = "keystone", steel = rgb(196, 186, 160), mat = MAT.Limestone, metal = GOLD, edge = rgb(255, 236, 160), wood = rgb(84, 70, 60), len = 1.16 },
	Earthshaker = { shape = "mace", head = "rock", steel = rgb(110, 88, 70), mat = MAT.Rock, metal = rgb(78, 62, 52), edge = rgb(255, 176, 84), wood = rgb(64, 46, 36), len = 1.24 },
	Mountainheart = { shape = "mace", head = "rock", steel = rgb(140, 156, 180), mat = MAT.Granite, metal = rgb(96, 108, 130), edge = rgb(255, 226, 150), band = GOLD,
		wood = rgb(56, 60, 76), woodMat = MAT.Metal, len = 1.34 },

	-- ---- spears ----
	BentSpear = { shape = "spear", mesh = true, tint = rgb(176, 148, 122), head = "leaf", steel = RUST, mat = MAT.CorrodedMetal },
	Gen_Spear_1 = { shape = "spear", head = "leaf", steel = STEEL },
	Gen_Spear_2 = { shape = "spear", head = "pike", steel = rgb(186, 190, 204), metal = BRASS, wood = ASH, ribbon = rgb(50, 84, 140) },
	ThicketPike = { shape = "spear", head = "thorn", steel = rgb(120, 146, 88), edge = rgb(206, 190, 130), mat = MAT.Wood, wood = rgb(84, 92, 52), leaf = rgb(104, 164, 74) },
	Gen_Spear_3 = { shape = "spear", head = "glaive", steel = rgb(98, 106, 132), glow = rgb(110, 176, 255), metal = DARK, wood = EBONY },
	RiverglassGlaive = { shape = "spear", head = "glaive", steel = rgb(96, 190, 178), edge = rgb(206, 255, 244), mat = MAT.Glass, metal = rgb(56, 92, 96), wood = rgb(52, 70, 74),
		ribbon = rgb(70, 160, 150), len = 1.06 },
	Gen_Spear_4 = { shape = "spear", head = "wing", steel = rgb(226, 214, 180), edge = rgb(255, 240, 190), glow = rgb(255, 230, 150), metal = GOLD, wood = rgb(88, 36, 40), ribbon = RED, len = 1.05 },
	Zephyrine = { shape = "spear", head = "wing", steel = rgb(206, 240, 230), glow = rgb(150, 250, 220), metal = rgb(150, 180, 176), wood = rgb(214, 226, 222), woodMat = MAT.SmoothPlastic,
		ribbon = rgb(140, 230, 206), len = 1.1 },
	Skypiercer = { shape = "spear", head = "bolt", steel = rgb(200, 226, 246), glow = rgb(140, 232, 255), metal = GOLD, wood = rgb(50, 66, 104), woodMat = MAT.Metal, len = 1.18 },

	-- ---- scythes (built by ScytheModel) ----
	DullScythe = { shape = "scythe", steel = rgb(112, 92, 82), edge = rgb(150, 126, 112), iron = RUST, steelMat = MAT.CorrodedMetal, width = 0.5, back = "none" },
	Gen_Scythe_1 = { shape = "scythe" },
	Gen_Scythe_2 = { shape = "scythe", wood = ASH, iron = BRASS, steel = rgb(160, 162, 172), width = 0.52, back = "spike" },
	BarrowSickle = { shape = "scythe", wood = rgb(122, 108, 78), iron = rgb(92, 96, 78), steel = rgb(134, 132, 108), edge = rgb(222, 216, 176), radius = 1.9, from = 118, to = -8, width = 0.5,
		back = "none", len = 0.94 },
	Gen_Scythe_3 = { shape = "scythe", wood = EBONY, iron = DARK, steel = rgb(84, 92, 118), edge = rgb(110, 176, 255), edgeMat = NEON, back = "spike" },
	Gallowsweep = { shape = "scythe", wood = rgb(90, 64, 52), woodMat = MAT.WoodPlanks, iron = rgb(60, 52, 50), steel = rgb(104, 82, 76), edge = rgb(214, 176, 150), wrap = rgb(176, 150, 106),
		radius = 4.4, from = 96, to = 46, width = 0.86, back = "hook", len = 1.06 },
	Scythe = { shape = "scythe", wood = rgb(40, 38, 48), iron = rgb(50, 54, 62), steel = rgb(70, 78, 86), edge = rgb(120, 240, 176), edgeMat = NEON, wrap = rgb(30, 60, 50), gem = rgb(110, 240, 170),
		width = 0.7, len = 1.06 },
	Palewinter = { shape = "scythe", wood = rgb(206, 220, 230), woodMat = MAT.SmoothPlastic, iron = rgb(110, 146, 172), steel = rgb(166, 220, 246), steelMat = MAT.Glacier, edge = rgb(224, 250, 255),
		edgeMat = NEON, wrap = NAVY, radius = 2.8, from = 108, to = 22, width = 0.62, back = "spike", gem = rgb(180, 236, 255), len = 1.08 },
	Tollkeeper = { shape = "scythe", wood = rgb(70, 40, 34), iron = GOLD, steel = rgb(206, 160, 74), edge = rgb(255, 236, 170), wrap = rgb(40, 70, 66), width = 0.92, radius = 3.6, from = 100, to = 44,
		back = "hook", gem = rgb(255, 206, 80), len = 1.08 },
	Gravecaller = { shape = "scythe", wood = BONE, woodMat = MAT.SmoothPlastic, iron = rgb(150, 142, 118), steel = rgb(46, 74, 66), edge = rgb(110, 255, 180), edgeMat = NEON, wrap = rgb(28, 40, 38),
		radius = 2.6, from = 112, to = 10, width = 0.66, back = "hook", gem = rgb(130, 255, 190), len = 1.1 },
	HarvestMoon = { shape = "scythe", wood = rgb(48, 22, 34), iron = GOLD, steel = rgb(196, 58, 84), edge = rgb(255, 196, 150), edgeMat = NEON, wrap = rgb(120, 30, 50), radius = 2.3, from = 122, to = -20,
		width = 0.8, segments = 6, back = "none", gem = rgb(255, 170, 90), len = 1.18 },

	-- ---- staves ----
	WornStaff = { shape = "staff", mesh = true, tint = rgb(176, 156, 136), head = "crystal", glow = rgb(120, 160, 180), kink = true },
	Gen_Staff_1 = { shape = "staff", head = "orb", glow = rgb(170, 200, 220), orbMat = MAT.Glass, metal = IRON },
	Gen_Staff_2 = { shape = "staff", head = "ring", glow = rgb(140, 210, 255), metal = BRASS, wood = ASH },
	ShepherdLantern = { shape = "staff", head = "crook", glow = rgb(255, 200, 110), metal = IRON, wood = ASH, len = 1.06 },
	Staff = { shape = "staff", mesh = true, head = "orb", glow = rgb(160, 116, 255), metal = GOLD, wood = rgb(60, 42, 74) },
	GeodePillar = { shape = "staff", head = "geode", d = 0.036, glow = rgb(190, 120, 255), edge = rgb(236, 190, 255), metal = rgb(98, 92, 108), wood = rgb(88, 84, 98), woodMat = MAT.Slate, len = 1.05 },
	Inferno = { shape = "staff", head = "totem", d = 0.036, glow = rgb(255, 120, 40), metal = rgb(70, 48, 44), wood = rgb(92, 50, 36), len = 1.04 },
	Frostbough = { shape = "staff", head = "branch", kink = true, glow = rgb(190, 240, 255), edge = rgb(240, 252, 255), wood = rgb(150, 176, 196), woodMat = MAT.Glacier, grip = NAVY, len = 1.12 },
	Stormglass = { shape = "staff", head = "storm", glow = rgb(170, 224, 255), edge = rgb(150, 200, 240), metal = rgb(120, 130, 156), wood = rgb(52, 60, 86), len = 1.08 },
	StormCaller = { shape = "staff", head = "star", glow = rgb(255, 244, 150), edge = rgb(130, 160, 210), metal = rgb(90, 104, 140), wood = rgb(44, 50, 82), woodMat = MAT.Metal, len = 1.12 },
	LastLight = { shape = "staff", head = "crook", glow = rgb(255, 244, 196), metal = GOLD, wood = rgb(236, 220, 180), woodMat = MAT.SmoothPlastic, grip = rgb(150, 100, 40), d = 0.034, len = 1.2 },
	AstralStaff = { shape = "staff", head = "moon", glow = rgb(216, 190, 255), edge = rgb(170, 140, 255), metal = GOLD, wood = rgb(34, 30, 66), woodMat = MAT.Metal, len = 1.2 },

	-- ---- wands ----
	CrackedWand = { shape = "wand", mesh = true, tint = rgb(176, 156, 136), head = "crystal", glow = rgb(120, 170, 200) },
	Gen_Wand_1 = { shape = "wand", head = "orb", glow = rgb(170, 200, 220), orbMat = MAT.Glass },
	Gen_Wand_2 = { shape = "wand", head = "crystal", glow = rgb(140, 210, 255), edge = rgb(200, 236, 255), metal = BRASS, wood = ASH },
	Gen_Wand_3 = { shape = "wand", head = "ring", glow = rgb(110, 176, 255), metal = rgb(120, 130, 160), wood = EBONY },
	HawthornWand = { shape = "wand", head = "branch", kink = true, glow = rgb(255, 170, 200), edge = rgb(255, 226, 236), wood = rgb(98, 72, 58), len = 1.1 },
	Gen_Wand_4 = { shape = "wand", head = "star", glow = rgb(220, 140, 255), edge = GOLD, metal = GOLD, wood = rgb(70, 34, 84), len = 1.08 },
	Stormtwig = { shape = "wand", head = "storm", kink = true, glow = rgb(170, 224, 255), edge = rgb(120, 170, 230), metal = BRASS, wood = rgb(66, 56, 54), len = 1.12 },
	VoidPulse = { shape = "wand", head = "geode", glow = rgb(190, 90, 255), edge = rgb(120, 40, 200), metal = rgb(36, 26, 52), wood = rgb(40, 30, 58), woodMat = MAT.Metal, len = 1.16 },
	Voidheart = { shape = "wand", head = "moon", glow = rgb(70, 16, 120), edge = rgb(200, 120, 255), metal = rgb(120, 80, 190), wood = rgb(22, 16, 34), woodMat = MAT.Metal, len = 1.25 },

	-- ---- tomes ----
	TatteredTome = { shape = "tome", mesh = true, tint = rgb(184, 160, 140), cover = rgb(104, 82, 66), corners = false, loose = rgb(206, 190, 160) },
	Gen_Tome_1 = { shape = "tome", cover = rgb(76, 58, 48), trim = IRON },
	Gen_Tome_2 = { shape = "tome", cover = rgb(44, 78, 70), trim = BRASS, straps = LEATHER, sigil = "gem" },
	Gen_Tome_3 = { shape = "tome", cover = rgb(48, 52, 82), trim = rgb(150, 156, 176), glow = rgb(110, 176, 255), sigil = "cross" },
	RimePsalter = { shape = "tome", cover = rgb(140, 196, 224), mat = MAT.Glacier, trim = rgb(206, 230, 244), glow = rgb(224, 250, 255), sigil = "moon", clasp = rgb(120, 160, 190) },
	Gen_Tome_4 = { shape = "tome", cover = rgb(110, 34, 30), trim = GOLD, glow = rgb(255, 156, 70), sigil = "gem", clasp = GOLD, len = 1.08 },
	HollowGospel = { shape = "tome", cover = rgb(30, 22, 44), spine = rgb(56, 36, 84), trim = rgb(118, 96, 150), pages = rgb(20, 14, 30), glow = rgb(190, 110, 255), sigil = "eye", len = 1.12 },
	CodexOfAsh = { shape = "tome", cover = rgb(54, 44, 44), mat = MAT.CrackedLava, trim = GOLD, pages = rgb(255, 176, 90), glow = rgb(255, 150, 60), sigil = "flame", loose = rgb(255, 170, 90), len = 1.18 },

	-- ---- bows ----
	FrayedBow = { shape = "bow", limb = rgb(110, 84, 60) },
	Bow = { shape = "bow", limb = rgb(120, 84, 52), riser = LEATHER },
	Gen_Bow_2 = { shape = "bow", limb = ASH, riser = rgb(80, 58, 42), tip = BRASS, tipMat = MAT.Metal, thick = 0.044, len = 1.06 },
	Thornbow = { shape = "bow", limb = rgb(82, 98, 54), riser = rgb(64, 70, 44), tips = "thorns", tip = rgb(206, 190, 130), grip = rgb(58, 70, 40) },
	Gen_Bow_3 = { shape = "bow", style = "recurve", limb = rgb(70, 78, 104), mat = MAT.Metal, riser = DARK, glow = rgb(120, 186, 255), len = 1.04 },
	Wolfwind = { shape = "bow", style = "recurve", limb = rgb(104, 94, 92), riser = rgb(74, 62, 60), tips = "horn", tip = BONE, thick = 0.05, grip = rgb(140, 130, 126), len = 1.08 },
	Gen_Bow_4 = { shape = "bow", style = "recurve", limb = rgb(150, 56, 50), riser = rgb(90, 30, 32), tips = "star", tip = GOLD, tipMat = MAT.Metal, glow = rgb(255, 230, 150), len = 1.1 },
	Galesong = { shape = "bow", limb = rgb(210, 234, 226), mat = MAT.SmoothPlastic, riser = rgb(120, 170, 160), tips = "wing", tip = rgb(240, 255, 250), glow = rgb(160, 250, 226), len = 1.14 },
	Emberstring = { shape = "bow", limb = rgb(58, 42, 42), mat = MAT.Basalt, riser = rgb(90, 46, 34), tips = "thorns", tip = rgb(255, 130, 56), glow = rgb(255, 140, 50), gem = rgb(255, 170, 70), len = 1.14 },
	Starfall = { shape = "bow", style = "recurve", limb = rgb(40, 50, 92), mat = MAT.Metal, riser = GOLD, tips = "star", tip = GOLD, tipMat = MAT.Metal, glow = rgb(170, 255, 200), gem = rgb(200, 255, 220),
		thick = 0.05, len = 1.24 },

	-- ---- crossbows ----
	OldCrossbow = { shape = "crossbow", mesh = true, tint = rgb(180, 152, 126), limb = rgb(110, 84, 60), limbMat = MAT.Wood },
	Gen_Crossbow_1 = { shape = "crossbow", limb = STEEL },
	Gen_Crossbow_2 = { shape = "crossbow", wood = ASH, limb = rgb(180, 184, 196), tip = BRASS, metal = BRASS, spread = 0.33 },
	LatchRepeater = { shape = "crossbow", wood = rgb(120, 88, 58), limb = rgb(96, 74, 52), limbMat = MAT.Wood, riser = rgb(150, 112, 72), extra = "box", spread = 0.25, len = 0.94 },
	Crossbow = { shape = "crossbow", mesh = true, wood = rgb(84, 60, 44), limb = rgb(120, 124, 138), extra = "spikes", len = 1.1 },
	Gen_Crossbow_4 = { shape = "crossbow", wood = rgb(70, 26, 30), limb = rgb(206, 190, 160), tip = GOLD, metal = GOLD, glow = rgb(230, 60, 70), extra = "spikes", spread = 0.36, len = 1.12 },
	Stormlatch = { shape = "crossbow", wood = rgb(46, 54, 78), mat = MAT.Metal, limb = rgb(110, 130, 170), riser = rgb(196, 122, 66), glow = rgb(150, 214, 255), extra = "coil", spread = 0.32, len = 1.12 },
	Thundercoil = { shape = "crossbow", wood = rgb(30, 34, 58), mat = MAT.Metal, limb = GOLD, tip = rgb(200, 236, 255), riser = GOLD, glow = rgb(180, 230, 255), extra = "coil", spread = 0.42, len = 1.26 },

	-- ---- guns ----
	RustyPistol = { shape = "gun", mesh = true, tint = rgb(180, 146, 122), metal = RUST, trim = RUST },
	Gen_Gun_1 = { shape = "gun", metal = STEEL, trim = IRON },
	Flintlock = { shape = "gun", mesh = true, metal = rgb(150, 150, 160), trim = BRASS, wood = rgb(120, 78, 46) },
	Gen_Gun_3 = { shape = "gun", barrel = "revolver", metal = rgb(74, 80, 104), frame = rgb(56, 60, 80), trim = rgb(150, 156, 176), glow = rgb(110, 176, 255), wood = EBONY },
	Twinbarrel = { shape = "gun", barrel = "twin", metal = rgb(92, 90, 98), trim = BRASS, wood = rgb(104, 62, 40), len = 1.16 },
	HandCannon = { shape = "gun", barrel = "cannon", metal = rgb(84, 74, 66), trim = rgb(170, 122, 70), wood = rgb(70, 46, 34), glow = rgb(255, 176, 90), len = 1.2 },
	Tithe = { shape = "gun", barrel = "revolver", metal = GOLD, frame = rgb(246, 210, 120), trim = rgb(255, 238, 180), drum = rgb(214, 160, 60), glow = rgb(255, 220, 110), wood = rgb(236, 226, 206),
		woodMat = MAT.Marble, len = 1.1 },
	Duskflare = { shape = "gun", barrel = "twin", metal = rgb(48, 36, 70), frame = rgb(70, 48, 104), trim = rgb(150, 110, 210), glow = rgb(214, 110, 255), wood = rgb(34, 26, 46), len = 1.18 },
	DragonsBreath = { shape = "gun", barrel = "dragon", metal = rgb(120, 44, 34), frame = rgb(90, 34, 30), trim = rgb(178, 66, 40), glow = rgb(255, 150, 50), wood = rgb(50, 24, 24), len = 1.3 },
}
for id, look in EXTRA.LOOKS do LOOKS[id] = look end
for id, look in LANTERNS.LOOKS do LOOKS[id] = look end
BUILD.lantern = LANTERNS.build
for id, look in CLAWS.LOOKS do LOOKS[id] = look end
BUILD.claw = CLAWS.build
WeaponModels.LOOKS = LOOKS

-- what a family's weapon looks like when only the family is known
local FAMILY_LOOK = {
	Sword = "Sword", Axe = "Gen_Axe_1", Dagger = "Daggers", Mace = "CrackedMace", Spear = "BentSpear", Scythe = "Gen_Scythe_1",
	Bow = "Bow", Crossbow = "Crossbow", Gun = "Flintlock", Tome = "TatteredTome", Wand = "CrackedWand", Staff = "Staff",
	Lantern = "StableLantern", Claw = "CellarHooks",
}
local ALONG = { gun = "Z", crossbow = "Z", claw = "Z" }

-- the family's generated model (Assets/Gear/<family>), its longest side
-- `length`, tinted; nil when the place has none
local function meshModel(family: string, length: number, tint: Color3?): Model?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local gear = assets and assets:FindFirstChild("Gear")
	local template = gear and gear:FindFirstChild(family)
	if not template or not template:IsA("Model") then return nil end
	local clone = template:Clone()
	local _, size = clone:GetBoundingBox()
	local longest = math.max(size.X, size.Y, size.Z)
	if longest > 0 then clone:ScaleTo(clone:GetScale() * (length / longest)) end
	local mesh = clone:FindFirstChildWhichIsA("BasePart", true) :: BasePart?
	if not mesh then
		clone:Destroy()
		return nil
	end
	local b = newKit(length, "Y")
	b.root.Size = mesh.Size
	mesh.Parent = nil
	clone:Destroy()
	mesh.Name = "Mesh"
	dress(mesh)
	mesh.CastShadow = true
	mesh.CFrame = b.root.CFrame
	if tint then
		mesh.Color = tint
		-- textured meshes take the tint on their surface instead
		local skin = mesh:FindFirstChildOfClass("SurfaceAppearance")
		if skin then pcall(function() (skin :: any).Color = tint end) end
	end
	local w = Instance.new("Weld")
	w.Part0 = b.root
	w.Part1 = mesh
	w.Parent = mesh
	mesh.Parent = b.model
	return b.model
end

function WeaponModels.lookOf(weaponId: string?, family: string?): (any, string)
	local w = weaponId and Weapons[weaponId]
	local fam = type(w) == "table" and Weapons.familyOf(weaponId) or family or "Sword"
	local look = weaponId and LOOKS[weaponId] or LOOKS[FAMILY_LOOK[fam] or "Sword"]
	return look, fam
end

-- the weapon as a Model, about `length` long (its own look may run longer or
-- shorter). An unknown id, or none, gets the family's plain weapon.
function WeaponModels.build(weaponId: string?, length: number, family: string?): Model
	local look, fam = WeaponModels.lookOf(weaponId, family)
	local len = length * (look.len or 1)
	if look.mesh then
		local m = meshModel(fam, len, look.tint)
		if m then return m end
	end
	local b = newKit(len, ALONG[look.shape] or "Y")
	BUILD[look.shape](b, look)
	b.model.Name = "Weapon"
	return b.model
end

-- turn a preview so guns lie flat to the camera and everything else stands tall
function WeaponModels.isLong(family: string): boolean
	return family == "Gun" or family == "Crossbow" or family == "Claw"
end

return WeaponModels
