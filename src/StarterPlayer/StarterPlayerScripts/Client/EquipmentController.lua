--!strict
-- EquipmentController
-- Attaches a visible sword (right hand) and shield (left arm) to the player's
-- character, built from Parts so no meshes are needed. Watches the character's
-- "Blocking" attribute (set by the server) and raises the shield + tucks the
-- sword when blocking, lowering them when not. Purely cosmetic; all combat math
-- is server-authoritative.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer
local EquipmentController = {}
local ctx

-- find a limb to weld to, trying R15 names then R6 fallbacks
local function findLimb(char: Model, r15: string, r6: string): BasePart?
	return (char:FindFirstChild(r15) :: BasePart?) or (char:FindFirstChild(r6) :: BasePart?)
end

local function weld(a: BasePart, b: BasePart, c0: CFrame)
	local m = Instance.new("Motor6D")
	m.Part0 = a
	m.Part1 = b
	m.C0 = c0
	m.Parent = a
	return m
end

local function makePart(name, size, color, material): BasePart
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = material or Enum.Material.Metal
	p.CanCollide = false
	p.Massless = true
	p.Anchored = false
	return p
end

-- build a simple sword model anchored to one part (the hand)
local function buildSword(hand: BasePart): Model
	local model = Instance.new("Model")
	model.Name = "EquippedSword"

	local handle = makePart("Handle", Vector3.new(0.3, 1, 0.3), Color3.fromRGB(80, 55, 35), Enum.Material.Wood)
	handle.Parent = model
	weld(hand, handle, CFrame.new(0, -1, 0) * CFrame.Angles(math.rad(90), 0, 0))

	local guard = makePart("Guard", Vector3.new(1.2, 0.25, 0.3), Color3.fromRGB(190, 170, 90))
	guard.Parent = model
	weld(handle, guard, CFrame.new(0, 0.6, 0))

	local blade = makePart("Blade", Vector3.new(0.18, 3.4, 0.5), Color3.fromRGB(210, 215, 225))
	blade.Parent = model
	weld(handle, blade, CFrame.new(0, 2.4, 0))

	model.Parent = hand.Parent
	return model
end

-- build a round-ish shield anchored to one part (the arm)
local function buildShield(arm: BasePart): (Model, Motor6D)
	local model = Instance.new("Model")
	model.Name = "EquippedShield"

	local plate = makePart("Plate", Vector3.new(0.4, 3, 2.6), Color3.fromRGB(120, 90, 60), Enum.Material.Metal)
	plate.Parent = model
	local boss = makePart("Boss", Vector3.new(0.5, 1, 1), Color3.fromRGB(190, 170, 90))
	boss.Parent = model
	-- the main motor we animate between "down" and "raised" poses
	local motor = weld(arm, plate, CFrame.new(-0.6, -0.5, -0.4) * CFrame.Angles(0, math.rad(90), 0))
	weld(plate, boss, CFrame.new(0.3, 0, 0))

	model.Parent = arm.Parent
	return model, motor
end

local LOWER_C0 = CFrame.new(-0.6, -0.5, -0.4) * CFrame.Angles(0, math.rad(90), 0)
local RAISE_C0 = CFrame.new(-0.5, 0.2, -1.4) * CFrame.Angles(math.rad(-10), math.rad(90), 0)

-- character setup: build sword + shield, then animate shield from Blocking attr
local function setup(char: Model)
	local rightHand, leftArm
	local t0 = os.clock()
	repeat
		rightHand = findLimb(char, "RightHand", "Right Arm")
		leftArm = findLimb(char, "LeftHand", "Left Arm")
		if rightHand and leftArm then break end
		task.wait(0.1)
	until os.clock() - t0 > 5
	if not rightHand or not leftArm then return end

	local okS = pcall(buildSword, rightHand)
	local shieldMotor
	local okSh, sm = pcall(function()
		local _, motor = buildShield(leftArm)
		return motor
	end)
	if okSh then shieldMotor = sm end

	local TweenService = game:GetService("TweenService")

	-- ===== swing arc VFX: a smooth semicircle slash drawn with Trails =====
	-- A thin glowing blade is swept ~180° across the front of the player along a
	-- slightly tilted plane. Two Trails run between an inner attachment that stays
	-- at the pivot and a tip attachment that sweeps the wide arc, painting a smooth
	-- crescent (white core + cyan glow) that fades out. The sweep is driven per
	-- frame so it always travels the intended front arc (a single CFrame tween would
	-- slerp the short way around and go backwards), and the blade's CFrame is set
	-- directly each frame so the trail renders cleanly and follows the player.
	local lastArc = 0
	local function spawnArc()
		local root = char:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not root then return end
		local RunService = game:GetService("RunService")
		local REACH = 7

		local blade = Instance.new("Part")
		blade.Name = "SwingBlade"
		blade.Anchored = true; blade.CanCollide = false; blade.CanQuery = false; blade.Massless = true
		blade.Material = Enum.Material.Neon
		blade.Color = Color3.fromRGB(232, 245, 255)
		blade.Transparency = 0.3
		blade.Size = Vector3.new(0.22, 0.22, REACH)

		local a0 = Instance.new("Attachment")  -- inner (stays at the pivot)
		a0.Position = Vector3.new(0, 0, REACH / 2)
		a0.Parent = blade
		local a1 = Instance.new("Attachment")  -- tip (sweeps the wide arc)
		a1.Position = Vector3.new(0, 0, -REACH / 2)
		a1.Parent = blade

		-- wide soft cyan glow
		local glow = Instance.new("Trail")
		glow.Attachment0 = a0; glow.Attachment1 = a1
		glow.Lifetime = 0.32; glow.MinLength = 0
		glow.LightEmission = 1; glow.LightInfluence = 0; glow.FaceCamera = false
		glow.Color = ColorSequence.new(Color3.fromRGB(110, 190, 255))
		glow.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.45),
			NumberSequenceKeypoint.new(1, 1),
		})
		glow.WidthScale = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(1, 0.05),
		})
		glow.Parent = blade

		-- bright white core
		local core = Instance.new("Trail")
		core.Attachment0 = a0; core.Attachment1 = a1
		core.Lifetime = 0.22; core.MinLength = 0
		core.LightEmission = 1; core.LightInfluence = 0; core.FaceCamera = false
		core.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(185, 228, 255)),
		})
		core.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.05),
			NumberSequenceKeypoint.new(0.7, 0.4),
			NumberSequenceKeypoint.new(1, 1),
		})
		core.WidthScale = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.7),
			NumberSequenceKeypoint.new(1, 0.05),
		})
		core.Parent = blade

		-- swing path: pivot in front at chest height, tilted for a diagonal slash
		local PIVOT = CFrame.new(0, 1.2, -1.0)
		local TILT = CFrame.Angles(0, 0, math.rad(28))
		local HALF = math.rad(92)               -- ~184° total (a touch past semicircle)
		local function localC0(t)
			local theta = HALF * (1 - 2 * t)     -- +HALF -> -HALF
			return PIVOT * TILT * CFrame.Angles(0, theta, 0) * CFrame.new(0, 0, -REACH / 2)
		end

		blade.CFrame = root.CFrame * localC0(0)
		blade.Parent = workspace

		local DURATION = 0.19
		local t0 = os.clock()
		local conn
		conn = RunService.RenderStepped:Connect(function()
			local r = root.Parent and root or nil
			if not r then
				conn:Disconnect()
				if blade then blade:Destroy() end
				return
			end
			local raw = (os.clock() - t0) / DURATION
			if raw >= 1 then
				blade.CFrame = r.CFrame * localC0(1)
				conn:Disconnect()
				glow.Enabled = false
				core.Enabled = false
				TweenService:Create(blade, TweenInfo.new(0.1), { Transparency = 1 }):Play()
				task.delay(0.42, function() if blade then blade:Destroy() end end)
				return
			end
			local e = 1 - (1 - raw) * (1 - raw)  -- ease-out: snappy slash
			blade.CFrame = r.CFrame * localC0(e)
		end)
	end

	local function playSwing()
		local now = os.clock()
		if now - lastArc < 0.12 then return end
		lastArc = now
		spawnArc()
	end

	-- ===== shield raise on block (welded prop, tweens fine) =====
	local function refreshBlock()
		local blocking = char:GetAttribute("Blocking") == true
		if shieldMotor then
			TweenService:Create(shieldMotor, TweenInfo.new(0.15), { C0 = blocking and RAISE_C0 or LOWER_C0 }):Play()
		end
	end
	char:GetAttributeChangedSignal("Blocking"):Connect(refreshBlock)
	refreshBlock()

	char:GetAttributeChangedSignal("Swing"):Connect(function() task.spawn(playSwing) end)
	if ctx then ctx.triggerSwing = function() task.spawn(playSwing) end end
end

function EquipmentController:Init(c)
	ctx = c
	if player.Character then
		task.spawn(setup, player.Character)
	end
	player.CharacterAdded:Connect(function(char)
		task.spawn(setup, char)
	end)
end

return EquipmentController
