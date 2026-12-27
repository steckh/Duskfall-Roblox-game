--!strict
-- HubLife
-- Small castle animations that must run on each client: joint transforms and
-- particle bursts don't replicate from the server.
--  * The Smith (tagged "SmithNPC" by Server/Hub) raises his hammer, strikes the
--    anvil and throws sparks, over and over, while the camera is near.
--  * The other people of the castle (tagged "CastleFolk") hold what they carry,
--    breathe, and turn their heads to a hero who comes close.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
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

-- ===== the castle's other people =====

local FOLK_NEAR, LOOK_NEAR = 90, 18
local TURN, NOD = math.rad(55), math.rad(20)
type Folk = { npc: Model, root: BasePart, joints: { [string]: any }, seed: number, yaw: number, pitch: number }
local folk: { [Model]: Folk } = {}

-- how each of them stands: joint -> pitch, yaw, roll in degrees
local STANCE: { [string]: { [string]: { number } } } = {
	Archivist = { LeftShoulder = { 28, 0, 4 }, LeftElbow = { 68, 0, 0 }, RightShoulder = { 12, 0, -4 }, RightElbow = { 40, 0, 0 } },
	Delver = { RightShoulder = { 14, 0, 4 }, RightElbow = { 30, 0, 0 }, LeftShoulder = { -8, 0, -4 }, LeftElbow = { 18, 0, 0 } },
	-- the strangers of the dungeon (Server/StrangerService)
	Stranger_Mapmaker = { LeftShoulder = { 28, 0, 4 }, LeftElbow = { 68, 0, 0 }, RightShoulder = { 12, 0, -4 }, RightElbow = { 52, 0, 0 } },
	Stranger_Leech = { LeftShoulder = { 28, 0, 4 }, LeftElbow = { 68, 0, 0 }, RightShoulder = { -6, 0, -4 }, RightElbow = { 24, 0, 0 } },
	Stranger_Tallyman = { RightShoulder = { 20, 0, 6 }, RightElbow = { 46, 0, 0 }, LeftShoulder = { -6, 0, -8 }, LeftElbow = { 26, 0, 0 } },
	Stranger_Oathkeeper = { RightShoulder = { 26, 0, 6 }, RightElbow = { 24, 0, 0 }, LeftShoulder = { -4, 0, -8 }, LeftElbow = { 20, 0, 0 } },
	Stranger_Temperer = { RightShoulder = { 10, 0, 6 }, RightElbow = { 40, 0, 0 }, LeftShoulder = { -4, 0, -10 }, LeftElbow = { 30, 0, 0 } },
	-- hands in the sleeves, hands behind the back
	Stranger_Fasting = { RightShoulder = { 22, 0, -10 }, RightElbow = { 78, 0, 0 }, LeftShoulder = { 22, 0, 10 }, LeftElbow = { 78, 0, 0 } },
	Stranger_Broker = { RightShoulder = { 34, 0, -6 }, RightElbow = { 62, 0, 0 }, LeftShoulder = { -8, 0, -4 }, LeftElbow = { 16, 0, 0 } },
	Stranger_Prisoner = { RightShoulder = { -34, 0, -12 }, RightElbow = { 22, 0, 0 }, LeftShoulder = { -34, 0, 12 }, LeftElbow = { 22, 0, 0 } },
	Stranger_Candlemaker = { RightShoulder = { 14, 0, 4 }, RightElbow = { 40, 0, 0 }, LeftShoulder = { -8, 0, -4 }, LeftElbow = { 18, 0, 0 } },
	Stranger_Gravekeeper = { RightShoulder = { 14, 0, 4 }, RightElbow = { 30, 0, 0 }, LeftShoulder = { -8, 0, -4 }, LeftElbow = { 18, 0, 0 } },
	YardMaster = { RightShoulder = { 26, 0, 6 }, RightElbow = { 24, 0, 0 }, LeftShoulder = { -4, 0, -8 }, LeftElbow = { 20, 0, 0 } },
}

local function meet(npc: Instance)
	if not npc:IsA("Model") or folk[npc] then return end
	local root = npc:WaitForChild("HumanoidRootPart", 10) :: BasePart?
	local head = npc:WaitForChild("Head", 10)
	if not root or not head or not head:WaitForChild("Neck", 10) then return end
	local joints = {}
	for _, d in npc:GetDescendants() do if d:IsA("Motor6D") then joints[d.Name] = d end end
	folk[npc] = { npc = npc, root = root, joints = joints, seed = #npc.Name * 1.7, yaw = 0, pitch = 0 }
end

local function live(camPos: Vector3?, dt: number)
	local char = Players.LocalPlayer.Character
	local hero = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	for npc, f in folk do
		if not npc.Parent then folk[npc] = nil; continue end
		if camPos and (f.root.Position - camPos).Magnitude > FOLK_NEAR then continue end
		local t = os.clock() + f.seed
		local breath = math.sin(t * 1.5)
		-- the head follows a hero standing in front of them
		local yaw, pitch = math.sin(t * 0.23) * 0.22, math.sin(t * 0.31) * 0.05
		if hero then
			local d = f.root.CFrame:PointToObjectSpace(hero.Position)
			local to = math.atan2(-d.X, -d.Z)
			if d.Magnitude < LOOK_NEAR and math.abs(to) < math.rad(100) then
				yaw, pitch = math.clamp(to, -TURN, TURN), math.clamp(math.atan2(d.Y, math.sqrt(d.X * d.X + d.Z * d.Z)), -NOD, NOD)
			end
		end
		local k = 1 - math.exp(-5 * dt)
		f.yaw += (yaw - f.yaw) * k
		f.pitch += (pitch - f.pitch) * k
		local stance = STANCE[npc.Name] or {}
		for name, j in f.joints do
			local s = stance[name]
			local cf = s and CFrame.Angles(math.rad(s[1]), math.rad(s[2]), math.rad(s[3])) or CFrame.identity
			if name == "Neck" then
				cf = CFrame.Angles(0, f.yaw * 0.75, 0) * CFrame.Angles(f.pitch, 0, 0)
			elseif name == "Waist" then
				cf = CFrame.Angles(breath * 0.012, f.yaw * 0.25, 0)
			elseif name:find("Shoulder") then
				cf *= CFrame.Angles(breath * 0.02, 0, 0)
			end
			j.Transform = cf
		end
	end
end

local function step(dt: number)
	local cam = workspace.CurrentCamera
	local camPos = cam and cam.CFrame.Position
	local now = os.clock()
	live(camPos, dt)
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
	for _, npc in CollectionService:GetTagged("CastleFolk") do task.spawn(meet, npc) end
	CollectionService:GetInstanceAddedSignal("CastleFolk"):Connect(function(npc) task.spawn(meet, npc) end)
	-- after the Animator has written its pose for the frame
	RunService.PreSimulation:Connect(step)
end

return HubLife
