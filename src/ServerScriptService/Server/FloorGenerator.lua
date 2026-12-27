--!strict
-- FloorGenerator
-- Builds a whole FLOOR as a connected graph of cave rooms (3-11) laid out on a
-- grid and joined by corridors with sealable doorways. One room is the spawn
-- room; one (the farthest) holds the exit door to the next floor. Seeded =>
-- reproducible.
--
-- The floor's biome (Theme.biomeFor) sets the palette and how WILD it is. Near
-- the surface the caves are a worked mine: timber shoring, lanterns, rails,
-- flagstone paths and supplies. Further down the works are
-- abandoned and broken, and below that there is no trace of people at all:
-- more stalactites and crystal, fewer lights. Every spawn room has a camp.
--
-- Returns a `floorData` table consumed by RunManager:
--   {
--     model, rooms = { [id] = roomInfo }, spawnRoomId, exitRoomId,
--     spawnCFrame, origin
--   }
-- roomInfo = {
--   id, gridX, gridY, center(Vector3), size(number), isSpawn, isExit,
--   doorways = { { toId, barrier(BasePart?), openCFrame } ... },
--   triggerMin, triggerMax (Vector3 bounds for room-enter detection),
--   spawnPoints = { Vector3 }, enemyCount, cleared=false, entered=false,
--   exitDoor(BasePart?)  -- only on exit room
-- }

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RNG = require(ReplicatedStorage.Shared.RNG)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local SceneOptimizer = require(script.Parent.SceneOptimizer)
local Theme = require(ReplicatedStorage.Shared.Theme)
local Stairs = require(ReplicatedStorage.Shared.Stairs)
local Strangers = require(ReplicatedStorage.Shared.Strangers)
local DarkStair = require(script.Parent.DarkStair)
local Water = require(script.Parent.Water)

local FloorGenerator = {}

local CELL_SPACING = 160          -- distance between room centers on the grid (rooms are 80-130 wide)
local WALL_HEIGHT = 38
local CEIL_HEIGHT = 40
local DOOR_WIDTH = 16

-- Palette for the floor being built. Set from the floor's biome (see Theme) at
-- the start of Build, so every helper below draws from the same biome.
local BIOME = Theme.biomeFor(1)
local STONE_DARK, STONE_MID, STONE_LIGHT, FLOOR_COLOR
local DIRT_COLOR
local CRYSTAL_COLOR, CRYSTAL_CORE, CRYSTAL_LIGHT
local CRYSTAL_PALETTE: { Color3 } = {}

local function applyBiome(floor: number)
	BIOME = Theme.biomeFor(floor)
	STONE_DARK, STONE_MID, STONE_LIGHT = BIOME.StoneDark, BIOME.StoneMid, BIOME.StoneLight
	FLOOR_COLOR = BIOME.Floor
	DIRT_COLOR = BIOME.Dirt
	CRYSTAL_COLOR, CRYSTAL_CORE, CRYSTAL_LIGHT = BIOME.Crystal, BIOME.CrystalCore, BIOME.CrystalLight
	-- one hue, three values: deep, base, pale
	CRYSTAL_PALETTE = {
		CRYSTAL_COLOR:Lerp(Color3.new(0, 0, 0), 0.25),
		CRYSTAL_COLOR,
		CRYSTAL_COLOR:Lerp(CRYSTAL_CORE, 0.45),
	}
end
applyBiome(1)

-- stone parts pick up the generated PBR stone materials; the variation is
-- chosen from position so neighbouring rocks don't share the same tiling.
local WALL_MAT = Theme.Materials.CaveWall
local FLOOR_MAT = Theme.Materials.CaveFloor
local function stoneVariant(p: BasePart)
	local pos = p.Position
	local i = math.floor(math.abs(pos.X * 0.13 + pos.Z * 0.29 + pos.Y * 0.07)) + 1
	if not BIOME.Custom then
		-- deeper biomes: a built-in stone that takes the biome's colours
		if p.Material == WALL_MAT.Material then
			p.Material = BIOME.WallMaterial or WALL_MAT.Material
		elseif p.Material == FLOOR_MAT.Material then
			p.Material = BIOME.FloorMaterial or FLOOR_MAT.Material
		end
		return
	end
	if p.Material == WALL_MAT.Material then
		p.MaterialVariant = Theme.variant(WALL_MAT, i)
	elseif p.Material == FLOOR_MAT.Material then
		p.MaterialVariant = Theme.variant(FLOOR_MAT, i)
	end
end

-- tracks that cross sit at slightly different heights, so overlapping
-- sleepers never share a surface (that flickers)
local trackLayer = 0

-- A deep floor is thousands of parts. Built in one go it froze every run on the
-- server, so the work is cut into slices of this many seconds, one per frame.
local SLICE = 0.008
local sliceEnd = 0
-- Call only between whole pieces: another run may build its own floor while this
-- one waits, so everything kept at the top of this file is put back afterwards.
local function breathe(floor: number)
	if os.clock() < sliceEnd then return end
	local layer = trackLayer
	task.wait()
	trackLayer = layer
	applyBiome(floor)
	sliceEnd = os.clock() + SLICE
end

-- the shell of the floor: the only stone in here that needs to cast a shadow
local SHELL = { Wall = true, RoomFloor = true, RoomCeiling = true, CorridorFloor = true, CorridorCeiling = true }

local function part(props): BasePart
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = true
	for k, v in props do
		(p :: any)[k] = v
	end
	-- visible stone gets the PBR variant (invisible helpers/doors are left alone)
	if p.Transparency < 1 and props.MaterialVariant == nil then
		stoneVariant(p)
	end
	return p
end

-- ===== mine works (human traces, scaled by how explored the biome is) =====
local WOOD = Color3.fromRGB(78, 64, 52)
local WOOD_DARK = Color3.fromRGB(56, 46, 38)
local IRON = Color3.fromRGB(44, 40, 38)
local UP = Vector3.new(0, 1, 0)

-- 1 = worked and maintained, 0 = untouched
-- generated prop meshes live in ReplicatedStorage.Assets.Props
local function propTemplate(name: string): Instance?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local props = assets and assets:FindFirstChild("Props")
	return props and props:FindFirstChild(name) or nil
end

-- clone a prop mesh, scaled uniformly so its `axis` extent equals `extent`,
-- standing with its bottom on `ground` (a CFrame: position + yaw/tilt).
local function propMesh(name: string, ground: CFrame, extent: number, axis: string?): MeshPart?
	local t = propTemplate(name)
	if not (t and t:IsA("MeshPart")) then return nil end
	local m = t:Clone()
	local ref = axis == "X" and t.Size.X or axis == "Z" and t.Size.Z or t.Size.Y
	m.Size = t.Size * (extent / ref)
	m.CFrame = ground * CFrame.new(0, m.Size.Y / 2, 0)
	m.Anchored = true
	m.CanCollide = false
	m.CanTouch = false
	m.CanQuery = false
	return m
end

-- tag an instance (and its parts) as a hidden special-room piece shown on entry
local function hidden(inst: Instance, roomId: number, shownT: number)
	local list = inst:IsA("BasePart") and { inst } or {}
	for _, d in inst:GetDescendants() do if d:IsA("BasePart") then table.insert(list, d) end end
	for _, p in list do
		(p :: BasePart).Transparency = 1
		p:SetAttribute("SpecialPiece", roomId)
		p:SetAttribute("ShownT", shownT)
	end
end

local function civ(): number
	return 1 - BIOME.Wild
end

-- timber greys out and darkens the longer it has been left
local function woodColor(rng): Color3
	local c = rng:Chance(0.5) and WOOD or WOOD_DARK
	return c:Lerp(STONE_MID, BIOME.Wild * 0.6)
end

-- a beam between two points (square section)
local function beam(model: Model, a: Vector3, b: Vector3, thick: number, color: Color3, name: string?): BasePart
	local p = part({
		Name = name or "Timber", Size = Vector3.new(thick, thick, (b - a).Magnitude),
		CFrame = CFrame.lookAt((a + b) / 2, b), Color = color, Material = Enum.Material.Wood,
	})
	p.Parent = model
	return p
end

-- a stone of the cave: the Spike or Rock mesh (see tools/rocks.lua) where it is
-- there, else the plain part it stands in for. `turn` tips the mesh over.
local function stone(kind: string, props: any, turn: CFrame?): BasePart
	local t = propTemplate(kind)
	if not (t and t:IsA("MeshPart")) then return part(props) end
	local m = t:Clone()
	m.Anchored = true
	m.CanCollide = true
	for k, v in props do
		if k ~= "Shape" then (m :: any)[k] = v end
	end
	stoneVariant(m)
	if turn then m.CFrame *= turn end
	return m
end

-- a small iron lantern; lit ones carry a flame core and a warm light
local function buildLantern(model: Model, pos: Vector3, lit: boolean)
	local mesh = propMesh("Lantern", CFrame.new(pos - Vector3.new(0, 0.9, 0)), 1.8)
	if mesh then
		mesh.Name = "Lantern"
		mesh.Parent = model
		if not lit then mesh.Color = Color3.fromRGB(150, 140, 130) end
		if lit then
			local core = part({ Name = "LanternFlame", Shape = Enum.PartType.Ball, Size = Vector3.new(0.22, 0.32, 0.22),
				Position = pos - Vector3.new(0, 0.15, 0), Color = Theme.Ember.FlameHot, Material = Enum.Material.Neon,
				CanCollide = false, CastShadow = false })
			local l = Instance.new("PointLight")
			l.Color = Theme.Ember.Light; l.Brightness = 2.2; l.Range = 26; l.Shadows = false
			l.Parent = core
			core.Parent = model
		end
		return
	end
	part({ Name = "LanternCap", Size = Vector3.new(0.9, 0.25, 0.9), Position = pos + Vector3.new(0, 0.68, 0),
		Color = IRON, Material = Enum.Material.Metal, CanCollide = false }).Parent = model
	part({ Name = "LanternBase", Size = Vector3.new(0.8, 0.2, 0.8), Position = pos - Vector3.new(0, 0.65, 0),
		Color = IRON, Material = Enum.Material.Metal, CanCollide = false }).Parent = model
	part({ Name = "LanternGlass", Size = Vector3.new(0.68, 1.1, 0.68), Position = pos,
		Color = lit and Theme.Ember.FlameHot or Color3.fromRGB(64, 58, 52),
		Material = Enum.Material.Glass, Transparency = lit and 0.35 or 0.45,
		CanCollide = false, CastShadow = false }).Parent = model
	if lit then
		local core = part({ Name = "LanternFlame", Shape = Enum.PartType.Ball, Size = Vector3.new(0.32, 0.45, 0.32),
			Position = pos, Color = Theme.Ember.FlameHot, Material = Enum.Material.Neon,
			CanCollide = false, CastShadow = false })
		local l = Instance.new("PointLight")
		l.Color = Theme.Ember.Light; l.Brightness = 2.2; l.Range = 26; l.Shadows = false
		l.Parent = core
		core.Parent = model
	end
end

-- chance that a lantern is still burning
local function lanternLit(rng): boolean
	return rng:Chance(math.clamp(civ() * 1.5 - 0.5, 0, 1))
end

-- a crate / barrel stack against a wall. `out` points away from the wall.
local function buildSupplies(model: Model, rng, base: Vector3, out: Vector3)
	local decayed = civ() < 0.8
	local side = out:Cross(UP)
	for i = 1, rng:Int(1, 3) do
		local s = rng:Float(2.6, 3.8)
		local pos = base + side * (i - 2) * 4.6 + out * rng:Float(-0.5, 0.5) -- wide enough that crates never interpenetrate
		local tilt = decayed and CFrame.Angles(rng:Float(-0.5, 0.5), rng:Float(0, 6.28), rng:Float(-0.5, 0.5))
			or CFrame.Angles(0, rng:Float(-0.25, 0.25), 0)
		local crate = propMesh("Crate", CFrame.new(pos - UP * (decayed and 0.4 or 0)) * tilt, s)
		if crate then
			crate.Name = "Crate"
			crate.CanCollide = true
			crate.Parent = model
		else
			part({ Name = "Crate", Size = Vector3.new(s, s, s),
				CFrame = CFrame.new(pos + UP * (s / 2 - (decayed and 0.4 or 0))) * tilt,
				Color = woodColor(rng), Material = Enum.Material.WoodPlanks }).Parent = model
		end
		if not decayed and rng:Chance(0.35) then -- a smaller crate stacked on top
			local t = s * 0.7
			local top = propMesh("Crate", CFrame.new(pos + UP * s) * CFrame.Angles(0, rng:Float(0, 1.2), 0), t)
			if top then
				top.Name = "Crate"; top.CanCollide = true; top.Parent = model
			else
				part({ Name = "Crate", Size = Vector3.new(t, t, t),
					CFrame = CFrame.new(pos + UP * (s + t / 2)) * CFrame.Angles(0, rng:Float(0, 1.2), 0),
					Color = woodColor(rng), Material = Enum.Material.WoodPlanks }).Parent = model
			end
		end
	end
	-- barrels stand in front of the crates, one each side, so nothing interpenetrates
	for j = 1, rng:Int(0, 2) do
		local h, r = rng:Float(3, 3.8), rng:Float(2.2, 2.8)
		local pos = base + side * (j == 1 and rng:Float(-7, -1.6) or rng:Float(1.6, 7)) + out * rng:Float(4, 5)
		local rolled = decayed and rng:Chance(0.6)
		local barrel = propMesh("Barrel", rolled
			and CFrame.new(pos + UP * (r / 2)) * CFrame.Angles(0, rng:Float(0, 6.28), math.rad(90)) * CFrame.new(0, -h / 2, 0)
			or CFrame.new(pos) * CFrame.Angles(0, rng:Float(0, 6.28), 0), h)
		if barrel then
			barrel.Name = "Barrel"; barrel.CanCollide = true; barrel.Parent = model
		else
			-- cylinders run along X, so stand them up; old ones have rolled over
			local cf = rolled
				and CFrame.new(pos + UP * (r / 2)) * CFrame.Angles(0, rng:Float(0, 6.28), 0)
				or CFrame.new(pos + UP * (h / 2)) * CFrame.Angles(0, 0, math.rad(90))
			part({ Name = "Barrel", Shape = Enum.PartType.Cylinder, Size = Vector3.new(h, r, r), CFrame = cf,
				Color = woodColor(rng), Material = Enum.Material.Wood }).Parent = model
		end
	end
	if decayed then -- loose planks from something that fell apart
		for _ = 1, rng:Int(1, 3) do
			part({ Name = "Plank", Size = Vector3.new(0.5, 0.25, rng:Float(3, 6)),
				CFrame = CFrame.new(base + out * rng:Float(1, 5) + side * rng:Float(-5, 5) + UP * 0.15)
					* CFrame.Angles(0, rng:Float(0, 6.28), 0),
				Color = woodColor(rng), Material = Enum.Material.Wood, CanCollide = false }).Parent = model
		end
	end
end

-- nothing that stands or grows is left within `radius` of a spot heroes must reach
local IN_THE_WAY = { Boulder = true, Stalagmite = true, Crystal = true, CrystalCore = true, CrystalTip = true,
	CrystalBase = true, CrystalBlocker = true, CrystalLight = true }
local function clearAround(model: Model, spot: Vector3, radius: number)
	for _, d in model:GetChildren() do
		if IN_THE_WAY[d.Name] and d:IsA("BasePart") and ((d.Position - spot) * Vector3.new(1, 0, 1)).Magnitude < radius then
			d:Destroy()
		end
	end
end

-- the same for rocks alone (crystals keep 16 studs from the middle as it is)
local function clearRocks(model: Model, spot: Vector3, radius: number)
	for _, d in model:GetChildren() do
		if (d.Name == "Boulder" or d.Name == "Stalagmite") and d:IsA("BasePart")
			and ((d.Position - spot) * Vector3.new(1, 0, 1)).Magnitude < radius then
			d:Destroy()
		end
	end
end
FloorGenerator.clearRocks = clearRocks

-- a camp: a fire ring, logs to sit on and a bedroll. Says where the fire burns,
-- where the bedroll lies and which part holds the flames (CampService)
local function buildCamp(model: Model, rng, pos: Vector3): any
	clearAround(model, pos, 14)
	local pit = propMesh("Campfire", CFrame.new(pos) * CFrame.Angles(0, rng:Float(0, 6.28), 0), 5, "X")
	if pit then
		pit.Name = "FirePit"
		pit.Parent = model
	end
	for i = 1, pit and 0 or 8 do
		local a = i / 8 * math.pi * 2
		part({ Name = "FireStone", Shape = Enum.PartType.Ball, Size = Vector3.new(1.1, 0.8, 1.1),
			Position = pos + Vector3.new(math.cos(a) * 2, 0.3, math.sin(a) * 2),
			Color = STONE_LIGHT, Material = Enum.Material.Slate }).Parent = model
	end
	for i = 0, pit and -1 or 1 do
		part({ Name = "FireLog", Shape = Enum.PartType.Cylinder, Size = Vector3.new(3, 0.6, 0.6),
			CFrame = CFrame.new(pos + UP * 0.35) * CFrame.Angles(0, math.rad(90 * i + 20), 0),
			Color = WOOD_DARK, Material = Enum.Material.Wood, CanCollide = false }).Parent = model
	end
	local ember = part({ Name = "Campfire", Size = Vector3.new(1, 0.4, 1), Position = pos + UP * (pit and 1 or 0.5),
		Color = Theme.Ember.FlameDeep, Material = Enum.Material.Neon, CanCollide = false, CastShadow = false,
		Transparency = pit and 1 or 0 })
	local fire = Instance.new("Fire")
	fire.Heat = 7; fire.Size = 4.5; fire.Color = Theme.Ember.Flame; fire.SecondaryColor = Theme.Ember.FlameDeep
	fire.Parent = ember
	-- the room light hangs above the flames so the logs nearby aren't blown out
	local glow = part({ Name = "CampLight", Size = Vector3.one * 0.4, Position = pos + UP * 6, Transparency = 1,
		CanCollide = false, CastShadow = false })
	local l = Instance.new("PointLight")
	l.Color = Theme.Ember.Light; l.Brightness = pit and 1.7 or 2.6; l.Range = 38; l.Shadows = true
	l.Parent = glow
	glow.Parent = model
	ember.Parent = model
	for i = 0, 1 do
		local a = math.rad(200 + i * 110)
		local seatAt = pos + Vector3.new(math.cos(a) * 6.5, 0, math.sin(a) * 6.5)
		local seat = propMesh("LogSeat", CFrame.new(seatAt) * CFrame.Angles(0, -a + math.rad(90), 0), 5, "X")
		if seat then
			seat.Name = "LogSeat"; seat.CanCollide = true; seat.Parent = model
			continue
		end
		part({ Name = "LogSeat", Shape = Enum.PartType.Cylinder, Size = Vector3.new(5, 1.4, 1.4),
			CFrame = CFrame.new(pos + Vector3.new(math.cos(a) * 5, 0.7, math.sin(a) * 5)) * CFrame.Angles(0, -a + math.rad(90), 0),
			Color = woodColor(rng), Material = Enum.Material.Wood }).Parent = model
	end
	local bed = CFrame.new(pos + Vector3.new(6.5, 0.25, -3)) * CFrame.Angles(0, math.rad(25), 0)
	part({ Name = "Bedroll", Size = Vector3.new(3, 0.5, 6.5), CFrame = bed,
		Color = Color3.fromRGB(110, 52, 44), Material = Enum.Material.Fabric, CanCollide = false }).Parent = model
	return { fire = pos, bed = bed, ember = ember }
end

-- says the fire can be used (the client rewrites "[E]" for each device)
local function campSign(ember: BasePart)
	local bb = Instance.new("BillboardGui")
	bb.Name = "CampSign"
	bb.Size = UDim2.fromOffset(150, 24)
	bb.StudsOffsetWorldSpace = Vector3.new(0, 5, 0)
	bb.MaxDistance = 34
	bb.LightInfluence = 0
	local words = Instance.new("TextLabel")
	words.BackgroundTransparency = 1
	words.Size = UDim2.fromScale(1, 1)
	words.Font = Enum.Font.GothamBold
	words.TextSize = 16
	words.TextColor3 = Color3.fromRGB(255, 214, 150)
	words.TextStrokeTransparency = 0.3
	words.Text = "[E] Campfire"
	words.Parent = bb
	bb.Parent = ember
end

-- worn flagstone paths from the room centre out to each doorway
local DIR_VEC = {
	N = Vector3.new(0, 0, 1), S = Vector3.new(0, 0, -1),
	E = Vector3.new(1, 0, 0), W = Vector3.new(-1, 0, 0),
}
local function buildPaths(model: Model, rng, center: Vector3, half: number, openDirs)
	if civ() < 0.5 then return end
	local skip = (1 - civ()) * 0.8 -- worn away in the abandoned works
	local top = center.Y + 1.5
	for dir in openDirs do
		local d = DIR_VEC[dir]
		local side = d:Cross(UP)
		for t = 6, half - 3, 4.6 do
			if rng:Chance(skip) then continue end
			local w = rng:Float(3.6, 5)
			part({ Name = "Flagstone", Size = Vector3.new(w, 0.4, rng:Float(3.4, 4.2)),
				CFrame = CFrame.lookAt(center + d * t + side * rng:Float(-0.8, 0.8), center + d * (t + 1))
					* CFrame.Angles(0, rng:Float(-0.2, 0.2), 0) + Vector3.new(0, top - center.Y + 0.65, 0),
				Color = STONE_LIGHT:Lerp(FLOOR_COLOR, rng:Float(0, 0.5)), Material = Enum.Material.Slate }).Parent = model
		end
	end
end

-- ===== build one cave room's geometry into `model`, return roomInfo basics =====
local function buildRoom(model: Model, rng, center: Vector3, size: number, floor: number)
	local half = size / 2

	-- floor
	part({ Name = "RoomFloor", Size = Vector3.new(size, 3, size), Position = center,
		Color = FLOOR_COLOR, Material = Enum.Material.Slate }).Parent = model
	-- ceiling
	part({ Name = "RoomCeiling", Size = Vector3.new(size, 3, size),
		Position = center + Vector3.new(0, CEIL_HEIGHT, 0),
		Color = STONE_DARK, Material = Enum.Material.Rock }).Parent = model

	-- ground rock patches, each at its own height (0.06 apart) so two that
	-- overlap never share a surface and flicker
	for i = 1, 8 do
		part({ Size = Vector3.new(rng:Int(8, 18), 0.4, rng:Int(8, 18)),
			Position = center + Vector3.new(rng:Int(-half + 6, half - 6), 1.34 + i * 0.08, rng:Int(-half + 6, half - 6)),
			Color = rng:Chance(0.5) and STONE_DARK or STONE_MID, Material = Enum.Material.Slate,
			Orientation = Vector3.new(0, rng:Int(0, 360), 0) }).Parent = model
	end

	local W = BIOME.Wild
	-- the Drowned Works: a film of water, with the higher stones standing out of it
	if BIOME.Water then Water.sheet(model, "FloorWater", center + Vector3.new(0, 1.6, 0), size) end

	-- stalactites: cleared out of the worked mine, thick in the wild caves
	for _ = 1, math.floor((10 + floor) * (0.3 + 0.7 * W)) do
		local len = rng:Int(6, 14)
		stone("Spike", { Name = "Stalactite", Size = Vector3.new(rng:Int(2, 5), len, rng:Int(2, 5)),
			Position = center + Vector3.new(rng:Int(-half + 8, half - 8), CEIL_HEIGHT - len / 2 - 1, rng:Int(-half + 8, half - 8)),
			Color = STONE_MID, Material = Enum.Material.Rock, CanCollide = false,
			Orientation = Vector3.new(rng:Int(-6, 6), 0, rng:Int(-6, 6)) }, CFrame.Angles(math.pi, len, 0)).Parent = model
	end

	-- stalagmites + boulders
	for _ = 1, math.floor((5 + floor / 2) * (0.4 + 0.6 * W)) do
		local px, pz = rng:Int(-half + 14, half - 14), rng:Int(-half + 14, half - 14)
		if math.abs(px) < 10 and math.abs(pz) < 10 then continue end
		if rng:Chance(0.5) then
			local h = rng:Int(8, 18)
			stone("Spike", { Name = "Stalagmite", Size = Vector3.new(rng:Int(3, 6), h, rng:Int(3, 6)),
				Position = center + Vector3.new(px, h / 2 + 1.5, pz), Color = STONE_LIGHT,
				Material = Enum.Material.Rock, Orientation = Vector3.new(rng:Int(-5,5), rng:Int(0,360), rng:Int(-5,5)) }).Parent = model
		else
			for _ = 1, rng:Int(2, 3) do
				local r = rng:Int(3, 6)
				stone("Rock", { Name = "Boulder", Shape = Enum.PartType.Ball, Size = Vector3.new(r, r, r),
					Position = center + Vector3.new(px + rng:Int(-4,4), r/2 + 1.5, pz + rng:Int(-4,4)),
					Color = rng:Chance(0.5) and STONE_DARK or STONE_MID, Material = Enum.Material.Slate }, CFrame.Angles(0, px + r, 0)).Parent = model
			end
		end
	end

	-- ===== crystal clusters (faceted, multi-color, glowing) =====
	-- Each cluster grows several tapered shards from a small rocky base. A shard is
	-- a wider lower prism + a narrower upper prism + a pyramidal wedge tip, tilted
	-- outward from the cluster center like real crystal growth. Each cluster draws
	-- from a palette of up to 3 colors so branches can differ, and is lit by a
	-- PointLight in its dominant hue.

	-- build one tapered, faceted crystal shard rooted at `basePos`, tilted by
	-- (tiltX,tiltZ) degrees and rotated `yaw`, of total height `h`, in `col`.
	local function buildShard(basePos: Vector3, h: number, width: number, yaw: number, tiltX: number, tiltZ: number, col: Color3)
		local baseCF = CFrame.new(basePos)
			* CFrame.Angles(0, math.rad(yaw), 0)
			* CFrame.Angles(math.rad(tiltX), 0, math.rad(tiltZ))
		-- lower prism (wider)
		local lowerH = h * 0.55
		local lower = part({
			Name = "Crystal", Size = Vector3.new(width, lowerH, width * 0.85),
			Color = col, Material = Enum.Material.Glass, Transparency = 0.15,
			Reflectance = 0.05, CanCollide = false,
		})
		lower.CFrame = baseCF * CFrame.new(0, lowerH / 2, 0)
		lower.Parent = model
		-- glowing core inside the shell: the light seems to come from within
		local core = part({
			Name = "CrystalCore", Size = Vector3.new(width * 0.38, lowerH * 0.8, width * 0.32),
			Color = CRYSTAL_CORE, Material = Enum.Material.Neon, Transparency = 0.65,
			CanCollide = false, CastShadow = false,
		})
		core.CFrame = baseCF * CFrame.new(0, lowerH * 0.45, 0)
		core.Parent = model
		-- upper prism (narrower) stacked on top
		local upperH = h * 0.32
		local uw = width * 0.62
		local upper = part({
			Name = "Crystal", Size = Vector3.new(uw, upperH, uw * 0.85),
			Color = col, Material = Enum.Material.Glass, Transparency = 0.15,
			Reflectance = 0.05, CanCollide = false,
		})
		upper.CFrame = baseCF * CFrame.new(0, lowerH + upperH / 2, 0)
		upper.Parent = model
		-- pyramidal tip: four corner wedges meeting at a point
		local tipH = h * 0.2
		local tw = uw * 0.5
		for q = 0, 3 do
			local w = Instance.new("CornerWedgePart")
			w.Name = "CrystalTip"
			w.Anchored = true; w.CanCollide = false
			w.Material = Enum.Material.Glass
			w.Color = col:Lerp(CRYSTAL_CORE, 0.15)
			w.Transparency = 0.15
			w.Size = Vector3.new(tw, tipH, tw)
			-- place each quarter so their tall corners meet at the center top
			w.CFrame = baseCF
				* CFrame.new(0, lowerH + upperH + tipH / 2, 0)
				* CFrame.Angles(0, math.rad(90 * q), 0)
				* CFrame.new(tw / 2, 0, tw / 2)
			w.Parent = model
		end
	end

	-- crystal grows where nobody has mined it out
	local density = rng:Int(math.floor(W * 2.5), 1 + math.floor(W * 3.2))
	for _ = 1, density do
		local px, pz = rng:Int(-half + 12, half - 12), rng:Int(-half + 12, half - 12)
		-- keep the middle of the room clear for fighting
		if math.abs(px) < 16 and math.abs(pz) < 16 then continue end
		local clusterBase = center + Vector3.new(px, 1.6, pz)

		-- shades of the biome's single crystal hue, hero shard in the base tone
		local palette = { CRYSTAL_COLOR }
		for _ = 1, rng:Int(1, 2) do
			table.insert(palette, rng:Pick(CRYSTAL_PALETTE))
		end
		local heroH = rng:Int(7, 13)

		if propTemplate("CrystalTall") and propTemplate("CrystalLow") then
			-- a low rock the crystal breaks out of
			local moundR = rng:Float(2.6, 4)
			part({ Name = "CrystalBase", Shape = Enum.PartType.Ball,
				Size = Vector3.new(moundR * 2.2, moundR * 0.9, moundR * 2), Position = clusterBase,
				Color = STONE_DARK, Material = Enum.Material.Slate }).Parent = model
			-- glass shell with a glowing core: light seems to come from within
			local function crystal(name: string, ground: CFrame, h: number, col: Color3)
				local shell = propMesh(name, ground, h)
				if not shell then return end
				shell.Name = "Crystal"
				shell.TextureID = ""
				shell.Material = Enum.Material.Glass
				shell.Color = col
				shell.Transparency = 0.12
				shell.Reflectance = 0.04
				shell.Parent = model
				local core = shell:Clone()
				core.Name = "CrystalCore"
				core.Size = shell.Size * Vector3.new(0.55, 0.8, 0.55)
				core.CFrame = ground * CFrame.new(0, core.Size.Y / 2 + h * 0.04, 0)
				core.Material = Enum.Material.Neon
				core.Color = col:Lerp(CRYSTAL_CORE, 0.15)
				core.Transparency = 0.75
				core.Reflectance = 0
				core.CastShadow = false
				core.Parent = model
			end
			local yaw = rng:Float(0, math.pi * 2)
			crystal("CrystalTall", CFrame.new(clusterBase + UP * (moundR * 0.2)) * CFrame.Angles(0, yaw, 0)
				* CFrame.Angles(rng:Float(-0.1, 0.1), 0, rng:Float(-0.1, 0.1)), heroH, palette[1])
			for i = 1, rng:Int(2, 3) do
				local a = yaw + (i / 3) * math.pi * 2 + rng:Float(-0.4, 0.4)
				local rr = rng:Float(2.2, 3.6)
				local out = Vector3.new(math.cos(a), 0, math.sin(a))
				-- lean away from the cluster's heart, like real growth
				local g = CFrame.new(clusterBase + out * rr) * CFrame.fromAxisAngle(out:Cross(UP).Unit, -rng:Float(0.25, 0.55))
					* CFrame.Angles(0, rng:Float(0, math.pi * 2), 0)
				crystal("CrystalLow", g, rng:Float(2.6, 4.6), palette[rng:Int(1, #palette)])
			end
		else
			-- rocky base mound the crystals erupt from
			local moundR = rng:Int(4, 7)
			local mound = part({
				Name = "CrystalBase", Shape = Enum.PartType.Ball,
				Size = Vector3.new(moundR * 2, moundR, moundR * 2),
				Position = clusterBase, Color = STONE_DARK, Material = Enum.Material.Slate,
			})
			mound.Parent = model


			-- a tall hero shard in the middle + a ring of smaller outward-tilted shards
			buildShard(clusterBase + Vector3.new(0, 0.5, 0), heroH, rng:Float(1.4, 2.2),
				rng:Int(0, 360), rng:Int(-6, 6), rng:Int(-6, 6), palette[1])

			local shards = rng:Int(3, 5)
			for i = 1, shards do
				local a = (i / shards) * math.pi * 2 + rng:Float(-0.3, 0.3)
				local rr = rng:Float(1.5, 3.2)
				local sp = clusterBase + Vector3.new(math.cos(a) * rr, 0.2, math.sin(a) * rr)
				local sh = rng:Int(4, 9)
				-- tilt outward, away from cluster center
				local tiltMag = rng:Int(12, 30)
				local tx = -math.sin(a) * tiltMag
				local tz = math.cos(a) * tiltMag
				buildShard(sp, sh, rng:Float(0.9, 1.6), math.deg(a) + rng:Int(-20, 20), tx, tz,
					palette[rng:Int(1, #palette)])
			end

		end

		-- the shards themselves don't collide (thin glass, many parts): one
		-- invisible pillar keeps heroes and foes from walking through them
		local blocker = part({ Name = "CrystalBlocker", Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(heroH + 2, 7, 7), Transparency = 1, CanCollide = true, CastShadow = false })
		blocker.CFrame = CFrame.new(clusterBase + Vector3.new(0, (heroH + 2) / 2 - 1, 0)) * CFrame.Angles(0, 0, math.rad(90))
		blocker.Parent = model
		-- light the cluster in its dominant color
		local lp = part({ Name = "CrystalLight", Size = Vector3.new(1, 1, 1),
			Position = clusterBase + Vector3.new(0, heroH * 0.6, 0), Transparency = 1, CanCollide = false })
		local pl = Instance.new("PointLight")
		pl.Color = CRYSTAL_LIGHT; pl.Brightness = 0.65; pl.Range = 20; pl.Parent = lp
		lp.Parent = model
	end
	-- a readability beacon
	local bp = part({ Name = "Beacon", Size = Vector3.new(1,1,1), Position = center + Vector3.new(0, 20, 0),
		Transparency = 1, CanCollide = false })
	local bpl = Instance.new("PointLight"); bpl.Color = CRYSTAL_LIGHT:Lerp(Color3.new(1, 1, 1), 0.65); bpl.Brightness = 0.8; bpl.Range = half + 30; bpl.Shadows = false; bpl.Parent = bp
	bp.Parent = model


	-- supplies stacked along the walls (left behind, then gone entirely)
	if civ() > 0.35 then
		local wallIn = half - 3 -- inner face of the 6-thick walls
		for _ = 1, math.floor(civ() * 4 + rng:Float(0, 1.5)) do
			local d = DIR_VEC[rng:Pick({ "N", "S", "E", "W" })]
			local side = d:Cross(UP)
			local u = rng:Float(12, half - 10) * (rng:Chance(0.5) and 1 or -1) -- clear of the doorway
			local base = center + d * (wallIn - rng:Float(3, 5)) + side * u + UP * 1.5
			buildSupplies(model, rng, base, -d)
		end
	end
	return half
end

-- Scatter detail across the inward face of a wall slab: rough rock chunks for
-- texture, moss patches, cracked/broken rubble at the base, and embedded crystal
-- veins poking out of the stone. `inward` is the unit normal pointing into the
-- room; `acrossAxis` is the wall's length axis ("X" for N/S, "Z" for E/W).
local function decorateWall(model: Model, rng, wallPos: Vector3, wallLen: number, wallHeight: number, thickness: number, inward: Vector3, acrossAxis: string, shoring: boolean?)
	local faceY0 = wallPos.Y - wallHeight / 2
	-- a unit vector along the wall's length
	local along = acrossAxis == "X" and Vector3.new(1, 0, 0) or Vector3.new(0, 0, 1)
	-- the face plane sits at the inward surface of the slab
	local facePos = wallPos + inward * (thickness / 2)

	local function onFace(u: number, y: number, outwardOffset: number): Vector3
		-- u in [-wallLen/2, wallLen/2] along the wall, y absolute world height
		return Vector3.new(facePos.X, 0, facePos.Z)
			+ along * u
			+ inward * outwardOffset
			+ Vector3.new(0, y, 0)
	end

	-- 1) rough rock chunks across the face for texture/relief
	local chunks = math.floor(wallLen / 10) + rng:Int(1, 3)
	for _ = 1, chunks do
		local u = rng:Float(-wallLen / 2 + 2, wallLen / 2 - 2)
		local y = faceY0 + rng:Float(2, wallHeight - 3)
		local cs = rng:Float(2.5, 6)
		part({
			Name = "WallRock",
			Size = Vector3.new(cs, cs * rng:Float(0.7, 1.3), cs * rng:Float(0.7, 1.2)),
			-- mostly sunk into the wall so they read as relief, not floating tiles
			CFrame = CFrame.new(onFace(u, y, -cs * rng:Float(0.15, 0.35)))
				* CFrame.Angles(rng:Float(-0.7, 0.7), rng:Float(0, 6.28), rng:Float(-0.7, 0.7)),
			Color = rng:Chance(0.5) and STONE_DARK or STONE_MID,
			Material = Enum.Material.Rock,
		}).Parent = model
	end

	-- 2) (flat moss slabs removed: in the dark they read as floating cards)

	-- 3) cracks / broken rubble piled at the base
	local rubble = rng:Int(2, 4)
	for _ = 1, rubble do
		local u = rng:Float(-wallLen / 2 + 2, wallLen / 2 - 2)
		for _ = 1, rng:Int(2, 4) do
			local rs = rng:Float(1, 3)
			part({
				Name = "Rubble", Shape = Enum.PartType.Block,
				Size = Vector3.new(rs, rs * rng:Float(0.6, 1), rs * rng:Float(0.6, 1)),
				CFrame = CFrame.new(onFace(u + rng:Float(-2, 2), faceY0 + rs / 2 + 1.5, rng:Float(1.5, 3.5)))
					* CFrame.Angles(rng:Float(0, 6.28), rng:Float(0, 6.28), rng:Float(0, 6.28)),
				Color = rng:Chance(0.5) and STONE_DARK or DIRT_COLOR,
				Material = Enum.Material.Slate,
			}).Parent = model
		end
	end

	-- 4) embedded crystal veins: small faceted nubs erupting from the stone
	if rng:Chance(0.15 + 0.65 * BIOME.Wild) then
		local veins = rng:Int(1, 3)
		for _ = 1, veins do
			local col = rng:Pick(CRYSTAL_PALETTE):Lerp(CRYSTAL_CORE, 0.2)
			local u = rng:Float(-wallLen / 2 + 3, wallLen / 2 - 3)
			-- low on the wall, where light still shows the stone around it
			local yc = faceY0 + rng:Float(3, math.min(12, wallHeight - 5))
			-- crystal breaking out of the rock face (mesh), else a streak of nubs
			local vein = propTemplate("CrystalLow") and propMesh("CrystalLow",
				CFrame.lookAt(onFace(u, yc, -0.5), onFace(u, yc, 1)) * CFrame.Angles(-math.pi / 2, 0, 0)
					* CFrame.Angles(0, rng:Float(0, math.pi * 2), 0) * CFrame.new(0, -0.4, 0), rng:Float(1.8, 3.2))
			if vein then
				vein.Name = "CrystalVein"
				vein.TextureID = ""
				vein.Material = Enum.Material.Glass
				vein.Color = col
				vein.Transparency = 0.2
				vein.Reflectance = 0.05
				vein.CastShadow = false
				vein.Parent = model
			end
			local nubs = vein and 0 or rng:Int(3, 6)
			local dirUp = rng:Chance(0.5) and 1 or -1
			for k = 1, nubs do
				local uu = u + (k - nubs / 2) * rng:Float(1.0, 1.8)
				local yy = yc + dirUp * (k - nubs / 2) * rng:Float(0.6, 1.4)
				local nl = rng:Float(1.5, 3.5)
				-- nub points out of the wall (inward), slightly randomized
				part({
					Name = "CrystalVein",
					Size = Vector3.new(rng:Float(0.5, 1.1), rng:Float(0.5, 1.1), nl),
					-- rooted inside the stone so the nub erupts from the wall
					CFrame = CFrame.lookAt(onFace(uu, yy, -0.6), onFace(uu, yy, 1))
						* CFrame.Angles(rng:Float(-0.3, 0.3), rng:Float(-0.3, 0.3), rng:Float(0, 6.28))
						* CFrame.new(0, 0, -nl / 2),
					Color = col, Material = Enum.Material.Glass, Transparency = 0.2,
				}).Parent = model
			end
			-- a small light so the vein glows against the wall
			local lp = part({ Name = "VeinLight", Size = Vector3.new(1, 1, 1),
				Position = onFace(u, yc, 1.5), Transparency = 1, CanCollide = false })
			local pl = Instance.new("PointLight")
			pl.Color = CRYSTAL_LIGHT; pl.Brightness = 0.7; pl.Range = 12; pl.Parent = lp
			lp.Parent = model
		end
	end

	-- 5) timber shoring: posts against the rock with a beam along the top, and
	-- lanterns hung on some posts. Left to rot as the works were abandoned.
	local c = civ()
	if shoring and c > 0.4 then
		local ground = faceY0 + 1.5
		local postH = 16
		local n = math.max(2, math.floor(wallLen / 16) + 1)
		local prevTop: Vector3? = nil
		for k = 0, n - 1 do
			local u = -wallLen / 2 + 1.2 + (wallLen - 2.4) * k / (n - 1)
			if rng:Chance((1 - c) * 0.6) then -- post gone
				prevTop = nil
				continue
			end
			local foot = onFace(u, ground, 0.8)
			local lean = (c < 0.8) and Vector3.new(rng:Float(-1.2, 1.2), 0, rng:Float(-1.2, 1.2)) or Vector3.zero
			local top = foot + UP * postH + lean
			beam(model, foot, top, 1.4, woodColor(rng), "ShoringPost")
			if prevTop and rng:Chance(0.35 + 0.65 * c) then
				beam(model, prevTop, top, 1.2, woodColor(rng), "ShoringBeam")
			end
			prevTop = top
			if k % 3 == 1 then
				-- iron hook out from the post, lantern hanging off it
				local hook = foot + UP * 9 + inward * 0.7
				part({ Name = "LanternHook", Size = Vector3.new(0.2, 0.2, 1.4),
					CFrame = CFrame.lookAt(hook + inward * 0.7, hook + inward * 2),
					Color = IRON, Material = Enum.Material.Metal, CanCollide = false }).Parent = model
				buildLantern(model, hook + inward * 1.4 - UP * 0.9, lanternLit(rng))
			end
		end
		-- a beam that came down, lying at the foot of the wall
		if rng:Chance((1 - c) * 0.9) then
			local u = rng:Float(-wallLen / 2 + 4, wallLen / 2 - 8)
			local a = onFace(u, ground + 0.6, rng:Float(2, 4))
			local b = a + along * rng:Float(6, 10) + inward * rng:Float(-1.5, 1.5) + UP * rng:Float(0, 2.5)
			beam(model, a, b, 1.2, woodColor(rng), "FallenBeam")
		end
	end
end

-- build the 4 perimeter walls of a room, leaving gaps where `openDirs` say there's a doorway.
-- openDirs: set of "N","S","E","W". Returns table of doorway gap world centers by dir.
local function buildWalls(model: Model, rng, center: Vector3, size: number, openDirs)
	local half = size / 2
	local doorCenters = {}
	local THICK = 6
	-- inward normal for each direction (points into the room interior)
	local INWARD = {
		N = Vector3.new(0, 0, -1), S = Vector3.new(0, 0, 1),
		E = Vector3.new(-1, 0, 0), W = Vector3.new(1, 0, 0),
	}
	-- each wall is split into two segments around a central doorway gap (if open)
	local function wall(dir, isVertical, sign)
		local inward = INWARD[dir]
		local axis = isVertical and "X" or "Z"
		local open = openDirs[dir]
		if open then
			-- gap in the middle: build two side segments
			local segLen = (size - DOOR_WIDTH) / 2
			for s = -1, 1, 2 do
				local off = (DOOR_WIDTH / 2 + segLen / 2) * s
				local pos, sz
				if isVertical then -- N/S walls run along X
					pos = center + Vector3.new(off, WALL_HEIGHT/2, sign * half)
					sz = Vector3.new(segLen, WALL_HEIGHT, THICK)
				else               -- E/W walls run along Z
					pos = center + Vector3.new(sign * half, WALL_HEIGHT/2, off)
					sz = Vector3.new(THICK, WALL_HEIGHT, segLen)
				end
				part({ Name = "Wall", Size = sz, Position = pos, Color = STONE_MID, Material = Enum.Material.Rock }).Parent = model
				decorateWall(model, rng, pos, segLen, WALL_HEIGHT, THICK, inward, axis, true)
			end
			-- record the doorway gap center (on the wall plane)
			if isVertical then
				doorCenters[dir] = center + Vector3.new(0, WALL_HEIGHT/2, sign * half)
			else
				doorCenters[dir] = center + Vector3.new(sign * half, WALL_HEIGHT/2, 0)
			end
		else
			-- solid wall
			local pos, sz
			if isVertical then
				pos = center + Vector3.new(0, WALL_HEIGHT/2, sign * half)
				sz = Vector3.new(size, WALL_HEIGHT, THICK)
			else
				pos = center + Vector3.new(sign * half, WALL_HEIGHT/2, 0)
				sz = Vector3.new(THICK, WALL_HEIGHT, size)
			end
			part({ Name = "Wall", Size = sz, Position = pos, Color = STONE_MID, Material = Enum.Material.Rock }).Parent = model
			decorateWall(model, rng, pos, size, WALL_HEIGHT, THICK, inward, axis, true)
		end
	end
	wall("N", true, 1)
	wall("S", true, -1)
	wall("E", false, 1)
	wall("W", false, -1)
	return doorCenters
end

-- corridor connecting two adjacent room doorways
-- a wall-mounted torch: bracket + handle + flame with flickering light + smoke
local function buildTorch(model: Model, basePos: Vector3, wallNormal: Vector3)
	-- the torch leans a little out from its wall bracket
	local lean = CFrame.lookAt(basePos, basePos + wallNormal) * CFrame.Angles(math.rad(-15), 0, 0)
	local mesh = propMesh("WallTorch", lean * CFrame.new(0, -1.3, -0.55), 2.6)
	if mesh then
		mesh.Name = "WallTorch"
		mesh.Parent = model
		local tip = mesh.CFrame * Vector3.new(0, mesh.Size.Y / 2 + 0.25, 0)
		local flame = part({ Name = "TorchFlame", Shape = Enum.PartType.Ball, Size = Vector3.new(0.4, 0.6, 0.4),
			Position = tip, Color = Theme.Ember.FlameHot, Material = Enum.Material.Neon, Transparency = 0.2,
			CanCollide = false, CastShadow = false })
		local fire = Instance.new("Fire")
		fire.Heat = 9; fire.Size = 2.6
		fire.Color = Theme.Ember.Flame; fire.SecondaryColor = Theme.Ember.FlameDeep
		fire.Parent = flame
		local light = Instance.new("PointLight")
		light.Color = Theme.Ember.Light; light.Brightness = 3.2; light.Range = 30; light.Shadows = true; light.Parent = flame
		flame.Parent = model
		return
	end
	-- bracket bolted to the wall
	local bracket = part({
		Name = "TorchBracket", Size = Vector3.new(0.6, 0.6, 0.8),
		CFrame = CFrame.lookAt(basePos, basePos + wallNormal),
		Color = Color3.fromRGB(40, 34, 28), Material = Enum.Material.Metal, CanCollide = false,
	})
	bracket.Parent = model
	-- angled handle sticking out and up from the wall
	local handlePos = basePos + wallNormal * 1.0 + Vector3.new(0, 0.6, 0)
	local handle = part({
		Name = "TorchHandle", Size = Vector3.new(0.35, 2.4, 0.35),
		CFrame = CFrame.lookAt(handlePos, handlePos + wallNormal) * CFrame.Angles(math.rad(60), 0, 0),
		Color = Color3.fromRGB(70, 48, 30), Material = Enum.Material.Wood, CanCollide = false,
	})
	handle.Parent = model
	-- flame head (top of the handle)
	local headPos = handlePos + wallNormal * 0.7 + Vector3.new(0, 1.6, 0)
	local flame = part({
		Name = "TorchFlame", Shape = Enum.PartType.Ball, Size = Vector3.new(0.6, 0.9, 0.6),
		Position = headPos, Color = Theme.Ember.FlameHot,
		Material = Enum.Material.Neon, Transparency = 0.2, CanCollide = false, CastShadow = false,
	})
	-- particle fire + light + smoke
	local fire = Instance.new("Fire")
	fire.Heat = 9; fire.Size = 3.2
	fire.Color = Theme.Ember.Flame; fire.SecondaryColor = Theme.Ember.FlameDeep
	fire.Parent = flame
	local light = Instance.new("PointLight")
	light.Color = Theme.Ember.Light; light.Brightness = 3.2; light.Range = 30; light.Shadows = true; light.Parent = flame
	flame.Parent = model
end

local function buildCorridor(model: Model, rng, a: Vector3, b: Vector3)
	local mid = (a + b) / 2
	local diff = b - a
	local length = diff.Magnitude
	local horizontal = math.abs(diff.X) > math.abs(diff.Z)
	-- floor
	part({ Name = "CorridorFloor",
		Size = horizontal and Vector3.new(length, 3, DOOR_WIDTH) or Vector3.new(DOOR_WIDTH, 3, length),
		Position = Vector3.new(mid.X, a.Y - WALL_HEIGHT/2, mid.Z),
		Color = FLOOR_COLOR, Material = Enum.Material.Slate }).Parent = model
	-- ceiling
	part({ Name = "CorridorCeiling",
		Size = horizontal and Vector3.new(length, 3, DOOR_WIDTH) or Vector3.new(DOOR_WIDTH, 3, length),
		Position = Vector3.new(mid.X, a.Y - WALL_HEIGHT/2 + CEIL_HEIGHT, mid.Z),
		Color = STONE_DARK, Material = Enum.Material.Rock }).Parent = model
	-- side walls
	for s = -1, 1, 2 do
		local pos, sz
		if horizontal then
			pos = Vector3.new(mid.X, a.Y, mid.Z + s * (DOOR_WIDTH/2))
			sz = Vector3.new(length, WALL_HEIGHT, 4)
		else
			pos = Vector3.new(mid.X + s * (DOOR_WIDTH/2), a.Y, mid.Z)
			sz = Vector3.new(4, WALL_HEIGHT, length)
		end
		part({ Name = "Wall", Size = sz, Position = pos, Color = STONE_MID, Material = Enum.Material.Rock }).Parent = model

		local inwardN = horizontal and Vector3.new(0, 0, -s) or Vector3.new(-s, 0, 0)
		decorateWall(model, rng, pos, length, WALL_HEIGHT, 4, inwardN, horizontal and "X" or "Z")

		-- wild tunnels: only the odd torch left by whoever came before.
		-- (the worked mine lights its tunnels with lanterns, below)
		if civ() > 0.4 then continue end
		local count = math.max(1, math.floor(length / 22))
		local torchY = a.Y + 4
		for i = 1, count do
			if not rng:Chance(1.2 - BIOME.Wild) then continue end
			local frac = (i) / (count + 1)
			local along = (frac - 0.5) * length
			local wp
			if horizontal then
				wp = Vector3.new(mid.X + along, torchY, pos.Z + inwardN.Z * 2)
			else
				wp = Vector3.new(pos.X + inwardN.X * 2, torchY, mid.Z + along)
			end
			buildTorch(model, wp, inwardN)
		end
	end

	-- mine tunnels: timber frames with hanging lanterns, and a rail track
	local c = civ()
	if c <= 0.4 then return end
	local dirV = horizontal and Vector3.new(1, 0, 0) or Vector3.new(0, 0, 1)
	local sideV = horizontal and Vector3.new(0, 0, 1) or Vector3.new(1, 0, 0)
	local base = Vector3.new(mid.X, a.Y - WALL_HEIGHT / 2 + 1.5, mid.Z)
	local spacing = c > 0.9 and 12 or 18
	local i = 0
	for t = -length / 2 + 6, length / 2 - 6, spacing do
		i += 1
		local at = base + dirV * t
		local broken = rng:Chance((1 - c) * 0.7)
		local footL, footR = at - sideV * 5.2, at + sideV * 5.2
		local topL, topR = footL + UP * 13, footR + UP * 13
		if broken then
			-- one post standing, the cap fallen across the floor
			beam(model, footL, topL + dirV * rng:Float(-1, 1), 1.3, woodColor(rng), "FramePost")
			beam(model, at - sideV * 4 + UP * 0.6, at + sideV * 3 + dirV * rng:Float(-3, 3) + UP * 2,
				1.2, woodColor(rng), "FallenBeam")
		else
			beam(model, footL, topL, 1.3, woodColor(rng), "FramePost")
			beam(model, footR, topR, 1.3, woodColor(rng), "FramePost")
			beam(model, topL - sideV * 0.6 + UP * 0.6, topR + sideV * 0.6 + UP * 0.6, 1.3, woodColor(rng), "FrameCap")
			if i % 2 == 1 then
				part({ Name = "LanternChain", Size = Vector3.new(0.15, 1.6, 0.15), Position = at + UP * 12.4,
					Color = IRON, Material = Enum.Material.Metal, CanCollide = false }).Parent = model
				buildLantern(model, at + UP * 10.9, lanternLit(rng))
			end
		end
	end

	-- rails: sleepers and two iron rails; gaps where the track was torn up
	trackLayer = (trackLayer + 1) % 4
	local lift = trackLayer * 0.07
	local railTop = base + UP * (0.72 + lift) -- rides on the highest sleeper
	local runStart: number? = nil
	local function closeRun(t: number)
		if runStart and t - runStart > 2 then
			for r = -1, 1, 2 do
				local from = railTop + dirV * runStart + sideV * r * 2
				part({ Name = "Rail", Size = Vector3.new(0.35, 0.35, t - runStart),
					CFrame = CFrame.lookAt((from + from + dirV * (t - runStart)) / 2, from + dirV * (t - runStart) * 2),
					Color = IRON, Material = Enum.Material.Metal, CanCollide = false }).Parent = model
			end
		end
		runStart = nil
	end
	for t = -length / 2 + 1, length / 2 - 1, 3 do
		local gap = rng:Chance((1 - c) * 0.35)
		if gap then
			closeRun(t)
		else
			runStart = runStart or t
			if not rng:Chance((1 - c) * 0.5) then
				-- where tracks cross, sleepers from each sit at different heights
				local sp = base + dirV * t
				local y = 0.15 + lift + (math.floor(sp.X * 0.7 + sp.Z * 1.3) % 4) * 0.08
				part({ Name = "Sleeper", Size = Vector3.new(5.6, 0.3, 1),
					CFrame = CFrame.lookAt(sp + UP * y, sp + UP * y + sideV)
						* CFrame.Angles(0, math.rad(90), 0),
					Color = woodColor(rng), Material = Enum.Material.Wood, CanCollide = false }).Parent = model
			end
		end
	end
	closeRun(length / 2 - 1)
end

local DIRS = {
	N = Vector2.new(0, 1), S = Vector2.new(0, -1),
	E = Vector2.new(1, 0), W = Vector2.new(-1, 0),
}
local OPP = { N = "S", S = "N", E = "W", W = "E" }

-- Generate the room graph via a seeded random walk + a little branching.
-- rarity -> crystal color (also used by SpecialRooms to recolor on interact)
local RARITY_COLOR = {
	Common = Color3.fromRGB(180, 188, 200),
	Uncommon = Color3.fromRGB(90, 220, 130),
	Rare = Color3.fromRGB(80, 150, 255),
	Epic = Color3.fromRGB(190, 110, 255),
	Legendary = Color3.fromRGB(255, 195, 70),
}

-- Build a treasure CHEST (closed). The lid is a separate part tagged "ChestLid"
-- with a hinge attribute so SpecialRooms can swing it open on interact.
local function buildChest(model: Model, center: Vector3, roomId: number)
	local base = center + Vector3.new(0, 2, 0)
	-- helper: create a piece, tag it for reveal (SpecialPiece + its shown transparency)
	local function piece(props, shownT)
		props.Transparency = 1
		local p = part(props)
		p:SetAttribute("SpecialPiece", roomId)
		p:SetAttribute("ShownT", shownT)
		p.Parent = model
		return p
	end
	-- Hollow chest: an invisible interaction box + a shell of thin walls so the
	-- inside is empty and opening the lid reveals a cavity.
	local W, H, D = 6, 4, 4          -- outer dimensions
	local T = 0.5                    -- wall thickness
	-- invisible interaction box (always transparent; carries the interact tags)
	local body = piece({
		Name = "Interactable", Size = Vector3.new(W, H, D),
		Position = base, Color = Color3.fromRGB(96, 64, 36), Material = Enum.Material.Wood, CanCollide = false,
	}, 1)  -- ShownT = 1: this hitbox stays invisible even after reveal
	body:SetAttribute("RoomId", roomId)
	body:SetAttribute("InteractType", "treasure")
	body:SetAttribute("RevealColor", Color3.fromRGB(120, 230, 255))

	-- warm light hung above and in front, so it falls on the chest instead of
	-- burning inside it
	local lamp = piece({ Name = "ChestLight", Size = Vector3.one, Position = base + Vector3.new(0, 5, -4),
		CanCollide = false }, 1)
	local pl = Instance.new("PointLight")
	pl.Color = Color3.fromRGB(255, 210, 110); pl.Brightness = 1.6; pl.Range = 22; pl.Enabled = false; pl.Parent = lamp
	local tpl = propTemplate("Chest")
	if tpl and tpl:IsA("Model") and tpl:FindFirstChild("Base") and tpl:FindFirstChild("Lid") then
		-- generated chest: base + hinged lid, scaled to the old 6-wide footprint
		local src = tpl :: Model
		local cf0, size0 = src:GetBoundingBox()
		local k = W / size0.X
		local ground = base - Vector3.new(0, H / 2, 0)
		for _, name in { "Base", "Lid" } do
			local m = (src:FindFirstChild(name) :: MeshPart):Clone()
			local rel = cf0:ToObjectSpace(m.CFrame)
			m.Size *= k
			m.CFrame = CFrame.new(ground + Vector3.new(0, size0.Y * k / 2, 0)) * (rel - rel.Position) + rel.Position * k
			m.Anchored = true
			m.CanTouch = false
			m.CanQuery = false
			m.CanCollide = name == "Base"
			m.Name = name == "Lid" and "ChestLid" or "ChestBody"
			hidden(m, roomId, 0)
			if name == "Lid" then
				m:SetAttribute("RoomId", roomId)
				m:SetAttribute("HingeBackZ", base.Z + size0.Z * k / 2)
			end
			m.Parent = model
		end
		-- the glow inside, seen when the lid swings open
		piece({ Name = "ChestGlow", Size = Vector3.new(W * 0.6, 0.3, size0.Z * k * 0.55),
			Position = ground + Vector3.new(0, size0.Y * k * 0.62, 0), Color = Color3.fromRGB(255, 220, 120),
			Material = Enum.Material.Neon, CanCollide = false }, 0.25)
		return body
	end

	local WOOD = Color3.fromRGB(104, 70, 40)
	local WOOD_DARK = Color3.fromRGB(82, 54, 30)
	-- bottom
	piece({ Name = "ChestWall", Size = Vector3.new(W, T, D),
		Position = base + Vector3.new(0, -H/2 + T/2, 0), Color = WOOD_DARK,
		Material = Enum.Material.Wood, CanCollide = true }, 0)
	-- front / back walls (along X, thin in Z)
	for _, sz in { -1, 1 } do
		piece({ Name = "ChestWall", Size = Vector3.new(W, H - T, T),
			Position = base + Vector3.new(0, T/2, sz * (D/2 - T/2)), Color = WOOD,
			Material = Enum.Material.Wood, CanCollide = true }, 0)
	end
	-- left / right walls (along Z, thin in X)
	for _, sx in { -1, 1 } do
		piece({ Name = "ChestWall", Size = Vector3.new(T, H - T, D - 2*T),
			Position = base + Vector3.new(sx * (W/2 - T/2), T/2, 0), Color = WOOD,
			Material = Enum.Material.Wood, CanCollide = true }, 0)
	end
	-- metal banding wraps the outside
	for _, off in { -2, 2 } do
		piece({ Name = "ChestBand", Size = Vector3.new(0.4, H + 0.2, D + 0.2),
			Position = base + Vector3.new(off, 0, 0), Color = Color3.fromRGB(70, 55, 30),
			Material = Enum.Material.Metal, CanCollide = false }, 0)
	end
	piece({ Name = "ChestLock", Size = Vector3.new(1, 1, 0.6),
		Position = base + Vector3.new(0, 0.5, -D/2 - 0.1), Color = Color3.fromRGB(220, 180, 70),
		Material = Enum.Material.Metal, CanCollide = false }, 0)
	-- lid: separate, hinged at its back edge so SpecialRooms can swing it open
	local lid = piece({ Name = "ChestLid", Size = Vector3.new(W, 1.2, D + 0.2),
		Position = base + Vector3.new(0, H/2 + 0.6, 0), Color = WOOD,
		Material = Enum.Material.Wood, CanCollide = false }, 0)
	lid:SetAttribute("RoomId", roomId)
	lid:SetAttribute("HingeBackZ", base.Z + D/2)
	-- inner glow sitting low in the cavity
	piece({ Name = "ChestGlow", Size = Vector3.new(W - 1.4, 0.8, D - 1.4),
		Position = base + Vector3.new(0, -H/2 + T + 0.6, 0), Color = Color3.fromRGB(255, 220, 120),
		Material = Enum.Material.Neon, CanCollide = false }, 0.35)
	return body
end

-- Risk-and-reward shrines (Risk of Rain's Shrine of Chance, Isaac's devil
-- deals, Dead Cells' cursed chests). Each is a stone plinth with a glowing
-- focus and a floating label, hidden until the room is entered.
local SHRINES = {
	chance = {
		title = "Shrine of Chance", hint = "[E] Offer gold for a gift",
		stone = Color3.fromRGB(92, 84, 70), glow = Color3.fromRGB(255, 200, 80),
	},
	pact = {
		title = "Blood Pact", hint = "[E] Give 15% max health for a Rare gift",
		stone = Color3.fromRGB(46, 30, 34), glow = Color3.fromRGB(220, 30, 50),
	},
	cursed = {
		title = "Cursed Chest", hint = "[E] Great loot, but you will be cursed",
		stone = Color3.fromRGB(40, 34, 52), glow = Color3.fromRGB(150, 60, 255),
	},
	trial = {
		title = "Combat Shrine", hint = "[E] Summon a trial of elites",
		stone = Color3.fromRGB(70, 46, 40), glow = Color3.fromRGB(255, 110, 50),
	},
}

local function buildShrine(model: Model, center: Vector3, roomId: number, kind: string)
	local spec = SHRINES[kind]
	local function piece(props, shownT)
		props.Transparency = 1
		local p = part(props)
		p:SetAttribute("SpecialPiece", roomId)
		p:SetAttribute("ShownT", shownT)
		p.Parent = model
		return p
	end
	-- stepped plinth
	piece({ Name = "ShrineBase", Size = Vector3.new(11, 1.2, 11), Position = center + Vector3.new(0, 0.6, 0),
		Color = spec.stone, Material = Enum.Material.Slate, CanCollide = true }, 0)
	piece({ Name = "ShrineBase", Size = Vector3.new(7.5, 1.2, 7.5), Position = center + Vector3.new(0, 1.8, 0),
		Color = spec.stone, Material = Enum.Material.Cobblestone, CanCollide = true }, 0)
	local MESH = { chance = { "ShrineChance", 5.2, "Y" }, pact = { "ShrinePact", 5.4, "X" },
		trial = { "ShrineTrial", 7.5, "Y" }, cursed = { "CursedChest", 5.2, "X" } }
	local mspec = MESH[kind]
	local body = mspec and propMesh(mspec[1], CFrame.new(center + Vector3.new(0, 2.4, 0)), mspec[2], mspec[3])
	if body then
		body.Name = "ShrineBody"
		body.CanCollide = true
		hidden(body, roomId, 0)
		body.Parent = model
	elseif kind == "cursed" then
		-- a dark iron-bound chest under a violet glow
		piece({ Name = "CursedChest", Size = Vector3.new(5, 3, 3.4), Position = center + Vector3.new(0, 3.9, 0),
			Color = Color3.fromRGB(46, 36, 58), Material = Enum.Material.Wood, CanCollide = true }, 0)
		piece({ Name = "CursedLid", Size = Vector3.new(5.2, 1, 3.6), Position = center + Vector3.new(0, 5.9, 0),
			Color = Color3.fromRGB(36, 28, 46), Material = Enum.Material.Wood, CanCollide = false }, 0)
		for _, x in { -1.6, 1.6 } do
			piece({ Name = "CursedBand", Size = Vector3.new(0.4, 4.2, 3.8), Position = center + Vector3.new(x, 4.4, 0),
				Color = Color3.fromRGB(30, 26, 30), Material = Enum.Material.Metal, CanCollide = false }, 0)
		end
	else
		-- a pillar holding a floating focus
		piece({ Name = "ShrinePillar", Size = Vector3.new(2.6, 5, 2.6), Position = center + Vector3.new(0, 4.9, 0),
			Color = spec.stone, Material = Enum.Material.Slate, CanCollide = true }, 0)
		piece({ Name = "ShrineBowl", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.8, 4.4, 4.4),
			CFrame = CFrame.new(center + Vector3.new(0, 7.6, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			Color = Color3.fromRGB(60, 52, 44), Material = Enum.Material.Metal, CanCollide = false }, 0)
	end
	local focus = piece({
		Name = "Interactable", Shape = kind == "cursed" and Enum.PartType.Block or Enum.PartType.Ball,
		Size = kind == "cursed" and Vector3.new(6, 6, 6) or (body and Vector3.new(1.6, 1.6, 1.6) or Vector3.new(2.4, 2.4, 2.4)),
		Position = center + Vector3.new(0, kind == "cursed" and 4.5
			or (body and (2.4 + body.Size.Y + 1.6) or 9.4), 0),
		Color = spec.glow, Material = Enum.Material.Neon, CanCollide = false,
	}, kind == "cursed" and 1 or (body and 0.25 or 0.1))
	focus:SetAttribute("RoomId", roomId)
	focus:SetAttribute("InteractType", kind)
	local pl = Instance.new("PointLight")
	pl.Color = spec.glow; pl.Brightness = body and 1.8 or 4; pl.Range = body and 24 or 30; pl.Enabled = false; pl.Parent = focus
	local fx = Instance.new("ParticleEmitter")
	fx.Color = ColorSequence.new(spec.glow)
	fx.LightEmission = 1
	fx.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 0) })
	fx.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) })
	fx.Lifetime = NumberRange.new(1.2, 2)
	fx.Rate = 10
	fx.Speed = NumberRange.new(1, 3)
	fx.SpreadAngle = Vector2.new(180, 180)
	fx.Acceleration = Vector3.new(0, 2, 0)
	fx.Name = "RevealFx"
	fx.Enabled = false -- RoomController starts it on entry, so a hidden room stays hidden
	fx.Parent = focus
	-- floating label; RoomController enables it on entry
	local bb = Instance.new("BillboardGui")
	bb.Name = "ShrineLabel"
	bb.Size = UDim2.new(0, 260, 0, 54)
	bb.StudsOffset = Vector3.new(0, kind == "cursed" and 6 or 4, 0)
	bb.MaxDistance = 70
	bb.Enabled = false
	bb.Parent = focus
	local t = Instance.new("TextLabel")
	t.Name = "Title"
	t.BackgroundTransparency = 1
	t.Size = UDim2.new(1, 0, 0.55, 0)
	t.Font = Enum.Font.GothamBlack
	t.TextScaled = true
	t.TextColor3 = spec.glow
	t.TextStrokeTransparency = 0.3
	t.Text = spec.title
	t.Parent = bb
	local h = Instance.new("TextLabel")
	h.Name = "Hint"
	h.BackgroundTransparency = 1
	h.Position = UDim2.new(0, 0, 0.55, 0)
	h.Size = UDim2.new(1, 0, 0.45, 0)
	h.Font = Enum.Font.GothamMedium
	h.TextScaled = true
	h.TextColor3 = Color3.fromRGB(235, 228, 215)
	h.TextStrokeTransparency = 0.4
	h.Text = spec.hint
	h.Parent = bb
	return focus
end

-- the generated gem mesh (ReplicatedStorage.Assets.Hub.AltarGem), if present
local function altarGem(): MeshPart?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local hub = assets and assets:FindFirstChild("Hub")
	local g = hub and hub:FindFirstChild("AltarGem")
	return (g and g:IsA("MeshPart")) and g or nil
end

-- Build the ALTAR: a stepped stone dais, four carved pillars carrying small
-- shards, a rune ring and a floating crystal over a carved pedestal. All of
-- it is hidden until the room is entered; the crystal, shards and runes take
-- the granted boon's rarity colour when it is used.
local function buildAltarCrystal(model: Model, center: Vector3, roomId: number, rng)
	local base = center
	local floorY = center.Y + 1.5
	local WHITE = Color3.fromRGB(220, 230, 245)
	local TRIM = STONE_LIGHT:Lerp(Color3.fromRGB(200, 190, 170), 0.35)
	local spin = rng:Float(0, math.pi * 2)
	local function piece(props, shownT, glow: boolean?)
		props.Transparency = 1
		local p = part(props)
		p:SetAttribute("SpecialPiece", roomId)
		p:SetAttribute("ShownT", shownT)
		if glow then p:SetAttribute("AltarPiece", true) end
		p.Parent = model
		return p
	end
	local function disc(name, radius, top, h, color, material, collide)
		return piece({ Name = name, Shape = Enum.PartType.Cylinder, Size = Vector3.new(h, radius * 2, radius * 2),
			CFrame = CFrame.new(base.X, top - h / 2, base.Z) * CFrame.Angles(0, 0, math.rad(90)),
			Color = color, Material = material, CanCollide = collide }, 0)
	end
	local function block(name, size, cf, color, material, shownT, glow)
		return piece({ Name = name, Size = size, CFrame = cf, Color = color, Material = material,
			CanCollide = false }, shownT or 0, glow)
	end

	-- three stepped tiers (each step 0.8 high, faces well apart)
	disc("AltarStep1", 15, floorY + 0.8, 1.6, STONE_DARK, Enum.Material.Slate, true)
	disc("AltarStep1Lip", 15.3, floorY + 0.95, 0.3, TRIM, Enum.Material.Limestone, false)
	disc("AltarStep2", 11.5, floorY + 1.6, 1.6, STONE_MID, Enum.Material.Slate, true)
	disc("AltarStep2Lip", 11.8, floorY + 1.75, 0.3, TRIM, Enum.Material.Limestone, false)
	disc("AltarStep3", 8, floorY + 2.4, 1.6, STONE_DARK, Enum.Material.Slate, true)
	local top = floorY + 2.4

	-- rune ring on the top tier: 16 glowing marks
	for i = 1, 16 do
		local a = spin + i / 16 * math.pi * 2
		block("AltarRune", Vector3.new(0.5, 0.15, i % 2 == 0 and 1.6 or 0.8),
			CFrame.new(base.X + math.cos(a) * 6.6, top + 0.07, base.Z + math.sin(a) * 6.6) * CFrame.Angles(0, -a, 0),
			WHITE, Enum.Material.Neon, 0.15, true)
	end

	-- carved pedestal: plinth, waisted column, bowl
	block("AltarPlinth", Vector3.new(4.4, 1, 4.4), CFrame.new(base.X, top + 0.5, base.Z) * CFrame.Angles(0, spin, 0),
		STONE_MID, Enum.Material.Slate)
	block("AltarColumn", Vector3.new(2.4, 2.6, 2.4), CFrame.new(base.X, top + 2.3, base.Z) * CFrame.Angles(0, spin + math.pi / 4, 0),
		STONE_LIGHT, Enum.Material.Limestone)
	piece({ Name = "AltarBowl", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.7, 4.6, 4.6),
		CFrame = CFrame.new(base.X, top + 3.95, base.Z) * CFrame.Angles(0, 0, math.rad(90)),
		Color = TRIM, Material = Enum.Material.Limestone, CanCollide = false }, 0)
	piece({ Name = "AltarBowlGlow", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.2, 3.6, 3.6),
		CFrame = CFrame.new(base.X, top + 4.25, base.Z) * CFrame.Angles(0, 0, math.rad(90)),
		Color = WHITE, Material = Enum.Material.Neon, CanCollide = false }, 0.2, true)

	-- four pillars at the corners of the middle tier, each holding a shard
	for q = 0, 3 do
		local a = spin + math.pi / 4 + q * math.pi / 2
		local px, pz = base.X + math.cos(a) * 9.8, base.Z + math.sin(a) * 9.8
		local y0 = floorY + 1.6
		block("AltarPillarBase", Vector3.new(1.9, 0.8, 1.9), CFrame.new(px, y0 + 0.4, pz) * CFrame.Angles(0, a, 0),
			STONE_MID, Enum.Material.Slate)
		block("AltarPillar", Vector3.new(1.2, 5.6, 1.2), CFrame.new(px, y0 + 3.6, pz) * CFrame.Angles(0, a + math.pi / 4, 0),
			STONE_LIGHT, Enum.Material.Limestone)
		block("AltarPillarCap", Vector3.new(1.8, 0.5, 1.8), CFrame.new(px, y0 + 6.65, pz) * CFrame.Angles(0, a, 0),
			TRIM, Enum.Material.Limestone)
		local shard: BasePart
		local gem = altarGem()
		if gem then
			shard = gem:Clone()
			shard.Name = "AltarShard"
			shard.Size = Vector3.new(0.75, 1.9, 0.75)
			shard.CFrame = CFrame.new(px, y0 + 8.1, pz) * CFrame.Angles(0, a, 0)
			shard.Color = WHITE
			shard.Transparency = 1
			shard:SetAttribute("SpecialPiece", roomId)
			shard:SetAttribute("ShownT", 0.05)
			shard:SetAttribute("AltarPiece", true)
			shard.Parent = model
		else
			shard = block("AltarShard", Vector3.new(0.7, 1.8, 0.7),
				CFrame.new(px, y0 + 8.2, pz) * CFrame.Angles(0, a, math.rad(45)) * CFrame.Angles(math.rad(45), 0, 0),
				WHITE, Enum.Material.Neon, 0.1, true)
		end
		shard:SetAttribute("BobAmp", 0.35); shard:SetAttribute("BobSpeed", 1.6)
		shard:SetAttribute("BobSpin", 1.2); shard:SetAttribute("BobKeep", true)
		shard:SetAttribute("BobPhase", q * 1.3)
		CollectionService:AddTag(shard, "Bob")
	end

	-- the floating crystal: an elongated octahedron (prism + two four-wedge
	-- points), turning slowly as one piece about its own axis
	local cy = top + 8.9
	local pivot = Vector3.new(base.X, cy, base.Z)
	local function float(p: BasePart)
		p:SetAttribute("BobAmp", 0.45); p:SetAttribute("BobSpeed", 1.2); p:SetAttribute("BobSpin", 0.5)
		p:SetAttribute("BobKeep", true); p:SetAttribute("BobPivot", pivot); p:SetAttribute("BobPhase", 0)
		CollectionService:AddTag(p, "Bob")
	end
	local crystal: BasePart
	local gem = altarGem()
	if gem then
		crystal = gem:Clone()
		crystal.Name = "Interactable"
		crystal.Size = Vector3.new(3.3, 7.9, 3.3)
		crystal.CFrame = CFrame.new(pivot) * CFrame.Angles(0, spin, 0)
		crystal.Color = WHITE
		crystal.Transparency = 1
		crystal:SetAttribute("SpecialPiece", roomId)
		crystal:SetAttribute("ShownT", 0.05)
		crystal.Parent = model
	else
		crystal = piece({
			Name = "Interactable", Size = Vector3.new(2.4, 7, 2.4),
			CFrame = CFrame.new(pivot) * CFrame.Angles(0, spin + math.pi / 4, 0),
			Color = WHITE, Material = Enum.Material.Neon, CanCollide = false,
		}, 0.05)
	end
	crystal:SetAttribute("RoomId", roomId)
	crystal:SetAttribute("InteractType", "altar")
	crystal:SetAttribute("RevealColor", Color3.fromRGB(190, 110, 255))
	crystal:SetAttribute("IsRarityCrystal", true)
	float(crystal)
	-- rising motes
	local fx = Instance.new("ParticleEmitter")
	fx.Name = "AltarMotes"
	fx.Enabled = false
	fx.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	fx.LightEmission = 1
	fx.Color = ColorSequence.new(WHITE)
	fx.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 0) })
	fx.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) })
	fx.Lifetime = NumberRange.new(1.6, 2.6)
	fx.Rate = 14
	fx.Speed = NumberRange.new(1.5, 3)
	fx.SpreadAngle = Vector2.new(25, 25)
	fx.EmissionDirection = Enum.NormalId.Top
	fx.Parent = crystal
	local pl = Instance.new("PointLight")
	pl.Color = Color3.fromRGB(190, 110, 255); pl.Brightness = 2.2; pl.Range = 26; pl.Enabled = false; pl.Parent = crystal
	return crystal
end

-- Build a SHOP STALL: counter, posts, awning, and a hanging sign/banner.
local function buildShopStall(model: Model, center: Vector3, roomId: number)
	local base = center
	local function piece(props, shownT)
		props.Transparency = 1
		local p = part(props)
		p:SetAttribute("SpecialPiece", roomId)
		p:SetAttribute("ShownT", shownT)
		p.Parent = model
		return p
	end
	-- counter (interactable)
	local counter = piece({
		Name = "Interactable", Size = Vector3.new(9, 4, 3),
		Position = base + Vector3.new(0, 2, 0),
		Color = Color3.fromRGB(110, 78, 44), Material = Enum.Material.Wood, CanCollide = true,
	}, 0)
	counter:SetAttribute("RoomId", roomId)
	counter:SetAttribute("InteractType", "shop")
	counter:SetAttribute("RevealColor", Color3.fromRGB(255, 205, 90))
	local lamp = piece({ Name = "StallLight", Size = Vector3.one, Position = base + Vector3.new(0, 9, -9),
		CanCollide = false }, 1)
	local pl = Instance.new("PointLight")
	pl.Color = Color3.fromRGB(255, 205, 90); pl.Brightness = 2.2; pl.Range = 34; pl.Enabled = false; pl.Parent = lamp
	local stall = propMesh("Stall", CFrame.new(base), 12, "X")
	if stall then
		-- the generated stall is the look; the counter becomes its hitbox
		counter:SetAttribute("ShownT", 1)
		stall.Name = "Stall"
		stall.CanCollide = true
		hidden(stall, roomId, 0)
		stall.Parent = model
		return counter
	end
	piece({ Name = "StallTop", Size = Vector3.new(9.6, 0.5, 3.6),
		Position = base + Vector3.new(0, 4.2, 0), Color = Color3.fromRGB(140, 100, 60),
		Material = Enum.Material.Wood, CanCollide = false }, 0)
	for _, p in { Vector3.new(-4.5, 0, -1.5), Vector3.new(4.5, 0, -1.5), Vector3.new(-4.5, 0, 1.5), Vector3.new(4.5, 0, 1.5) } do
		piece({ Name = "StallPost", Size = Vector3.new(0.5, 9, 0.5),
			Position = base + p + Vector3.new(0, 4.5, 0), Color = Color3.fromRGB(80, 56, 32),
			Material = Enum.Material.Wood, CanCollide = false }, 0)
	end
	for _, s in { -1, 1 } do
		piece({ Name = "StallAwning", Size = Vector3.new(9.5, 0.3, 3),
			CFrame = CFrame.new(base + Vector3.new(0, 9, s * 1.6)) * CFrame.Angles(math.rad(s * 28), 0, 0),
			Color = s == -1 and Color3.fromRGB(150, 40, 40) or Color3.fromRGB(220, 210, 200),
			Material = Enum.Material.Fabric, CanCollide = false }, 0)
	end
	-- hanging sign with a SHOP banner
	local sign = piece({ Name = "StallSign", Size = Vector3.new(5, 2.5, 0.3),
		Position = base + Vector3.new(0, 6.5, -2.2), Color = Color3.fromRGB(60, 44, 28),
		Material = Enum.Material.Wood, CanCollide = false }, 0)
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.new(0, 150, 0, 60); bb.AlwaysOnTop = false; bb.Enabled = false
	bb.Adornee = sign; bb.Parent = sign
	local lbl = Instance.new("TextLabel")
	lbl.BackgroundTransparency = 1; lbl.Size = UDim2.new(1, 0, 1, 0)
	lbl.Font = Enum.Font.GothamBold; lbl.TextSize = 22; lbl.TextColor3 = Color3.fromRGB(255, 220, 150)
	lbl.TextStrokeTransparency = 0.3; lbl.Text = "SHOP"; lbl.Parent = bb
	return counter
end

-- The last pass over a finished scene, before it is shown.
local function settle(model: Model, ground: number, floor: number)
	-- foes walk on square bodies that catch on any raised edge, and stood stuck
	-- on flagstones and rubble. Whatever lies low on the floor lets them through;
	-- heroes still step on it (see EnemyService:Init).
	for i, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			if d.CanCollide then
				local top = d.Position.Y + d.Size.Y / 2 - ground
				if top > 0.02 and top < 3.2 then d.CollisionGroup = "LowDecor" end
			end
			-- there is no sun down here and no lamp casts shadows, so rocks, timber
			-- and crates only cost the shadow pass; the shell still shuts out the sky
			if d.CastShadow and not SHELL[d.Name] then d.CastShadow = false end
		elseif d:IsA("PointLight") then
			-- one level for every lamp: softer and a little wider, so whatever stands
			-- under one keeps its own colours (the stone itself is lighter, see Theme)
			d.Brightness *= 0.6
			d.Range = math.min(d.Range * 1.15, 60)
			d.Color = d.Color:Lerp(Color3.fromRGB(255, 226, 200), 0.3)
		end
		if i % 500 == 0 then breathe(floor) end
	end
	SceneOptimizer.optimize(model, 2000)
end

-- Yields while it builds (see breathe); the floor enters the world whole, at the end.
-- `gloom` (Shared/Stairs): fewer lights, and on a dark floor treasure rooms on top
-- of the rest. They come after every throw of this floor's dice, so the other
-- rooms are the ones the lit floor of this seed has.
-- `bossOnly`: the way in and the boss's hall, nothing between (the Boss Rush)
function FloorGenerator:Build(floor: number, seed: number, origin: Vector3, gloom: Stairs.Gloom?, bossOnly: boolean?): any
	applyBiome(floor)
	sliceEnd = os.clock() + SLICE
	local rng = RNG.new(seed + floor * 104729)
	-- floors grow with depth: quick early ones (3-6 rooms), sprawling deep ones
	local minRooms, maxRooms = GameConfig.RoomRange(floor)
	local roomCount = bossOnly and 1 or rng:Int(minRooms, maxRooms)

	-- 1) lay out rooms on a grid using a random walk so they're always connected
	local occupied = {}            -- ["x,y"] = roomId
	local roomList = {}            -- array of { id, gx, gy }
	local function keyOf(x, y) return x .. "," .. y end

	local cx, cy = 0, 0
	occupied[keyOf(cx, cy)] = 1
	roomList[1] = { id = 1, gx = cx, gy = cy }

	local cursorX, cursorY = cx, cy
	while #roomList < roomCount do
		-- random walk, occasionally restart from a random existing room to branch
		if rng:Chance(0.25) then
			local r = rng:Pick(roomList)
			cursorX, cursorY = r.gx, r.gy
		end
		local dirName = rng:Pick({ "N", "S", "E", "W" })
		local d = DIRS[dirName]
		local nx, ny = cursorX + d.X, cursorY + d.Y
		if not occupied[keyOf(nx, ny)] then
			local id = #roomList + 1
			occupied[keyOf(nx, ny)] = id
			roomList[id] = { id = id, gx = nx, gy = ny }
			cursorX, cursorY = nx, ny
		else
			cursorX, cursorY = nx, ny  -- move through existing
		end
	end

	-- 2) determine adjacency (doorways) between grid-neighbor rooms
	local function neighborId(gx, gy, dir)
		local d = DIRS[dir]
		return occupied[keyOf(gx + d.X, gy + d.Y)]
	end

	-- 3) pick spawn (room 1) and exit (room farthest from spawn by grid distance)
	local spawnRoomId = 1
	local exitRoomId, bestDist = 1, -1
	for _, r in roomList do
		if r.id == spawnRoomId then continue end
		local dist = math.abs(r.gx) + math.abs(r.gy)
		if dist > bestDist then bestDist = dist; exitRoomId = r.id end
	end
	-- with only one room, force a second so there's always somewhere to fight
	if exitRoomId == spawnRoomId then
		local d = DIRS[rng:Pick({ "N", "S", "E", "W" })]
		local nx, ny = roomList[1].gx + d.X, roomList[1].gy + d.Y
		local id = #roomList + 1
		occupied[keyOf(nx, ny)] = id
		roomList[id] = { id = id, gx = nx, gy = ny }
		exitRoomId = id
	end

	-- 3b) designate some non-spawn/non-exit rooms as SPECIAL (non-combat).
	-- Rooms directly adjacent to the spawn room are excluded so the first room
	-- the player enters from spawn is always a combat room.
	local specialType = {}
	local spawnGX, spawnGY = roomList[spawnRoomId].gx, roomList[spawnRoomId].gy
	local function adjacentToSpawn(r)
		return math.abs(r.gx - spawnGX) + math.abs(r.gy - spawnGY) <= 1
	end
	local candidates = {}
	for _, r in roomList do
		if r.id ~= spawnRoomId and r.id ~= exitRoomId and not adjacentToSpawn(r) then
			table.insert(candidates, r.id)
		end
	end
	-- shuffle candidates and assign up to a few specials based on room count
	candidates = rng:Shuffle(candidates)
	local maxSpecials = math.min(#candidates, 1 + math.floor(#roomList / 4))
	-- the risky rooms join from the second floor on
	local pool = { "shop", "treasure", "altar", "chance" }
	if floor >= 2 then
		table.insert(pool, "pact")
		table.insert(pool, "cursed")
		table.insert(pool, "trial")
	end
	-- a traveller with an offer (StrangerService puts them there): twice as likely as any other
	if floor >= Strangers.FROM then
		table.insert(pool, "stranger")
		table.insert(pool, "stranger")
	end
	for i = 1, maxSpecials do
		local pick = rng:Pick(pool)
		specialType[candidates[i]] = pick
		-- one merchant a floor
		if pick == "shop" then table.remove(pool, table.find(pool, "shop")) end
		-- and one stranger
		while pick == "stranger" and table.find(pool, "stranger") do table.remove(pool, table.find(pool, "stranger")) end
	end

	if gloom and gloom.dark then
		for _ = 1, Stairs.TUNE.Treasure do
			local gx, gy = Stairs.extraCell(roomList, spawnRoomId, exitRoomId, seed, floor)
			local id = #roomList + 1
			occupied[keyOf(gx, gy)] = id
			roomList[id] = { id = id, gx = gx, gy = gy }
			specialType[id] = "treasure"
		end
	end

	-- 4) build geometry
	local model = Instance.new("Model")
	model.Name = "Floor_" .. floor

	local rooms = {}
	for _, r in roomList do
		local size = rng:Int(80, 130)
		local center = origin + Vector3.new(r.gx * CELL_SPACING, 0, r.gy * CELL_SPACING)
		local roomRng = RNG.new(seed + floor * 1000 + r.id * 31)
		local half = buildRoom(model, roomRng, center, size, floor)
		breathe(floor)

		-- which directions have a neighbor => doorway opening
		local openDirs = {}
		local doorways = {}
		for dirName in DIRS do
			local nId = neighborId(r.gx, r.gy, dirName)
			if nId then
				openDirs[dirName] = true
				table.insert(doorways, { toId = nId, dir = dirName })
			end
		end
		local doorCenters = buildWalls(model, roomRng, center, size, openDirs)
		buildPaths(model, roomRng, center, half, openDirs)
		-- a camp at the start of every floor: heroes sleep there (CampService)
		local camp = nil
		if r.id == spawnRoomId then
			camp = buildCamp(model, roomRng, center + Vector3.new(15, 1.5, 12))
			if floor >= 2 then campSign(camp.ember) end
		end

		-- room-enter trigger bounds (a bit inside the walls)
		local triggerMin = center + Vector3.new(-half + 8, -4, -half + 8)
		local triggerMax = center + Vector3.new(half - 8, WALL_HEIGHT, half - 8)

		-- enemy spawn points (ring)
		local spawnPoints = {}
		local ring = half - 16
		for i = 1, 8 do
			local a = (i / 8) * math.pi * 2
			table.insert(spawnPoints, center + Vector3.new(math.cos(a) * ring, 4, math.sin(a) * ring))
		end

		local rType = specialType[r.id] or "combat"

		rooms[r.id] = {
			id = r.id, gridX = r.gx, gridY = r.gy, center = center, size = size,
			isSpawn = (r.id == spawnRoomId), isExit = (r.id == exitRoomId),
			roomType = rType,
			doorways = doorways, doorCenters = doorCenters,
			triggerMin = triggerMin, triggerMax = triggerMax,
			spawnPoints = spawnPoints, camp = camp,
			cleared = false, entered = false, barriers = {}, gates = {},
			used = false,  -- for one-time special rooms (treasure/altar)
		}

		-- build a type-specific interactable for special rooms.
		-- IMPORTANT: all pieces start HIDDEN (Transparency=1, lights off, labels off)
		-- so players can't tell a room is special until they enter; RoomController
		-- reveals them on entry by walking the model for matching RoomId pieces.
		-- (`center` is the middle of the floor slab: they stand on top of it)
		local ground = center + Vector3.new(0, 1.5, 0)
		if r.id == spawnRoomId then clearRocks(model, center, 10)
		elseif rType == "altar" then clearRocks(model, center, 19)
		elseif rType == "shop" or rType == "treasure" or rType == "stranger" or SHRINES[rType] then clearRocks(model, center, 12) end
		if rType == "shop" then
			buildShopStall(model, ground, r.id)
		elseif rType == "treasure" then
			buildChest(model, ground, r.id)
		elseif rType == "altar" then
			buildAltarCrystal(model, center, r.id, roomRng)
		elseif SHRINES[rType] then
			buildShrine(model, ground, r.id, rType)
		end
		breathe(floor)
	end

	-- 5) build corridors between adjacent rooms (dedupe by id pair)
	local built = {}
	for id, room in rooms do
		for _, dw in room.doorways do
			local a, b = math.min(id, dw.toId), math.max(id, dw.toId)
			local pairKey = a .. "-" .. b
			if not built[pairKey] then
				built[pairKey] = true
				local fromC = room.doorCenters[dw.dir]
				local toRoom = rooms[dw.toId]
				local toC = toRoom.doorCenters[OPP[dw.dir]]
				if fromC and toC then
					buildCorridor(model, RNG.new(seed + floor * 7919 + a * 131 + b), fromC, toC)
					breathe(floor)
				end
			end
		end
	end

	-- 6) exit door (glowing teal archway) in the exit room center-ish.
	-- Starts HIDDEN so its glow doesn't reveal the exit room from across the floor;
	-- RoomController reveals it when the player enters the exit room.
	local exitRoom = rooms[exitRoomId]
	local doorPos = exitRoom.center + Vector3.new(0, 8, 0)
	local door = part({
		Name = "ExitDoor", Size = Vector3.new(10, 16, 0.4), Position = doorPos,
		Color = CRYSTAL_CORE, Material = Enum.Material.Slate, Transparency = 1, CanCollide = false,
	})
	door:SetAttribute("IsExitDoor", true)
	door.CastShadow = false
	-- the stone it hangs in. Nothing to bump into: this is the middle of the
	-- room, and on boss floors the fight goes right through it
	local function frame(size: Vector3, at: Vector3)
		part({ Name = "ExitFrame", Size = size, Position = doorPos + at, Color = Color3.fromRGB(74, 68, 70),
			Material = Enum.Material.Slate, Transparency = 0, CanCollide = false, CanQuery = false, Parent = door })
	end
	for _, x in { -6.1, 6.1 } do
		frame(Vector3.new(2.4, 16.4, 2.8), Vector3.new(x, 0.2, 0))
		frame(Vector3.new(3.6, 2, 4), Vector3.new(x, -7, 0))
		frame(Vector3.new(3.2, 1.2, 3.6), Vector3.new(x, 7.8, 0))
	end
	frame(Vector3.new(16.4, 2.4, 3.2), Vector3.new(0, 9.6, 0))
	frame(Vector3.new(3, 3.4, 3.8), Vector3.new(0, 9.8, 0))
	for _, f in door:GetChildren() do (f :: BasePart).Transparency = 1 end
	local motes = Instance.new("ParticleEmitter")
	motes.Name = "Motes"
	motes.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	motes.Color = ColorSequence.new(CRYSTAL_CORE)
	motes.LightEmission = 0.8
	motes.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 0) })
	motes.Lifetime = NumberRange.new(1.6, 2.6)
	motes.Speed = NumberRange.new(0.6, 1.6)
	motes.SpreadAngle = Vector2.new(30, 30)
	motes.Rate = 14
	motes.Enabled = false
	motes.Parent = door
	local dl = Instance.new("PointLight"); dl.Color = CRYSTAL_CORE; dl.Brightness = 4; dl.Range = 40; dl.Enabled = false; dl.Parent = door
	door.Parent = model
	exitRoom.exitDoor = door

	-- nothing hangs or stands in front of the way out
	for _, d in model:GetChildren() do
		if (d.Name == "Stalactite" or d.Name == "Stalagmite" or d.Name == "Boulder") and d:IsA("BasePart")
			and ((d.Position - doorPos) * Vector3.new(1, 0, 1)).Magnitude < 13 then
			d:Destroy()
		end
	end
	if gloom then DarkStair.dimLamps(model, gloom.dim) end
	settle(model, origin.Y + 1.5, floor)
	model.Parent = workspace

	return {
		model = model, rooms = rooms,
		spawnRoomId = spawnRoomId, exitRoomId = exitRoomId,
		spawnCFrame = CFrame.new(rooms[spawnRoomId].center + Vector3.new(0, 6, 0)),
		origin = origin,
		roomCount = #roomList,
	}
end

-- One closed cave room with a camp in it, for raids on saved camps (CampRaids).
-- `way` is where raiders come in and leave: a doorway, shut with stone.
function FloorGenerator:BuildCampsite(floor: number, seed: number, origin: Vector3): any
	applyBiome(floor)
	sliceEnd = os.clock() + SLICE
	local rng = RNG.new(seed)
	local model = Instance.new("Model")
	model.Name = "Campsite"
	local half = buildRoom(model, rng, origin, 96, floor)
	breathe(floor)
	local doors = buildWalls(model, rng, origin, 96, { S = true })
	local door = doors.S
	part({ Name = "RoomGate", Size = Vector3.new(DOOR_WIDTH + 2, WALL_HEIGHT, 4), Position = door,
		Color = Color3.fromRGB(54, 60, 72), Material = Enum.Material.Rock }).Parent = model
	local fire = origin + Vector3.new(0, 1.5, 18)
	local way = origin + Vector3.new(0, 1.5, 12 - half)
	clearAround(model, way, 12)
	local camp = buildCamp(model, rng, fire)
	part({ Name = "WayBack", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.3, 11, 11),
		CFrame = CFrame.new(way + UP * 0.15) * CFrame.Angles(0, 0, math.rad(90)),
		Color = CRYSTAL_CORE, Material = Enum.Material.Neon, Transparency = 0.55, CanCollide = false }).Parent = model
	settle(model, origin.Y + 1.5, floor)
	model.Parent = workspace
	return { model = model, center = origin, half = half, camp = camp, way = way }
end

return FloorGenerator
