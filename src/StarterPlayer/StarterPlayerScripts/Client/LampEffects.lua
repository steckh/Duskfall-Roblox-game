--!strict
-- LampEffects (client)
-- What a Lamplighter's standing lamp looks like. The server only places an
-- invisible part tagged "PlantedLamp" (Server/Lamps) with its Radius, Color and
-- Great (a Beacon's great light), and sets Low when it is about to go out. The
-- post, the flame, the ring on the ground that shows how far the light reaches and
-- the light itself are made here, as children of that part, so they go with it.
--
-- One loop flickers every lamp. The light casts no shadows; it stays on low
-- graphics too, because on a dark floor it is what one sees by.

local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Perf = require(script.Parent.PerfController)

local LampEffects = {}

local FxKit = require(script.Parent.FxKit)
local TEX_SMOKE = FxKit.Tex.smoke
local IRON = Color3.fromRGB(62, 62, 72)
local BRASS = Color3.fromRGB(178, 134, 70)
local NEON, METAL = Enum.Material.Neon, Enum.Material.Metal

type Look = { light: PointLight, flame: BasePart, ring: { BasePart }, bright: number, born: number, seed: number, low: boolean }
local shown: { [Instance]: Look } = {}

local function piece(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = shape or Enum.PartType.Block
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local UP = CFrame.Angles(0, 0, math.rad(90)) -- a cylinder standing on its end

local function build(part: BasePart)
	if shown[part] then return end
	local low = Perf.low()
	local color = part:GetAttribute("Color") or Color3.fromRGB(255, 190, 96)
	local radius = part:GetAttribute("Radius") or 14
	local great = part:GetAttribute("Great") == true
	local foot = part.CFrame
	local k = great and 1.6 or 1 -- a great light stands taller

	piece(part, "Base", Vector3.new(0.35, 1.7, 1.7) * k, foot * CFrame.new(0, 0.17 * k, 0) * UP, IRON, METAL, Enum.PartType.Cylinder)
	piece(part, "Post", Vector3.new(4 * k, 0.26 * k, 0.26 * k), foot * CFrame.new(0, 2 * k, 0) * UP, IRON, METAL, Enum.PartType.Cylinder)
	piece(part, "Collar", Vector3.new(0.3, 0.9, 0.9) * k, foot * CFrame.new(0, 4 * k, 0) * UP, BRASS, METAL, Enum.PartType.Cylinder)
	for i = 0, 3 do
		local a = math.rad(i * 90 + 45)
		piece(part, "Bar", Vector3.new(0.09, 1.1, 0.09) * k, foot * CFrame.new(math.cos(a) * 0.42 * k, 4.65 * k, math.sin(a) * 0.42 * k), IRON, METAL)
	end
	piece(part, "Cap", Vector3.new(0.28, 1.15, 1.15) * k, foot * CFrame.new(0, 5.3 * k, 0) * UP, IRON, METAL, Enum.PartType.Cylinder)
	piece(part, "Knob", Vector3.new(0.34, 0.34, 0.34) * k, foot * CFrame.new(0, 5.6 * k, 0), BRASS, METAL, Enum.PartType.Ball)
	local flame = piece(part, "Flame", Vector3.new(0.62, 0.62, 0.62) * k, foot * CFrame.new(0, 4.65 * k, 0),
		color:Lerp(Color3.new(1, 1, 1), 0.35), NEON, Enum.PartType.Ball)

	local light = Instance.new("PointLight")
	light.Color = color
	light.Shadows = false
	light.Range = math.min(radius * 2, 40)
	light.Brightness = 0
	light.Parent = flame

	-- how far it reaches: dashes on the ground, and a faint pool of light inside
	local ring = {}
	local n = low and 16 or 28
	local long = 2 * math.pi * radius / n * 0.62
	for i = 1, n do
		local a = i / n * 2 * math.pi
		local dash = piece(part, "Ring", Vector3.new(0.34, 0.07, long), foot * CFrame.Angles(0, a, 0) * CFrame.new(radius, 0.1, 0), color, NEON)
		dash.Transparency = 0.25
		ring[i] = dash
	end
	piece(part, "Pool", Vector3.new(0.05, radius * 2, radius * 2), foot * CFrame.new(0, 0.06, 0) * UP, color,
		Enum.Material.SmoothPlastic, Enum.PartType.Cylinder).Transparency = 0.9

	shown[part] = { light = light, flame = flame, ring = ring, bright = great and 3.2 or 2.4, born = os.clock(),
		seed = math.random() * 100, low = low }
end

-- a breath of smoke where it stood
local function gone(part: Instance)
	local look = shown[part]
	shown[part] = nil
	if not look or look.low or not part:IsA("BasePart") then return end
	local holder = Instance.new("Part")
	holder.Transparency = 1
	holder.Size = Vector3.new(0.5, 0.5, 0.5)
	holder.CFrame = part.CFrame * CFrame.new(0, 4.6, 0)
	holder.Anchored, holder.CanCollide, holder.CanQuery, holder.CanTouch = true, false, false, false
	local pe = Instance.new("ParticleEmitter")
	pe.Texture = TEX_SMOKE
	pe.Color = ColorSequence.new(Color3.fromRGB(150, 146, 150))
	pe.Size = NumberSequence.new(0.6, 2.4)
	pe.Transparency = NumberSequence.new(0.4, 1)
	pe.Lifetime = NumberRange.new(0.7, 1.3)
	pe.Speed = NumberRange.new(1.5, 3)
	pe.Rate = 0
	FxKit.dress(pe)
	pe.Parent = holder
	holder.Parent = workspace
	pe:Emit(8)
	Debris:AddItem(holder, 1.6)
end

function LampEffects:Init()
	local function added(part: Instance)
		if not part:IsA("BasePart") or not part:IsDescendantOf(workspace) then return end
		local ok, err = pcall(build, part)
		if not ok then warn("[LampEffects] " .. tostring(err)) return end
		-- the ring opens out from the post
		for _, dash in shown[part].ring do
			local cf = dash.CFrame
			dash.CFrame = part.CFrame * CFrame.new(0, 0.1, 0) * cf.Rotation
			TweenService:Create(dash, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { CFrame = cf }):Play()
		end
	end
	CollectionService:GetInstanceAddedSignal("PlantedLamp"):Connect(added)
	CollectionService:GetInstanceRemovedSignal("PlantedLamp"):Connect(gone)
	for _, part in CollectionService:GetTagged("PlantedLamp") do task.spawn(added, part) end

	local nextT = 0
	RunService.Heartbeat:Connect(function()
		if next(shown) == nil then return end
		local now = os.clock()
		if now < nextT then return end
		nextT = now + 1 / 15
		for part, l in shown do
			local want = l.bright * math.min(1, (now - l.born) / 0.3)
			want *= 0.92 + 0.1 * math.noise(now * 2.2, l.seed)
			local dim = false
			-- about to go out: it gutters, and the ring blinks
			if part:GetAttribute("Low") then
				dim = math.floor(now * 5) % 2 == 0
				if dim then want *= 0.45 end
			end
			l.light.Brightness = want
			for _, dash in l.ring do dash.Transparency = dim and 0.75 or 0.25 end
		end
	end)
end

return LampEffects
