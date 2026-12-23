--!nonstrict
-- rocks
-- The cave's stalagmites and stalactites were stretched boxes, and its boulders
-- plain balls. This makes two small stone meshes for them: Spike (56 triangles,
-- standing on its wide end) and Rock (80). Run it in Studio's Edit mode.
--
--   print(require(<this module>)(game.ReplicatedStorage.Assets.Props))

local AssetService = game:GetService("AssetService")

local function spike(rng: Random): { { Vector3 } }
	local SIDES = 7
	local rings = { { -0.5, 0.5 }, { -0.26, 0.38 }, { 0.02, 0.26 }, { 0.28, 0.14 } }
	local ring = {}
	for r, at in rings do
		ring[r] = {}
		-- each ring leans a little its own way, so no two sides match
		local lean = Vector3.new(rng:NextNumber(-0.04, 0.04), 0, rng:NextNumber(-0.04, 0.04)) * (r - 1)
		for s = 1, SIDES do
			local a = (s + (r % 2) * 0.4) / SIDES * math.pi * 2
			local wide = at[2] * rng:NextNumber(0.84, 1.06)
			ring[r][s] = Vector3.new(math.cos(a) * wide, at[1] + (r > 1 and rng:NextNumber(-0.04, 0.04) or 0), math.sin(a) * wide) + lean
		end
	end
	local tip, foot = Vector3.new(0.03, 0.5, -0.02), Vector3.new(0, -0.5, 0)
	local tris = {}
	for s = 1, SIDES do
		local n = s % SIDES + 1
		table.insert(tris, { foot, ring[1][s], ring[1][n] })
		for r = 1, #rings - 1 do
			table.insert(tris, { ring[r][s], ring[r + 1][s], ring[r][n] })
			table.insert(tris, { ring[r][n], ring[r + 1][s], ring[r + 1][n] })
		end
		table.insert(tris, { ring[#rings][s], tip, ring[#rings][n] })
	end
	return tris
end

local function rock(rng: Random): { { Vector3 } }
	local g = (1 + math.sqrt(5)) / 2
	local v = {
		Vector3.new(-1, g, 0), Vector3.new(1, g, 0), Vector3.new(-1, -g, 0), Vector3.new(1, -g, 0),
		Vector3.new(0, -1, g), Vector3.new(0, 1, g), Vector3.new(0, -1, -g), Vector3.new(0, 1, -g),
		Vector3.new(g, 0, -1), Vector3.new(g, 0, 1), Vector3.new(-g, 0, -1), Vector3.new(-g, 0, 1),
	}
	local faces = {
		{ 1, 12, 6 }, { 1, 6, 2 }, { 1, 2, 8 }, { 1, 8, 11 }, { 1, 11, 12 }, { 2, 6, 10 }, { 6, 12, 5 }, { 12, 11, 3 }, { 11, 8, 7 }, { 8, 2, 9 },
		{ 4, 10, 5 }, { 4, 5, 3 }, { 4, 3, 7 }, { 4, 7, 9 }, { 4, 9, 10 }, { 5, 10, 6 }, { 3, 5, 12 }, { 7, 3, 11 }, { 9, 7, 8 }, { 10, 9, 2 },
	}
	-- one shape per direction, so faces that share a corner stay joined
	local worn = {}
	local function wear(p: Vector3): Vector3
		p = p.Unit
		local key = ("%.3f,%.3f,%.3f"):format(p.X, p.Y, p.Z)
		worn[key] = worn[key] or p * 0.5 * rng:NextNumber(0.8, 1.05)
		return worn[key]
	end
	local tris = {}
	for _, f in faces do
		local a, b, c = v[f[1]], v[f[2]], v[f[3]]
		local ab, bc, ca = (a + b) / 2, (b + c) / 2, (c + a) / 2
		for _, t in { { a, ab, ca }, { b, bc, ab }, { c, ca, bc }, { ab, bc, ca } } do
			table.insert(tris, { wear(t[1]), wear(t[2]), wear(t[3]) })
		end
	end
	return tris
end

local function build(tris: { { Vector3 } }, tall: boolean): any
	local mesh = AssetService:CreateEditableMesh()
	local low, high = Vector3.one * 9, -Vector3.one * 9
	for _, t in tris do for _, p in t do low, high = low:Min(p), high:Max(p) end end
	local middle, size = (low + high) / 2, high - low
	local ids = {}
	local function vertex(p: Vector3): number
		local key = ("%.4f,%.4f,%.4f"):format(p.X, p.Y, p.Z)
		ids[key] = ids[key] or mesh:AddVertex((p - middle) / size) -- one stud each way
		return ids[key]
	end
	for _, t in tris do
		local a, b, c = t[1], t[2], t[3]
		local n = (b - a):Cross(c - a)
		-- outward: from the point on the upright line through the middle, at the
		-- face's own height (its underside faces down)
		local out = (a + b + c) / 3 - middle
		if math.abs(n.Unit.Y) < 0.98 and tall then out *= Vector3.new(1, 0, 1) end
		if n:Dot(out) < 0 then b, c, n = c, b, -n end
		local face = mesh:AddTriangle(vertex(a), vertex(b), vertex(c))
		local flat = mesh:AddNormal(n.Unit) -- hard edges: broken stone
		mesh:SetFaceNormals(face, { flat, flat, flat })
	end
	return mesh
end

return function(parent: Instance): string
	local out = {}
	for name, shape in { Spike = spike, Rock = rock } do
		local mesh = build(shape(Random.new(11)), name == "Spike")
		local content = AssetService:CreatePlatformContentAsync(mesh, Enum.AssetType.Mesh, { Name = "Duskfall cave " .. name:lower() })
		local part = AssetService:CreateMeshPartAsync(content, { CollisionFidelity = Enum.CollisionFidelity.Hull })
		part.Name = name
		part.Size = Vector3.one * 4
		part.Anchored = true
		part.Material = Enum.Material.Rock
		local old = parent:FindFirstChild(name)
		if old then old:Destroy() end
		part.Parent = parent
		table.insert(out, ("%s %d triangles %s"):format(name, #mesh:GetFaces(), part.MeshId))
		mesh:Destroy()
	end
	return table.concat(out, "\n")
end
