-- Studio tool (not part of the game): the generated bodies are skinned, and here
-- and there a hem or a tail of cloth near a hand was given to the arm's bones.
-- It looks right with the arms held out, as the body was made, and stretches
-- across the legs once they hang down or swing. This gives such vertices back to
-- the part they belong to.
--   local un = require(thisModule)
--   print(un.look(body))     -- what each part takes from an arm it isn't part of
--   print(un.mend(body))     -- mends those parts and uploads their meshes, private
-- Safe to run again: a part with nothing wrong is left alone.
local AssetService = game:GetService("AssetService")

local un = {}

-- which bones a part has no business with
local function strange(part: string, bone: string): boolean
	if part:find("Arm") or part:find("Hand") or part:find("Fist") then return false end
	if part == "UpperTorso" or part == "Head" then return bone:find("Hand") ~= nil or bone:find("LowerArm") ~= nil end
	return bone:find("Hand") ~= nil or bone:find("Arm") ~= nil
end

-- the vertices of a part's mesh with such bones
local function wrong(mesh: any, part: string): ({ any }, { [any]: string })
	local names, out = {}, {}
	for _, b in mesh:GetBones() do names[b] = mesh:GetBoneName(b) end
	for _, v in mesh:GetVertices() do
		local weights = mesh:GetVertexBoneWeights(v)
		for i, b in mesh:GetVertexBones(v) do
			if (weights[i] or 0) > 0.004 and strange(part, names[b]) then table.insert(out, v) break end
		end
	end
	return out, names
end

function un.look(body: any): string
	local notes = {}
	for _, p in body:GetChildren() do
		if not p:IsA("MeshPart") then continue end
		local mesh = AssetService:CreateEditableMeshAsync(p.MeshContent)
		local list = wrong(mesh, p.Name)
		if #list > 0 then table.insert(notes, ("%s %d"):format(p.Name, #list)) end
		mesh:Destroy()
	end
	return body.Name .. ": " .. (#notes > 0 and table.concat(notes, ", ") or "fine")
end

function un.mend(body: any): string
	local notes = {}
	for _, p in body:GetChildren() do
		if not p:IsA("MeshPart") then continue end
		local mesh = AssetService:CreateEditableMeshAsync(p.MeshContent)
		local list, names = wrong(mesh, p.Name)
		if #list == 0 then mesh:Destroy() continue end
		local own = nil
		for b, n in names do if n == p.Name then own = b end end
		for _, v in list do
			local bones, weights = mesh:GetVertexBones(v), mesh:GetVertexBoneWeights(v)
			local keep, share, sum = {}, {}, 0
			for i, b in bones do
				local w = weights[i] or 0
				if w > 0 and not strange(p.Name, names[b]) then
					table.insert(keep, b)
					table.insert(share, w)
					sum += w
				end
			end
			if sum < 0.05 then keep, share, sum = { own }, { 1 }, 1 end
			for i, w in share do share[i] = w / sum end
			mesh:SetVertexBones(v, keep)
			mesh:SetVertexBoneWeights(v, share)
		end
		local content, why = nil, nil
		for try = 1, 6 do
			local ok, res = pcall(function()
				return AssetService:CreatePlatformContentAsync(mesh, Enum.AssetType.Mesh, { Name = ("Duskfall hero %s %s"):format(body.Name, p.Name) })
			end)
			if ok then content = res break end
			why = type(res) == "table" and tostring(res.Code) .. " " .. tostring(res.Message) or tostring(res)
			task.wait(type(res) == "table" and res.RetryAfter or 4)
		end
		mesh:Destroy()
		if not content then table.insert(notes, p.Name .. " NOT uploaded: " .. tostring(why)) continue end
		local new = AssetService:CreateMeshPartAsync(content)
		new.Size = p.Size
		if not p:GetAttribute("MeshBefore") then p:SetAttribute("MeshBefore", p.MeshId) end -- the way back
		p:ApplyMesh(new)
		table.insert(notes, ("%s %d"):format(p.Name, #list))
	end
	return body.Name .. ": " .. (#notes > 0 and table.concat(notes, ", ") or "fine")
end

return un
