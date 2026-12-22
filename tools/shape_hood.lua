--!nonstrict
-- shape_hood
-- The cloth hood came as a flat-topped bucket that stood out behind the head.
-- This makes a copy whose crown and back follow the skull, and leaves the face
-- opening and the drape over the shoulders as they are. Run it in Studio's Edit
-- mode (command bar or a plugin): editing a mesh is off while the game plays.
--
--   local hood = require(<this module>)
--   print(hood.make(game.ReplicatedStorage.Assets.Armor.Cloth_Helm, parent))
--
-- `make` uploads the new mesh and leaves a MeshPart called Cloth_Helm in
-- `parent`, at the size a hero of ordinary width wears it. Its "Fit" attribute
-- is where its middle sits from the head's middle (HeroBody reads it).

local AssetService = game:GetService("AssetService")

local hood = {}

-- how the old mesh was worn, in studs, with the head's middle at zero
-- (+Y up, +Z the back of the head)
local WORN = Vector3.new(1.7, 1.59, 1.53)
local AT = Vector3.new(0, -0.13, 0.12)
-- the skull the cloth lies on: every hero's head and hair fits inside
local SKULL = Vector3.new(0.5, 0.62, 0.57)
local MIDDLE = Vector3.new(0, 0.02, 0.02)
-- what is left of the distance beyond it; above zero, so the lining stays
-- inside the cloth
local LOOSE = 0.15

local function ease(from: number, to: number, x: number): number
	local t = math.clamp((x - from) / (to - from), 0, 1)
	return t * t * (3 - 2 * t)
end

function hood.shape(source: MeshPart): (any, Vector3, Vector3)
	local mesh = AssetService:CreateEditableMeshAsync(source.MeshContent)
	local scale = WORN / source.MeshSize
	local low, high = Vector3.one * math.huge, -Vector3.one * math.huge
	for _, id in mesh:GetVertices() do
		local p = mesh:GetPosition(id) * scale + AT
		local from = p - MIDDLE
		local far = (from / SKULL).Magnitude
		-- above the drape, and behind the face opening
		local much = ease(-0.42, -0.05, p.Y) * ease(-0.3, 0.05, p.Z)
		if far > 1 and much > 0 then
			p = p:Lerp(MIDDLE + from * ((1 + (far - 1) * LOOSE) / far), much)
		end
		mesh:SetPosition(id, p)
		low, high = low:Min(p), high:Max(p)
	end
	-- a mesh is worn about its own zero, so that goes in the middle
	local middle = (low + high) / 2
	for _, id in mesh:GetVertices() do mesh:SetPosition(id, mesh:GetPosition(id) - middle) end
	for _, id in mesh:GetNormals() do mesh:ResetNormal(id) end
	return mesh, high - low, middle
end

function hood.make(source: MeshPart, parent: Instance): string
	local mesh, size, middle = hood.shape(source)
	local content
	for try = 1, 5 do
		local ok, res = pcall(function()
			return AssetService:CreatePlatformContentAsync(mesh, Enum.AssetType.Mesh, { Name = "Duskfall cloth hood" })
		end)
		if ok then content = res break end
		if try == 5 then return type(res) == "table" and tostring(res.Code) .. " " .. tostring(res.Message) or tostring(res) end
		task.wait(type(res) == "table" and res.RetryAfter or 4)
	end
	mesh:Destroy()
	local new = AssetService:CreateMeshPartAsync(content)
	local part = source:Clone()
	part:ApplyMesh(new)
	part.Size = size
	part:SetAttribute("Fit", middle)
	part.Parent = parent
	return ("%s size %s fit %s"):format(part.MeshId, tostring(size), tostring(middle))
end

return hood
