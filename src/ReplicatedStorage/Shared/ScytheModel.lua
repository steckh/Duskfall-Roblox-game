--!strict
-- A reaper's scythe built from parts. The generated mesh for this family came
-- out as a double-headed pickaxe, so heroes and loot use this instead.
--
-- build(length) returns a Model whose PrimaryPart "Root" is an invisible bar
-- `length` long on its Y axis, centred like a mesh would be: the haft runs
-- along Y, and the one curved blade sweeps out along +X from the top and hooks
-- back down, its sharp edge on the inside of the curve. Every other part is
-- welded to Root, so moving or welding Root moves the whole scythe.

local ScytheModel = {}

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

function ScytheModel.build(length: number, edgeColor: Color3?): Model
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
	-- haft: a round pole, a touch thinner toward the head
	local Y = CFrame.Angles(0, 0, math.rad(90)) -- cylinders run along X; stand them on Y
	part(model, root, "Haft", Vector3.new(5.7 * s, 0.24 * s, 0.24 * s), WOOD, Enum.Material.Wood,
		CFrame.new(0, -0.1 * s, 0) * Y, Enum.PartType.Cylinder)
	-- leather wraps where the hands go, and an iron butt cap
	for _, y in { -1.0, 0.55 } do
		part(model, root, "Wrap", Vector3.new(0.5 * s, 0.29 * s, 0.29 * s), WRAP, Enum.Material.Fabric,
			CFrame.new(0, y * s, 0) * Y, Enum.PartType.Cylinder)
	end
	part(model, root, "Cap", Vector3.new(0.22 * s, 0.32 * s, 0.32 * s), IRON, Enum.Material.Metal,
		CFrame.new(0, -2.95 * s, 0) * Y, Enum.PartType.Cylinder)
	-- the iron collar that holds the blade
	part(model, root, "Collar", Vector3.new(0.42 * s, 0.5 * s, 0.42 * s), IRON, Enum.Material.Metal,
		CFrame.new(0, top - 0.3 * s, 0))
	part(model, root, "Finial", Vector3.new(0.3 * s, 0.3 * s, 0.3 * s), IRON, Enum.Material.Metal,
		CFrame.new(0, top - 0.02 * s, 0) * CFrame.Angles(0, math.rad(45), math.rad(45)))

	-- the blade: a wide, gentle arc around a centre well below it, leaving the
	-- collar near level and drooping toward the tip; the spine is the outer edge
	local R = 3.3 * s
	local a0, a1 = math.rad(101), math.rad(36)
	local cx = 0.05 * s - R * math.cos(a0)
	local cy = top - 0.12 * s - R * math.sin(a0)
	local SEG = 11
	for i = 1, SEG do
		local t0, t1 = (i - 1) / SEG, i / SEG
		local am = a0 + (a1 - a0) * (t0 + t1) / 2
		local w = (0.6 - 0.52 * ((t0 + t1) / 2) ^ 1.6) * s -- tapers to the tip
		local len = R * math.abs(a1 - a0) / SEG + 0.06 * s
		local rm = R - w / 2
		local px, py = cx + rm * math.cos(am), cy + rm * math.sin(am)
		-- long axis (X) along the tangent of a clockwise sweep
		local rot = math.atan2(-math.cos(am), math.sin(am))
		local cf = CFrame.new(px, py, 0) * CFrame.Angles(0, 0, rot)
		part(model, root, "Blade", Vector3.new(len, w, 0.09 * s), STEEL, Enum.Material.Metal, cf)
		-- the honed inner edge
		part(model, root, "Edge", Vector3.new(len, 0.09 * s, 0.05 * s), edgeColor or EDGE, Enum.Material.Metal,
			cf * CFrame.new(0, -w / 2 + 0.03 * s, 0))
	end
	-- a short tang wrapping back past the haft, so the blade reads as one-sided
	part(model, root, "Tang", Vector3.new(0.5 * s, 0.22 * s, 0.1 * s), IRON, Enum.Material.Metal,
		CFrame.new(-0.25 * s, top - 0.3 * s, 0) * CFrame.Angles(0, 0, math.rad(-25)))

	return model
end

return ScytheModel
