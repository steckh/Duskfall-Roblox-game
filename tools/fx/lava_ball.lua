--!nonstrict
-- lava_ball
-- The meteor: a lumpy ball of cracked crust with molten seams that glow. The
-- seams sit lower than the plates, as painted in tools/fx/textures.js ("lava").
-- Run it in Studio's Edit mode:
--   print(require(<this module>)(<folder>, { color =, normal =, rough =, glow = }))
local AssetService = game:GetService("AssetService")
local ACROSS, DOWN = 40, 20

return function(parent: Instance, maps): string
	local picture = AssetService:CreateEditableImageAsync(Content.fromUri(maps.glow))
	local w, h = picture.Size.X, picture.Size.Y
	local px = picture:ReadPixelsBuffer(Vector2.zero, picture.Size)
	local function seam(u: number, v: number): number
		local sum, n = 0, 0
		for dx = -6, 6, 3 do
			for dy = -6, 6, 3 do
				local x, y = (math.floor(u * w) + dx) % w, math.clamp(math.floor(v * h) + dy, 0, h - 1)
				sum += buffer.readu8(px, (y * w + x) * 4) / 255
				n += 1
			end
		end
		return sum / n
	end
	local mesh = AssetService:CreateEditableMesh()
	local verts, uvs, at = {}, {}, {}
	for j = 0, DOWN do
		verts[j], uvs[j], at[j] = {}, {}, {}
		for i = 0, ACROSS do
			local u, v = i / ACROSS, j / DOWN
			local a, b = u * math.pi * 2, v * math.pi
			local dir = Vector3.new(math.sin(b) * math.cos(a), math.cos(b), math.sin(b) * math.sin(a))
			-- (the poles and the join take one value each, or the ball would split there)
			local low = (j == 0 or j == DOWN) and 0.3 or seam(i == ACROSS and 0 or u, v)
			local lump = math.noise(dir.X * 1.6 + 4.2, dir.Y * 1.6 + 1.7, dir.Z * 1.6 + 8.3) * 0.17 + math.noise(dir.X * 3.7 + 1.2, dir.Y * 3.7 + 5.7, dir.Z * 3.7 + 2.3) * 0.08
			at[j][i] = dir * (0.5 + lump - low * 0.06)
			uvs[j][i] = mesh:AddUV(Vector2.new(u, v))
			verts[j][i] = i == ACROSS and verts[j][0] or (j == 0 or j == DOWN) and i > 0 and verts[j][0] or mesh:AddVertex(at[j][i])
		end
	end
	-- a normal for each point, from the points about it
	local normals = {}
	for j = 0, DOWN do
		normals[j] = {}
		for i = 0, ACROSS do
			if j == 0 or j == DOWN then
				normals[j][i] = normals[j][0] or mesh:AddNormal(Vector3.new(0, j == 0 and 1 or -1, 0))
			elseif i == ACROSS then
				normals[j][i] = normals[j][0]
			else
				local n = (at[j][(i + 1) % ACROSS] - at[j][(i - 1) % ACROSS]):Cross(at[j - 1][i] - at[j + 1][i])
				if n:Dot(at[j][i]) < 0 then n = -n end
				normals[j][i] = mesh:AddNormal(n.Unit)
			end
		end
	end
	local function tri(p, q, r)
		if verts[p[1]][p[2]] == verts[q[1]][q[2]] or verts[q[1]][q[2]] == verts[r[1]][r[2]] or verts[p[1]][p[2]] == verts[r[1]][r[2]] then return end
		local a, b, c = at[p[1]][p[2]], at[q[1]][q[2]], at[r[1]][r[2]]
		if (b - a):Cross(c - a):Dot(a + b + c) < 0 then q, r = r, q end
		local face = mesh:AddTriangle(verts[p[1]][p[2]], verts[q[1]][q[2]], verts[r[1]][r[2]])
		mesh:SetFaceUVs(face, { uvs[p[1]][p[2]], uvs[q[1]][q[2]], uvs[r[1]][r[2]] })
		mesh:SetFaceNormals(face, { normals[p[1]][p[2]], normals[q[1]][q[2]], normals[r[1]][r[2]] })
	end
	for j = 0, DOWN - 1 do
		for i = 0, ACROSS - 1 do
			tri({ j, i }, { j + 1, i }, { j, i + 1 })
			tri({ j, i + 1 }, { j + 1, i }, { j + 1, i + 1 })
		end
	end
	local content = AssetService:CreatePlatformContentAsync(mesh, Enum.AssetType.Mesh, { Name = "Duskfall lava ball" })
	local part = AssetService:CreateMeshPartAsync(content, { CollisionFidelity = Enum.CollisionFidelity.Box })
	part.Name = "LavaBall"
	part.Size = Vector3.one * 5
	part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch = true, false, false, false
	local skin = Instance.new("SurfaceAppearance")
	skin.ColorMap, skin.NormalMap, skin.RoughnessMap = maps.color, maps.normal, maps.rough
	skin.EmissiveMaskContent = Content.fromUri(maps.glow)
	skin.EmissiveStrength = 5
	skin.Parent = part
	local old = parent:FindFirstChild("LavaBall")
	if old then old:Destroy() end
	part.Parent = parent
	local n = #mesh:GetFaces()
	mesh:Destroy()
	return ("LavaBall %d triangles %s"):format(n, part.MeshId)
end
