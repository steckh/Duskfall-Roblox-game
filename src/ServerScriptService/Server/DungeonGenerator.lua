--!strict
-- DungeonGenerator
-- Builds a moody teal-lit cave arena out of Parts at runtime, seeded by the run
-- so layouts are reproducible. Produces: a rocky floor, jagged perimeter walls,
-- a ceiling with hanging stalactites, scattered stalagmites + boulders + rubble,
-- and glowing cyan crystal clusters (PointLights) for atmosphere and visibility.
-- Returns spawn info: where the player starts and a ring of enemy spawn points.
-- No imported meshes required; swap in your own cave models later by replacing Build.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RNG = require(ReplicatedStorage.Shared.RNG)

local DungeonGenerator = {}

local ARENA_BASE_SIZE = 110
local WALL_HEIGHT = 38
local CEIL_HEIGHT = 40

-- cave palette (cool stone tones)
local STONE_DARK = Color3.fromRGB(34, 40, 50)
local STONE_MID = Color3.fromRGB(48, 56, 68)
local STONE_LIGHT = Color3.fromRGB(60, 70, 84)
local FLOOR_COLOR = Color3.fromRGB(40, 47, 57)
local CRYSTAL_COLOR = Color3.fromRGB(90, 220, 255)

local function part(props): BasePart
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = true
	for k, v in props do
		(p :: any)[k] = v
	end
	return p
end

-- a tapered spike (cone-ish) used for stalactites/stalagmites/crystals
-- (kept simple: we use Blocks below for performance and reliability)

function DungeonGenerator:Build(floor: number, seed: number, originOffset: Vector3): any
	local rng = RNG.new(seed + floor * 7919)
	local size = ARENA_BASE_SIZE + math.min(floor * 4, 70)
	local origin = originOffset
	local half = size / 2

	local model = Instance.new("Model")
	model.Name = "Arena_Floor" .. floor

	-- ===== floor =====
	local floorPart = part({
		Name = "Floor",
		Size = Vector3.new(size, 3, size),
		Position = origin,
		Color = FLOOR_COLOR,
		Material = Enum.Material.Slate,
	})
	floorPart.Parent = model

	-- scattered darker rock patches on the ground for texture
	for _ = 1, 14 do
		local patch = part({
			Size = Vector3.new(rng:Int(8, 20), 0.4, rng:Int(8, 20)),
			Position = origin + Vector3.new(rng:Int(-half + 6, half - 6), 1.6, rng:Int(-half + 6, half - 6)),
			Color = rng:Chance(0.5) and STONE_DARK or STONE_MID,
			Material = Enum.Material.Slate,
			Orientation = Vector3.new(0, rng:Int(0, 360), 0),
		})
		patch.Parent = model
	end

	-- ===== ceiling =====
	local ceiling = part({
		Name = "Ceiling",
		Size = Vector3.new(size, 3, size),
		Position = origin + Vector3.new(0, CEIL_HEIGHT, 0),
		Color = STONE_DARK,
		Material = Enum.Material.Rock,
	})
	ceiling.Parent = model

	-- ===== perimeter walls (jagged: stacked offset blocks) =====
	local sides = {
		{ axis = "z", sign = 1 }, { axis = "z", sign = -1 },
		{ axis = "x", sign = 1 }, { axis = "x", sign = -1 },
	}
	for _, s in sides do
		local segments = 9
		for i = 1, segments do
			local t = (i - 0.5) / segments
			local along = (t - 0.5) * size
			local jitter = rng:Int(-3, 3)
			local pos
			if s.axis == "z" then
				pos = Vector3.new(along, WALL_HEIGHT / 2, s.sign * (half + jitter))
			else
				pos = Vector3.new(s.sign * (half + jitter), WALL_HEIGHT / 2, along)
			end
			local w = part({
				Name = "Wall",
				Size = (s.axis == "z")
					and Vector3.new(size / segments + 3, WALL_HEIGHT + rng:Int(-4, 8), 6)
					or Vector3.new(6, WALL_HEIGHT + rng:Int(-4, 8), size / segments + 3),
				Position = origin + pos,
				Color = rng:Chance(0.5) and STONE_DARK or STONE_MID,
				Material = Enum.Material.Rock,
			})
			w.Parent = model
		end
	end

	-- ===== stalactites (hang from ceiling) =====
	for _ = 1, 18 + floor do
		local px = rng:Int(-half + 10, half - 10)
		local pz = rng:Int(-half + 10, half - 10)
		local len = rng:Int(6, 16)
		local s = part({
			Name = "Stalactite",
			Shape = Enum.PartType.Block,
			Size = Vector3.new(rng:Int(2, 5), len, rng:Int(2, 5)),
			Position = origin + Vector3.new(px, CEIL_HEIGHT - len / 2 - 1, pz),
			Color = STONE_MID,
			Material = Enum.Material.Rock,
			Orientation = Vector3.new(rng:Int(-6, 6), 0, rng:Int(-6, 6)),
			CanCollide = false,
		})
		s.Parent = model
	end

	-- ===== stalagmites + boulders (rise from floor) =====
	local obstacles = 8 + math.floor(floor / 2)
	for _ = 1, obstacles do
		local px = rng:Int(-half + 14, half - 14)
		local pz = rng:Int(-half + 14, half - 14)
		-- keep the very center clear for the player spawn
		if math.abs(px) < 12 and math.abs(pz) < 12 then continue end
		if rng:Chance(0.5) then
			-- stalagmite
			local h = rng:Int(8, 20)
			local s = part({
				Name = "Stalagmite",
				Size = Vector3.new(rng:Int(3, 6), h, rng:Int(3, 6)),
				Position = origin + Vector3.new(px, h / 2 + 1.5, pz),
				Color = STONE_LIGHT,
				Material = Enum.Material.Rock,
				Orientation = Vector3.new(rng:Int(-5, 5), rng:Int(0, 360), rng:Int(-5, 5)),
			})
			s.Parent = model
		else
			-- boulder cluster
			for _ = 1, rng:Int(2, 4) do
				local r = rng:Int(3, 7)
				local b = part({
					Name = "Boulder",
					Shape = Enum.PartType.Ball,
					Size = Vector3.new(r, r, r),
					Position = origin + Vector3.new(px + rng:Int(-4, 4), r / 2 + 1.5, pz + rng:Int(-4, 4)),
					Color = rng:Chance(0.5) and STONE_DARK or STONE_MID,
					Material = Enum.Material.Slate,
				})
				b.Parent = model
			end
		end
	end

	-- ===== glowing crystal clusters (light + atmosphere + visibility) =====
	local crystalSpots = 7 + math.floor(floor / 3)
	for _ = 1, crystalSpots do
		local px = rng:Int(-half + 12, half - 12)
		local pz = rng:Int(-half + 12, half - 12)
		local cluster = rng:Int(2, 4)
		for _ = 1, cluster do
			local h = rng:Int(3, 8)
			local c = part({
				Name = "Crystal",
				Size = Vector3.new(rng:Float(0.8, 1.8), h, rng:Float(0.8, 1.8)),
				Position = origin + Vector3.new(px + rng:Int(-3, 3), h / 2 + 1.6, pz + rng:Int(-3, 3)),
				Color = CRYSTAL_COLOR,
				Material = Enum.Material.Neon,
				Transparency = 0.15,
				Orientation = Vector3.new(rng:Int(-20, 20), rng:Int(0, 360), rng:Int(-20, 20)),
				CanCollide = false,
			})
			c.Parent = model
		end
		-- one point light per cluster (teal). Keep range modest; many small lights
		-- read better and stay performant.
		local lightPart = part({
			Name = "CrystalLight",
			Size = Vector3.new(1, 1, 1),
			Position = origin + Vector3.new(px, 6, pz),
			Transparency = 1,
			CanCollide = false,
		})
		local pl = Instance.new("PointLight")
		pl.Color = CRYSTAL_COLOR
		pl.Brightness = 3
		pl.Range = 34
		pl.Parent = lightPart
		lightPart.Parent = model
	end

	-- a couple of brighter "beacon" lights so the arena is readable overall
	for _, corner in { Vector3.new(half - 16, 18, half - 16), Vector3.new(-half + 16, 18, -half + 16) } do
		local lp = part({
			Name = "Beacon", Size = Vector3.new(1, 1, 1),
			Position = origin + corner, Transparency = 1, CanCollide = false,
		})
		local pl = Instance.new("PointLight")
		pl.Color = Color3.fromRGB(120, 210, 255)
		pl.Brightness = 2.5
		pl.Range = 55
		pl.Parent = lp
		lp.Parent = model
	end

	-- ===== player spawn (center) =====
	local playerSpawn = CFrame.new(origin + Vector3.new(0, 6, 0))

	-- ===== enemy spawn ring =====
	local spawnPoints = {}
	local ringR = half - 14
	local count = 14
	for i = 1, count do
		local angle = (i / count) * math.pi * 2
		local sp = origin + Vector3.new(math.cos(angle) * ringR, 4, math.sin(angle) * ringR)
		table.insert(spawnPoints, sp)
	end

	model.Parent = workspace

	return {
		model = model,
		playerSpawn = playerSpawn,
		spawnPoints = spawnPoints,
		center = origin,
		half = half,
	}
end

return DungeonGenerator
