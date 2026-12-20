--!strict
-- Bobber (client)
-- Floats and turns everything tagged "Bob" (loot orbs, dropped weapons). The
-- server places them once; animating here keeps the motion smooth and costs
-- no network traffic. Attributes: BobAmp (studs), BobSpeed, BobSpin
-- (radians/s), BobTilt (degrees), Pulse (size swing, fraction).

local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")

local Bobber = {}

type Item = { base: Vector3, born: number, amp: number, speed: number, spin: number, tilt: number, pulse: number, size: Vector3, light: PointLight? }
local items: { [BasePart]: Item } = {}

local function add(inst: Instance)
	if not inst:IsA("BasePart") then return end
	items[inst] = {
		base = inst.Position,
		born = os.clock() - math.random() * 2, -- out of step with its neighbours
		amp = inst:GetAttribute("BobAmp") or 0.5,
		speed = inst:GetAttribute("BobSpeed") or 2,
		spin = inst:GetAttribute("BobSpin") or 1,
		tilt = math.rad(inst:GetAttribute("BobTilt") or 0),
		pulse = inst:GetAttribute("Pulse") or 0,
		size = inst.Size,
		light = inst:FindFirstChildOfClass("PointLight"),
	}
end

function Bobber:Init()
	for _, inst in CollectionService:GetTagged("Bob") do add(inst) end
	CollectionService:GetInstanceAddedSignal("Bob"):Connect(add)
	CollectionService:GetInstanceRemovedSignal("Bob"):Connect(function(inst)
		items[inst :: BasePart] = nil
	end)
	RunService.RenderStepped:Connect(function()
		local now = os.clock()
		for part, it in items do
			if not part.Parent then
				items[part] = nil
				continue
			end
			local t = now - it.born
			local s = math.sin(t * it.speed)
			part.CFrame = CFrame.new(it.base + Vector3.new(0, s * it.amp, 0))
				* CFrame.Angles(0, t * it.spin, it.tilt)
			-- Pulse: breathe in size (and light) by that fraction
			if it.pulse > 0 then
				part.Size = it.size * (1 + s * it.pulse)
				if it.light then it.light.Brightness = 2.4 + s * 1.1 end
			end
		end
	end)
end

return Bobber
