--!strict
-- Bobber (client)
-- Floats and turns everything tagged "Bob" (loot orbs, dropped weapons). The
-- server places them once; animating here keeps the motion smooth and costs
-- no network traffic. Attributes: BobAmp (studs), BobSpeed, BobSpin
-- (radians/s), BobTilt (degrees), Pulse (size swing, fraction).

local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")

local HeroBody = require(script.Parent.HeroBody) -- for what the camera sees

local Bobber = {}

local FAR = 200 -- beyond this, every fourth frame

type Item = { base: Vector3, reach: number, keep: boolean, pivot: Vector3, fromPivot: CFrame, born: number, amp: number, speed: number, spin: number, tilt: number, pulse: number, size: Vector3, light: PointLight? }
local items: { [BasePart]: Item } = {}

local function add(inst: Instance)
	if not inst:IsA("BasePart") then return end
	-- turns about the group's pivot, or its own centre
	local pivot = (inst:GetAttribute("BobPivot") :: Vector3?) or inst.Position
	local light = inst:FindFirstChildOfClass("PointLight")
	local amp = inst:GetAttribute("BobAmp") or 0.5
	items[inst] = {
		base = inst.Position,
		-- how far off it can still be seen, its light included (and what a
		-- dropped weapon has welded on)
		reach = inst.Size.Magnitude * 2 + math.abs(amp) + (inst.Position - pivot).Magnitude * 2 + math.max(light and light.Range or 0, 6),
		keep = inst:GetAttribute("BobKeep") == true,
		pivot = pivot,
		fromPivot = CFrame.new(pivot):Inverse() * inst.CFrame,
		-- a set phase keeps a group in step; otherwise out of step with neighbours
		born = inst:GetAttribute("BobPhase") ~= nil and -(inst:GetAttribute("BobPhase") :: number)
			or os.clock() - math.random() * 2,
		amp = amp,
		speed = inst:GetAttribute("BobSpeed") or 2,
		spin = inst:GetAttribute("BobSpin") or 1,
		tilt = math.rad(inst:GetAttribute("BobTilt") or 0),
		pulse = inst:GetAttribute("Pulse") or 0,
		size = inst.Size,
		light = light,
	}
end

function Bobber:Init()
	for _, inst in CollectionService:GetTagged("Bob") do add(inst) end
	CollectionService:GetInstanceAddedSignal("Bob"):Connect(add)
	CollectionService:GetInstanceRemovedSignal("Bob"):Connect(function(inst)
		items[inst :: BasePart] = nil
	end)
	local frame = 0
	RunService.RenderStepped:Connect(function()
		local now = os.clock()
		local view = HeroBody.view()
		frame += 1
		for part, it in items do
			if not part.Parent then
				items[part] = nil
				continue
			end
			-- the motion depends on the clock alone, so a skipped frame costs nothing
			if view then
				if not HeroBody.sees(view, it.base, it.reach) then continue end
				if frame % 4 ~= 0 and (it.base - view.cf.Position).Magnitude > FAR then continue end
			end
			local t = now - it.born
			local s = math.sin(t * it.speed)
			if it.keep then
				-- turn about the pivot, keeping the part's built rotation
				part.CFrame = CFrame.new(it.pivot + Vector3.new(0, s * it.amp, 0)) * CFrame.Angles(0, t * it.spin, 0) * it.fromPivot
			else
				part.CFrame = CFrame.new(it.base + Vector3.new(0, s * it.amp, 0))
					* CFrame.Angles(0, t * it.spin, it.tilt)
			end
			-- Pulse: breathe in size (and light) by that fraction
			if it.pulse > 0 then
				part.Size = it.size * (1 + s * it.pulse)
				if it.light then it.light.Brightness = 2.4 + s * 1.1 end
			end
		end
	end)
end

return Bobber
