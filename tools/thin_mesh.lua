--!nonstrict
--!native
--!optimize 2
-- thin_mesh
-- The generated props came at 6,000 to 10,000 triangles each, and a floor
-- stands a hundred of them. This makes copies with far fewer, keeping the
-- outline and the texture: it merges points whose loss changes the surface the
-- least (quadric error), and carries each corner's place on the texture along.
-- Run it in Studio's Edit mode: editing a mesh is off while the game plays.
--
--   local thin = require(<this module>)
--   print(thin.swap(game.ReplicatedStorage.Assets.Props.Crate, 800))
--
-- `swap` uploads the new mesh and puts it on the part where it stands, so keep
-- a copy of the part first. The full ones are in ServerStorage.FullMeshes.

local AssetService = game:GetService("AssetService")

local thin = {}

local SLICE = 0.03       -- seconds of work between breaths, so Studio stays awake
local CREASE = 0.6       -- corners share a normal while faces turn less than this (cosine)
local TORN = 0.35        -- price of moving a corner off its patch of the texture

export type Raw = { pos: { Vector3 }, tri: { { number } }, uv: { { any } }, uvAt: { [any]: Vector2 } }

-- the mesh as plain tables, points that share a place welded into one
function thin.read(source: MeshPart): Raw
	local mesh = AssetService:CreateEditableMeshAsync(source.MeshContent)
	local pos, at, weld = {}, {}, {}
	for _, id in mesh:GetVertices() do
		local p = mesh:GetPosition(id)
		local key = ("%.5f,%.5f,%.5f"):format(p.X, p.Y, p.Z)
		if not at[key] then
			table.insert(pos, p)
			at[key] = #pos
		end
		weld[id] = at[key]
	end
	local tri, uv, uvAt, uvKey = {}, {}, {}, {}
	for _, f in mesh:GetFaces() do
		local v, t = mesh:GetFaceVertices(f), mesh:GetFaceUVs(f)
		local a, b, c = weld[v[1]], weld[v[2]], weld[v[3]]
		if a ~= b and b ~= c and a ~= c then
			local ids = {}
			for k = 1, 3 do
				local place = t[k] and t[k] ~= 0 and mesh:GetUV(t[k]) or Vector2.zero
				-- one number per point of the texture, however often it is listed
				local key = ("%.5f,%.5f"):format(place.X, place.Y)
				if not uvKey[key] then
					table.insert(uvAt, place)
					uvKey[key] = #uvAt
				end
				ids[k] = uvKey[key]
			end
			table.insert(tri, { a, b, c })
			table.insert(uv, ids)
		end
	end
	mesh:Destroy()
	return { pos = pos, tri = tri, uv = uv, uvAt = uvAt }
end

-- merge points until about `want` triangles are left
function thin.reduce(raw: Raw, want: number): (number, number)
	local pos, tri, uv = raw.pos, raw.tri, raw.uv
	local low, high = pos[1], pos[1]
	for _, p in pos do low, high = low:Min(p), high:Max(p) end
	local unit = 1 / math.max((high - low).Magnitude, 1e-6)
	local P = table.create(#pos)
	for i, p in pos do P[i] = p * unit end

	-- the faces round each point
	local faces: { { [number]: boolean } } = table.create(#P)
	for i = 1, #P do faces[i] = {} end
	local alive = table.create(#tri, true)
	for f, t in tri do
		for k = 1, 3 do faces[t[k]][f] = true end
	end

	-- a point's quadric: the sum of squared distances to the planes round it
	local Q = table.create(#P)
	for i = 1, #P do Q[i] = table.create(10, 0) end
	local function addPlane(i: number, n: Vector3, d: number, w: number)
		local q, a, b, c = Q[i], n.X, n.Y, n.Z
		q[1] += w * a * a; q[2] += w * a * b; q[3] += w * a * c; q[4] += w * a * d
		q[5] += w * b * b; q[6] += w * b * c; q[7] += w * b * d
		q[8] += w * c * c; q[9] += w * c * d; q[10] += w * d * d
	end
	local function cost(q, r, p: Vector3): number
		local x, y, z = p.X, p.Y, p.Z
		return (q[1] + r[1]) * x * x + 2 * (q[2] + r[2]) * x * y + 2 * (q[3] + r[3]) * x * z + 2 * (q[4] + r[4]) * x
			+ (q[5] + r[5]) * y * y + 2 * (q[6] + r[6]) * y * z + 2 * (q[7] + r[7]) * y
			+ (q[8] + r[8]) * z * z + 2 * (q[9] + r[9]) * z + q[10] + r[10]
	end
	local edges: { [number]: number } = {}
	local span = #P + 1
	for f, t in tri do
		local a, b, c = P[t[1]], P[t[2]], P[t[3]]
		local n = (b - a):Cross(c - a)
		local area = n.Magnitude
		if area > 1e-14 then
			n /= area
			for k = 1, 3 do addPlane(t[k], n, -n:Dot(a), area) end
		end
		for k = 1, 3 do
			local u, v = t[k], t[k % 3 + 1]
			local key = math.min(u, v) * span + math.max(u, v)
			edges[key] = (edges[key] or 0) + 1
		end
	end
	-- hold open rims where they are: a wall standing on each
	for f, t in tri do
		for k = 1, 3 do
			local u, v = t[k], t[k % 3 + 1]
			if edges[math.min(u, v) * span + math.max(u, v)] ~= 1 then continue end
			local a, b, c = P[u], P[v], P[t[(k + 1) % 3 + 1]]
			local n = (b - a):Cross((b - a):Cross(c - a))
			if n.Magnitude > 1e-14 then
				n = n.Unit
				local w = (b - a).Magnitude ^ 2 * 4
				addPlane(u, n, -n:Dot(a), w)
				addPlane(v, n, -n:Dot(a), w)
			end
		end
	end

	-- the cheapest merge first (a heap; stale entries are skipped by stamp)
	local heap, size = {}, 0
	local stamp = table.create(#P, 0)
	local gone = table.create(#P, false)
	local function push(e)
		size += 1
		local i = size
		while i > 1 do
			local up = i // 2
			if heap[up][1] <= e[1] then break end
			heap[i] = heap[up]
			i = up
		end
		heap[i] = e
	end
	local function pop()
		local top, last = heap[1], heap[size]
		heap[size] = nil
		size -= 1
		if size > 0 then
			local i = 1
			while true do
				local c = i * 2
				if c > size then break end
				if c < size and heap[c + 1][1] < heap[c][1] then c += 1 end
				if heap[c][1] >= last[1] then break end
				heap[i] = heap[c]
				i = c
			end
			heap[i] = last
		end
		return top
	end

	-- where u's places on the texture go when u moves onto v; nil: nowhere
	local function carry(u: number, v: number): ({ [number]: number }, number)
		local map = {}
		for f in faces[u] do
			local t = tri[f]
			local iu, iv
			for k = 1, 3 do
				if t[k] == u then iu = k elseif t[k] == v then iv = k end
			end
			if iv then map[uv[f][iu]] = uv[f][iv] end
		end
		local torn = 0
		for f in faces[u] do
			local t = tri[f]
			if t[1] == v or t[2] == v or t[3] == v then continue end
			local k = t[1] == u and 1 or t[2] == u and 2 or 3
			if not map[uv[f][k]] then torn += 1 end
		end
		return map, torn
	end
	local function offer(u: number, v: number)
		local _, torn = carry(u, v)
		local long = (P[u] - P[v]).Magnitude
		push({ math.max(cost(Q[u], Q[v], P[v]), 0) + torn * TORN * long ^ 4 + 1e-9 * long, u, v, stamp[u], stamp[v] })
	end
	local function around(u: number): { [number]: boolean }
		local set = {}
		for f in faces[u] do
			for _, w in tri[f] do if w ~= u then set[w] = true end end
		end
		return set
	end

	local clock = os.clock()
	local function breathe()
		if os.clock() - clock > SLICE then
			task.wait()
			clock = os.clock()
		end
	end
	for key in edges do
		local u, v = key // span, key % span
		offer(u, v)
		offer(v, u)
		breathe()
	end

	local count, before = #tri, #tri
	while count > want and size > 0 do
		breathe()
		local e = pop()
		local u, v = e[2], e[3]
		if gone[u] or gone[v] or stamp[u] ~= e[4] or stamp[v] ~= e[5] then continue end
		-- they may share only the corners of the faces between them, or the skin
		-- would fold onto itself
		local shared, both = 0, 0
		for f in faces[u] do
			if faces[v][f] then shared += 1 end
		end
		if shared == 0 then continue end
		local nu, nv = around(u), around(v)
		for w in nu do if nv[w] then both += 1 end end
		if both > shared then continue end
		-- no face may turn over
		local ok = true
		for f in faces[u] do
			if faces[v][f] then continue end
			local t = tri[f]
			local a, b, c = P[t[1]], P[t[2]], P[t[3]]
			local was = (b - a):Cross(c - a)
			if t[1] == u then a = P[v] elseif t[2] == u then b = P[v] else c = P[v] end
			local now = (b - a):Cross(c - a)
			if now.Magnitude < 1e-12 or was:Dot(now) < 0.25 * was.Magnitude * now.Magnitude then
				ok = false
				break
			end
		end
		if not ok then continue end

		local map = carry(u, v)
		for f in faces[u] do
			local t = tri[f]
			if faces[v][f] then
				alive[f] = false
				count -= 1
				for _, w in t do if w ~= u then faces[w][f] = nil end end
			else
				for k = 1, 3 do
					if t[k] == u then
						t[k] = v
						uv[f][k] = map[uv[f][k]] or uv[f][k]
					end
				end
				faces[v][f] = true
			end
		end
		gone[u] = true
		faces[u] = {}
		for k = 1, 10 do Q[v][k] += Q[u][k] end
		stamp[v] += 1
		for w in around(v) do
			offer(v, w)
			offer(w, v)
		end
	end

	local tri2, uv2 = {}, {}
	for f, t in tri do
		if alive[f] then
			table.insert(tri2, t)
			table.insert(uv2, uv[f])
		end
	end
	raw.tri, raw.uv = tri2, uv2
	return before, #tri2
end

-- the plain tables as a mesh again, its middle on its own zero
function thin.write(raw: Raw): (any, Vector3, Vector3)
	local mesh = AssetService:CreateEditableMesh()
	local low, high = Vector3.one * math.huge, -Vector3.one * math.huge
	for _, t in raw.tri do
		for _, v in t do low, high = low:Min(raw.pos[v]), high:Max(raw.pos[v]) end
	end
	local middle = (low + high) / 2
	local vert, place, round, normal = {}, {}, {}, {}
	for f, t in raw.tri do
		local a, b, c = raw.pos[t[1]], raw.pos[t[2]], raw.pos[t[3]]
		normal[f] = (b - a):Cross(c - a)
		for _, v in t do
			if not vert[v] then
				vert[v] = mesh:AddVertex(raw.pos[v] - middle)
				round[v] = {}
			end
			table.insert(round[v], f)
		end
	end
	for f, t in raw.tri do
		local id = mesh:AddTriangle(vert[t[1]], vert[t[2]], vert[t[3]])
		local uvs, normals = {}, {}
		local own = normal[f].Unit
		for k = 1, 3 do
			local key = raw.uv[f][k]
			if not place[key] then place[key] = mesh:AddUV(raw.uvAt[key]) end
			uvs[k] = place[key]
			-- smooth over gentle turns, sharp over an edge
			local sum = Vector3.zero
			for _, g in round[t[k]] do
				if normal[g].Magnitude > 0 and normal[g].Unit:Dot(own) > CREASE then sum += normal[g] end
			end
			normals[k] = mesh:AddNormal(sum.Magnitude > 0 and sum.Unit or own)
		end
		mesh:SetFaceUVs(id, uvs)
		mesh:SetFaceNormals(id, normals)
	end
	return mesh, high - low, middle
end

local function upload(mesh: any, name: string): any
	for try = 1, 6 do
		local ok, res = pcall(function()
			return AssetService:CreatePlatformContentAsync(mesh, Enum.AssetType.Mesh, { Name = name })
		end)
		if ok then return res end
		if try == 6 then error(type(res) == "table" and tostring(res.Code) .. " " .. tostring(res.Message) or tostring(res)) end
		task.wait(type(res) == "table" and res.RetryAfter or 4 * try)
	end
	return nil
end

-- give `part` a thinner mesh, the same size, place and texture as before.
-- keep = true doesn't upload it: good for a look, lost when Studio closes
function thin.swap(part: MeshPart, want: number, keep: boolean?): string
	local raw = thin.read(part)
	local low, high = raw.pos[1], raw.pos[1]
	for _, p in raw.pos do low, high = low:Min(p), high:Max(p) end
	local before, after = thin.reduce(raw, want)
	local mesh, size, middle = thin.write(raw)
	local content = keep and Content.fromObject(mesh) or upload(mesh, (part:GetFullName():gsub("^.*Assets%.", ""):sub(1, 44)) .. " light")
	local new = AssetService:CreateMeshPartAsync(content, { CollisionFidelity = part.CollisionFidelity, RenderFidelity = part.RenderFidelity })
	local worn, texture = part.Size / part.MeshSize, part.TextureContent
	local at = part.CFrame * CFrame.new((middle - (low + high) / 2) * worn)
	part:ApplyMesh(new)
	part.TextureContent = texture -- (applying a mesh drops it)
	part.Size = size * worn
	part.CFrame = at
	if not keep then mesh:Destroy() end
	return ("%s: %d -> %d, %s"):format(part:GetFullName():gsub("^.*Assets%.", ""), before, after, part.MeshId)
end

return thin
