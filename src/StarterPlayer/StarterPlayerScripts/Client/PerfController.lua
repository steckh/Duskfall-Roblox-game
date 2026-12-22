--!strict
-- PerfController
-- Keeps the Hub and dungeon floors cheap to draw, mostly for phones.
--  * Lights, particles, fires and beams in every scene the server tagged "PerfScene"
--    (see SceneOptimizer) switch on only near the camera. On low graphics
--    settings or touch devices the radius is smaller and at most
--    MAX_LIGHTS_LOW lights are on at once (the nearest).
--  * While the camera is far from the Hub (you're in the dungeon) all of the
--    Hub's lights and effects are off.
-- The server still decides whether each effect should be on at all (room
-- lights come on when you enter, the Smith's sparks stay off and burst with
-- :Emit). This only ever turns off what the server has on, never the reverse:
-- it remembers the server's wish and tells its own writes apart from the
-- server's by comparing with the last value it wrote.

local CollectionService = game:GetService("CollectionService")
local UserInputService = game:GetService("UserInputService")

local PerfController = {}

local CHECK_EVERY = 0.5
local FAR_FROM_HUB = 450      -- beyond this the Hub's effects all switch off
local MARGIN_HIGH = 110       -- a light stays on within Range + margin
local MARGIN_LOW = 45
local MAX_LIGHTS_LOW = 18
local FX_RADIUS = 140         -- particles, fires and beams
local FX_RADIUS_LOW = 90
local STAY_ON = 12            -- what's lit goes out only this much further away, so
                              -- nothing blinks while the camera sits on the edge

type Entry = { scene: Instance, light: boolean, wants: boolean, wrote: boolean? }
local tracked: { [any]: Entry } = {}

local function isLow(): boolean
	-- the player's own choice in Settings wins
	local opt = game:GetService("Players").LocalPlayer:GetAttribute("OptFx")
	if opt == "low" then return true end
	if opt == "high" then return false end
	local ok, level = pcall(function()
		return (UserSettings():GetService("UserGameSettings") :: any).SavedQualityLevel.Value
	end)
	-- 0 is "Automatic"; treat touch-only devices on automatic as low
	if ok and type(level) == "number" and level > 0 then return level <= 4 end
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

-- cached for other modules (Effects, EnemyAnimator): re-read every few seconds
local lowCache, lowAt = false, -math.huge
function PerfController.low(): boolean
	local now = os.clock()
	if now - lowAt > 1 then lowCache, lowAt = isLow(), now end
	return lowCache
end

local function track(scene: Instance, d: Instance)
	if tracked[d] then return end
	if not (d:IsA("Light") or d:IsA("ParticleEmitter") or d:IsA("Beam") or d:IsA("Fire")) then return end
	local e: Entry = { scene = scene, light = d:IsA("Light"), wants = (d :: any).Enabled }
	tracked[d] = e
	d:GetPropertyChangedSignal("Enabled"):Connect(function()
		local v = (d :: any).Enabled
		-- a change we didn't write came from the server: that's its new wish
		if e.wrote == nil or v ~= e.wrote then
			e.wants = v
			e.wrote = nil
		end
	end)
end

local function watchScene(scene: Instance)
	for _, d in scene:GetDescendants() do track(scene, d) end
	scene.DescendantAdded:Connect(function(d) track(scene, d) end)
	scene.DescendantRemoving:Connect(function(d) tracked[d] = nil end)
end

local function posOf(d: Instance): Vector3?
	local p = d.Parent
	if p and p:IsA("Attachment") then return p.WorldPosition end
	if p and p:IsA("BasePart") then return p.Position end
	return nil
end

local function set(d: any, e: Entry, on: boolean)
	local v = on and e.wants
	if d.Enabled ~= v then
		e.wrote = v
		d.Enabled = v
	end
end

local function step()
	local cam = workspace.CurrentCamera
	if not cam then return end
	local camPos = cam.CFrame.Position
	local low = isLow()
	local margin = low and MARGIN_LOW or MARGIN_HIGH
	local fxRadius = low and FX_RADIUS_LOW or FX_RADIUS
	local near = {}
	local farCache: { [Instance]: boolean } = {}
	for d, e in tracked do
		if not d.Parent then tracked[d] = nil; continue end
		if not e.wants then continue end
		local far = farCache[e.scene]
		if far == nil then
			local center = e.scene:GetAttribute("Center")
			far = typeof(center) == "Vector3" and (camPos - center).Magnitude > FAR_FROM_HUB
			farCache[e.scene] = far
		end
		-- a far scene that's already dark needs no more work
		if far and not d.Enabled then continue end
		local pos = posOf(d)
		if not pos then continue end
		if far then set(d, e, false); continue end
		local dist = (pos - camPos).Magnitude
		if d.Enabled then dist -= STAY_ON end
		if e.light then
			local want = dist <= d.Range + margin
			if want and low then
				table.insert(near, { d = d, e = e, dist = dist }) -- capped below
			else
				set(d, e, want)
			end
		else
			set(d, e, dist <= fxRadius)
		end
	end
	if low then
		table.sort(near, function(a, b) return a.dist < b.dist end)
		for i, n in near do set(n.d, n.e, i <= MAX_LIGHTS_LOW) end
	end
end

function PerfController:Init()
	for _, scene in CollectionService:GetTagged("PerfScene") do watchScene(scene) end
	CollectionService:GetInstanceAddedSignal("PerfScene"):Connect(watchScene)
	task.spawn(function()
		while true do
			task.wait(CHECK_EVERY)
			step()
		end
	end)
end

return PerfController
