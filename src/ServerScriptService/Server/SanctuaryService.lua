--!strict
-- SanctuaryService
-- The lobbies for saved runs. Every 10 floors a run reaches a rest site; a
-- hero who chooses to leave there is sent to the lobby for that depth, with
-- the run saved (RunManager:SuspendRun). Each depth has its own lobby and its
-- own look, so heroes only meet others about as deep as they are:
--   band 1 (saved at floor 10)    Lantern Hollow    a lantern-lit cave camp
--   band 2 (saved at floor 20)    Frostspire Refuge a frozen crystal shrine
--   band 3 (saved at floor 30)    Ember Sanctum     an obsidian hall over lava
--   band 4 (saved at floor 40)    Sunken Grove      a flooded glade of giant mushrooms
--   band 5 (saved at floor 50)    Starfall Reach    an observatory floating in the void
--   band 6 (floor 60 and deeper)  The Hollow Throne a bone colonnade under a red moon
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

local function ring(n: number, radius: number, fn: (i: number, cf: CFrame) -> ())
	for i = 1, n do
		local a = (i / n) * math.pi * 2
		fn(i, CFrame.new(math.cos(a) * radius, 0, math.sin(a) * radius) * CFrame.Angles(0, -a + math.pi / 2, 0))
	end
end

-- ===== the three lobbies =====
local DESIGNS = {}

-- Lantern Hollow: a warm wooden camp in a round cave, tents around a fire
DESIGNS[1] = function(m: Model, o: CFrame)
	local stone, wood = Color3.fromRGB(78, 70, 64), Color3.fromRGB(110, 76, 46)
	P(m, { Name = "Floor", Size = Vector3.new(110, 2, 110), CFrame = o * CFrame.new(0, -1, 0), Material = Enum.Material.Slate, Color = stone })
	P(m, { Name = "Deck", Shape = Enum.PartType.Cylinder, Size = Vector3.new(1, 44, 44),
		CFrame = o * CFrame.new(0, 0.3, 0) * CFrame.Angles(0, 0, math.rad(90)), Material = Enum.Material.WoodPlanks, Color = wood })
	-- cave wall: a ring of tall leaning boulders
	ring(22, 52, function(i, cf)
		local h = 26 + (i % 3) * 8
		P(m, { Name = "Boulder", Size = Vector3.new(16, h, 10), CFrame = o * cf * CFrame.new(0, h / 2 - 2, 0) * CFrame.Angles(math.rad(-8), 0, 0),
			Material = Enum.Material.Rock, Color = stone:Lerp(Color3.new(0, 0, 0), (i % 4) * 0.06) })
	end)
	P(m, { Name = "Ceiling", Size = Vector3.new(120, 4, 120), CFrame = o * CFrame.new(0, 40, 0), Material = Enum.Material.Rock, Color = Color3.fromRGB(46, 42, 40) })
	-- the campfire
	P(m, { Name = "FireRing", Shape = Enum.PartType.Cylinder, Size = Vector3.new(1.4, 9, 9),
		CFrame = o * CFrame.new(0, 1.2, 0) * CFrame.Angles(0, 0, math.rad(90)), Material = Enum.Material.Cobblestone, Color = Color3.fromRGB(96, 90, 86) })
	P(m, { Name = "Embers", Size = Vector3.new(3, 1.2, 3), CFrame = o * CFrame.new(0, 2.2, 0), Material = Enum.Material.Neon,
		Color = Color3.fromRGB(255, 130, 40), CanCollide = false,
		Light = { Color3.fromRGB(255, 160, 80), 36, 2.4 }, Fire = { Color3.fromRGB(255, 150, 50), Color3.fromRGB(200, 60, 20), 7 } })
	-- logs to sit on, tents behind them
	ring(5, 11, function(_, cf)
		P(m, { Name = "Log", Shape = Enum.PartType.Cylinder, Size = Vector3.new(7, 2, 2), CFrame = o * cf * CFrame.new(0, 1.6, 0),
			Material = Enum.Material.Wood, Color = Color3.fromRGB(86, 60, 38) })
	end)
	ring(4, 30, function(i, cf)
		local cloth = ({ Color3.fromRGB(140, 60, 44), Color3.fromRGB(70, 96, 70), Color3.fromRGB(120, 100, 60), Color3.fromRGB(70, 70, 110) })[i]
		local w = Instance.new("WedgePart")
		w.Anchored = true; w.Size = Vector3.new(9, 7, 6); w.Material = Enum.Material.Fabric; w.Color = cloth
		w.CFrame = o * cf * CFrame.new(0, 3.5, -3); w.Parent = m
		local w2 = w:Clone(); w2.CFrame = o * cf * CFrame.new(0, 3.5, 3) * CFrame.Angles(0, math.pi, 0); w2.Parent = m
	end)
	-- lantern posts
	ring(8, 22, function(_, cf)
		P(m, { Name = "Post", Size = Vector3.new(0.8, 9, 0.8), CFrame = o * cf * CFrame.new(0, 4.5, 0), Material = Enum.Material.Wood, Color = wood })
		P(m, { Name = "Lantern", Size = Vector3.new(1.4, 1.8, 1.4), CFrame = o * cf * CFrame.new(0, 9.4, 0), Material = Enum.Material.Neon,
			Color = Color3.fromRGB(255, 196, 110), CanCollide = false, Light = { Color3.fromRGB(255, 190, 110), 20, 1.4 } })
	end)
	return o * CFrame.new(0, 3, 16), o * CFrame.new(0, 0, -40), o * CFrame.new(34, 0, -18)
end

-- Frostspire Refuge: an ice shrine ringed by crystal spires, blue light
DESIGNS[2] = function(m: Model, o: CFrame)
	local ice = Color3.fromRGB(170, 210, 235)
	P(m, { Name = "Floor", Size = Vector3.new(120, 2, 120), CFrame = o * CFrame.new(0, -1, 0), Material = Enum.Material.Glacier, Color = ice })
	P(m, { Name = "Dais", Shape = Enum.PartType.Cylinder, Size = Vector3.new(1.6, 34, 34),
		CFrame = o * CFrame.new(0, 0.4, 0) * CFrame.Angles(0, 0, math.rad(90)), Material = Enum.Material.Marble, Color = Color3.fromRGB(226, 236, 244) })
	P(m, { Name = "DaisInner", Shape = Enum.PartType.Cylinder, Size = Vector3.new(1.8, 18, 18),
		CFrame = o * CFrame.new(0, 0.6, 0) * CFrame.Angles(0, 0, math.rad(90)), Material = Enum.Material.Ice, Color = Color3.fromRGB(140, 200, 240) })
	-- tall crystal spires in a ring, leaning outward
	ring(14, 48, function(i, cf)
		local h = 30 + (i % 4) * 10
		P(m, { Name = "Spire", Size = Vector3.new(6, h, 6), CFrame = o * cf * CFrame.new(0, h / 2 - 2, 0) * CFrame.Angles(math.rad(10), math.rad(i * 25), 0),
			Material = Enum.Material.Ice, Color = Color3.fromRGB(150, 210, 245), Transparency = 0.15 })
		if i % 2 == 0 then
			P(m, { Name = "Glow", Size = Vector3.new(2, 2, 2), CFrame = o * cf * CFrame.new(0, 6, 4), Material = Enum.Material.Neon,
				Color = Color3.fromRGB(120, 220, 255), CanCollide = false, Light = { Color3.fromRGB(120, 210, 255), 26, 1.6 } })
		end
	end)
	-- the frozen brazier
	P(m, { Name = "Brazier", Shape = Enum.PartType.Cylinder, Size = Vector3.new(4, 6, 6),
		CFrame = o * CFrame.new(0, 3, 0) * CFrame.Angles(0, 0, math.rad(90)), Material = Enum.Material.Metal, Color = Color3.fromRGB(120, 140, 160) })
	P(m, { Name = "Coldfire", Size = Vector3.new(2.6, 1, 2.6), CFrame = o * CFrame.new(0, 5.4, 0), Material = Enum.Material.Neon,
		Color = Color3.fromRGB(140, 230, 255), CanCollide = false,
		Light = { Color3.fromRGB(150, 220, 255), 40, 2.2 }, Fire = { Color3.fromRGB(150, 230, 255), Color3.fromRGB(60, 120, 255), 6 } })
	-- snowdrifts and ice benches
	ring(6, 24, function(i, cf)
		if i % 2 == 0 then
			P(m, { Name = "Drift", Shape = Enum.PartType.Ball, Size = Vector3.new(12, 12, 12), CFrame = o * cf * CFrame.new(0, -3, 0),
				Material = Enum.Material.Snow, Color = Color3.fromRGB(240, 246, 250) })
		else
			P(m, { Name = "Bench", Size = Vector3.new(8, 1.6, 2.6), CFrame = o * cf * CFrame.new(0, 1.8, 0),
				Material = Enum.Material.Ice, Color = Color3.fromRGB(190, 225, 245) })
		end
	end)
	return o * CFrame.new(0, 3, 14), o * CFrame.new(0, 0, -38), o * CFrame.new(-32, 0, -20)
end

-- Ember Sanctum: a dark obsidian hall with lava channels and red light
DESIGNS[3] = function(m: Model, o: CFrame)
	local obsidian = Color3.fromRGB(30, 26, 34)
	P(m, { Name = "Floor", Size = Vector3.new(90, 2, 130), CFrame = o * CFrame.new(0, -1, 0), Material = Enum.Material.Basalt, Color = obsidian })
	-- two lava channels along the hall, bridged in the middle
	for _, x in { -16, 16 } do
		P(m, { Name = "Lava", Size = Vector3.new(6, 1, 120), CFrame = o * CFrame.new(x, -0.3, 0), Material = Enum.Material.CrackedLava,
			Color = Color3.fromRGB(255, 90, 30), CanCollide = false })
		for z = -50, 50, 25 do
			P(m, { Name = "LavaGlow", Size = Vector3.new(1, 1, 1), Transparency = 1, CanCollide = false, CFrame = o * CFrame.new(x, 1, z),
				Light = { Color3.fromRGB(255, 90, 40), 24, 1.6 } })
		end
	end
	-- pillars down both sides, a vaulted roof
	for _, x in { -36, 36 } do
		for z = -54, 54, 18 do
			P(m, { Name = "Pillar", Size = Vector3.new(6, 36, 6), CFrame = o * CFrame.new(x, 17, z), Material = Enum.Material.Basalt, Color = obsidian })
			P(m, { Name = "Rune", Size = Vector3.new(0.4, 3, 1.4), CFrame = o * CFrame.new(x - math.sign(x) * 3.1, 10, z), Material = Enum.Material.Neon,
				Color = Color3.fromRGB(255, 120, 60), CanCollide = false })
		end
		P(m, { Name = "Wall", Size = Vector3.new(4, 40, 130), CFrame = o * CFrame.new(x + math.sign(x) * 6, 19, 0), Material = Enum.Material.Slate, Color = Color3.fromRGB(42, 36, 44) })
	end
	P(m, { Name = "Roof", Size = Vector3.new(90, 4, 130), CFrame = o * CFrame.new(0, 38, 0), Material = Enum.Material.Basalt, Color = Color3.fromRGB(24, 20, 26) })
	for _, z in { -66, 66 } do
		P(m, { Name = "EndWall", Size = Vector3.new(90, 40, 4), CFrame = o * CFrame.new(0, 19, z), Material = Enum.Material.Slate, Color = Color3.fromRGB(42, 36, 44) })
	end
	-- the ember altar in the middle
	P(m, { Name = "Altar", Size = Vector3.new(10, 3, 10), CFrame = o * CFrame.new(0, 1.5, 0), Material = Enum.Material.Basalt, Color = Color3.fromRGB(50, 40, 46) })
	P(m, { Name = "Ember", Shape = Enum.PartType.Ball, Size = Vector3.new(4, 4, 4), CFrame = o * CFrame.new(0, 5.5, 0), Material = Enum.Material.Neon,
		Color = Color3.fromRGB(255, 110, 40), CanCollide = false,
		Light = { Color3.fromRGB(255, 120, 60), 40, 2.4 }, Fire = { Color3.fromRGB(255, 120, 40), Color3.fromRGB(150, 20, 20), 5 } })
	for _, z in { -24, 24 } do
		P(m, { Name = "Bench", Size = Vector3.new(14, 1.6, 3), CFrame = o * CFrame.new(0, 1.8, z), Material = Enum.Material.Basalt, Color = Color3.fromRGB(60, 50, 56) })
	end
	return o * CFrame.new(0, 3, 14), o * CFrame.new(0, 0, -52), o * CFrame.new(0, 0, 52)
end

-- Sunken Grove: a mossy island in still, shallow water; mushrooms the size of
-- trees glow teal and fireflies drift between old roots
DESIGNS[4] = function(m: Model, o: CFrame)
	local moss = Color3.fromRGB(62, 96, 58)
	P(m, { Name = "Bed", Size = Vector3.new(160, 2, 160), CFrame = o * CFrame.new(0, -3, 0), Material = Enum.Material.Mud, Color = Color3.fromRGB(48, 42, 34) })
	P(m, { Name = "Water", Size = Vector3.new(160, 1, 160), CFrame = o * CFrame.new(0, -1.2, 0), Material = Enum.Material.Glass,
		Color = Color3.fromRGB(40, 110, 110), Transparency = 0.35, CanCollide = false })
	P(m, { Name = "Island", Shape = Enum.PartType.Cylinder, Size = Vector3.new(3, 56, 56),
		CFrame = o * CFrame.new(0, -0.5, 0) * CFrame.Angles(0, 0, math.rad(90)), Material = Enum.Material.Grass, Color = moss })
	-- stepping stones out to the portal and the shrine
	for i = 1, 5 do
		P(m, { Name = "Stone", Shape = Enum.PartType.Cylinder, Size = Vector3.new(1.4, 7, 7),
			CFrame = o * CFrame.new((i % 2) * 3 - 1.5, -0.2, -26 - i * 5) * CFrame.Angles(0, 0, math.rad(90)), Material = Enum.Material.Slate, Color = Color3.fromRGB(90, 96, 88) })
	end
	P(m, { Name = "PortalIsle", Shape = Enum.PartType.Cylinder, Size = Vector3.new(2.4, 22, 22),
		CFrame = o * CFrame.new(0, -0.4, -62) * CFrame.Angles(0, 0, math.rad(90)), Material = Enum.Material.Grass, Color = moss })
	-- giant mushrooms in a loose ring, caps glowing from below
	ring(9, 40, function(i, cf)
		local h = 16 + (i % 3) * 9
		local capW = 14 + (i % 2) * 8
		local at = o * cf * CFrame.new((i % 3 - 1) * 4, 0, 0)
		P(m, { Name = "Stalk", Shape = Enum.PartType.Cylinder, Size = Vector3.new(h, 3 + i % 2, 3 + i % 2),
			CFrame = at * CFrame.new(0, h / 2 - 1, 0) * CFrame.Angles(0, 0, math.rad(90)), Material = Enum.Material.SmoothPlastic, Color = Color3.fromRGB(214, 206, 186) })
		-- a squashed dome: a sphere mesh stretched to the part's box
		local cap = P(m, { Name = "Cap", Size = Vector3.new(capW, capW * 0.42, capW), CFrame = at * CFrame.new(0, h + capW * 0.08, 0),
			Material = Enum.Material.SmoothPlastic, Color = ({ Color3.fromRGB(60, 170, 160), Color3.fromRGB(110, 90, 170) })[i % 2 + 1] })
		local mesh = Instance.new("SpecialMesh"); mesh.MeshType = Enum.MeshType.Sphere; mesh.Parent = cap
		P(m, { Name = "Gills", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.4, capW * 0.8, capW * 0.8),
			CFrame = at * CFrame.new(0, h - capW * 0.1, 0) * CFrame.Angles(0, 0, math.rad(90)), Material = Enum.Material.Neon,
			Color = Color3.fromRGB(110, 255, 220), CanCollide = false, Light = i % 2 == 0 and { Color3.fromRGB(110, 255, 220), 30, 1.4 } or nil })
	end)
	-- little glowing mushrooms in clusters across the island
	ring(7, 19, function(i, cf)
		for k = 0, 2 do
			local at = o * cf * CFrame.new(k * 1.6 - 1.6, 0, (k % 2) * 1.4)
			local h = 1.4 + ((i + k) % 3) * 0.8
			P(m, { Name = "Shroom", Shape = Enum.PartType.Cylinder, Size = Vector3.new(h, 0.4, 0.4),
				CFrame = at * CFrame.new(0, 1 + h / 2, 0) * CFrame.Angles(0, 0, math.rad(90)), Material = Enum.Material.SmoothPlastic, Color = Color3.fromRGB(214, 206, 186), CanCollide = false })
			local cap = P(m, { Name = "ShroomCap", Size = Vector3.new(1.4, 0.6, 1.4), CFrame = at * CFrame.new(0, 1 + h, 0),
				Material = Enum.Material.Neon, Color = Color3.fromRGB(110, 255, 220), CanCollide = false })
			local mesh = Instance.new("SpecialMesh"); mesh.MeshType = Enum.MeshType.Sphere; mesh.Parent = cap
		end
	end)
	-- reeds along the shore
	ring(26, 27, function(i, cf)
		for k = 0, 1 do
			local h = 3 + ((i * 3 + k) % 4)
			P(m, { Name = "Reed", Size = Vector3.new(0.25, h, 0.25), CFrame = o * cf * CFrame.new(k * 0.9, h / 2 + 0.5, k * 0.6) * CFrame.Angles(math.rad(((i + k) % 5 - 2) * 4), 0, 0),
				Material = Enum.Material.Grass, Color = Color3.fromRGB(96, 120, 60), CanCollide = false })
		end
	end)
	-- a mossy log circle in the middle and a pool of glowing spores
	ring(6, 10, function(_, cf)
		P(m, { Name = "Log", Shape = Enum.PartType.Cylinder, Size = Vector3.new(6, 2, 2), CFrame = o * cf * CFrame.new(0, 2, 0),
			Material = Enum.Material.Wood, Color = Color3.fromRGB(80, 70, 48) })
	end)
	P(m, { Name = "SporePool", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.4, 6, 6),
		CFrame = o * CFrame.new(0, 1.1, 0) * CFrame.Angles(0, 0, math.rad(90)), Material = Enum.Material.Neon,
		Color = Color3.fromRGB(120, 255, 200), CanCollide = false, Light = { Color3.fromRGB(120, 255, 200), 34, 2 } })
	return o * CFrame.new(0, 3, 16), o * CFrame.new(0, 0.8, -64), o * CFrame.new(-18, 1, -14)
end

-- Starfall Reach: an open marble observatory adrift in the void, a great
-- brass telescope, rune rings hanging in the dark around it
DESIGNS[5] = function(m: Model, o: CFrame)
	local marble = Color3.fromRGB(214, 210, 226)
	P(m, { Name = "Platform", Shape = Enum.PartType.Cylinder, Size = Vector3.new(3, 70, 70),
		CFrame = o * CFrame.new(0, -1.5, 0) * CFrame.Angles(0, 0, math.rad(90)), Material = Enum.Material.Marble, Color = marble })
	-- the rock it was torn from, tapering into the dark below
	for k, d in { 66, 52, 38, 24, 10 } do
		P(m, { Name = "Underside", Shape = Enum.PartType.Cylinder, Size = Vector3.new(9, d, d),
			CFrame = o * CFrame.new((k % 2) * 2, -7.5 - (k - 1) * 8, 0) * CFrame.Angles(0, math.rad(k * 23), math.rad(90)),
			Material = Enum.Material.Rock, Color = Color3.fromRGB(50, 46, 64):Lerp(Color3.new(0, 0, 0), k * 0.1) })
	end
	P(m, { Name = "Inlay", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.3, 40, 40),
		CFrame = o * CFrame.new(0, 0.05, 0) * CFrame.Angles(0, 0, math.rad(90)), Material = Enum.Material.Neon, Color = Color3.fromRGB(170, 140, 255), Transparency = 0.55, CanCollide = false })
	P(m, { Name = "InlayCore", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.4, 36, 36),
		CFrame = o * CFrame.new(0, 0.1, 0) * CFrame.Angles(0, 0, math.rad(90)), Material = Enum.Material.Marble, Color = marble })
	-- a low balustrade, open on the portal side
	ring(24, 34, function(i, cf)
		if i == 18 or i == 19 then return end
		P(m, { Name = "Rail", Size = Vector3.new(9, 3, 1.2), CFrame = o * cf * CFrame.new(0, 1.5, 0), Material = Enum.Material.Marble, Color = marble })
	end)
	-- the bridge out to the portal
	P(m, { Name = "Bridge", Size = Vector3.new(8, 1, 26), CFrame = o * CFrame.new(0, -0.5, -44), Material = Enum.Material.Marble, Color = marble })
	P(m, { Name = "PortalLanding", Shape = Enum.PartType.Cylinder, Size = Vector3.new(1, 18, 18),
		CFrame = o * CFrame.new(0, -0.5, -60) * CFrame.Angles(0, 0, math.rad(90)), Material = Enum.Material.Marble, Color = marble })
	-- the telescope on its plinth
	P(m, { Name = "Plinth", Size = Vector3.new(8, 4, 8), CFrame = o * CFrame.new(18, 2, 10), Material = Enum.Material.Marble, Color = marble })
	P(m, { Name = "Telescope", Shape = Enum.PartType.Cylinder, Size = Vector3.new(18, 3, 3),
		CFrame = o * CFrame.new(18, 9, 10) * CFrame.Angles(0, math.rad(30), math.rad(40)), Material = Enum.Material.Metal, Color = Color3.fromRGB(190, 150, 80) })
	P(m, { Name = "Lens", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.4, 3.2, 3.2),
		CFrame = o * CFrame.new(18, 9, 10) * CFrame.Angles(0, math.rad(30), math.rad(40)) * CFrame.new(9, 0, 0), Material = Enum.Material.Neon, Color = Color3.fromRGB(190, 220, 255), CanCollide = false })
	-- rune rings hanging in the dark, tilted
	for k, r in { { 52, 20, 30 }, { 70, -10, -20 }, { 90, 40, 12 } } do
		local at = o * CFrame.new(0, r[2], 0) * CFrame.Angles(math.rad(r[3]), math.rad(k * 40), 0)
		ring(30, r[1], function(i, cf)
			if i % 3 == 0 then return end
			P(m, { Name = "Rune", Size = Vector3.new(r[1] * 0.16, 0.6, 0.6), CFrame = at * cf, Material = Enum.Material.Neon,
				Color = ({ Color3.fromRGB(170, 140, 255), Color3.fromRGB(120, 200, 255), Color3.fromRGB(255, 210, 140) })[k], CanCollide = false })
		end)
	end
	-- star lamps on brass stands
	ring(6, 26, function(_, cf)
		P(m, { Name = "Stand", Size = Vector3.new(0.6, 7, 0.6), CFrame = o * cf * CFrame.new(0, 3.5, 0), Material = Enum.Material.Metal, Color = Color3.fromRGB(190, 150, 80) })
		P(m, { Name = "Star", Shape = Enum.PartType.Ball, Size = Vector3.new(1.8, 1.8, 1.8), CFrame = o * cf * CFrame.new(0, 7.6, 0), Material = Enum.Material.Neon,
			Color = Color3.fromRGB(220, 210, 255), CanCollide = false, Light = { Color3.fromRGB(200, 190, 255), 22, 1.4 } })
	end)
	return o * CFrame.new(0, 3, 14), o * CFrame.new(0, 0, -62), o * CFrame.new(-20, 0, 8)
end

-- The Hollow Throne: the deepest rest. A ring of bone-white columns around a
-- black pool, an empty throne, and a red moon hanging low and huge
DESIGNS[6] = function(m: Model, o: CFrame)
	local bone, ash = Color3.fromRGB(222, 212, 190), Color3.fromRGB(46, 40, 42)
	P(m, { Name = "Ground", Size = Vector3.new(150, 2, 150), CFrame = o * CFrame.new(0, -1, 0), Material = Enum.Material.Ground, Color = ash })
	P(m, { Name = "Court", Shape = Enum.PartType.Cylinder, Size = Vector3.new(1, 64, 64),
		CFrame = o * CFrame.new(0, 0.2, 0) * CFrame.Angles(0, 0, math.rad(90)), Material = Enum.Material.Limestone, Color = Color3.fromRGB(150, 140, 130) })
	P(m, { Name = "Pool", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.4, 18, 18),
		CFrame = o * CFrame.new(0, 0.6, 0) * CFrame.Angles(0, 0, math.rad(90)), Material = Enum.Material.SmoothPlastic, Color = Color3.fromRGB(10, 4, 8), Reflectance = 0.5 })
	P(m, { Name = "PoolRim", Shape = Enum.PartType.Cylinder, Size = Vector3.new(1.2, 20, 20),
		CFrame = o * CFrame.new(0, 0.3, 0) * CFrame.Angles(0, 0, math.rad(90)), Material = Enum.Material.Limestone, Color = bone })
	-- the colonnade: some columns whole, some broken
	ring(16, 30, function(i, cf)
		local h = (i % 5 == 0) and 9 or 26
		P(m, { Name = "Column", Shape = Enum.PartType.Cylinder, Size = Vector3.new(h, 3.4, 3.4),
			CFrame = o * cf * CFrame.new(0, h / 2, 0) * CFrame.Angles(0, 0, math.rad(90)), Material = Enum.Material.Limestone, Color = bone })
		if h > 10 then
			P(m, { Name = "Capital", Size = Vector3.new(5, 1.4, 5), CFrame = o * cf * CFrame.new(0, h + 0.7, 0), Material = Enum.Material.Limestone, Color = bone })
		else
			P(m, { Name = "Rubble", Size = Vector3.new(3, 2, 4), CFrame = o * cf * CFrame.new(3, 1, 2) * CFrame.Angles(0.4, 0.7, 0.2), Material = Enum.Material.Limestone, Color = bone })
		end
	end)
	-- the empty throne, facing the pool
	local throne = o * CFrame.new(0, 0, 22) * CFrame.Angles(0, math.pi, 0)
	P(m, { Name = "Steps", Size = Vector3.new(12, 1.6, 6), CFrame = throne * CFrame.new(0, 0.8, 1), Material = Enum.Material.Limestone, Color = bone })
	P(m, { Name = "Seat", Size = Vector3.new(6, 3, 4), CFrame = throne * CFrame.new(0, 3, 2), Material = Enum.Material.Basalt, Color = Color3.fromRGB(30, 24, 28) })
	P(m, { Name = "Back", Size = Vector3.new(6, 12, 1.4), CFrame = throne * CFrame.new(0, 8, 3.6), Material = Enum.Material.Basalt, Color = Color3.fromRGB(30, 24, 28) })
	for _, x in { -3.6, 3.6 } do
		P(m, { Name = "Horn", Size = Vector3.new(1, 8, 1), CFrame = throne * CFrame.new(x, 15, 3.6) * CFrame.Angles(0, 0, math.rad(x > 0 and -22 or 22)), Material = Enum.Material.Limestone, Color = bone })
	end
	-- braziers of red flame around the court
	ring(4, 22, function(_, cf)
		P(m, { Name = "Brazier", Size = Vector3.new(2.4, 4, 2.4), CFrame = o * cf * CFrame.new(0, 2, 0), Material = Enum.Material.Metal, Color = Color3.fromRGB(60, 50, 50) })
		P(m, { Name = "Flame", Size = Vector3.new(1.4, 1, 1.4), CFrame = o * cf * CFrame.new(0, 4.4, 0), Material = Enum.Material.Neon, Color = Color3.fromRGB(255, 60, 50), CanCollide = false,
			Light = { Color3.fromRGB(255, 70, 60), 26, 1.8 }, Fire = { Color3.fromRGB(255, 60, 40), Color3.fromRGB(90, 0, 10), 4 } })
	end)
	-- the red moon, low over the far side
	P(m, { Name = "Moon", Shape = Enum.PartType.Ball, Size = Vector3.new(70, 70, 70), CFrame = o * CFrame.new(-40, 90, -240), Material = Enum.Material.Neon,
		Color = Color3.fromRGB(200, 40, 40), CanCollide = false, CastShadow = false })
	return o * CFrame.new(0, 3, -12), o * CFrame.new(0, 0, -42), o * CFrame.new(26, 0, 22)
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
local function ambient(m: Model, o: CFrame, band: number)
	local a = AMBIENT[band]
	if not a then return end
	local src = P(m, { Name = "Air", Size = Vector3.new(90, 1, 90), CFrame = o * CFrame.new(0, a[2] == "fireflies" and 3 or 30, 0),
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
		src.CFrame = o * CFrame.new(0, 0.5, 0)
		e.EmissionDirection = Enum.NormalId.Top; e.Speed = NumberRange.new(2, 5); e.Acceleration = Vector3.new(0, 0.6, 0)
		e.Size = NumberSequence.new(0.22, 0); e.SpreadAngle = Vector2.new(30, 30)
	else
		e.Speed = NumberRange.new(0.4, 1.4); e.SpreadAngle = Vector2.new(180, 180)
		e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(0.5, 0.45), NumberSequenceKeypoint.new(1, 0.3) })
		e.RotSpeed = NumberRange.new(-40, 40)
		if a[2] == "fireflies" then src.Size = Vector3.new(70, 8, 70) end
		if a[2] == "motes" then src.Size = Vector3.new(120, 40, 120); src.CFrame = o * CFrame.new(0, 10, 0) end
	end
	e.Parent = src
end

-- the castle's stations, in every lobby: where each stands (x, z from the
-- lobby's centre) and the height of the ground there
local STATIONS = {
	{ y = 0, at = { Vector2.new(35.3, 16.5), Vector2.new(25.1, 29.9), Vector2.new(13.3, 36.6), Vector2.new(-13.3, 36.6), Vector2.new(-27.6, 27.6) } },
	{ y = 0, at = { Vector2.new(31, 18), Vector2.new(18, 31), Vector2.new(0, 36), Vector2.new(-18, 31), Vector2.new(-31, 18) } },
	{ y = 0, at = { Vector2.new(-26, -20), Vector2.new(26, -20), Vector2.new(-26, 30), Vector2.new(26, 30), Vector2.new(0, 38) } },
	{ y = 1, at = { Vector2.new(19, 11), Vector2.new(11, 19), Vector2.new(0, 22), Vector2.new(-11, 19), Vector2.new(-19, 11) } },
	{ y = 0, at = { Vector2.new(0, 25), Vector2.new(24, -8), Vector2.new(-24, -8), Vector2.new(-12, 14), Vector2.new(12, -15) } },
	{ y = 0.7, at = { Vector2.new(-15, -9), Vector2.new(15, -9), Vector2.new(-15, 9), Vector2.new(15, 9), Vector2.new(-8, -17) } },
}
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

local function stations(m: Model, o: CFrame, band: number)
	local layout = STATIONS[band]
	for i, k in STATION_KINDS do
		local xz = layout.at[i]
		local ground = o * CFrame.new(xz.X, layout.y, xz.Y)
		-- face the lobby's centre
		local facing = CFrame.lookAt(ground.Position, (o * CFrame.new(0, layout.y, 0)).Position)
		P(m, { Name = "StationStep", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.8, 7, 7),
			CFrame = facing * CFrame.new(0, 0.4, 0) * CFrame.Angles(0, 0, math.rad(90)), Material = Enum.Material.Slate, Color = Color3.fromRGB(56, 52, 62) })
		local plinth = P(m, { Name = "Station", Size = Vector3.new(3.4, 4.2, 3.4), CFrame = facing * CFrame.new(0, 2.9, 0),
			Material = Enum.Material.Marble, Color = Color3.fromRGB(120, 112, 124) })
		P(m, { Name = "StationCap", Size = Vector3.new(4, 0.6, 4), CFrame = facing * CFrame.new(0, 5.3, 0), Material = Enum.Material.Metal, Color = Color3.fromRGB(200, 165, 90) })
		local orb = P(m, { Name = "StationOrb", Shape = Enum.PartType.Ball, Size = Vector3.new(2.2, 2.2, 2.2), CFrame = facing * CFrame.new(0, 6.9, 0),
			Material = Enum.Material.Neon, Color = k.color, CanCollide = false, Light = { k.color, 16, 1.4 } })
		if k.kind == "store" then
			-- the Robux merchant: a prompt (Hub hooks every "StorePrompt")
			local pp = Instance.new("ProximityPrompt")
			pp.Name = "OpenStore"; pp.ActionText = "Open the Store"; pp.ObjectText = "Robux Merchant"
			pp.MaxActivationDistance = 14; pp.RequiresLineOfSight = false
			pp.Parent = plinth
			game:GetService("CollectionService"):AddTag(pp, "StorePrompt")
		else
			plinth:SetAttribute("HubInteract", k.kind)
			table.insert(stationParts, plinth)
		end
		sign(orb, k.sign, k.color, 2.6)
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
	local spawn, portalAt, shrineAt = DESIGNS[band](m, o)
	ambient(m, o, band)
	stations(m, o, band)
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
	prompt(shrine, "Abandon run", "Return to the castle (Echoes paid out)", "abandon")
	-- a soft floor under everything, in case someone slips off an edge
	P(m, { Name = "Net", Size = Vector3.new(400, 2, 400), CFrame = o * CFrame.new(0, -30, 0), Transparency = 1 })
	local net = m:FindFirstChild("Net") :: BasePart
	net.Touched:Connect(function(hit)
		local pl = Players:GetPlayerFromCharacter(hit.Parent)
		local root = pl and pl.Character and pl.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root then root.CFrame = spawn end
	end)
	m.Parent = workspace
	built[band] = { model = m, spawn = spawn }
	return built[band]
end

-- put a hero with a saved run into their depth's lobby
function SanctuaryService:SendTo(player: Player, band: number)
	local s = build(math.clamp(band, 1, BANDS))
	local character = player.Character
	local hum = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if hum then hum.MaxHealth = 100; hum.Health = 100; hum.WalkSpeed = 24 end
	if root then
		root.Anchored = false
		root.CFrame = s.spawn * CFrame.new(math.random(-6, 6), 0, math.random(-3, 3))
		root.AssemblyLinearVelocity = Vector3.zero
	end
	if services.LightingController then services.LightingController:ApplyCave(band * 10) end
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
		floor = saved.Floor, level = saved.Level, gold = saved.Gold,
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
	if not services.RunManager:GetSavedRun(player) then return end
	if kind == "resume" then
		services.RunManager:ResumeRun(player)
	elseif kind == "abandon" then
		services.RunManager:AbandonSavedRun(player)
	end
end

function SanctuaryService:Init(s)
	services = s
	Net:Get(Net.Names.SanctuaryAction).OnServerEvent:Connect(function(player, kind)
		if typeof(kind) == "string" then SanctuaryService:HandleAction(player, kind) end
	end)
end

return SanctuaryService
