-- Studio tool (not part of the game): the generated hero bodies have flat open
-- hands. This bends a copy of each hand's own mesh round a handle and stores it
-- in the body as "RightFist" / "LeftFist", invisible until Client/HeroBody closes
-- the hand. Its "Grip" attachment is the middle of the hole in the fist: +Y out
-- of the thumb side (where a blade goes), -Z along the knuckles, out of the arm.
--   local fist = require(thisModule)
--   fist.preview(body)   -- closes the hands on the model only, nothing uploaded
--   fist.upload(body)    -- uploads the bent meshes, as private assets
local AssetService = game:GetService("AssetService")

local made: { [any]: { any } } = {}
local fist = {}

-- all lengths below are in hand lengths (wrist to fingertip)
local KNUCKLE = 0.54 -- where the fingers start to bend
local HOLE = 0.108   -- radius of the handle the fingers close round
local TURN = 4.0     -- how far the fingertips have turned, in radians

local function smooth(a: number, b: number, x: number): number
	local t = math.clamp((x - a) / (b - a), 0, 1)
	return t * t * (3 - 2 * t)
end

function fist.bend(hand: any, side: string): (any, Vector3, any)
	local em = AssetService:CreateEditableMeshAsync(hand.MeshContent)
	local ids = em:GetVertices()
	local lo, hi = Vector3.one * 1e9, Vector3.one * -1e9
	for _, v in ids do local p = em:GetPosition(v) lo = lo:Min(p) hi = hi:Max(p) end
	local mid, k = (lo + hi) / 2, hand.Size / (hi - lo)
	local wrist = hand[side .. "WristRigAttachment"].Position
	-- the hanging frame: fingers down, thumb forward (-Z), and `palm` is +X here for either hand
	local up = CFrame.new(wrist) * hand.Upright.CFrame.Rotation
	local mirror = side == "Right" and -1 or 1
	local function toHang(p: Vector3): Vector3
		local q = up:PointToObjectSpace((p - mid) * k)
		return Vector3.new(q.X * mirror, q.Y, q.Z)
	end
	local function toPart(q: Vector3): Vector3 return up * Vector3.new(q.X * mirror, q.Y, q.Z) end

	local pos, low = {}, 0
	for _, v in ids do pos[v] = toHang(em:GetPosition(v)) low = math.min(low, pos[v].Y) end
	local L = -low
	local yk = -KNUCKLE * L

	-- vertices that share a place are one point of the surface
	local key, near = {}, {}
	for v, p in pos do
		local s = ("%d,%d,%d"):format(math.round(p.X / L * 400), math.round(p.Y / L * 400), math.round(p.Z / L * 400))
		key[v] = s
		near[s] = near[s] or { p = p, to = {} }
	end
	for _, f in em:GetFaces() do
		local a = em:GetFaceVertices(f)
		for i = 1, 3 do near[key[a[i]]].to[key[a[i % 3 + 1]]] = true near[key[a[i % 3 + 1]]].to[key[a[i]]] = true end
	end

	-- the thumb: from its tip (the point furthest forward and palmward beside the
	-- fingers) back along the surface
	local tip, best = nil, -1e9
	for s, n in near do
		local y = -n.p.Y / L
		if y > 0.3 and y < 0.8 then
			local score = (n.p.X - n.p.Z) / L - math.abs(y - 0.6) * 0.5
			if score > best then best = score tip = s end
		end
	end
	local far, open = { [tip] = 0 }, { tip }
	while #open > 0 do
		local at = 1
		for i = 2, #open do if far[open[i]] < far[open[at]] then at = i end end
		local s = table.remove(open, at)
		for t in near[s].to do
			local d = far[s] + (near[t].p - near[s].p).Magnitude
			if d < 0.62 * L and d < (far[t] or 1e9) then
				if not far[t] then table.insert(open, t) end
				far[t] = d
			end
		end
	end
	local function thumb(v): number return 1 - smooth(0.33, 0.47, (far[key[v]] or 1e9) / L) end

	-- the middle of the palm at the knuckles
	local x0, x1, z0, z1 = 1e9, -1e9, 1e9, -1e9
	for v, p in pos do
		if math.abs(p.Y - yk) < 0.07 * L and thumb(v) < 0.05 then
			x0 = math.min(x0, p.X) x1 = math.max(x1, p.X) z0 = math.min(z0, p.Z) z1 = math.max(z1, p.Z)
		end
	end
	local xc, zc, thick = (x0 + x1) / 2, (z0 + z1) / 2, x1 - x0
	-- the fingers lean a little: follow their middle line
	local fx, fz, fn = 0, 0, 0
	for v, p in pos do
		if p.Y < low * 0.86 then fx += p.X fz += p.Z fn += 1 end
	end
	local lean, drift = (fx / fn - xc) / (yk - low * 0.92), (fz / fn - zc) / (yk - low * 0.92)
	local R = HOLE * L + thick * 0.36
	local reach = -yk + low
	reach = math.abs(reach)
	local turn = TURN
	local hole = Vector3.new(xc + R, yk - 0.03 * L, zc)

	-- the thumb turns about its base, across the front of the fist
	local base, bn = Vector3.zero, 0
	for s, d in far do
		if d > 0.34 * L and d < 0.44 * L then base += near[s].p bn += 1 end
	end
	base /= math.max(bn, 1)
	local was = (near[tip].p - base).Unit
	local want = Vector3.new(0.84, -0.54, 0.02).Unit
	local axis = was:Cross(want)
	local swing = math.acos(math.clamp(was:Dot(want), -1, 1))

	local function move(p: Vector3, w: number): Vector3
		-- finger
		local t = yk - p.Y
		local q = p
		if t > 0 then
			local n = p.X - (xc + lean * t)
			local z = zc + (p.Z - zc - drift * t) * (1 - 0.34 * smooth(0, reach * 0.6, t))
			local a = math.min(t / reach, 1.05) * turn
			-- fingertips close a little tighter than the first joint
			local r = R - n
			q = Vector3.new(xc + R - r * math.cos(a), yk - r * math.sin(a), z)
		end
		if w <= 0 then return q end
		local h = base + CFrame.fromAxisAngle(axis.Unit, swing * w):VectorToWorldSpace(p - base)
		return q:Lerp(h, smooth(0, 0.35, w))
	end

	local new = {}
	local nlo, nhi = Vector3.one * 1e9, Vector3.one * -1e9
	for _, v in ids do
		new[v] = toPart(move(pos[v], thumb(v)))
		nlo = nlo:Min(new[v]) nhi = nhi:Max(new[v])
	end
	local centre = (nlo + nhi) / 2

	-- a clean mesh of its own: no bones, normals taken afresh
	local out = AssetService:CreateEditableMesh()
	local sum = {}
	local faces = {}
	for _, f in em:GetFaces() do
		local a = em:GetFaceVertices(f)
		local n = (new[a[2]] - new[a[1]]):Cross(new[a[3]] - new[a[1]])
		if n.Magnitude < 1e-9 then continue end
		table.insert(faces, { a, em:GetFaceUVs(f) })
		for i = 1, 3 do sum[key[a[i]]] = (sum[key[a[i]]] or Vector3.zero) + n end
	end
	local vid, nid, uid = {}, {}, {}
	for _, f in faces do
		local a, u = f[1], f[2]
		local vs, ns, us = {}, {}, {}
		for i = 1, 3 do
			local v = a[i]
			vid[v] = vid[v] or out:AddVertex(new[v] - centre)
			local s = key[v]
			nid[s] = nid[s] or out:AddNormal(sum[s].Magnitude > 1e-9 and sum[s].Unit or Vector3.yAxis)
			uid[u[i]] = uid[u[i]] or out:AddUV(em:GetUV(u[i]))
			vs[i], ns[i], us[i] = vid[v], nid[s], uid[u[i]]
		end
		local id = out:AddTriangle(vs[1], vs[2], vs[3])
		out:SetFaceNormals(id, ns)
		out:SetFaceUVs(id, us)
	end
	em:Destroy()
	-- +Y forward out of the thumb side, -Z on out of the arm
	local grip = up * CFrame.new(hole.X * mirror, hole.Y, hole.Z) * CFrame.Angles(math.rad(-90), 0, 0)
	return out, centre, grip
end

function fist.preview(body: any): string
	made[body] = {}
	for _, side in { "Right", "Left" } do
		local old = body:FindFirstChild(side .. "Fist")
		if old then old:Destroy() end
		local hand = body[side .. "Hand"]
		local mesh, centre, grip = fist.bend(hand, side)
		local p: any = AssetService:CreateMeshPartAsync(Content.fromObject(mesh))
		p.Name = side .. "Fist"
		p.CanCollide, p.CanQuery, p.CanTouch, p.Massless, p.Anchored = false, false, false, true, false
		p.Material, p.Color, p.Transparency = hand.Material, hand.Color, 1
		local skin = hand:FindFirstChildOfClass("SurfaceAppearance")
		if skin then skin:Clone().Parent = p end
		p.CFrame = hand.CFrame * CFrame.new(centre)
		local w = Instance.new("Weld")
		w.Part0, w.Part1, w.C0, w.Parent = hand, p, CFrame.new(centre), p
		local old2 = hand:FindFirstChild("Grip")
		if old2 then old2:Destroy() end
		local a = Instance.new("Attachment")
		a.Name, a.CFrame, a.Parent = "Grip", grip, hand
		p.Parent = body
		table.insert(made[body], { part = p, mesh = mesh, side = side, centre = centre })
	end
	return body.Name
end

function fist.upload(body: any): string
	for _, m in made[body] or {} do
		local content
		for try = 1, 5 do
			local ok, res = pcall(function()
				return AssetService:CreatePlatformContentAsync(m.mesh, Enum.AssetType.Mesh, { Name = ("Duskfall hero %s %s fist"):format(body.Name, m.side) })
			end)
			if ok then content = res break end
			local wait = type(res) == "table" and res.RetryAfter
			if try == 5 then return ("%s %s: %s"):format(body.Name, m.side, type(res) == "table" and tostring(res.Code) .. " " .. tostring(res.Message) or tostring(res)) end
			task.wait(wait or 4)
		end
		local new = AssetService:CreateMeshPartAsync(content)
		new.Size = m.part.Size
		m.part:ApplyMesh(new)
		m.mesh:Destroy()
	end
	made[body] = nil
	return body.Name .. ": fists uploaded"
end

return fist
