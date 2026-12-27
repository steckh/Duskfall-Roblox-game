--!strict
-- Hazards
-- Fight rooms that fight back (numbers and the list by depth: Shared/Hazards).
-- When a floor starts, RoomController asks Assign: some ordinary fight rooms get
-- one hazard, and what belongs to it is built there and then. When such a room's
-- fight begins, Start sets it going. One loop runs every hazard in the server.
-- It ends with the fight, or when its heroes are gone, and it starts over from
-- its quiet part after a boon was picked.
--
-- The server owns the timing and the damage. Effects only tell the clients what
-- to draw (Client/HazardEffects); `hid` says whose they are, so HazardStop can
-- take back a warning that will not come true.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Util = require(ReplicatedStorage.Shared.Util)
local Net = require(ReplicatedStorage.Shared.Net)
local RNG = require(ReplicatedStorage.Shared.RNG)
local Rules = require(ReplicatedStorage.Shared.Hazards)
local TUNE = Rules.TUNE
local Enemies = require(ReplicatedStorage.Shared.Enemies)
local Contests = require(ReplicatedStorage.Shared.Contests)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Water = require(script.Parent.Water)

local Hazards = {}
local services

local STEP = 0.1
local FOOT = 1.5 -- a room's floor lies this far above its centre
local UP = Vector3.yAxis
local FLAT = Vector3.new(1, 0, 1)

local live: { [any]: boolean } = {}
local looping = false
local nextId = 0
-- the kegs and crystals that can be struck right now -> { h, item }
local props: { [Instance]: any } = {}
-- when a hazard last hurt each hero
local hurtAt: { [Player]: number } = {}
-- id -> { build(set, rng): boolean, start(h), step(h, dt, stand), reset(h), tidy(h), struck(h, item, by)? }
local KINDS: { [string]: any } = {}

-- ===== who is there =====

-- the heroes on the hazard's floor (a run id outlives its run, so the floor decides)
local function heroes(h): { Player }
	local out = {}
	for _, p in services.RunManager:MembersOf(h.runId) do
		local rs = services.RunManager:GetRunState(p)
		if rs and rs.Floor_ == h.floorData then table.insert(out, p) end
	end
	return out
end

type Stand = { player: Player, root: BasePart }
local function standing(h): { Stand }
	local out: { Stand } = {}
	for _, p in heroes(h) do
		local rs = services.RunManager:GetRunState(p)
		local root, hum = Util.getRoot(p.Character), Util.getHumanoid(p.Character)
		if root and hum and hum.Health > 0 and not rs.Downed and not services.UpgradeService:IsChoosing(p) then
			table.insert(out, { player = p, root = root })
		end
	end
	return out
end

type Foe = { model: Model, hum: Humanoid, root: BasePart, wide: number }
local function foes(runId: number, roomId: number): { Foe }
	local out: { Foe } = {}
	for _, e in CollectionService:GetTagged("Enemy") do
		if e:GetAttribute("RunOwnerUserId") ~= runId or e:GetAttribute("RoomId") ~= roomId then continue end
		if e:GetAttribute("Prop") or e:GetAttribute("Buried") then continue end
		local hum, root = e:FindFirstChildOfClass("Humanoid"), (e :: Model).PrimaryPart
		if hum and root and hum.Health > 0 then
			table.insert(out, { model = e :: Model, hum = hum, root = root, wide = math.max(root.Size.X, root.Size.Z) })
		end
	end
	return out
end

-- ===== hurting =====

local function justHurt(player: Player): boolean
	return os.clock() - (hurtAt[player] or -math.huge) < TUNE.Between
end

-- A hazard's hit on a hero: a share of their max health, whatever they wear.
-- Rolls, dodges and wards work as against a foe. True when it landed.
function Hazards:Hurt(player: Player, share: number, kind: string): boolean
	if justHurt(player) then return false end
	local rs = services.RunManager:GetRunState(player)
	local hum = Util.getHumanoid(player.Character)
	if not rs or not rs.Alive or rs.Downed or not hum or hum.Health <= 0 then return false end
	-- (told first: the blow may end the run, and the end screen names what did it)
	local by, boss = rs.LastHitBy, rs.LastHitBoss
	rs.LastHitBy, rs.LastHitBoss = Rules.SLAYER[kind], false
	if services.CombatService:ApplyDamageToPlayer(player, hum.MaxHealth * share, nil, true) then
		hurtAt[player] = os.clock()
		return true
	end
	rs.LastHitBy, rs.LastHitBoss = by, boss
	return false
end

-- A hazard's hit on foes, by share of their own health. A kill is `by`'s, or
-- the nearest hero's. No attacker is named, so nothing a hero wears goes off.
local function hurtFoe(foe: Foe, share: number, elite: number, by: Player?, stand: { Stand }, boss: number?)
	if foe.hum.Health <= 0 or foe.model:GetAttribute("IsBoss") and not boss then return end
	if boss and foe.model:GetAttribute("IsBoss") then share, elite = boss, boss end
	local amount = foe.hum.MaxHealth * ((foe.model:GetAttribute("Elite") or foe.model:GetAttribute("ShadeRoom")) and elite or share)
	-- only when it may die of it: a foe goes after whoever hurt it from afar
	if amount * 1.5 >= foe.hum.Health then
		local who = by and by.Parent and by or nil
		if not who then
			local near = math.huge
			for _, s in stand do
				local d = Util.flatDistance(s.root.Position, foe.root.Position)
				if d < near then who, near = s.player, d end
			end
		end
		if who then foe.model:SetAttribute("LastAttackerUserId", who.UserId) end
		foe.model:SetAttribute("ByTheRoom", true) -- (counted by FeatService)
	end
	services.CombatService:ApplyDamageToEnemy(foe.model, amount, {})
	if foe.hum.Health > 0 then foe.model:SetAttribute("ByTheRoom", nil) end
end

-- One blow over an area. `inside(at, reach)` says whether a body at `at` is in
-- it; `struck` keeps a hazard that lasts from hitting the same one twice.
local function blow(h, stand: { Stand }, inside: (Vector3, number) -> boolean, by: Player?, struck: { [any]: boolean }?)
	if h.room.cleared then return end
	local T = (TUNE :: any)[h.id]
	for _, s in stand do
		if not inside(s.root.Position, 0) then continue end
		if struck then
			-- one that lasts gets one try at each hero, once their roll or the
			-- moment after another hit is over; a short one is simply rolled through
			if struck[s.player] or justHurt(s.player) or services.CombatService.Untouchable(s.player) then continue end
			struck[s.player] = true
		end
		if Hazards:Hurt(s.player, T.Hero * (h.hall and TUNE.Hall.Hero or 1), h.id) and h.onHurt then h.onHurt(s.player) end
	end
	for _, foe in foes(h.runId, h.room.id) do
		if struck and struck[foe.model] or not inside(foe.root.Position, foe.wide / 2) then continue end
		if struck then struck[foe.model] = true end
		hurtFoe(foe, T.Hero * TUNE.Foe, T.Hero * TUNE.Elite, by, stand, h.hall and (h.id == "kegs" and TUNE.Hall.Kegs or h.id == "crystals" and TUNE.Hall.Crystals) or nil)
		if h.onFoe then h.onFoe(foe) end
	end
end

local function disc(at: Vector3, radius: number): (Vector3, number) -> boolean
	return function(p: Vector3, reach: number)
		return Util.flatDistance(p, at) <= radius + reach * 0.5 and math.abs(p.Y - at.Y) <= TUNE.Height + reach
	end
end

-- foes on a patch of burning ground (PactRules)
function Hazards:Scorch(runId: number, roomId: number, at: Vector3, radius: number, share: number, by: Player)
	local inside = disc(at, radius)
	for _, foe in foes(runId, roomId) do
		if inside(foe.root.Position, foe.wide / 2) then hurtFoe(foe, share, share / 2, by, {}) end
	end
end

-- ===== telling the clients =====

local function effect(h, d: any)
	d.hid = h.hid
	services.EnemyService:EffectNear(d)
end

local function stopEffects(h)
	effect(h, { name = "HazardStop", cframe = CFrame.new(h.room.center) })
end

-- ===== ground and room =====

-- the ground at a spot: slabs and flagstones lie on a room's floor, so this is
-- the highest point under a mark of that radius
function Hazards.Ground(model: Instance, at: Vector3, radius: number, floorY: number): Vector3
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Include
	rp.FilterDescendantsInstances = { model }
	rp.RespectCanCollide = true
	local top = floorY
	for i = 0, 4 do
		local a = i * math.pi / 2
		local r = i == 0 and 0 or radius * 0.8
		-- from knee height: whatever is taller is no ground
		local hit = workspace:Raycast(Vector3.new(at.X + math.cos(a) * r, floorY + 1.3, at.Z + math.sin(a) * r), Vector3.new(0, -1.6, 0), rp)
		if hit then top = math.max(top, hit.Position.Y) end
	end
	return Vector3.new(at.X, top, at.Z)
end

local function bodiless(): OverlapParams
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	local skip: { Instance } = {}
	for _, name in { "Enemies", "Orbs" } do
		local f = workspace:FindFirstChild(name)
		if f then table.insert(skip, f) end
	end
	for _, p in Players:GetPlayers() do
		if p.Character then table.insert(skip, p.Character) end
	end
	params.FilterDescendantsInstances = skip
	return params
end

local DIRS = { N = Vector3.zAxis, S = -Vector3.zAxis, E = Vector3.xAxis, W = -Vector3.xAxis }

-- may something this wide stand here (measured from the room's centre)?
local function fits(room, x: number, z: number, foot: number): boolean
	local half = room.size / 2
	if math.max(math.abs(x), math.abs(z)) + foot > half - TUNE.Wall then return false end
	local way = TUNE.Way + foot
	-- the middle, where all the ways meet, and the way in from each door
	if math.abs(x) < way and math.abs(z) < way then return false end
	for _, dw in room.doorways do
		local d = DIRS[dw.dir]
		local along, side = x * d.X + z * d.Z, math.abs(x * d.Z - z * d.X)
		if along > 0 and side < way then return false end
	end
	for _, sp in room.spawnPoints do
		if Util.flatDistance(sp, room.center + Vector3.new(x, 0, z)) < foot + TUNE.Spawn then return false end
	end
	return true
end

-- up to `count` clear spots, or nil when there are too few
local function spots(set, rng, T): { Vector3 }?
	local room = set.room
	local params = bodiless()
	local floorY = room.center.Y + FOOT
	local reach = room.size / 2 - TUNE.Wall - T.Foot
	local want = rng:Int(T.Count[1], T.Count[2])
	local out: { Vector3 } = {}
	for _ = 1, 160 do
		if #out >= want then break end
		local x, z = rng:Float(-reach, reach), rng:Float(-reach, reach)
		if not fits(room, x, z, T.Foot) then continue end
		local at = Vector3.new(room.center.X + x, floorY, room.center.Z + z)
		local free = true
		for _, other in out do
			if Util.flatDistance(at, other) < T.Apart then free = false break end
		end
		local wide = T.Foot * 2 + 1
		if not free or #workspace:GetPartBoundsInBox(CFrame.new(at + Vector3.new(0, 4.5, 0)), Vector3.new(wide, 6.5, wide), params) > 0 then continue end
		table.insert(out, Hazards.Ground(set.model, at, T.Foot, floorY))
	end
	return #out >= T.Fewest and out or nil
end

-- ===== parts =====

local LAY = CFrame.Angles(0, 0, math.rad(90)) -- a cylinder's axis is its X: this lays it flat

local function part(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material, t: number?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material
	p.Transparency = t or 0
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Parent = parent
	return p
end

local function round(parent: Instance, name: string, at: Vector3, radius: number, high: number, color: Color3, material: Enum.Material, t: number?): Part
	local p = part(parent, name, Vector3.new(high, radius * 2, radius * 2), CFrame.new(at) * LAY, color, material, t)
	p.Shape = Enum.PartType.Cylinder
	return p
end

local function light(parent: Instance, color: Color3, brightness: number, range: number): PointLight
	local l = Instance.new("PointLight")
	l.Color = color
	l.Brightness = brightness
	l.Range = range
	l.Shadows = false
	l.Parent = parent
	return l
end

-- a generated prop standing on `foot`, `tall` studs high; nil if the place has none
local function drawn(parent: Instance, name: string, foot: CFrame, tall: number): MeshPart?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local shelf = assets and assets:FindFirstChild("Props")
	local tpl = shelf and shelf:FindFirstChild(name)
	local mesh = tpl and (if tpl:IsA("MeshPart") then tpl else tpl:FindFirstChildWhichIsA("MeshPart", true))
	if not mesh then return nil end
	local m = mesh:Clone() :: MeshPart
	m.Name = name
	m.Size *= tall / m.Size.Y
	m.CFrame = foot * CFrame.new(0, m.Size.Y / 2, 0)
	m.Anchored, m.CanCollide, m.CanQuery, m.CanTouch, m.CastShadow = true, false, false, false, false
	m.Parent = parent
	return m
end

-- The body of a keg or a crystal. While it can be struck it is tagged like a foe,
-- so every weapon finds it; CombatService hands the blow to Struck, and it never
-- loses health. It carries no RoomId, so no room waits for it.
local function strikeable(set, name: string, at: Vector3, size: Vector3, hitRadius: number): (Model, BasePart)
	local model = Instance.new("Model")
	model.Name = name
	local body = part(model, "HumanoidRootPart", size, CFrame.new(at + Vector3.new(0, size.Y / 2, 0)), Color3.new(), Enum.Material.Slate, 1)
	-- solid to heroes; foes step through it
	body.CanCollide = true
	body.CanQuery = true
	body.CollisionGroup = "LowDecor"
	local hum = Instance.new("Humanoid")
	hum.MaxHealth = 1e6
	hum.Health = 1e6
	hum.WalkSpeed = 0
	hum.AutoRotate = false
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	hum.Parent = model
	model.PrimaryPart = body
	model:SetAttribute("Hazard", true)
	model:SetAttribute("Prop", true)
	model:SetAttribute("IsBoss", false)
	model:SetAttribute("HitRadius", hitRadius)
	model.Parent = set.folder
	return model, body
end

local function arm(h, item)
	if item.gone or not item.model.Parent then return end
	-- (shots and foes' eyes stop at solid things outside this folder)
	item.model:SetAttribute("RunOwnerUserId", h.runId)
	item.model.Parent = workspace.Enemies
	props[item.model] = { h = h, item = item }
	CollectionService:AddTag(item.model, "Enemy")
end

local function disarm(item)
	props[item.model] = nil
	CollectionService:RemoveTag(item.model, "Enemy")
end

local function armAll(h)
	for _, item in h.set.items do
		arm(h, item)
		-- a test or an admin's kill sets it off as a blow would
		local hum = item.model:FindFirstChildOfClass("Humanoid")
		if hum then hum.Died:Once(function() if live[h] and not h.paused then KINDS[h.id].struck(h, item, nil) end end) end
	end
end

local function clearProps(h)
	local at = {}
	for _, item in h.set.items do
		if item.gone then continue end
		item.gone = true
		disarm(item)
		if item.model.Parent then table.insert(at, item.at) end
		item.model:Destroy()
	end
	if #at > 0 then effect(h, { name = "HazardGone", cframe = CFrame.new(at[1]), spots = at }) end
end

-- ===== loose ceiling =====
-- Nothing to see before it starts: a shadow grows on the ground, then the rock lands.

KINDS.ceiling = {
	build = function() return true end,
	start = function(h)
		h.falls = {}
		h.wait = TUNE.First
	end,
	reset = function(h)
		table.clear(h.falls)
		h.wait = TUNE.ceiling.Every
	end,
	step = function(h, dt: number, stand: { Stand })
		local T = TUNE.ceiling
		for i = #h.falls, 1, -1 do
			local f = h.falls[i]
			f.left -= dt
			if f.left <= 0 then
				table.remove(h.falls, i)
				blow(h, stand, disc(f.at, T.Radius))
			end
		end
		h.wait -= dt
		if h.wait > 0 then return end
		h.wait = T.Every * (h.hall and TUNE.Hall.Every or 1)
		local room = h.room
		local most = room.size / 2 - TUNE.Wall - T.Radius
		local function drop(x: number, z: number)
			local spot = room.center + Vector3.new(math.clamp(x, -most, most), 0, math.clamp(z, -most, most))
			local at = Hazards.Ground(h.floorData.model, spot, T.Radius, room.center.Y + FOOT)
			table.insert(h.falls, { at = at, left = T.Warn })
			effect(h, { name = "CeilingWarn", cframe = CFrame.new(at), radius = T.Radius, time = T.Warn })
		end
		-- one by a hero, so a foe can be led under it, and one anywhere
		local rel = stand[math.random(#stand)].root.Position - room.center
		local a, r = math.random() * math.pi * 2, math.random() * T.Spread
		drop(rel.X + math.cos(a) * r, rel.Z + math.sin(a) * r)
		drop((math.random() * 2 - 1) * most, (math.random() * 2 - 1) * most)
	end,
	tidy = function() end,
}

-- ===== slime, webs and the night (the halls of bosses) =====
-- A mark, then it lands and lies there: it slows whoever stands in it.

local function mire(id: string)
	return {
		build = function() return true end,
		start = function(h)
			h.pools = {}
			h.wait = 1.5
			if id == "night" then
				for _, p in heroes(h) do services.LightingController:Douse(p, h.floor) end
			end
		end,
		reset = function(h)
			table.clear(h.pools)
			h.wait = 2
		end,
		step = function(h, dt: number, stand: { Stand })
			local T = (TUNE :: any)[id]
			for i = #h.pools, 1, -1 do
				local pool = h.pools[i]
				pool.left -= dt
				if pool.falls then
					if pool.left > 0 then continue end
					pool.falls, pool.left = false, T.Stay
					blow(h, stand, disc(pool.at, T.Radius))
				elseif pool.left <= 0 then
					table.remove(h.pools, i)
					continue
				end
				for _, s in stand do
					-- (whoever jumps is out of it)
					if s.root.Position.Y - pool.at.Y > 5 or not disc(pool.at, T.Radius - 0.5)(s.root.Position, 0) then continue end
					if os.clock() >= (h.stuck and h.stuck[s.player] or 0) then
						h.stuck = h.stuck or {}
						h.stuck[s.player] = os.clock() + 0.4
						services.RunManager:Chill(s.player, T.Chill, 0.6)
					end
					if T.Again and os.clock() - (hurtAt[s.player] or 0) >= T.Again then
						Hazards:Hurt(s.player, T.Hero * TUNE.Hall.Hero, id)
					end
				end
			end
			h.wait -= dt
			if h.wait > 0 then return end
			h.wait = T.Every
			local room = h.room
			local most = room.size / 2 - TUNE.Wall - T.Radius
			local function drop(x: number, z: number)
				local spot = room.center + Vector3.new(math.clamp(x, -most, most), 0, math.clamp(z, -most, most))
				local at = Hazards.Ground(h.floorData.model, spot, T.Radius, room.center.Y + FOOT)
				table.insert(h.pools, { at = at, left = T.Warn, falls = true })
				effect(h, { name = "Mire", cframe = CFrame.new(at), skin = id, radius = T.Radius, time = T.Warn, stay = T.Stay })
			end
			local rel = stand[math.random(#stand)].root.Position - room.center
			local a, r = math.random() * math.pi * 2, math.random() * T.Spread
			drop(rel.X + math.cos(a) * r, rel.Z + math.sin(a) * r)
			drop((math.random() * 2 - 1) * most, (math.random() * 2 - 1) * most)
		end,
		tidy = function(h)
			if id == "night" then
				for _, p in heroes(h) do services.LightingController:ApplyCave(p, h.floor) end
			end
		end,
	}
end
for _, id in { "slime", "webs", "night" } do KINDS[id] = mire(id) end

-- ===== powder kegs =====

local WOOD = Color3.fromRGB(104, 70, 44)
local IRON = Color3.fromRGB(44, 40, 38)
local FUSE = Color3.fromRGB(255, 120, 40)

local function lightKeg(h, item, by: Player?)
	if item.gone or item.left then return end
	item.left = TUNE.kegs.Fuse
	item.by = by
	disarm(item)
	effect(h, { name = "KegFuse", cframe = CFrame.new(item.at), radius = TUNE.kegs.Radius, time = item.left, tall = item.tall })
end

KINDS.kegs = {
	build = function(set, rng): boolean
		local at = spots(set, rng, TUNE.kegs)
		if not at then return false end
		for _, foot in at do
			local tall = 3.8
			local model = strikeable(set, "PowderKeg", foot, Vector3.new(2.4, tall, 2.4), 2.4)
			local stand = CFrame.new(foot) * CFrame.Angles(0, rng:Float(0, 6.28), 0)
			if not drawn(model, "PowderKeg", stand, tall) then
				local barrel = part(model, "Barrel", Vector3.new(tall, 2.4, 2.4), stand * CFrame.new(0, tall / 2, 0) * LAY, WOOD, Enum.Material.Wood)
				barrel.Shape = Enum.PartType.Cylinder
				for _, y in { 0.7, tall - 0.7 } do round(model, "Hoop", foot + UP * y, 1.28, 0.3, IRON, Enum.Material.Metal) end
			end
			-- a red rim and a glowing wick tell it from the mine's other barrels
			round(model, "Rim", foot + UP * 0.08, 1.9, 0.14, Color3.fromRGB(220, 60, 40), Enum.Material.Neon, 0.25)
			local wick = part(model, "Wick", Vector3.new(0.35, 0.8, 0.35), stand * CFrame.new(0.4, tall + 0.3, 0), FUSE, Enum.Material.Neon)
			table.insert(set.items, { model = model, at = foot, wick = wick, tall = tall })
		end
		return true
	end,
	start = function(h)
		armAll(h)
		for _, item in h.set.items do light(item.wick, FUSE, 0.9, 11) end
	end,
	-- a fuse that burned while a boon was picked burns again in full
	reset = function(h)
		for _, item in h.set.items do
			if not item.gone and item.left then
				item.left = nil
				lightKeg(h, item, item.by)
			end
		end
	end,
	step = function(h, dt: number, stand: { Stand })
		for _, item in h.set.items do
			if item.gone or not item.left then continue end
			item.left -= dt
			if item.left > 0 then continue end
			item.gone = true
			item.model:Destroy()
			effect(h, { name = "KegBlast", cframe = CFrame.new(item.at), radius = TUNE.kegs.Radius })
			blow(h, stand, disc(item.at, TUNE.kegs.Radius), item.by)
			for _, other in h.set.items do
				if Util.flatDistance(other.at, item.at) <= TUNE.kegs.Chain then lightKeg(h, other, item.by) end
			end
		end
	end,
	struck = lightKeg,
	tidy = clearProps,
}

-- ===== runaway cart =====
-- It stands at one end of its track, and on the bell it runs to the other.

local SIDES = { "N", "S", "E", "W" }
local AMBER = Color3.fromRGB(255, 170, 60)

-- the longest clear stretch of a lane `off` studs out on that side: where it
-- begins and ends along the wall
local function stretch(room, side: string, off: number, params: OverlapParams): (number, number)
	local T = TUNE.cart
	local out = DIRS[side]
	local along = Vector3.new(math.abs(out.Z), 0, math.abs(out.X))
	local reach = room.size / 2 - TUNE.Wall - 2
	local mid = room.center + out * off + Vector3.new(0, FOOT + 4.5, 0)
	local box = Vector3.new(T.Half * 2, 6.5, T.Half * 2) + along * (reach * 2 - T.Half * 2)
	local shut: { { number } } = {}
	for _, p in workspace:GetPartBoundsInBox(CFrame.new(mid), box, params) do
		local at = (p.Position - room.center):Dot(along)
		local cf, s = p.CFrame, p.Size / 2
		local far = math.abs(cf.RightVector:Dot(along)) * s.X + math.abs(cf.UpVector:Dot(along)) * s.Y + math.abs(cf.LookVector:Dot(along)) * s.Z
		table.insert(shut, { at - far - 1, at + far + 1 })
	end
	for _, sp in room.spawnPoints do
		local rel = (sp - room.center) * FLAT
		if math.abs(rel:Dot(out) - off) < T.Half + 1 then
			local at = rel:Dot(along)
			table.insert(shut, { at - TUNE.Spawn - 1, at + TUNE.Spawn + 1 })
		end
	end
	table.sort(shut, function(a, b) return a[1] < b[1] end)
	table.insert(shut, { reach, reach })
	local from, a, b = -reach, 0, 0
	for _, s in shut do
		local to = math.min(s[1], reach)
		if to - from > b - a then a, b = from, to end
		from = math.max(from, s[2])
	end
	return a, b
end

KINDS.cart = {
	build = function(set, rng): boolean
		local T = TUNE.cart
		local room = set.room
		local params = bodiless()
		-- only along a wall without a door, so the track crosses nobody's way in
		local door = {}
		for _, dw in room.doorways do door[dw.dir] = true end
		local best: any = nil
		for _, side in rng:Shuffle(SIDES) do
			if door[side] then continue end
			local least, most = TUNE.Way + T.Half + 1.5, room.size / 2 - TUNE.Wall - 2
			for _ = 1, 9 do
				local off = rng:Float(least, most)
				local a, b = stretch(room, side, off, params)
				if b - a > (best and best.b - best.a or 0) then best = { side = side, off = off, a = a, b = b } end
				if b - a >= T.Most then break end
			end
			if best and best.b - best.a >= T.Least then break end
		end
		if not best or best.b - best.a < T.Least then return false end
		-- the middle of a very long one
		local mid, long = (best.a + best.b) / 2, math.min(best.b - best.a, T.Most)
		local out = DIRS[best.side]
		local along = Vector3.new(math.abs(out.Z), 0, math.abs(out.X))
		local center = room.center + out * best.off + along * mid
		local floorY = room.center.Y + FOOT
		local top = floorY
		for u = -long / 2, long / 2, 5 do
			top = math.max(top, Hazards.Ground(set.model, center + along * u, 2.8, floorY).Y)
		end
		center = Vector3.new(center.X, top, center.Z)
		local lane = CFrame.lookAt(center, center + along)
		-- a bed of gravel as high as the highest slab under it, sleepers and rails
		local deep = top + 0.12 - floorY
		local bed = part(set.folder, "TrackBed", Vector3.new(6.4, deep, long), lane * CFrame.new(0, 0.12 - deep / 2, 0), Color3.fromRGB(66, 60, 58), Enum.Material.Pebble)
		bed.CanCollide = true
		bed.CollisionGroup = "LowDecor"
		for u = -long / 2 + 2, long / 2 - 2, 5 do
			part(set.folder, "Sleeper", Vector3.new(5.4, 0.24, 1), lane * CFrame.new(0, 0.2, -u), Color3.fromRGB(78, 64, 52), Enum.Material.Wood)
		end
		for _, x in { -1.7, 1.7 } do
			part(set.folder, "Rail", Vector3.new(0.35, 0.35, long), lane * CFrame.new(x, 0.5, 0), Color3.fromRGB(120, 112, 106), Enum.Material.Metal)
		end
		set.lamps = {}
		for _, z in { -long / 2, long / 2 } do
			part(set.folder, "Buffer", Vector3.new(6, 2.2, 0.8), lane * CFrame.new(0, 1.2, z), Color3.fromRGB(56, 46, 38), Enum.Material.Wood)
			local lamp = part(set.folder, "Signal", Vector3.new(0.9, 0.9, 0.9), lane * CFrame.new(2.4, 2.9, z), AMBER, Enum.Material.Neon)
			light(lamp, AMBER, 1, 14)
			table.insert(set.lamps, lamp)
		end
		-- the cart, with a lamp of its own
		local run = long / 2 - T.Length / 2 - 0.6
		set.ends = { lane * CFrame.new(0, 0.6, run), lane * CFrame.new(0, 0.6, -run) }
		set.lane, set.run, set.long = lane, run * 2, long
		local cart = Instance.new("Model")
		cart.Name = "RunawayCart"
		local root = part(cart, "Root", Vector3.new(3.4, 0.2, T.Length), set.ends[1], IRON, Enum.Material.Metal, 1)
		if not drawn(cart, "MineCart", set.ends[1], 5.6) then
			part(cart, "Tub", Vector3.new(3.8, 2.6, T.Length), set.ends[1] * CFrame.new(0, 2.5, 0), Color3.fromRGB(92, 78, 68), Enum.Material.CorrodedMetal)
			part(cart, "Ore", Vector3.new(3.2, 0.9, T.Length - 0.8), set.ends[1] * CFrame.new(0, 4, 0), Color3.fromRGB(70, 62, 66), Enum.Material.Slate)
			for _, x in { -1.7, 1.7 } do
				for _, z in { -1.8, 1.8 } do
					local wheel = part(cart, "Wheel", Vector3.new(0.4, 1.4, 1.4), set.ends[1] * CFrame.new(x, 0.7, z), IRON, Enum.Material.Metal)
					wheel.Shape = Enum.PartType.Cylinder
				end
			end
		end
		for _, z in { -1, 1 } do
			part(cart, "Lamp", Vector3.new(0.7, 0.7, 0.3), set.ends[1] * CFrame.new(0, 2.2, z * (T.Length / 2 + 0.1)), AMBER, Enum.Material.Neon)
		end
		light(root, AMBER, 1, 14)
		cart.PrimaryPart = root
		cart.Parent = set.folder
		set.cart = cart
		return true
	end,
	start = function(h)
		h.at = 1
		h.wait = TUNE.First
	end,
	-- one that was on its way has arrived (the clients let it roll on)
	reset = function(h)
		if h.gone then KINDS.cart.arrive(h) end
		h.bell = nil
		h.wait = 2
	end,
	arrive = function(h)
		h.gone = nil
		h.at = 3 - h.at
		h.set.cart:PivotTo(h.set.ends[h.at])
	end,
	step = function(h, dt: number, stand: { Stand })
		local T = TUNE.cart
		local set = h.set
		if h.gone then
			local before = math.max(0, h.gone - T.Grace) * T.Speed
			h.gone += dt
			local now = math.min(set.run, math.max(0, h.gone - T.Grace) * T.Speed)
			local from = set.ends[h.at]
			-- everything it passed since the last look
			blow(h, stand, function(p: Vector3, reach: number)
				local rel = p - from.Position
				local ahead = rel:Dot(h.way)
				local aside = ((rel - h.way * ahead) * FLAT).Magnitude
				return ahead >= before - T.Length / 2 and ahead <= now + T.Length / 2 and aside <= T.Half + reach * 0.5
					and math.abs(rel.Y) <= TUNE.Height
			end, nil, h.struck)
			if now >= set.run then
				KINDS.cart.arrive(h)
				h.wait = T.Every
			end
			return
		end
		if h.bell then
			h.bell -= dt
			if h.bell > 0 then return end
			h.bell = nil
			h.gone = 0
			h.struck = {}
			local from, to = set.ends[h.at], set.ends[3 - h.at]
			h.way = (to.Position - from.Position).Unit
			effect(h, { name = "CartRun", cframe = set.lane, cart = set.cart, from = from, to = to, time = set.run / T.Speed })
			return
		end
		h.wait -= dt
		if h.wait > 0 then return end
		h.bell = T.Warn
		effect(h, { name = "CartBell", cframe = set.lane, from = set.ends[h.at].Position, length = set.long, width = T.Half * 2, time = T.Warn })
	end,
	-- the track stays as part of the room, with its lamps out
	tidy = function(h)
		if h.gone then KINDS.cart.arrive(h) end
		for _, lamp in h.set.lamps do
			lamp.Material = Enum.Material.Metal
			lamp.Color = IRON
		end
	end,
}

-- ===== singing crystals =====
-- Struck, one hums, then bursts in a ring: right beside it nothing happens.

local SONG = Color3.fromRGB(255, 130, 210)
local HUSH = Color3.fromRGB(70, 48, 84)

local function shine(item, on: boolean)
	for _, p in item.glow do
		p.Color = on and SONG or HUSH
		p.Material = on and Enum.Material.Neon or Enum.Material.Slate
	end
	if item.light then item.light.Enabled = on end
end

local function strikeCrystal(h, item, by: Player?)
	if item.gone or item.hum or item.dark then return end
	item.hum = TUNE.crystals.Hum
	item.by = by
	disarm(item)
	effect(h, { name = "CrystalHum", cframe = CFrame.new(item.at), inner = TUNE.crystals.Inner, outer = TUNE.crystals.Outer, time = item.hum })
end

KINDS.crystals = {
	build = function(set, rng): boolean
		local at = spots(set, rng, TUNE.crystals)
		if not at then return false end
		for _, foot in at do
			local model, body = strikeable(set, "SingingCrystal", foot, Vector3.new(2.6, 6, 2.6), 2.6)
			local stand = CFrame.new(foot) * CFrame.Angles(0, rng:Float(0, 6.28), 0)
			local glow: { BasePart } = {}
			-- three shards leaning apart, unlike the straight clusters by the walls
			for i, tall in { 6, 4.2, 3.4 } do
				local lean = stand * CFrame.Angles(0, i * 2.1, 0) * CFrame.Angles(math.rad(i == 1 and 4 or 24), 0, 0)
				local shard = drawn(model, "CrystalTall", lean, tall)
				if shard then
					shard.Color = SONG
				else
					part(model, "Shard", Vector3.new(1.3, tall, 1.1), lean * CFrame.new(0, tall / 2, 0), SONG, Enum.Material.Glass, 0.2)
				end
				table.insert(glow, part(model, "Core", Vector3.new(0.6, tall * 0.8, 0.6), lean * CFrame.new(0, tall * 0.45, 0), SONG, Enum.Material.Neon))
			end
			table.insert(glow, round(model, "Rim", foot + UP * 0.08, 2.3, 0.14, SONG, Enum.Material.Neon, 0.3))
			table.insert(set.items, { model = model, body = body, at = foot, glow = glow })
		end
		return true
	end,
	start = function(h)
		armAll(h)
		for _, item in h.set.items do item.light = light(item.body, SONG, 1.1, 15) end
	end,
	reset = function(h)
		for _, item in h.set.items do
			if not item.gone and item.hum then
				item.hum = nil
				strikeCrystal(h, item, item.by)
			end
		end
	end,
	step = function(h, dt: number, stand: { Stand })
		local T = TUNE.crystals
		for _, item in h.set.items do
			if item.gone then continue end
			if item.dark then
				item.dark -= dt
				if item.dark <= 0 then
					item.dark = nil
					shine(item, true)
					arm(h, item)
				end
			elseif item.hum then
				item.hum -= dt
				if item.hum > 0 then continue end
				item.hum = nil
				item.dark = T.Grow
				shine(item, false)
				effect(h, { name = "CrystalBurst", cframe = CFrame.new(item.at), inner = T.Inner, outer = T.Outer })
				blow(h, stand, function(p: Vector3, _reach: number)
					local d = Util.flatDistance(p, item.at)
					return d >= T.Inner and d <= T.Outer and math.abs(p.Y - item.at.Y) <= TUNE.Height
				end, item.by)
				for _, other in h.set.items do
					if Util.flatDistance(other.at, item.at) <= T.Chain then strikeCrystal(h, other, item.by) end
				end
			end
		end
	end,
	struck = strikeCrystal,
	tidy = clearProps,
}

-- ===== thin ice =====

local ICE = Color3.fromRGB(176, 224, 248)
local RIM = Color3.fromRGB(110, 200, 255)
local WARN = Color3.fromRGB(255, 90, 50)
local WATER = Color3.fromRGB(14, 36, 58)

-- 0 whole, 1 cracked, 2 about to break, 3 a hole
local function showIce(item, stage: number)
	if item.stage == stage then return end
	item.stage = stage
	item.sheet.Color = stage == 3 and WATER or ICE
	item.sheet.Material = stage == 3 and Enum.Material.SmoothPlastic or Enum.Material.Ice
	item.rim.Color = stage == 2 and WARN or RIM
	item.rim.Transparency = stage == 3 and 0.7 or 0.15
	for _, c in item.cracks do
		c.Transparency = (stage == 1 or stage == 2) and 0 or 1
		c.Color = stage == 2 and WARN or Color3.new(1, 1, 1)
	end
end

KINDS.ice = {
	build = function(set, rng): boolean
		local T = TUNE.ice
		local at = spots(set, rng, T)
		if not at then return false end
		for _, foot in at do
			local rim = round(set.folder, "IceRim", foot + UP * 0.05, T.Radius + 0.3, 0.1, RIM, Enum.Material.Neon, 0.15)
			local sheet = round(set.folder, "IceSheet", foot + UP * 0.09, T.Radius, 0.12, ICE, Enum.Material.Ice)
			local cracks = {}
			local turn = rng:Float(0, 3)
			for i = 1, 3 do
				table.insert(cracks, part(set.folder, "Crack", Vector3.new(0.2, 0.06, T.Radius * (1.9 - i * 0.2)),
					CFrame.new(foot + UP * (0.16 + i * 0.01)) * CFrame.Angles(0, turn + i * 1.05, 0) * CFrame.new(0.4 * i - 0.8, 0, 0), Color3.new(1, 1, 1), Enum.Material.Neon, 1))
			end
			light(sheet, RIM, 0.7, 12)
			table.insert(set.items, { at = foot, rim = rim, sheet = sheet, cracks = cracks, stage = 0, strain = 0 })
		end
		return true
	end,
	start = function(h)
		h.onHurt = function(player: Player) services.RunManager:Chill(player, TUNE.ice.Chill, TUNE.ice.ChillTime) end
		h.onFoe = function(foe: Foe)
			if foe.hum.Health > 0 then services.CombatService.Slow(foe.model, TUNE.ice.Slow, TUNE.ice.SlowTime) end
		end
		h.lead = TUNE.First - 1
	end,
	reset = function(h)
		for _, item in h.set.items do
			if item.stage == 3 then continue end
			item.strain = 0
			showIce(item, 0)
		end
	end,
	step = function(h, dt: number, stand: { Stand })
		local T = TUNE.ice
		if h.lead > 0 then
			h.lead -= dt
			return
		end
		local heavy = {}
		for _, foe in foes(h.runId, h.room.id) do
			if foe.wide >= T.Heavy or foe.model:GetAttribute("Elite") then table.insert(heavy, foe) end
		end
		for _, item in h.set.items do
			if item.stage == 3 then
				item.hole -= dt
				if item.hole <= 0 then showIce(item, 0) end
				continue
			end
			local on = false
			for _, s in stand do
				-- (a hero in the air weighs nothing)
				local up = s.root.Position.Y - item.at.Y
				if up < 4.6 and up > 0 and Util.flatDistance(s.root.Position, item.at) <= T.Radius then on = true break end
			end
			if not on then
				for _, foe in heavy do
					if Util.flatDistance(foe.root.Position, item.at) <= T.Radius then on = true break end
				end
			end
			item.strain = math.max(0, item.strain + (on and dt or -dt))
			if item.strain >= T.Crack then
				item.strain = 0
				item.hole = T.Hole
				showIce(item, 3)
				effect(h, { name = "IceBreak", cframe = CFrame.new(item.at), radius = T.Radius })
				blow(h, stand, disc(item.at, T.Radius))
				continue
			end
			local stage = item.strain <= 0 and 0 or (item.strain < T.Crack * 0.45 and 1 or 2)
			if stage > item.stage then effect(h, { name = "IceCrack", cframe = CFrame.new(item.at), radius = T.Radius, stage = stage }) end
			showIce(item, stage)
		end
	end,
	-- it stays as ice that holds
	tidy = function(h)
		for _, item in h.set.items do
			showIce(item, 0)
			item.rim.Transparency = 0.7
		end
	end,
}

-- ===== lava vents =====
-- Two groups take turns, so half the vents are always quiet.

local LAVA = Color3.fromRGB(255, 110, 40)

KINDS.vents = {
	build = function(set, rng): boolean
		local T = TUNE.vents
		local at = spots(set, rng, T)
		if not at then return false end
		for i, foot in at do
			round(set.folder, "VentLip", foot + UP * 0.06, T.Radius, 0.1, Color3.fromRGB(38, 28, 26), Enum.Material.Basalt)
			local throat = round(set.folder, "VentThroat", foot + UP * 0.1, T.Radius * 0.45, 0.14, LAVA, Enum.Material.Neon, 0.3)
			light(throat, LAVA, 0.8, 12)
			table.insert(set.items, { at = foot, throat = throat, group = i % 2 })
		end
		return true
	end,
	start = function(h)
		h.clock = TUNE.vents.Quiet - TUNE.First
		h.phase = {}
	end,
	reset = function(h)
		h.clock = 0
		h.phase = {}
	end,
	step = function(h, dt: number, stand: { Stand })
		local T = TUNE.vents
		local cycle = T.Quiet + T.Glow + T.Jet
		h.clock += dt
		for group = 0, 1 do
			local t = h.clock - group * cycle / 2
			t = t > 0 and t % cycle or 0
			local phase = t < T.Quiet and "quiet" or (t < T.Quiet + T.Glow and "glow" or "jet")
			if phase ~= h.phase[group] then
				h.phase[group] = phase
				if phase == "glow" then
					local at = {}
					for _, item in h.set.items do if item.group == group then table.insert(at, item.at) end end
					effect(h, { name = "Vents", cframe = CFrame.new(h.room.center), spots = at, radius = T.Radius, glow = T.Glow, jet = T.Jet })
				elseif phase == "jet" then
					h.struck = {}
				end
			end
			-- (a tenth of a second for the picture to arrive)
			if phase ~= "jet" or t < T.Quiet + T.Glow + 0.1 then continue end
			for _, item in h.set.items do
				if item.group == group then blow(h, stand, disc(item.at, T.Radius), nil, h.struck) end
			end
		end
	end,
	tidy = function(h)
		for _, item in h.set.items do
			item.throat.Material = Enum.Material.Basalt
			item.throat.Color = IRON
			item.throat.Transparency = 0
		end
	end,
}

-- ===== the flood =====
-- A bell, then the whole room fills to the knee and the rafts on its floor come
-- up with it. Whoever stands in the water pays for it, heroes and those foes
-- that never learned to breathe it (def.Swims). A jump keeps a hero dry too.

local WOOD = Color3.fromRGB(104, 78, 52)

-- one raft: planks on an anchored deck, so the whole of it moves as one
local function raft(set, at: Vector3, turn: number): BasePart
	local half = TUNE.flood.Half
	local deck = part(set.folder, "Raft", Vector3.new(half * 2, 0.5, half * 2), CFrame.new(at + UP * 0.2) * CFrame.Angles(0, turn, 0), WOOD, Enum.Material.WoodPlanks)
	deck.CanCollide = true
	deck.CollisionGroup = "LowDecor"
	local function on(name: string, size: Vector3, cf: CFrame, color: Color3, mat: Enum.Material)
		local p = part(set.folder, name, size, deck.CFrame * cf, color, mat)
		p.Anchored = false
		p.Massless = true
		local w = Instance.new("WeldConstraint")
		w.Part0, w.Part1, w.Parent = deck, p, p
	end
	for s = -1, 1, 2 do
		on("Beam", Vector3.new(half * 2 + 0.6, 0.3, 0.8), CFrame.new(0, 0.3, s * half * 0.72), WOOD:Lerp(Color3.new(), 0.35), Enum.Material.Wood)
		-- the lines that hold the barrels under it
		on("Rope", Vector3.new(0.35, 0.62, half * 2 + 0.1), CFrame.new(s * half * 0.6, 0.02, 0), Color3.fromRGB(186, 164, 120), Enum.Material.Fabric)
	end
	light(deck, Color3.fromRGB(120, 255, 226), 0.7, 13)
	return deck
end

-- how high the water stands over the floor `t` seconds into a round
local function level(t: number): number
	local T = TUNE.flood
	if t < T.Dry then return 0 end
	t -= T.Dry
	if t < T.Rise then return T.Deep * (t / T.Rise) end
	t -= T.Rise
	if t < T.High then return T.Deep end
	return T.Deep * math.max(0, 1 - (t - T.High) / T.Fall)
end

local function showFlood(h, high: number)
	if h.shown == high then return end
	h.shown = high
	h.sheet.CFrame = CFrame.new(h.base + UP * (high > 0 and high - 0.3 or -0.9))
	for _, item in h.set.items do
		-- (it lies on the floor until there is enough to carry it)
		item.deck.CFrame = item.rest + UP * math.max(0, high - 0.25)
	end
end

KINDS.flood = {
	build = function(set, rng): boolean
		local at = spots(set, rng, TUNE.flood)
		if not at then return false end
		for _, foot in at do
			local deck = raft(set, foot, rng:Float(-0.5, 0.5))
			table.insert(set.items, { at = foot, deck = deck, rest = deck.CFrame })
		end
		return true
	end,
	start = function(h)
		h.base = h.room.center + UP * FOOT
		h.sheet = Water.sheet(h.set.folder, "Flood", h.base - UP * 0.6, h.room.size - 1, true)
		h.clock = TUNE.flood.Dry - TUNE.First
		h.due = {}
	end,
	reset = function(h)
		h.clock = 0
		h.due = {}
		h.rang = false
		showFlood(h, 0)
	end,
	step = function(h, dt: number, stand: { Stand })
		local T = TUNE.flood
		dt *= h.fast or 1
		h.clock += dt
		if h.clock >= T.Dry + T.Rise + T.High + T.Fall then
			h.clock, h.rang, h.due = 0, false, {}
		end
		if h.clock >= T.Dry and not h.rang then
			h.rang = true
			local at = {}
			for _, item in h.set.items do table.insert(at, item.at) end
			effect(h, { name = "FloodBell", cframe = CFrame.new(h.base), spots = at, radius = T.Half, time = T.Rise / (h.fast or 1), size = h.room.size })
		end
		local high = level(h.clock)
		showFlood(h, high)
		if h.clock < T.Dry + T.Rise or high < T.Deep * 0.6 then return end
		local top, now = h.base.Y + high, os.clock()
		for _, s in stand do
			local hum = Util.getHumanoid(s.player.Character)
			local feet = s.root.Position.Y - s.root.Size.Y / 2 - (hum and hum.HipHeight or 2)
			if feet > top - 0.55 or now < (h.due[s.player] or 0) or services.CombatService.Untouchable(s.player) then continue end
			h.due[s.player] = now + T.Every
			if Hazards:Hurt(s.player, T.Hero, "flood") then
				services.RunManager:Chill(s.player, T.Chill, T.ChillTime)
				effect(h, { name = "Splash", cframe = CFrame.new(s.root.Position.X, top, s.root.Position.Z), radius = 3 })
			end
		end
		for _, foe in foes(h.runId, h.room.id) do
			local def = Enemies[foe.model:GetAttribute("EnemyId") :: string]
			if def and (def :: any).Swims or now < (h.due[foe.model] or 0) then continue end
			if foe.root.Position.Y - foe.root.Size.Y / 2 > top - 0.55 then continue end
			h.due[foe.model] = now + T.Every
			hurtFoe(foe, T.Hero * TUNE.Foe, T.Hero * TUNE.Elite, nil, stand)
		end
	end,
	-- the water goes, the rafts stay where they lay
	tidy = function(h)
		showFlood(h, 0)
		h.sheet:Destroy()
	end,
}

-- ===== the end, and the loop =====

local function finish(h)
	if not live[h] then return end
	live[h] = nil
	stopEffects(h)
	local ok, err = pcall(KINDS[h.id].tidy, h)
	if not ok then warn("[Hazards] tidy " .. h.id .. ": " .. tostring(err)) end
	for _, item in h.set.items do
		if item.model then props[item.model] = nil end
	end
	for _, d in h.set.folder:GetDescendants() do
		if d:IsA("Light") then d:Destroy() end
	end
	h.room.hazardSet = nil
end

local function tend(h, dt: number)
	if h.room.cleared or not h.floorData.model.Parent or #heroes(h) == 0 then
		finish(h)
		return
	end
	local stand = standing(h)
	if #stand == 0 or services.EnemyService:IsOwnerFrozen(h.runId) then
		if not h.paused then
			h.paused = true
			stopEffects(h)
		end
		return
	end
	if h.paused then
		h.paused = false
		KINDS[h.id].reset(h)
	end
	KINDS[h.id].step(h, dt, stand)
end

local function loop()
	local last = os.clock()
	while next(live) do
		task.wait(STEP)
		local now = os.clock()
		local dt = math.min(now - last, 0.5)
		last = now
		for h in table.clone(live) do
			local ok, err = pcall(tend, h, dt)
			if not ok then
				warn(("[Hazards] %s: %s"):format(h.id, tostring(err)))
				finish(h)
			end
		end
	end
	looping = false
end

-- ===== what RoomController and CombatService ask =====

local function wipe(room)
	if room.hazardSet then room.hazardSet.folder:Destroy() end
	room.hazardSet = nil
	room.hazard = nil
end

local function build(room, floorData, id: string, rng): boolean
	local folder = Instance.new("Folder")
	folder.Name = "Hazard"
	folder.Parent = floorData.model
	local set = { id = id, room = room, model = floorData.model, folder = folder, items = {} }
	local ok, fine = pcall(KINDS[id].build, set, rng)
	if not ok then warn(("[Hazards] %s was not built: %s"):format(id, tostring(fine))) end
	if not ok or not fine then
		folder:Destroy()
		return false
	end
	room.hazard = id
	room.hazardSet = set
	return true
end

local function plain(room): boolean
	return (room.roomType == nil or room.roomType == "combat") and not room.isSpawn and not room.isExit
end

-- Which rooms of this floor fight back, on dice of their own: the layout, the
-- foes and the goals of a seed stay what they were. After RoomGoals:Assign.
function Hazards:Assign(player: Player, floorData, floor: number)
	local fights = {}
	for _, room in floorData.rooms do
		wipe(room)
		if plain(room) then table.insert(fights, room) end
	end
	local rs = services.RunManager:GetRunState(player)
	-- a boss's hall has something waiting in it, for when the boss is at half health
	-- (the Tide Below floods its own from the start)
	local boss = GameConfig.IsBossFloor(floor) and not (rs and rs.Practice) and Enemies.bossForFloor(floor, rs and rs.Seed) or nil
	local hall = boss and Rules.HALLS[boss]
	if hall then
		local room = floorData.rooms[floorData.exitRoomId]
		local dice = RNG.new((rs and rs.Seed or 0) + floor * 77)
		-- (no clear lane for a cart: powder instead; rock is overhead everywhere)
		if build(room, floorData, hall.Kind, dice) or hall.Kind == "cart" and build(room, floorData, "kegs", dice) or build(room, floorData, "ceiling", dice) then
			local set = room.hazardSet
			set.boss = boss
			set.late = set.id ~= "flood"
			-- out of sight until then; only the cart's track shows what is coming
			if set.late and set.id ~= "cart" then set.folder.Parent = nil end
		end
	end
	local rule = rs and rs.Rule and Contests.ById[rs.Rule]
	local everywhere = rs and rs.Pacts and rs.Pacts.Unquiet or rule and rule.Hazard ~= nil
	if floor < TUNE.FromFloor and not everywhere then return end
	table.sort(fights, function(a, b) return a.id < b.id end)
	local seed = (rs and rs.Seed or floorData.origin and floorData.origin.X or 0) + floor * 6173 + 77003
	local dice = RNG.new(seed)
	for _, room in fights do
		-- thrown for every room, so one with a goal doesn't shift the next one's
		local hit, first = dice:Float(0, 1) < TUNE.Chance, dice:Float(0, 1)
		if not (hit or everywhere) or room.goal or room.shade then continue end
		local kinds = rule and rule.Hazard and { rule.Hazard } or Rules.kindsFor(floor)
		local rng = RNG.new(seed + room.id * 1301)
		local n = #kinds
		local from = math.min(n, 1 + math.floor(first * n))
		local done = false
		for i = 0, n - 1 do
			done = build(room, floorData, kinds[(from - 1 + i) % n + 1], rng)
			if done then break end
		end
		-- a room too full for its depth's own; rock is overhead everywhere
		if not done then build(room, floorData, "ceiling", rng) end
	end
end

-- bosses' halls that have not woken yet, by run
local waiting: { [number]: { st: any, room: any } } = {}

local function tell(h, text: string)
	for _, p in heroes(h) do Net:Get(Net.Names.Notify):FireClient(p, { text = text, rarity = "Rare" }) end
end

-- the boss of this run's hall is at half health (EnemyService)
function Hazards:Wake(runId: number, roomId: number?)
	for h in live do
		if h.runId == runId and h.hall and h.room.id == roomId then -- (already going: it goes harder)
			h.fast = TUNE.flood.Hurry
			tell(h, Rules.HALLS[h.set.boss].Say)
			return
		end
	end
	local w = waiting[runId]
	local set = w and w.room.hazardSet
	if not w or not set or w.room.id ~= roomId or not w.st.floorData.model.Parent then return end
	waiting[runId] = nil
	set.late = false
	local hall = Rules.HALLS[set.boss]
	set.woke = set.id == hall.Kind and hall.Say or Rules.SAY[set.id]
	if not set.folder.Parent then
		set.folder.Parent = set.model
		local at = {}
		for _, item in set.items do table.insert(at, item.at) end
		if #at > 0 then services.EnemyService:EffectNear({ name = "HallWakes", cframe = CFrame.new(at[1]), spots = at }) end
	end
	Hazards:Start(w.st, w.room)
end

-- a room's fight has begun
function Hazards:Start(st, room)
	local set = room.hazardSet
	if not set or room.cleared or room.goal then return end
	if set.late then
		-- (until Wake; a party that left before then leaves its floor behind here)
		for id, w in waiting do
			if not w.st.floorData.model.Parent then waiting[id] = nil end
		end
		waiting[st.runId] = { st = st, room = room }
		return
	end
	nextId += 1
	local h: any = {
		id = set.id, hid = nextId, set = set, room = room, floorData = st.floorData, floor = st.floor, runId = st.runId, paused = false, hall = set.boss ~= nil,
	}
	live[h] = true
	local ok, err = pcall(KINDS[h.id].start, h)
	if not ok then
		warn(("[Hazards] %s did not start: %s"):format(h.id, tostring(err)))
		finish(h)
		return
	end
	tell(h, set.woke and set.woke or Rules.SAY[h.id])
	if not looping then
		looping = true
		task.spawn(loop)
	end
end

-- a hero's blow lands on a keg or a crystal (CombatService). The ticks of a
-- weapon's aura and of burns don't count: nobody aimed those.
function Hazards:Struck(prop: Instance, opts: any)
	local p = props[prop]
	if p and not (opts and opts.dot) and live[p.h] then KINDS[p.h.id].struck(p.h, p.item, opts and opts.attacker) end
end

-- An ability strikes round a point (AbilityService). Its aim never picks a keg,
-- so what stands within is found here; a wider look than this is a search.
function Hazards:Sweep(player: Player, at: Vector3, radius: number)
	if next(props) == nil or radius < 4 or radius > 19 then return end
	local runId = services.RunManager:RunId(player)
	for prop, p in table.clone(props) do
		if p.h.runId == runId and (p.item.at + UP * 2 - at).Magnitude <= radius then Hazards:Struck(prop, { attacker = player }) end
	end
end

-- ===== for tests (server only: no remote reaches these) =====

-- give a fight room nobody has entered this hazard (and take its goal away)
function Hazards:Force(room, floorData, id: string, seed: number?): boolean
	if not KINDS[id] or room.entered or not plain(room) or room.shade then return false end
	wipe(room)
	if not build(room, floorData, id, RNG.new(seed or 1)) then return false end
	room.goal = nil
	return true
end

-- the hazard a hero's run is in right now
function Hazards:Active(player: Player): any
	local runId = services.RunManager:RunId(player)
	for h in live do
		if h.runId == runId then return h end
	end
	return nil
end

-- how many kegs and crystals can be struck in the whole server
function Hazards:Props(): number
	local n = 0
	for _ in props do n += 1 end
	return n
end

function Hazards:Init(s)
	services = s
	Players.PlayerRemoving:Connect(function(player)
		hurtAt[player] = nil
		waiting[player.UserId] = nil
	end)
end

return Hazards
