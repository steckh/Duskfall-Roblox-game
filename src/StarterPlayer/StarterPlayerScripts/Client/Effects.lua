--!strict
-- Effects
-- Spawns short-lived cosmetic visuals for attacks and abilities. These are purely
-- client-side eye-candy driven by the PlayEffect remote (FireAllClients), so they
-- never affect gameplay. Swap in your own VFX/meshes here freely.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")
local Debris = game:GetService("Debris")
local RunService = game:GetService("RunService")

local Effects = {}
local Perf = require(script.Parent.PerfController)
local FAR_FX = 260 -- effects further than this from the camera aren't drawn

-- Everything that moves by hand shares one RenderStepped connection, open only
-- while something is moving. A job runs each frame until it returns false.
local jobs: { () -> any } = {}
local jobConn: RBXScriptConnection? = nil
local function runJobs()
	local i = 1
	while i <= #jobs do
		local ok, res = pcall(jobs[i])
		if not ok then warn("[Effects] " .. tostring(res)) end
		if not ok or res == false then
			-- the last job takes its place
			jobs[i] = jobs[#jobs]
			jobs[#jobs] = nil
		else
			i += 1
		end
	end
	if #jobs == 0 and jobConn then
		jobConn:Disconnect()
		jobConn = nil
	end
end
local function onFrame(job: () -> any)
	table.insert(jobs, job)
	if not jobConn then jobConn = RunService.RenderStepped:Connect(runJobs) end
end

-- Parts that end in expandFade or recycle go back here for the next effect.
-- They wait unseen, far above the world. Parts given to Debris never do.
local POOL_MAX = 96
local PARKED = CFrame.new(0, 6000, 0)
local PART_COLOR = Color3.fromRGB(163, 162, 165)
local PART_SIZE = Vector3.new(4, 1, 2)
local pool: { Part } = {}

local function quickPart(props): BasePart
	local p = table.remove(pool)
	while p and not p.Parent do p = table.remove(pool) end
	if p then
		-- forget the last effect: every property an effect may set
		p.Shape = props.Shape or Enum.PartType.Block
		p.Size = props.Size or PART_SIZE
		p.CFrame = CFrame.identity
		p.Color = PART_COLOR
		p.Transparency = 0
		p.CastShadow = true
	else
		p = Instance.new("Part")
	end
	local part = p :: Part
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Material = Enum.Material.Neon
	for k, v in props do
		(part :: any)[k] = v
	end
	if part.CastShadow and Perf.low() then part.CastShadow = false end
	if not part.Parent then part.Parent = Workspace end
	return part
end

-- after `time`, the part is free for another effect. The caller must let go
-- of it by then; `tween` is stopped so it can't move the part's next life.
local function recycle(part: BasePart, time: number, tween: Tween?)
	task.delay(time, function()
		if tween then tween:Cancel() end
		if not part.Parent then return end
		if #pool >= POOL_MAX then part:Destroy() return end
		part:ClearAllChildren()
		part.Transparency = 1
		part.CFrame = PARKED
		table.insert(pool, part :: Part)
	end)
end

local function expandFade(part: BasePart, targetSize: Vector3, time: number)
	local tween = TweenService:Create(part, TweenInfo.new(time, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = targetSize, Transparency = 1,
	})
	tween:Play()
	recycle(part, time + 0.1, tween)
end

local ctx
local function swing(d)
	-- the attacker's own client already animated this swing; everyone else
	-- plays it on that player's character (EquipmentController)
	local Players = game:GetService("Players")
	if not d.userId or d.userId == Players.LocalPlayer.UserId then return end
	local plr = Players:GetPlayerByUserId(d.userId)
	if plr and plr.Character and ctx and ctx.playSwingFor then
		ctx.playSwingFor(plr.Character)
	end
end

local function roll(d)
	-- the roller's own client already played it
	local Players = game:GetService("Players")
	if not d.userId or d.userId == Players.LocalPlayer.UserId then return end
	local plr = Players:GetPlayerByUserId(d.userId)
	if plr and plr.Character and ctx and ctx.playRollFor then
		ctx.playRollFor(plr.Character)
	end
end

local Players = game:GetService("Players")
-- a short camera shake, stronger the closer the player is
local function shake(at: Vector3, strength: number, radius: number)
	local cam = Workspace.CurrentCamera
	local char = Players.LocalPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not cam or not root then return end
	if Players.LocalPlayer:GetAttribute("OptShake") == false then return end
	local k = math.clamp(1 - (root.Position - at).Magnitude / (radius * 2.5), 0, 1) * strength
	if k <= 0 then return end
	local t0 = os.clock()
	onFrame(function(): any
		local a = (os.clock() - t0) / 0.4
		if a >= 1 then return false end
		local amp = k * (1 - a)
		cam.CFrame = cam.CFrame * CFrame.Angles(
			math.rad((math.random() - 0.5) * 2.4 * amp), math.rad((math.random() - 0.5) * 2.4 * amp), 0)
		return nil
	end)
end

-- ===== class abilities =====================================================
-- Each ability plays a whole-body move on the caster (EquipmentController) and
-- draws its effect in the caster's class colour.
local PlayersS = game:GetService("Players")

local TEX_SPARK = "rbxasset://textures/particles/sparkles_main.dds"
local TEX_FIRE = "rbxasset://textures/particles/fire_main.dds"
local TEX_SMOKE = "rbxasset://textures/particles/smoke_main.dds"

local function casterOf(d): (Model?, BasePart?)
	local plr = d.userId and PlayersS:GetPlayerByUserId(d.userId)
	local char = plr and plr.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	return char, root
end

-- the class colour, lifted if it's too dark to glow
local function tintOf(d, fallback: Color3): Color3
	local c = d.color or fallback
	local lum = 0.3 * c.R + 0.59 * c.G + 0.11 * c.B
	if lum < 0.4 then c = c:Lerp(Color3.fromRGB(170, 130, 255), 0.55) end
	return c
end

-- a point in the world to hang particles or a light on: cheaper than a part
local function pointAt(at: Vector3): Attachment
	local a = Instance.new("Attachment")
	a.Name = "FxPoint"
	a.Parent = Workspace.Terrain
	a.WorldPosition = at
	return a
end

-- a one-shot particle burst from a hidden point
local function burst(at: Vector3, count: number, props)
	local anchor = pointAt(at)
	local pe = Instance.new("ParticleEmitter")
	pe.Rate = 0
	pe.LightInfluence = 0
	pe.Rotation = NumberRange.new(0, 360)
	pe.RotSpeed = NumberRange.new(-120, 120)
	pe.SpreadAngle = Vector2.new(180, 180)
	for k, v in props do (pe :: any)[k] = v end
	pe.Parent = anchor
	if Perf.low() then count = math.ceil(count * 0.5) end
	pe:Emit(count)
	Debris:AddItem(anchor, 2.5)
	return pe
end

local function flatRing(at: Vector3, size: number, color: Color3, transparency: number): BasePart
	return quickPart({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.18, size, size),
		CFrame = CFrame.new(at) * CFrame.Angles(0, 0, math.rad(90)),
		Color = color, Transparency = transparency, CastShadow = false })
end

local function flash(at: Vector3, color: Color3, range: number, time: number)
	if Perf.low() then return end -- dynamic lights are the costliest thing on phones
	local holder = pointAt(at)
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = range
	light.Brightness = 4
	light.Parent = holder
	TweenService:Create(light, TweenInfo.new(time), { Brightness = 0 }):Play()
	Debris:AddItem(holder, time + 0.1)
end

-- the heroes are left out of the ground checks; the list is re-read ten times a
-- second at most, as some effects ask for the ground every frame
local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Exclude
local groundListAt = -math.huge
local function groundBelow(at: Vector3): Vector3
	local now = os.clock()
	if now - groundListAt > 0.1 then
		groundListAt = now
		local chars = {}
		for _, p in PlayersS:GetPlayers() do if p.Character then table.insert(chars, p.Character) end end
		groundParams.FilterDescendantsInstances = chars
	end
	local hit = Workspace:Raycast(at + Vector3.new(0, 4, 0), Vector3.new(0, -30, 0), groundParams)
	return hit and hit.Position or (at - Vector3.new(0, 3, 0))
end

-- Whirlwind: two turns with the weapon out; a vortex of wind streaks widens
-- around the hero and the ground ring pulses with each of the two hits
local function whirlwind(d)
	local char, root = casterOf(d)
	if char and ctx and ctx.playAbilityFor then ctx.playAbilityFor(char, "Whirlwind") end
	local origin = root and root.Position or (d.cframe and d.cframe.Position)
	if not origin then return end
	local color = tintOf(d, Color3.fromRGB(210, 235, 255))
	local seq = ColorSequence.new(color, Color3.new(1, 1, 1))
	-- blade sweeps: two crescents chasing each other round the hero
	if root and ctx and ctx.spawnArc then
		task.delay(0.07, function()
			ctx.spawnArc(root, { from = 0, to = -720, tilt = 8 }, 0.55, seq, Color3.new(1, 1, 1))
			ctx.spawnArc(root, { from = 180, to = -540, tilt = -6 }, 0.55, seq, color)
		end)
	end
	-- wind streaks orbiting outward
	local streaks = {}
	local count = Perf.low() and 6 or 12
	for i = 1, count do
		local s = quickPart({ Size = Vector3.new(0.25, 0.25, 2.6 + (i % 3)), Color = i % 2 == 0 and color or Color3.new(1, 1, 1),
			Transparency = 0.35, CastShadow = false, Position = origin })
		streaks[i] = { part = s, a0 = i / count * math.pi * 2, h = -1.8 + (i % 4) * 1.1, r0 = 2.5 + (i % 3) * 0.6 }
	end
	local t0 = os.clock()
	onFrame(function(): any
		local a = (os.clock() - t0) / 0.75
		local center = root and root.Parent and root.Position or origin
		if a >= 1 then
			for _, s in streaks do recycle(s.part, 0) end
			return false
		end
		for _, s in streaks do
			local ang = s.a0 - a * math.pi * 5
			local r = s.r0 + a * 10
			local pos = center + Vector3.new(math.cos(ang) * r, s.h + a * 1.5, math.sin(ang) * r)
			-- each streak lies along its orbit
			local tangent = Vector3.new(-math.sin(ang), 0, math.cos(ang))
			s.part.CFrame = CFrame.lookAt(pos, pos - tangent)
			s.part.Transparency = 0.35 + 0.65 * a
		end
		return nil
	end)
	-- the two hits: a ground ring and kicked-up dust
	for pulse = 0, 1 do
		task.delay(0.1 + pulse * 0.28, function()
			local center = root and root.Parent and root.Position or origin
			local ground = groundBelow(center)
			local ring = flatRing(ground + Vector3.new(0, 0.15, 0), 4, color, 0.2)
			expandFade(ring, Vector3.new(0.18, 32, 32), 0.45)
			burst(ground + Vector3.new(0, 0.5, 0), 14, {
				Texture = TEX_SMOKE, Color = ColorSequence.new(Color3.fromRGB(150, 140, 130)),
				Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.5), NumberSequenceKeypoint.new(1, 4) }),
				Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.55), NumberSequenceKeypoint.new(1, 1) }),
				Lifetime = NumberRange.new(0.5, 0.8), Speed = NumberRange.new(14, 22),
				SpreadAngle = Vector2.new(5, 180), EmissionDirection = Enum.NormalId.Top, Acceleration = Vector3.new(0, 4, 0),
			})
			flash(center, color, 18, 0.3)
			if pulse == 1 then shake(center, 0.35, 16) end
		end)
	end
end

-- Meteor: the caster lifts a burning orb overhead and hurls it skyward; a rune
-- circle marks the spot, and the meteor falls onto it with a blast, debris
-- and a scorch mark
local function meteor(d)
	local cf = d.cframe
	if not cf then return end
	local char, root = casterOf(d)
	if char and ctx and ctx.playAbilityFor then ctx.playAbilityFor(char, "Meteor") end
	local fire = Color3.fromRGB(255, 140, 50)
	local color = fire:Lerp(tintOf(d, fire), 0.45)
	local ground = groundBelow(cf.Position)

	-- the rune circle: a ring, a filling disc and two turning squares
	local edge = flatRing(ground + Vector3.new(0, 0.12, 0), 28, color, 0.55)
	local hole = flatRing(ground + Vector3.new(0, 0.125, 0), 26.5, Color3.fromRGB(25, 15, 12), 0.35)
	local fill = flatRing(ground + Vector3.new(0, 0.14, 0), 1, color, 0.75)
	TweenService:Create(fill, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Size = Vector3.new(0.18, 27, 27) }):Play()
	-- two square outlines turning against each other: a star of glowing lines
	local glyphs = { hole }
	for i = 0, 1 do
		local center = CFrame.new(ground + Vector3.new(0, 0.17, 0)) * CFrame.Angles(0, math.rad(45 * i), 0)
		for side = 0, 3 do
			local off = CFrame.Angles(0, math.rad(90 * side), 0) * CFrame.new(0, 0, -9)
			local bar = quickPart({ Size = Vector3.new(18.5, 0.08, 0.35), Color = color, Transparency = 0.35, CastShadow = false,
				CFrame = center * off })
			table.insert(glyphs, bar)
			local turn = math.rad(i == 0 and 60 or -60)
			TweenService:Create(bar, TweenInfo.new(0.6, Enum.EasingStyle.Linear), {
				CFrame = center * CFrame.Angles(0, turn, 0) * off, Transparency = 0.1,
			}):Play()
		end
	end

	-- the orb in the caster's raised hands
	if root then
		local orb = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(0.4, 0.4, 0.4), Color = color,
			Transparency = 0.1, CastShadow = false, Position = root.Position + Vector3.new(0, 4.2, 0) })
		if not Perf.low() then
			local light = Instance.new("PointLight"); light.Color = color; light.Range = 14; light.Brightness = 3; light.Parent = orb
		end
		TweenService:Create(orb, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Size = Vector3.new(2.4, 2.4, 2.4) }):Play()
		-- whatever happens to the caster, the orb goes
		Debris:AddItem(orb, 1)
		local t0 = os.clock()
		onFrame(function(): any
			if not root.Parent or not orb.Parent then return false end
			local a = os.clock() - t0
			if a < 0.42 then
				orb.Position = root.Position + Vector3.new(0, 4.2 + math.sin(a * 30) * 0.08, 0)
				return nil
			else
				TweenService:Create(orb, TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
					Position = orb.Position + Vector3.new(0, 26, 0), Size = Vector3.new(0.8, 3.5, 0.8), Transparency = 1,
				}):Play()
				Debris:AddItem(orb, 0.25)
				return false
			end
		end)
	end

	-- the meteor: from high above, a little behind the target, falling in
	local dir = d.from and Vector3.new(cf.Position.X - d.from.X, 0, cf.Position.Z - d.from.Z) or Vector3.zero
	dir = dir.Magnitude > 0.1 and dir.Unit or Vector3.xAxis
	task.delay(0.3, function()
		local start = ground - dir * 22 + Vector3.new(0, 60, 0)
		local rock = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(4.5, 4.5, 4.5), Color = Color3.fromRGB(70, 40, 30),
			Material = Enum.Material.Basalt, Position = start, CastShadow = false })
		local core = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(5.6, 5.6, 5.6), Color = color,
			Transparency = 0.35, Position = start, CastShadow = false })
		local a0 = Instance.new("Attachment"); a0.Position = Vector3.new(0, 2, 0); a0.Parent = core
		local a1 = Instance.new("Attachment"); a1.Position = Vector3.new(0, -2, 0); a1.Parent = core
		local tr = Instance.new("Trail")
		tr.Attachment0 = a0; tr.Attachment1 = a1
		tr.Lifetime = 0.3; tr.LightEmission = 1; tr.LightInfluence = 0; tr.FaceCamera = true
		tr.Color = ColorSequence.new(Color3.new(1, 0.95, 0.8), color)
		tr.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(1, 1) })
		tr.WidthScale = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0.1) })
		tr.Parent = core
		local pe = Instance.new("ParticleEmitter")
		pe.Texture = TEX_FIRE
		pe.Color = ColorSequence.new(Color3.new(1, 0.9, 0.6), color)
		pe.LightEmission = 1; pe.LightInfluence = 0
		pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 3.5), NumberSequenceKeypoint.new(1, 0.5) })
		pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) })
		pe.Lifetime = NumberRange.new(0.25, 0.4); pe.Rate = Perf.low() and 60 or 120; pe.Speed = NumberRange.new(2, 5)
		pe.Parent = core
		local dest = ground + Vector3.new(0, 1.5, 0)
		for _, part in { rock, core } do
			TweenService:Create(part, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Position = dest }):Play()
		end
		task.delay(0.3, function()
			rock:Destroy(); core:Destroy()
			for _, g in glyphs do g:Destroy() end
			edge:Destroy(); fill:Destroy()
			-- the blast
			local ball = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(4, 4, 4), Color = Color3.fromRGB(255, 240, 200),
				Position = dest, Transparency = 0, CastShadow = false })
			expandFade(ball, Vector3.new(16, 16, 16), 0.25)
			local outer = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(8, 4, 8), Color = color,
				Position = dest, Transparency = 0.55, CastShadow = false })
			expandFade(outer, Vector3.new(32, 12, 32), 0.45)
			local ring = flatRing(ground + Vector3.new(0, 0.3, 0), 6, color, 0.1)
			expandFade(ring, Vector3.new(0.18, 44, 44), 0.5)
			flash(dest, color, 40, 0.6)
			burst(dest, 40, {
				Texture = TEX_SPARK, Color = ColorSequence.new(Color3.new(1, 0.95, 0.7), color), LightEmission = 1,
				Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 0) }),
				Lifetime = NumberRange.new(0.6, 1.2), Speed = NumberRange.new(25, 45), Acceleration = Vector3.new(0, -40, 0),
				SpreadAngle = Vector2.new(70, 70), EmissionDirection = Enum.NormalId.Top,
			})
			burst(dest, 18, {
				Texture = TEX_SMOKE, Color = ColorSequence.new(Color3.fromRGB(70, 60, 55)),
				Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 4), NumberSequenceKeypoint.new(1, 10) }),
				Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.4), NumberSequenceKeypoint.new(1, 1) }),
				Lifetime = NumberRange.new(1, 1.6), Speed = NumberRange.new(6, 14), Acceleration = Vector3.new(0, 5, 0),
			})
			-- rock chunks thrown out in arcs
			local chunks = Perf.low() and 5 or 9
			for i = 1, chunks do
				local ang = i / chunks * math.pi * 2 + math.random() * 0.4
				local out = Vector3.new(math.cos(ang), 0, math.sin(ang)) * (8 + math.random() * 6)
				local chunk = quickPart({ Size = Vector3.new(1, 0.8, 1.1) * (0.6 + math.random() * 0.7), Color = Color3.fromRGB(60, 48, 42),
					Material = Enum.Material.Slate, Position = dest, CastShadow = false })
				chunk.CFrame = chunk.CFrame * CFrame.Angles(math.random() * 6, math.random() * 6, 0)
				local peak = dest + out * 0.5 + Vector3.new(0, 5 + math.random() * 4, 0)
				TweenService:Create(chunk, TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Position = peak }):Play()
				task.delay(0.25, function()
					if not chunk.Parent then return end
					TweenService:Create(chunk, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
						Position = groundBelow(dest + out) + Vector3.new(0, 0.3, 0),
					}):Play()
					task.delay(0.9, function()
						if chunk.Parent then TweenService:Create(chunk, TweenInfo.new(0.5), { Transparency = 1 }):Play() end
					end)
				end)
				Debris:AddItem(chunk, 1.8)
			end
			-- the scorch mark, fading over a few seconds
			local scorch = flatRing(ground + Vector3.new(0, 0.08, 0), 18, Color3.fromRGB(20, 14, 12), 0.25)
			scorch.Material = Enum.Material.SmoothPlastic
			local embers = flatRing(ground + Vector3.new(0, 0.1, 0), 12, color, 0.6)
			TweenService:Create(embers, TweenInfo.new(1.5), { Transparency = 1 }):Play()
			TweenService:Create(scorch, TweenInfo.new(3.5, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Transparency = 1 }):Play()
			Debris:AddItem(embers, 1.6)
			Debris:AddItem(scorch, 3.6)
			shake(dest, 1, 18)
		end)
	end)
end

-- Dash: the hero lunges; a streak of light and a row of fading afterimages
-- mark the path, and a slash opens where they land
local function dash(d)
	local char, root = casterOf(d)
	if char and ctx and ctx.playAbilityFor then ctx.playAbilityFor(char, "Dash") end
	local from, to = d.from, d.to
	if not from and d.cframe then from = d.cframe.Position end
	if not from then return end
	to = to or from + (d.cframe and d.cframe.LookVector or Vector3.zAxis) * 28
	local color = tintOf(d, Color3.fromRGB(160, 120, 255))
	local path = to - from
	local len = path.Magnitude
	if len < 0.5 then return end
	local look = CFrame.lookAt(from, to)

	-- the streak
	local streak = quickPart({ Size = Vector3.new(1.4, 1.4, len), CFrame = look * CFrame.new(0, 0.3, -len / 2),
		Color = color, Transparency = 0.25, CastShadow = false })
	TweenService:Create(streak, TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.1, 0.1, len), Transparency = 1,
	}):Play()
	Debris:AddItem(streak, 0.45)
	local inner = quickPart({ Size = Vector3.new(0.5, 0.5, len), CFrame = look * CFrame.new(0, 0.3, -len / 2),
		Color = Color3.new(1, 1, 1), Transparency = 0.1, CastShadow = false })
	expandFade(inner, Vector3.new(0.05, 0.05, len), 0.25)

	-- afterimages: the hero's silhouette at points along the path
	if char and root then
		local rel = {}
		for _, p in char:GetChildren() do
			if p:IsA("BasePart") and p.Name ~= "HumanoidRootPart" and p.Transparency < 1 then
				table.insert(rel, { size = p.Size, off = root.CFrame:ToObjectSpace(p.CFrame) })
			end
		end
		local facing = CFrame.lookAt(Vector3.zero, Vector3.new(path.X, 0, path.Z))
		-- each is a whole body of parts: low devices draw every other one
		for i = 1, 4, Perf.low() and 2 or 1 do
			local at = from + path * (i / 5)
			local base = CFrame.new(at) * facing
			local parts = {}
			for _, r in rel do
				local g = quickPart({ Size = r.size * 1.04, CFrame = base * r.off, Color = color, Transparency = 0.35 + i * 0.1,
					Material = Enum.Material.Neon, CastShadow = false })
				table.insert(parts, g)
			end
			task.delay(0.04 * i, function()
				for _, g in parts do
					TweenService:Create(g, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Transparency = 1 }):Play()
					Debris:AddItem(g, 0.4)
				end
			end)
		end
	end

	-- puffs where they left and arrived, and a slash at the end
	for _, at in { from, to } do
		local ground = groundBelow(at)
		burst(ground + Vector3.new(0, 0.5, 0), 10, {
			Texture = TEX_SMOKE, Color = ColorSequence.new(Color3.fromRGB(140, 130, 120)),
			Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 3) }),
			Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 1) }),
			Lifetime = NumberRange.new(0.4, 0.6), Speed = NumberRange.new(8, 14),
		})
	end
	burst(to + Vector3.new(0, 1, 0), 18, {
		Texture = TEX_SPARK, Color = ColorSequence.new(Color3.new(1, 1, 1), color), LightEmission = 1,
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 0) }),
		Lifetime = NumberRange.new(0.3, 0.5), Speed = NumberRange.new(12, 20),
	})
	flash(to, color, 16, 0.3)
	if root and ctx and ctx.spawnArc then
		task.delay(0.1, function()
			ctx.spawnArc(root, { from = -80, to = 80, tilt = 12 }, 0.16, ColorSequence.new(color, Color3.new(1, 1, 1)), Color3.new(1, 1, 1))
		end)
	end
end

-- ===== the other seven class abilities =====================================
local function smokePuff(at: Vector3, count: number, color: Color3, size: number)
	burst(at, count, {
		Texture = TEX_SMOKE, Color = ColorSequence.new(color),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, size), NumberSequenceKeypoint.new(1, size * 2.6) }),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 1) }),
		Lifetime = NumberRange.new(0.45, 0.8), Speed = NumberRange.new(6, 12),
	})
end

local function sparks(at: Vector3, count: number, color: Color3, speed: number)
	burst(at, count, {
		Texture = TEX_SPARK, Color = ColorSequence.new(Color3.new(1, 1, 1), color), LightEmission = 1,
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 0) }),
		Lifetime = NumberRange.new(0.25, 0.5), Speed = NumberRange.new(speed * 0.6, speed),
	})
end

-- a ghost of the caster's body left at `at`, facing `look`
local function ghostAt(char: Model, root: BasePart, at: Vector3, look: Vector3, color: Color3, transparency: number, life: number)
	local facing = CFrame.lookAt(Vector3.zero, Vector3.new(look.X, 0, look.Z).Magnitude > 0.01 and Vector3.new(look.X, 0, look.Z) or Vector3.zAxis)
	local base = CFrame.new(at) * facing
	for _, p in char:GetChildren() do
		if p:IsA("BasePart") and p.Name ~= "HumanoidRootPart" and p.Transparency < 1 then
			local g = quickPart({ Size = p.Size * 1.04, CFrame = base * root.CFrame:ToObjectSpace(p.CFrame), Color = color,
				Transparency = transparency, CastShadow = false })
			TweenService:Create(g, TweenInfo.new(life, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
				Transparency = 1, Size = p.Size * 0.6,
			}):Play()
			Debris:AddItem(g, life + 0.05)
		end
	end
end

-- a jagged bolt between two points
local function bolt(a: Vector3, b: Vector3, color: Color3, width: number, segs: number, jitter: number, life: number)
	local prev = a
	for s = 1, segs do
		local p = a:Lerp(b, s / segs)
		if s < segs then p += Vector3.new(math.random() - 0.5, 0, math.random() - 0.5) * jitter end
		local len = (p - prev).Magnitude
		if len > 0.05 then
			local cf = CFrame.lookAt(prev, p) * CFrame.new(0, 0, -len / 2)
			local core = quickPart({ Size = Vector3.new(width, width, len), CFrame = cf, Color = Color3.new(1, 1, 1), Transparency = 0, CastShadow = false })
			local glow = quickPart({ Size = Vector3.new(width * 3, width * 3, len), CFrame = cf, Color = color, Transparency = 0.45, CastShadow = false })
			expandFade(core, Vector3.new(width * 0.2, width * 0.2, len), life)
			expandFade(glow, Vector3.new(width, width, len), life * 1.2)
		end
		prev = p
	end
end

-- Shadowstep: the hero dissolves into smoke, leaving a ghost, and steps out
-- of a second cloud behind the target, blade first
local function shadowstep(d)
	local char, root = casterOf(d)
	if char and ctx and ctx.playAbilityFor then ctx.playAbilityFor(char, "Shadowstep") end
	local from, to = d.from, d.to
	if not from or not to then return end
	local color = tintOf(d, Color3.fromRGB(150, 90, 230))
	local dark = Color3.fromRGB(40, 20, 60)
	if char and root then ghostAt(char, root, from, to - from, color, 0.3, 0.5) end
	smokePuff(groundBelow(from) + Vector3.new(0, 1.5, 0), 16, dark, 1.6)
	smokePuff(groundBelow(to) + Vector3.new(0, 1.5, 0), 16, dark, 1.6)
	sparks(to + Vector3.new(0, 2, 0), 14, color, 14)
	-- a faint thread of shadow between the two
	bolt(from + Vector3.new(0, 2, 0), to + Vector3.new(0, 2, 0), color, 0.25, 3, 0.6, 0.25)
	flash(to, color, 14, 0.35)
	if root and ctx and ctx.spawnArc then
		task.delay(0.12, function()
			ctx.spawnArc(root, { from = 60, to = -60, tilt = -70 }, 0.14, ColorSequence.new(color, Color3.new(1, 1, 1)), Color3.new(1, 1, 1))
		end)
	end
end

-- Frost Nova: the hands slam down and a ring of ice spikes bursts out of the
-- ground, with a sheet of frost and a cold mist
local function frostNova(d)
	local char, root = casterOf(d)
	-- the Awakened echo bursts again without a second slam
	if char and ctx and ctx.playAbilityFor and not d.echo then ctx.playAbilityFor(char, "FrostNova") end
	local at = (root and root.Position) or (d.cframe and d.cframe.Position)
	if not at then return end
	local ice = Color3.fromRGB(170, 225, 255)
	local deep = Color3.fromRGB(80, 160, 230)
	task.delay(0.28, function()
		local ground = groundBelow(at)
		-- frost sheet
		local sheet = quickPart({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.12, 4, 4), Color = Color3.fromRGB(120, 175, 220),
			Material = Enum.Material.Glass, Transparency = 0.6, CastShadow = false,
			CFrame = CFrame.new(ground + Vector3.new(0, 0.08, 0)) * CFrame.Angles(0, 0, math.rad(90)) })
		TweenService:Create(sheet, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = Vector3.new(0.12, 28, 28) }):Play()
		task.delay(1.4, function()
			TweenService:Create(sheet, TweenInfo.new(1.2), { Transparency = 1 }):Play()
		end)
		Debris:AddItem(sheet, 2.7)
		-- the shock ring
		local ring = flatRing(ground + Vector3.new(0, 0.3, 0), 4, Color3.new(1, 1, 1), 0.1)
		expandFade(ring, Vector3.new(0.05, 38, 38), 0.4)
		-- spikes in two rings, rising fast and sinking slowly
		for r = 1, 2 do
			local count = r == 1 and 10 or 16
			if Perf.low() then count = r == 1 and 6 or 10 end
			local radius = r == 1 and 7 or 13
			for i = 1, count do
				local ang = (i + r * 0.5) / count * math.pi * 2 + math.random() * 0.2
				local h = (r == 1 and 4.5 or 3.2) + math.random() * 1.6
				local base = ground + Vector3.new(math.cos(ang) * radius, 0, math.sin(ang) * radius)
				local tilt = CFrame.Angles(math.rad(math.random(-18, 18)), 0, math.rad(math.random(-18, 18)))
				local spike = quickPart({ Size = Vector3.new(1.1, 0.2, 1.1), Material = Enum.Material.Ice,
					Color = (i % 3 == 0) and deep or ice, Transparency = 0.15, CastShadow = false,
					CFrame = CFrame.new(base) * tilt * CFrame.Angles(0, ang, 0) * CFrame.Angles(0, math.rad(45), 0) })
				local up = CFrame.new(base) * tilt * CFrame.new(0, h / 2, 0) * CFrame.Angles(0, ang + math.rad(45), 0)
				task.delay((r - 1) * 0.06, function()
					TweenService:Create(spike, TweenInfo.new(0.12, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
						Size = Vector3.new(1.1, h, 1.1), CFrame = up,
					}):Play()
				end)
				task.delay(1.1 + math.random() * 0.3, function()
					TweenService:Create(spike, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
						Size = Vector3.new(0.6, 0.2, 0.6), CFrame = CFrame.new(base) * tilt, Transparency = 1,
					}):Play()
				end)
				Debris:AddItem(spike, 2.2)
			end
		end
		local mist = burst(ground + Vector3.new(0, 0.8, 0), 14, {
			Texture = TEX_SMOKE, Color = ColorSequence.new(Color3.fromRGB(150, 190, 225)),
			Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.2), NumberSequenceKeypoint.new(1, 3) }),
			Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.75), NumberSequenceKeypoint.new(1, 1) }),
			Lifetime = NumberRange.new(0.7, 1.1), Speed = NumberRange.new(14, 22), SpreadAngle = Vector2.new(180, 10),
		})
		sparks(ground + Vector3.new(0, 2, 0), 24, ice, 22)
		mist.LightInfluence = 1
		flash(ground + Vector3.new(0, 3, 0), ice, 20, 0.35)
		shake(at, 0.5, 18)
	end)
end

-- Skullsplitter Leap: dust at take-off, then the crash: a crater, cracks,
-- flying rock and a shockwave
local function leap(d)
	local char, root = casterOf(d)
	local from, to = d.from, d.to
	if not from or not to then return end
	local dist = Vector3.new(to.X - from.X, 0, to.Z - from.Z).Magnitude
	if char and ctx and ctx.playAbilityFor then ctx.playAbilityFor(char, "Leap", dist) end
	local color = tintOf(d, Color3.fromRGB(230, 90, 60))
	smokePuff(groundBelow(from) + Vector3.new(0, 0.6, 0), 12, Color3.fromRGB(140, 125, 110), 1.2)
	task.delay(0.42, function()
		local ground = groundBelow(to)
		local ring = flatRing(ground + Vector3.new(0, 0.25, 0), 3, color, 0.15)
		local reach = d.wide and 38 or 28
		expandFade(ring, Vector3.new(0.05, reach, reach), 0.4)
		local dust = flatRing(ground + Vector3.new(0, 0.5, 0), 4, Color3.fromRGB(150, 135, 115), 0.4)
		expandFade(dust, Vector3.new(0.05, 22, 22), 0.6)
		-- crater and cracks that linger
		local crater = quickPart({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.1, 7, 7), Color = Color3.fromRGB(30, 22, 18),
			Material = Enum.Material.Slate, Transparency = 0.15, CastShadow = false,
			CFrame = CFrame.new(ground + Vector3.new(0, 0.04, 0)) * CFrame.Angles(0, 0, math.rad(90)) })
		local parts = { crater }
		for i = 1, 7 do
			local ang = i / 7 * math.pi * 2 + math.random() * 0.4
			-- a dark crack with a thin ember glow fading out of it
			local len = 2.5 + math.random() * 3
			local cf = CFrame.new(ground + Vector3.new(0, 0.05, 0)) * CFrame.Angles(0, ang, 0) * CFrame.new(0, 0, -len / 2 - 2.5)
			local crack = quickPart({ Size = Vector3.new(0.45, 0.06, len), Color = Color3.fromRGB(25, 18, 14), Material = Enum.Material.Slate,
				Transparency = 0.1, CastShadow = false, CFrame = cf })
			local ember = quickPart({ Size = Vector3.new(0.14, 0.08, len * 0.9), Color = color, Transparency = 0.2, CastShadow = false, CFrame = cf })
			TweenService:Create(ember, TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Transparency = 1 }):Play()
			Debris:AddItem(ember, 0.75)
			table.insert(parts, crack)
		end
		task.delay(1.6, function()
			for _, pt in parts do TweenService:Create(pt, TweenInfo.new(1.2), { Transparency = 1 }):Play() end
		end)
		for _, pt in parts do Debris:AddItem(pt, 3) end
		-- flying rock
		for i = 1, 8 do
			local rock = quickPart({ Size = Vector3.new(1, 1, 1) * (0.6 + math.random() * 0.7), Material = Enum.Material.Slate,
				Color = Color3.fromRGB(90, 78, 66), CastShadow = false, Anchored = false, CanCollide = false,
				CFrame = CFrame.new(ground + Vector3.new(0, 1, 0)) * CFrame.Angles(math.random() * 6, math.random() * 6, 0) })
			local ang = math.random() * math.pi * 2
			rock.AssemblyLinearVelocity = Vector3.new(math.cos(ang) * 18, 30 + math.random() * 15, math.sin(ang) * 18)
			Debris:AddItem(rock, 1.2)
		end
		smokePuff(ground + Vector3.new(0, 1, 0), 22, Color3.fromRGB(150, 135, 115), 2)
		sparks(ground + Vector3.new(0, 1.5, 0), 20, color, 24)
		flash(ground + Vector3.new(0, 3, 0), color, 26, 0.4)
		shake(to, 0.9, 20)
	end)
end

-- Thousand Cuts: five quick spear streaks, then a long final thrust
local function flurry(d)
	local char, root = casterOf(d)
	if char and ctx and ctx.playAbilityFor then ctx.playAbilityFor(char, "Flurry") end
	if not root then return end
	local color = tintOf(d, Color3.fromRGB(120, 200, 255))
	for i = 1, 6 do
		task.delay(0.05 + (i - 1) * 0.1, function()
			if not root.Parent then return end
			local last = i == 6
			local len = last and 15 or 12
			local off = last and Vector3.zero or Vector3.new((math.random() - 0.5) * 2.4, (math.random() - 0.5) * 1.6, 0)
			local cf = root.CFrame * CFrame.new(off + Vector3.new(0.6, 0.6, -2 - len / 2))
			local w = last and 0.55 or 0.3
			local streak = quickPart({ Size = Vector3.new(w, w, len), CFrame = cf, Color = Color3.new(1, 1, 1), Transparency = 0.05, CastShadow = false })
			local glow = quickPart({ Size = Vector3.new(w * 3, w * 3, len), CFrame = cf, Color = color, Transparency = 0.5, CastShadow = false })
			expandFade(streak, Vector3.new(0.05, 0.05, len * 1.15), last and 0.3 or 0.14)
			expandFade(glow, Vector3.new(0.1, 0.1, len * 1.15), last and 0.35 or 0.16)
			local tip = (root.CFrame * CFrame.new(off + Vector3.new(0.6, 0.6, -2 - len))).Position
			sparks(tip, last and 16 or 4, color, last and 22 or 10)
			if last then
				local ring = quickPart({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.2, 3, 3), Color = color, Transparency = 0.2, CastShadow = false,
					CFrame = CFrame.lookAt(tip, tip + root.CFrame.LookVector) * CFrame.Angles(0, math.rad(90), 0) })
				expandFade(ring, Vector3.new(0.05, 9, 9), 0.3)
				flash(tip, color, 16, 0.3)
				shake(tip, 0.35, 12)
			end
		end)
	end
end

-- Fan the Hammer: a muzzle flash and smoke for each of six shots
local function fan(d)
	local char, root = casterOf(d)
	if char and ctx and ctx.playAbilityFor then ctx.playAbilityFor(char, "Fan") end
	if not root then return end
	local color = Color3.fromRGB(255, 200, 110)
	for i = 1, 6 do
		task.delay((i - 1) * 0.06, function()
			if not root.Parent then return end
			local ang = math.rad(-30 + (i - 1) * 12)
			local muzzle = root.CFrame * CFrame.new(1, 0.9, -3.2)
			local dirCf = CFrame.lookAt(muzzle.Position, muzzle.Position + (root.CFrame * CFrame.Angles(0, -ang, 0)).LookVector)
			local fl = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(1.4, 1.4, 1.4), CFrame = dirCf * CFrame.new(0, 0, -0.6),
				Color = color, Transparency = 0.1, CastShadow = false })
			expandFade(fl, Vector3.new(0.2, 0.2, 0.2), 0.08)
			local cone = quickPart({ Size = Vector3.new(0.5, 0.5, 2.2), CFrame = dirCf * CFrame.new(0, 0, -1.6), Color = Color3.new(1, 1, 0.8),
				Transparency = 0.1, CastShadow = false })
			expandFade(cone, Vector3.new(0.05, 0.05, 3), 0.07)
			smokePuff(muzzle.Position, 3, Color3.fromRGB(180, 175, 165), 0.6)
			flash(muzzle.Position, color, 12, 0.08)
		end)
	end
	shake(root.Position, 0.25, 8)
end

-- Soul Harvest: a full-circle sweep in deathly green, with the ground ring
-- pulling inward
local function soulHarvest(d)
	local char, root = casterOf(d)
	if char and ctx and ctx.playAbilityFor then ctx.playAbilityFor(char, "SoulHarvest") end
	if not root then return end
	local color = Color3.fromRGB(120, 255, 170)
	local dark = Color3.fromRGB(30, 60, 45)
	task.delay(0.13, function()
		if not root.Parent or not ctx or not ctx.spawnArc then return end
		ctx.spawnArc(root, { from = 180, to = -180, tilt = 4 }, 0.38, ColorSequence.new(color, dark), Color3.new(1, 1, 1))
	end)
	task.delay(0.3, function()
		if not root.Parent then return end
		local ground = groundBelow(root.Position)
		-- the ring closes inward: the pull
		local ring = flatRing(ground + Vector3.new(0, 0.3, 0), 28, Color3.fromRGB(60, 170, 110), 0.78)
		TweenService:Create(ring, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			Size = Vector3.new(0.18, 3, 3), Transparency = 1,
		}):Play()
		Debris:AddItem(ring, 0.4)
		local shade = flatRing(ground + Vector3.new(0, 0.1, 0), 30, dark, 0.35)
		expandFade(shade, Vector3.new(0.18, 30, 30), 0.8)
		burst(ground + Vector3.new(0, 1.5, 0), 24, {
			Texture = TEX_SMOKE, Color = ColorSequence.new(dark, Color3.fromRGB(10, 20, 15)),
			Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 2.5), NumberSequenceKeypoint.new(1, 1) }),
			Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.4), NumberSequenceKeypoint.new(1, 1) }),
			Lifetime = NumberRange.new(0.5, 0.8), Speed = NumberRange.new(12, 18),
		})
		flash(ground + Vector3.new(0, 3, 0), color, 22, 0.4)
		shake(root.Position, 0.4, 15)
	end)
end

-- the reaped souls: green wisps fly from the struck to the reaper
local function souls(d)
	local _, root = casterOf(d)
	local pts = d.points
	if not root or type(pts) ~= "table" then return end
	local color = Color3.fromRGB(140, 255, 180)
	for i, p in pts do
		if typeof(p) == "Vector3" then
			local wisp = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(0.9, 0.9, 0.9), Color = color,
				Transparency = 0.05, CastShadow = false, Position = p + Vector3.new(0, 2, 0) })
			local a0 = Instance.new("Attachment"); a0.Position = Vector3.new(0, 0.4, 0); a0.Parent = wisp
			local a1 = Instance.new("Attachment"); a1.Position = Vector3.new(0, -0.4, 0); a1.Parent = wisp
			local trail = Instance.new("Trail")
			trail.Attachment0, trail.Attachment1 = a0, a1
			trail.Color = ColorSequence.new(color, Color3.fromRGB(30, 90, 60))
			trail.Transparency = NumberSequence.new(0.2, 1)
			trail.Lifetime = 0.3
			trail.LightEmission = 1
			trail.Parent = wisp
			local start = wisp.Position
			local side = Vector3.new(math.random() - 0.5, 0.6, math.random() - 0.5) * 8
			local t0 = os.clock() + i * 0.03
			onFrame(function(): any
				local a = (os.clock() - t0) / 0.5
				if a < 0 then return nil end
				if a >= 1 or not root.Parent then
					wisp:Destroy()
					return false
				end
				local target = root.Position + Vector3.new(0, 1, 0)
				local mid = (start + target) / 2 + side
				local s = a * a
				wisp.Position = (start:Lerp(mid, s)):Lerp(mid:Lerp(target, s), s)
				return nil
			end)
			Debris:AddItem(wisp, 1)
		end
	end
	task.delay(0.5, function()
		if not root.Parent then return end
		sparks(root.Position, 16, color, 8)
		flash(root.Position, color, 12, 0.4)
	end)
end

-- Thunderstorm: the sky darkens over the hero; strikes arrive as Lightning
local function storm(d)
	local char, root = casterOf(d)
	if char and ctx and ctx.playAbilityFor then ctx.playAbilityFor(char, "Storm") end
	if not root then return end
	local color = tintOf(d, Color3.fromRGB(140, 190, 255))
	local center = root.Position + Vector3.new(0, 20, 0)
	for i = 1, 9 do
		local ang = i / 9 * math.pi * 2
		local r = (i % 2 == 0) and 9 or 4
		local cloud = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(4, 4, 4), Material = Enum.Material.SmoothPlastic,
			Color = Color3.fromRGB(45, 48, 60), Transparency = 1, CastShadow = false,
			Position = center + Vector3.new(math.cos(ang) * r, math.random() * 2, math.sin(ang) * r) })
		local size = 9 + math.random() * 5
		TweenService:Create(cloud, TweenInfo.new(0.35), { Size = Vector3.new(size, size * 0.55, size), Transparency = 0.35 }):Play()
		task.delay(1.0 + (d.strikes or 6) * 0.16, function()
			TweenService:Create(cloud, TweenInfo.new(0.6), { Transparency = 1 }):Play()
		end)
		Debris:AddItem(cloud, 1.8 + (d.strikes or 6) * 0.16)
	end
	-- the raised hands crackle
	burst(root.Position + Vector3.new(0, 4, 0), 18, {
		Texture = TEX_SPARK, Color = ColorSequence.new(Color3.new(1, 1, 1), color), LightEmission = 1,
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.4), NumberSequenceKeypoint.new(1, 0) }),
		Lifetime = NumberRange.new(0.2, 0.4), Speed = NumberRange.new(6, 12),
	})
	bolt(root.Position + Vector3.new(0, 4.5, 0), center, color, 0.3, 4, 1.5, 0.25)
end

-- one lightning strike from the sky
local function lightning(d)
	local cf = d.cframe
	if not cf then return end
	local color = Color3.fromRGB(150, 200, 255)
	local ground = groundBelow(cf.Position)
	bolt(ground + Vector3.new(math.random(-3, 3), 38, math.random(-3, 3)), ground, color, 0.5, 7, 3, 0.28)
	local ring = flatRing(ground + Vector3.new(0, 0.25, 0), 2, Color3.new(1, 1, 1), 0.1)
	expandFade(ring, Vector3.new(0.05, 11, 11), 0.3)
	local scorch = quickPart({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.08, 4.5, 4.5), Color = Color3.fromRGB(25, 25, 30),
		Material = Enum.Material.SmoothPlastic, Transparency = 0.3, CastShadow = false,
		CFrame = CFrame.new(ground + Vector3.new(0, 0.03, 0)) * CFrame.Angles(0, 0, math.rad(90)) })
	task.delay(1, function() TweenService:Create(scorch, TweenInfo.new(1.2), { Transparency = 1 }):Play() end)
	Debris:AddItem(scorch, 2.3)
	sparks(ground + Vector3.new(0, 1, 0), 16, color, 20)
	flash(ground + Vector3.new(0, 4, 0), color, 30, 0.25)
	shake(ground, 0.35, 14)
end

-- a smaller meteor after the first (Meteor, Awakened)
local function meteorite(d)
	local cf = d.cframe
	if not cf then return end
	local ground = groundBelow(cf.Position)
	local color = Color3.fromRGB(255, 140, 60)
	local start = ground + Vector3.new(math.random(-6, 6), 34, math.random(-6, 6))
	local rock = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(2.2, 2.2, 2.2), Material = Enum.Material.Basalt,
		Color = Color3.fromRGB(60, 40, 30), CastShadow = false, Position = start })
	local core = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(2.6, 2.6, 2.6), Color = color, Transparency = 0.4,
		CastShadow = false, Position = start })
	local a0 = Instance.new("Attachment"); a0.Position = Vector3.new(0, 0.8, 0); a0.Parent = rock
	local a1 = Instance.new("Attachment"); a1.Position = Vector3.new(0, -0.8, 0); a1.Parent = rock
	local trail = Instance.new("Trail"); trail.Attachment0, trail.Attachment1 = a0, a1
	trail.Color = ColorSequence.new(Color3.fromRGB(255, 220, 140), Color3.fromRGB(200, 60, 20))
	trail.Transparency = NumberSequence.new(0.1, 1); trail.Lifetime = 0.25; trail.LightEmission = 1; trail.Parent = rock
	local info = TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	TweenService:Create(rock, info, { Position = ground + Vector3.new(0, 1, 0) }):Play()
	TweenService:Create(core, info, { Position = ground + Vector3.new(0, 1, 0) }):Play()
	task.delay(0.3, function()
		rock:Destroy(); core:Destroy()
		local blast = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(2, 2, 2), Color = color, Transparency = 0.35,
			CastShadow = false, Position = ground + Vector3.new(0, 1, 0) })
		expandFade(blast, Vector3.new(11, 11, 11), 0.35)
		local ring = flatRing(ground + Vector3.new(0, 0.25, 0), 2, color, 0.2)
		expandFade(ring, Vector3.new(0.05, 17, 17), 0.4)
		sparks(ground + Vector3.new(0, 1, 0), 14, color, 18)
		smokePuff(ground + Vector3.new(0, 1, 0), 10, Color3.fromRGB(90, 75, 65), 1.4)
		flash(ground + Vector3.new(0, 3, 0), color, 18, 0.3)
		shake(ground, 0.45, 14)
	end)
end

-- a Soul Geode shatters into shards that fly to the miner
local function geodeMined(d)
	local cf = d.cframe
	if not cf then return end
	local _, root = casterOf(d)
	local glow = Color3.fromRGB(150, 230, 255)
	flash(cf.Position, glow, 26, 0.6)
	sparks(cf.Position, 30, glow, 16)
	local ring = flatRing(groundBelow(cf.Position) + Vector3.new(0, 0.3, 0), 2, glow, 0.3)
	expandFade(ring, Vector3.new(0.05, 18, 18), 0.6)
	for i = 1, 7 do
		local shard = quickPart({ Size = Vector3.new(0.35, 0.9, 0.35), Color = glow, Transparency = 0.1, CastShadow = false,
			CFrame = cf * CFrame.Angles(math.random() * 6, math.random() * 6, 0) })
		local side = Vector3.new(math.random() - 0.5, 0.8, math.random() - 0.5) * 7
		local start = shard.Position
		local t0 = os.clock() + i * 0.04
		onFrame(function(): any
			local a = (os.clock() - t0) / 0.7
			if a < 0 then return nil end
			local target = root and root.Parent and (root.Position + Vector3.new(0, 1, 0)) or start
			if a >= 1 then shard:Destroy(); return false end
			local mid = (start + target) / 2 + side
			local s = a * a
			shard.CFrame = CFrame.new((start:Lerp(mid, s)):Lerp(mid:Lerp(target, s), s)) * CFrame.Angles(a * 9, a * 7, 0)
			return nil
		end)
		Debris:AddItem(shard, 1.2)
	end
	if root then
		task.delay(0.75, function()
			if root.Parent then
				sparks(root.Position, 20, glow, 8)
				flash(root.Position, glow, 14, 0.5)
			end
		end)
	end
end

-- Last Stand: a burst of gold light as the hero refuses to fall (and the
-- Phoenix Feather: the same, in fire, with flames climbing)
local function lastStand(d)
	local _, root = casterOf(d)
	local at = (root and root.Position) or (d.cframe and d.cframe.Position)
	if not at then return end
	local gold = d.phoenix and Color3.fromRGB(255, 120, 40) or Color3.fromRGB(255, 215, 120)
	if d.phoenix then
		for i = 1, 10 do
			local a = i / 10 * math.pi * 2
			local p = quickPart({ Size = Vector3.new(0.5, 2.4, 0.5), Color = i % 2 == 0 and Color3.fromRGB(255, 220, 90) or gold,
				CastShadow = false, CFrame = CFrame.new(at + Vector3.new(math.cos(a) * 2.5, -1.5, math.sin(a) * 2.5)) })
			TweenService:Create(p, TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ CFrame = p.CFrame + Vector3.new(math.cos(a) * 1.5, 7, math.sin(a) * 1.5), Transparency = 1, Size = Vector3.new(0.1, 3.4, 0.1) }):Play()
			Debris:AddItem(p, 0.8)
		end
	end
	local ball = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(3, 3, 3), Color = gold, Transparency = 0.3,
		CastShadow = false, Position = at })
	expandFade(ball, Vector3.new(14, 14, 14), 0.5)
	local ring = flatRing(groundBelow(at) + Vector3.new(0, 0.3, 0), 3, gold, 0.2)
	expandFade(ring, Vector3.new(0.05, 22, 22), 0.5)
	sparks(at, 26, gold, 14)
	flash(at, gold, 22, 0.8)
end

-- level up: a column of gold light and sparks rising around the hero
local function levelUp(d)
	local _, root = casterOf(d)
	local at = (root and root.Position) or (d.cframe and d.cframe.Position)
	if not at then return end
	local gold = Color3.fromRGB(255, 215, 120)
	local foot = groundBelow(at)
	local column = quickPart({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(14, 3.2, 3.2),
		CFrame = CFrame.new(foot + Vector3.new(0, 7, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = gold, Transparency = 0.55, CastShadow = false })
	TweenService:Create(column, TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Size = Vector3.new(18, 0.2, 0.2), Transparency = 1, CFrame = column.CFrame + Vector3.new(0, 3, 0) }):Play()
	Debris:AddItem(column, 0.8)
	local ring = flatRing(foot + Vector3.new(0, 0.3, 0), 2, gold, 0.15)
	expandFade(ring, Vector3.new(0.05, 12, 12), 0.6)
	for i = 1, 8 do
		local a = i / 8 * math.pi * 2
		local p = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(0.5, 0.5, 0.5), Color = gold, CastShadow = false,
			Position = foot + Vector3.new(math.cos(a) * 2.2, 0.5, math.sin(a) * 2.2) })
		TweenService:Create(p, TweenInfo.new(0.9, Enum.EasingStyle.Sine, Enum.EasingDirection.Out),
			{ Position = foot + Vector3.new(math.cos(a + 1.4) * 1.2, 8, math.sin(a + 1.4) * 1.2), Transparency = 1 }):Play()
		Debris:AddItem(p, 1)
	end
	flash(at, gold, 16, 0.6)
end

-- ===== weapon effects ======================================================
-- particles on an enemy while a status lasts
local STATUS_LOOK = {
	bleed = { tex = TEX_SPARK, c0 = Color3.fromRGB(255, 70, 80), c1 = Color3.fromRGB(120, 0, 10), rate = 14, accel = Vector3.new(0, -30, 0), size = 0.35, speed = 3 },
	burn = { tex = TEX_FIRE, c0 = Color3.fromRGB(255, 220, 120), c1 = Color3.fromRGB(255, 90, 30), rate = 30, accel = Vector3.new(0, 8, 0), size = 1.6, speed = 2, light = true },
	chill = { tex = TEX_SPARK, c0 = Color3.fromRGB(230, 250, 255), c1 = Color3.fromRGB(120, 200, 255), rate = 16, accel = Vector3.new(0, -4, 0), size = 0.5, speed = 1.5 },
	hobble = { tex = TEX_SPARK, c0 = Color3.fromRGB(190, 255, 200), c1 = Color3.fromRGB(80, 180, 100), rate = 8, accel = Vector3.new(0, -6, 0), size = 0.4, speed = 1 },
	poison = { tex = TEX_SMOKE, c0 = Color3.fromRGB(190, 235, 90), c1 = Color3.fromRGB(70, 130, 30), rate = 10, accel = Vector3.new(0, 4, 0), size = 0.9, speed = 1.5 },
	mark = { tex = TEX_SPARK, c0 = Color3.fromRGB(255, 120, 230), c1 = Color3.fromRGB(150, 30, 160), rate = 12, accel = Vector3.new(0, 7, 0), size = 0.55, speed = 1.5 },
	lit = { tex = TEX_SPARK, c0 = Color3.fromRGB(255, 246, 210), c1 = Color3.fromRGB(255, 176, 70), rate = 9, accel = Vector3.new(0, 5, 0), size = 0.5, speed = 1.2 },
	rally = { tex = TEX_SPARK, c0 = Color3.fromRGB(255, 200, 120), c1 = Color3.fromRGB(255, 90, 40), rate = 10, accel = Vector3.new(0, 9, 0), size = 0.6, speed = 1.5 },
	stun = { tex = TEX_SPARK, c0 = Color3.fromRGB(255, 240, 150), c1 = Color3.fromRGB(255, 200, 60), rate = 0, size = 0.6, speed = 0 },
}
-- the emitter each foe wears now, by status: hitting it again only extends it
type Worn = { pe: ParticleEmitter, light: PointLight?, token: number }
local worn: { [Instance]: { [string]: Worn } } = {}

local function endStatus(root: Instance, kind: string, w: Worn, token: number)
	if w.token ~= token then return end -- it was put on again since
	local byKind = worn[root]
	if byKind and byKind[kind] == w then
		byKind[kind] = nil
		if next(byKind) == nil then worn[root] = nil end
	end
	if w.light then w.light:Destroy() end
	w.pe.Enabled = false
	Debris:AddItem(w.pe, 1)
end

local function status(d)
	local enemy = d.target
	local root = enemy and enemy:IsA("Model") and enemy.PrimaryPart
	local look = STATUS_LOOK[d.kind or ""]
	if not root or not look then return end
	local dur = math.clamp(d.time or 1, 0.3, 4)
	local name = "Status_" .. d.kind
	local byKind = worn[root]
	local w = byKind and byKind[d.kind]
	if w and w.pe.Parent == root then
		w.token += 1
		task.delay(dur, endStatus, root, d.kind, w, w.token)
		return
	end
	local old = root:FindFirstChild(name)
	if old then old:Destroy() end
	if d.kind == "stun" then
		-- three stars circling above the head
		local holder = Instance.new("Folder"); holder.Name = name; holder.Parent = root
		local stars = {}
		for i = 1, 3 do
			local s = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(0.45, 0.45, 0.45), Color = look.c0, CastShadow = false, Position = root.Position })
			s.Parent = holder
			stars[i] = s
		end
		local t0 = os.clock()
		onFrame(function(): any
			local a = os.clock() - t0
			if a > dur or not root.Parent or not holder.Parent then
				holder:Destroy()
				return false
			end
			local top = root.Position + Vector3.new(0, (root.Size.Y / 2) + 2.6, 0)
			for i, s in stars do
				local ang = a * 7 + i * math.pi * 2 / 3
				s.Position = top + Vector3.new(math.cos(ang) * 1.1, math.sin(a * 9 + i) * 0.12, math.sin(ang) * 1.1)
			end
			return nil
		end)
		return
	end
	local pe = Instance.new("ParticleEmitter")
	pe.Name = name
	pe.Texture = look.tex
	pe.Color = ColorSequence.new(look.c0, look.c1)
	pe.LightEmission = d.kind == "bleed" and 0.2 or 1
	pe.LightInfluence = 0
	pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, look.size), NumberSequenceKeypoint.new(1, look.size * 0.2) })
	pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(1, 1) })
	pe.Lifetime = NumberRange.new(0.4, 0.8)
	pe.Rate = Perf.low() and look.rate * 0.5 or look.rate
	pe.Speed = NumberRange.new(look.speed * 0.5, look.speed)
	pe.SpreadAngle = Vector2.new(180, 180)
	pe.Acceleration = look.accel
	pe.Shape = Enum.ParticleEmitterShape.Box
	pe.Parent = root
	local light: PointLight? = nil
	if look.light and not Perf.low() then
		local l = Instance.new("PointLight"); l.Name = name .. "Light"; l.Color = look.c1; l.Range = 8; l.Brightness = 1.2; l.Parent = root
		light = l
	end
	local new: Worn = { pe = pe, light = light, token = 0 }
	local kinds = worn[root] or {}
	kinds[d.kind] = new
	worn[root] = kinds
	task.delay(dur, endStatus, root, d.kind, new, 0)
end

-- chain lightning: jagged bolts between the struck enemies
local function chainBolt(d)
	local pts = d.points
	if type(pts) ~= "table" or #pts < 2 then return end
	local color = Color3.fromRGB(150, 210, 255)
	for i = 1, #pts - 1 do
		local a, b = pts[i] + Vector3.new(0, 1.5, 0), pts[i + 1] + Vector3.new(0, 1.5, 0)
		local prev = a
		local segs = 4
		for s = 1, segs do
			local p = a:Lerp(b, s / segs)
			if s < segs then p += Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * 2 end
			local len = (p - prev).Magnitude
			if len > 0.05 then
				local seg = quickPart({ Size = Vector3.new(0.22, 0.22, len), CFrame = CFrame.lookAt(prev, p) * CFrame.new(0, 0, -len / 2),
					Color = Color3.new(1, 1, 1), Transparency = 0.05, CastShadow = false })
				local glow = quickPart({ Size = Vector3.new(0.6, 0.6, len), CFrame = seg.CFrame, Color = color, Transparency = 0.5, CastShadow = false })
				expandFade(seg, Vector3.new(0.05, 0.05, len), 0.22)
				expandFade(glow, Vector3.new(0.1, 0.1, len), 0.25)
			end
			prev = p
		end
		burst(b, 6, {
			Texture = TEX_SPARK, Color = ColorSequence.new(Color3.new(1, 1, 1), color), LightEmission = 1,
			Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.4), NumberSequenceKeypoint.new(1, 0) }),
			Lifetime = NumberRange.new(0.15, 0.3), Speed = NumberRange.new(8, 14),
		})
	end
	flash(pts[1], color, 14, 0.2)
end

-- cleave: the third heavy blow throws a crescent shockwave along the ground
local function cleave(d)
	local cf = d.cframe
	if not cf then return end
	local range = d.range or 9
	local ground = groundBelow(cf.Position)
	local color = Color3.fromRGB(255, 150, 90)
	local wave = quickPart({ Size = Vector3.new(range * 1.6, 0.25, 1.2), Color = color, Transparency = 0.2, CastShadow = false,
		CFrame = CFrame.new(ground + Vector3.new(0, 0.3, 0)) * cf.Rotation * CFrame.new(0, 0, -2) })
	TweenService:Create(wave, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		CFrame = wave.CFrame * CFrame.new(0, 0, -range * 0.8), Size = Vector3.new(range * 2.2, 0.1, 0.4), Transparency = 1,
	}):Play()
	Debris:AddItem(wave, 0.35)
	burst(ground + cf.LookVector * range * 0.5 + Vector3.new(0, 0.5, 0), 12, {
		Texture = TEX_SMOKE, Color = ColorSequence.new(Color3.fromRGB(140, 125, 110)),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.2), NumberSequenceKeypoint.new(1, 3.5) }),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 1) }),
		Lifetime = NumberRange.new(0.4, 0.7), Speed = NumberRange.new(6, 12),
	})
	shake(cf.Position, 0.3, 12)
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

-- ===== boss moves =====
local Players = game:GetService("Players")


-- where a slam will land: a faint disc whose bright core fills out to the edge
local function slamWarn(d)
	local cf, r, t = d.cframe, d.radius or 16, d.time or 1
	if not cf then return end
	local flat = cf * CFrame.new(0, 0.12, 0) * CFrame.Angles(0, 0, math.rad(90))
	local edge = quickPart({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.12, r * 2, r * 2),
		CFrame = flat, Color = Color3.fromRGB(255, 80, 50), Transparency = 0.75, CastShadow = false })
	local fill = quickPart({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.16, 1, 1),
		CFrame = flat, Color = Color3.fromRGB(255, 130, 70), Transparency = 0.45, CastShadow = false })
	TweenService:Create(fill, TweenInfo.new(t, Enum.EasingStyle.Linear), { Size = Vector3.new(0.16, r * 2, r * 2) }):Play()
	Debris:AddItem(edge, t)
	Debris:AddItem(fill, t)
end

local function slamImpact(d)
	local cf, r = d.cframe, d.radius or 16
	if not cf then return end
	local ring = quickPart({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.5, r * 0.6, r * 0.6),
		CFrame = cf * CFrame.new(0, 0.3, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(255, 190, 120), Transparency = 0.15, CastShadow = false })
	expandFade(ring, Vector3.new(0.5, r * 2.3, r * 2.3), 0.45)
	-- dust kicked up around the rim
	for i = 1, 10 do
		local a = i / 10 * math.pi * 2
		local puff = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(3, 3, 3),
			Position = cf.Position + Vector3.new(math.cos(a) * r * 0.8, 1, math.sin(a) * r * 0.8),
			Color = Color3.fromRGB(110, 96, 84), Material = Enum.Material.SmoothPlastic, Transparency = 0.3,
			CastShadow = false })
		expandFade(puff, Vector3.new(9, 6, 9), 0.7)
	end
	shake(cf.Position, 1, r)
end

local function bossEnrage(d)
	local cf = d.cframe
	if not cf then return end
	local burst = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(4, 4, 4), CFrame = cf,
		Color = Color3.fromRGB(255, 70, 40), Transparency = 0.2, CastShadow = false })
	expandFade(burst, Vector3.new(34, 34, 34), 0.6)
	shake(cf.Position, 0.6, 30)
end

-- a build set bonus unlocked: a ring of its colour rises off the hero
local function setBonus(d)
	local char = game:GetService("Players").LocalPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then return end
	local color = d.color or Color3.fromRGB(255, 200, 90)
	local ground = root.Position - Vector3.new(0, 2.8, 0)
	for i = 0, 2 do
		task.delay(i * 0.12, function()
			local ring = quickPart({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.2, 3, 3),
				CFrame = CFrame.new(ground + Vector3.new(0, i * 0.8, 0)) * CFrame.Angles(0, 0, math.rad(90)),
				Color = color, Transparency = 0.25, CastShadow = false })
			expandFade(ring, Vector3.new(0.2, 16, 16), 0.7)
		end)
	end
	if Perf.low() then return end
	local glow = Instance.new("PointLight")
	glow.Color = color
	glow.Brightness = 3
	glow.Range = 18
	glow.Parent = root
	game:GetService("TweenService"):Create(glow, TweenInfo.new(1.2), { Brightness = 0 }):Play()
	game:GetService("Debris"):AddItem(glow, 1.3)
end

-- a charge lane: a long marker on the ground that fills toward the far end
local function lineWarn(d)
	local cf, len, w, t = d.cframe, d.length or 20, d.width or 5, d.time or 0.6
	if not cf then return end
	local base = cf * CFrame.new(0, 0.12, 0)
	local edge = quickPart({ Size = Vector3.new(w, 0.12, len), CFrame = base,
		Color = Color3.fromRGB(255, 80, 50), Transparency = 0.75, CastShadow = false })
	local fill = quickPart({ Size = Vector3.new(w * 0.9, 0.16, 0.2), CFrame = base * CFrame.new(0, 0, len / 2),
		Color = Color3.fromRGB(255, 130, 70), Transparency = 0.45, CastShadow = false })
	TweenService:Create(fill, TweenInfo.new(t, Enum.EasingStyle.Linear), {
		Size = Vector3.new(w * 0.9, 0.16, len), CFrame = base,
	}):Play()
	Debris:AddItem(edge, t + 0.05)
	Debris:AddItem(fill, t + 0.05)
end

-- a blink: a burst of shadowy motes where it vanished or reappeared
local function blink(d)
	local cf = d.cframe
	if not cf then return end
	local color = d.color or Color3.fromRGB(160, 120, 255)
	local core = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(2, 2, 2),
		CFrame = cf * CFrame.new(0, 2.5, 0), Color = color, Transparency = 0.3, CastShadow = false })
	expandFade(core, Vector3.new(7, 7, 7), 0.35)
	for i = 1, 8 do
		local a = i / 8 * math.pi * 2
		local mote = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(0.7, 0.7, 0.7),
			CFrame = cf * CFrame.new(math.cos(a) * 1.5, 1 + (i % 3), math.sin(a) * 1.5),
			Color = color:Lerp(Color3.new(0, 0, 0), 0.4), Transparency = 0.2, CastShadow = false })
		TweenService:Create(mote, TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			CFrame = mote.CFrame * CFrame.new(math.cos(a) * 3, 2.5, math.sin(a) * 3), Transparency = 1,
		}):Play()
		Debris:AddItem(mote, 0.55)
	end
end

-- a summoning circle: a glyph ring on the ground and a column of light
local function summon(d)
	local cf = d.cframe
	if not cf then return end
	local color = d.color or Color3.fromRGB(120, 255, 160)
	local ring = quickPart({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.15, 1, 1),
		CFrame = cf * CFrame.new(0, 0.12, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Color = color, Transparency = 0.3, CastShadow = false })
	TweenService:Create(ring, TweenInfo.new(0.5, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
		{ Size = Vector3.new(0.15, 6, 6) }):Play()
	task.delay(0.5, function()
		if ring.Parent then expandFade(ring, Vector3.new(0.15, 7, 7), 0.5) end
	end)
	local column = quickPart({ Size = Vector3.new(1.5, 0.5, 1.5), CFrame = cf * CFrame.new(0, 0.25, 0),
		Color = color, Transparency = 0.4, CastShadow = false })
	TweenService:Create(column, TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.3, 12, 0.3), CFrame = cf * CFrame.new(0, 6, 0), Transparency = 1,
	}):Play()
	Debris:AddItem(column, 0.75)
end

-- a boulder drops out of the dark onto its marked ring
local function rockFall(d)
	local cf, r = d.cframe, d.radius or 7
	if not cf then return end
	local rock = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(r * 0.8, r * 0.7, r * 0.8),
		CFrame = cf * CFrame.new(0, 40, 0), Color = Color3.fromRGB(96, 88, 82),
		Material = Enum.Material.Slate, CastShadow = true })
	TweenService:Create(rock, TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
		{ CFrame = cf * CFrame.new(0, r * 0.3, 0) }):Play()
	task.delay(0.22, function()
		slamImpact({ cframe = cf, radius = r })
		TweenService:Create(rock, TweenInfo.new(0.8), { Transparency = 1, Size = rock.Size * 0.7 }):Play()
		Debris:AddItem(rock, 0.85)
	end)
end

-- an AoE weapon's attack: a shockwave ring out to its reach and a flash at the hands
local function pulse(d)
	local cf = d.cframe
	if not cf then return end
	local col = d.color or Color3.fromRGB(190, 150, 255)
	if d.flavour == "fire" then col = Color3.fromRGB(255, 120, 50)
	elseif d.flavour == "storm" then col = Color3.fromRGB(150, 205, 255)
	elseif d.flavour == "frost" then col = Color3.fromRGB(175, 230, 255) end
	local r = math.clamp(d.radius or 12, 4, 40)
	local ground = groundBelow(cf.Position)
	local ring = flatRing(ground + Vector3.new(0, 0.25, 0), 2, col, 0.05)
	expandFade(ring, Vector3.new(0.05, r * 2, r * 2), 0.35)
	local ring2 = flatRing(ground + Vector3.new(0, 0.3, 0), 1.5, Color3.new(1, 1, 1), 0.3)
	expandFade(ring2, Vector3.new(0.05, r * 1.3, r * 1.3), 0.25)
	local orb = quickPart({ Shape = Enum.PartType.Ball, Size = Vector3.new(1.5, 1.5, 1.5),
		CFrame = cf * CFrame.new(0, 1, -1.5), Color = col, Material = Enum.Material.Neon, Transparency = 0.1, CastShadow = false })
	expandFade(orb, Vector3.new(6, 6, 6), 0.25)
	if Perf.low() then return end
	local light = Instance.new("PointLight")
	light.Color = col; light.Range = r; light.Brightness = 3; light.Parent = orb
end

-- what the heroes' paths do, in one module of their own
local pathFx = require(script.Parent.PathEffects)({
	quickPart = quickPart, expandFade = expandFade, flatRing = flatRing, burst = burst, sparks = sparks,
	smokePuff = smokePuff, bolt = bolt, flash = flash, shake = shake, groundBelow = groundBelow, traps = {},
	onFrame = onFrame, recycle = recycle,
	playAbility = function(char: Model, name: string)
		if ctx and ctx.playAbilityFor then ctx.playAbilityFor(char, name) end
	end,
})

-- and what the Arsenal's auras do, in another
local auraFx = require(script.Parent.AuraEffects)({
	quickPart = quickPart, expandFade = expandFade, flatRing = flatRing, burst = burst, bolt = bolt, flash = flash,
	groundBelow = groundBelow, onFrame = onFrame, recycle = recycle,
})

local handlers: { [string]: (any) -> () } = {
	Path = pathFx,
	Aura = auraFx,
	Pulse = pulse,
	LineWarn = lineWarn,
	Blink = blink,
	Summon = summon,
	RockFall = rockFall,
	SetBonus = setBonus,
	SlamWarn = slamWarn,
	SlamImpact = slamImpact,
	BossEnrage = bossEnrage,
	Swing = swing,
	Roll = roll,
	Whirlwind = whirlwind,
	Meteor = meteor,
	Dash = dash,
	Shadowstep = shadowstep,
	FrostNova = frostNova,
	Leap = leap,
	Flurry = flurry,
	Fan = fan,
	SoulHarvest = soulHarvest,
	Souls = souls,
	Storm = storm,
	Lightning = lightning,
	Meteorite = meteorite,
	GeodeMined = geodeMined,
	LastStand = lastStand,
	LevelUp = levelUp,
	Phoenix = function(d) d.phoenix = true; lastStand(d) end,
	Explosion = explosion,
	Status = status,
	Chain = chainBolt,
	Cleave = cleave,
}
-- and the moves of the depths' own foes, in another
for name, fn in require(script.Parent.FoeEffects)({
	quickPart = quickPart, expandFade = expandFade, recycle = recycle, onFrame = onFrame,
	sparks = sparks, smokePuff = smokePuff, flash = flash,
}) do
	handlers[name] = fn
end
-- and the hazards of fight rooms
for name, fn in require(script.Parent.HazardEffects)({
	quickPart = quickPart, expandFade = expandFade, recycle = recycle, onFrame = onFrame,
	sparks = sparks, smokePuff = smokePuff, flash = flash, shake = shake,
	sound = function(sfx: string, at: Vector3, vol: number, speed: number)
		if ctx and ctx.audio then ctx.audio:Play(sfx, at, vol, speed) end
	end,
}) do
	handlers[name] = fn
end

-- where an effect happens, from whichever field it carries
local PLACES = { "cframe", "position", "at", "origin", "from", "pos" }
local function whereOf(d): Vector3?
	for _, k in PLACES do
		local v = d[k]
		if typeof(v) == "CFrame" then return v.Position end
		if typeof(v) == "Vector3" then return v end
	end
	return nil
end

function Effects:Handle(d)
	local fn = handlers[d.name]
	-- other players' fights (each in an arena far away) aren't worth drawing
	local cam = Workspace.CurrentCamera
	local at = whereOf(d)
	if fn and cam and at and (at - cam.CFrame.Position).Magnitude > FAR_FX then return end
	if fn then
		local ok, err = pcall(fn, d)
		if not ok then warn("[Effects] " .. tostring(err)) end
	end
end

function Effects:Init(c)
	ctx = c
end

return Effects
