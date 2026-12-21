--!strict
-- ProjectileController (client)
-- Draws every projectile the server announces (ProjectileService). The server
-- owns flight and hits; this only shows them. Each shot starts where the
-- server says it is now (server clock), flies on RenderStepped, and is
-- dropped with an impact when ProjectileEnd arrives.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")

local Net = require(ReplicatedStorage.Shared.Net)

local ProjectileController = {}

type Live = { model: Instance, origin: Vector3, dir: Vector3, speed: number, range: number,
	t0: number, spin: number, light: PointLight?, style: string, color: Color3,
	homing: number?, target: Model?, pos: Vector3?, flown: number? }
local live: { [number]: Live } = {}
local folder: Folder

local MAX_LIGHTS = 14
local lights = 0

local function template(name: string): BasePart?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local f = assets and assets:FindFirstChild("Projectiles")
	local t = f and f:FindFirstChild(name)
	return (t and t:IsA("BasePart")) and t or nil
end

local function bare(p: BasePart)
	p.Anchored = true; p.CanCollide = false; p.CanQuery = false; p.CanTouch = false; p.CastShadow = false
end

local function ball(size: number, color: Color3, material: Enum.Material, transparency: number?): Part
	local p = Instance.new("Part")
	p.Shape = Enum.PartType.Ball
	p.Size = Vector3.one * size
	p.Color = color
	p.Material = material
	p.Transparency = transparency or 0
	bare(p)
	return p
end

-- a trail between two attachments `len` apart along the shot's back axis
local function trail(host: BasePart, color: Color3, width: number, life: number, len: number?)
	local a0 = Instance.new("Attachment"); a0.Position = Vector3.new(0, width / 2, 0); a0.Parent = host
	local a1 = Instance.new("Attachment"); a1.Position = Vector3.new(0, -width / 2, 0); a1.Parent = host
	local tr = Instance.new("Trail")
	tr.Attachment0 = a0; tr.Attachment1 = a1
	tr.Color = ColorSequence.new(color)
	tr.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.15), NumberSequenceKeypoint.new(1, 1) })
	tr.WidthScale = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0) })
	tr.Lifetime = life
	tr.LightEmission = 1
	tr.FaceCamera = true
	tr.Parent = host
	return tr
end

local function glow(host: BasePart, color: Color3, brightness: number, range: number): PointLight?
	if lights >= MAX_LIGHTS then return nil end
	lights += 1
	local l = Instance.new("PointLight")
	l.Color = color; l.Brightness = brightness; l.Range = range; l.Shadows = false
	l.Parent = host
	return l
end

local function sparks(host: BasePart, color: Color3, rate: number, size: number)
	local e = Instance.new("ParticleEmitter")
	e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	e.Color = ColorSequence.new(color)
	e.LightEmission = 1
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, size), NumberSequenceKeypoint.new(1, 0) })
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(1, 1) })
	e.Lifetime = NumberRange.new(0.25, 0.45)
	e.Rate = rate
	e.Speed = NumberRange.new(0.5, 2)
	e.SpreadAngle = Vector2.new(180, 180)
	e.LockedToPart = false
	e.Parent = host
	return e
end

-- build the look for a style; the returned part is moved, the rest welded-free
-- (everything is parented to it and positioned by its CFrame each frame)
local function build(style: string, color: Color3, size: number?): (BasePart, number)
	local scale = size or 1
	if style == "arrow" or style == "bolt" then
		-- an invisible carrier flies point-first along -Z; the mesh rides on it,
		-- turned so its own tip (TipDir, measured from its vertices) faces -Z
		local len = style == "bolt" and 2.3 or 3.2
		local root = Instance.new("Part")
		root.Size = Vector3.new(0.2, 0.2, len)
		root.Transparency = 1
		bare(root)
		local t = template("Arrow")
		if t then
			local mesh = t:Clone()
			local tip = (t:GetAttribute("TipDir") :: Vector3?) or Vector3.new(0, 0, -1)
			mesh.Size *= len / ((t:GetAttribute("Length") :: number?) or 1.6)
			if style == "bolt" then mesh.Size *= Vector3.new(1.25, 1.25, 1.25) end
			local fwd = Vector3.new(0, 0, -1)
			local axis = tip:Cross(fwd)
			local rot = axis.Magnitude > 1e-4 and CFrame.fromAxisAngle(axis.Unit, math.acos(math.clamp(tip:Dot(fwd), -1, 1)))
				or CFrame.identity
			mesh:SetAttribute("Offset", rot)
			bare(mesh)
			mesh.Parent = root
		else
			root.Transparency = 0
			root.Size = Vector3.new(0.16, 0.16, len)
			root.Color = Color3.fromRGB(120, 86, 52); root.Material = Enum.Material.Wood
		end
		trail(root, color:Lerp(Color3.new(1, 1, 1), 0.5), 0.35, 0.18)
		return root, 0
	elseif style == "bullet" then
		local p = Instance.new("Part")
		p.Size = Vector3.new(0.22, 0.22, 2.6)
		p.Color = Color3.fromRGB(255, 236, 180); p.Material = Enum.Material.Neon
		bare(p)
		trail(p, Color3.fromRGB(255, 210, 120), 0.25, 0.08)
		return p, 0
	elseif style == "cannon" then
		local p = ball(1.2 * scale, Color3.fromRGB(40, 38, 36), Enum.Material.Metal)
		local smoke = Instance.new("ParticleEmitter")
		smoke.Texture = "rbxasset://textures/particles/smoke_main.dds"
		smoke.Color = ColorSequence.new(Color3.fromRGB(90, 85, 80))
		smoke.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 1.8) })
		smoke.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.4), NumberSequenceKeypoint.new(1, 1) })
		smoke.Lifetime = NumberRange.new(0.4, 0.7); smoke.Rate = 40; smoke.Speed = NumberRange.new(0, 0.5)
		smoke.Parent = p
		trail(p, Color3.fromRGB(255, 150, 60), 0.6, 0.12)
		return p, 0
	elseif style == "disc" then
		local p = Instance.new("Part")
		p.Shape = Enum.PartType.Cylinder
		p.Size = Vector3.new(0.18, 2.4 * scale, 2.4 * scale)
		p.Color = color; p.Material = Enum.Material.Metal
		bare(p)
		local edge = Instance.new("Part")
		edge.Shape = Enum.PartType.Cylinder
		edge.Size = Vector3.new(0.1, 2.7 * scale, 2.7 * scale)
		edge.Color = color:Lerp(Color3.new(1, 1, 1), 0.4); edge.Material = Enum.Material.Neon; edge.Transparency = 0.45
		bare(edge)
		edge.Parent = p
		trail(p, color, 1.6 * scale, 0.12)
		return p, 22
	elseif style == "enemy" then
		local core = ball(0.7 * scale, Color3.fromRGB(25, 12, 20), Enum.Material.SmoothPlastic)
		local halo = ball(1.4 * scale, color, Enum.Material.Neon, 0.35)
		halo.Parent = core
		trail(core, color, 0.9 * scale, 0.22)
		sparks(core, color, 18, 0.35)
		return core, 0
	end
	-- orb: bright core, soft halo, sparks and a tail
	local core = ball(0.75 * scale, color:Lerp(Color3.new(1, 1, 1), 0.55), Enum.Material.Neon)
	local halo = ball(1.5 * scale, color, Enum.Material.Neon, 0.6)
	halo.Parent = core
	trail(core, color, 1 * scale, 0.25)
	sparks(core, color, 24, 0.4)
	return core, 0
end

local function impact(at: Vector3, color: Color3, style: string)
	local flash = ball(style == "cannon" and 3 or 1.6, color:Lerp(Color3.new(1, 1, 1), 0.3), Enum.Material.Neon, 0.2)
	flash.CFrame = CFrame.new(at)
	flash.Parent = folder
	local grow = style == "cannon" and 6 or 3.2
	game:GetService("TweenService"):Create(flash, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Size = Vector3.one * grow, Transparency = 1 }):Play()
	local e = sparks(flash, color, 0, style == "cannon" and 0.7 or 0.45)
	e.Speed = NumberRange.new(6, 14)
	e:Emit(style == "cannon" and 22 or 10)
	Debris:AddItem(flash, 0.6)
end

local function drop(id: number, at: Vector3?, hit: boolean)
	local s = live[id]
	if not s then return end
	live[id] = nil
	if s.light then lights -= 1 end
	if hit and at then impact(at, s.color, s.style) end
	local m = s.model
	-- let the trail fade instead of vanishing
	for _, d in m:GetDescendants() do
		if d:IsA("ParticleEmitter") then d.Enabled = false end
	end
	if m:IsA("BasePart") then
		m.Transparency = 1
		for _, d in m:GetDescendants() do if d:IsA("BasePart") then d.Transparency = 1 end end
		if at then m.CFrame = CFrame.new(at) * (m.CFrame - m.CFrame.Position) end
	end
	Debris:AddItem(m, 0.4)
end

function ProjectileController:Init()
	folder = Instance.new("Folder")
	folder.Name = "ClientProjectiles"
	folder.Parent = workspace

	Net:Get(Net.Names.Projectile).OnClientEvent:Connect(function(d)
		local color = d.color or Color3.fromRGB(255, 230, 140)
		local body, spin = build(d.style or "orb", color, d.size)
		if d.style == "orb" or d.style == "enemy" or d.style == "cannon" then
			local l = glow(body, color, d.hostile and 1.6 or 1.2, 10)
			live[d.id] = { model = body, origin = d.origin, dir = d.dir, speed = d.speed, range = d.range,
				t0 = d.t0 or workspace:GetServerTimeNow(), spin = spin, light = l, style = d.style, color = color }
		else
			live[d.id] = { model = body, origin = d.origin, dir = d.dir, speed = d.speed, range = d.range,
				t0 = d.t0 or workspace:GetServerTimeNow(), spin = spin, light = nil, style = d.style, color = color }
		end
		if d.homing then
			local s = live[d.id]
			s.homing, s.target, s.pos, s.flown = d.homing, d.target, d.origin, 0
		end
		body.CFrame = CFrame.lookAt(d.origin, d.origin + d.dir)
		body.Parent = folder
	end)
	Net:Get(Net.Names.ProjectileEnd).OnClientEvent:Connect(function(d)
		drop(d.id, d.pos, d.hit)
	end)

	RunService.RenderStepped:Connect(function()
		local now = workspace:GetServerTimeNow()
		for id, s in live do
			local t = math.max(0, now - s.t0)
			local dist = s.speed * t
			if dist > s.range + s.speed * 0.6 then -- the end message never came
				drop(id, nil, false)
				continue
			end
			local pos
			if s.homing then
				-- seeking bolt: fly step by step, bending toward the target like the server does
				local step = math.max(0, math.min(dist, s.range) - (s.flown :: number))
				local tg = s.target
				if tg and tg.Parent and tg.PrimaryPart and not tg:GetAttribute("Dead") then
					local to = tg.PrimaryPart.Position - (s.pos :: Vector3)
					to = Vector3.new(to.X, 0, to.Z)
					if to.Magnitude > 0.5 then
						local want = to.Unit
						local ang = math.acos(math.clamp(s.dir:Dot(want), -1, 1))
						local turn = s.homing * (step / s.speed)
						s.dir = ang <= turn and want or s.dir:Lerp(want, turn / ang).Unit
					end
				end
				s.pos = (s.pos :: Vector3) + s.dir * step
				s.flown = (s.flown :: number) + step
				pos = s.pos
			else
				pos = s.origin + s.dir * math.min(dist, s.range)
			end
			local cf = CFrame.lookAt(pos, pos + s.dir)
			if s.spin ~= 0 then
				cf = CFrame.new(pos) * CFrame.Angles(0, t * s.spin, 0) * CFrame.Angles(0, 0, math.rad(90))
			end
			(s.model :: BasePart).CFrame = cf
			for _, c in (s.model :: Instance):GetChildren() do
				if c:IsA("BasePart") then c.CFrame = cf * ((c:GetAttribute("Offset") :: CFrame?) or CFrame.identity) end
			end
		end
	end)
end

return ProjectileController
