--!strict
-- A reaper's scythe built from parts. The generated mesh for this family came
-- out as a double-headed pickaxe, so heroes and loot use this instead.
--
-- build(length, look) returns a Model whose PrimaryPart "Root" is an invisible bar
-- `length` long on its Y axis, centred like a mesh would be: the haft runs
-- along Y, and the one curved blade sweeps out along +X from the top and hooks
-- back down, its sharp edge on the inside of the curve. Every other part is
-- welded to Root, so moving or welding Root moves the whole scythe.
--
-- `look` (all optional) makes one scythe unlike the next: its colours and
-- materials, how far the blade curls (`from` and `to`, degrees around a circle
-- of `radius`), how wide it is at the collar and what tops the haft.

local ScytheModel = {}

export type Look = {
	wood: Color3?, wrap: Color3?, iron: Color3?, steel: Color3?, edge: Color3?,
	woodMat: Enum.Material?, steelMat: Enum.Material?, edgeMat: Enum.Material?,
	radius: number?, from: number?, to: number?, width: number?, segments: number?,
	gem: Color3?,      -- a glowing stone on top
	back: string?,     -- behind the haft: "tang" | "spike" | "hook" | "none"
}

local WOOD = Color3.fromRGB(58, 40, 32)
local WRAP = Color3.fromRGB(36, 28, 26)
local IRON = Color3.fromRGB(62, 64, 72)
local STEEL = Color3.fromRGB(96, 100, 112)
local EDGE = Color3.fromRGB(210, 216, 228)

local function part(model: Model, root: BasePart, name: string, size: Vector3, color: Color3,
	material: Enum.Material, cf: CFrame, shape: Enum.PartType?): BasePart
	local p = Instance.new("Part")
	p.Name = name
	if shape then p.Shape = shape end
	p.Size = size
	p.Color = color
	p.Material = material
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CFrame = root.CFrame * cf
	-- a fixed-offset Weld (not a WeldConstraint) so the blade follows Root
	-- however Root is moved, in or out of the workspace
	local w = Instance.new("Weld")
	w.Part0 = root
	w.Part1 = p
	w.C0 = cf
	w.Parent = p
	p.Parent = model
	return p
end

function ScytheModel.build(length: number, look: Look?): Model
	local k: Look = look or {}
	local wood, wrap, iron = k.wood or WOOD, k.wrap or WRAP, k.iron or IRON
	local steel, edge = k.steel or STEEL, k.edge or EDGE
	local steelMat = k.steelMat or Enum.Material.Metal
	local s = length / 6 -- designed at 6 studs long
	local model = Instance.new("Model")
	model.Name = "Scythe"
	local root = Instance.new("Part")
	root.Name = "Root"
	root.Size = Vector3.new(0.2, length, 0.2)
	root.Transparency = 1
	root.CanCollide = false
	root.CanQuery = false
	root.CanTouch = false
	root.Massless = true
	root.CFrame = CFrame.new()
	root.Parent = model
	model.PrimaryPart = root

	local top = 3 * s
	-- haft: a round pole
	local Y = CFrame.Angles(0, 0, math.rad(90)) -- cylinders run along X; stand them on Y
	part(model, root, "Haft", Vector3.new(5.7 * s, 0.24 * s, 0.24 * s), wood, k.woodMat or Enum.Material.Wood,
		CFrame.new(0, -0.1 * s, 0) * Y, Enum.PartType.Cylinder)
	-- a leather wrap where the hands go, and an iron butt cap
	part(model, root, "Wrap", Vector3.new(1.1 * s, 0.29 * s, 0.29 * s), wrap, Enum.Material.Fabric,
		CFrame.new(0, -0.8 * s, 0) * Y, Enum.PartType.Cylinder)
	part(model, root, "Cap", Vector3.new(0.22 * s, 0.32 * s, 0.32 * s), iron, Enum.Material.Metal,
		CFrame.new(0, -2.95 * s, 0) * Y, Enum.PartType.Cylinder)
	-- the collar that holds the blade
	part(model, root, "Collar", Vector3.new(0.42 * s, 0.5 * s, 0.42 * s), iron, Enum.Material.Metal,
		CFrame.new(0, top - 0.3 * s, 0))
	if k.gem then
		part(model, root, "Gem", Vector3.new(0.42 * s, 0.42 * s, 0.42 * s), k.gem, Enum.Material.Neon,
			CFrame.new(0, top + 0.05 * s, 0), Enum.PartType.Ball)
	end

	-- the blade: a wide, gentle arc around a centre well below it, leaving the
	-- collar near level and drooping toward the tip; the spine is the outer edge
	local R = (k.radius or 3.3) * s
	local a0, a1 = math.rad(k.from or 101), math.rad(k.to or 36)
	local cx = 0.05 * s - R * math.cos(a0)
	local cy = top - 0.12 * s - R * math.sin(a0)
	local wide = k.width or 0.6
	local SEG = k.segments or 5
	for i = 1, SEG do
		local mid = (i - 0.5) / SEG
		local am = a0 + (a1 - a0) * mid
		local w = (wide - (wide - 0.08) * mid ^ 1.6) * s -- tapers to the tip
		-- (a little overlap closes the wedge-shaped gaps along the spine)
		local len = R * math.abs(a1 - a0) / SEG + 0.12 * s
		local rm = R - w / 2
		local px, py = cx + rm * math.cos(am), cy + rm * math.sin(am)
		-- long axis (X) along the tangent of a clockwise sweep
		local rot = math.atan2(-math.cos(am), math.sin(am))
		local cf = CFrame.new(px, py, 0) * CFrame.Angles(0, 0, rot)
		part(model, root, "Blade", Vector3.new(len, w, 0.09 * s), steel, steelMat, cf)
		-- the honed inner edge
		part(model, root, "Edge", Vector3.new(len, 0.1 * s, 0.05 * s), edge, k.edgeMat or Enum.Material.Metal,
			cf * CFrame.new(0, -w / 2 + 0.03 * s, 0))
	end
	-- a short tang wrapping back past the haft, so the blade reads as one-sided
	local back = k.back or "tang"
	if back == "tang" then
		part(model, root, "Tang", Vector3.new(0.5 * s, 0.22 * s, 0.1 * s), iron, Enum.Material.Metal,
			CFrame.new(-0.25 * s, top - 0.3 * s, 0) * CFrame.Angles(0, 0, math.rad(-25)))
	elseif back == "spike" then
		part(model, root, "Tang", Vector3.new(1.0 * s, 0.16 * s, 0.12 * s), steel, steelMat,
			CFrame.new(-0.55 * s, top - 0.2 * s, 0) * CFrame.Angles(0, 0, math.rad(-12)))
	elseif back == "hook" then
		part(model, root, "Tang", Vector3.new(0.7 * s, 0.2 * s, 0.1 * s), steel, steelMat,
			CFrame.new(-0.4 * s, top - 0.2 * s, 0) * CFrame.Angles(0, 0, math.rad(20)))
		part(model, root, "Hook", Vector3.new(0.5 * s, 0.14 * s, 0.1 * s), edge, k.edgeMat or Enum.Material.Metal,
			CFrame.new(-0.8 * s, top - 0.52 * s, 0) * CFrame.Angles(0, 0, math.rad(68)))
	end

	return model
end

return ScytheModel
