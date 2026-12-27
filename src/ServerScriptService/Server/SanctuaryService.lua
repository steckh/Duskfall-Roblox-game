--!strict
-- SanctuaryService
-- The lobbies for saved runs. Every 10 floors a run reaches a rest site; a
-- hero who chooses to leave there is sent to the lobby for that depth, with
-- the run saved (RunManager:SuspendRun). Each depth has its own lobby and its
-- own look, so heroes only meet others about as deep as they are. Each is the
-- lair of a boss slain there long ago, with the heroes' camp moved in around
-- the body (LairDesigns builds them, LairService pays what's hidden there):
--   band 1 (saved at floor 10)    Lantern Hollow    the Bone Lord's mined-out ossuary
--   band 2 (saved at floor 20)    Frostspire Refuge the Lich's frozen nave
--   band 3 (saved at floor 30)    Ember Sanctum     the Nightmare's hall over lava
--   band 4 (saved at floor 40)    Sunken Grove      the flooded cave the Titan sat down in
--   band 5 (saved at floor 50)    Starfall Reach    the Archmage's observatory in the void
--   band 6 (floor 60 and deeper)  The Hollow Throne the Brute Chieftain's court of bone
-- Each lobby is also a HOME: a hero who has cleared floor 10 lives in Lantern
-- Hollow instead of the castle, one who has cleared 20 in Frostspire Refuge,
-- and so on (SanctuaryService.homeBand). Every lobby has the castle's
-- stations (heroes, forge, Soul Tree, smith, store) and a portal that resumes
-- a saved run or begins a new one. The castle is for heroes still below 10.
-- While a run is saved the upgrades stay locked until it's finished.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Net = require(ReplicatedStorage.Shared.Net)
local Classes = require(ReplicatedStorage.Shared.Classes)
local LairKit = require(script.Parent.LairKit)
local LairDesigns = require(script.Parent.LairDesigns)
local LairService = require(script.Parent.LairService)
local TrophyService = require(script.Parent.TrophyService)
local SceneOptimizer = require(script.Parent.SceneOptimizer)

local SanctuaryService = {}
local services

SanctuaryService.NAMES = { "Lantern Hollow", "Frostspire Refuge", "Ember Sanctum", "Sunken Grove", "Starfall Reach", "The Hollow Throne" }
local BANDS = #SanctuaryService.NAMES

function SanctuaryService.bandFor(floor: number): number
	return math.clamp(math.floor(floor / 10), 1, BANDS)
end

-- the deepest floor a hero has cleared (older saves only know the deepest
-- floor reached, which means the one before it was cleared)
function SanctuaryService.clearedOf(profile): number
	if not profile then return 0 end
	return math.max(profile.Cleared or 0, (profile.BestFloor or 0) - 1)
end

-- which lobby is home: 0 is the castle
function SanctuaryService.homeBand(profile): number
	return math.clamp(math.floor(SanctuaryService.clearedOf(profile) / 10), 0, BANDS)
end

local built: { [number]: { model: Model, spawn: CFrame } } = {}

local function P(parent: Instance, props): BasePart
	local p = Instance.new(props.Shape and "Part" or "Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for k, v in props do
		if k ~= "Light" and k ~= "Fire" then (p :: any)[k] = v end
	end
	if props.Light then
		local l = Instance.new("PointLight")
		l.Color = props.Light[1]; l.Range = props.Light[2]; l.Brightness = props.Light[3] or 1.5
		l.Shadows = false
		l.Parent = p
	end
	if props.Fire then
		local f = Instance.new("Fire")
		f.Color = props.Fire[1]; f.SecondaryColor = props.Fire[2]; f.Size = props.Fire[3] or 6; f.Heat = 8
		f.Parent = p
	end
	p.Parent = parent
	return p
end

local function prompt(part: BasePart, action: string, object: string, kind: string)
	local pr = Instance.new("ProximityPrompt")
	pr.ActionText = action
	pr.ObjectText = object
	pr.HoldDuration = kind == "abandon" and 1.5 or 0.4
	pr.MaxActivationDistance = 12
	pr.RequiresLineOfSight = false
	pr.Parent = part
	pr.Triggered:Connect(function(player)
		SanctuaryService:HandleAction(player, kind)
	end)
end

-- each lobby's air: what drifts through it
local AMBIENT = {
	{ Color3.fromRGB(255, 170, 80), "embers" },
	{ Color3.fromRGB(235, 245, 255), "snow" },
	{ Color3.fromRGB(255, 110, 40), "embers" },
	{ Color3.fromRGB(150, 255, 170), "fireflies" },
	{ Color3.fromRGB(210, 200, 255), "motes" },
	{ Color3.fromRGB(180, 170, 170), "ash" },
}
-- `air` is where they hang: a CFrame and size from the lair's design
local function ambient(m: Model, o: CFrame, band: number, air: { any })
	local a = AMBIENT[band]
	if not a then return end
	local src = P(m, { Name = "Air", Size = air[2], CFrame = o * air[1],
		Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false })
	local e = Instance.new("ParticleEmitter")
	e.Color = ColorSequence.new(a[1])
	e.LightEmission = (a[2] == "snow" or a[2] == "ash") and 0.2 or 1
	e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	e.Rate = 14
	e.Lifetime = NumberRange.new(6, 10)
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.2, 0.2), NumberSequenceKeypoint.new(0.8, 0.3), NumberSequenceKeypoint.new(1, 1) })
	if a[2] == "snow" or a[2] == "ash" then
		e.EmissionDirection = Enum.NormalId.Bottom; e.Speed = NumberRange.new(2, 4)
		e.Size = NumberSequence.new(0.35); e.SpreadAngle = Vector2.new(25, 25)
	elseif a[2] == "embers" then
		e.EmissionDirection = Enum.NormalId.Top; e.Speed = NumberRange.new(2, 5); e.Acceleration = Vector3.new(0, 0.6, 0)
		e.Size = NumberSequence.new(0.22, 0); e.SpreadAngle = Vector2.new(30, 30)
	else
		e.Speed = NumberRange.new(0.4, 1.4); e.SpreadAngle = Vector2.new(180, 180)
		e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(0.5, 0.45), NumberSequenceKeypoint.new(1, 0.3) })
		e.RotSpeed = NumberRange.new(-40, 40)
	end
	e.Parent = src
end

-- the castle's stations, in every lobby (each lair's design says where)
-- kind (Hub:HandleInteract), sign, glow colour
local STATION_KINDS = {
	{ kind = "hero", sign = "Heroes — press E", color = Color3.fromRGB(120, 180, 255) },
	{ kind = "forge", sign = "⚒ Forge — press E", color = Color3.fromRGB(255, 150, 60) },
	{ kind = "soultree", sign = "Soul Tree — press E", color = Color3.fromRGB(140, 220, 255) },
	{ kind = "smith", sign = "⚒ Smith — press E", color = Color3.fromRGB(255, 205, 130) },
	{ kind = "store", sign = "STORE", color = Color3.fromRGB(255, 205, 90) },
}
local stationParts: { BasePart } = {}

local function sign(at: BasePart, text: string, color: Color3, offset: number)
	local bb = Instance.new("BillboardGui"); bb.Size = UDim2.new(0, 190, 0, 46); bb.StudsOffset = Vector3.new(0, offset, 0)
	bb.AlwaysOnTop = false; bb.MaxDistance = 70; bb.Adornee = at; bb.Parent = at
	local lbl = Instance.new("TextLabel"); lbl.BackgroundTransparency = 1; lbl.Size = UDim2.fromScale(1, 1)
	lbl.Font = Enum.Font.Fondamento; lbl.TextSize = 22; lbl.TextColor3 = color:Lerp(Color3.new(1, 1, 1), 0.35)
	lbl.TextStrokeTransparency = 0.35; lbl.Text = text; lbl.Parent = bb
end

-- ===== station props: each one shows what it is for =========================
-- Every builder works in the station's own frame `f` (origin on the ground,
-- -Z toward whoever walks up to it) and returns the part players interact with.
local rad = math.rad
local STONE = { Material = Enum.Material.Slate, Color = Color3.fromRGB(78, 72, 82) }
local OAK = { Material = Enum.Material.Wood, Color = Color3.fromRGB(96, 66, 42) }
local IRON = { Material = Enum.Material.Metal, Color = Color3.fromRGB(58, 58, 64) }
local BRASS = { Material = Enum.Material.Metal, Color = Color3.fromRGB(200, 160, 84) }

local function part(m: Model, name: string, size: Vector3, cf: CFrame, style, extra): BasePart
	local t = { Name = name, Size = size, CFrame = cf }
	for k, v in style do t[k] = v end
	if extra then for k, v in extra do t[k] = v end end
	return P(m, t)
end
local NOHIT = { CanCollide = false, CanQuery = false, CanTouch = false }
local function nohit(extra)
	local t = { CanCollide = false, CanQuery = false, CanTouch = false }
	if extra then for k, v in extra do t[k] = v end end
	return t
end
local function glow(color: Color3, extra)
	local t = nohit(extra)
	t.Material = Enum.Material.Neon; t.Color = color; t.CastShadow = false
	return t
end

-- Heroes: an armour stand in the hero's steel, flanked by a banner
local function heroStation(m: Model, f: CFrame, col: Color3): BasePart
	local base = part(m, "Station", Vector3.new(5, 1.2, 4), f * CFrame.new(0, 0.6, 0), STONE)
	part(m, "StationTrim", Vector3.new(5.3, 0.3, 4.3), f * CFrame.new(0, 1.25, 0), BRASS, NOHIT)
	local s = f * CFrame.new(0, 1.4, 0)
	part(m, "StandPole", Vector3.new(0.35, 4.6, 0.35), s * CFrame.new(0, 2.3, 0.2), OAK)
	local steel = { Material = Enum.Material.Metal, Color = Color3.fromRGB(150, 152, 160) }
	part(m, "Breastplate", Vector3.new(2.2, 2.2, 1.2), s * CFrame.new(0, 3.6, 0), steel, NOHIT)
	part(m, "Tabard", Vector3.new(1.4, 2.4, 0.15), s * CFrame.new(0, 3.1, -0.66), { Material = Enum.Material.Fabric, Color = col:Lerp(Color3.new(0, 0, 0), 0.35) }, NOHIT)
	for _, x in { -1.35, 1.35 } do
		part(m, "Pauldron", Vector3.new(1.2, 0.9, 1.4), s * CFrame.new(x, 4.65, 0) * CFrame.Angles(0, 0, rad(x > 0 and -18 or 18)), steel, NOHIT)
	end
	part(m, "Helm", Vector3.new(1.3, 1.4, 1.3), s * CFrame.new(0, 5.5, 0), steel, nohit({ Shape = Enum.PartType.Ball }))
	part(m, "Visor", Vector3.new(0.9, 0.18, 0.2), s * CFrame.new(0, 5.5, -0.62), glow(col))
	part(m, "Plume", Vector3.new(0.3, 1.1, 1.3), s * CFrame.new(0, 6.4, 0.2), { Material = Enum.Material.Fabric, Color = col }, NOHIT)
	-- a sword and shield leaning on the stand
	part(m, "Blade", Vector3.new(0.25, 3.2, 0.5), s * CFrame.new(1.6, 1.7, -0.6) * CFrame.Angles(0, 0, rad(-12)), steel, NOHIT)
	part(m, "Hilt", Vector3.new(1.1, 0.25, 0.3), s * CFrame.new(1.95, 3.35, -0.6) * CFrame.Angles(0, 0, rad(-12)), BRASS, NOHIT)
	part(m, "Shield", Vector3.new(0.3, 2.4, 2.4), s * CFrame.new(-1.7, 1.3, -0.4) * CFrame.Angles(0, rad(80), rad(8)),
		{ Material = Enum.Material.Wood, Color = col:Lerp(Color3.new(0, 0, 0), 0.4) }, nohit({ Shape = Enum.PartType.Cylinder }))
	part(m, "ShieldBoss", Vector3.new(0.4, 0.9, 0.9), s * CFrame.new(-1.75, 1.3, -0.45) * CFrame.Angles(0, rad(80), rad(8)), BRASS, nohit({ Shape = Enum.PartType.Cylinder }))
	-- banner on a pole behind
	part(m, "BannerPole", Vector3.new(0.3, 8, 0.3), f * CFrame.new(2.6, 4, 1.6), OAK)
	part(m, "BannerBar", Vector3.new(2.4, 0.2, 0.2), f * CFrame.new(1.5, 7.7, 1.6), OAK, NOHIT)
	part(m, "Banner", Vector3.new(2.1, 3.4, 0.1), f * CFrame.new(1.5, 5.9, 1.6), { Material = Enum.Material.Fabric, Color = col:Lerp(Color3.new(0, 0, 0), 0.25) }, NOHIT)
	part(m, "BannerSigil", Vector3.new(0.7, 0.7, 0.12), f * CFrame.new(1.5, 6.2, 1.55) * CFrame.Angles(0, 0, rad(45)), glow(col:Lerp(Color3.new(1, 1, 1), 0.3)))
	return base
end

-- Forge: a brick hearth of live coals under an iron hood, with an anvil
local function forgeStation(m: Model, f: CFrame, col: Color3): BasePart
	local BRICK = { Material = Enum.Material.Brick, Color = Color3.fromRGB(96, 62, 54) }
	local hearth = part(m, "Station", Vector3.new(5, 2.6, 3.6), f * CFrame.new(0, 1.3, 0.6), BRICK)
	part(m, "HearthLip", Vector3.new(5.4, 0.4, 4), f * CFrame.new(0, 2.8, 0.6), STONE, NOHIT)
	local coals = part(m, "Coals", Vector3.new(3.4, 0.3, 2.4), f * CFrame.new(0, 3.05, 0.6), glow(Color3.fromRGB(220, 80, 26)))
	local fire = Instance.new("Fire"); fire.Size = 3; fire.Heat = 6; fire.Color = Color3.fromRGB(255, 150, 50); fire.SecondaryColor = Color3.fromRGB(255, 60, 10); fire.Parent = coals
	local l = Instance.new("PointLight"); l.Color = col; l.Range = 18; l.Brightness = 2.2; l.Parent = coals
	for k = 1, 8 do
		local hot = k % 3 == 0
		part(m, "Coal", Vector3.one * (0.45 + (k % 3) * 0.12), f * CFrame.new(-1.4 + (k % 4) * 0.9, 3.25, 0.1 + math.floor(k / 4) * 0.8),
			hot and glow(Color3.fromRGB(255, 100, 30)) or { Material = Enum.Material.Basalt, Color = Color3.fromRGB(30, 28, 30) }, nohit({ Shape = Enum.PartType.Ball }))
	end
	-- back wall, hood and chimney
	part(m, "ForgeBack", Vector3.new(5, 4.5, 1), f * CFrame.new(0, 4.6, 2.6), BRICK)
	for k, w in { 5.4, 4.2, 3 } do
		part(m, "Hood", Vector3.new(w, 0.9, 3.4 - k * 0.5), f * CFrame.new(0, 6.4 + k * 0.85, 1.5 + k * 0.2), IRON, NOHIT)
	end
	part(m, "Chimney", Vector3.new(1.8, 3, 1.8), f * CFrame.new(0, 10.4, 2.2), BRICK, NOHIT)
	for _, x in { -2.5, 2.5 } do part(m, "HoodPost", Vector3.new(0.3, 3.8, 0.3), f * CFrame.new(x, 4.9, -0.9), IRON, NOHIT) end
	-- the anvil in front, a glowing bar on its face
	local a = f * CFrame.new(-2.6, 0, -2.6) * CFrame.Angles(0, rad(25), 0)
	part(m, "AnvilStump", Vector3.new(1.4, 2, 2), a * CFrame.new(0, 0.7, 0) * CFrame.Angles(0, 0, rad(90)), OAK, { Shape = Enum.PartType.Cylinder })
	part(m, "AnvilWaist", Vector3.new(1, 0.6, 0.8), a * CFrame.new(0, 1.7, 0), IRON)
	part(m, "AnvilFace", Vector3.new(2.4, 0.5, 1.1), a * CFrame.new(0.1, 2.2, 0), IRON)
	part(m, "AnvilHorn", Vector3.new(1, 0.5, 1.1), a * CFrame.new(-1.6, 2.2, 0) * CFrame.Angles(0, rad(180), rad(90)), IRON)
	part(m, "HotBar", Vector3.new(1.3, 0.18, 0.3), a * CFrame.new(0.2, 2.55, 0), glow(Color3.fromRGB(255, 150, 60)))
	-- a quench bucket
	part(m, "Bucket", Vector3.new(1.4, 1.5, 1.5), f * CFrame.new(2.9, 0.7, -1.8) * CFrame.Angles(0, 0, rad(90)), OAK, { Shape = Enum.PartType.Cylinder })
	part(m, "BucketWater", Vector3.new(0.1, 1.2, 1.2), f * CFrame.new(2.9, 1.45, -1.8) * CFrame.Angles(0, 0, rad(90)),
		{ Material = Enum.Material.Glass, Color = Color3.fromRGB(50, 90, 110), Transparency = 0.2 }, nohit({ Shape = Enum.PartType.Cylinder }))
	return hearth
end

-- Soul Tree: a gnarled sapling whose leaves are glowing soul crystals
local function soulTreeStation(m: Model, f: CFrame, col: Color3): BasePart
	local base = part(m, "Station", Vector3.new(1.4, 5.5, 5.5), f * CFrame.new(0, 0.7, 0) * CFrame.Angles(0, 0, rad(90)), STONE, { Shape = Enum.PartType.Cylinder })
	part(m, "SoulRing", Vector3.new(0.2, 5.8, 5.8), f * CFrame.new(0, 1.42, 0) * CFrame.Angles(0, 0, rad(90)), glow(col, { Transparency = 0.35 }), { Shape = Enum.PartType.Cylinder })
	part(m, "Soil", Vector3.new(0.3, 4.6, 4.6), f * CFrame.new(0, 1.5, 0) * CFrame.Angles(0, 0, rad(90)), { Material = Enum.Material.Ground, Color = Color3.fromRGB(46, 40, 50) }, nohit({ Shape = Enum.PartType.Cylinder }))
	local BARK = { Material = Enum.Material.Wood, Color = Color3.fromRGB(70, 56, 78) }
	-- a twisting trunk: segments that lean back and forth as they rise
	local y, x = 1.5, 0
	for k = 1, 4 do
		local lean = (k % 2 == 0) and 10 or -8
		part(m, "Trunk", Vector3.new(1.2 - k * 0.15, 2.1, 1.2 - k * 0.15), f * CFrame.new(x, y + 0.8, 0) * CFrame.Angles(0, 0, rad(lean)), BARK)
		x += math.sin(rad(-lean)) * 0.8
		y += 1.55
	end
	-- roots
	for k = 0, 4 do
		local a = rad(k * 72 + 20)
		part(m, "Root", Vector3.new(0.5, 0.45, 2), f * CFrame.new(math.cos(a) * 1, 1.65, math.sin(a) * 1) * CFrame.Angles(0, -a + rad(90), rad(-14)), BARK, NOHIT)
	end
	-- branches ending in crystal leaves
	local top = f * CFrame.new(x, y, 0)
	local leaves = {
		{ -2, 1.2, 0.4, 1.0 }, { 2.1, 1.4, -0.3, 1.1 }, { 0.3, 2.6, 0.2, 1.3 }, { -1.2, 2.2, -1.1, 0.8 },
		{ 1.3, 0.6, 1.2, 0.8 }, { -0.6, 0.9, 1.6, 0.7 }, { 1.0, 2.0, -1.4, 0.7 },
	}
	for _, lf in leaves do
		local tip = top * CFrame.new(lf[1], lf[2], lf[3])
		local from = top.Position
		local mid = (from + tip.Position) / 2
		local len = (tip.Position - from).Magnitude
		part(m, "Branch", Vector3.new(0.3, 0.3, len), CFrame.lookAt(mid, tip.Position), BARK, NOHIT)
		-- a pointed crystal: a slim shard with a smaller one beside it
		local sz = lf[4]
		local deep = col:Lerp(Color3.fromRGB(30, 90, 170), 0.45)
		local tilt = tip * CFrame.Angles(rad(lf[3] * 18), 0, rad(-lf[1] * 16))
		part(m, "SoulCrystal", Vector3.new(0.32 * sz, 1.3 * sz, 0.32 * sz), tilt * CFrame.new(0, 0.3 * sz, 0) * CFrame.Angles(0, rad(45), 0), glow(deep))
		part(m, "SoulCrystal", Vector3.new(0.22 * sz, 0.8 * sz, 0.22 * sz), tilt * CFrame.new(0.25 * sz, 0.05, 0.1) * CFrame.Angles(0, rad(45), rad(-25)), glow(deep:Lerp(Color3.fromRGB(120, 60, 200), 0.3)))
	end
	local heart = part(m, "SoulHeart", Vector3.new(1, 1, 1), top * CFrame.new(0, 0.6, 0) * CFrame.Angles(rad(45), rad(45), 0), glow(Color3.fromRGB(220, 245, 255)))
	local l = Instance.new("PointLight"); l.Color = col; l.Range = 18; l.Brightness = 2; l.Parent = heart
	local motes = Instance.new("ParticleEmitter")
	motes.Texture = "rbxasset://textures/particles/sparkles_main.dds"; motes.Color = ColorSequence.new(col)
	motes.LightEmission = 1; motes.Size = NumberSequence.new(0.25, 0); motes.Rate = 6
	motes.Lifetime = NumberRange.new(2, 3.5); motes.Speed = NumberRange.new(0.4, 1); motes.SpreadAngle = Vector2.new(180, 180)
	motes.Parent = heart
	return base
end

-- Smith: a market stall under a striped awning, wares on the counter
local function smithStation(m: Model, f: CFrame, col: Color3): BasePart
	local counter = part(m, "Station", Vector3.new(6, 2.6, 2.2), f * CFrame.new(0, 1.3, -0.4), { Material = Enum.Material.WoodPlanks, Color = Color3.fromRGB(110, 76, 46) })
	part(m, "CounterTop", Vector3.new(6.4, 0.3, 2.6), f * CFrame.new(0, 2.75, -0.4), OAK)
	for _, x in { -2.9, 2.9 } do
		for _, z in { -1.4, 2 } do part(m, "StallPost", Vector3.new(0.35, 6.4, 0.35), f * CFrame.new(x, 3.2, z), OAK) end
	end
	part(m, "StallBack", Vector3.new(6, 4, 0.3), f * CFrame.new(0, 2, 2), { Material = Enum.Material.WoodPlanks, Color = Color3.fromRGB(86, 60, 38) })
	-- the awning: alternating stripes sloping toward the front
	local A, B = col:Lerp(Color3.fromRGB(150, 40, 30), 0.6), Color3.fromRGB(226, 214, 190)
	for k = 0, 5 do
		part(m, "Awning", Vector3.new(1.05, 0.15, 4.4), f * CFrame.new(-2.62 + k * 1.05, 6.6, 0.3) * CFrame.Angles(rad(-14), 0, 0),
			{ Material = Enum.Material.Fabric, Color = k % 2 == 0 and A or B }, NOHIT)
	end
	part(m, "AwningValance", Vector3.new(6.4, 0.5, 0.1), f * CFrame.new(0, 6.0, -1.85), { Material = Enum.Material.Fabric, Color = A }, NOHIT)
	-- wares: a sword, a helm and a round shield on the counter
	local steel = { Material = Enum.Material.Metal, Color = Color3.fromRGB(170, 172, 182) }
	part(m, "WareBlade", Vector3.new(3, 0.12, 0.4), f * CFrame.new(-1.3, 3, -0.6) * CFrame.Angles(0, rad(15), 0), steel, NOHIT)
	part(m, "WareHilt", Vector3.new(0.25, 0.25, 1), f * CFrame.new(0.2, 3, -0.2) * CFrame.Angles(0, rad(15), 0), BRASS, NOHIT)
	part(m, "WareHelm", Vector3.new(1.1, 1.1, 1.1), f * CFrame.new(1.5, 3.45, -0.3), steel, nohit({ Shape = Enum.PartType.Ball }))
	part(m, "WareHelmBand", Vector3.new(1.2, 0.2, 1.2), f * CFrame.new(1.5, 3.25, -0.3), BRASS, NOHIT)
	part(m, "WareShield", Vector3.new(0.25, 2.2, 2.2), f * CFrame.new(-1.6, 3.6, 1.7) * CFrame.Angles(0, rad(90), 0),
		{ Material = Enum.Material.Wood, Color = col:Lerp(Color3.new(0, 0, 0), 0.5) }, nohit({ Shape = Enum.PartType.Cylinder }))
	-- a lantern hanging from the awning
	part(m, "LanternChain", Vector3.new(0.08, 0.9, 0.08), f * CFrame.new(2.3, 5.9, -1.3), IRON, NOHIT)
	local lan = part(m, "Lantern", Vector3.new(0.6, 0.8, 0.6), f * CFrame.new(2.3, 5.1, -1.3), glow(Color3.fromRGB(255, 200, 120)))
	local l = Instance.new("PointLight"); l.Color = Color3.fromRGB(255, 200, 130); l.Range = 14; l.Brightness = 1.6; l.Parent = lan
	return counter
end

-- Store: a merchant's open treasure chest under a royal canopy
local function storeStation(m: Model, f: CFrame, col: Color3): BasePart
	local VELVET = { Material = Enum.Material.Fabric, Color = Color3.fromRGB(92, 40, 120) }
	part(m, "Dais", Vector3.new(1, 6, 6), f * CFrame.new(0, 0.5, 0) * CFrame.Angles(0, 0, rad(90)), STONE, { Shape = Enum.PartType.Cylinder })
	part(m, "Rug", Vector3.new(0.1, 5.4, 5.4), f * CFrame.new(0, 1.05, 0) * CFrame.Angles(0, 0, rad(90)), VELVET, nohit({ Shape = Enum.PartType.Cylinder }))
	local chest = part(m, "Station", Vector3.new(3.4, 1.8, 2.2), f * CFrame.new(0, 2, 0.4), { Material = Enum.Material.Wood, Color = Color3.fromRGB(120, 70, 36) })
	for _, x in { -1.2, 0, 1.2 } do part(m, "ChestBand", Vector3.new(0.25, 1.85, 2.3), f * CFrame.new(x, 2, 0.4), BRASS, NOHIT) end
	-- the lid tipped open, gold spilling out
	part(m, "ChestLid", Vector3.new(3.5, 0.4, 2.3), f * CFrame.new(0, 3.6, 1.55) * CFrame.Angles(rad(-70), 0, 0), { Material = Enum.Material.Wood, Color = Color3.fromRGB(120, 70, 36) }, NOHIT)
	local gold = part(m, "Gold", Vector3.new(3, 0.5, 1.8), f * CFrame.new(0, 2.95, 0.4), glow(Color3.fromRGB(255, 200, 70)))
	local l = Instance.new("PointLight"); l.Color = Color3.fromRGB(255, 200, 90); l.Range = 18; l.Brightness = 2.4; l.Parent = gold
	local GOLDC = { Material = Enum.Material.Metal, Color = Color3.fromRGB(240, 190, 70) }
	for k = 1, 9 do
		local a = rad(k * 47)
		local r = 1.2 + (k % 3) * 0.35
		part(m, "Coin", Vector3.new(0.12, 0.6, 0.6), f * CFrame.new(math.cos(a) * r, 1.1 + (k % 2) * 0.12, -1.2 + math.sin(a) * 0.6) * CFrame.Angles(0, 0, rad(90)),
			GOLDC, nohit({ Shape = Enum.PartType.Cylinder }))
	end
	for k = 0, 2 do part(m, "CoinStack", Vector3.new(0.8 - k * 0.1, 0.7, 0.7), f * CFrame.new(1.9, 1.4 + k * 0.4, -0.8) * CFrame.Angles(0, 0, rad(90)), GOLDC, { Shape = Enum.PartType.Cylinder }) end
	local gem = part(m, "Gem", Vector3.new(0.8, 0.8, 0.8), f * CFrame.new(-0.6, 3.5, 0.3) * CFrame.Angles(rad(45), rad(30), 0), glow(Color3.fromRGB(110, 230, 160)))
	-- the canopy: four gilt posts and a velvet roof
	for _, x in { -2.6, 2.6 } do
		for _, z in { -2.2, 2.2 } do part(m, "CanopyPost", Vector3.new(0.3, 6.4, 0.3), f * CFrame.new(x, 4.2, z), BRASS) end
	end
	part(m, "CanopyRoof", Vector3.new(6, 0.3, 5.2), f * CFrame.new(0, 7.5, 0), VELVET, NOHIT)
	part(m, "CanopyPeak", Vector3.new(4, 1.2, 3.4), f * CFrame.new(0, 8.2, 0), VELVET, NOHIT)
	part(m, "CanopyTrim", Vector3.new(6.2, 0.25, 5.4), f * CFrame.new(0, 7.3, 0), BRASS, NOHIT)
	part(m, "CanopyFinial", Vector3.new(0.7, 0.7, 0.7), f * CFrame.new(0, 9.1, 0), glow(col), { Shape = Enum.PartType.Ball })
	local sparkle = Instance.new("ParticleEmitter")
	sparkle.Texture = "rbxasset://textures/particles/sparkles_main.dds"; sparkle.Color = ColorSequence.new(Color3.fromRGB(255, 220, 120))
	sparkle.LightEmission = 1; sparkle.Size = NumberSequence.new(0.3, 0); sparkle.Rate = 8
	sparkle.Lifetime = NumberRange.new(0.8, 1.6); sparkle.Speed = NumberRange.new(1, 2.5); sparkle.SpreadAngle = Vector2.new(40, 40)
	sparkle.Parent = gold
	return chest
end

-- the smith himself behind the counter: the castle's, without his hammer. He
-- is built a moment after the server starts, so this waits for him.
local function smithKeeper(m: Model, f: CFrame)
	local hub = workspace:FindFirstChild("Hub")
	local smith = hub and hub:WaitForChild("Smith", 30)
	if not smith then return end
	local npc = smith:Clone()
	local CollectionService = game:GetService("CollectionService")
	CollectionService:RemoveTag(npc, "SmithNPC")
	for _, n in { "HammerHead", "HammerHaft" } do
		local p = npc:FindFirstChild(n)
		if p then p:Destroy() end
	end
	local root = npc:FindFirstChild("HumanoidRootPart") :: BasePart
	local hum = npc:FindFirstChildOfClass("Humanoid") :: Humanoid
	root:SetAttribute("HubInteract", nil) -- the counter answers for the stall
	local own = npc:FindFirstChild("Head") and npc.Head:FindFirstChildOfClass("BillboardGui")
	if own then own:Destroy() end -- and the stall has its own sign
	npc:SetAttribute("BubbleHeight", 7)
	-- a little smaller than at his anvil, so his face clears the awning
	local FIT = 0.88
	local hip = (hum.HipHeight + root.Size.Y / 2) * FIT
	npc:ScaleTo(FIT)
	npc:PivotTo(f * CFrame.new(0, hip, 1.3))
	npc.Parent = m
end

local STATION_BUILD = { hero = heroStation, forge = forgeStation, soultree = soulTreeStation, smith = smithStation, store = storeStation }
local SIGN_HEIGHT = { hero = 8.2, forge = 9.4, soultree = 9.2, smith = 8.2, store = 10.2 }

local function stations(m: Model, o: CFrame, spots: { [string]: CFrame })
	for _, k in STATION_KINDS do
		local f = o * spots[k.kind]
		local main = STATION_BUILD[k.kind](m, f, k.color)
		if k.kind == "store" then
			-- the Robux merchant: a prompt (Hub hooks every "StorePrompt")
			local pp = Instance.new("ProximityPrompt")
			pp.Name = "OpenStore"; pp.ActionText = "Open the Store"; pp.ObjectText = "Robux Merchant"
			pp.MaxActivationDistance = 14; pp.RequiresLineOfSight = false
			pp.Parent = main
			game:GetService("CollectionService"):AddTag(pp, "StorePrompt")
		else
			main:SetAttribute("HubInteract", k.kind)
			table.insert(stationParts, main)
			if k.kind == "smith" then task.spawn(smithKeeper, m, f) end
		end
		-- the sign floats over the station on an invisible anchor
		local anchor = part(m, "StationSign", Vector3.new(0.2, 0.2, 0.2), f * CFrame.new(0, SIGN_HEIGHT[k.kind], 0),
			{ Transparency = 1 }, NOHIT)
		sign(anchor, k.sign, k.color, 0)
	end
end

-- the stations in every lobby built so far (Hub:HandleInteract looks here too)
function SanctuaryService:Stations(): { BasePart }
	return stationParts
end

-- the portal and the shrine every lobby has, in its own colours
local PORTAL_COLOR = { Color3.fromRGB(255, 180, 90), Color3.fromRGB(120, 210, 255), Color3.fromRGB(255, 100, 50),
	Color3.fromRGB(110, 255, 210), Color3.fromRGB(190, 160, 255), Color3.fromRGB(230, 50, 60) }

local function build(band: number)
	if built[band] then return built[band] end
	local m = Instance.new("Model")
	m.Name = "Sanctuary" .. band
	local o = CFrame.new(-6000, 400, (band - 2) * 600)
	local lair = LairDesigns[band](LairKit.new(m, o, 7001 + band * 977))
	local spawn, portalAt, shrineAt = o * lair.spawn, o * lair.portal, o * lair.shrine
	ambient(m, o, band, lair.air)
	stations(m, o, lair.stations)
	table.insert(stationParts, TrophyService.place(m, o * lair.trophies))
	LairService.wire(band, lair, function() return services end)
	local c = PORTAL_COLOR[band]
	-- the descent portal
	P(m, { Name = "PortalBase", Size = Vector3.new(12, 1, 6), CFrame = portalAt * CFrame.new(0, 0.5, 0), Material = Enum.Material.Slate, Color = Color3.fromRGB(50, 46, 52) })
	for _, x in { -5, 5 } do
		P(m, { Name = "PortalPillar", Size = Vector3.new(1.6, 14, 1.6), CFrame = portalAt * CFrame.new(x, 7, 0), Material = Enum.Material.Slate, Color = Color3.fromRGB(60, 56, 64) })
	end
	P(m, { Name = "PortalLintel", Size = Vector3.new(12, 1.6, 1.8), CFrame = portalAt * CFrame.new(0, 14.4, 0), Material = Enum.Material.Slate, Color = Color3.fromRGB(60, 56, 64) })
	local veil = P(m, { Name = "Portal", Size = Vector3.new(8.4, 13, 0.4), CFrame = portalAt * CFrame.new(0, 7, 0), Material = Enum.Material.Neon,
		Color = c, Transparency = 0.35, CanCollide = false, Light = { c, 22, 2 } })
	prompt(veil, "Descend", "Resume your saved run, or begin a new one", "descend")
	-- the shrine where a run can be given up
	local shrine = P(m, { Name = "Shrine", Size = Vector3.new(4, 5, 4), CFrame = shrineAt * CFrame.new(0, 2.5, 0), Material = Enum.Material.Marble, Color = Color3.fromRGB(120, 112, 120) })
	P(m, { Name = "ShrineFlame", Size = Vector3.new(1.2, 1.2, 1.2), CFrame = shrineAt * CFrame.new(0, 5.8, 0), Material = Enum.Material.Neon,
		Color = Color3.fromRGB(200, 200, 220), CanCollide = false, Light = { Color3.fromRGB(220, 220, 240), 12, 1 } })
	prompt(shrine, "Abandon run", "End it here and take its Echoes", "abandon")
	-- lights and particles only near the camera, no touch checks: a lair is as
	-- big as a dungeon floor and phones feel it
	-- a camp has far more lamps to the yard than a dungeon room: at full strength
	-- they add up and burn pale stone out to yellow
	for _, d in m:GetDescendants() do
		if d:IsA("PointLight") then d.Brightness *= 0.5 end
	end
	SceneOptimizer.optimize(m)
	m:SetAttribute("Center", o.Position)
	-- a soft floor under everything, in case someone slips off an edge
	local net = P(m, { Name = "Net", Size = Vector3.new(420, 2, 420), CFrame = o * CFrame.new(0, -40, 0), Transparency = 1, CastShadow = false })
	net.Touched:Connect(function(hit)
		local pl = Players:GetPlayerFromCharacter(hit.Parent)
		local root = pl and pl.Character and pl.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root then root.CFrame = spawn end
	end)
	-- the all-time board, where the lair's design keeps a wall for it
	if services and services.LeaderboardService then
		-- (it asks Roblox for names, and a second hero must not start a second lair meanwhile)
		task.spawn(function() services.LeaderboardService:PlaceAt(o * lair.board, m) end)
	end
	m.Parent = workspace
	built[band] = { model = m, spawn = spawn }
	return built[band]
end

-- which floor's light a lair stands in (LightScenes picks a biome by floor);
-- the grove and the observatory want the violet dusk, not the ember biome
local LIGHT_FLOOR = { 10, 20, 30, 14, 15, 60 }

-- put a hero with a saved run into their depth's lobby
function SanctuaryService:SendTo(player: Player, band: number)
	band = math.clamp(band, 1, BANDS)
	local s = build(band)
	local character = player.Character
	local hum = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if hum then hum.MaxHealth = 100; hum.Health = 100; hum.WalkSpeed = 24 end
	if root then
		root.Anchored = false
		root.CFrame = s.spawn * CFrame.new(math.random(-6, 6), 0, math.random(-3, 3))
		root.AssemblyLinearVelocity = Vector3.zero
	end
	if services.LightingController then services.LightingController:ApplyCave(player, LIGHT_FLOOR[band]) end
	services.PlayerManager:ApplyHeroLook(player)
	SanctuaryService:PushInfo(player)
	-- again shortly, for a client still loading in (a rejoin lands here)
	for _, t in { 1, 3 } do
		task.delay(t, function()
			if player.Parent and not services.RunManager:GetRunState(player) then SanctuaryService:PushInfo(player) end
		end)
	end
end

-- tell the client what's saved, so it can show the lobby panel
function SanctuaryService:PushInfo(player: Player)
	local saved = services.RunManager:GetSavedRun(player)
	if not saved then return end
	local band = SanctuaryService.bandFor(saved.Floor or 10)
	local class = Classes[saved.ClassId]
	Net:Get(Net.Names.SanctuaryInfo):FireClient(player, {
		band = band, name = SanctuaryService.NAMES[band],
		floor = saved.Floor, level = saved.Level, gold = saved.Gold, worth = services.RunManager:SavedWorth(player),
		prestige = services.PrestigeService:InfoFor(player, saved),
		className = class and class.Name or saved.ClassId,
	})
end

function SanctuaryService:HandleAction(player: Player, kind: string)
	if services.RunManager:GetRunState(player) then return end
	if kind == "descend" then
		if services.RunManager:GetSavedRun(player) then
			services.RunManager:ResumeRun(player)
		else
			services.RunManager:StartRun(player, services.RunManager:GetSelectedClass(player), nil)
		end
		return
	end
	if not services.RunManager:GetSavedRun(player) then
		if kind == "abandon" then
			Net:Get(Net.Names.Notify):FireClient(player, { text = "You have no saved run to give up.", rarity = "Common" })
		end
		return
	end
	if kind == "resume" then
		services.RunManager:ResumeRun(player)
	elseif kind == "abandon" then
		services.RunManager:AbandonSavedRun(player)
	else
		local mark = services.RunManager.prestigeMark(kind)
		if mark then services.RunManager:PrestigeSavedRun(player, mark) end
	end
end

-- for building a lobby in Studio to look at it (no player needed)
function SanctuaryService._build(band: number, s)
	services = services or s
	return build(band)
end

function SanctuaryService:Init(s)
	services = s
	Net:Get(Net.Names.SanctuaryAction).OnServerEvent:Connect(function(player, kind)
		if typeof(kind) == "string" then SanctuaryService:HandleAction(player, kind) end
	end)
end

return SanctuaryService
