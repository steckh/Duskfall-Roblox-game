--!strict
-- LanternSwing (client)
-- Lets a Lamplighter's lantern hang on its chain (Shared/LanternLooks builds
-- both). At rest it hangs straight down from the handle and sways as the hero
-- walks; in a blow it flies out along the handle, a little behind the hand, which
-- is what draws the arc. EquipmentController calls find() when a lantern is
-- taken in hand and step() each time it poses the hero.
--
-- No physics parts: a springy direction, and one weld turned to it.

local LanternSwing = {}

local DOWN = -Vector3.yAxis
local STEP = 1 / 60

export type Hang = { weld: Weld, pivot: Vector3, dir: Vector3, turn: Vector3, last: Vector3? }

-- the part of a held weapon that hangs, or nil. `low`: no light of its own
function LanternSwing.find(model: Instance, low: boolean): Hang?
	local part = model:FindFirstChild("Hang", true)
	local weld = part and part:FindFirstChildOfClass("Weld")
	if not weld then return nil end
	local flame = model:FindFirstChild("Flame", true)
	-- a small glow, unless the weapon's aura gives light already
	if flame and flame:IsA("BasePart") and not low and not model:FindFirstChildWhichIsA("PointLight", true) then
		local light = Instance.new("PointLight")
		light.Name = "LanternLight"
		light.Color = flame.Color
		light.Range = 8
		light.Brightness = 0.7
		light.Shadows = false
		light.Parent = flame
	end
	return { weld = weld, pivot = weld.C0.Position, dir = DOWN, turn = Vector3.zero, last = nil }
end

-- `flung`: the hero is swinging it (or rolling, or spinning)
function LanternSwing.step(h: Hang, flung: boolean, dt: number)
	local body = h.weld.Part0
	if not body or dt <= 0 then return end
	local cf = body.CFrame
	local at = cf * h.pivot
	local want = DOWN
	if flung then
		want = cf.UpVector
	elseif h.last then
		-- left behind a little by whoever carries it
		local v = (at - h.last) / dt
		if v.Magnitude > 60 then v = Vector3.zero end -- (moved, not walked)
		want = (DOWN - Vector3.new(v.X, 0, v.Z) * 0.014).Unit
	end
	h.last = at
	local pull, drag = flung and 420 or 70, flung and 26 or 5
	local left = math.min(dt, 0.1)
	while left > 0 do
		local t = math.min(left, STEP)
		h.turn += ((want - h.dir) * pull - h.turn * drag) * t
		h.dir += h.turn * t
		left -= t
	end
	h.dir = h.dir.Magnitude > 0.05 and h.dir.Unit or want

	-- into the handle's own frame: Y along the chain
	local y = cf:VectorToObjectSpace(h.dir)
	local side = math.abs(y.X) > 0.94 and Vector3.zAxis or Vector3.xAxis
	local x = (side - y * side:Dot(y)).Unit
	h.weld.C0 = CFrame.fromMatrix(h.pivot, x, y, x:Cross(y))
end

return LanternSwing
