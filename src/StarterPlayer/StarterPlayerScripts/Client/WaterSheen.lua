--!strict
-- WaterSheen (client)
-- Lets the two nets of light on every sheet of water (server: Water) drift past
-- each other. Only for sheets near the camera, and less often on low graphics.

local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local PerfController = require(script.Parent.PerfController)

local WaterSheen = {}

local NEAR = 170
local DRIFT = { Vector2.new(1.5, 0.9), Vector2.new(-1.1, 1.3) } -- studs a second

local sheets: { [BasePart]: { Texture } } = {}

function WaterSheen:Init()
	local function add(p: Instance)
		if not p:IsA("BasePart") then return end
		local nets: { Texture } = {}
		for i = 1, 2 do
			local t = p:WaitForChild("Light" .. i, 10)
			if t and t:IsA("Texture") then nets[i] = t end
		end
		if p.Parent then sheets[p] = nets end
	end
	CollectionService:GetInstanceAddedSignal("DuskWater"):Connect(add)
	CollectionService:GetInstanceRemovedSignal("DuskWater"):Connect(function(p) sheets[p :: BasePart] = nil end)
	for _, p in CollectionService:GetTagged("DuskWater") do task.spawn(add, p) end
	local wait = 0
	RunService.Heartbeat:Connect(function(dt)
		if next(sheets) == nil then return end
		wait += dt
		if wait < (PerfController.low() and 1 / 12 or 1 / 40) then return end
		wait = 0
		local eye, now = workspace.CurrentCamera.CFrame.Position, os.clock()
		for p, nets in sheets do
			if (p.Position - eye).Magnitude > NEAR then continue end
			for i, t in nets do
				local d = DRIFT[i] * now
				t.OffsetStudsU, t.OffsetStudsV = d.X % t.StudsPerTileU, d.Y % t.StudsPerTileV
			end
		end
	end)
end

return WaterSheen
