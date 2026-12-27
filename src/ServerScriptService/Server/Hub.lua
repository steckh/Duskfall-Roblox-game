-- Hub
-- The Last Lit Hall: a gothic cathedral-citadel on a cliff above the mine.
--
-- Plan (north = +Z):
--   courtyard (parvis) on the cliff edge, south of the west front
--   west front: twin spired towers, a deep portal, a rose window
--   nave with side aisles, clustered piers, pointed arcades, a triforium,
--   stained-glass clerestory and a ribbed vault
--   the Rift (the way down) in the middle of the nave
--   apse at the north end with tall windows, a fan vault and the throne
--
-- Everything is built from parts at server start, with generated props from
-- ReplicatedStorage.Assets.Hub and material variants from MaterialService
-- when the place has them (plain materials otherwise). The terrain plateau and
-- mountains are generated once and saved in the place (see buildTerrain).

local Hub = {}

local ORIGIN = Vector3.new(0, 50, 0)
local FLOOR_Y = ORIGIN.Y
local G = FLOOR_Y + 1 -- the walking surface

-- plan, in studs from ORIGIN
local NAVE = 36 -- arcade line: pier centres at x = ±NAVE
local AISLE = 70 -- inner face of the aisle walls
local WALL_T = 6
local Z_S = -120 -- inner face of the west front
local Z_N = 150 -- where the nave opens into the apse
local BAY = 24
local APSE_R = 38
local FRONT = Z_S - 8 -- outer face of the west front
-- heights above G
local ARC_SPRING, ARC_RISE = 28, 16
local AISLE_CEIL = 48
local TRI_TOP = 62
local CLER_BOT, CLER_H = 66, 20
local VAULT_SPRING, VAULT_RISE = 92, 44
local WALL_TOP = 100
local ROOF_RIDGE = 160

local STAIR_HW = 18
local STAIR_HD = 16
local RIFT_Z = 10

Hub.points = {
	spawn = Vector3.new(ORIGIN.X, G + 4, ORIGIN.Z - 100),
	heroSelect = Vector3.new(ORIGIN.X - 54, FLOOR_Y, ORIGIN.Z - 42),
	forge = Vector3.new(ORIGIN.X + 54, FLOOR_Y, ORIGIN.Z - 42),
	soulTree = Vector3.new(ORIGIN.X - 54, FLOOR_Y, ORIGIN.Z + 40),
	dungeonEntry = Vector3.new(ORIGIN.X, FLOOR_Y, ORIGIN.Z + RIFT_Z),
	-- landmarks for the intro camera
	fountain = Vector3.new(ORIGIN.X, G, ORIGIN.Z - 236),
	throne = Vector3.new(ORIGIN.X, G, ORIGIN.Z + 176),
	front = Vector3.new(ORIGIN.X, G, ORIGIN.Z + FRONT),
}

function Hub.spawnCFrame(): CFrame
	return CFrame.lookAt(Hub.points.spawn, Hub.points.spawn + Vector3.new(0, 0, 1))
end

local model: Model
local rng = Random.new(1517)

-- ===== palette ===============================================================

local MaterialService = game:GetService("MaterialService")
local variants: { [string]: boolean } = {}

local ASHLAR = { Material = Enum.Material.Limestone, Color = Color3.fromRGB(206, 194, 176), Variant = "HubAshlar" }
local ASHLAR_IN = { Material = Enum.Material.Limestone, Color = Color3.fromRGB(168, 156, 146), Variant = "HubAshlar" }
local TRIM = { Material = Enum.Material.Limestone, Color = Color3.fromRGB(186, 172, 152) }
local TRIM_DARK = { Material = Enum.Material.Slate, Color = Color3.fromRGB(66, 62, 70) }
local GOLDS = { Material = Enum.Material.Metal, Color = Color3.fromRGB(212, 172, 86), Reflectance = 0.12 }
local FLOORS = { Material = Enum.Material.Marble, Color = Color3.fromRGB(236, 228, 216), Variant = "HubMarbleFloor" }
local FLOORS_DARK = { Material = Enum.Material.Marble, Color = Color3.fromRGB(120, 112, 112), Variant = "HubMarbleFloor" }
local ROOF = { Material = Enum.Material.Slate, Color = Color3.fromRGB(92, 100, 120), Variant = "HubRoofSlate" }
local COBBLE = { Material = Enum.Material.Cobblestone, Color = Color3.fromRGB(196, 186, 172), Variant = "HubCobble" }
local WOOD = Color3.fromRGB(74, 52, 32)
local CARPET = Color3.fromRGB(96, 18, 30)
local STONE_DARK = Color3.fromRGB(64, 64, 74)
local STONE_DARKER = Color3.fromRGB(44, 44, 52)
local BANNER_RED = Color3.fromRGB(120, 24, 36)
local BANNER_BLUE = Color3.fromRGB(28, 40, 104)

local GLASS = {
	Color3.fromRGB(34, 64, 170), Color3.fromRGB(26, 44, 120), Color3.fromRGB(64, 110, 200),
	Color3.fromRGB(150, 26, 44), Color3.fromRGB(200, 150, 46), Color3.fromRGB(96, 40, 150),
	Color3.fromRGB(34, 110, 80),
}
local GLASS_WARM = {
	Color3.fromRGB(210, 130, 40), Color3.fromRGB(170, 40, 40), Color3.fromRGB(230, 180, 70),
	Color3.fromRGB(120, 30, 60), Color3.fromRGB(60, 80, 170),
}

-- ===== part helpers ==========================================================

local function P(props, cls: string?): BasePart
	local p = Instance.new(cls or "Part") :: BasePart
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	local v = nil
	for k, val in props do
		if k == "Variant" then v = val else (p :: any)[k] = val end
	end
	if v and variants[v] then p.MaterialVariant = v end
	p.Parent = model
	return p
end

-- kept for the older builders below
local function part(props): BasePart return P(props) end

local function box(name: string, size: Vector3, cf: CFrame, style, extra, cls: string?): BasePart
	local t = { Name = name, Size = size, CFrame = cf }
	for k, v in style do t[k] = v end
	if extra then for k, v in extra do t[k] = v end end
	return P(t, cls)
end

local DECOR = { CanCollide = false, CanQuery = false, CanTouch = false }
local GLOW = { CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false }

-- a beam from a to b, `t` thick across and `d` deep along n (n ⟂ b - a)
local function seg(name: string, a: Vector3, b: Vector3, t: number, d: number, n: Vector3, style, extra): BasePart
	local along = b - a
	local len = along.Magnitude
	along = along / len
	local y = n:Cross(along).Unit
	return box(name, Vector3.new(len, t, d), CFrame.fromMatrix((a + b) / 2, along, y), style, extra)
end

-- the left half of a pointed arch: springer at (-a, 0), apex at (0, r)
local function archProfile(a: number, r: number, n: number)
	local c = (r * r - a * a) / (2 * a)
	local R = a + c
	local phi1 = math.acos(math.clamp(c / R, -1, 1))
	local pts = {}
	for i = 0, n do
		local f = phi1 * i / n
		table.insert(pts, Vector2.new(c - R * math.cos(f), R * math.sin(f)))
	end
	return pts, c, R
end

-- an arch rib in base's X (span) / Y (up) plane, extruded d along base's Z;
-- `t` is the rib's depth from the intrados outwards
local function arch(name: string, base: CFrame, a: number, r: number, t: number, d: number, n: number, style, extra)
	local pts, c = archProfile(a, r, n)
	for _, side in { 1, -1 } do
		for i = 1, #pts - 1 do
			local p0, p1 = pts[i], pts[i + 1]
			local mid = (p0 + p1) / 2
			local rad = (mid - Vector2.new(c, 0)).Unit * (t / 2)
			local A = base * Vector3.new(side * (p0.X + rad.X), p0.Y + rad.Y, 0)
			local B = base * Vector3.new(side * (p1.X + rad.X), p1.Y + rad.Y, 0)
			local dir = (B - A).Unit
			local ext = t * 0.3 + 0.1
			seg(name, A - dir * ext, B + dir * ext, t, d, base.ZVector, style, extra)
		end
	end
end

-- solid wall around a pointed opening: x in ±hw, y from 0 (springing) to top
local function spandrels(name: string, base: CFrame, a: number, r: number, hw: number, top: number, d: number, steps: number, style)
	local c = (r * r - a * a) / (2 * a)
	local R = a + c
	for k = 0, steps - 1 do
		local y0, y1 = r * k / steps, r * (k + 1) / steps
		local ym = (y0 + y1) / 2
		local w = math.sqrt(math.max(R * R - ym * ym, 0)) - c
		local sw = hw - w
		if sw > 0.05 then
			for _, side in { 1, -1 } do
				box(name, Vector3.new(sw, y1 - y0, d), base * CFrame.new(side * (w + sw / 2), ym, 0), style)
			end
		end
	end
	if top > r then
		box(name, Vector3.new(hw * 2, top - r, d), base * CFrame.new(0, (r + top) / 2, 0), style)
	end
end

-- square pyramid from four corner wedges
local function pyramid(name: string, baseCenter: Vector3, half: number, h: number, style, extra)
	for k = 0, 3 do
		local cf = CFrame.new(baseCenter) * CFrame.Angles(0, k * math.pi / 2, 0) * CFrame.new(-half / 2, h / 2, half / 2)
		box(name, Vector3.new(half, h, half), cf, style, extra, "CornerWedgePart")
	end
end

-- upright isosceles triangle: base centred at `base`, ±halfW along `across`
local function gable(name: string, base: Vector3, across: Vector3, halfW: number, h: number, thick: number, style)
	local up = Vector3.yAxis
	for _, s in { 1, -1 } do
		local z = -across * s
		local x = up:Cross(z)
		local center = base + across * s * (halfW / 2) + up * (h / 2)
		box(name, Vector3.new(thick, h, halfW), CFrame.fromMatrix(center, x, up), style, nil, "WedgePart")
	end
end

local function cylinder(name: string, center: Vector3, axis: Vector3, length: number, dia: number, style, extra): BasePart
	-- a cylinder part's axis is its local X
	local x = axis.Unit
	local ref = math.abs(x.Y) < 0.9 and Vector3.yAxis or Vector3.xAxis
	local z = x:Cross(ref).Unit
	local y = z:Cross(x)
	local t = { Shape = Enum.PartType.Cylinder }
	if extra then for k, v in extra do t[k] = v end end
	return box(name, Vector3.new(length, dia, dia), CFrame.fromMatrix(center, x, y), style, t)
end

-- ===== props =================================================================

local function asset(name: string): Model?
	local assets = game:GetService("ReplicatedStorage"):FindFirstChild("Assets")
	local folder = assets and assets:FindFirstChild("Hub")
	local src = folder and folder:FindFirstChild(name)
	if src and src:IsA("Model") then return src end
	return nil
end

local function placeModel(src: Model, scale: number?): Model
	local m = src:Clone()
	if scale and scale ~= 1 then m:ScaleTo(m:GetScale() * scale) end
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then d.Anchored = true end
	end
	return m
end

-- a generated prop standing on `ground`, turned `yaw` degrees; nil if missing
local function prop(name: string, ground: Vector3, yaw: number?, scale: number?): Model?
	local src = asset(name)
	if not src then return nil end
	local m = placeModel(src, scale)
	local cf, size = m:GetBoundingBox()
	local pivotOffset = m:GetPivot().Position - cf.Position
	m:PivotTo(CFrame.new(ground + Vector3.new(0, size.Y / 2, 0) + pivotOffset) * CFrame.Angles(0, math.rad(yaw or 0), 0))
	m.Parent = model
	return m
end

-- a generated prop hanging with the top of its bounds at `top`
local function hang(name: string, top: Vector3, scale: number?): Model?
	local src = asset(name)
	if not src then return nil end
	local m = placeModel(src, scale)
	local cf, size = m:GetBoundingBox()
	local pivotOffset = m:GetPivot().Position - cf.Position
	m:PivotTo(CFrame.new(top - Vector3.new(0, size.Y / 2, 0) + pivotOffset))
	m.Parent = model
	return m, size
end

local function light(at: Vector3, color: Color3, brightness: number, range: number, shadows: boolean?): BasePart
	local a = P({ Name = "LightAnchor", Size = Vector3.new(0.4, 0.4, 0.4), Position = at, Transparency = 1,
		CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false })
	local pl = Instance.new("PointLight")
	pl.Color = color; pl.Brightness = brightness; pl.Range = range; pl.Shadows = shadows == true
	pl.Parent = a
	return a
end

local function flame(at: Vector3, size: number, withLight: boolean?)
	local f = P({ Name = "Flame", Shape = Enum.PartType.Ball, Size = Vector3.new(size * 0.7, size, size * 0.7), Position = at,
		Color = Color3.fromRGB(255, 170, 70), Material = Enum.Material.Neon, Transparency = 0.15,
		CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false })
	if withLight then
		local pl = Instance.new("PointLight")
		pl.Color = Color3.fromRGB(255, 170, 90); pl.Brightness = 1.6; pl.Range = 14
		pl.Parent = f
	end
	return f
end

local function torch(pos: Vector3, faceDir: Vector3)
	local assets = game:GetService("ReplicatedStorage"):FindFirstChild("Assets")
	local props = assets and assets:FindFirstChild("Props")
	local tpl = props and props:FindFirstChild("WallTorch")
	if tpl and tpl:IsA("MeshPart") then
		-- the generated torch, leaning a little out from the wall
		local m = tpl:Clone()
		m.Size *= 2.6 / tpl.Size.Y
		m.Anchored = true; m.CanCollide = false; m.CanQuery = false; m.CanTouch = false
		m.CFrame = CFrame.lookAt(pos, pos + faceDir) * CFrame.Angles(math.rad(-15), 0, 0) * CFrame.new(0, 0, -0.55)
		m.Parent = model
		local fl = flame(m.CFrame * Vector3.new(0, m.Size.Y / 2 + 0.25, 0), 1.1)
		local fire = Instance.new("Fire"); fire.Heat = 6; fire.Size = 3
		fire.Color = Color3.fromRGB(255, 170, 60); fire.SecondaryColor = Color3.fromRGB(255, 80, 20); fire.Parent = fl
		local pl = Instance.new("PointLight"); pl.Color = Color3.fromRGB(255, 160, 70); pl.Brightness = 3; pl.Range = 24; pl.Parent = fl
		return
	end
	box("Sconce", Vector3.new(0.8, 0.8, 1), CFrame.lookAt(pos, pos + faceDir), { Color = Color3.fromRGB(40, 34, 28), Material = Enum.Material.Metal }, DECOR)
	local hp = pos + faceDir * 1.0 + Vector3.new(0, 0.6, 0)
	box("TorchHandle", Vector3.new(0.35, 2.2, 0.35), CFrame.lookAt(hp, hp + faceDir) * CFrame.Angles(math.rad(58), 0, 0),
		{ Color = WOOD, Material = Enum.Material.Wood }, DECOR)
	local fl = flame(hp + faceDir * 0.7 + Vector3.new(0, 1.5, 0), 1.5)
	local fire = Instance.new("Fire"); fire.Heat = 6; fire.Size = 4
	fire.Color = Color3.fromRGB(255, 170, 60); fire.SecondaryColor = Color3.fromRGB(255, 80, 20); fire.Parent = fl
	local pl = Instance.new("PointLight"); pl.Color = Color3.fromRGB(255, 160, 70); pl.Brightness = 3; pl.Range = 24; pl.Parent = fl
end

local function brazier(pos: Vector3, scale: number?)
	local s = scale or 1
	local m = prop("Brazier", pos, rng:NextInteger(0, 359), 1.3 * s)
	local topY
	if m then
		local cf, size = m:GetBoundingBox()
		-- the mesh has its own carved flame: the fire and light sit inside it
		topY = cf.Position.Y + size.Y * 0.25
	else
		box("BrazierStand", Vector3.new(1.4 * s, 5 * s, 1.4 * s), CFrame.new(pos + Vector3.new(0, 2.5 * s, 0)), { Color = STONE_DARK, Material = Enum.Material.Metal })
		cylinder("BrazierBowl", pos + Vector3.new(0, 5.2 * s, 0), Vector3.yAxis, 2 * s, 4 * s, { Color = STONE_DARKER, Material = Enum.Material.Metal })
		topY = pos.Y + 6 * s
	end
	local fl = P({ Name = "BrazierFire", Shape = Enum.PartType.Ball, Size = Vector3.new(2.6 * s, 2.6 * s, 2.6 * s),
		Position = Vector3.new(pos.X, topY + 0.6 * s, pos.Z), Color = Color3.fromRGB(255, 140, 50),
		Material = Enum.Material.Neon, Transparency = m and 1 or 0.25, CanCollide = false, CanQuery = false, CastShadow = false })
	local fire = Instance.new("Fire"); fire.Heat = 12; fire.Size = 8 * s
	fire.Color = Color3.fromRGB(255, 165, 55); fire.SecondaryColor = Color3.fromRGB(255, 70, 15); fire.Parent = fl
	local pl = Instance.new("PointLight"); pl.Color = Color3.fromRGB(255, 150, 60); pl.Brightness = 4; pl.Range = 34 * s; pl.Parent = fl
end

local function candelabra(ground: Vector3, yaw: number?)
	local m = prop("Candelabra", ground, yaw, 1.25)
	if not m then return end
	local cf, size = m:GetBoundingBox()
	local top = cf.Position + Vector3.new(0, size.Y / 2 + 0.3, 0)
	flame(top, 0.8)
	light(top, Color3.fromRGB(255, 180, 100), 1.4, 16)
end

local function banner(topPos: Vector3, length: number, width: number, color: Color3, facing: Vector3)
	-- hangs in the plane perpendicular to `facing` (the direction it shows to)
	local cf = CFrame.lookAt(topPos, topPos + facing)
	box("Banner", Vector3.new(width, length, 0.4), cf * CFrame.new(0, -length / 2, 0), { Color = color, Material = Enum.Material.Fabric }, DECOR)
	for _, sx in { -1, 1 } do
		box("BannerTrim", Vector3.new(0.6, length, 0.5), cf * CFrame.new(sx * (width / 2 - 0.34), -length / 2 - 0.05, -0.1), GOLDS, DECOR)
		box("BannerTip", Vector3.new(0.4, 3, width / 2), cf * CFrame.new(sx * width / 4, -length - 1.5, 0) * CFrame.Angles(0, sx * math.pi / 2, 0),
			{ Color = color, Material = Enum.Material.Fabric }, DECOR, "WedgePart")
	end
	box("BannerRod", Vector3.new(width + 2, 0.6, 0.6), cf, GOLDS, DECOR)
	box("BannerEmblem", Vector3.new(width * 0.42, width * 0.42, 0.5), cf * CFrame.new(0, -length * 0.4, -0.3) * CFrame.Angles(0, 0, math.rad(45)), GOLDS, DECOR)
	box("BannerEmblemCore", Vector3.new(width * 0.22, width * 0.22, 0.6), cf * CFrame.new(0, -length * 0.4, -0.35) * CFrame.Angles(0, 0, math.rad(45)),
		{ Color = color, Material = Enum.Material.Fabric }, DECOR)
end

local function barrel(pos: Vector3)
	cylinder("Barrel", pos + Vector3.new(0, 1.75, 0), Vector3.yAxis, 3.5, 2.4, { Color = WOOD, Material = Enum.Material.Wood })
	for _, yy in { 0.6, 1.75, 2.9 } do
		cylinder("BarrelHoop", pos + Vector3.new(0, yy, 0), Vector3.yAxis, 0.25, 2.5, { Color = Color3.fromRGB(50, 40, 28), Material = Enum.Material.Metal }, DECOR)
	end
end

local function crate(pos: Vector3, s: number?)
	local sz = s or 3
	box("Crate", Vector3.new(sz, sz, sz), CFrame.new(pos + Vector3.new(0, sz / 2, 0)) * CFrame.Angles(0, math.rad(rng:NextInteger(0, 90)), 0),
		{ Color = Color3.fromRGB(96, 68, 38), Material = Enum.Material.WoodPlanks })
end

local function weaponRack(pos: Vector3, yaw: number?)
	local cf = CFrame.new(pos) * CFrame.Angles(0, math.rad(yaw or 0), 0)
	local W = { Color = WOOD, Material = Enum.Material.Wood }
	box("RackFrame", Vector3.new(6, 0.5, 1.5), cf * CFrame.new(0, 6, 0), W)
	box("RackFrame", Vector3.new(6, 0.5, 1.5), cf * CFrame.new(0, 1, 0), W)
	for _, sx in { -2.5, 2.5 } do box("RackPost", Vector3.new(0.5, 6, 0.5), cf * CFrame.new(sx, 3.5, 0), W) end
	for i = -2, 2 do
		box("Spear", Vector3.new(0.25, 7, 0.25), cf * CFrame.new(i * 1.1, 3.5, 0.3), { Color = Color3.fromRGB(120, 120, 128), Material = Enum.Material.Metal }, DECOR)
		box("SpearTip", Vector3.new(0.5, 1, 0.5), cf * CFrame.new(i * 1.1, 7.2, 0.3), { Color = Color3.fromRGB(170, 170, 180), Material = Enum.Material.Metal }, DECOR)
	end
end

local function statue(ground: Vector3, faceYaw: number, scale: number?)
	local s = scale or 1
	box("StatuePlinth", Vector3.new(7 * s, 3 * s, 7 * s), CFrame.new(ground + Vector3.new(0, 1.5 * s, 0)), TRIM)
	box("StatuePlinthCap", Vector3.new(7.8 * s, 0.6 * s, 7.8 * s), CFrame.new(ground + Vector3.new(0, 3.1 * s, 0)), TRIM_DARK)
	if not prop("KnightStatue", ground + Vector3.new(0, 3.4 * s, 0), faceYaw, s) then
		box("StatueBody", Vector3.new(4 * s, 12 * s, 2.4 * s), CFrame.new(ground + Vector3.new(0, 9.4 * s, 0)) * CFrame.Angles(0, math.rad(faceYaw), 0), TRIM)
	end
end

-- ===== windows ===============================================================

-- a stained-glass lancet on a wall face. `face` sits at the bottom centre of the
-- opening with its LookVector pointing away from the wall (into the space it
-- shows to). Lit windows glow; unlit ones are dark leaded glass.
local function lancet(face: CFrame, w: number, h: number, palette, lit: boolean)
	local cols = w >= 9 and 3 or (w >= 4 and 2 or 1)
	local rows = math.max(2, math.floor(h / 4.5))
	local pw, ph = w / cols, h / rows
	local glass = lit and { Material = Enum.Material.Neon, Transparency = 0.32 } or { Material = Enum.Material.Glass, Transparency = 0, Reflectance = 0.25 }
	local function pane(size: Vector3, cf: CFrame, color: Color3)
		local t = { Color = lit and color or color:Lerp(Color3.new(0, 0, 0), 0.55) }
		for k, v in glass do t[k] = v end
		return box("Glass", size, cf, t, GLOW)
	end
	for c = 0, cols - 1 do
		for r = 0, rows - 1 do
			local col = palette[rng:NextInteger(1, #palette)]
			pane(Vector3.new(pw, ph, 0.2), face * CFrame.new(-w / 2 + pw * (c + 0.5), ph * (r + 0.5), -0.15), col)
		end
	end
	-- the pointed head: a diamond whose upper half closes the opening
	local d = w / math.sqrt(2)
	pane(Vector3.new(d, d, 0.2), face * CFrame.new(0, h, -0.08) * CFrame.Angles(0, 0, math.rad(45)), palette[1])
	if w >= 6 then
		local oc = face * CFrame.new(0, h + w * 0.18, -0.25)
		box("Tracery", Vector3.new(w * 0.32, w * 0.32, 0.3), oc * CFrame.Angles(0, 0, math.rad(45)), TRIM_DARK, GLOW)
		pane(Vector3.new(w * 0.2, w * 0.2, 0.3), oc * CFrame.new(0, 0, -0.05) * CFrame.Angles(0, 0, math.rad(45)), Color3.fromRGB(230, 180, 70))
	end
	local lead = { Color = Color3.fromRGB(30, 28, 32), Material = Enum.Material.Metal }
	for c = 1, cols - 1 do
		box("Lead", Vector3.new(0.35, h, 0.35), face * CFrame.new(-w / 2 + pw * c, h / 2, -0.3), lead, GLOW)
	end
	for r = 1, rows - 1 do
		box("Lead", Vector3.new(w - 0.05, 0.25, 0.26), face * CFrame.new(0, ph * r, -0.34), lead, GLOW)
	end
	-- stone frame and pointed hood
	local fw = math.max(0.8, w * 0.1)
	for _, sx in { -1, 1 } do
		box("WindowJamb", Vector3.new(fw, h, 1.2), face * CFrame.new(sx * (w / 2 + fw / 2), h / 2, -0.4), TRIM, DECOR)
		seg("WindowHood", (face * CFrame.new(sx * (w / 2 + fw), h, -0.4)).Position, (face * CFrame.new(0, h + w / 2 + fw * 1.4, -0.4)).Position,
			fw, 1.2, face.LookVector, TRIM, DECOR)
	end
	box("WindowSill", Vector3.new(w + fw * 2 - 0.1, fw, 1.6), face * CFrame.new(0, -fw / 2, -0.6), TRIM, DECOR)
end

-- a lit stained-glass window that also throws a little coloured light inwards
local function litLancet(face: CFrame, w: number, h: number, palette, lightRange: number?)
	lancet(face, w, h, palette, true)
	local anchor = light((face * CFrame.new(0, h * 0.55, -4)).Position, palette[rng:NextInteger(1, #palette)]:Lerp(Color3.new(1, 0.85, 0.65), 0.5),
		0.9, lightRange or math.clamp(h * 1.1, 16, 40))
	return anchor
end

-- a round rose window on a wall face; face.LookVector points into the space it shows to
local function rose(face: CFrame, R: number, lit: boolean)
	local glass = lit and { Material = Enum.Material.Neon, Transparency = 0.3 } or { Material = Enum.Material.Glass, Reflectance = 0.25 }
	local function tint(c: Color3) return lit and c or c:Lerp(Color3.new(0, 0, 0), 0.55) end
	local base = { Color = tint(Color3.fromRGB(26, 40, 130)) }
	for k, v in glass do base[k] = v end
	cylinder("RoseGlass", (face * CFrame.new(0, 0, -0.1)).Position, face.LookVector, 0.2, R * 2, base, GLOW)
	local n = 16
	local petals = { Color3.fromRGB(160, 26, 44), Color3.fromRGB(40, 70, 190), Color3.fromRGB(210, 160, 50), Color3.fromRGB(110, 40, 160) }
	for i = 0, n - 1 do
		local a = (i + 0.5) / n * math.pi * 2
		local cf = face * CFrame.Angles(0, 0, a) * CFrame.new(0, R * 0.62, -0.2)
		local t = { Color = tint(petals[(i % #petals) + 1]) }
		for k, v in glass do t[k] = v end
		box("RosePetal", Vector3.new(R * 0.26, R * 0.5, 0.2), cf, t, GLOW)
		local spoke = face * CFrame.Angles(0, 0, i / n * math.pi * 2) * CFrame.new(0, R * 0.62, -0.35)
		box("RoseSpoke", Vector3.new(0.5, R * 0.78, 0.4), spoke, TRIM_DARK, GLOW)
	end
	-- rings
	for _, rr in { R, R * 0.24 } do
		local m = 28
		for i = 0, m - 1 do
			local a0, a1 = i / m * math.pi * 2, (i + 1) / m * math.pi * 2
			local A = (face * CFrame.new(math.cos(a0) * rr, math.sin(a0) * rr, -0.45)).Position
			local B = (face * CFrame.new(math.cos(a1) * rr, math.sin(a1) * rr, -0.45)).Position
			seg("RoseRing", A, B, rr == R and 1.6 or 0.8, 1.2, face.LookVector, rr == R and TRIM or TRIM_DARK, GLOW)
		end
	end
	local core = { Color = tint(Color3.fromRGB(230, 180, 70)) }
	for k, v in glass do core[k] = v end
	cylinder("RoseCore", (face * CFrame.new(0, 0, -0.3)).Position, face.LookVector, 0.3, R * 0.44, core, GLOW)
end

-- a soft volumetric shaft of window light (camera-facing beam)
local function lightShaft(from: Vector3, to: Vector3, width: number, color: Color3)
	local a = P({ Name = "ShaftAnchor", Size = Vector3.new(0.2, 0.2, 0.2), Position = from, Transparency = 1,
		CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false })
	local a0 = Instance.new("Attachment"); a0.Parent = a
	local a1 = Instance.new("Attachment"); a1.WorldPosition = to; a1.Parent = a
	local b = Instance.new("Beam")
	b.Attachment0 = a0; b.Attachment1 = a1
	b.FaceCamera = true
	b.Width0 = width; b.Width1 = width * 1.6
	b.LightEmission = 1; b.LightInfluence = 0
	b.Color = ColorSequence.new(color)
	b.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.93), NumberSequenceKeypoint.new(0.5, 0.86), NumberSequenceKeypoint.new(1, 1),
	})
	b.Segments = 1
	b.Parent = a
end

-- ===== the nave ==============================================================

local PIER_ZS = {}
for k = 0, 10 do table.insert(PIER_ZS, Z_S + 18 + k * BAY) end

local function clusteredPier(x: number, z: number, height: number)
	local c = Vector3.new(x, G, z)
	box("PierBase", Vector3.new(8.5, 2.4, 8.5), CFrame.new(c + Vector3.new(0, 1.2, 0)), TRIM_DARK)
	box("PierPlinth", Vector3.new(7.4, 1.2, 7.4), CFrame.new(c + Vector3.new(0, 3, 0)), TRIM)
	box("PierCore", Vector3.new(5, height, 5), CFrame.new(c + Vector3.new(0, height / 2, 0)), ASHLAR_IN)
	for _, o in { Vector3.new(2.6, 0, 0), Vector3.new(-2.6, 0, 0), Vector3.new(0, 0, 2.6), Vector3.new(0, 0, -2.6) } do
		cylinder("PierShaft", c + o + Vector3.new(0, height / 2, 0), Vector3.yAxis, height - 4, 2.4, TRIM)
	end
	box("PierCapital", Vector3.new(7.6, 1.6, 7.6), CFrame.new(c + Vector3.new(0, height - 1.4, 0)), TRIM)
	box("PierCapitalBand", Vector3.new(7.9, 0.5, 7.9), CFrame.new(c + Vector3.new(0, height - 2.4, 0)), GOLDS)
	box("PierAbacus", Vector3.new(8.4, 1, 8.4), CFrame.new(c + Vector3.new(0, height, 0)), TRIM_DARK)
end

local function buildFloor()
	local hw = AISLE
	local x0, x1 = -hw, hw
	local holeX, holeZ0, holeZ1 = STAIR_HW, RIFT_Z - STAIR_HD, RIFT_Z + STAIR_HD
	local function slab(cx, cz, sx, sz, style)
		if sx <= 0 or sz <= 0 then return end
		box("HallFloor", Vector3.new(sx, 2, sz), CFrame.new(ORIGIN.X + cx, FLOOR_Y, ORIGIN.Z + cz), style)
	end
	-- nave (light marble) around the rift
	slab(0, (Z_S + holeZ0) / 2, NAVE * 2, holeZ0 - Z_S, FLOORS)
	slab(0, (holeZ1 + Z_N) / 2, NAVE * 2, Z_N - holeZ1, FLOORS)
	for _, s in { -1, 1 } do
		slab(s * (holeX + (NAVE - holeX) / 2), RIFT_Z, NAVE - holeX, STAIR_HD * 2, FLOORS)
		-- aisles (darker)
		slab(s * (NAVE + (hw - NAVE) / 2), (Z_S + Z_N) / 2, hw - NAVE, Z_N - Z_S, FLOORS_DARK)
	end
	-- apse floor (a little beyond the walls; the terrain hides the corners)
	slab(0, Z_N + APSE_R / 2 + 2, APSE_R * 2 + 4, APSE_R + 4, FLOORS)
	-- inlaid border strips down the nave
	for _, s in { -1, 1 } do
		box("FloorInlay", Vector3.new(1.2, 0.1, Z_N - Z_S), CFrame.new(s * (NAVE - 6), G + 0.05, (Z_S + Z_N) / 2), GOLDS, GLOW)
	end
	-- carpet runner: door to rift, rift to the throne. Nothing here is solid, so
	-- it is all sunk into the floor with a hair showing, or feet vanish in it.
	local function runner(z0: number, z1: number)
		local len, mid = z1 - z0, (z0 + z1) / 2
		box("Carpet", Vector3.new(14, 0.3, len - 0.2), CFrame.new(0, G - 0.1, mid), { Color = CARPET, Material = Enum.Material.Fabric }, GLOW)
		for _, s in { -1, 1 } do
			box("CarpetTrim", Vector3.new(1, 0.3, len - 0.1), CFrame.new(s * 6.6, G - 0.06, mid), GOLDS, GLOW)
		end
	end
	runner(Z_S + 2, holeZ0 - 4)
	runner(holeZ1 + 4, Z_N + 14)
	-- a gold rose medallion where heroes arrive
	local sp = Hub.points.spawn
	cylinder("ArrivalSeal", Vector3.new(sp.X, G + 0.07, sp.Z), Vector3.yAxis, 0.1, 13, GOLDS, GLOW)
	cylinder("ArrivalSealInner", Vector3.new(sp.X, G + 0.1, sp.Z), Vector3.yAxis, 0.1, 10.6, { Color = CARPET, Material = Enum.Material.Fabric }, GLOW)
	for i = 0, 3 do
		box("ArrivalStar", Vector3.new(9, 0.1, 1.2), CFrame.new(sp.X, G + 0.13 + i * 0.015, sp.Z) * CFrame.Angles(0, i * math.pi / 4, 0), GOLDS, GLOW)
	end
end

local function buildArcades()
	local springY = G + ARC_SPRING
	for _, sx in { -1, 1 } do
		local x = ORIGIN.X + sx * NAVE
		for i, z in PIER_ZS do
			clusteredPier(x, z, ARC_SPRING)
			-- a slender shaft running up the nave face to carry the vault rib
			cylinder("VaultShaft", Vector3.new(x - sx * 2.9, G + (ARC_SPRING + VAULT_SPRING) / 2, z), Vector3.yAxis, VAULT_SPRING - ARC_SPRING, 1.8, TRIM)
			box("VaultShaftCap", Vector3.new(3, 1.2, 3), CFrame.new(x - sx * 2.9, G + VAULT_SPRING - 0.45, z), GOLDS)
			if i < #PIER_ZS then
				local zm = z + BAY / 2
				local base = CFrame.fromMatrix(Vector3.new(x, springY, zm), Vector3.zAxis, Vector3.yAxis)
				arch("ArcadeArch", base, BAY / 2 - 3, ARC_RISE, 2.2, 4.4, 7, TRIM)
				spandrels("ArcadeWall", base, BAY / 2 - 2, ARC_RISE + 1, BAY / 2, ARC_RISE, 3.8, 7, ASHLAR_IN)
			end
		end
		-- solid end bays (before the first pier / after the last)
		local first, last = PIER_ZS[1], PIER_ZS[#PIER_ZS]
		box("NaveEndWall", Vector3.new(4, ARC_SPRING + ARC_RISE, first - Z_S), CFrame.new(x, G + (ARC_SPRING + ARC_RISE) / 2, (Z_S + first) / 2), ASHLAR_IN)
		box("NaveEndWall", Vector3.new(4, ARC_SPRING + ARC_RISE, Z_N - last), CFrame.new(x, G + (ARC_SPRING + ARC_RISE) / 2, (last + Z_N) / 2), ASHLAR_IN)

		-- upper wall: triforium band and clerestory
		local upH = WALL_TOP - (ARC_SPRING + ARC_RISE)
		box("NaveUpperWall", Vector3.new(4, upH, Z_N - Z_S), CFrame.new(x, G + ARC_SPRING + ARC_RISE + upH / 2, (Z_S + Z_N) / 2), ASHLAR_IN)
		for _, y in { ARC_SPRING + ARC_RISE, TRI_TOP, VAULT_SPRING } do
			box("StringCourse", Vector3.new(1.6, 1.2, Z_N - Z_S), CFrame.new(x - sx * 2.6, G + y, (Z_S + Z_N) / 2), TRIM)
		end
		for i = 1, #PIER_ZS - 1 do
			local zm = PIER_ZS[i] + BAY / 2
			local inner = CFrame.lookAt(Vector3.new(x - sx * 2.05, 0, zm), Vector3.new(x - sx * 10, 0, zm))
			-- blind triforium arcade: four dark lancets
			for k = -1.5, 1.5 do
				lancet(inner * CFrame.new(k * 4.6, G + ARC_SPRING + ARC_RISE + 3, 0), 3, 9, { Color3.fromRGB(40, 34, 44) }, false)
			end
			-- clerestory: tall lit glass, sunlit on the west side
			litLancet(inner * CFrame.new(0, G + CLER_BOT, 0), 11, CLER_H, GLASS)
			-- outside face: dark glass above the aisle roofs
			local outer = CFrame.lookAt(Vector3.new(x + sx * 2.05, 0, zm), Vector3.new(x + sx * 10, 0, zm))
			lancet(outer * CFrame.new(0, G + CLER_BOT, 0), 11, CLER_H, GLASS, false)
			-- banners hang in front of alternate piers, under the clerestory
			if i % 2 == 1 and math.abs(PIER_ZS[i] - RIFT_Z) > 20 then
				banner(Vector3.new(x - sx * 4.4, G + TRI_TOP - 1, PIER_ZS[i]), 20, 7, (sx < 0) and BANNER_RED or BANNER_BLUE, Vector3.new(-sx, 0, 0))
			end
		end
	end
end

local function buildVault()
	local span = NAVE - 2 -- inner face of the nave walls
	local len = Z_N - Z_S
	local base = CFrame.fromMatrix(Vector3.new(0, G + VAULT_SPRING, (Z_S + Z_N) / 2), Vector3.xAxis, Vector3.yAxis)
	arch("Vault", base, span, VAULT_RISE, 2, len, 10, ASHLAR_IN)
	for _, z in PIER_ZS do
		local rb = CFrame.fromMatrix(Vector3.new(0, G + VAULT_SPRING, z), Vector3.xAxis, Vector3.yAxis)
		arch("VaultRib", rb, span - 1.2, VAULT_RISE - 1.4, 2, 2.4, 10, TRIM)
		box("VaultBoss", Vector3.new(3.4, 3.4, 3.4), CFrame.new(0, G + VAULT_SPRING + VAULT_RISE - 2.2, z) * CFrame.Angles(0, math.rad(45), 0), GOLDS, DECOR)
	end
	box("RidgeRib", Vector3.new(2, 1.6, len), CFrame.new(0, G + VAULT_SPRING + VAULT_RISE - 1.6, (Z_S + Z_N) / 2), TRIM, DECOR)
	-- diagonal ribs across each bay, laid on the vault as straight chords
	local pts = archProfile(span - 1.2, VAULT_RISE - 1.4, 10)
	for i = 1, #PIER_ZS - 1 do
		local z0, z1 = PIER_ZS[i], PIER_ZS[i + 1]
		for _, s in { 1, -1 } do
			local prev = nil
			for k = 1, #pts do
				local f = (k - 1) / (#pts - 1)
				local p = pts[k]
				local zz = z0 + (z1 - z0) * (s > 0 and f / 2 or 1 - f / 2)
				local q = Vector3.new(-p.X * (s), G + VAULT_SPRING + p.Y - 0.6, zz)
				local q2 = Vector3.new(p.X * (s), G + VAULT_SPRING + p.Y - 0.6, zz)
				if prev then
					seg("VaultDiagonal", prev[1], q, 1.4, 1.4, (q - prev[1]):Cross(Vector3.yAxis).Unit, TRIM, DECOR)
					seg("VaultDiagonal", prev[2], q2, 1.4, 1.4, (q2 - prev[2]):Cross(Vector3.yAxis).Unit, TRIM, DECOR)
				end
				prev = { q, q2 }
			end
		end
	end
end

local function buildAisles()
	for _, sx in { -1, 1 } do
		local xIn = ORIGIN.X + sx * AISLE
		local xm = ORIGIN.X + sx * (NAVE + AISLE) / 2
		-- outer wall
		box("AisleWall", Vector3.new(WALL_T, AISLE_CEIL + 6, Z_N - Z_S + WALL_T * 2),
			CFrame.new(xIn + sx * WALL_T / 2, G + (AISLE_CEIL + 6) / 2, (Z_S + Z_N) / 2), ASHLAR)
		box("AisleWallInner", Vector3.new(0.4, AISLE_CEIL - 0.1, Z_N - Z_S - 0.2), CFrame.new(xIn - sx * 0.2, G + AISLE_CEIL / 2, (Z_S + Z_N) / 2), ASHLAR_IN, DECOR)
		box("AisleCeiling", Vector3.new(AISLE - NAVE, 2, Z_N - Z_S), CFrame.new(xm, G + AISLE_CEIL + 1, (Z_S + Z_N) / 2), ASHLAR_IN)
		box("AisleDado", Vector3.new(1, 3, Z_N - Z_S), CFrame.new(xIn - sx * 0.5, G + 1.5, (Z_S + Z_N) / 2), TRIM_DARK)
		-- north wall closing the aisle
		box("AisleEndWall", Vector3.new(AISLE - NAVE, AISLE_CEIL + 6, WALL_T), CFrame.new(xm, G + (AISLE_CEIL + 6) / 2, Z_N + WALL_T / 2), ASHLAR)
		for i, z in PIER_ZS do
			-- transverse arch across the aisle, half-column on the wall
			local base = CFrame.fromMatrix(Vector3.new(xm, G + 30, z), Vector3.xAxis, Vector3.yAxis)
			arch("AisleArch", base, (AISLE - NAVE) / 2 - 1, 15, 1.8, 2.4, 6, TRIM)
			cylinder("WallShaft", Vector3.new(xIn - sx * 1, G + 15, z), Vector3.yAxis, 30, 2, TRIM)
			box("WallShaftCap", Vector3.new(2.6, 1, 3), CFrame.new(xIn - sx * 1.2, G + 30, z), GOLDS)
			if i < #PIER_ZS then
				local zm = z + BAY / 2
				local inner = CFrame.lookAt(Vector3.new(xIn - sx * 0.45, 0, zm), Vector3.new(xIn - sx * 10, 0, zm))
				litLancet(inner * CFrame.new(0, G + 16, 0), 9, 18, GLASS, 26)
				local outer = CFrame.lookAt(Vector3.new(xIn + sx * (WALL_T + 0.05), 0, zm), Vector3.new(xIn + sx * 20, 0, zm))
				lancet(outer * CFrame.new(0, G + 16, 0), 9, 18, GLASS, false)
				-- evening sun slants in through the west aisle
				if sx < 0 then
					local from = Vector3.new(xIn + 1, G + 28, zm)
					lightShaft(from, from + Vector3.new(34, -27, 14), 7, Color3.fromRGB(255, 206, 140))
				end
			end
		end
	end
	-- sun through the west clerestory
	for i = 1, #PIER_ZS - 1, 2 do
		local zm = PIER_ZS[i] + BAY / 2
		local from = Vector3.new(-NAVE + 2, G + CLER_BOT + 8, zm)
		lightShaft(from, from + Vector3.new(58, -70, 22), 9, Color3.fromRGB(255, 214, 150))
	end
end

local function buildWestFront()
	local inner, outer = Z_S, FRONT
	local thick = inner - outer
	local zc = (inner + outer) / 2
	local DOOR_A, DOOR_SPRING, DOOR_R = 10, 20, 12
	-- wall around the portal
	local sideW = NAVE + 4 - DOOR_A
	for _, s in { -1, 1 } do
		box("FrontWall", Vector3.new(sideW, WALL_TOP, thick), CFrame.new(s * (DOOR_A + sideW / 2), G + WALL_TOP / 2, zc), ASHLAR)
		box("FrontWallInner", Vector3.new(sideW - 0.2, WALL_TOP - 0.2, 0.4), CFrame.new(s * (DOOR_A + sideW / 2), G + WALL_TOP / 2, inner + 0.2), ASHLAR_IN, DECOR)
		box("DoorJamb", Vector3.new(0.4, DOOR_SPRING, thick + 0.12), CFrame.new(s * (DOOR_A + 0.12), G + DOOR_SPRING / 2, zc), TRIM)
	end
	local base = CFrame.fromMatrix(Vector3.new(0, G + DOOR_SPRING, zc), Vector3.xAxis, Vector3.yAxis)
	spandrels("FrontWall", base, DOOR_A, DOOR_R, DOOR_A, WALL_TOP - DOOR_SPRING, thick, 8, ASHLAR)
	-- aisle sections of the front (behind the towers outside)
	for _, s in { -1, 1 } do
		box("FrontWall", Vector3.new(AISLE + WALL_T - NAVE - 4 - 0.3, AISLE_CEIL + 6 - 0.2, thick - 0.1), CFrame.new(s * (NAVE + 4 + (AISLE + WALL_T - NAVE - 4) / 2), G + (AISLE_CEIL + 6) / 2, zc), ASHLAR)
	end
	-- the portal: stepped archivolts with jamb columns
	for k = 0, 3 do
		local a = DOOR_A + 1 + k * 2.4
		local zk = outer - 0.8 - k * 1.6
		local b = CFrame.fromMatrix(Vector3.new(0, G + DOOR_SPRING, zk), Vector3.xAxis, Vector3.yAxis)
		arch("Archivolt", b, a, DOOR_R + k * 2.4, 2.4, 1.8 + k * 0.2, 8, (k % 2 == 0) and TRIM or ASHLAR)
		for _, s in { -1, 1 } do
			box("PortalJamb", Vector3.new(2.4, DOOR_SPRING, 1.8 + 1.6 * k), CFrame.new(s * (a + 1.2), G + DOOR_SPRING / 2, outer - (1.8 + 1.6 * k) / 2), ASHLAR)
			cylinder("PortalColumn", Vector3.new(s * (a + 1.2), G + DOOR_SPRING / 2, zk - 1.2), Vector3.yAxis, DOOR_SPRING - 2, 1.6, TRIM)
			box("PortalCapital", Vector3.new(2.6, 1, 2.6), CFrame.new(s * (a + 1.2), G + DOOR_SPRING - 0.4, zk - 1.2 - k * 0.03), GOLDS)
		end
		if k == 3 then
			-- a projecting porch around the outermost archivolt
			local depth = 1.8 + 1.6 * k + 0.8
			local pb = CFrame.fromMatrix(Vector3.new(0, G + DOOR_SPRING, outer - depth / 2), Vector3.xAxis, Vector3.yAxis)
			local rr = DOOR_R + k * 2.4
			spandrels("PortalSurround", pb, a + 2.2, rr + 2.2, a + 4.6, rr + 3.4, depth, 6, ASHLAR)
			for _, s in { -1, 1 } do
				box("PortalPier", Vector3.new(2.4, DOOR_SPRING - 0.1, depth - 0.1), CFrame.new(s * (a + 3.4), G + (DOOR_SPRING - 0.1) / 2, outer - depth / 2 - 0.05), ASHLAR)
				pyramid("PortalPinnacle", Vector3.new(s * (a + 3.4), G + DOOR_SPRING + rr + 3.4, outer - depth / 2), 1.6, 8, ROOF)
			end
		end
	end
	-- doors swung open into the hall
	for _, s in { -1, 1 } do
		local hinge = Vector3.new(s * DOOR_A, G, inner)
		local cf = CFrame.new(hinge) * CFrame.Angles(0, -s * math.rad(72), 0)
		box("Door", Vector3.new(DOOR_A, DOOR_SPRING - 0.2, 1), cf * CFrame.new(-s * DOOR_A / 2, (DOOR_SPRING - 0.2) / 2, 0.5), { Color = Color3.fromRGB(70, 44, 28), Material = Enum.Material.WoodPlanks })
		for _, y in { 4, 12, 20 } do
			box("DoorStrap", Vector3.new(DOOR_A - 1, 0.6, 1.2), cf * CFrame.new(-s * DOOR_A / 2, y, 0.5), { Color = Color3.fromRGB(34, 32, 36), Material = Enum.Material.Metal }, DECOR)
		end
	end
	-- rose window, both faces
	rose(CFrame.lookAt(Vector3.new(0, G + 70, inner + 0.05), Vector3.new(0, G + 70, inner + 10)), 18, true)
	rose(CFrame.lookAt(Vector3.new(0, G + 70, outer - 0.05), Vector3.new(0, G + 70, outer - 10)), 18, false)
	light(Vector3.new(0, G + 66, inner + 10), Color3.fromRGB(170, 140, 230), 1.4, 46)
	-- gallery of kings across the front
	box("KingsLedge", Vector3.new(NAVE * 2 + 6, 1.6, 5), CFrame.new(0, G + 44, outer - 2.5), TRIM)
	for i = -2, 2 do
		if i ~= 0 then
			statue(Vector3.new(i * 13, G + 44.8, outer - 2.6), 180, 0.42)
		end
	end
	box("FrontCornice", Vector3.new(NAVE * 2 + 8, 1.6, 3), CFrame.new(0, G + 92.15, outer - 1.5), TRIM)
	-- open arcaded gallery and the gable
	for k = -6, 6 do
		box("GalleryColumn", Vector3.new(1.4, 7, 1.4), CFrame.new(k * 5.6, G + 96.5, outer - 1.6), TRIM)
	end
	box("GalleryRail", Vector3.new(NAVE * 2 + 8, 1.4, 3), CFrame.new(0, G + 100.7, outer - 1.5), TRIM)
	gable("FrontGable", Vector3.new(0, G + WALL_TOP, zc), Vector3.xAxis, NAVE + 6, ROOF_RIDGE - WALL_TOP, thick, ASHLAR)
	lancet(CFrame.lookAt(Vector3.new(0, 0, outer - 0.05), Vector3.new(0, 0, outer - 10)) * CFrame.new(0, G + 108, 0), 6, 16, GLASS, false)
	box("GableCross", Vector3.new(1.2, 10, 1.2), CFrame.new(0, G + ROOF_RIDGE + 5, zc), GOLDS)
	box("GableCross", Vector3.new(6, 1.3, 1.3), CFrame.new(0, G + ROOF_RIDGE + 7, zc), GOLDS)
	-- portal lanterns
	for _, s in { -1, 1 } do
		brazier(Vector3.new(s * 22, G, outer - 8), 1.3)
	end
end

local function tower(cx: number)
	local x0, z0 = cx, FRONT - 16 -- centre of the tower
	local half = 18
	local H = 136
	box("Tower", Vector3.new(half * 2, H, half * 2), CFrame.new(x0, G + H / 2, z0), ASHLAR)
	-- corner buttresses that step back as they rise
	for _, cxs in { -1, 1 } do
		for _, czs in { -1, 1 } do
			for k, step in { { 0, 60, 6 }, { 60, 104, 4.6 }, { 104, H + 6, 3.4 } } do
				local y0, y1, w = step[1], step[2], step[3]
				box("TowerButtress", Vector3.new(w, y1 - y0, w), CFrame.new(x0 + cxs * (half + w / 2 - 1), G + (y0 + y1) / 2, z0 + czs * (half + w / 2 - 1)), ASHLAR)
				if k == 3 then
					pyramid("TowerPinnacle", Vector3.new(x0 + cxs * (half + w / 2 - 1), G + y1, z0 + czs * (half + w / 2 - 1)), w / 2 + 0.4, 16, ROOF)
					box("PinnacleFinial", Vector3.new(0.8, 3, 0.8), CFrame.new(x0 + cxs * (half + w / 2 - 1), G + y1 + 17, z0 + czs * (half + w / 2 - 1)), GOLDS)
				end
			end
		end
	end
	for _, y in { 44, 92, H } do
		box("TowerCourse", Vector3.new(half * 2 + 2, 1.6, half * 2 + 2), CFrame.new(x0, G + y, z0), TRIM)
	end
	-- windows: a lit one low on the front, tall dark belfry openings up top
	local faces = {
		CFrame.lookAt(Vector3.new(x0, 0, z0 - half - 0.05), Vector3.new(x0, 0, z0 - half - 10)),
		CFrame.lookAt(Vector3.new(x0 + (cx > 0 and half or -half) + (cx > 0 and 0.05 or -0.05), 0, z0), Vector3.new(x0 + (cx > 0 and 100 or -100), 0, z0)),
	}
	for i, f in faces do
		lancet(f * CFrame.new(0, G + 52, 0), 8, 30, GLASS, false)
		for k = -1, 1, 2 do
			lancet(f * CFrame.new(k * 6, G + 100, 0), 5, 26, { Color3.fromRGB(30, 28, 34) }, false)
		end
		if i == 1 then lancet(f * CFrame.new(0, G + 14, 0), 6, 18, GLASS_WARM, true) end
	end
	-- parapet and spire
	for k = -3, 3 do
		for _, sd in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
			local px = x0 + (sd[1] ~= 0 and sd[1] * (half + 0.4) or k * 5)
			local pz = z0 + (sd[2] ~= 0 and sd[2] * (half + 0.4) or k * 5)
			box("Merlon", Vector3.new(2.4, 4, 2.4), CFrame.new(px, G + H + 2.8, pz), ASHLAR)
		end
	end
	pyramid("Spire", Vector3.new(x0, G + H, z0), half - 2, 96, ROOF)
	-- spire lucarnes
	for i = 0, 3 do
		local cf = CFrame.new(x0, G + H + 22, z0) * CFrame.Angles(0, i * math.pi / 2, 0) * CFrame.new(0, 0, -(half - 6))
		box("Lucarne", Vector3.new(4, 8, 4), cf, ASHLAR)
		pyramid("LucarneRoof", (cf * CFrame.new(0, 4, 0)).Position, 2.6, 6, ROOF)
	end
	box("SpireFinial", Vector3.new(1.2, 10, 1.2), CFrame.new(x0, G + H + 100, z0), GOLDS)
	box("SpireFinialBar", Vector3.new(5, 1, 1), CFrame.new(x0, G + H + 102, z0), GOLDS)
	local beacon = flame(Vector3.new(x0, G + H + 106, z0), 1.6)
	beacon.Color = Color3.fromRGB(255, 200, 120)
end

local function buildRoofs()
	local len = Z_N - FRONT + 2
	local zc = (FRONT + Z_N) / 2
	local rise = ROOF_RIDGE - WALL_TOP
	local run = NAVE + 6
	for _, s in { -1, 1 } do
		local a = Vector3.new(s * run, G + WALL_TOP, zc)
		local b = Vector3.new(0, G + ROOF_RIDGE, zc)
		local out = Vector3.new(s * rise, run, 0).Unit
		local along = (b - a).Unit
		seg("NaveRoof", a - along * 3 + out, b + along * 0.6 + out, 2, len, Vector3.zAxis, ROOF)
		-- aisle lean-tos
		local a2 = Vector3.new(s * (AISLE + WALL_T + 3), G + AISLE_CEIL + 5, (Z_S + Z_N) / 2)
		local b2 = Vector3.new(s * (NAVE + 2), G + TRI_TOP + 2, (Z_S + Z_N) / 2)
		seg("AisleRoof", a2, b2, 1.6, Z_N - Z_S + WALL_T * 2, Vector3.zAxis, ROOF)
		box("WallCornice", Vector3.new(2.4, 1.4, len), CFrame.new(s * (NAVE + 2.6), G + WALL_TOP - 0.45, zc), TRIM)
	end
	box("RoofRidge", Vector3.new(1.4, 1.4, len - 4), CFrame.new(0, G + ROOF_RIDGE + 1.2, zc), GOLDS)
	-- hipped end over the apse
	for k = 0, 1 do
		local cf = CFrame.new(0, G + WALL_TOP, Z_N) * CFrame.Angles(0, k * math.pi / 2, 0) * CFrame.new(-run / 2, rise / 2, run / 2)
		box("ApseRoof", Vector3.new(run, rise, run), cf, ROOF, nil, "CornerWedgePart")
	end
	-- flèche over the rift
	local fz = RIFT_Z
	box("FlecheBase", Vector3.new(10, 14, 10), CFrame.new(0, G + ROOF_RIDGE + 6, fz), ASHLAR)
	for i = 0, 3 do
		box("FlecheOpening", Vector3.new(4, 9, 0.4), CFrame.new(0, G + ROOF_RIDGE + 7, fz) * CFrame.Angles(0, i * math.pi / 2, 0) * CFrame.new(0, 0, -5.1),
			{ Color = Color3.fromRGB(150, 96, 220), Material = Enum.Material.Neon, Transparency = 0.2 }, GLOW)
	end
	pyramid("Fleche", Vector3.new(0, G + ROOF_RIDGE + 13, fz), 5.5, 46, ROOF)
	box("FlecheFinial", Vector3.new(0.8, 6, 0.8), CFrame.new(0, G + ROOF_RIDGE + 62, fz), GOLDS)
end

local function buildButtresses()
	for _, sx in { -1, 1 } do
		local xo = sx * (AISLE + WALL_T)
		for _, z in PIER_ZS do
			box("Buttress", Vector3.new(10, AISLE_CEIL + 14, 5), CFrame.new(xo + sx * 5, G + (AISLE_CEIL + 14) / 2, z), ASHLAR)
			box("ButtressStep", Vector3.new(6, 6, 5.4), CFrame.new(xo + sx * 9, G + 26, z) * CFrame.Angles(0, 0, sx * math.rad(30)), ASHLAR)
			pyramid("ButtressPinnacle", Vector3.new(xo + sx * 5, G + AISLE_CEIL + 14, z), 2.8, 14, ROOF)
			box("PinnacleFinial", Vector3.new(0.6, 2.4, 0.6), CFrame.new(xo + sx * 5, G + AISLE_CEIL + 29, z), GOLDS)
			-- flying buttress to the clerestory
			seg("FlyingButtress", Vector3.new(xo + sx * 2, G + AISLE_CEIL + 10, z), Vector3.new(sx * (NAVE + 2), G + VAULT_SPRING - 4, z), 2.6, 2.8, Vector3.zAxis, ASHLAR)
			seg("FlyingButtressCap", Vector3.new(xo + sx * 2, G + AISLE_CEIL + 11.8, z), Vector3.new(sx * (NAVE + 2), G + VAULT_SPRING - 2.2, z), 0.8, 3.2, Vector3.zAxis, TRIM)
			prop("Gargoyle", Vector3.new(xo + sx * 8.6, G + AISLE_CEIL + 14, z), sx > 0 and -90 or 90, 1.2)
		end
	end
end

local function buildApse()
	local cz = Z_N
	local function vertex(k: number, r: number)
		local a = math.rad(k * 36)
		return Vector3.new(math.cos(a) * r, 0, cz + math.sin(a) * r)
	end
	for k = 0, 4 do
		local v0, v1 = vertex(k, APSE_R), vertex(k + 1, APSE_R)
		local mid = (v0 + v1) / 2
		local len = (v1 - v0).Magnitude + 1.5
		local inward = (Vector3.new(0, 0, cz) - mid).Unit
		local cf = CFrame.lookAt(mid + Vector3.new(0, G + WALL_TOP / 2, 0), mid + Vector3.new(0, G + WALL_TOP / 2, 0) + inward)
		box("ApseWall", Vector3.new(len, WALL_TOP, 4), cf, ASHLAR)
		local face = CFrame.lookAt(mid + inward * 2.05, mid + inward * 12)
		litLancet(face * CFrame.new(0, G + 16, 0), 11, 52, GLASS_WARM, 36)
		lancet(CFrame.lookAt(mid - inward * 2.05, mid - inward * 12) * CFrame.new(0, G + 16, 0), 11, 52, GLASS_WARM, false)
		box("ApseCourse", Vector3.new(len, 1.2, 1.6), cf * CFrame.new(0, 12 - WALL_TOP / 2, -2.6), TRIM)
		-- sunlight pours in from the high windows on to the dais
		lightShaft((face * CFrame.new(0, G + 50, -2)).Position, Vector3.new(0, G + 4, cz + 24), 8, Color3.fromRGB(255, 196, 120))
	end
	for k = 1, 4 do
		local v = vertex(k, APSE_R)
		local out = (v - Vector3.new(0, 0, cz)).Unit
		local p = v + out * 5
		box("ApseButtress", Vector3.new(5, AISLE_CEIL + 20, 10), CFrame.lookAt(p + Vector3.new(0, G + (AISLE_CEIL + 20) / 2, 0), p + Vector3.new(0, G + (AISLE_CEIL + 20) / 2, 0) + out), ASHLAR)
		pyramid("ApsePinnacle", p + Vector3.new(0, G + AISLE_CEIL + 20, 0), 3, 16, ROOF)
		cylinder("ApseShaft", v - out * 3 + Vector3.new(0, G + VAULT_SPRING / 2, 0), Vector3.yAxis, VAULT_SPRING, 1.8, TRIM)
	end
	-- fan vault: the nave's vault profile swept round the apse
	local pts = archProfile(NAVE - 2, VAULT_RISE, 10)
	local steps = 16
	for k = 0, steps - 1 do
		local a0 = math.pi * k / steps
		local am = math.pi * (k + 0.5) / steps
		local dirm = Vector3.new(math.cos(am), 0, math.sin(am))
		local tang = Vector3.new(-math.sin(am), 0, math.cos(am))
		for i = 1, #pts - 1 do
			local p0, p1 = pts[i], pts[i + 1]
			local r0, r1 = -p0.X, -p1.X
			local A = Vector3.new(0, G + VAULT_SPRING + p0.Y, cz) + dirm * r0 + Vector3.new(0, 1, 0)
			local B = Vector3.new(0, G + VAULT_SPRING + p1.Y, cz) + dirm * r1 + Vector3.new(0, 1, 0)
			local w = math.max((r0 + r1) / 2 * (math.pi / steps) * 1.15, 1)
			seg("ApseVault", A, B, 2, w, tang, ASHLAR_IN)
		end
		if k % 3 == 0 or k == steps - 1 then
			local ar = (k == steps - 1) and math.pi or a0
			local dir = Vector3.new(math.cos(ar), 0, math.sin(ar))
			for i = 1, #pts - 1 do
				local p0, p1 = pts[i], pts[i + 1]
				seg("ApseRib", Vector3.new(0, G + VAULT_SPRING + p0.Y - 0.4, cz) + dir * -p0.X, Vector3.new(0, G + VAULT_SPRING + p1.Y - 0.4, cz) + dir * -p1.X,
					1.6, 1.6, Vector3.new(-dir.Z, 0, dir.X), TRIM, DECOR)
			end
		end
	end
	-- the throne dais
	local tz = Hub.points.throne.Z
	for i = 0, 3 do
		box("DaisStep", Vector3.new(44 - i * 8, 1.5, 26 - i * 5), CFrame.new(0, G + 0.75 + i * 1.5, tz - 2 + i * 1.5), i % 2 == 0 and TRIM or FLOORS)
	end
	box("DaisCarpet", Vector3.new(14, 0.3, 10), CFrame.new(0, G + 5.9, tz + 3), { Color = CARPET, Material = Enum.Material.Fabric }, GLOW)
	if not prop("Throne", Vector3.new(0, G + 6, tz + 5), 180, 1.5) then
		box("ThroneBack", Vector3.new(10, 18, 2), CFrame.new(0, G + 15, tz + 8), TRIM_DARK)
	end
	for _, s in { -1, 1 } do
		statue(Vector3.new(s * 19, G + 1.5, tz - 4), 180, 0.9)
		candelabra(Vector3.new(s * 9, G + 6, tz + 1), 0)
		brazier(Vector3.new(s * 16, G, tz - 16), 1.3)
	end
	light(Vector3.new(0, G + 26, tz - 4), Color3.fromRGB(255, 190, 120), 2.2, 50, true)
end

local function buildRift()
	local cx, cz = 0, RIFT_Z
	local topY = G
	local southZ, northZ = cz - STAIR_HD, cz + STAIR_HD
	local DROP = 46
	local rock = { Color = Color3.fromRGB(36, 30, 44), Material = Enum.Material.Basalt }
	box("VoidFloor", Vector3.new(STAIR_HW * 2 - 2.2, 4, STAIR_HD * 2 - 2.2), CFrame.new(cx, topY - DROP, cz), { Color = Color3.new(0, 0, 0), Material = Enum.Material.SmoothPlastic })
	box("PitWall", Vector3.new(2, DROP, STAIR_HD * 2 + 2), CFrame.new(cx - STAIR_HW, topY - DROP / 2 - 0.3, cz), rock)
	box("PitWall", Vector3.new(2, DROP, STAIR_HD * 2 + 2), CFrame.new(cx + STAIR_HW, topY - DROP / 2 - 0.3, cz), rock)
	box("PitWall", Vector3.new(STAIR_HW * 2 - 2.1, DROP - 0.1, 2), CFrame.new(cx, topY - DROP / 2 - 0.3, northZ), rock)
	box("PitWall", Vector3.new(STAIR_HW * 2 - 2.1, DROP - 0.1, 2), CFrame.new(cx, topY - DROP / 2 - 0.3, southZ), rock)
	local capY = topY - (5 * 2.4) - 4
	local cap = box("VoidCap", Vector3.new(STAIR_HW * 2 - 1, 0.4, STAIR_HD * 2 - 1), CFrame.new(cx, capY, cz + 3),
		{ Color = Color3.fromRGB(46, 20, 74), Material = Enum.Material.Neon, Transparency = 0.3 })
	local glow = Instance.new("PointLight")
	glow.Color = Color3.fromRGB(160, 100, 240); glow.Brightness = 3; glow.Range = 44; glow.Parent = cap
	local mist = Instance.new("ParticleEmitter")
	mist.Texture = "rbxasset://textures/particles/smoke_main.dds"
	mist.Color = ColorSequence.new(Color3.fromRGB(150, 100, 210), Color3.fromRGB(50, 26, 80))
	mist.LightEmission = 0.5
	mist.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 4), NumberSequenceKeypoint.new(1, 11) })
	mist.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.3, 0.7), NumberSequenceKeypoint.new(1, 1) })
	mist.Lifetime = NumberRange.new(5, 7); mist.Rate = 8
	mist.Speed = NumberRange.new(2, 4); mist.SpreadAngle = Vector2.new(25, 25)
	mist.EmissionDirection = Enum.NormalId.Top
	mist.Parent = cap
	local motes = Instance.new("ParticleEmitter")
	motes.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	motes.Color = ColorSequence.new(Color3.fromRGB(200, 160, 255))
	motes.LightEmission = 1
	motes.Size = NumberSequence.new(0.35, 0)
	motes.Lifetime = NumberRange.new(6, 9); motes.Rate = 14
	motes.Speed = NumberRange.new(3, 6); motes.SpreadAngle = Vector2.new(20, 20)
	motes.EmissionDirection = Enum.NormalId.Top
	motes.Parent = cap
	-- a faint column of dusk rising out of the rift up into the vault
	lightShaft(Vector3.new(cx, capY, cz), Vector3.new(cx, G + 120, cz), 22, Color3.fromRGB(150, 100, 230))
	for i = 0, 4 do
		local y = topY - i * 2.4 - 1.2
		box("GreatStep", Vector3.new(STAIR_HW * 2 - 1, 2.4, 5), CFrame.new(cx, y, southZ + 2.5 + i * 5), FLOORS)
		box("StepNosing", Vector3.new(STAIR_HW * 2 - 1.1, 0.5, 0.6), CFrame.new(cx, y + 1.25, southZ + 0.2 + i * 5), GOLDS, GLOW)
	end
	-- violet crystals growing out of the pit walls
	if asset("Crystals") then
		for _, c in { { -11, 13, 20 }, { 11, 13, 200 }, { 0, 15, 90 } } do
			prop("Crystals", Vector3.new(cx + c[1], capY - 1, cz + c[2]), c[3], 1.3)
		end
	end
	-- kerb, balustrade, newels
	local function kerb(sx, sz, px, pz, h)
		h = h or 1.4
		box("RiftKerb", Vector3.new(sx, h, sz), CFrame.new(px, topY + h / 2, pz), TRIM_DARK)
	end
	kerb(STAIR_HW * 2 + 8, 3, cx, northZ + 1.5)
	kerb(STAIR_HW * 2 + 8, 3, cx, southZ - 1.5)
	for _, sx in { -1, 1 } do kerb(2.96, STAIR_HD * 2 + 1.9, cx + sx * (STAIR_HW + 1.5), cz, 1.28) end
	local function rail(a: Vector3, b: Vector3)
		local len = (b - a).Magnitude
		local dir = (b - a).Unit
		local n = math.floor(len / 2.2)
		for i = 0, n do
			cylinder("Baluster", a + dir * (len * i / n) + Vector3.new(0, 2.4, 0), Vector3.yAxis, 2.8, 0.9, TRIM)
		end
		seg("Handrail", a + Vector3.new(0, 4.2, 0), b + Vector3.new(0, 4.2, 0), 0.8, 1.6, Vector3.yAxis:Cross(dir).Unit, TRIM)
	end
	local hw, n, s = STAIR_HW + 1.5, northZ + 1.5, southZ - 1.5
	rail(Vector3.new(cx - hw, topY + 1, n), Vector3.new(cx + hw, topY + 1, n))
	rail(Vector3.new(cx - hw, topY + 0.95, s + 1.6), Vector3.new(cx - hw, topY + 0.95, n - 1.6))
	rail(Vector3.new(cx + hw, topY + 0.95, s + 1.6), Vector3.new(cx + hw, topY + 0.95, n - 1.6))
	for _, c in { { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } } do
		local px, pz = cx + c[1] * (STAIR_HW + 3), (c[2] < 0) and (southZ - 2.15) or (northZ + 2.15)
		box("Newel", Vector3.new(4, 8, 4), CFrame.new(px, topY + 4, pz), ASHLAR)
		box("NewelCap", Vector3.new(5, 1.2, 5), CFrame.new(px, topY + 8.6, pz), GOLDS)
		brazier(Vector3.new(px, topY + 9.2, pz), 0.75)
	end
	-- the great chandelier above the rift
	local top = Vector3.new(cx, G + VAULT_SPRING + VAULT_RISE - 3, cz)
	local m, size = hang("Chandelier", Vector3.new(cx, G + 64, cz), 2.2)
	if m then
		box("Chain", Vector3.new(0.6, top.Y - (G + 64), 0.6), CFrame.new(cx, (top.Y + G + 64) / 2, cz), { Color = STONE_DARKER, Material = Enum.Material.Metal }, GLOW)
		light(Vector3.new(cx, G + 64 - size.Y * 0.6, cz), Color3.fromRGB(255, 190, 110), 2.5, 60, true)
	end
	-- what the stair is for
	local sign = P({ Name = "RiftSign", Size = Vector3.one * 0.4, Position = Vector3.new(cx, topY + 15, southZ), Transparency = 1, CanCollide = false })
	local bb = Instance.new("BillboardGui"); bb.Size = UDim2.new(0, 220, 0, 44)
	bb.AlwaysOnTop = false; bb.MaxDistance = 130; bb.Adornee = sign; bb.Parent = sign
	local lbl = Instance.new("TextLabel"); lbl.BackgroundTransparency = 1; lbl.Size = UDim2.new(1, 0, 1, 0)
	lbl.Font = Enum.Font.Fondamento; lbl.TextSize = 24; lbl.TextColor3 = Color3.fromRGB(216, 190, 255); lbl.TextStrokeTransparency = 0.4
	lbl.Text = "The way down"; lbl.Parent = bb
	Hub.entryTrigger = {
		yBelow = topY - 3,
		cx = cx, hw = STAIR_HW + 2,
		zMin = southZ - 2, zMax = northZ + 2,
	}
end

local function buildNaveDressing()
	-- chandeliers down the nave
	for _, z in { -78, -42, 58, 106 } do
		local top = G + VAULT_SPRING + VAULT_RISE - 4
		local m, size = hang("Chandelier", Vector3.new(0, G + 54, z), 1.5)
		if m then
			box("Chain", Vector3.new(0.4, top - (G + 54), 0.4), CFrame.new(0, (top + G + 54) / 2, z), { Color = STONE_DARKER, Material = Enum.Material.Metal }, GLOW)
			light(Vector3.new(0, G + 54 - size.Y * 0.6, z), Color3.fromRGB(255, 186, 110), 2.4, 58, z == -78 or z == 106)
		end
	end
	-- knight statues facing the nave on alternate piers
	for i, z in PIER_ZS do
		if i % 2 == 0 and math.abs(z - RIFT_Z) > 20 then
			for _, sx in { -1, 1 } do
				statue(Vector3.new(sx * (NAVE - 7.5), G, z), sx < 0 and 90 or -90, 0.85)
			end
		end
	end
	-- candelabras along the nave
	for i, z in PIER_ZS do
		if i % 2 == 1 and math.abs(z - RIFT_Z) > 20 then
			for _, sx in { -1, 1 } do candelabra(Vector3.new(sx * (NAVE - 6), G, z), 0) end
		end
	end
	-- the hall's library (west aisle, north) and armoury (east aisle)
	for _, z in { 18, 42, 66, 90, 114, 138 } do
		prop("Bookshelf", Vector3.new(-AISLE + 2.2, G, z - 12), 90, 1.7)
		if z < 130 then
			prop("ArmorStand", Vector3.new(AISLE - 3, G, z - 12), -90, 1.3)
			weaponRack(Vector3.new(AISLE - 2.5, G, z - 4), -90)
		end
	end
	for _, z in { 70, 106 } do
		for _, sx in { -1, 1 } do
			if prop("BanquetTable", Vector3.new(sx * 54, G, z), 90, 2.4) then
				prop("Bench", Vector3.new(sx * 54 - 7, G, z), 90, 1.6)
				prop("Bench", Vector3.new(sx * 54 + 7, G, z), -90, 1.6)
				light(Vector3.new(sx * 54, G + 8, z), Color3.fromRGB(255, 180, 100), 1.2, 18)
			end
		end
	end
	-- crates and barrels by the doors
	barrel(Vector3.new(-60, G, -112)); barrel(Vector3.new(-57, G, -114)); crate(Vector3.new(-63, G, -108), 3)
	barrel(Vector3.new(60, G, -112)); crate(Vector3.new(62, G, -106), 3.5); crate(Vector3.new(58, G, -108), 2.4)
	-- dust drifting in the light
	local dust = P({ Name = "DustVolume", Size = Vector3.new(NAVE * 2, 60, Z_N - Z_S), Position = Vector3.new(0, G + 40, (Z_S + Z_N) / 2),
		Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false })
	local pe = Instance.new("ParticleEmitter")
	pe.Shape = Enum.ParticleEmitterShape.Box; pe.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	pe.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	pe.Color = ColorSequence.new(Color3.fromRGB(255, 226, 170))
	pe.LightEmission = 0.8
	pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.5, 0.18), NumberSequenceKeypoint.new(1, 0) })
	pe.Transparency = NumberSequence.new(0.3)
	pe.Lifetime = NumberRange.new(8, 12); pe.Rate = 40
	pe.Speed = NumberRange.new(0.2, 0.6); pe.SpreadAngle = Vector2.new(180, 180)
	pe.Parent = dust
	-- torches on the aisle walls
	for i, z in PIER_ZS do
		if i % 2 == 0 then
			for _, sx in { -1, 1 } do
				torch(Vector3.new(sx * (AISLE - 0.6), G + 12, z + 5), Vector3.new(-sx, 0, 0))
			end
		end
	end
end

-- ===== stations ==============================================================

local function heroPedestal(pos: Vector3)
	cylinder("HeroDais", pos + Vector3.new(0, 1, 0), Vector3.yAxis, 2, 16, TRIM)
	cylinder("HeroDaisRing", pos + Vector3.new(0, 2.05, 0), Vector3.yAxis, 0.1, 14, GOLDS, GLOW)
	local base = box("HubInteract", Vector3.new(5, 6, 5), CFrame.new(pos + Vector3.new(0, 5, 0)), { Color = Color3.fromRGB(60, 80, 130), Material = Enum.Material.Marble })
	base:SetAttribute("HubInteract", "hero")
	box("HeroPlinthCap", Vector3.new(6, 0.8, 6), CFrame.new(pos + Vector3.new(0, 8.4, 0)), GOLDS)
	local orb = P({ Name = "HeroOrb", Shape = Enum.PartType.Ball, Size = Vector3.new(3.4, 3.4, 3.4), Position = pos + Vector3.new(0, 10.6, 0),
		Color = Color3.fromRGB(120, 180, 255), Material = Enum.Material.Neon, Transparency = 0.1, CanCollide = false })
	local pl = Instance.new("PointLight"); pl.Color = Color3.fromRGB(120, 180, 255); pl.Brightness = 4; pl.Range = 30; pl.Parent = orb
	local bb = Instance.new("BillboardGui"); bb.Size = UDim2.new(0, 170, 0, 44); bb.StudsOffset = Vector3.new(0, 4, 0)
	bb.AlwaysOnTop = false; bb.MaxDistance = 80; bb.Adornee = orb; bb.Parent = orb
	local lbl = Instance.new("TextLabel"); lbl.BackgroundTransparency = 1; lbl.Size = UDim2.new(1, 0, 1, 0)
	lbl.Font = Enum.Font.Fondamento; lbl.TextSize = 22; lbl.TextColor3 = Color3.fromRGB(190, 220, 255); lbl.TextStrokeTransparency = 0.4
	lbl.Text = "Heroes — press E"; lbl.Parent = bb
	-- the heroes' hall: armour and statues in a ring behind the orb
	statue(Vector3.new(pos.X - 11, G, pos.Z), 90, 0.75)
	for _, dz in { -8, 8 } do
		prop("ArmorStand", Vector3.new(pos.X - 9, G, pos.Z + dz), 90, 1.3)
	end
end

-- The Soul Tree: a huge dead tree gripping a broken stone dais, hung with soul
-- crystals. Soul Shards are spent here (SoulService). The tree and the dais are
-- meshes in ReplicatedStorage.Assets.Hub (SoulTree, SoulDais); without them only
-- the light, the label and the prompt remain.
-- Where the crystals hang: branch ends, measured from the middle of the mesh.
local SOUL_TIPS = {
	{ -8.9, 1.6, -9.1 }, { 8.8, 1.9, -9.1 }, { 8.9, 1.8, 8.6 }, { -8.8, 1.6, 8.7 }, { -12, 1.9, -2.5 },
	{ 12, 1.7, 2.1 }, { -2.8, 1.8, 11.7 }, { 3.1, 2, -11.5 }, { 11.2, 4.1, -4.3 }, { -11.1, 4.2, 3.6 },
	{ 6.4, 4.4, -9.9 }, { -8.1, 4.5, -8.4 }, { -6.4, 4.3, 9.4 }, { 7.6, 4.1, 7.2 }, { -9.2, 7.8, -2.7 }, { 7.6, 9.2, 2.1 },
}
local function soulTree(pos: Vector3)
	local SOUL = Color3.fromRGB(140, 220, 255)
	local assets = game:GetService("ReplicatedStorage"):FindFirstChild("Assets")
	local folder = assets and assets:FindFirstChild("Hub")
	local function mesh(name: string): MeshPart?
		local src = folder and folder:FindFirstChild(name)
		if not (src and src:IsA("MeshPart")) then return nil end
		local m = src:Clone()
		m.Anchored = true
		m.CanTouch = false
		return m
	end
	local top = pos.Y
	local dais = mesh("SoulDais")
	if dais then
		dais.Size = Vector3.new(24, 3, 24)
		dais.CFrame = CFrame.new(pos + Vector3.new(0, 1.5, 0))
		dais.Parent = model
		top += 2.8
	end
	local ground = Vector3.new(pos.X, top, pos.Z)
	local tree = mesh("SoulTree")
	if tree then
		tree.CanCollide = false; tree.CanQuery = false
		tree.Color = Color3.fromRGB(128, 122, 138)
		tree.CFrame = CFrame.new(ground + Vector3.new(0, tree.Size.Y / 2 - 0.4, 0))
		tree.Parent = model
		-- the branches let heroes and cameras through; only the trunk stands in the way
		cylinder("SoulTrunk", ground + Vector3.new(0, 5, 0), Vector3.yAxis, 10, 5, TRIM_DARK, { Transparency = 1, CastShadow = false })
		for i, t in SOUL_TIPS do
			local at = tree.CFrame * Vector3.new(t[1], t[2], t[3])
			local drop = 1.2 + (i * 37 % 10) / 10 * 2.4
			local s = 0.8 + (i * 53 % 10) / 10 * 0.5
			box("SoulThread", Vector3.new(0.05, drop, 0.05), CFrame.new(at - Vector3.new(0, drop / 2, 0)),
				{ Material = Enum.Material.Neon, Color = SOUL, Transparency = 0.65 }, GLOW)
			local gem = mesh("AltarGem")
			if gem then
				gem.Name = "SoulCrystal"
				gem.Size = Vector3.new(0.75, 1.9, 0.75) * s
				gem.CFrame = CFrame.new(at - Vector3.new(0, drop + gem.Size.Y / 2 - 0.1, 0)) * CFrame.Angles(0, i, 0)
				gem.Color = Color3.fromRGB(58, 150, 215); gem.Material = Enum.Material.Neon; gem.Transparency = 0.15
				gem.CanCollide = false; gem.CanQuery = false; gem.CastShadow = false
				gem.Parent = model
			end
		end
	end
	-- the heart: a soul burning where the branches part. It lights the crown
	local heart = P({ Name = "SoulHeart", Shape = Enum.PartType.Ball, Size = Vector3.new(1.6, 1.6, 1.6), Position = ground + Vector3.new(0, 14.5, 0),
		Color = SOUL, Material = Enum.Material.Neon, Transparency = 0.1, CanCollide = false, CastShadow = false })
	local glow = Instance.new("PointLight"); glow.Color = SOUL; glow.Brightness = 3; glow.Range = 34; glow.Parent = heart
	light(ground + Vector3.new(0, 4, -9), SOUL, 2, 20)
	light(ground + Vector3.new(0, 4, 9), SOUL, 2, 20)
	light(ground + Vector3.new(9, 4, 0), SOUL, 2, 20)
	local motes = Instance.new("ParticleEmitter")
	motes.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	motes.Color = ColorSequence.new(Color3.new(1, 1, 1), SOUL)
	motes.LightEmission = 1; motes.LightInfluence = 0
	motes.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 0) })
	motes.Lifetime = NumberRange.new(4, 7); motes.Rate = 12; motes.Speed = NumberRange.new(0.2, 0.8)
	motes.SpreadAngle = Vector2.new(180, 180); motes.Acceleration = Vector3.new(0, -0.35, 0)
	motes.Shape = Enum.ParticleEmitterShape.Box; motes.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	motes.Parent = P({ Name = "SoulMotes", Size = Vector3.new(20, 9, 20), Position = ground + Vector3.new(0, 12, 0), Transparency = 1,
		CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false })
	local hit = box("HubInteract", Vector3.new(6, 8, 6), CFrame.new(ground + Vector3.new(0, 4, 0)), { Transparency = 1 }, { CanCollide = false, CastShadow = false })
	hit:SetAttribute("HubInteract", "soultree")
	local bb = Instance.new("BillboardGui"); bb.Size = UDim2.new(0, 200, 0, 44); bb.StudsOffset = Vector3.new(0, 4.5, 5)
	bb.AlwaysOnTop = false; bb.MaxDistance = 80; bb.Adornee = hit; bb.Parent = hit
	local lbl = Instance.new("TextLabel"); lbl.BackgroundTransparency = 1; lbl.Size = UDim2.new(1, 0, 1, 0)
	lbl.Font = Enum.Font.Fondamento; lbl.TextSize = 22; lbl.TextColor3 = Color3.fromRGB(190, 235, 255); lbl.TextStrokeTransparency = 0.4
	lbl.Text = "Soul Tree — press E"; lbl.Parent = bb
end

-- The forge: a brick hearth with a bed of live coals under an iron hood and
-- chimney, bellows on its flank, an anvil with a hot ingot, a steaming quench
-- barrel and the smith's tools on the wall. Built from parts (no mesh) so it
-- matches the castle's stone. The hearth is the "forge" station.
local function forgeSmithy(pos: Vector3)
	local g = pos + Vector3.new(0, 1, 0)
	local function at(x: number, y: number, z: number): CFrame return CFrame.new(g + Vector3.new(x, y, z)) end
	local BRICK = { Material = Enum.Material.Brick, Color = Color3.fromRGB(92, 60, 52) }
	local SOOT = { Material = Enum.Material.Slate, Color = Color3.fromRGB(46, 42, 44) }
	local IRON = { Material = Enum.Material.Metal, Color = Color3.fromRGB(44, 42, 46) }
	local STEEL = { Material = Enum.Material.Metal, Color = Color3.fromRGB(70, 72, 80) }
	local COPPER = { Material = Enum.Material.Metal, Color = Color3.fromRGB(168, 98, 54) }
	local OAK = { Material = Enum.Material.Wood, Color = WOOD }
	local LEATHER = { Material = Enum.Material.Leather, Color = Color3.fromRGB(96, 58, 34) }

	-- flagstones under the whole smithy
	box("ForgeFloor", Vector3.new(22, 0.3, 16), at(0, 0.15, 0), { Material = Enum.Material.Slate, Color = Color3.fromRGB(84, 78, 76) })

	-- the hearth (the station), its stone lip and the coal bed in it
	local hearth = box("HubInteract", Vector3.new(9, 3.4, 7), at(0, 1.7, 3), BRICK)
	hearth:SetAttribute("HubInteract", "forge")
	box("HearthLip", Vector3.new(9.6, 0.5, 7.6), at(0, 3.65, 3), SOOT)
	box("HearthLipFront", Vector3.new(9.6, 0.9, 0.6), at(0, 0.45, -0.6), SOOT)
	local coals = box("Coals", Vector3.new(5.6, 0.4, 3.8), at(0, 3.95, 2.6), { Material = Enum.Material.Neon, Color = Color3.fromRGB(200, 70, 24) }, GLOW)
	local fire = Instance.new("Fire"); fire.Heat = 7; fire.Size = 4; fire.Color = Color3.fromRGB(255, 150, 50); fire.SecondaryColor = Color3.fromRGB(255, 60, 10); fire.Parent = coals
	local fl = Instance.new("PointLight"); fl.Color = Color3.fromRGB(255, 140, 60); fl.Brightness = 4; fl.Range = 32; fl.Shadows = true; fl.Parent = coals
	local sparks = Instance.new("ParticleEmitter")
	sparks.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparks.Color = ColorSequence.new(Color3.fromRGB(255, 210, 120), Color3.fromRGB(255, 80, 20))
	sparks.LightEmission = 1; sparks.Size = NumberSequence.new(0.18, 0); sparks.Rate = 9
	sparks.Lifetime = NumberRange.new(1.2, 2.2); sparks.Speed = NumberRange.new(3, 7); sparks.SpreadAngle = Vector2.new(25, 25)
	sparks.Acceleration = Vector3.new(0, 2, 0); sparks.Parent = coals
	-- lumps of coal, some still glowing
	for k = 1, 14 do
		local x, z = rng:NextNumber(-2.5, 2.5), rng:NextNumber(1, 4.2)
		local hot = k % 3 == 0
		P({ Name = "Coal", Shape = Enum.PartType.Ball, Size = Vector3.one * rng:NextNumber(0.5, 0.9), CFrame = at(x, 4.2, z),
			Material = hot and Enum.Material.Neon or Enum.Material.Basalt, Color = hot and Color3.fromRGB(255, 90, 30) or Color3.fromRGB(28, 26, 28),
			CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false })
	end

	-- back wall with the tools hung on it
	box("ForgeBackWall", Vector3.new(11, 9, 1.4), at(0, 4.5, 7.2), BRICK)
	box("ForgeBackWallCap", Vector3.new(11.6, 0.6, 1.8), at(0, 9.2, 7.2), SOOT)
	for k, x in { -3.6, -2.2, 2.2, 3.6 } do
		box("ToolPeg", Vector3.new(0.25, 0.25, 0.8), at(x, 7.6, 6.3), IRON, DECOR)
		if k % 2 == 1 then
			-- tongs: two long jaws
			for _, dx in { -0.12, 0.12 } do
				box("Tongs", Vector3.new(0.14, 3.2, 0.14), at(x + dx, 6, 6.1) * CFrame.Angles(0, 0, dx * 0.6), STEEL, DECOR)
			end
		else
			-- a hammer hung by its handle
			box("HungHammer", Vector3.new(0.22, 2.4, 0.22), at(x, 6.3, 6.1), OAK, DECOR)
			box("HungHammerHead", Vector3.new(1.1, 0.5, 0.5), at(x, 5.1, 6.1), STEEL, DECOR)
		end
	end

	-- the hood: iron slabs narrowing upward, riveted, on two iron posts
	for k, d in { { 10, 7.6, 10.6 }, { 8, 6.2, 11.8 }, { 6, 4.8, 13 }, { 4.4, 3.6, 14.2 } } do
		box("ForgeHood", Vector3.new(d[1], 1.25, d[2]), at(0, d[3], 3.6 + k * 0.35), IRON)
	end
	box("HoodBand", Vector3.new(10.2, 0.3, 7.8), at(0, 10.05, 3.95), COPPER, DECOR)
	for _, x in { -4.6, 4.6 } do
		box("HoodPost", Vector3.new(0.5, 6.3, 0.5), at(x, 7.1, -0.2), IRON)
		for _, y in { 10.6, 11.0 } do
			P({ Name = "Rivet", Shape = Enum.PartType.Ball, Size = Vector3.one * 0.3, CFrame = at(x * 0.98, y, 0.2),
				Material = Enum.Material.Metal, Color = Color3.fromRGB(110, 106, 104), CanCollide = false, CanQuery = false, CanTouch = false })
		end
	end
	-- the chimney, up through the aisle vault
	local flueH = AISLE_CEIL - 15
	box("ForgeFlue", Vector3.new(3.6, flueH, 3.6), at(0, 14.8 + flueH / 2, 5.3), BRICK)

	-- bellows on the left, piped into the hearth
	local bel = at(-6.2, 2.2, 3)
	box("BellowsBoard", Vector3.new(1.8, 0.25, 3.6), bel * CFrame.new(0, 0.7, 0) * CFrame.Angles(math.rad(-6), 0, 0), OAK)
	box("BellowsBoard", Vector3.new(1.8, 0.25, 3.6), bel * CFrame.new(0, -0.7, 0) * CFrame.Angles(math.rad(6), 0, 0), OAK)
	box("BellowsHide", Vector3.new(1.6, 1.2, 3), bel, LEATHER)
	box("BellowsHandle", Vector3.new(0.25, 0.25, 2), bel * CFrame.new(0, 0.9, -2.4), OAK)
	cylinder("BellowsPipe", g + Vector3.new(-5, 2.2, 3), Vector3.xAxis, 1.8, 0.5, COPPER)
	box("BellowsStand", Vector3.new(1.4, 1.2, 1.4), at(-6.2, 0.6, 3), OAK)

	-- the anvil on its stump, a glowing bar and a hammer on its face
	local av = at(-4.5, 0, -4)
	cylinder("AnvilStump", (av * CFrame.new(0, 0.8, 0)).Position, Vector3.yAxis, 1.6, 2.8, OAK)
	box("AnvilFoot", Vector3.new(2.6, 0.5, 1.6), av * CFrame.new(0, 1.85, 0), STEEL)
	box("AnvilWaist", Vector3.new(1.3, 0.8, 1), av * CFrame.new(0, 2.5, 0), STEEL)
	box("AnvilFace", Vector3.new(3, 0.65, 1.4), av * CFrame.new(0.2, 3.2, 0), STEEL)
	box("AnvilHorn", Vector3.new(1.4, 0.65, 1.4), av * CFrame.new(-2.0, 3.2, 0) * CFrame.Angles(0, math.rad(180), math.rad(90)), STEEL, nil, "WedgePart")
	box("AnvilHeel", Vector3.new(0.4, 0.4, 0.4), av * CFrame.new(1.4, 3.65, 0), STEEL, DECOR)
	local bar = box("HotBar", Vector3.new(1.6, 0.22, 0.4), av * CFrame.new(0.3, 3.65, -0.1), { Material = Enum.Material.Neon, Color = Color3.fromRGB(255, 150, 60) }, GLOW)
	local bl = Instance.new("PointLight"); bl.Color = Color3.fromRGB(255, 150, 70); bl.Brightness = 1.6; bl.Range = 8; bl.Parent = bar
	box("AnvilHammer", Vector3.new(0.2, 0.2, 2), av * CFrame.new(0.6, 3.65, 0.9) * CFrame.Angles(0, math.rad(25), 0), OAK, DECOR)
	box("AnvilHammerHead", Vector3.new(0.9, 0.45, 0.45), av * CFrame.new(1.0, 3.75, 0.0) * CFrame.Angles(0, math.rad(25), 0), STEEL, DECOR)
	-- where the Smith's hammer strikes (Hub.buildSmith reads this)
	Hub.points.anvil = (av * CFrame.new(0.2, 3.6, 0)).Position

	-- quench barrel, steaming
	local qb = g + Vector3.new(5.2, 0, -3.6)
	barrel(qb)
	local water = cylinder("QuenchWater", qb + Vector3.new(0, 3.35, 0), Vector3.yAxis, 0.2, 2.2,
		{ Material = Enum.Material.Glass, Color = Color3.fromRGB(50, 90, 110), Transparency = 0.25 }, GLOW)
	local steam = Instance.new("ParticleEmitter")
	steam.Texture = "rbxasset://textures/particles/smoke_main.dds"
	steam.Color = ColorSequence.new(Color3.fromRGB(220, 220, 225))
	steam.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.85), NumberSequenceKeypoint.new(1, 1) })
	steam.Size = NumberSequence.new(0.8, 2.6); steam.Rate = 3; steam.Lifetime = NumberRange.new(2, 3)
	steam.Speed = NumberRange.new(1, 2); steam.SpreadAngle = Vector2.new(15, 15); steam.Parent = water

	-- coal heap and ingots stacked by the hearth
	for k = 1, 9 do
		P({ Name = "CoalHeap", Shape = Enum.PartType.Ball, Size = Vector3.one * rng:NextNumber(0.8, 1.3),
			CFrame = at(6.4 + rng:NextNumber(-0.8, 0.8), 0.5 + (k > 6 and 0.7 or 0), 3 + rng:NextNumber(-1, 1)),
			Material = Enum.Material.Basalt, Color = Color3.fromRGB(30, 28, 30) })
	end
	for k = 0, 2 do
		box("Ingot", Vector3.new(1.2, 0.35, 0.55), at(6.6, 0.5 + k * 0.36, -0.6 + (k % 2) * 0.3) * CFrame.Angles(0, math.rad(k * 12), 0),
			{ Material = Enum.Material.Metal, Color = Color3.fromRGB(150, 150, 160) }, DECOR)
	end

	weaponRack(pos + Vector3.new(10.5, 0, 4), -90)
	prop("ArmorStand", Vector3.new(pos.X + 10, G, pos.Z - 6), -90, 1.3)
	-- the sign over the hearth
	local sign = box("ForgeSign", Vector3.new(5, 2, 0.3), at(0, 17.5, 3.3), { Color = Color3.fromRGB(50, 38, 26), Material = Enum.Material.Wood }, DECOR)
	box("ForgeSignTrim", Vector3.new(5.4, 2.4, 0.2), at(0, 17.5, 3.4), COPPER, DECOR)
	local bb = Instance.new("BillboardGui"); bb.Size = UDim2.new(0, 170, 0, 50); bb.AlwaysOnTop = false; bb.MaxDistance = 80; bb.Adornee = sign; bb.Parent = sign
	local lbl = Instance.new("TextLabel"); lbl.BackgroundTransparency = 1; lbl.Size = UDim2.new(1, 0, 1, 0)
	lbl.Font = Enum.Font.Fondamento; lbl.TextSize = 24; lbl.TextColor3 = Color3.fromRGB(255, 205, 130); lbl.TextStrokeTransparency = 0.3
	lbl.Text = "⚒ Forge — press E"; lbl.Parent = bb
end

-- ===== the courtyard =========================================================

local COURT_Z0, COURT_Z1 = FRONT - 34, FRONT - 230
local COURT_HW = 120

local function buildCourtyard()
	local zc = (COURT_Z0 + COURT_Z1) / 2
	local len = COURT_Z0 - COURT_Z1
	box("CourtFloor", Vector3.new(COURT_HW * 2, 2, len + 40), CFrame.new(0, FLOOR_Y, zc + 20), COBBLE)
	-- paved processional way to the portal
	box("CourtPath", Vector3.new(22, 2.1, FRONT - COURT_Z1 - 0.2), CFrame.new(0, FLOOR_Y + 0.06, (FRONT + COURT_Z1) / 2), FLOORS_DARK)
	for _, s in { -1, 1 } do
		box("CourtPathEdge", Vector3.new(1.4, 2.2, FRONT - COURT_Z1 - 0.3), CFrame.new(s * 11.7, FLOOR_Y + 0.1, (FRONT + COURT_Z1) / 2), TRIM)
	end
	-- the fountain at the heart of the yard
	local fc = Hub.points.fountain
	cylinder("FountainBasin", fc + Vector3.new(0, 1.2, 0), Vector3.yAxis, 2.4, 40, TRIM)
	cylinder("FountainWater", fc + Vector3.new(0, 2.1, 0), Vector3.yAxis, 0.8, 37, { Color = Color3.fromRGB(56, 96, 130), Material = Enum.Material.Glass, Transparency = 0.25, Reflectance = 0.3 }, GLOW)
	for i = 0, 15 do
		local a = i / 16 * math.pi * 2
		box("FountainRim", Vector3.new(2.4, 1, 8), CFrame.new(fc + Vector3.new(math.cos(a) * 19.5, 2.9, math.sin(a) * 19.5)) * CFrame.Angles(0, -a, 0), TRIM)
	end
	if prop("Fountain", fc + Vector3.new(0, 1.6, 0), 0, 2.4) then
		local spray = P({ Name = "FountainSpray", Size = Vector3.new(1, 1, 1), Position = fc + Vector3.new(0, 19, 0), Transparency = 1, CanCollide = false, CanQuery = false })
		local pe = Instance.new("ParticleEmitter")
		pe.Texture = "rbxasset://textures/particles/sparkles_main.dds"
		pe.Color = ColorSequence.new(Color3.fromRGB(190, 225, 255))
		pe.Size = NumberSequence.new(0.35, 0.1); pe.Transparency = NumberSequence.new(0.3, 1)
		pe.Lifetime = NumberRange.new(1, 1.4); pe.Rate = 40
		pe.Speed = NumberRange.new(8, 11); pe.SpreadAngle = Vector2.new(18, 18)
		pe.Acceleration = Vector3.new(0, -24, 0)
		pe.Parent = spray
	end
	statue(fc + Vector3.new(0, 0, -34), 0, 1.4)
	-- lamps along the way, benches round the fountain
	for z = FRONT - 30, COURT_Z1 + 20, -26 do
		if math.abs(z - fc.Z) > 26 then
			for _, s in { -1, 1 } do
				local base = Vector3.new(s * 15, G, z)
				if prop("LampPost", base, 0, 1.6) then
					local g = flame(base + Vector3.new(0, 9.8, 0), 1)
					local pl = Instance.new("PointLight"); pl.Color = Color3.fromRGB(255, 190, 110); pl.Brightness = 1.6; pl.Range = 22; pl.Parent = g
				end
			end
		end
	end
	for a = 45, 315, 90 do
		local r = math.rad(a)
		prop("Bench", Vector3.new(fc.X + math.cos(r) * 27, G, fc.Z + math.sin(r) * 27), -a + 90, 1.6)
	end
	-- trees and the market
	for _, c in { { -90, -170 }, { 90, -170 }, { -96, -300 }, { 96, -300 }, { -60, -330 }, { 60, -330 } } do
		cylinder("Planter", Vector3.new(c[1], G + 1.5, c[2]), Vector3.yAxis, 3, 22, TRIM)
		box("PlanterSoil", Vector3.new(14, 0.4, 14), CFrame.new(c[1], G + 3, c[2]), { Color = Color3.fromRGB(60, 44, 30), Material = Enum.Material.Ground }, GLOW)
		prop("OakTree", Vector3.new(c[1], G + 3, c[2]), rng:NextInteger(0, 359), 1.4)
	end
	for i, z in { -190, -214, -238, -262 } do
		local stall = prop("MarketStall", Vector3.new(COURT_HW - 14, G, z), 180 + (i % 2 == 0 and 4 or -4), 0.9)
		if i == 1 then
			-- the Robux merchant: a glowing sign and a prompt that opens the Store
			local at = Instance.new("Part")
			at.Name = "StoreSign"
			at.Anchored = true; at.CanCollide = false; at.CanQuery = false; at.CanTouch = false
			at.Transparency = 1
			at.Size = Vector3.new(1, 1, 1)
			at.Position = Vector3.new(COURT_HW - 18, G + 4, z)
			at.Parent = model
			local pp = Instance.new("ProximityPrompt")
			pp.Name = "OpenStore"
			pp.ActionText = "Open the Store"
			pp.ObjectText = "Robux Merchant"
			pp.MaxActivationDistance = 14
			pp.RequiresLineOfSight = false
			pp.Parent = at
			game:GetService("CollectionService"):AddTag(pp, "StorePrompt")
			local bb = Instance.new("BillboardGui")
			bb.Size = UDim2.fromOffset(220, 60)
			bb.StudsOffset = Vector3.new(0, 10, 0)
			bb.AlwaysOnTop = false
			bb.MaxDistance = 120
			bb.Parent = at
			local t = Instance.new("TextLabel")
			t.Size = UDim2.fromScale(1, 1)
			t.BackgroundColor3 = Color3.fromRGB(60, 38, 12)
			t.BackgroundTransparency = 0.15
			t.Text = utf8.char(0xE002) .. "  STORE"
			t.Font = Enum.Font.GothamBlack
			t.TextScaled = true
			t.TextColor3 = Color3.fromRGB(255, 205, 90)
			t.Parent = bb
			local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 12); c.Parent = t
			local pad = Instance.new("UIPadding"); pad.PaddingLeft = UDim.new(0, 14); pad.PaddingRight = UDim.new(0, 14)
			pad.PaddingTop = UDim.new(0, 6); pad.PaddingBottom = UDim.new(0, 6); pad.Parent = t
			local st = Instance.new("UIStroke"); st.Color = Color3.fromRGB(255, 220, 130); st.Thickness = 2; st.ApplyStrokeMode = Enum.ApplyStrokeMode.Border; st.Parent = t
			local light = Instance.new("PointLight"); light.Color = Color3.fromRGB(255, 200, 110); light.Range = 16; light.Brightness = 1.2; light.Parent = at
			local _ = stall
		end
		crate(Vector3.new(COURT_HW - 6, G, z + 7), 2.6)
		barrel(Vector3.new(COURT_HW - 6, G, z - 8))
	end
	for _, z in { -200, -250 } do
		weaponRack(Vector3.new(-COURT_HW + 10, G, z), 90)
		barrel(Vector3.new(-COURT_HW + 8, G, z + 10))
	end
	-- balustrade on the cliff edges, with corner bastions
	local postsAt = {}
	local function balustrade(a: Vector3, b: Vector3)
		local len = (b - a).Magnitude
		local dir = (b - a).Unit
		local n = math.floor(len / 2.6)
		local side = Vector3.yAxis:Cross(dir).Unit
		seg("Parapet", a + dir * 1.6 + Vector3.new(0, 0.8, 0), b - dir * 1.6 + Vector3.new(0, 0.8, 0), 1.6, 3.4, side, TRIM_DARK)
		for i = 0, n do
			cylinder("Baluster", a + dir * (len * i / n) + Vector3.new(0, 3, 0), Vector3.yAxis, 3, 1.1, TRIM)
		end
		seg("Handrail", a + dir * 1.6 + Vector3.new(0, 5, 0), b - dir * 1.6 + Vector3.new(0, 5, 0), 1, 2.6, side, TRIM)
		local stops = math.floor(len / 24)
		for i = 0, stops + 1 do
			local at = a + dir * math.min(i * 24, len)
			local key = string.format("%d,%d", math.floor(at.X + 0.5), math.floor(at.Z + 0.5))
			if not postsAt[key] then
				postsAt[key] = true
				box("RailPost", Vector3.new(3, 6, 3), CFrame.new(at + Vector3.new(0, 3, 0)), ASHLAR)
			end
		end
	end
	local zEnd = COURT_Z1 - 20
	balustrade(Vector3.new(-COURT_HW, G, COURT_Z0 + 40), Vector3.new(-COURT_HW, G, zEnd))
	balustrade(Vector3.new(COURT_HW, G, COURT_Z0 + 40), Vector3.new(COURT_HW, G, zEnd))
	balustrade(Vector3.new(-COURT_HW, G, zEnd), Vector3.new(-14, G, zEnd))
	balustrade(Vector3.new(14, G, zEnd), Vector3.new(COURT_HW, G, zEnd))
	-- an overlook at the end of the processional way
	box("Overlook", Vector3.new(28, 2, 16), CFrame.new(0, FLOOR_Y, zEnd - 8), COBBLE)
	balustrade(Vector3.new(-14, G, zEnd - 16), Vector3.new(14, G, zEnd - 16))
	balustrade(Vector3.new(-14, G, zEnd), Vector3.new(-14, G, zEnd - 16))
	balustrade(Vector3.new(14, G, zEnd), Vector3.new(14, G, zEnd - 16))
	for _, s in { -1, 1 } do brazier(Vector3.new(s * 11, G, zEnd - 13), 1) end
	for _, c in { { -1, zEnd }, { 1, zEnd } } do
		local p = Vector3.new(c[1] * COURT_HW, G, c[2])
		cylinder("Bastion", p + Vector3.new(0, 14, 0), Vector3.yAxis, 28, 22, ASHLAR)
		for i = 0, 11 do
			local a = i / 12 * math.pi * 2
			box("Merlon", Vector3.new(3, 4, 3), CFrame.new(p + Vector3.new(math.cos(a) * 10, 30, math.sin(a) * 10)), ASHLAR)
		end
		pyramid("BastionRoof", p + Vector3.new(0, 28, 0), 9, 22, ROOF)
		box("BastionFlagPole", Vector3.new(0.6, 14, 0.6), CFrame.new(p + Vector3.new(0, 57, 0)), GOLDS)
		box("BastionFlag", Vector3.new(0.3, 4, 7), CFrame.new(p + Vector3.new(0, 61, 3.6)), { Color = BANNER_RED, Material = Enum.Material.Fabric }, DECOR)
	end
	-- low curtain walls joining the towers to the courtyard sides
	for _, s in { -1, 1 } do
		local x0 = s * (NAVE + 4 + 36)
		box("CurtainWall", Vector3.new(COURT_HW - math.abs(x0), 18, 6), CFrame.new(s * (math.abs(x0) + (COURT_HW - math.abs(x0)) / 2), G + 9, FRONT - 20), ASHLAR)
		for i = 0, math.floor((COURT_HW - math.abs(x0)) / 6) do
			box("Merlon", Vector3.new(3, 3.6, 6.4), CFrame.new(s * (math.abs(x0) + 3 + i * 6), G + 19.8, FRONT - 20), ASHLAR)
		end
	end
end

-- ===== terrain ===============================================================

local TERRAIN_VERSION = 4

function Hub.buildTerrain(force: boolean?)
	local T = workspace.Terrain
	if not force and T:GetAttribute("HubTerrain") == TERRAIN_VERSION then return end
	local M = Enum.Material
	T:Clear()
	local r = Random.new(77)
	local top = FLOOR_Y - 1.2
	-- the plateau the citadel stands on
	local x0, x1, z0, z1 = -150, 150, -400, 250
	T:FillBlock(CFrame.new((x0 + x1) / 2, top - 120, (z0 + z1) / 2), Vector3.new(x1 - x0, 240, z1 - z0), M.Rock)
	T:FillBlock(CFrame.new((x0 + x1) / 2, top - 3, (z0 + z1) / 2), Vector3.new(x1 - x0, 6, z1 - z0), M.Ground)
	T:FillBlock(CFrame.new((x0 + x1) / 2, top - 1, (z0 + z1) / 2), Vector3.new(x1 - x0 - 8, 2, z1 - z0 - 8), M.Grass)
	-- bare earth under the paving and the hall, so no grass pokes through
	T:FillBlock(CFrame.new(0, top - 3, -85), Vector3.new(256, 6, 560), M.Ground)
	-- broken cliff faces round the edge
	local function edge(px, pz)
		-- keep every boulder's crown a few studs under the plateau top, so none
		-- bulge up through the courtyard or the hall floor
		local rr = r:NextNumber(18, 40)
		T:FillBall(Vector3.new(px, top - rr - r:NextNumber(4, 110), pz), rr, r:NextNumber() < 0.5 and M.Rock or M.Slate)
	end
	for z = z0, z1, 22 do edge(x0 - r:NextNumber(-6, 14), z); edge(x1 + r:NextNumber(-6, 14), z) end
	for x = x0, x1, 22 do edge(x, z0 - r:NextNumber(-6, 14)); edge(x, z1 + r:NextNumber(-6, 14)) end
	-- the valley far below
	local vy = -170
	T:FillBlock(CFrame.new(0, vy - 10, 0), Vector3.new(2600, 20, 2600), M.Ground)
	T:FillBlock(CFrame.new(0, vy, 0), Vector3.new(2600, 2, 2600), M.Grass)
	T:FillBlock(CFrame.new(-260, vy, -760), Vector3.new(900, 4, 460), M.Water)
	-- mountains, peaked and capped with snow
	local peaks = {
		{ -520, -1250, 340 }, { 260, -1450, 420 }, { -1250, -260, 420 }, { -1050, 620, 320 },
		{ -320, 1300, 380 }, { 380, 1420, 340 }, { 60, -980, 200 }, { -760, -820, 260 },
	}
	for _, pk in peaks do
		local px, pz, rr = pk[1], pk[2], pk[3]
		T:FillBall(Vector3.new(px, vy, pz), rr, M.Rock)
		T:FillBall(Vector3.new(px + rr * 0.1, vy + rr * 0.55, pz), rr * 0.62, M.Rock)
		T:FillBall(Vector3.new(px + rr * 0.15, vy + rr * 0.95, pz - rr * 0.05), rr * 0.32, M.Slate)
		T:FillBall(Vector3.new(px + rr * 0.15, vy + rr * 1.12, pz - rr * 0.05), rr * 0.2, M.Snow)
	end
	-- hollow out the Rift: without this the plateau's ground runs flush across
	-- the pit, so players walk over it and never reach the entry trigger
	local PIT_DEPTH = 52
	T:FillBlock(CFrame.new(0, G - PIT_DEPTH / 2 + 4, RIFT_Z),
		Vector3.new(STAIR_HW * 2 + 4, PIT_DEPTH + 8, STAIR_HD * 2 + 4), M.Air)
	T:SetAttribute("HubTerrain", TERRAIN_VERSION)
end

-- ===== build =================================================================

function Hub.build()
	if workspace:FindFirstChild("Hub") then return end
	for _, v in MaterialService:GetDescendants() do
		if v:IsA("MaterialVariant") then variants[v.Name] = true end
	end
	model = Instance.new("Model")
	model.Name = "Hub"
	Hub.buildTerrain()
	buildFloor()
	buildArcades()
	buildVault()
	buildAisles()
	buildWestFront()
	tower(-(NAVE + 4 + 18))
	tower(NAVE + 4 + 18)
	buildRoofs()
	buildButtresses()
	buildApse()
	buildRift()
	buildNaveDressing()
	heroPedestal(Hub.points.heroSelect)
	forgeSmithy(Hub.points.forge)
	soulTree(Hub.points.soulTree)
	buildCourtyard()
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "HubSpawn"; spawn.Size = Vector3.new(12, 1, 12)
	spawn.Position = Hub.points.spawn + Vector3.new(0, -4.4, 0)
	spawn.Transparency = 1; spawn.CanCollide = false; spawn.CanQuery = false
	spawn.Anchored = true; spawn.Neutral = true
	for _, d in spawn:GetChildren() do d:Destroy() end
	spawn.Parent = model
	model.Parent = workspace
end

-- ===== performance pass ======================================================
-- Run on every server start, so the saved place and fresh builds both get it.
-- Nothing in the Hub listens for touches, so no part needs CanTouch. Parts you
-- can walk through needn't be hit by raycasts. Shadows are kept only on parts
-- big enough to cast one you'd notice. Lights near the player are switched on
-- by the client (PerfController), so the server leaves Light.Enabled alone.
function Hub.optimize()
	local hub = workspace:FindFirstChild("Hub")
	if not hub then return end
	hub:SetAttribute("Center", Hub.points.spawn + Vector3.new(0, 0, 100))
	-- the look of the lamps. The saved place holds the hub as first built, with
	-- lamps so strong and orange that stone and marble burnt out to one colour.
	if not hub:GetAttribute("Relit") then
		hub:SetAttribute("Relit", true)
		local candle = Color3.fromRGB(255, 224, 190)
		for _, d in hub:GetDescendants() do
			if d:IsA("PointLight") then
				d.Brightness *= 0.45
				if d.Color:ToHSV() < 0.14 then d.Color = d.Color:Lerp(candle, 0.55) end
			end
		end
	end
	local SceneOptimizer = require(script.Parent.SceneOptimizer)
	local st = SceneOptimizer.optimize(hub, 2000)
	print(("[Hub] optimized: touch off %d, query off %d, shadows off %d"):format(st.touch, st.query, st.shadow))
end

-- ===== the Smith =============================================================
-- A blacksmith at the forge's anvil. Built at server start (the Hub itself is
-- saved in the place), so it's skipped if already there. Press E by him to
-- open the Gear screen on his wares.
function Hub.buildSmith()
	local hub = workspace:FindFirstChild("Hub")
	if not hub or hub:FindFirstChild("Smith") then return end
	local pos = Hub.points.forge
	local anvil = pos + Vector3.new(-4.5, 0, -4)
	-- behind the anvil, facing out into the nave where players walk in
	local stand = anvil + Vector3.new(3.3, 0, 0)

	local desc = Instance.new("HumanoidDescription")
	local skin = Color3.fromRGB(196, 140, 100)
	desc.HeadColor, desc.LeftArmColor, desc.RightArmColor = skin, skin, skin
	desc.TorsoColor = Color3.fromRGB(120, 48, 36)
	desc.LeftLegColor, desc.RightLegColor = Color3.fromRGB(58, 46, 38), Color3.fromRGB(58, 46, 38)
	desc.HeightScale, desc.WidthScale, desc.DepthScale, desc.HeadScale = 1.15, 1.3, 1.2, 1.1
	local ok, npc = pcall(function()
		return game:GetService("Players"):CreateHumanoidModelFromDescription(desc, Enum.HumanoidRigType.R15)
	end)
	if not ok or not npc then warn("[Hub] Smith not built: " .. tostring(npc)) return end
	npc.Name = "Smith"
	local hum = npc:FindFirstChildOfClass("Humanoid") :: Humanoid
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	local root = npc:FindFirstChild("HumanoidRootPart") :: BasePart
	local hip = hum.HipHeight + root.Size.Y / 2
	-- stand on the real floor surface (the hall floor sits above FLOOR_Y)
	local rp = RaycastParams.new(); rp.FilterDescendantsInstances = { npc }
	local hit = workspace:Raycast(stand + Vector3.new(0, 12, 0), Vector3.new(0, -30, 0), rp)
	if hit then stand = Vector3.new(stand.X, hit.Position.Y, stand.Z) end
	root.Anchored = true
	npc:PivotTo(CFrame.lookAt(stand + Vector3.new(0, hip, 0), Vector3.new(anvil.X, stand.Y + hip, anvil.Z)))
	root:SetAttribute("HubInteract", "smith")

	local function weldTo(partName: string, name: string, size: Vector3, color: Color3, mat: Enum.Material, offset: CFrame, shape: Enum.PartType?)
		local host = npc:FindFirstChild(partName) :: BasePart?
		if not host then return nil end
		local p = Instance.new("Part")
		p.Name = name; p.Size = size; p.Color = color; p.Material = mat
		p.CanCollide = false; p.CanQuery = false; p.CanTouch = false; p.Massless = true
		if shape then p.Shape = shape end
		p.CFrame = host.CFrame * offset
		local w = Instance.new("WeldConstraint"); w.Part0 = host; w.Part1 = p; w.Parent = p
		p.Parent = npc
		return p
	end
	local leather = Color3.fromRGB(92, 62, 40)
	local ut = npc:FindFirstChild("UpperTorso") :: BasePart
	local lt = npc:FindFirstChild("LowerTorso") :: BasePart
	local head = npc:FindFirstChild("Head") :: BasePart
	-- leather apron, front and skirt, with a strap
	weldTo("UpperTorso", "Apron", Vector3.new(ut.Size.X * 0.8, ut.Size.Y * 0.9, 0.12), leather, Enum.Material.Leather, CFrame.new(0, -0.05, -ut.Size.Z / 2 - 0.06))
	weldTo("LowerTorso", "ApronSkirt", Vector3.new(lt.Size.X * 0.85, lt.Size.Y + 1.2, 0.12), leather, Enum.Material.Leather, CFrame.new(0, -0.55, -lt.Size.Z / 2 - 0.08))
	weldTo("UpperTorso", "Strap", Vector3.new(ut.Size.X * 1.02, 0.2, ut.Size.Z * 1.05), Color3.fromRGB(60, 40, 26), Enum.Material.Leather, CFrame.new(0, ut.Size.Y * 0.32, 0))
	-- beard and moustache
	weldTo("Head", "Beard", Vector3.new(head.Size.X * 0.8, head.Size.Y * 0.55, head.Size.Z * 0.35), Color3.fromRGB(150, 70, 40), Enum.Material.Fabric, CFrame.new(0, -head.Size.Y * 0.38, -head.Size.Z * 0.38))
	weldTo("Head", "Moustache", Vector3.new(head.Size.X * 0.55, head.Size.Y * 0.1, head.Size.Z * 0.12), Color3.fromRGB(150, 70, 40), Enum.Material.Fabric, CFrame.new(0, -head.Size.Y * 0.08, -head.Size.Z * 0.5))
	-- heavy forearm guards
	for _, n in { "LeftLowerArm", "RightLowerArm" } do
		local a = npc:FindFirstChild(n) :: BasePart?
		if a then weldTo(n, "Guard", a.Size * Vector3.new(1.2, 0.6, 1.2), leather, Enum.Material.Leather, CFrame.new(0, -a.Size.Y * 0.1, 0)) end
	end
	-- the hammer, held head-forward
	local hand = npc:FindFirstChild("RightHand") :: BasePart
	local haft = weldTo("RightHand", "HammerHaft", Vector3.new(0.25, 2.4, 0.25), Color3.fromRGB(96, 66, 40), Enum.Material.Wood,
		CFrame.new(0, -0.1, -0.9) * CFrame.Angles(math.rad(-90), 0, 0))
	if haft then
		local h = Instance.new("Part")
		h.Name = "HammerHead"; h.Size = Vector3.new(0.6, 0.6, 1.2); h.Color = Color3.fromRGB(70, 70, 78); h.Material = Enum.Material.Metal
		h.CanCollide = false; h.CanQuery = false; h.CanTouch = false; h.Massless = true
		h.CFrame = haft.CFrame * CFrame.new(0, 1.1, 0)
		local w = Instance.new("WeldConstraint"); w.Part0 = haft; w.Part1 = h; w.Parent = h
		h.Parent = npc
	end
	for _, d in npc:GetDescendants() do
		if d:IsA("BasePart") and d ~= root then d.CanCollide = false end
	end
	-- name over his head (the client rewrites "press E" for each device)
	local bb = Instance.new("BillboardGui"); bb.Size = UDim2.new(0, 200, 0, 50); bb.StudsOffset = Vector3.new(0, 1.4, 0)
	bb.AlwaysOnTop = false; bb.MaxDistance = 70; bb.Adornee = head; bb.Parent = head
	local lbl = Instance.new("TextLabel"); lbl.BackgroundTransparency = 1; lbl.Size = UDim2.new(1, 0, 1, 0)
	lbl.Font = Enum.Font.Fondamento; lbl.TextSize = 24; lbl.TextColor3 = Color3.fromRGB(255, 205, 130); lbl.TextStrokeTransparency = 0.3
	lbl.Text = "⚒ Smith — press E"; lbl.Parent = bb
	npc.Parent = hub

	-- he works the anvil: raise, strike, sparks. Joint transforms and
	-- particle bursts don't replicate, so each client plays it (Client/HubLife)
	local sparkAt = Instance.new("Attachment"); sparkAt.Name = "SmithSparks"; sparkAt.Parent = workspace.Terrain
	sparkAt.WorldPosition = anvil + Vector3.new(0.2, 4.6, 0)
	local sparks = Instance.new("ParticleEmitter")
	sparks.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparks.Color = ColorSequence.new(Color3.fromRGB(255, 200, 90), Color3.fromRGB(255, 90, 20))
	sparks.LightEmission = 1; sparks.Size = NumberSequence.new(0.25, 0)
	sparks.Lifetime = NumberRange.new(0.3, 0.6); sparks.Speed = NumberRange.new(8, 16); sparks.SpreadAngle = Vector2.new(70, 70)
	sparks.Acceleration = Vector3.new(0, -40, 0); sparks.Rate = 0; sparks.Parent = sparkAt
	game:GetService("CollectionService"):AddTag(npc, "SmithNPC") -- works the anvil (Client/HubLife)
	game:GetService("CollectionService"):AddTag(npc, "SmithTalks") -- Client/HubBanter
end

local services
local RunServiceSvc = game:GetService("RunService")
local Players = game:GetService("Players")
local entryCooldown: { [number]: number } = {}

function Hub:Init(s)
	services = s
	-- the Robux merchant's prompt opens the Store
	local CollectionService = game:GetService("CollectionService")
	local function hookStorePrompt(pp: Instance)
		if pp:IsA("ProximityPrompt") then
			pp.Triggered:Connect(function(player)
				services.MonetizationService:Push(player, true)
			end)
		end
	end
	CollectionService:GetInstanceAddedSignal("StorePrompt"):Connect(hookStorePrompt)
	for _, pp in CollectionService:GetTagged("StorePrompt") do hookStorePrompt(pp) end
	Hub.build()
	task.spawn(function()
		Hub.buildSmith()
		require(script.Parent.CastleFolk).build(Vector3.new(ORIGIN.X, G, ORIGIN.Z))
		Hub.stations = nil -- (somebody may have pressed E before these stood)
		Hub.optimize()
	end)
	RunServiceSvc.Heartbeat:Connect(function()
		local trig = Hub.entryTrigger
		if not trig then return end
		for _, player in Players:GetPlayers() do
			if services.RunManager:GetRunState(player) then continue end
			local char = player.Character
			local root = char and char:FindFirstChild("HumanoidRootPart")
			if not root then continue end
			-- over the courtyard's rail there is only grass and a long way down
			local at = root.Position
			local past = at.Z < COURT_Z0 and math.abs(at.X) > COURT_HW + 6 or at.Z < COURT_Z1 - 26 and math.abs(at.X) > 22 or at.Z < COURT_Z1 - 44
			if math.abs(at.X) < 1500 and math.abs(at.Z) < 1500 and (at.Y < G - 60 or past and at.Y < G + 4) then
				root.AssemblyLinearVelocity = Vector3.zero
				char:PivotTo(Hub.spawnCFrame())
				continue
			end
			local inFootprint = math.abs(root.Position.X - trig.cx) <= trig.hw
				and root.Position.Z >= trig.zMin and root.Position.Z <= trig.zMax
			if inFootprint and root.Position.Y <= trig.yBelow then
				local now = os.clock()
				if (entryCooldown[player.UserId] or 0) > now then continue end
				entryCooldown[player.UserId] = now + 3
				Hub:StartFromEntry(player)
			end
		end
	end)
end

function Hub:StartFromEntry(player: Player)
	-- a run is waiting for them: the way down leads back to it, never over it
	if services.RunManager:GetSavedRun(player) then
		services.RunManager:ResumeRun(player)
		return
	end
	local classId = services.RunManager:GetSelectedClass(player)
	services.RunManager:StartRun(player, classId, nil)
end

function Hub:HandleInteract(player: Player)
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then return end
	local hubModel = workspace:FindFirstChild("Hub")
	if not hubModel then return end
	-- the stations, found once (the castle has thousands of parts)
	if not Hub.stations or #Hub.stations == 0 or not Hub.stations[1]:IsDescendantOf(hubModel) then
		Hub.stations = {}
		for _, d in hubModel:GetDescendants() do
			if d:IsA("BasePart") and d:GetAttribute("HubInteract") then table.insert(Hub.stations, d) end
		end
	end
	local best, bestKind, bestDist = nil, nil, 14
	local list = table.clone(Hub.stations)
	-- the same stations stand in every depth lobby (SanctuaryService)
	if services.SanctuaryService then
		for _, d in services.SanctuaryService:Stations() do table.insert(list, d) end
	end
	for _, d in list do
		local dist = (root.Position - d.Position).Magnitude
		if dist < bestDist then best = d; bestKind = d:GetAttribute("HubInteract"); bestDist = dist end
	end
	if best then
		local Net = require(game:GetService("ReplicatedStorage").Shared.Net)
		if bestKind == "smith" then
			Net:Get(Net.Names.OpenHub):FireClient(player, { focus = "smith" })
		elseif bestKind == "soultree" and services.SoulService then
			services.SoulService:OpenFor(player)
		else
			Net:Get(Net.Names.OpenHub):FireClient(player, { focus = bestKind })
		end
	end
end

return Hub
