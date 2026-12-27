--!strict
-- ProjectileController (client)
-- Draws every projectile the server announces (ProjectileService). The server
-- owns flight and hits; this only shows them. Each shot starts where the
-- server says it is now (server clock), flies on RenderStepped, and is
-- dropped with an impact when ProjectileEnd arrives.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Net = require(ReplicatedStorage.Shared.Net)
local Perf = require(script.Parent.PerfController)
local FxKit = require(script.Parent.FxKit)
local Tex = FxKit.Tex

local ProjectileController = {}

-- a drawn shot: the part that flies, the parts that ride on it (each at its
-- offset), and what has to be put back when it's used again
type Body = { model: BasePart, spin: number, key: string, parts: { BasePart }, offsets: { CFrame },
	shown: { number }, emitters: { ParticleEmitter }, trails: { Trail } }
local LIFT_OVER = 16 -- studs over which a high shot comes down
type Live = { lift: number?, body: Body, model: BasePart, rot: CFrame, origin: Vector3, dir: Vector3, speed: number, range: number,
	t0: number, spin: number, light: PointLight?, style: string, color: Color3,
	homing: number?, target: Model?, pos: Vector3?, flown: number? }
local live: { [number]: Live } = {}
local folder: Folder

-- finished shots and impacts wait here, out of the world, for the next of the
-- same look: multishot fires dozens a second
local MAX_SPARE = 72
local spare: { [string]: { any } } = {}
local spareCount = 0

local function take(key: string): any
	local list = spare[key]
	local item = list and table.remove(list)
	if item then
		spareCount -= 1
		if #list == 0 then spare[key] = nil end
	end
	return item
end

local function park(key: string, item: any)
	item.model.Parent = nil
	if spareCount >= MAX_SPARE then
		-- full: a look no longer in use makes room
		for k in spare do
			if k ~= key then
				local old = take(k)
				if old then old.model:Destroy() end
				break
			end
		end
		if spareCount >= MAX_SPARE then item.model:Destroy() return end
	end
	local list = spare[key]
	if not list then list = {}; spare[key] = list end
	table.insert(list, item)
	spareCount += 1
end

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
	width *= 1.7 -- (the streak is thin at its edges)
	local a0 = Instance.new("Attachment"); a0.Position = Vector3.new(0, width / 2, 0); a0.Parent = host
	local a1 = Instance.new("Attachment"); a1.Position = Vector3.new(0, -width / 2, 0); a1.Parent = host
	local tr = Instance.new("Trail")
	tr.Attachment0 = a0; tr.Attachment1 = a1
	tr.Texture, tr.TextureMode = Tex.streak, Enum.TextureMode.Stretch
	tr.LightInfluence, tr.Brightness = 0, 1.6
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
	if lights >= MAX_LIGHTS or Perf.low() then return nil end
	lights += 1
	local l = Instance.new("PointLight")
	l.Color = color; l.Brightness = brightness; l.Range = range; l.Shadows = false
	l.Parent = host
	return l
end

local function sparks(host: BasePart, color: Color3, rate: number, size: number)
	local e = Instance.new("ParticleEmitter")
	e.Texture = Tex.glow
	e.LightInfluence = 0
	e.Color = ColorSequence.new(color)
	e.LightEmission = 1
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, size), NumberSequenceKeypoint.new(1, 0) })
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(1, 1) })
	e.Lifetime = NumberRange.new(0.25, 0.45)
	e.Rate = Perf.low() and rate * 0.5 or rate
	e.Speed = NumberRange.new(0.5, 2)
	e.SpreadAngle = Vector2.new(180, 180)
	e.LockedToPart = false
	e.Parent = host
	return e
end

local function ramp(a: number, b: number): NumberSequence
	return NumberSequence.new({ NumberSequenceKeypoint.new(0, a), NumberSequenceKeypoint.new(1, b) })
end
local function warm(c: Color3): boolean
	return c.R > 0.8 and c.R > c.B * 1.6 and c.G < 0.75
end

-- what burns round a bolt: a steady light, and fire or coloured vapour left
-- behind. The light keeps its rate on weak devices, or shots would blink
local function burning(host: BasePart, color: Color3, scale: number, dim: number)
	local light = Instance.new("ParticleEmitter")
	light.Texture, light.Color = Tex.glow, ColorSequence.new(color)
	light.LightEmission, light.LightInfluence, light.Brightness = 1, 0, 1.6
	light.Size, light.Transparency = ramp(3 * scale, 3 * scale), ramp(0.1, 0.6)
	light.Lifetime, light.Rate, light.Speed = NumberRange.new(0.16), 18, NumberRange.new(0)
	light.LockedToPart = true
	light.Parent = host
	local fire = warm(color)
	local v = Instance.new("ParticleEmitter")
	v.Texture = fire and Tex.flame or Tex.smoke
	if not fire then v.Color = ColorSequence.new(color:Lerp(Color3.new(1, 1, 1), 0.25), color:Lerp(Color3.new(), dim)) end
	v.LightEmission, v.LightInfluence, v.Brightness = fire and 0.6 or 0.45, 0, 1.5
	v.Size, v.Transparency = ramp(1.3 * scale, 0.4 * scale), ramp(0.05, 0.8)
	v.Lifetime, v.Rate, v.Speed = NumberRange.new(0.18, 0.3), Perf.low() and 14 or 32, NumberRange.new(0, 0.8)
	v.SpreadAngle = Vector2.new(180, 180)
	FxKit.dress(v)
	v.Parent = host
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
		smoke.Texture = Tex.smoke
		smoke.Color = ColorSequence.new(Color3.fromRGB(90, 85, 80))
		smoke.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 1.8) })
		smoke.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.4), NumberSequenceKeypoint.new(1, 1) })
		smoke.Lifetime = NumberRange.new(0.4, 0.7); smoke.Rate = Perf.low() and 20 or 40; smoke.Speed = NumberRange.new(0, 0.5)
		FxKit.dress(smoke)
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
	elseif style == "stone" then
		local p = FxKit.shape("Rock", Vector3.new(1.25, 1, 1.15) * scale, { Color = color, Material = Enum.Material.Slate, MaterialVariant = "" })
			or ball(1.1 * scale, color, Enum.Material.Slate)
		trail(p, color, 0.5, 0.12)
		return p, 0
	elseif style == "enemy" then
		local core = ball(0.7 * scale, Color3.fromRGB(25, 12, 20), Enum.Material.SmoothPlastic)
		burning(core, color, scale, 0.6)
		trail(core, color, 0.9 * scale, 0.22)
		return core, 0
	end
	-- orb: a bright core in its own fire or vapour, sparks and a tail; warm
	-- colours throw a little ball of lava
	local core: BasePart = warm(color) and FxKit.shape("LavaBall", 1 * scale) or ball(0.6 * scale, color:Lerp(Color3.new(1, 1, 1), 0.55), Enum.Material.Neon)
	burning(core, color, scale, 0.3)
	trail(core, color, 1 * scale, 0.25)
	sparks(core, color:Lerp(Color3.new(1, 1, 1), 0.3), 12, 0.35)
	return core, 0
end

-- a body for a shot, used again if one of the same look is free
local function bodyFor(style: string, color: Color3, size: number?): Body
	local key = `{style}|{color:ToHex()}|{size or 1}|{Perf.low() and "low" or "high"}`
	-- an arrow drawn before its mesh arrived is a plain stick: don't keep those
	if (style == "arrow" or style == "bolt") and not template("Arrow") then key ..= "|bare" end
	local old = take(key) :: Body?
	if old then
		for i, p in old.parts do p.Transparency = old.shown[i] end
		for _, e in old.emitters do e.Enabled = true end
		return old
	end
	local model, spin = build(style, color, size)
	local body: Body = { model = model, spin = spin, key = key, parts = { model }, offsets = { CFrame.identity },
		shown = { model.Transparency }, emitters = {}, trails = {} }
	for _, c in model:GetChildren() do
		if c:IsA("BasePart") then
			table.insert(body.parts, c)
			table.insert(body.offsets, (c:GetAttribute("Offset") :: CFrame?) or CFrame.identity)
			table.insert(body.shown, c.Transparency)
		elseif c:IsA("ParticleEmitter") then
			table.insert(body.emitters, c)
		elseif c:IsA("Trail") then
			table.insert(body.trails, c)
		end
	end
	return body
end

local function impact(at: Vector3, color: Color3, style: string)
	local cannon = style == "cannon"
	local key = `hit|{color:ToHex()}|{cannon and "cannon" or ""}`
	local item = take(key)
	if not item then
		local flash = ball(1, color, Enum.Material.SmoothPlastic, 1)
		local puff = Instance.new("ParticleEmitter")
		local fire = cannon or warm(color)
		puff.Texture = fire and Tex.fireball or Tex.smoke
		if not fire then puff.Color = ColorSequence.new(color:Lerp(Color3.new(1, 1, 1), 0.35), color:Lerp(Color3.new(), 0.3)) end
		puff.LightEmission, puff.LightInfluence, puff.Brightness = 0.35, 0, 1.5
		local big = cannon and 5 or 2
		puff.Size, puff.Transparency = ramp(big * 0.6, big * 1.2), ramp(0.05, 0.8)
		puff.Lifetime, puff.Speed, puff.Rate = NumberRange.new(0.25, 0.4), NumberRange.new(1, 4), 0
		puff.SpreadAngle, puff.Rotation = Vector2.new(180, 180), NumberRange.new(0, 360)
		FxKit.dress(puff)
		puff.Parent = flash
		local light = Instance.new("ParticleEmitter")
		light.Texture, light.Color, light.LightEmission, light.LightInfluence, light.Brightness = Tex.glow, ColorSequence.new(color:Lerp(Color3.new(1, 1, 1), 0.3)), 1, 0, 1.6
		light.Size, light.Transparency = ramp(big * 1.6, big * 0.4), ramp(0, 1)
		light.Lifetime, light.Speed, light.Rate = NumberRange.new(0.16), NumberRange.new(0), 0
		light.Parent = flash
		local e = sparks(flash, color, 0, cannon and 0.7 or 0.45)
		e.Speed = NumberRange.new(6, 14)
		item = { model = flash, e = e, puff = puff, light = light }
	end
	local flash: BasePart = item.model
	flash.CFrame = CFrame.new(at)
	flash.Parent = folder
	item.light:Emit(1)
	item.puff:Emit(cannon and 5 or Perf.low() and 1 or 2)
	local count = cannon and 22 or 10
	item.e:Emit(Perf.low() and count // 2 or count)
	task.delay(0.6, function()
		park(key, item)
	end)
end

local function drop(id: number, at: Vector3?, hit: boolean)
	local s = live[id]
	if not s then return end
	live[id] = nil
	if s.light then lights -= 1 end
	if hit and at then impact(at, s.color, s.style) end
	local m = s.model
	-- let the trail fade instead of vanishing
	for _, e in s.body.emitters do e.Enabled = false end
	for _, p in s.body.parts do p.Transparency = 1 end
	if at then m.CFrame = CFrame.new(at) * m.CFrame.Rotation end
	task.delay(0.4, function()
		if s.light then s.light:Destroy() end
		park(s.body.key, s.body)
	end)
end

-- every part in flight, moved in one call a frame
local moving: { BasePart } = {}
local places: { CFrame } = {}
local ON_EDGE = CFrame.Angles(0, 0, math.rad(90))

function ProjectileController:Init()
	folder = Instance.new("Folder")
	folder.Name = "ClientProjectiles"
	folder.Parent = workspace

	Net:Get(Net.Names.Projectile).OnClientEvent:Connect(function(d)
		local color = d.color or Color3.fromRGB(255, 230, 140)
		local body = bodyFor(d.style or "orb", color, d.size)
		local model = body.model
		local l: PointLight? = nil
		if d.style == "orb" or d.style == "enemy" or d.style == "cannon" then
			l = glow(model, color, d.hostile and 1.6 or 1.2, 10)
		end
		local look = CFrame.lookAt(d.origin, d.origin + d.dir)
		live[d.id] = { body = body, model = model, rot = look.Rotation, origin = d.origin, dir = d.dir, speed = d.speed, range = d.range,
			lift = d.lift, t0 = d.t0 or workspace:GetServerTimeNow(), spin = body.spin, light = l, style = d.style, color = color }
		if d.homing then
			local s = live[d.id]
			s.homing, s.target, s.pos, s.flown = d.homing, d.target, d.origin, 0
		end
		-- the riders too, or they'd show for a moment where the last shot ended
		for i, p in body.parts do p.CFrame = look * body.offsets[i] end
		model.Parent = folder
		-- nothing left over from the last flight
		for _, tr in body.trails do tr:Clear() end
	end)
	Net:Get(Net.Names.ProjectileEnd).OnClientEvent:Connect(function(d)
		drop(d.id, d.pos, d.hit)
	end)

	RunService.RenderStepped:Connect(function()
		if next(live) == nil then return end
		table.clear(moving)
		table.clear(places)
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
						s.rot = CFrame.lookAt(Vector3.zero, s.dir)
					end
				end
				s.pos = (s.pos :: Vector3) + s.dir * step
				s.flown = (s.flown :: number) + step
				pos = s.pos
			else
				pos = s.origin + s.dir * math.min(dist, s.range)
				-- out of a tall foe's hand, and down to where it really flies
				if s.lift and dist < LIFT_OVER then pos += Vector3.new(0, s.lift * (1 - dist / LIFT_OVER) ^ 2, 0) end
			end
			local cf = s.rot + pos
			if s.spin ~= 0 then
				cf = CFrame.new(pos) * CFrame.Angles(0, t * s.spin, 0) * ON_EDGE
			end
			local offsets = s.body.offsets
			for i, p in s.body.parts do
				table.insert(moving, p)
				table.insert(places, cf * offsets[i])
			end
		end
		if #moving > 0 then workspace:BulkMoveTo(moving, places, Enum.BulkMoveMode.FireCFrameChanged) end
	end)
end

return ProjectileController
