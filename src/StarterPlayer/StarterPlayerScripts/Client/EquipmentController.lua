--!strict
-- EquipmentController
-- Attaches the hero's weapon (right hand; its model follows the run weapon's
-- family, the character's WeaponFamily attribute) and, for one-handed melee, a
-- shield (left arm). Uses the generated meshes in ReplicatedStorage/Assets/Gear when the
-- place has them, otherwise builds simple ones from Parts. Watches the character's
-- "Blocking" attribute (set by the server) and raises the shield + tucks the
-- sword when blocking, lowering them when not. Purely cosmetic; all combat math
-- is server-authoritative.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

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

-- a generated gear mesh (Assets/Gear/<name>) scaled so its longest side is
-- `length`, ready to weld; nil when the place has none
local function gearMesh(name: string, length: number): BasePart?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local gear = assets and assets:FindFirstChild("Gear")
	local template = gear and gear:FindFirstChild(name)
	if not template then return nil end
	local model = template:Clone()
	local _, size = model:GetBoundingBox()
	local longest = math.max(size.X, size.Y, size.Z)
	if longest > 0 then model:ScaleTo(model:GetScale() * (length / longest)) end
	local mesh = model:FindFirstChildWhichIsA("BasePart", true)
	if not mesh then return nil end
	mesh.Name = name .. "Mesh"
	mesh.Anchored = false
	mesh.CanCollide = false
	mesh.CanQuery = false
	mesh.CanTouch = false
	mesh.Massless = true
	mesh.Parent = nil
	model:Destroy()
	return mesh
end

-- how each weapon family is held. The generated meshes stand upright (grip at
-- the bottom) unless they are guns (barrel along -Z, grip at the back). `hold`:
--   point   - out of the bottom of the fist, like a lowered sword (the default)
--   upright - stood straight up in the fist: polearms, staves, bows
--   gun     - barrel pointing out of the fist, top side up
--   book    - stood on the palm
-- `len` is the longest side in studs, `grip` how far along that side the hand
-- sits, `shield` whether the off hand carries the shield.
type Grip = { len: number, grip: number, hold: string?, shield: boolean? }
local GRIPS: { [string]: Grip } = {
	Sword = { len = 4.4, grip = 0.12, shield = true },
	Axe = { len = 3.6, grip = 0.1, shield = true },
	Mace = { len = 3.2, grip = 0.1, shield = true },
	Dagger = { len = 2.1, grip = 0.16, shield = true },
	Wand = { len = 2.1, grip = 0.14 },
	Spear = { len = 7, grip = 0.3, hold = "upright" },
	Scythe = { len = 6, grip = 0.34, hold = "upright" },
	Staff = { len = 6, grip = 0.34, hold = "upright" },
	Bow = { len = 4.6, grip = 0.4, hold = "upright" },
	Crossbow = { len = 3, grip = 0.3, hold = "gun" },
	Gun = { len = 2.2, grip = 0.22, hold = "gun" },
	Tome = { len = 1.5, grip = 0.5, hold = "book" },
}

local function familyOf(char: Model): string
	local f = char:GetAttribute("WeaponFamily")
	return (type(f) == "string" and GRIPS[f]) and f or "Sword"
end

-- the held weapon. A primitive sword drives the pose (and is what shows when the
-- place has no generated mesh for the family); the mesh rides on its handle.
local function buildWeapon(hand: BasePart, family: string): Model
	local model = Instance.new("Model")
	model.Name = "EquippedWeapon"

	local handle = makePart("Handle", Vector3.new(0.3, 1, 0.3), Color3.fromRGB(80, 55, 35), Enum.Material.Wood)
	handle.Parent = model
	weld(hand, handle, CFrame.new(0, -1, 0) * CFrame.Angles(math.rad(90), 0, 0))

	local guard = makePart("Guard", Vector3.new(1.2, 0.25, 0.3), Color3.fromRGB(190, 170, 90))
	guard.Parent = model
	weld(handle, guard, CFrame.new(0, 0.6, 0))

	local blade = makePart("Blade", Vector3.new(0.18, 3.4, 0.5), Color3.fromRGB(210, 215, 225))
	blade.Parent = model
	weld(handle, blade, CFrame.new(0, 2.4, 0))

	local g = GRIPS[family] or GRIPS.Sword
	local mesh = gearMesh(family, g.len)
	if not mesh and family ~= "Sword" then mesh = gearMesh("Sword", GRIPS.Sword.len); g = GRIPS.Sword end
	if mesh then
		handle.Transparency = 1; guard.Transparency = 1; blade.Transparency = 1
		mesh.Parent = model
		-- in the handle's frame +Y runs out of the bottom of the fist (a lowered
		-- blade trails back and down at rest) and -Z is up; the handle sits about
		-- a stud below the hand, hence the lift on the stood-up holds
		local offset
		if g.hold == "upright" then
			local l = mesh.Size.Y
			offset = CFrame.new(0, 0.15, -(l * (0.5 - g.grip) + 1.1)) * CFrame.Angles(math.rad(-90), 0, 0)
		elseif g.hold == "gun" then
			-- mesh +Y (top) up and mesh -Z (barrel) forward, along the handle's -Y
			local l = mesh.Size.Z
			offset = CFrame.new(0, -l * (0.5 - g.grip), -0.9) * CFrame.Angles(math.rad(-90), 0, 0)
		elseif g.hold == "book" then
			offset = CFrame.new(0, 0.2, -mesh.Size.Y * 0.35) * CFrame.Angles(math.rad(-90), 0, 0)
		else
			local l = mesh.Size.Y
			offset = CFrame.new(0, l * (0.5 - g.grip), 0)
		end
		weld(handle, mesh, offset)
	end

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

	-- generated shield: the plate keeps driving the raise/lower pose, the mesh
	-- rides on it with its face turned outward (mesh front is -Z, plate front +X)
	local mesh = gearMesh("Shield", 2.9)
	if mesh then
		plate.Transparency = 1; boss.Transparency = 1
		mesh.Parent = model
		weld(plate, mesh, CFrame.new(0.15, 0, 0) * CFrame.Angles(0, math.rad(-90), 0))
	end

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

	-- weapon + shield, rebuilt whenever the run hands the hero a different family
	local shieldMotor: Motor6D? = nil
	local function equip()
		for _, name in { "EquippedWeapon", "EquippedShield" } do
			local old = char:FindFirstChild(name)
			if old then old:Destroy() end
		end
		local family = familyOf(char)
		pcall(buildWeapon, rightHand, family)
		shieldMotor = nil
		if (GRIPS[family] or GRIPS.Sword).shield then
			local ok, m = pcall(function()
				local _, motor = buildShield(leftArm)
				return motor
			end)
			if ok then shieldMotor = m end
		end
	end
	equip()
	char:GetAttributeChangedSignal("WeaponFamily"):Connect(equip)

	local TweenService = game:GetService("TweenService")

	-- ===== swing arc VFX: a smooth semicircle slash drawn with Trails =====
	-- A thin glowing blade is swept ~180° across the front of the player along a
	-- slightly tilted plane. Two Trails run between an inner attachment that stays
	-- at the pivot and a tip attachment that sweeps the wide arc, painting a smooth
	-- crescent (warm white core + ember glow) that fades out. The sweep is driven per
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
		blade.Color = Color3.fromRGB(255, 240, 214)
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
		glow.Color = ColorSequence.new(Color3.fromRGB(240, 150, 70))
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
			ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 206, 140)),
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

	-- ===== body poses layered over the default animations =====
	-- PreSimulation runs after the Animator has written this frame's joint
	-- Transforms, so composing onto them keeps the walk and idle playing
	-- underneath. R15 only (R6 joints use other axes). Joints are looked up
	-- each frame: they can replicate after the hands do. Newer avatars use
	-- AnimationConstraint joints instead of Motor6D; both expose Transform.
	local function joint(partName: string, name: string): any
		local p = char:FindFirstChild(partName)
		local m = p and p:FindFirstChild(name)
		if m and (m:IsA("Motor6D") or m:IsA("AnimationConstraint")) then return m end
		return nil
	end

	local SWING_TIME = 0.34
	local swingAt = -math.huge
	local guard = 0 -- 0..1, eases toward the Blocking attribute
	local function lerp(a: number, b: number, t: number): number return a + (b - a) * t end
	local poseConn = RunService.PreSimulation:Connect(function(dt)
		local rShoulder = joint("RightUpperArm", "RightShoulder")
		local lShoulder = joint("LeftUpperArm", "LeftShoulder")
		local waist = joint("UpperTorso", "Waist")
		-- sword arm: cock back to the right, sweep across to the left, settle
		local a = (os.clock() - swingAt) / SWING_TIME
		local pitch, yaw, twist = 0, 0, 0
		if a < 1 then
			local w
			if a < 0.15 then -- quick cock-back
				w = a / 0.15
				pitch, yaw, twist = lerp(0, 105, w), lerp(0, -55, w), lerp(0, -18, w)
			elseif a < 0.6 then -- the cut
				w = (a - 0.15) / 0.45
				w = 1 - (1 - w) * (1 - w)
				pitch, yaw, twist = lerp(105, 70, w), lerp(-55, 65, w), lerp(-18, 22, w)
			else -- recover
				w = (a - 0.6) / 0.4
				w = w * w * (3 - 2 * w)
				pitch, yaw, twist = lerp(70, 0, w), lerp(65, 0, w), lerp(22, 0, w)
			end
		end
		if rShoulder and (pitch ~= 0 or yaw ~= 0) then
			rShoulder.Transform = CFrame.Angles(0, math.rad(yaw), 0) * CFrame.Angles(math.rad(pitch), 0, 0)
				* rShoulder.Transform
		end
		if waist and twist ~= 0 then
			waist.Transform = CFrame.Angles(0, math.rad(twist), 0) * waist.Transform
		end
		-- shield arm: brought up and across the chest while blocking
		local want = char:GetAttribute("Blocking") == true and 1 or 0
		guard += (want - guard) * math.min(1, dt * 14)
		if lShoulder and guard > 0.01 then
			lShoulder.Transform = CFrame.Angles(0, math.rad(-28 * guard), 0) * CFrame.Angles(math.rad(62 * guard), 0, 0)
				* lShoulder.Transform
		end
	end)
	-- (not AncestryChanged: the character can be briefly un-parented on teleport)
	char.Destroying:Connect(function() poseConn:Disconnect() end)

	local function playSwing()
		local now = os.clock()
		if now - lastArc < 0.12 then return end
		lastArc = now
		swingAt = now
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

-- a soft warm light around the player, as strong as the biome is unexplored
-- (LightingController sets Lighting's CarryLight attribute, 0..1)
local Lighting = game:GetService("Lighting")
local function updateCarryLight()
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not root then return end
	local light = root:FindFirstChild("CarryLight") :: PointLight?
	if not light then
		local l = Instance.new("PointLight")
		l.Name = "CarryLight"
		l.Color = Color3.fromRGB(255, 196, 140)
		l.Shadows = false
		l.Parent = root
		light = l
	end
	local w = (Lighting:GetAttribute("CarryLight") :: number?) or 0
	light.Enabled = w > 0.05
	light.Brightness = 0.6 + 0.9 * w
	light.Range = 16 + 10 * w
end

function EquipmentController:Init(c)
	ctx = c
	-- fetch the generated gear and pickup textures up front, so a weapon is not
	-- drawn untextured the first time it is equipped
	task.spawn(function()
		local assets = ReplicatedStorage:FindFirstChild("Assets")
		if not assets then return end
		local list = {}
		for _, name in { "Gear", "Pickups" } do
			local folder = assets:FindFirstChild(name)
			if folder then table.insert(list, folder) end
		end
		pcall(function() game:GetService("ContentProvider"):PreloadAsync(list) end)
	end)
	if player.Character then
		task.spawn(setup, player.Character)
	end
	player.CharacterAdded:Connect(function(char)
		task.spawn(setup, char)
		char:WaitForChild("HumanoidRootPart", 10)
		updateCarryLight()
	end)
	Lighting:GetAttributeChangedSignal("CarryLight"):Connect(updateCarryLight)
	task.spawn(updateCarryLight)
end

return EquipmentController
