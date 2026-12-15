--!strict
-- FloorGenerator
-- Builds a whole FLOOR as a connected graph of cave rooms (3-11) laid out on a
-- grid and joined by corridors with sealable doorways. One room is the spawn
-- room; one (the farthest) holds the exit door to the next floor. Each room is a
-- teal-lit cave chamber with varied size/crystal density. Seeded => reproducible.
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

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RNG = require(ReplicatedStorage.Shared.RNG)

local FloorGenerator = {}

local CELL_SPACING = 200          -- distance between room centers on the grid
local WALL_HEIGHT = 38
local CEIL_HEIGHT = 40
local DOOR_WIDTH = 16

local STONE_DARK = Color3.fromRGB(34, 40, 50)
local STONE_MID = Color3.fromRGB(48, 56, 68)
local STONE_LIGHT = Color3.fromRGB(60, 70, 84)
local FLOOR_COLOR = Color3.fromRGB(40, 47, 57)
local MOSS_DARK = Color3.fromRGB(46, 72, 38)
local MOSS_MID = Color3.fromRGB(70, 104, 52)
local DIRT_COLOR = Color3.fromRGB(58, 48, 38)
local CRYSTAL_COLOR = Color3.fromRGB(90, 220, 255)
local CRYSTAL_PALETTE = {
	Color3.fromRGB(90, 220, 255),   -- cyan
	Color3.fromRGB(150, 120, 255),  -- violet
	Color3.fromRGB(80, 140, 255),   -- blue
	Color3.fromRGB(120, 255, 210),  -- teal-green
	Color3.fromRGB(255, 120, 200),  -- magenta
	Color3.fromRGB(255, 180, 90),   -- amber
	Color3.fromRGB(180, 255, 120),  -- lime
	Color3.fromRGB(255, 90, 110),   -- ruby
}

local function part(props): BasePart
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = true
	for k, v in props do
		(p :: any)[k] = v
	end
	return p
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

	-- ground rock patches
	for _ = 1, 8 do
		part({ Size = Vector3.new(rng:Int(8, 18), 0.4, rng:Int(8, 18)),
			Position = center + Vector3.new(rng:Int(-half + 6, half - 6), 1.6, rng:Int(-half + 6, half - 6)),
			Color = rng:Chance(0.5) and STONE_DARK or STONE_MID, Material = Enum.Material.Slate,
			Orientation = Vector3.new(0, rng:Int(0, 360), 0) }).Parent = model
	end

	-- stalactites
	for _ = 1, 10 + floor do
		local len = rng:Int(6, 14)
		part({ Name = "Stalactite", Size = Vector3.new(rng:Int(2, 5), len, rng:Int(2, 5)),
			Position = center + Vector3.new(rng:Int(-half + 8, half - 8), CEIL_HEIGHT - len / 2 - 1, rng:Int(-half + 8, half - 8)),
			Color = STONE_MID, Material = Enum.Material.Rock, CanCollide = false,
			Orientation = Vector3.new(rng:Int(-6, 6), 0, rng:Int(-6, 6)) }).Parent = model
	end

	-- stalagmites + boulders
	for _ = 1, 5 + math.floor(floor / 2) do
		local px, pz = rng:Int(-half + 14, half - 14), rng:Int(-half + 14, half - 14)
		if math.abs(px) < 10 and math.abs(pz) < 10 then continue end
		if rng:Chance(0.5) then
			local h = rng:Int(8, 18)
			part({ Name = "Stalagmite", Size = Vector3.new(rng:Int(3, 6), h, rng:Int(3, 6)),
				Position = center + Vector3.new(px, h / 2 + 1.5, pz), Color = STONE_LIGHT,
				Material = Enum.Material.Rock, Orientation = Vector3.new(rng:Int(-5,5), rng:Int(0,360), rng:Int(-5,5)) }).Parent = model
		else
			for _ = 1, rng:Int(2, 3) do
				local r = rng:Int(3, 6)
				part({ Name = "Boulder", Shape = Enum.PartType.Ball, Size = Vector3.new(r, r, r),
					Position = center + Vector3.new(px + rng:Int(-4,4), r/2 + 1.5, pz + rng:Int(-4,4)),
					Color = rng:Chance(0.5) and STONE_DARK or STONE_MID, Material = Enum.Material.Slate }).Parent = model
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
			Color = col, Material = Enum.Material.Neon, Transparency = 0,
			CanCollide = false,
		})
		lower.CFrame = baseCF * CFrame.new(0, lowerH / 2, 0)
		lower.Parent = model
		-- upper prism (narrower) stacked on top
		local upperH = h * 0.32
		local uw = width * 0.62
		local upper = part({
			Name = "Crystal", Size = Vector3.new(uw, upperH, uw * 0.85),
			Color = col, Material = Enum.Material.Neon, Transparency = 0,
			CanCollide = false,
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
			w.Material = Enum.Material.Neon
			w.Color = col
			w.Transparency = 0
			w.Size = Vector3.new(tw, tipH, tw)
			-- place each quarter so their tall corners meet at the center top
			w.CFrame = baseCF
				* CFrame.new(0, lowerH + upperH + tipH / 2, 0)
				* CFrame.Angles(0, math.rad(90 * q), 0)
				* CFrame.new(tw / 2, 0, tw / 2)
			w.Parent = model
		end
	end

	local density = rng:Int(3, 6)
	for _ = 1, density do
		local px, pz = rng:Int(-half + 12, half - 12), rng:Int(-half + 12, half - 12)
		if math.abs(px) < 9 and math.abs(pz) < 9 then continue end
		local clusterBase = center + Vector3.new(px, 1.6, pz)

		-- rocky base mound the crystals erupt from
		local moundR = rng:Int(4, 7)
		local mound = part({
			Name = "CrystalBase", Shape = Enum.PartType.Ball,
			Size = Vector3.new(moundR * 2, moundR, moundR * 2),
			Position = clusterBase, Color = STONE_DARK, Material = Enum.Material.Slate,
		})
		mound.Parent = model

		-- pick a palette of up to 3 colors for this cluster
		local nColors = rng:Int(1, 3)
		local palette = {}
		for _ = 1, nColors do
			table.insert(palette, rng:Pick(CRYSTAL_PALETTE))
		end

		-- a tall hero shard in the middle + a ring of smaller outward-tilted shards
		local heroH = rng:Int(7, 13)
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

		-- light the cluster in its dominant color
		local lp = part({ Name = "CrystalLight", Size = Vector3.new(1, 1, 1),
			Position = clusterBase + Vector3.new(0, heroH * 0.6, 0), Transparency = 1, CanCollide = false })
		local pl = Instance.new("PointLight")
		pl.Color = palette[1]; pl.Brightness = 3.5; pl.Range = 34; pl.Parent = lp
		lp.Parent = model
	end
	-- a readability beacon
	local bp = part({ Name = "Beacon", Size = Vector3.new(1,1,1), Position = center + Vector3.new(0, 20, 0),
		Transparency = 1, CanCollide = false })
	local bpl = Instance.new("PointLight"); bpl.Color = Color3.fromRGB(120,210,255); bpl.Brightness = 2; bpl.Range = half + 30; bpl.Parent = bp
	bp.Parent = model

	return half
end

-- Scatter detail across the inward face of a wall slab: rough rock chunks for
-- texture, moss patches, cracked/broken rubble at the base, and embedded crystal
-- veins poking out of the stone. `inward` is the unit normal pointing into the
-- room; `acrossAxis` is the wall's length axis ("X" for N/S, "Z" for E/W).
local function decorateWall(model: Model, rng, wallPos: Vector3, wallLen: number, wallHeight: number, thickness: number, inward: Vector3, acrossAxis: string)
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
	local chunks = math.floor(wallLen / 7) + rng:Int(2, 4)
	for _ = 1, chunks do
		local u = rng:Float(-wallLen / 2 + 2, wallLen / 2 - 2)
		local y = faceY0 + rng:Float(2, wallHeight - 3)
		local cs = rng:Float(2.5, 6)
		part({
			Name = "WallRock",
			Size = Vector3.new(cs, cs * rng:Float(0.7, 1.3), cs * rng:Float(0.7, 1.2)),
			CFrame = CFrame.new(onFace(u, y, rng:Float(0.2, 1.2)))
				* CFrame.Angles(rng:Float(0, 0.5), rng:Float(0, 6.28), rng:Float(0, 0.5)),
			Color = rng:Chance(0.5) and STONE_DARK or STONE_LIGHT,
			Material = Enum.Material.Rock,
		}).Parent = model
	end

	-- 2) moss patches (flat-ish, clinging near the base and in clumps)
	local mossCount = rng:Int(2, 5)
	for _ = 1, mossCount do
		local u = rng:Float(-wallLen / 2 + 2, wallLen / 2 - 2)
		local y = faceY0 + rng:Float(1, wallHeight * 0.55)
		local mw = rng:Float(3, 7)
		part({
			Name = "Moss",
			Size = Vector3.new(mw, rng:Float(2, 5), 0.5),
			CFrame = CFrame.new(onFace(u, y, 0.35))
				* (acrossAxis == "X" and CFrame.Angles(0, 0, 0) or CFrame.Angles(0, math.rad(90), 0))
				* CFrame.Angles(rng:Float(-0.2, 0.2), 0, rng:Float(-0.2, 0.2)),
			Color = rng:Chance(0.5) and MOSS_DARK or MOSS_MID,
			Material = Enum.Material.Grass,
		}).Parent = model
	end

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
	if rng:Chance(0.7) then
		local veins = rng:Int(1, 3)
		for _ = 1, veins do
			local col = rng:Pick(CRYSTAL_PALETTE)
			local u = rng:Float(-wallLen / 2 + 3, wallLen / 2 - 3)
			local yc = faceY0 + rng:Float(4, wallHeight - 5)
			-- a short streak of crystal nubs along a diagonal seam in the rock
			local nubs = rng:Int(3, 6)
			local dirUp = rng:Chance(0.5) and 1 or -1
			for k = 1, nubs do
				local uu = u + (k - nubs / 2) * rng:Float(1.0, 1.8)
				local yy = yc + dirUp * (k - nubs / 2) * rng:Float(0.6, 1.4)
				local nl = rng:Float(1.5, 3.5)
				-- nub points out of the wall (inward), slightly randomized
				part({
					Name = "CrystalVein",
					Size = Vector3.new(rng:Float(0.5, 1.1), rng:Float(0.5, 1.1), nl),
					CFrame = CFrame.lookAt(onFace(uu, yy, 0.2), onFace(uu, yy, 1))
						* CFrame.Angles(rng:Float(-0.3, 0.3), rng:Float(-0.3, 0.3), rng:Float(0, 6.28))
						* CFrame.new(0, 0, -nl / 2),
					Color = col, Material = Enum.Material.Neon, Transparency = 0,
				}).Parent = model
			end
			-- a small light so the vein glows against the wall
			local lp = part({ Name = "VeinLight", Size = Vector3.new(1, 1, 1),
				Position = onFace(u, yc, 1.5), Transparency = 1, CanCollide = false })
			local pl = Instance.new("PointLight")
			pl.Color = col; pl.Brightness = 2; pl.Range = 16; pl.Parent = lp
			lp.Parent = model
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
				decorateWall(model, rng, pos, segLen, WALL_HEIGHT, THICK, inward, axis)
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
			decorateWall(model, rng, pos, size, WALL_HEIGHT, THICK, inward, axis)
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
		Name = "TorchFlame", Shape = Enum.PartType.Ball, Size = Vector3.new(1.1, 1.6, 1.1),
		Position = headPos, Color = Color3.fromRGB(255, 150, 40),
		Material = Enum.Material.Neon, Transparency = 0.15, CanCollide = false,
	})
	-- particle fire + light + smoke
	local fire = Instance.new("Fire")
	fire.Heat = 8; fire.Size = 5
	fire.Color = Color3.fromRGB(255, 170, 60); fire.SecondaryColor = Color3.fromRGB(255, 90, 20)
	fire.Parent = flame
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 165, 70); light.Brightness = 5; light.Range = 26; light.Parent = flame
	flame.Parent = model
end

local function buildCorridor(model: Model, a: Vector3, b: Vector3)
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

		-- torches spaced along this wall, facing inward
		local inwardN = horizontal and Vector3.new(0, 0, -s) or Vector3.new(-s, 0, 0)
		local count = math.max(1, math.floor(length / 22))
		local torchY = a.Y + 4
		for i = 1, count do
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
	local pl = Instance.new("PointLight")
	pl.Color = Color3.fromRGB(255, 210, 110); pl.Brightness = 4; pl.Range = 26; pl.Enabled = false; pl.Parent = body
	return body
end

-- Build a big ALTAR CRYSTAL the player activates (rarity-colored on interact).
local function buildAltarCrystal(model: Model, center: Vector3, roomId: number, rng)
	local base = center
	local function piece(props, shownT)
		props.Transparency = 1
		local p = part(props)
		p:SetAttribute("SpecialPiece", roomId)
		p:SetAttribute("ShownT", shownT)
		p.Parent = model
		return p
	end
	-- stone dais
	piece({ Name = "AltarDais", Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(2, 10, 10), CFrame = CFrame.new(base + Vector3.new(0, 1, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = STONE_DARK, Material = Enum.Material.Slate, CanCollide = true }, 0)
	-- the big crystal (interactable). Neutral white until used; recolored by rarity.
	local crystal = piece({
		Name = "Interactable", Size = Vector3.new(3.4, 11, 3.4),
		Position = base + Vector3.new(0, 7, 0),
		Color = Color3.fromRGB(220, 230, 245), Material = Enum.Material.Neon, CanCollide = false,
		Orientation = Vector3.new(0, rng:Int(0, 90), 0),
	}, 0)
	crystal:SetAttribute("RoomId", roomId)
	crystal:SetAttribute("InteractType", "altar")
	crystal:SetAttribute("RevealColor", Color3.fromRGB(190, 110, 255))
	crystal:SetAttribute("IsRarityCrystal", true)
	-- crystal tip
	for q = 0, 3 do
		local w = Instance.new("CornerWedgePart")
		w.Name = "AltarTip"; w.Anchored = true; w.CanCollide = false
		w.Material = Enum.Material.Neon; w.Color = Color3.fromRGB(220, 230, 245); w.Transparency = 1
		w.Size = Vector3.new(1.7, 3, 1.7)
		w.CFrame = CFrame.new(base + Vector3.new(0, 12.5, 0))
			* CFrame.Angles(0, math.rad(90 * q), 0) * CFrame.new(0.85, 0, 0.85)
		w:SetAttribute("SpecialPiece", roomId)
		w:SetAttribute("ShownT", 0)
		w:SetAttribute("AltarPiece", true)
		w.Parent = model
	end
	local pl = Instance.new("PointLight")
	pl.Color = Color3.fromRGB(190, 110, 255); pl.Brightness = 5; pl.Range = 40; pl.Enabled = false; pl.Parent = crystal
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
	local pl = Instance.new("PointLight")
	pl.Color = Color3.fromRGB(255, 205, 90); pl.Brightness = 4; pl.Range = 34; pl.Enabled = false; pl.Parent = counter
	return counter
end

function FloorGenerator:Build(floor: number, seed: number, origin: Vector3): any
	local rng = RNG.new(seed + floor * 104729)
	local roomCount = rng:Int(3, 11)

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
	local pool = { "shop", "treasure", "altar" }
	for i = 1, maxSpecials do
		specialType[candidates[i]] = rng:Pick(pool)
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
			spawnPoints = spawnPoints,
			cleared = false, entered = false, barriers = {}, gates = {},
			used = false,  -- for one-time special rooms (treasure/altar)
		}

		-- build a type-specific interactable for special rooms.
		-- IMPORTANT: all pieces start HIDDEN (Transparency=1, lights off, labels off)
		-- so players can't tell a room is special until they enter; RoomController
		-- reveals them on entry by walking the model for matching RoomId pieces.
		if rType == "shop" then
			buildShopStall(model, center, r.id)
		elseif rType == "treasure" then
			buildChest(model, center, r.id)
		elseif rType == "altar" then
			buildAltarCrystal(model, center, r.id, roomRng)
		end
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
					buildCorridor(model, fromC, toC)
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
		Name = "ExitDoor", Size = Vector3.new(10, 16, 2), Position = doorPos,
		Color = CRYSTAL_COLOR, Material = Enum.Material.Slate, Transparency = 1, CanCollide = false,
	})
	door:SetAttribute("IsExitDoor", true)
	local dl = Instance.new("PointLight"); dl.Color = CRYSTAL_COLOR; dl.Brightness = 5; dl.Range = 40; dl.Enabled = false; dl.Parent = door
	door.Parent = model
	exitRoom.exitDoor = door

	model.Parent = workspace

	return {
		model = model, rooms = rooms,
		spawnRoomId = spawnRoomId, exitRoomId = exitRoomId,
		spawnCFrame = CFrame.new(rooms[spawnRoomId].center + Vector3.new(0, 6, 0)),
		origin = origin,
		roomCount = #roomList,
	}
end

return FloorGenerator
