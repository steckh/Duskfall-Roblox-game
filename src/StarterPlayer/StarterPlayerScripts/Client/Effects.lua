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

-- ===== boss moves =====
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
	local RunService = game:GetService("RunService")
	local t0 = os.clock()
	local conn
	conn = RunService.RenderStepped:Connect(function()
		local a = (os.clock() - t0) / 0.4
		if a >= 1 then conn:Disconnect() return end
		local amp = k * (1 - a)
		cam.CFrame = cam.CFrame * CFrame.Angles(
			math.rad((math.random() - 0.5) * 2.4 * amp), math.rad((math.random() - 0.5) * 2.4 * amp), 0)
	end)
end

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

local handlers: { [string]: (any) -> () } = {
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
	Explosion = explosion,
}

function Effects:Handle(d)
	local fn = handlers[d.name]
	if fn then
		local ok, err = pcall(fn, d)
		if not ok then warn("[Effects] " .. tostring(err)) end
	end
end

function Effects:Init(c)
	ctx = c
end

return Effects
