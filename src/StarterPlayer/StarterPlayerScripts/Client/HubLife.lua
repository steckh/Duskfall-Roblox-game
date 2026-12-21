--!strict
-- HubLife
-- Small castle animations that must run on each client: joint transforms and
-- particle bursts don't replicate from the server.
--  * The Smith (tagged "SmithNPC" by Server/Hub) raises his hammer, strikes the
--    anvil and throws sparks, over and over, while the camera is near.

local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")

local HubLife = {}

local NEAR = 150
-- one hammer cycle: raise, hold, strike, rest on the anvil, lift back, pause
local RAISE, HOLD, STRIKE, REST, BACK, PAUSE = 0.55, 0.05, 0.12, 0.35, 0.4, 0.9
local CYCLE = RAISE + HOLD + STRIKE + REST + BACK + PAUSE
local RAISED = CFrame.Angles(math.rad(150), 0, 0)
local DOWN = CFrame.Angles(math.rad(55), 0, 0)

local function smooth(k: number): number return (1 - math.cos(k * math.pi)) / 2 end

type Smith = { npc: Model, shoulder: any, root: BasePart?, start: number, lastStruck: number }
local smiths: { [Model]: Smith } = {}

local function track(npc: Instance)
	if not npc:IsA("Model") or smiths[npc] then return end
	local arm = npc:WaitForChild("RightUpperArm", 10)
	local shoulder = arm and arm:WaitForChild("RightShoulder", 10)
	if not shoulder then return end
	smiths[npc] = {
		npc = npc, shoulder = shoulder, root = npc:FindFirstChild("HumanoidRootPart") :: BasePart?,
		start = os.clock(), lastStruck = -1,
	}
end

-- the arm's pose `t` seconds into a cycle, and whether the strike lands now
local function pose(t: number): CFrame
	if t < RAISE then return CFrame.identity:Lerp(RAISED, smooth(t / RAISE)) end
	t -= RAISE
	if t < HOLD then return RAISED end
	t -= HOLD
	if t < STRIKE then local k = t / STRIKE; return RAISED:Lerp(DOWN, k * k) end
	t -= STRIKE
	if t < REST then return DOWN end
	t -= REST
	if t < BACK then return DOWN:Lerp(CFrame.identity, smooth(t / BACK)) end
	return CFrame.identity
end

local function step()
	local cam = workspace.CurrentCamera
	local camPos = cam and cam.CFrame.Position
	local now = os.clock()
	for npc, s in smiths do
		if not npc.Parent or not s.shoulder.Parent then smiths[npc] = nil; continue end
		if camPos and s.root and (s.root.Position - camPos).Magnitude > NEAR then continue end
		local cycleNo = math.floor((now - s.start) / CYCLE)
		local t = (now - s.start) - cycleNo * CYCLE
		s.shoulder.Transform = pose(t)
		-- sparks once per cycle, as the hammer meets the anvil
		if t >= RAISE + HOLD + STRIKE and cycleNo ~= s.lastStruck then
			s.lastStruck = cycleNo
			local at = workspace.Terrain:FindFirstChild("SmithSparks")
			local e = at and at:FindFirstChildOfClass("ParticleEmitter")
			if e then e:Emit(14) end
		end
	end
end

function HubLife:Init()
	for _, npc in CollectionService:GetTagged("SmithNPC") do task.spawn(track, npc) end
	CollectionService:GetInstanceAddedSignal("SmithNPC"):Connect(function(npc) task.spawn(track, npc) end)
	-- after the Animator has written its pose for the frame
	RunService.PreSimulation:Connect(step)
end

return HubLife
