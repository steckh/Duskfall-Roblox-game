--!strict
-- PerfController
-- Keeps the Hub cheap to draw, mostly for phones.
--  * Hub lights, particles and beams switch on only near the camera. On low
--    graphics settings or touch devices the radius is smaller and at most
--    MAX_LIGHTS_LOW lights are on at once (the nearest).
--  * While the camera is far from the Hub (you're in the dungeon) all of its
--    lights and effects are off.
-- Only effects that start enabled are managed: ones kept off on purpose (the
-- Smith's sparks fire in bursts with :Emit) are never switched on.
-- The server's Hub.optimize already strips touch, raycast and small shadows.

local UserInputService = game:GetService("UserInputService")

local PerfController = {}

local CHECK_EVERY = 0.5
local FAR_FROM_HUB = 450      -- beyond this the Hub's effects all switch off
local MARGIN_HIGH = 110       -- a light stays on within Range + margin
local MARGIN_LOW = 45
local MAX_LIGHTS_LOW = 18
local FX_RADIUS = 140         -- particles and beams

local tracked: { [any]: boolean } = {}

local function isLow(): boolean
	local ok, level = pcall(function()
		return (UserSettings():GetService("UserGameSettings") :: any).SavedQualityLevel.Value
	end)
	-- 0 is "Automatic"; treat touch-only devices on automatic as low
	if ok and type(level) == "number" and level > 0 then return level <= 4 end
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

local function track(d: Instance)
	if (d:IsA("Light") or d:IsA("ParticleEmitter") or d:IsA("Beam")) and (d :: any).Enabled then
		tracked[d] = true
	end
end

local function posOf(d: Instance): Vector3?
	local p = d.Parent
	if p and p:IsA("Attachment") then return p.WorldPosition end
	if p and p:IsA("BasePart") then return p.Position end
	return nil
end

local function set(d: any, on: boolean)
	if d.Enabled ~= on then d.Enabled = on end
end

local function step(hub: Instance)
	local cam = workspace.CurrentCamera
	if not cam then return end
	local camPos = cam.CFrame.Position
	local center = hub:GetAttribute("Center")
	local far = typeof(center) == "Vector3" and (camPos - center).Magnitude > FAR_FROM_HUB
	local low = isLow()
	local margin = low and MARGIN_LOW or MARGIN_HIGH
	local near = {}
	for d in tracked do
		if not d.Parent then tracked[d] = nil; continue end
		local pos = posOf(d)
		if not pos then continue end
		local dist = (pos - camPos).Magnitude
		if d:IsA("Light") then
			local want = not far and dist <= d.Range + margin
			if want and low then
				table.insert(near, { d = d, dist = dist }) -- capped below
			else
				set(d, want)
			end
		else
			set(d, not far and dist <= FX_RADIUS)
		end
	end
	if low then
		table.sort(near, function(a, b) return a.dist < b.dist end)
		for i, e in near do set(e.d, i <= MAX_LIGHTS_LOW) end
	end
end

function PerfController:Init()
	task.spawn(function()
		local hub = workspace:FindFirstChild("Hub") or workspace:WaitForChild("Hub", 60)
		if not hub then return end
		for _, d in hub:GetDescendants() do track(d) end
		hub.DescendantAdded:Connect(track)
		hub.DescendantRemoving:Connect(function(d) tracked[d] = nil end)
		while hub.Parent do
			task.wait(CHECK_EVERY)
			step(hub)
		end
	end)
end

return PerfController
