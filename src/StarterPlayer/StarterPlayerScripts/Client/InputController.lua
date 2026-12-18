--!strict
-- InputController
-- Translates player input into combat requests. Attacks fire toward the mouse
-- (or thumbstick/look direction on console), abilities fire on Q / a tap button.
-- We only send requests while a run is active so the hub stays peaceful; the
-- server still authoritatively validates cooldowns and state.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local Net = require(ReplicatedStorage.Shared.Net)
local Util = require(ReplicatedStorage.Shared.Util)

local player = Players.LocalPlayer
local InputController = {}
local ctx

-- compute the aim direction on the XZ plane from the character toward the mouse hit
local function aimDirection(): Vector3?
	local character = player.Character
	local root = character and Util.getRoot(character)
	if not root then return nil end
	local mouse = player:GetMouse()
	local target = mouse.Hit and mouse.Hit.Position
	if target then
		local dir = (target - root.Position)
		dir = Vector3.new(dir.X, 0, dir.Z)
		if dir.Magnitude > 0.01 then
			return dir.Unit
		end
	end
	-- fall back to facing direction
	local look = root.CFrame.LookVector
	return Vector3.new(look.X, 0, look.Z).Unit
end

local attackHeld = false
local lastAttackSend = 0
local isBlocking = false

local function tryAttack()
	if not ctx.state.inRun then return end
	if ctx.state.choosingUpgrade then return end  -- frozen during level-up choice
	-- light client-side throttle; server is the real gate
	-- pace requests (and the swing animation) by the weapon's real attack
	-- interval, which the server publishes on the character; the server still
	-- has the final say
	local now = os.clock()
	local char = player.Character
	local interval = (char and char:GetAttribute("AttackInterval") :: number?) or 0.45
	if now - lastAttackSend < interval * 0.92 then return end
	lastAttackSend = now
	Net:Get(Net.Names.RequestAttack):FireServer(aimDirection())
	-- trigger local swing arm animation + arc (cosmetic)
	if ctx.triggerSwing then ctx.triggerSwing() end
end

-- dodge roll: the client moves its own character (it owns the physics) and the
-- server grants the invulnerability frames
local DODGE_COOLDOWN = 0.8
local ROLL_TIME = 0.32
local ROLL_SPEED = 52
local lastDodge = -math.huge

local function tryDodge()
	if not ctx.state.inRun or ctx.state.choosingUpgrade then return end
	local now = os.clock()
	if now - lastDodge < DODGE_COOLDOWN then return end
	local char = player.Character
	local root = char and Util.getRoot(char)
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not root or not hum or hum.Health <= 0 then return end
	lastDodge = now
	-- roll where the hero is walking, or toward the aim when standing still
	local dir = hum.MoveDirection
	dir = Vector3.new(dir.X, 0, dir.Z)
	if dir.Magnitude < 0.1 then dir = aimDirection() or root.CFrame.LookVector end
	dir = Vector3.new(dir.X, 0, dir.Z).Unit
	if isBlocking then
		isBlocking = false
		Net:Get(Net.Names.SetBlocking):FireServer(false)
	end
	Net:Get(Net.Names.RequestDodge):FireServer(dir)
	ctx.dodgeReadyAt = now + DODGE_COOLDOWN

	root.CFrame = CFrame.lookAt(root.Position, root.Position + dir)
	local att = Instance.new("Attachment")
	att.Parent = root
	local lv = Instance.new("LinearVelocity")
	lv.Attachment0 = att
	lv.RelativeTo = Enum.ActuatorRelativeTo.World
	lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
	lv.PrimaryTangentAxis = Vector3.xAxis
	lv.SecondaryTangentAxis = Vector3.zAxis
	lv.MaxForce = 1e6
	lv.Parent = root
	local t0 = os.clock()
	local conn
	conn = RunService.Heartbeat:Connect(function()
		local a = (os.clock() - t0) / ROLL_TIME
		if a >= 1 or not root.Parent then
			conn:Disconnect()
			lv:Destroy()
			att:Destroy()
			return
		end
		-- fast out of the gate, easing into the landing
		local v = dir * ROLL_SPEED * (1 - a * a * 0.7)
		lv.PlaneVelocity = Vector2.new(v.X, v.Z)
	end)
	if ctx.playRollFor then ctx.playRollFor(char) end
	if ctx.audio then ctx.audio:Play("Whoosh") end
end

local function tryAbility()
	if not ctx.state.inRun then return end
	if ctx.state.choosingUpgrade then return end
	Net:Get(Net.Names.RequestAbility):FireServer()
	if ctx.startAbilityCooldown then ctx.startAbilityCooldown() end
end

function InputController:Init(c)
	ctx = c

	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if gameProcessed then return end
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			attackHeld = true
			tryAttack()
		elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
			if ctx.state.inRun then
				isBlocking = true
				Net:Get(Net.Names.SetBlocking):FireServer(true, aimDirection())
			end
		elseif input.KeyCode == Enum.KeyCode.Q then
			tryAbility()
		elseif input.KeyCode == Enum.KeyCode.LeftShift or input.KeyCode == Enum.KeyCode.ButtonX then
			tryDodge()
		elseif input.KeyCode == Enum.KeyCode.One then
			if ctx.state.inRun then Net:Get(Net.Names.UsePotion):FireServer(1) end
		elseif input.KeyCode == Enum.KeyCode.Two then
			if ctx.state.inRun then Net:Get(Net.Names.UsePotion):FireServer(2) end
		elseif input.KeyCode == Enum.KeyCode.Three then
			if ctx.state.inRun then Net:Get(Net.Names.UsePotion):FireServer(3) end
		elseif input.KeyCode == Enum.KeyCode.Four then
			if ctx.state.inRun then Net:Get(Net.Names.UsePotion):FireServer(4) end
		elseif input.KeyCode == Enum.KeyCode.Five then
			if ctx.state.inRun then Net:Get(Net.Names.UsePotion):FireServer(5) end
		elseif input.KeyCode == Enum.KeyCode.E then
			Net:Get(Net.Names.RequestInteract):FireServer()
		elseif input.KeyCode == Enum.KeyCode.ButtonL2 then
			if ctx.state.inRun then
				isBlocking = true
				Net:Get(Net.Names.SetBlocking):FireServer(true, aimDirection())
			end
		elseif input.KeyCode == Enum.KeyCode.ButtonR2 then
			attackHeld = true
			tryAttack()
		elseif input.KeyCode == Enum.KeyCode.ButtonB then
			tryAbility()
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch
			or input.KeyCode == Enum.KeyCode.ButtonR2 then
			attackHeld = false
		end
		if input.UserInputType == Enum.UserInputType.MouseButton2
			or input.KeyCode == Enum.KeyCode.ButtonL2 then
			isBlocking = false
			Net:Get(Net.Names.SetBlocking):FireServer(false)
		end
	end)

	-- auto-fire while the attack button is held (feels better for a roguelike)
	RunService.Heartbeat:Connect(function()
		if attackHeld then
			tryAttack()
		end
		-- keep the server's block facing in sync with where we're aiming
		if isBlocking and ctx.state.inRun then
			Net:Get(Net.Names.SetBlocking):FireServer(true, aimDirection())
		end
	end)
end

return InputController
