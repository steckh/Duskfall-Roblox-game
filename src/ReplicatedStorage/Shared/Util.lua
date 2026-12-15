--!strict
-- Util
-- Grab-bag of small helpers used across server and client.

local Util = {}

function Util.round(n: number, places: number?): number
	local m = 10 ^ (places or 0)
	return math.floor(n * m + 0.5) / m
end

function Util.lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

function Util.clamp(n: number, min: number, max: number): number
	return math.max(min, math.min(max, n))
end

-- Returns a short human label for a rarity, plus a Color3 for UI tinting.
Util.RarityColors = {
	Common = Color3.fromRGB(200, 200, 200),
	Uncommon = Color3.fromRGB(90, 220, 120),
	Rare = Color3.fromRGB(80, 150, 255),
	Epic = Color3.fromRGB(190, 110, 255),
	Legendary = Color3.fromRGB(255, 175, 60),
}

function Util.rarityColor(rarity: string): Color3
	return Util.RarityColors[rarity] or Util.RarityColors.Common
end

-- Format big numbers like 12500 -> "12.5K"
function Util.abbreviate(n: number): string
	local abs = math.abs(n)
	if abs >= 1e9 then return string.format("%.1fB", n / 1e9) end
	if abs >= 1e6 then return string.format("%.1fM", n / 1e6) end
	if abs >= 1e3 then return string.format("%.1fK", n / 1e3) end
	return tostring(math.floor(n))
end

-- Distance between two parts/positions on the XZ plane (ignores height).
function Util.flatDistance(a: Vector3, b: Vector3): number
	local dx = a.X - b.X
	local dz = a.Z - b.Z
	return math.sqrt(dx * dx + dz * dz)
end

-- Safe character getters
function Util.getRoot(character: Model?): BasePart?
	if not character then return nil end
	return character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

function Util.getHumanoid(character: Model?): Humanoid?
	if not character then return nil end
	return character:FindFirstChildOfClass("Humanoid")
end

return Util
