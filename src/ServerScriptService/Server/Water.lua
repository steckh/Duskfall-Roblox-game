--!strict
-- Water
-- Sheets of glowing water for the Drowned Works: the film that lies over every
-- floor there, and the flood that rises in some rooms (Hazards). A sheet is one
-- see-through part with two nets of light on it; Client/WaterSheen lets them
-- drift past each other, which is what makes it look wet.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Look = require(ReplicatedStorage.Shared.Theme).Water

local Water = {}

-- `top` is the middle of its surface. `deep`: thick enough to look into
function Water.sheet(parent: Instance, name: string, top: Vector3, size: number, deep: boolean?): Part
	local p = Instance.new("Part")
	p.Name = name
	local high = deep and 0.6 or 0.08
	p.Size = Vector3.new(size, high, size)
	p.CFrame = CFrame.new(top - Vector3.new(0, high / 2, 0))
	p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
	p.Material = Enum.Material.SmoothPlastic
	p.Color = Look.Color
	p.Transparency = deep and 0.3 or 0.72
	p.Reflectance = 0.06
	for i = 1, 2 do
		local t = Instance.new("Texture")
		t.Name = "Light" .. i
		t.Face = Enum.NormalId.Top
		t.Texture = Look.Texture
		t.Color3 = i == 1 and Look.Light or Look.Glow
		t.Transparency = (deep and 0.25 or 0.8) + (i - 1) * (deep and 0.2 or 0.08)
		t.StudsPerTileU, t.StudsPerTileV = i == 1 and 26 or 17, i == 1 and 26 or 17
		t.ZIndex = i
		t.Parent = p
	end
	CollectionService:AddTag(p, "DuskWater")
	p.Parent = parent
	return p
end

return Water
