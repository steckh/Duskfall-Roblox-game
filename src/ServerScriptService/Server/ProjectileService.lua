--!strict
-- ProjectileService
-- Spawns and simulates simple projectiles on the server (authoritative).
-- Used by ranged player weapons and by ranged enemies. Collisions are resolved
-- by distance checks each frame so we don't depend on physics/CanCollide setups.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Util = require(ReplicatedStorage.Shared.Util)

local ProjectileService = {}
local services

function ProjectileService:Init(s)
	services = s
end

local function makePart(color: Color3, size: number): BasePart
	local p = Instance.new("Part")
	p.Shape = Enum.PartType.Ball
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Size = Vector3.new(size, size, size)
	p.CanCollide = false
	p.Anchored = true
	p.CastShadow = false
	return p
end

-- Fire a projectile from a player toward a direction.
-- opts = { origin, direction, speed, damage, range, pierce, color, owner(Player) }
function ProjectileService:FirePlayerProjectile(opts)
	local combat = services.CombatService
	local part = makePart(opts.color or Color3.fromRGB(255, 230, 120), 1.2)
	part.CFrame = CFrame.new(opts.origin, opts.origin + opts.direction)
	part.Parent = workspace:FindFirstChild("Projectiles") or workspace

	local dir = opts.direction.Unit
	local speed = opts.speed or 100
	local maxDist = opts.range or 90
	local pierce = opts.pierce or 0
	local traveled = 0
	local hitSet: { [Model]: boolean } = {}

	task.spawn(function()
		local conn
		conn = RunService.Heartbeat:Connect(function(dt)
			local step = speed * dt
			traveled += step
			local from = part.Position
			part.CFrame = part.CFrame + dir * step

			-- check every enemy along the path flown this frame (a fast arrow
			-- must not skip past one), counting the enemy's body width
			for _, enemy in CollectionService:GetTagged("Enemy") do
				if hitSet[enemy] then continue end
				local root = enemy.PrimaryPart
				if not root then continue end
				local rel = root.Position - from
				local along = math.clamp(rel:Dot(dir), 0, step)
				local closest = from + dir * along
				local off = root.Position - closest
				local radius = math.max(root.Size.X, root.Size.Z) * 0.5 + 1.6
				local height = math.max(root.Size.Y, 2) * 0.5 + 3
				if Vector3.new(off.X, 0, off.Z).Magnitude <= radius and math.abs(off.Y) <= height then
					hitSet[enemy] = true
					combat:ApplyDamageToEnemy(enemy, opts.damage, {
						attacker = opts.owner,
						knockFrom = part.Position,
						knockback = 15,
						weaponId = opts.weaponId,
					})
					if pierce <= 0 then
						conn:Disconnect()
						part:Destroy()
						return
					end
					pierce -= 1
				end
			end

			if traveled >= maxDist then
				conn:Disconnect()
				part:Destroy()
			end
		end)

		task.delay(GameConfig.ProjectileLifetime, function()
			if conn.Connected then conn:Disconnect() end
			if part.Parent then part:Destroy() end
		end)
	end)
end

-- Fire a projectile from an enemy toward a player position.
function ProjectileService:FireEnemyProjectile(opts)
	local combat = services.CombatService
	local part = makePart(opts.color or Color3.fromRGB(255, 90, 90), 1.0)
	part.CFrame = CFrame.new(opts.origin, opts.origin + opts.direction)
	part.Parent = workspace:FindFirstChild("Projectiles") or workspace

	local dir = opts.direction.Unit
	local speed = opts.speed or 70
	local maxDist = opts.range or 60
	local traveled = 0

	task.spawn(function()
		local conn
		conn = RunService.Heartbeat:Connect(function(dt)
			local step = speed * dt
			traveled += step
			part.CFrame = part.CFrame + dir * step

			for _, player in game:GetService("Players"):GetPlayers() do
				local root = Util.getRoot(player.Character)
				if root and (root.Position - part.Position).Magnitude <= 3.5 then
					combat:ApplyDamageToPlayer(player, opts.damage, part.Position)
					conn:Disconnect()
					part:Destroy()
					return
				end
			end

			if traveled >= maxDist then
				conn:Disconnect()
				part:Destroy()
			end
		end)
		task.delay(GameConfig.ProjectileLifetime, function()
			if conn.Connected then conn:Disconnect() end
			if part.Parent then part:Destroy() end
		end)
	end)
end

return ProjectileService
