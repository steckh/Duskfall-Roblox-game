--!strict
-- ViewClear (client)
-- Big crystals and hanging rock the hero can walk behind have no collision, so
-- the camera doesn't step around them. Whichever of them stands between the
-- camera and the hero turns see-through until it is out of the way.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local ViewClear = {}

local FADE = { Crystal = true, CrystalCore = true, Stalactite = true }
local SEE_THROUGH = 0.82
local LOOK_EVERY = 0.1
local EASE = 10

local player = Players.LocalPlayer
local props: { [BasePart]: number } = {} -- how far each one reaches from its middle
local fading: { [BasePart]: number } = {} -- where each is heading: SEE_THROUGH or 0

local function watchFloor(floor: Instance)
	local function add(d: Instance)
		if FADE[d.Name] and d:IsA("BasePart") then props[d] = d.Size.Magnitude / 2 end
	end
	floor.ChildAdded:Connect(add)
	floor.ChildRemoved:Connect(function(d)
		props[d :: BasePart] = nil
		fading[d :: BasePart] = nil
	end)
	floor.Destroying:Connect(function()
		for part in props do
			if part:IsDescendantOf(floor) then
				props[part] = nil
				fading[part] = nil
			end
		end
	end)
	for _, d in floor:GetChildren() do add(d) end
end

-- does the line a -> b pass through the part, taken as an egg of its size?
local function inTheWay(part: BasePart, a: Vector3, b: Vector3): boolean
	local half = part.Size / 2
	local from = part.CFrame:PointToObjectSpace(a) / half
	local along = part.CFrame:PointToObjectSpace(b) / half - from
	local t = along:Dot(along) > 0 and math.clamp(-from:Dot(along) / along:Dot(along), 0, 1) or 0
	return (from + along * t).Magnitude < 0.9
end

local function look()
	local cam = workspace.CurrentCamera
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not cam or not root then return end
	local a, b = cam.CFrame.Position, root.Position + Vector3.new(0, 1, 0)
	local reach = (b - a).Magnitude
	for part, r in props do
		local hides = (part.Position - a).Magnitude < reach + r and inTheWay(part, a, b)
		if hides then
			fading[part] = SEE_THROUGH
		elseif fading[part] then
			fading[part] = 0
		end
	end
end

function ViewClear:Init()
	for _, m in workspace:GetChildren() do
		if m.Name:sub(1, 6) == "Floor_" then watchFloor(m) end
	end
	workspace.ChildAdded:Connect(function(m)
		if m.Name:sub(1, 6) == "Floor_" then watchFloor(m) end
	end)
	local nextLook = 0
	RunService.Heartbeat:Connect(function(dt)
		if next(props) == nil then return end
		local now = os.clock()
		if now >= nextLook then
			nextLook = now + LOOK_EVERY
			look()
		end
		for part, goal in fading do
			local t = part.LocalTransparencyModifier
			t += (goal - t) * math.min(1, dt * EASE)
			if goal == 0 and t < 0.02 then
				t = 0
				fading[part] = nil
			end
			part.LocalTransparencyModifier = t
		end
	end)
end

return ViewClear
