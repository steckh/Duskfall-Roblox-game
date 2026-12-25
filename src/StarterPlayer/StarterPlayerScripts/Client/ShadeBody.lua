--!strict
-- ShadeBody (client)
-- Gives a shade its looks. The server sends a plain hitbox with a record of the
-- fallen hero on it (ShadeClass, ShadeLook, ShadeWeapon, ShadeGear); here it
-- gets that hero's body and weapon under a dark glow. EnemyAnimator moves the
-- body as a whole, like any foe's, and EquipmentController holds and swings the
-- weapon, like any hero's.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Shades = require(ReplicatedStorage.Shared.Shades)
local Weapons = require(ReplicatedStorage.Shared.Weapons)
local EnemyAnimator = require(script.Parent.EnemyAnimator)
local HeroBody = require(script.Parent.HeroBody)

local ShadeBody = {}
local ctx: any

local SWING = 0.6       -- seconds a swing takes...
local BLOW = 0.25       -- ...and when in it the blow lands

local function build(model: Model)
	local class = model:GetAttribute("ShadeClass")
	if type(class) ~= "string" or model:FindFirstChild("Visual") then return end
	local root = model:WaitForChild("HumanoidRootPart", 10) :: BasePart?
	if not root or not model.Parent or model:FindFirstChild("Visual") then return end
	local body = HeroBody.figure(class, model:GetAttribute("ShadeLook"))
	local mine = body and body.PrimaryPart
	if not body or not mine then return end
	local weapon = model:GetAttribute("ShadeWeapon") :: string
	body.Name = "Visual"
	body:SetAttribute("WeaponId", weapon)
	body:SetAttribute("WeaponFamily", Weapons.familyOf(weapon))
	body:SetAttribute("GearLook", model:GetAttribute("ShadeGear"))
	body:SetAttribute("AttackInterval", SWING / 0.9)

	mine.CFrame = root.CFrame
	local joint = Instance.new("Motor6D")
	joint.Name = "VisualJoint"
	joint.Part0, joint.Part1 = root, mine
	-- feet on the hitbox's floor
	joint.C0 = CFrame.new(0, -root.Size.Y / 2 - ((body:GetAttribute("Feet") :: number?) or -3.4), 0)
	joint.Parent = root

	local glow = Instance.new("Highlight")
	glow.Name = "ShadeGlow"
	glow.FillColor = Color3.fromRGB(38, 22, 74)
	glow.FillTransparency = 0.35
	glow.OutlineColor = Shades.COLOR
	glow.OutlineTransparency = 0.25
	glow.DepthMode = Enum.HighlightDepthMode.Occluded
	glow.Adornee = body
	glow.Parent = body

	body.Parent = model
	ctx.dressShade(body)
	EnemyAnimator.adopt(model, glow)

	local seq = model:GetAttribute("AttackSeq")
	local windup = GameConfig.FoeWindup((model:GetAttribute("Floor") :: number?) or 1)
	model:GetAttributeChangedSignal("AttackSeq"):Connect(function()
		local now = model:GetAttribute("AttackSeq")
		if now == seq or model:GetAttribute("Dead") then return end
		seq = now
		local power = model:GetAttribute("ShadeCast")
		if type(power) == "string" then
			ctx.playAbilityFor(body, power, 0)
		else
			task.delay(math.max(0, windup - BLOW), ctx.playSwingFor, body)
		end
	end)
	-- the server takes the hitbox away; what was made here goes with it
	model.AncestryChanged:Connect(function()
		if not model:IsDescendantOf(workspace) then body:Destroy() end
	end)
end

function ShadeBody:Init(c: any)
	ctx = c
	local function add(m: Instance)
		if m:GetAttribute("ShadeClass") then
			local ok, err = pcall(build, m :: Model)
			if not ok then warn("[ShadeBody] " .. tostring(err)) end
		end
	end
	CollectionService:GetInstanceAddedSignal("Enemy"):Connect(add)
	for _, m in CollectionService:GetTagged("Enemy") do task.spawn(add, m) end
end

return ShadeBody
