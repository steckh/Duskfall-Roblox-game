--!strict
-- Effects
-- Spawns short-lived cosmetic visuals for attacks and abilities. These are purely
-- client-side eye-candy driven by the PlayEffect remote (FireAllClients), so they
-- never affect gameplay. Swap in your own VFX/meshes here freely.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")
local Debris = game:GetService("Debris")

local Effects = {}

local function quickPart(props): BasePart
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.Material = Enum.Material.Neon
	for k, v in props do
		(p :: any)[k] = v
	end
	p.Parent = Workspace
	return p
end

local function expandFade(part: BasePart, targetSize: Vector3, time: number)
	local tween = TweenService:Create(part, TweenInfo.new(time, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = targetSize, Transparency = 1,
	})
	tween:Play()
	Debris:AddItem(part, time + 0.1)
end

local function swing(d)
	-- Melee swing visuals are now handled locally by EquipmentController as an
	-- arc attached to the swinging character (so it sweeps with them). This
	-- server-broadcast effect is kept as a no-op to avoid a detached duplicate.
	return
end

local function whirlwind(d)
	local cf = d.cframe
	if not cf then return end
	local ring = quickPart({
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.6, 4, 4),
		CFrame = cf * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(200, 230, 255), Transparency = 0.2,
	})
	expandFade(ring, Vector3.new(0.6, 24, 24), 0.45)
end

local function meteor(d)
	local cf = d.cframe
	if not cf then return end
	-- falling streak
	local streak = quickPart({
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(6, 6, 6),
		CFrame = cf + Vector3.new(0, 40, 0),
		Color = Color3.fromRGB(255, 140, 60), Transparency = 0.1,
	})
	local drop = TweenService:Create(streak, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
		CFrame = cf,
	})
	drop:Play()
	drop.Completed:Connect(function()
		local blast = quickPart({
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(4, 4, 4),
			CFrame = cf,
			Color = Color3.fromRGB(255, 180, 80), Transparency = 0.1,
		})
		expandFade(blast, Vector3.new(28, 28, 28), 0.4)
	end)
	Debris:AddItem(streak, 0.4)
end

local function dash(d)
	local cf = d.cframe
	if not cf then return end
	local trail = quickPart({
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(5, 5, 5),
		CFrame = cf,
		Color = Color3.fromRGB(160, 120, 255), Transparency = 0.3,
	})
	expandFade(trail, Vector3.new(10, 10, 10), 0.3)
end

local function explosion(d)
	local cf = d.cframe
	if not cf then return end
	local blast = quickPart({
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(2, 2, 2),
		CFrame = cf,
		Color = Color3.fromRGB(255, 120, 60), Transparency = 0.2,
	})
	expandFade(blast, Vector3.new(14, 14, 14), 0.35)
end

local handlers: { [string]: (any) -> () } = {
	Swing = swing,
	Whirlwind = whirlwind,
	Meteor = meteor,
	Dash = dash,
	Explosion = explosion,
}

function Effects:Handle(d)
	local fn = handlers[d.name]
	if fn then
		local ok, err = pcall(fn, d)
		if not ok then warn("[Effects] " .. tostring(err)) end
	end
end

function Effects:Init(_c) end

return Effects
