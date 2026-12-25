--!strict
-- ViewClear (client)
-- Big crystals and hanging rock the hero can walk behind have no collision, so
-- the camera doesn't step around them. Whichever of them stands between the
-- camera and the hero turns see-through until it is out of the way. So does a
-- foe or an ally that stands there, though it stays easier to make out.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local ViewClear = {}

local FADE = { Crystal = true, CrystalCore = true, Stalactite = true }
local SEE_THROUGH = 0.82
local SEE_THROUGH_BODY = 0.75
-- EnemyAnimator fades these itself
local GHOSTS = { "Dead", "Buried", "Veiled", "Fading", "Copy" }
local LOOK_EVERY = 0.1
local EASE = 10

local player = Players.LocalPlayer
local props: { [BasePart]: number } = {} -- how far each one reaches from its middle
local fading: { [BasePart]: number } = {} -- where each is heading: SEE_THROUGH or 0

type Body = { parts: { BasePart }, t: number, goal: number }
local bodies: { [Model]: Body } = {} -- the foes and allies faded now

local function watchFloor(floor: Instance)
	local function add(d: Instance)
		if FADE[d.Name] and d:IsA("BasePart") then props[d] = d.Size.Magnitude / 2 end
	end
	floor.ChildAdded:Connect(add)
	floor.ChildRemoved:Connect(function(d)
		props[d :: BasePart] = nil
		fading[d :: BasePart] = nil
	end)
	floor.Destroying:Connect(function()
		for part in props do
			if part:IsDescendantOf(floor) then
				props[part] = nil
				fading[part] = nil
			end
		end
	end)
	for _, d in floor:GetChildren() do add(d) end
end

-- does the line a -> b pass through the part, taken as an egg of its size?
local function inTheWay(part: BasePart, a: Vector3, b: Vector3, size: number): boolean
	local half = part.Size / 2
	local from = part.CFrame:PointToObjectSpace(a) / half
	local along = part.CFrame:PointToObjectSpace(b) / half - from
	local t = along:Dot(along) > 0 and math.clamp(-from:Dot(along) / along:Dot(along), 0, 1) or 0
	return (from + along * t).Magnitude < size
end

local function ghostly(m: Model): boolean
	for _, name in GHOSTS do
		if m:GetAttribute(name) then return true end
	end
	return false
end

local function lookAtBodies(tag: string, a: Vector3, b: Vector3)
	local line = b - a
	local long = line.Magnitude
	if long < 0.1 then return end
	for _, m in CollectionService:GetTagged(tag) do
		local root = m:IsA("Model") and m.PrimaryPart
		if not root or not m:IsDescendantOf(workspace) then continue end
		local body = bodies[m]
		-- one beside the hero, or behind them, hides nothing; one faded already has
		-- to move a little further out of the way, so that none of them flickers
		local held = body ~= nil and body.goal > 0
		local gap = long - (root.Position - a):Dot(line) / long -- studs in front of the hero
		local hides = gap > (held and 0.8 or 1.6) and inTheWay(root, a, b, held and 1.2 or 0.9) and not ghostly(m)
		if hides and not body then
			local parts = {}
			for _, d in m:GetDescendants() do
				if d:IsA("BasePart") and d.Transparency < 1 then table.insert(parts, d) end
			end
			bodies[m] = { parts = parts, t = 0, goal = SEE_THROUGH_BODY }
		elseif body then
			body.goal = hides and SEE_THROUGH_BODY or 0
		end
	end
end

local function look()
	local cam = workspace.CurrentCamera
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not cam or not root then return end
	local a, b = cam.CFrame.Position, root.Position + Vector3.new(0, 1, 0)
	local reach = (b - a).Magnitude
	lookAtBodies("Enemy", a, b)
	lookAtBodies("Ally", a, b)
	for part, r in props do
		local hides = (part.Position - a).Magnitude < reach + r and inTheWay(part, a, b, 0.9)
		if hides then
			fading[part] = SEE_THROUGH
		elseif fading[part] then
			fading[part] = 0
		end
	end
end

function ViewClear:Init()
	-- a floor, or the clearing of a saved camp under raid
	local function isGround(m: Instance): boolean return m.Name:sub(1, 6) == "Floor_" or m.Name == "Campsite" end
	for _, m in workspace:GetChildren() do
		if isGround(m) then watchFloor(m) end
	end
	workspace.ChildAdded:Connect(function(m)
		if isGround(m) then watchFloor(m) end
	end)
	local nextLook = 0
	RunService.Heartbeat:Connect(function(dt)
		local now = os.clock()
		if now >= nextLook then
			nextLook = now + LOOK_EVERY
			look()
		end
		for part, goal in fading do
			local t = part.LocalTransparencyModifier
			t += (goal - t) * math.min(1, dt * EASE)
			if goal == 0 and t < 0.02 then
				t = 0
				fading[part] = nil
			end
			part.LocalTransparencyModifier = t
		end
		for m, body in bodies do
			if not m.Parent or ghostly(m) then
				bodies[m] = nil
				continue
			end
			body.t += (body.goal - body.t) * math.min(1, dt * EASE)
			if body.goal == 0 and body.t < 0.02 then
				body.t = 0
				bodies[m] = nil
			end
			for _, part in body.parts do part.LocalTransparencyModifier = body.t end
		end
	end)
end

return ViewClear
