--!strict
-- Yard
-- The practice yard: one hall, alone, where nothing is won and nothing is lost.
-- Straw dummies take every blow and the panel says what they took a second; foes
-- come when called. A hero not owned yet can be tried here for a few minutes.
--
-- It is a run like any other (RunManager: rs.Practice is the depth it is set to),
-- marked Rush so that it counts for no record, shade, geode or saved run, and it
-- ends without a summary. Its foes are Brood: no pay, no kill (RoomGoals).

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Enemies = require(ReplicatedStorage.Shared.Enemies)
local Net = require(ReplicatedStorage.Shared.Net)
local RNG = require(ReplicatedStorage.Shared.RNG)
local Util = require(ReplicatedStorage.Shared.Util)
local YardRules = require(ReplicatedStorage.Shared.YardRules)

local Yard = {}
local services

type State = {
	run: any, room: any, floor: number, runId: number,
	hits: { { t: number, n: number } }, lastHit: number, dps: number, best: number,
	dummies: { Humanoid }, calls: number, sent: string,
}
local yards: { [Player]: State } = {}

local FULL = 1e8 -- a dummy's health: no blow is felt

local function part(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material): Part
	local p = Instance.new("Part")
	p.Name, p.Size, p.CFrame, p.Color, p.Material = name, size, cf, color, material
	p.Anchored = true
	p.CanCollide, p.CanQuery, p.CanTouch = false, false, false
	p.Parent = parent
	return p
end

local WOOD, STRAW, LEATHER = Color3.fromRGB(98, 70, 46), Color3.fromRGB(196, 164, 96), Color3.fromRGB(110, 66, 40)
local TALL = 7
local function buildDummy(y: State, at: CFrame): Humanoid
	local model = Instance.new("Model")
	model.Name = "Straw Dummy"
	local body = part(model, "HumanoidRootPart", Vector3.new(3, TALL, 3), at * CFrame.new(0, TALL / 2, 0), WOOD, Enum.Material.Wood)
	body.Transparency = 1
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local shelf = assets and assets:FindFirstChild("Props")
	local tpl = shelf and shelf:FindFirstChild("Dummy")
	local mesh = tpl and (if tpl:IsA("MeshPart") then tpl else tpl:FindFirstChildWhichIsA("MeshPart", true))
	if mesh then
		local m = (mesh :: any):Clone() :: MeshPart
		m.Name = "Body"
		m.Size *= TALL / m.Size.Y
		m.CFrame = at * CFrame.new(0, TALL / 2, 0)
		m.Anchored, m.CanCollide, m.CanQuery, m.CanTouch = true, false, false, false
		m.Parent = model
	else
		part(model, "Post", Vector3.new(0.8, TALL - 1, 0.8), at * CFrame.new(0, (TALL - 1) / 2, 0), WOOD, Enum.Material.Wood)
		part(model, "Arms", Vector3.new(5, 0.6, 0.6), at * CFrame.new(0, 4.6, 0), WOOD, Enum.Material.Wood)
		part(model, "Chest", Vector3.new(2.2, 2.8, 1.6), at * CFrame.new(0, 3.9, 0), STRAW, Enum.Material.Fabric)
		part(model, "Belt", Vector3.new(2.3, 0.4, 1.7), at * CFrame.new(0, 2.9, 0), LEATHER, Enum.Material.Leather)
		local head = part(model, "Head", Vector3.new(1.6, 1.6, 1.6), at * CFrame.new(0, 6.2, 0), STRAW, Enum.Material.Fabric)
		head.Shape = Enum.PartType.Ball
	end
	body.CanCollide = true
	body.CanQuery = true
	body.CollisionGroup = "LowDecor"
	local hum = Instance.new("Humanoid")
	hum.MaxHealth, hum.Health = FULL, FULL
	hum.WalkSpeed = 0
	hum.AutoRotate = false
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	hum.Parent = model
	model.PrimaryPart = body
	model:SetAttribute("Prop", true)
	model:SetAttribute("Dummy", true)
	model:SetAttribute("IsBoss", false)
	model:SetAttribute("HitRadius", 2.6)
	model:SetAttribute("Floor", y.floor)
	model:SetAttribute("RunOwnerUserId", y.runId)
	model:SetAttribute("RoomId", y.room.id)
	model.Parent = workspace:FindFirstChild("Enemies") or workspace
	CollectionService:AddTag(model, "Enemy")
	-- what each blow took; then it is whole again
	local last = FULL
	hum.HealthChanged:Connect(function(now)
		if now < last then
			table.insert(y.hits, { t = os.clock(), n = last - now })
			y.lastHit = os.clock()
			last = FULL
			hum.Health = FULL
		else
			last = now
		end
	end)
	return hum
end

local function foesAlive(y: State): number
	local n = 0
	for _, e in CollectionService:GetTagged("Enemy") do
		if e:GetAttribute("RunOwnerUserId") == y.runId and not e:GetAttribute("Prop") and not e:GetAttribute("Dead") then n += 1 end
	end
	return n
end

local function callFoes(player: Player, y: State)
	local free = YardRules.MOST - foesAlive(y)
	if free <= 0 then
		Net:Get(Net.Names.Notify):FireClient(player, { text = "Beat these first.", rarity = "Common" })
		return
	end
	y.calls += 1
	local rng = RNG.new(math.floor(os.clock() * 1000) + y.calls)
	local pool = Enemies.poolForFloor(y.floor)
	for _ = 1, math.min(YardRules.CALL, free) do
		local at = rng:Pick(y.room.spawnPoints)
		local e = services.EnemyService:Spawn(rng:Pick(pool), at, y.floor, y.runId, { noElite = true })
		if e then
			e:SetAttribute("RoomId", y.room.id)
			e:SetAttribute("Brood", true)
			e:SetAttribute("XPValue", 0)
			e:SetAttribute("GoldValue", 0)
			y.room.enemyCount = (y.room.enemyCount or 0) + 1
		end
	end
end

-- the next depth this hero may call foes from, or nil
local function nextDepth(player: Player, floor: number): number?
	local profile = services.DataService:Get(player)
	for _, d in YardRules.DEPTHS do
		if d > floor then return d <= (profile and profile.BestFloor or 0) and d or nil end
	end
	return nil
end

local function tell(player: Player, y: State)
	local left = y.run.YardEnds and math.max(0, math.ceil(y.run.YardEnds - os.clock())) or nil
	local d = { on = true, left = left, dps = math.floor(y.dps + 0.5), best = math.floor(y.best + 0.5), floor = y.floor, deeper = nextDepth(player, y.floor) }
	local key = ("%s:%d:%d:%d"):format(tostring(left), d.dps, d.best, d.floor)
	if key == y.sent then return end
	y.sent = key
	Net:Get(Net.Names.YardInfo):FireClient(player, d)
end

local WINDOW = 5 -- seconds the damage is averaged over
local function watch(player: Player, y: State)
	while yards[player] == y and services.RunManager:GetRunState(player) == y.run do
		local now = os.clock()
		if now - y.lastHit > 3 then
			table.clear(y.hits) -- the next blow starts a new count; the last one stays to be read
		else
			while y.hits[1] and now - y.hits[1].t > WINDOW do table.remove(y.hits, 1) end
			local sum = 0
			for _, h in y.hits do sum += h.n end
			local span = y.hits[1] and math.max(1, now - y.hits[1].t) or 1
			y.dps = sum / span
			if span >= WINDOW * 0.8 then y.best = math.max(y.best, y.dps) end
		end
		tell(player, y)
		if y.run.YardEnds and now >= y.run.YardEnds then
			y.run.YardTimeUp = true
			services.RunManager:EndRun(player, "practice")
			return
		end
		task.wait(0.5)
	end
end

-- the hero is in the hall and its gates are shut (RoomController). Returns more
-- than none, so the room isn't taken for an empty one.
function Yard:Enter(player: Player, room, floor: number): number
	local rs = services.RunManager:GetRunState(player)
	if not rs then return 1 end
	room.goalHolds = true -- it is never won
	local y: State = {
		run = rs, room = room, floor = floor, runId = services.RunManager:RunId(player),
		hits = {}, lastHit = -math.huge, dps = 0, best = 0, dummies = {}, calls = 0, sent = "",
	}
	yards[player] = y
	local foot = room.center + Vector3.new(0, YardRules.FOOT, 0)
	for i = 1, YardRules.DUMMIES do
		local x = (i - (YardRules.DUMMIES + 1) / 2) * 9
		local at = foot + Vector3.new(x, 0, -math.abs(x) * 0.15)
		table.insert(y.dummies, buildDummy(y, CFrame.lookAt(at, at + Vector3.zAxis)))
	end
	task.spawn(watch, player, y)
	return 1
end

-- a blow that would have killed: here one just gets up again
function Yard:Fell(player: Player, hum: Humanoid)
	hum.Health = hum.MaxHealth
	services.CombatService.Evade(player, 2)
	Net:Get(Net.Names.Notify):FireClient(player, { text = "That one would have killed you. In the yard you get up again.", rarity = "Rare" })
end

function Yard:HandleAction(player: Player, what: any)
	local y = yards[player]
	local rs = services.RunManager:GetRunState(player)
	if not y or not rs or not rs.Practice or y.run ~= rs or not rs.Alive then return end
	if what == "leave" then
		services.RunManager:EndRun(player, "practice")
	elseif what == "foes" then
		callFoes(player, y)
	elseif what == "deeper" then
		local d = nextDepth(player, y.floor)
		if not d or os.clock() < (rs.YardMoves or 0) then return end
		rs.YardMoves = os.clock() + 5
		rs.Practice = d
		services.RoomController:Stop(player)
		services.RunManager:AdvanceFloor(player)
	end
end

-- the run is over (RunManager:EndRun)
function Yard:Over(player: Player, rs)
	yards[player] = nil
	Net:Get(Net.Names.YardInfo):FireClient(player, { on = false, timeUp = rs.YardTimeUp == true, hero = rs.ClassId,
		tried = rs.YardEnds ~= nil, castle = services.SanctuaryService.homeBand(services.DataService:Get(player)) < 1 })
end

function Yard:Init(s)
	services = s
	game:GetService("Players").PlayerRemoving:Connect(function(player) yards[player] = nil end)
end

-- where the hero stands on the way in: before the dummies
function Yard.spot(floorData): CFrame
	local room = floorData.rooms[floorData.exitRoomId]
	local at = room.center + Vector3.new(0, YardRules.FOOT + 4, 11)
	services.FloorGenerator.clearRocks(floorData.model, at, 8)
	return CFrame.lookAt(at, at - Vector3.zAxis)
end

return Yard
