--!strict
-- PathService
-- What the heroes' paths (Shared/Paths) need from the server beyond an
-- ability's own damage:
--   * allies    skeletons, wolves, turrets... that fight for a hero for a while
--   * buffs     changes to a run's modifiers that end by themselves
--   * callings  the passives with a rule of their own (Regen, RaiseChance)
-- Everything belongs to one run and ends with it.
--
-- Allies reuse the foes' rigs and animations (tag "Ally"), washed in their
-- path's colour. Foes don't attack them, and they never block a hero.

local CollectionService = game:GetService("CollectionService")
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Enemies = require(ReplicatedStorage.Shared.Enemies)
local Util = require(ReplicatedStorage.Shared.Util)

local PathService = {}
local services

local MAX_ALLIES = 6      -- for each hero; the oldest gives way
local LEASH = 46          -- how far from its hero an ally looks for a fight
local LOST = 60           -- further than this, or stuck, it steps back beside them
local THINK = 0.2

-- `look` is the foe whose rig it borrows
type Kind = { name: string, look: string?, size: Vector3, speed: number, reach: number, every: number,
	ranged: boolean?, still: boolean?, splash: number? }
local KINDS: { [string]: Kind } = {
	Skeleton = { name = "Raised Skeleton", look = "Skeleton", size = Vector3.new(2.5, 5, 2.5), speed = 19, reach = 6, every = 1.1 },
	Colossus = { name = "Bone Colossus", look = "Golem", size = Vector3.new(5, 9, 5), speed = 14, reach = 10, every = 1.7, splash = 10 },
	Imp = { name = "Bound Imp", look = "Imp", size = Vector3.new(2, 2.5, 2), speed = 20, reach = 34, every = 1.2, ranged = true },
	Wolf = { name = "Wolf", look = "Hellhound", size = Vector3.new(3.4, 3, 5.4), speed = 28, reach = 7, every = 0.9 },
	Shade = { name = "Shade", look = "Wraith", size = Vector3.new(2.6, 5.4, 2.6), speed = 24, reach = 6, every = 0.9 },
	FrostWisp = { name = "Frost Wisp", look = "Wisp", size = Vector3.new(2, 2, 2), speed = 20, reach = 38, every = 1.1, ranged = true },
	IceGolem = { name = "Ice Golem", look = "Golem", size = Vector3.new(5, 8, 5), speed = 15, reach = 10, every = 1.6, splash = 9 },
	Ancestor = { name = "Ancestor", look = "Revenant", size = Vector3.new(3, 6, 3), speed = 21, reach = 7, every = 1 },
	Spirit = { name = "Lost Soul", look = "Banshee", size = Vector3.new(2.6, 5.4, 2.6), speed = 23, reach = 6, every = 0.9 },
	Turret = { name = "Sentry", size = Vector3.new(2.4, 3.4, 2.4), speed = 0, reach = 48, every = 0.45, ranged = true, still = true },
}

type Ally = { model: Model, root: BasePart, hum: Humanoid, kind: Kind, owner: Player, run: any, damage: number,
	diesAt: number, readyAt: number, color: Color3, heldAt: number, lastPos: Vector3 }
local allies: { Ally } = {}

local function fx(player: Player?, data: any)
	data.name = "Path"
	services.CombatService.PlayNear(data.cframe and data.cframe.Position, data)
end

local function running(player: Player, run: any): boolean
	return player.Parent ~= nil and services.RunManager:GetRunState(player) == run and run.Alive == true
end

-- ===== allies =====

local function turretRig(def: any): Model
	local model = Instance.new("Model")
	local function part(name: string, size: Vector3, cf: CFrame, color: Color3, mat: Enum.Material, shape: Enum.PartType?): Part
		local p = Instance.new("Part")
		p.Name, p.Size, p.CFrame, p.Color, p.Material = name, size, cf, color, mat
		if shape then p.Shape = shape end
		p.CanCollide, p.CanQuery, p.CanTouch, p.Massless = false, false, false, true
		p.Parent = model
		return p
	end
	local iron, brass = Color3.fromRGB(70, 74, 84), Color3.fromRGB(176, 132, 66)
	local body = part("HumanoidRootPart", def.Size, CFrame.new(), iron, Enum.Material.Metal)
	body.Transparency, body.Massless = 1, false
	for i = 1, 3 do
		part("Leg" .. i, Vector3.new(0.3, 2, 0.3), CFrame.Angles(0, math.rad(i * 120), 0) * CFrame.new(0, -0.9, -0.8) * CFrame.Angles(math.rad(-28), 0, 0), iron, Enum.Material.Metal)
	end
	part("Mount", Vector3.new(0.5, 1.3, 1.3), CFrame.new(0, 0.2, 0) * CFrame.Angles(0, 0, math.rad(90)), brass, Enum.Material.Metal, Enum.PartType.Cylinder)
	part("Head", Vector3.new(1.4, 1.1, 1.8), CFrame.new(0, 0.95, 0.1), iron, Enum.Material.DiamondPlate)
	for i = -1, 1, 2 do
		part("Barrel", Vector3.new(1.9, 0.36, 0.36), CFrame.new(i * 0.36, 0.95, -1.4) * CFrame.Angles(0, math.rad(90), 0), brass, Enum.Material.Metal, Enum.PartType.Cylinder)
	end
	part("Lens", Vector3.new(0.5, 0.5, 0.5), CFrame.new(0, 1.65, -0.2), def.Color, Enum.Material.Neon, Enum.PartType.Ball)
	for _, p in model:GetChildren() do
		if p ~= body then
			local w = Instance.new("WeldConstraint")
			w.Part0, w.Part1 = body, p :: BasePart
			w.Parent = p
		end
	end
	local hum = Instance.new("Humanoid")
	hum.Parent = model
	model.PrimaryPart = body
	return model
end

local function dismiss(a: Ally, quiet: boolean?)
	local at = table.find(allies, a)
	if at then table.remove(allies, at) end
	if not a.model.Parent then return end
	if not quiet then fx(nil, { kind = "smoke", cframe = a.root.CFrame, radius = 3, color = a.color }) end
	a.model:Destroy()
end

function PathService:Summon(player: Player, run: any, kindId: string, at: Vector3, opts: any): Model?
	local kind = KINDS[kindId]
	if not kind or not running(player, run) then return nil end
	local mine = {}
	for _, a in allies do if a.owner == player then table.insert(mine, a) end end
	if #mine >= MAX_ALLIES then dismiss(mine[1]) end

	local color = opts.color or Color3.fromRGB(200, 200, 255)
	local source = kind.look and (Enemies :: any)[kind.look]
	local def = { Id = kind.look, Visual = kind.look, Name = kind.name, Size = kind.size * (opts.scale or 1),
		Color = source and source.Color or color, MoveSpeed = kind.speed }
	local model = kind.look and services.EnemyService.BuildRig(def, 100) or turretRig({ Size = def.Size, Color = color })
	model.Name = kind.name
	local root = model.PrimaryPart :: BasePart
	local hum = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.CollisionGroup = "Allies"
			d.CanQuery = false -- never in the way of a shot or a line of sight
		end
	end
	model:SetAttribute("EnemyId", kind.look) -- the client's gait
	model:SetAttribute("Ranged", kind.ranged == true)
	model:SetAttribute("OwnerUserId", player.UserId)
	-- the path's colour over the whole body: nobody mistakes it for a foe
	local wash = Instance.new("Highlight")
	wash.FillColor, wash.OutlineColor = color, color:Lerp(Color3.new(1, 1, 1), 0.4)
	wash.FillTransparency, wash.OutlineTransparency = kind.still and 0.95 or 0.55, 0.15
	wash.DepthMode = Enum.HighlightDepthMode.Occluded
	wash.Parent = model

	local params = services.EnemyService:LOSParams()
	local floor = workspace:Raycast(at + Vector3.new(0, 4, 0), Vector3.new(0, -30, 0), params)
	local y = floor and floor.Position.Y or at.Y - 3
	model:PivotTo(CFrame.new(at.X, y + def.Size.Y / 2 + 0.2, at.Z) * run.Player.Character.PrimaryPart.CFrame.Rotation)
	root.Anchored = kind.still == true
	model.Parent = workspace.Allies
	if not kind.still then root:SetNetworkOwner(nil) end
	CollectionService:AddTag(model, "Ally")
	local now = os.clock()
	table.insert(allies, { model = model, root = root, hum = hum, kind = kind, owner = player, run = run,
		damage = (opts.damage or 5) * (run.Modifiers.SummonPower or 1), diesAt = now + (opts.life or 10),
		readyAt = now + 0.7, color = color, heldAt = now, lastPos = root.Position })
	return model
end

-- how many allies a hero has (tests)
function PathService:Allies(player: Player): number
	local n = 0
	for _, a in allies do if a.owner == player then n += 1 end end
	return n
end

local function strike(a: Ally, target: Model)
	local kind = a.kind
	a.readyAt = os.clock() + kind.every
	a.model:SetAttribute("AttackSeq", ((a.model:GetAttribute("AttackSeq") :: number?) or 0) + 1)
	local mult = a.run.Modifiers.AbilityDamageMult or 1
	task.delay(kind.still and 0 or 0.32, function()
		local tr = target.PrimaryPart
		if not a.model.Parent or not tr or not running(a.owner, a.run) then return end
		if kind.ranged then
			local from = a.root.Position + Vector3.new(0, kind.still and 1 or 0.5, 0)
			local d = Vector3.new(tr.Position.X - from.X, 0, tr.Position.Z - from.Z)
			services.ProjectileService:FirePlayerProjectile({
				origin = Vector3.new(from.X, math.min(from.Y, tr.Position.Y + 3), from.Z), direction = d, speed = 120, range = kind.reach + 8,
				damage = a.damage * mult, color = a.color, owner = a.owner, style = "orb", size = kind.still and 0.6 or 0.9,
			})
			return
		end
		local function land(e: Model)
			services.CombatService:ApplyDamageToEnemy(e, a.damage * mult, { attacker = a.owner, sig = true, knockFrom = a.root.Position, knockback = 8 })
		end
		if kind.splash then
			fx(nil, { kind = "quake", cframe = CFrame.new(tr.Position), radius = kind.splash * 0.7, color = a.color })
			for _, e in services.EnemyService:GetEnemiesNear(tr.Position, kind.splash) do land(e) end
		elseif Util.flatDistance(a.root.Position, tr.Position) < kind.reach + 5 then
			land(target)
		end
	end)
end

local function think(a: Ally, now: number)
	local heroRoot = Util.getRoot(a.owner.Character)
	if not heroRoot then return end
	local kind, here = a.kind, a.root.Position
	local center = kind.still and here or heroRoot.Position
	local best, bestD = nil, math.huge
	for _, e in services.EnemyService:GetEnemiesNear(center, LEASH) do
		local r = e.PrimaryPart
		if r then
			local d = Util.flatDistance(here, r.Position)
			if d < bestD and (not kind.ranged or services.EnemyService:HasLineOfSight(here + Vector3.new(0, 1, 0), r.Position + Vector3.new(0, 1, 0))) then
				best, bestD = e, d
			end
		end
	end
	local target = best and best.PrimaryPart
	if target then
		local look = Vector3.new(target.Position.X, here.Y, target.Position.Z)
		local near = kind.reach + math.max(target.Size.X, target.Size.Z) * 0.4
		if bestD <= near then
			a.heldAt = now
			if not kind.still then a.hum:MoveTo(here) end
			if (look - here).Magnitude > 0.5 then a.root.CFrame = CFrame.lookAt(here, look) end
			if now >= a.readyAt then strike(a, best :: Model) end
			return
		elseif kind.still then
			return
		end
		a.hum:MoveTo(target.Position)
	elseif kind.still then
		return
	else
		-- nothing to fight: walk with the hero
		if Util.flatDistance(here, heroRoot.Position) > 9 then
			a.hum:MoveTo(heroRoot.Position)
		else
			a.heldAt = now
			a.hum:MoveTo(here)
		end
	end
	-- held up by a wall or left behind: step out beside the hero
	if (here - a.lastPos).Magnitude > 0.8 then
		a.lastPos, a.heldAt = here, now
	end
	if now - a.heldAt > 1.6 or (here - heroRoot.Position).Magnitude > LOST then
		a.heldAt = now
		local side = heroRoot.CFrame * CFrame.new(math.random() < 0.5 and 4 or -4, 0, 2)
		a.root.CFrame = side
		a.lastPos = side.Position
	end
end

-- ===== buffs =====
-- one of each name at a time on a hero; casting it again only lasts longer
type Buff = { run: any, changes: any, untilT: number }
local buffs: { [Player]: { [string]: Buff } } = {}

local function put(run: any, changes: any, on: boolean)
	local m = run.Modifiers
	for field, c in changes do
		if c.mult then m[field] = (m[field] or 1) * (on and c.mult or 1 / c.mult) end
		if c.add then m[field] = (m[field] or 0) + (on and c.add or -c.add) end
	end
end
local function change(run: any, changes: any, on: boolean)
	put(run, changes, on)
	services.RunManager:DeriveStats(run)
end

-- Run `fn` with every buff off this run and put them back after: a boon adds to
-- the hero's own numbers, never to ones a war cry has raised for a moment. The
-- caller derives the stats.
function PathService:Bare(player: Player, run: any, fn: () -> ())
	local off = {}
	for _, b in buffs[player] or {} do
		if b.run == run then table.insert(off, b) end
	end
	for _, b in off do put(run, b.changes, false) end
	fn()
	for _, b in off do put(run, b.changes, true) end
end

function PathService:Buff(player: Player, id: string, changes: any, dur: number)
	local run = services.RunManager:GetRunState(player)
	if not run or not run.Alive then return end
	local mine = buffs[player] or {}
	buffs[player] = mine
	local b = mine[id]
	if b and b.run == run then
		b.untilT = math.max(b.untilT, os.clock() + dur)
		return
	end
	mine[id] = { run = run, changes = changes, untilT = os.clock() + dur }
	change(run, changes, true)
end

-- take every buff and ally off a hero (before their run is saved or ends)
function PathService:EndFor(player: Player)
	for id, b in buffs[player] or {} do
		if b.run.Modifiers then change(b.run, b.changes, false) end
	end
	buffs[player] = nil
	for i = #allies, 1, -1 do
		if allies[i].owner == player then dismiss(allies[i], true) end
	end
end

-- ===== wards and healing =====

-- healing from a path: a share of the hero's health, stronger with HealPower
function PathService:Heal(player: Player, frac: number, healer: any?)
	local run = services.RunManager:GetRunState(player)
	local hum = Util.getHumanoid(player.Character)
	if not run or run.Downed or not hum or hum.Health <= 0 then return end
	local by = healer and healer.Modifiers and healer.Modifiers.HealPower or 1
	local before = hum.Health
	hum.Health = math.min(hum.MaxHealth, before + hum.MaxHealth * frac * by)
	if healer and healer ~= run then
		for _, p in services.RunManager:Members(player) do
			if services.RunManager:GetRunState(p) == healer then
				services.ArgusTargeting:Support(p, player, hum.Health - before)
				break
			end
		end
	end
end

-- a ward soaks damage before health does; a new one replaces a smaller one
function PathService:Ward(player: Player, frac: number, dur: number, healer: any?)
	local run = services.RunManager:GetRunState(player)
	local hum = Util.getHumanoid(player.Character)
	if not run or run.Downed or not hum then return end
	local by = healer and healer.Modifiers and healer.Modifiers.HealPower or 1
	local amount = hum.MaxHealth * frac * by
	local old = run.Ward
	if old and os.clock() < old.untilT and old.amount > amount then
		amount = old.amount
	end
	run.Ward = { amount = amount, untilT = os.clock() + dur }
	fx(nil, { kind = "ward", cframe = (Util.getRoot(player.Character) :: BasePart).CFrame, userId = player.UserId, time = dur })
end

-- ===== callings =====

function PathService:OnKill(player: Player, enemy: Model)
	local run = services.RunManager:GetRunState(player)
	if not run or not run.Alive then return end
	services.Hunger:OnKill(player, enemy)
	local chance = run.Modifiers.RaiseChance or 0
	local root = enemy.PrimaryPart
	if chance > 0 and root and not enemy:GetAttribute("IsBoss") and math.random() < chance then
		local d = run.DerivedStats
		PathService:Summon(player, run, "Skeleton", root.Position, { life = 9, damage = (d and d.Damage or 8) * 0.8, color = Color3.fromRGB(120, 230, 150) })
	end
end

function PathService:Init(s)
	services = s
	if not PhysicsService:IsCollisionGroupRegistered("Allies") then PhysicsService:RegisterCollisionGroup("Allies") end
	for _, g in { "Allies", "Foes", "LowDecor" } do
		if not PhysicsService:IsCollisionGroupRegistered(g) then PhysicsService:RegisterCollisionGroup(g) end
		PhysicsService:CollisionGroupSetCollidable("Allies", g, false)
	end
	if not workspace:FindFirstChild("Allies") then
		local f = Instance.new("Folder")
		f.Name = "Allies"
		f.Parent = workspace
	end
	Players.PlayerRemoving:Connect(function(player) PathService:EndFor(player) end)

	task.spawn(function()
		local slow = 0
		while true do
			task.wait(THINK)
			local now = os.clock()
			for i = #allies, 1, -1 do
				local a = allies[i]
				if not a.model.Parent or now >= a.diesAt or not running(a.owner, a.run) then
					dismiss(a)
				else
					local ok, err = pcall(think, a, now)
					if not ok then warn("[PathService] " .. tostring(err)) end
				end
			end
			for player, mine in buffs do
				for id, b in mine do
					if services.RunManager:GetRunState(player) ~= b.run then
						mine[id] = nil
					elseif now >= b.untilT then
						mine[id] = nil
						change(b.run, b.changes, false)
					end
				end
			end
			slow += 1
			if slow % 5 == 0 then
				for _, player in Players:GetPlayers() do
					local run = services.RunManager:GetRunState(player)
					local regen = run and run.Alive and run.Modifiers.Regen or 0
					if regen > 0 then PathService:Heal(player, regen) end
				end
			end
		end
	end)
end

return PathService
