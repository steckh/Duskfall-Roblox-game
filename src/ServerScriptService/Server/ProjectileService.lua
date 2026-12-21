--!strict
-- ProjectileService
-- Server-authoritative projectiles without server parts. Every shot is a row
-- in one table, stepped by one Heartbeat loop: a swept hit test along the
-- path flown each frame, so fast shots never skip a target. Clients draw the
-- shot themselves (Client/ProjectileController) from one Projectile message
-- and drop it when a ProjectileEnd arrives, so flight is smooth on every
-- screen and costs no per-frame replication.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Net = require(ReplicatedStorage.Shared.Net)
local Util = require(ReplicatedStorage.Shared.Util)

local ProjectileService = {}
local services

type Shot = {
	id: number, pos: Vector3, dir: Vector3, speed: number, left: number, born: number,
	hostile: boolean, damage: number, pierce: number, hit: { [Instance]: boolean },
	owner: Player?, weaponId: string?, knockback: number,
	homing: number, target: Model?,
}

local shots: { Shot } = {}
local nextId = 0

local function announce(s: Shot, style: string, color: Color3?, size: number?)
	Net:Get(Net.Names.Projectile):FireAllClients({
		id = s.id, origin = s.pos, dir = s.dir, speed = s.speed, range = s.left,
		homing = s.homing > 0 and s.homing or nil, target = s.target,
		style = style, color = color, size = size, hostile = s.hostile,
		t0 = workspace:GetServerTimeNow(),
		owner = s.owner and s.owner.UserId or nil,
	})
end

local function finish(s: Shot, at: Vector3, hit: boolean)
	Net:Get(Net.Names.ProjectileEnd):FireAllClients({ id = s.id, pos = at, hit = hit })
end

local function new(opts, hostile: boolean): Shot
	nextId += 1
	local dir = opts.direction
	dir = Vector3.new(dir.X, 0, dir.Z)
	dir = dir.Magnitude > 0.001 and dir.Unit or Vector3.zAxis
	local s: Shot = {
		id = nextId, pos = opts.origin, dir = dir,
		speed = opts.speed or (hostile and 70 or 100),
		left = opts.range or (hostile and 60 or 90),
		born = os.clock(), hostile = hostile,
		damage = opts.damage or 0, pierce = opts.pierce or 0, hit = {},
		owner = opts.owner, weaponId = opts.weaponId, knockback = opts.knockback or 15,
		homing = opts.homing or 0, target = opts.target,
	}
	table.insert(shots, s)
	return s
end

-- distance from `p` to the segment a -> a + dir * len, split into flat and vertical
local function sweep(a: Vector3, dir: Vector3, len: number, p: Vector3): (number, number, number)
	local rel = p - a
	local along = math.clamp(rel:Dot(dir), 0, len)
	local off = p - (a + dir * along)
	return Vector3.new(off.X, 0, off.Z).Magnitude, math.abs(off.Y), along
end

-- a seeking shot bends toward its target (or the nearest foe ahead once that
-- target is gone), at most `homing` radians a second
local function alive(m: Model?): boolean
	return m ~= nil and m.Parent ~= nil and m.PrimaryPart ~= nil and not m:GetAttribute("Dead")
end
local function steer(s: Shot, dt: number)
	if not alive(s.target) or s.hit[s.target :: Model] then
		s.target = nil
		local best, bestD = nil, 30
		for _, e in CollectionService:GetTagged("Enemy") do
			local m = e :: Model
			if s.hit[m] or not alive(m) then continue end
			local to = m.PrimaryPart.Position - s.pos
			to = Vector3.new(to.X, 0, to.Z)
			local d = to.Magnitude
			if d > 0.5 and d < bestD and to.Unit:Dot(s.dir) > 0.5 then best, bestD = m, d end
		end
		s.target = best
	end
	local t = s.target
	if not t then return end
	local to = t.PrimaryPart.Position - s.pos
	to = Vector3.new(to.X, 0, to.Z)
	if to.Magnitude < 0.5 then return end
	local want = to.Unit
	local ang = math.acos(math.clamp(s.dir:Dot(want), -1, 1))
	local turn = s.homing * dt
	if ang <= turn then
		s.dir = want
	else
		s.dir = s.dir:Lerp(want, turn / ang).Unit
	end
end

local function step(s: Shot, dt: number): boolean -- true when the shot is done
	if not s.hostile and s.homing > 0 then steer(s, dt) end
	local len = math.min(s.speed * dt, s.left)
	local from = s.pos
	if s.hostile then
		-- a foe's shot stops at the first wall in its way
		local wall = services.EnemyService and workspace:Raycast(from, s.dir * len, services.EnemyService:LOSParams())
		local reach = wall and wall.Distance or len
		for _, player in Players:GetPlayers() do
			local root = Util.getRoot(player.Character)
			if root then
				local flat, up, along = sweep(from, s.dir, len, root.Position)
				if flat <= 2.2 and up <= 4 and along <= reach then
					services.CombatService:ApplyDamageToPlayer(player, s.damage, from + s.dir * along)
					finish(s, from + s.dir * along, true)
					return true
				end
			end
		end
		if wall then
			finish(s, wall.Position, false)
			return true
		end
	else
		for _, enemy in CollectionService:GetTagged("Enemy") do
			if s.hit[enemy] then continue end
			local root = (enemy :: Model).PrimaryPart
			if not root then continue end
			local radius = math.max(enemy:GetAttribute("HitRadius") or 0, math.max(root.Size.X, root.Size.Z) * 0.5 + 1.6)
			local height = math.max(root.Size.Y, 2) * 0.5 + 4
			local flat, up, along = sweep(from, s.dir, len, root.Position)
			if flat <= radius and up <= height then
				s.hit[enemy] = true
				local at = from + s.dir * along
				services.CombatService:ApplyDamageToEnemy(enemy, s.damage, {
					attacker = s.owner, knockFrom = at, knockback = s.knockback, weaponId = s.weaponId,
				})
				if s.pierce <= 0 then
					finish(s, at, true)
					return true
				end
				s.pierce -= 1
			end
		end
	end
	s.pos = from + s.dir * len
	s.left -= len
	if s.left <= 0.01 or os.clock() - s.born > GameConfig.ProjectileLifetime then
		finish(s, s.pos, false)
		return true
	end
	return false
end

function ProjectileService:Init(s)
	services = s
	RunService.Heartbeat:Connect(function(dt)
		local i = 1
		while i <= #shots do
			local ok, done = pcall(step, shots[i], dt)
			if not ok or done then
				if not ok then warn("[ProjectileService] " .. tostring(done)) end
				shots[i] = shots[#shots]
				shots[#shots] = nil
			else
				i += 1
			end
		end
	end)
end

-- Fire a projectile from a player.
-- opts = { origin, direction, speed, damage, range, pierce, color, owner, weaponId, style }
function ProjectileService:FirePlayerProjectile(opts)
	local s = new(opts, false)
	announce(s, opts.style or "orb", opts.color, opts.size)
end

-- Fire a projectile from an enemy toward a player.
-- opts = { origin, direction, speed, damage, range, color, style }
function ProjectileService:FireEnemyProjectile(opts)
	local s = new(opts, true)
	announce(s, opts.style or "enemy", opts.color or Color3.fromRGB(255, 90, 90), opts.size)
end

-- every shot in flight (tests)
function ProjectileService:Count(): number
	return #shots
end

return ProjectileService
