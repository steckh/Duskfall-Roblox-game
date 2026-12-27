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
	chill: { number }?, -- slows the hero it hits: by how much, for how long
	proc: string?, -- an aura's own shot: the kind its damage shows as
	seenBy: { Player }, -- who was told of it, so who must hear how it ended
}

local shots: { Shot } = {}
local nextId = 0

-- only heroes near enough to see it hear of a shot: a fight in another arena
-- would only cost their devices parts, trails and lights they can't see
local function announce(s: Shot, style: string, color: Color3?, size: number?, lift: number?)
	s.seenBy = services.CombatService.Watchers(s.pos)
	local remote = Net:Get(Net.Names.Projectile)
	local data = {
		id = s.id, origin = s.pos, dir = s.dir, speed = s.speed, range = s.left,
		style = style, color = color, size = size, hostile = s.hostile, lift = lift,
		t0 = workspace:GetServerTimeNow(),
		owner = s.owner and s.owner.UserId or nil,
	}
	for _, p in s.seenBy do remote:FireClient(p, data) end
end

local function finish(s: Shot, at: Vector3, hit: boolean)
	local remote = Net:Get(Net.Names.ProjectileEnd)
	local data = { id = s.id, pos = at, hit = hit }
	for _, p in s.seenBy do
		if p.Parent then remote:FireClient(p, data) end
	end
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
		chill = opts.chill, proc = opts.proc, seenBy = {},
	}
	if opts.skip then s.hit[opts.skip] = true end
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

-- Everyone a shot could hit, read once a frame and shared by every shot in it:
-- nobody moves while the shots are stepped. Cleared at the start of each frame.
type Foe = { model: Model, pos: Vector3, radius: number, height: number }
type Hero = { player: Player, pos: Vector3 }
local foes: { Foe }? = nil
local heroes: { Hero }? = nil

local function foesNow(): { Foe }
	if foes then return foes end
	local list: { Foe } = {}
	for _, enemy in CollectionService:GetTagged("Enemy") do
		local root = (enemy :: Model).PrimaryPart
		if root and not enemy:GetAttribute("Dead") then -- (a corpse stops no arrow)
			local size = root.Size
			table.insert(list, {
				model = enemy :: Model, pos = root.Position,
				radius = math.max(enemy:GetAttribute("HitRadius") or 0, math.max(size.X, size.Z) * 0.5 + 1.6),
				height = math.max(size.Y, 2) * 0.5 + 4,
			})
		end
	end
	foes = list
	return list
end

local function heroesNow(): { Hero }
	if heroes then return heroes end
	local list: { Hero } = {}
	for _, player in Players:GetPlayers() do
		local root = Util.getRoot(player.Character)
		if root then table.insert(list, { player = player, pos = root.Position }) end
	end
	heroes = list
	return list
end

local function step(s: Shot, dt: number): boolean -- true when the shot is done
	local len = math.min(s.speed * dt, s.left)
	local from = s.pos
	-- every shot flies straight and stops at the first wall in its way
	local wall = services.EnemyService and workspace:Raycast(from, s.dir * len, services.EnemyService:LOSParams())
	local reach = wall and wall.Distance or len
	if s.hostile then
		for _, h in heroesNow() do
			local flat, up, along = sweep(from, s.dir, len, h.pos)
			if flat <= 2.2 and up <= 4 and along <= reach then
				local landed = services.CombatService:ApplyDamageToPlayer(h.player, s.damage, from + s.dir * along)
				if landed and s.chill then services.RunManager:Chill(h.player, s.chill[1], s.chill[2]) end
				finish(s, from + s.dir * along, true)
				return true
			end
		end
	else
		for _, foe in foesNow() do
			-- (most are in other runs, far away)
			if (foe.pos - from).Magnitude > len + foe.radius + foe.height then continue end
			local flat, up, along = sweep(from, s.dir, len, foe.pos)
			if flat <= foe.radius and up <= foe.height and along <= reach then
				local enemy = foe.model
				-- struck already, or cleared away earlier this frame
				if s.hit[enemy] or not enemy.Parent or enemy:GetAttribute("Dead") then continue end
				s.hit[enemy] = true
				local at = from + s.dir * along
				services.CombatService:ApplyDamageToEnemy(enemy, s.damage, {
					attacker = s.owner, knockFrom = at, knockback = s.knockback, weaponId = s.weaponId,
					dot = s.proc, sig = s.proc ~= nil, aura = s.proc ~= nil,
				})
				if s.pierce <= 0 then
					finish(s, at, true)
					return true
				end
				s.pierce -= 1
			end
		end
		-- a hero of the other side, in a live raid (CampRaids)
		if s.owner and not s.proc and services.CampRaids:Live(s.owner) then
			for _, h in heroesNow() do
				local flat, up, along = sweep(from, s.dir, len, h.pos)
				if flat <= 2.2 and up <= 4 and along <= reach and services.CampRaids:Rivals(s.owner, h.player) then
					services.CampRaids:Hit(s.owner, h.player)
					finish(s, from + s.dir * along, true)
					return true
				end
			end
		end
	end
	if wall then
		finish(s, wall.Position, false)
		return true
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
		foes, heroes = nil, nil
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
-- and for an aura's own shot (WeaponAuras) proc = how its damage shows, skip = a
-- foe it passes by
function ProjectileService:FirePlayerProjectile(opts)
	local s = new(opts, false)
	announce(s, opts.style or "orb", opts.color, opts.size)
end

-- Fire a projectile from an enemy toward a player.
-- opts = { origin, direction, speed, damage, range, color, style, chill, by }
-- `by` is the body that fires it. A shot flies level, so a tall foe's would pass
-- over everyone's head: it flies at a hero's height, and the client shows it
-- leaving the hand (`lift` above that) and coming down.
local SHOT_HEIGHT = 3.6
function ProjectileService:FireEnemyProjectile(opts)
	local lift = 0
	if opts.by then
		lift = math.max(0, opts.origin.Y - (opts.by.Position.Y - opts.by.Size.Y / 2 + SHOT_HEIGHT))
		opts.origin -= Vector3.new(0, lift, 0)
	end
	local s = new(opts, true)
	announce(s, opts.style or "enemy", opts.color or Color3.fromRGB(255, 90, 90), opts.size, lift > 0.5 and lift or nil)
end

-- every shot in flight (tests)
function ProjectileService:Count(): number
	return #shots
end

return ProjectileService
