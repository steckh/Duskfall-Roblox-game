--!strict
-- RoomGoals
-- Some fight rooms ask for something other than "kill everyone":
--   lamp   a lantern stands in the middle; keep the foes off it for a while
--   nests  three nests keep sending weak foes until they are smashed
--   thief  a harmless thief with a sack of gold; catch it before it slips away
--   quiet  the foes are asleep; the first blow on a sleeper lands harder
-- RoomController asks Start for a goal's foes where it would spawn its own, and
-- keeps the room shut while room.goalHolds is set. One small loop per goal does
-- the rest. Whatever happens in it, it ends in finish(), which lets the room go.

local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Util = require(ReplicatedStorage.Shared.Util)
local Net = require(ReplicatedStorage.Shared.Net)
local Enemies = require(ReplicatedStorage.Shared.Enemies)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local RNG = require(ReplicatedStorage.Shared.RNG)
local Signal = require(ReplicatedStorage.Shared.Signal)
local Theme = require(ReplicatedStorage.Shared.Theme)
local ServerEvents = require(script.Parent.ServerEvents)

local RoomGoals = {}
local services

-- fired in place of ServerEvents.EnemyDied for a foe that crawled out of a nest:
-- it pays nothing and counts for nothing but its room (EnemyService)
RoomGoals.BroodDied = Signal.new()

-- every number there is to tune. Times are in seconds of play: they stand still
-- while a boon is picked or nobody is on their feet. Gold is before a hero's own
-- bonuses; "a room's worth" is what an ordinary room pays on that floor.
RoomGoals.TUNE = {
	FromFloor = 3,
	Chance = 0.25,   -- for each ordinary fight room
	MostPerFloor = 2,
	lamp = {
		Time = 40,
		Health = 100, Blow = 6, EliteBlow = 9, -- about 17 blows put it out, on any floor
		Foes = 1.25,        -- x an ordinary room's foes: they come a few at a time
		Waves = 4, WaveEvery = 9,
		EarlyWave = 2,      -- the next wave comes this soon once nobody is left
		ForLamp = 0.45,     -- share of the melee foes that go for the lamp
		Gold = 20, GoldPerFloor = 5,
		Hard = 75,
	},
	nests = {
		Count = 3,
		Health = 60,        -- before the floor, the party and the pacts (a skeleton has 45)
		Every = 5,          -- one nest sends a foe this often
		Alive = 5, AlivePerFriend = 1, -- of its foes at once, in the whole room
		-- which foe from which floor, and how many in all (x an ordinary room's foes)
		Brood = { { 1, "Slimelet", 2 }, { 6, "Bat", 1.4 }, { 12, "Spider", 0.9 } } :: { { any } },
		Pay = 1,            -- x a room's worth of XP and gold, a third for each nest
		Hard = 120,
	},
	thief = {
		Time = 25,
		Health = 55,        -- before the floor and the party
		Run = 24, Burst = 2.6, -- heroes fight at 20 to 27 studs a second...
		Rest = 1.3,         -- ...so it has to stop and gloat for the slow ones
		Tire = 0.95,        -- x its speed after every burst
		Stumble = 0.7, StumbleEvery = 2, -- a hit trips it
		Reach = 5.5,        -- a hero this close has it by the collar
		Wary = 48,          -- it doesn't bother running from anyone farther off
		Gold = 40, GoldPerFloor = 8,
		XPCaught = 0.6, XPLost = 0.3, -- x a room's worth
		Hard = 45,
	},
	quiet = {
		Apart = 28,         -- sleepers lie at least this far from the door used
		WakeAt = 12, WakeAfter = 0.9, -- this near for this long wakes one: time for a first blow
		Noise = 15, NoiseChance = 0.5, -- who else hears a waking or a blow
		FirstHit = 2,       -- x damage
		Hard = 120,         -- then everyone wakes
	},
}
local TUNE = RoomGoals.TUNE

local STEP = 0.2 -- seconds between two looks at a goal
local FOOT = 1.5 -- a room's floor lies this far above its centre

-- the goals in play, one loop each
local live: { [any]: boolean } = {}
-- id -> { holds, begin, won, lost, start(g), step(g, dt, stand), view(g), tidy(g, success), pause(g)? }
local GOALS: { [string]: any } = {}
local IDS = { "lamp", "nests", "thief", "quiet" }

-- ===== who is there =====

-- the heroes on the goal's floor (a run id outlives its run, so the floor decides)
local function heroes(g): { Player }
	local out = {}
	for _, p in services.RunManager:MembersOf(g.runId) do
		local rs = services.RunManager:GetRunState(p)
		if rs and rs.Floor_ == g.floorData then table.insert(out, p) end
	end
	return out
end

-- the bodies of those on their feet
local function standing(g): { BasePart }
	local out = {}
	for _, p in heroes(g) do
		local rs = services.RunManager:GetRunState(p)
		local root, hum = Util.getRoot(p.Character), Util.getHumanoid(p.Character)
		if root and hum and hum.Health > 0 and not rs.Downed then table.insert(out, root) end
	end
	return out
end

local function nearest(at: Vector3, stand: { BasePart }): number
	local best = math.huge
	for _, root in stand do best = math.min(best, Util.flatDistance(at, root.Position)) end
	return best
end

local function say(g, text: string, rarity: string)
	for _, p in heroes(g) do Net:Get(Net.Names.Notify):FireClient(p, { text = text, rarity = rarity }) end
end

-- ===== the panel (Client/GoalPanel) =====

-- tell the heroes what their panel shows, when it changed
local function show(g, view: { [string]: any })
	view.id = g.id
	local key = ("%s/%s/%s/%s"):format(tostring(view.left), tostring(view.done), tostring(view.of), tostring(view.frac))
	local folk = heroes(g)
	for _, p in folk do
		if g.told[p] ~= key then
			g.told[p] = key
			Net:Get(Net.Names.RoomGoal):FireClient(p, view)
		end
	end
	for p in g.told do
		if not table.find(folk, p) then -- left the run
			g.told[p] = nil
			if p.Parent then Net:Get(Net.Names.RoomGoal):FireClient(p, { over = true, id = g.id }) end
		end
	end
end

local function hide(g)
	for p in g.told do
		if p.Parent then Net:Get(Net.Names.RoomGoal):FireClient(p, { over = true, id = g.id }) end
	end
	table.clear(g.told)
end

-- ===== pay =====

-- what an ordinary room of this floor pays: XP, gold
local function roomWorth(floor: number): (number, number)
	local pool = Enemies.poolForFloor(floor)
	local xp, gold = 0, 0
	for _, id in pool do
		xp += Enemies[id].XP
		gold += Enemies[id].Gold
	end
	local fewest, most = GameConfig.RoomFoes(floor)
	local foes = (fewest + most) / 2 * GameConfig.RoomRewardScale(floor) * (1 + (floor - 1) * GameConfig.RewardFloorGrowth)
	return xp / #pool * foes, gold / #pool * foes * GameConfig.GoldScale
end

-- to every hero in full, like a foe's (no DropService:SpawnDrops: it can throw in a health orb)
local function pay(g, at: Vector3, xp: number, gold: number, orbs: number?)
	local n = orbs or 1
	if gold > 0 then
		for _ = 1, n do services.DropService:_spawnOrb("gold", at, g.runId, gold / n, true) end
	end
	if xp > 0 then
		for _, p in heroes(g) do
			local rs = services.RunManager:GetRunState(p)
			services.RunManager:_awardXP(p, rs, math.floor(xp * rs.Modifiers.XPMult))
		end
	end
end

-- ===== foes =====

local function spawnFoe(g, enemyId: string, at: Vector3, opts: any?): Model?
	local e = services.EnemyService:Spawn(enemyId, at, g.floor, g.runId, opts)
	if not e then return nil end
	e:SetAttribute("RoomId", g.room.id)
	g.room.enemyCount += 1
	return e
end

local function roomFoes(g): { Model }
	local out = {}
	for _, foe in CollectionService:GetTagged("Enemy") do
		if foe:GetAttribute("RunOwnerUserId") == g.runId and foe:GetAttribute("RoomId") == g.room.id then
			table.insert(out, foe :: Model)
		end
	end
	return out
end

-- the room's spawn points at least `apart` from every hero, or else the farthest one
local function pointsAwayFrom(g, stand: { BasePart }, apart: number): { Vector3 }
	local out = {}
	local far, farD = g.room.center + Vector3.new(0, 4, 0), -1
	for _, at in g.room.spawnPoints do
		local d = nearest(at, stand)
		if d >= apart then table.insert(out, at) end
		if d > farD then far, farD = at, d end
	end
	if #out == 0 then table.insert(out, far) end
	return out
end

-- it falls apart where it stands. Not a kill: no pay, and no affix or split goes off
local function crumble(foe: Model)
	CollectionService:RemoveTag(foe, "Enemy") -- nothing can hit it any more
	foe:SetAttribute("StunnedUntil", os.clock() + 60) -- (its AI drops the blow it was winding up)
	foe:SetAttribute("Dead", true) -- the client plays the collapse
	local body = foe.PrimaryPart
	if body then
		body.Anchored = true
		body.CanCollide = false
		body.CanQuery = false
	end
	task.delay(0.8, function() foe:Destroy() end)
end

-- ===== the end of a goal =====

-- `success` nil means the floor went away under it: only clean up
local function finish(g, success: boolean?)
	if g.over then return end
	-- (a run that ends takes its foes along: nobody broke or caught anything then)
	if #heroes(g) == 0 then success = nil end
	g.over = true
	live[g] = nil
	local kind = GOALS[g.id]
	local ok, err = pcall(kind.tidy, g, success)
	if not ok then warn("[RoomGoals] tidy " .. g.id .. ": " .. tostring(err)) end
	hide(g)
	g.room.goalHolds = false
	if success == nil then return end
	local folk = heroes(g)
	say(g, success and kind.won or kind.lost, success and "Epic" or "Uncommon")
	for _, p in folk do ServerEvents.RoomGoalDone:Fire(p, g.id, success) end
	if folk[1] then services.RoomController:GoalOver(folk[1], g.room) end
end

local function run(g)
	local kind = GOALS[g.id]
	local last = os.clock()
	while not g.over do
		task.wait(STEP)
		if g.over then return end
		local now = os.clock()
		local dt = math.min(now - last, 1)
		last = now
		if #heroes(g) == 0 or not g.floorData.model.Parent then
			finish(g, nil)
			return
		end
		-- the last sleeper died, or RoomController ended a fight whose foes had vanished
		if g.room.cleared then
			finish(g, g.id ~= "thief")
			return
		end
		-- the clocks stop with the foes while a boon is picked, and while nobody stands
		local stand = standing(g)
		g.paused = #stand == 0 or services.EnemyService:IsOwnerFrozen(g.runId)
		if g.paused then
			if kind.pause then kind.pause(g) end
		else
			g.hard -= dt
			if g.hard <= 0 then
				finish(g, g.id == "lamp") -- (still lit, so that one is won)
				return
			end
			kind.step(g, dt, stand)
		end
		if not g.over then show(g, kind.view(g)) end
	end
end

-- ===== parts =====

local function part(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Parent = parent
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

-- a drawn model from Assets, standing on `foot`, `tall` studs high (nil if it is missing)
local function drawn(parent: Instance, folder: string, name: string, foot: CFrame, tall: number): MeshPart?
	local assets = game:GetService("ReplicatedStorage"):FindFirstChild("Assets")
	local shelf = assets and assets:FindFirstChild(folder)
	local tpl = shelf and shelf:FindFirstChild(name)
	local mesh = tpl and (if tpl:IsA("MeshPart") then tpl else tpl:FindFirstChildWhichIsA("MeshPart", true))
	if not mesh then return nil end
	local m = mesh:Clone()
	m.Name = name
	m.Size *= tall / m.Size.Y
	m.CFrame = foot * CFrame.new(0, m.Size.Y / 2, 0)
	m.Anchored, m.CanCollide, m.CanQuery, m.CanTouch = true, false, false, false
	m.Parent = parent
	return m
end

-- a word over a foe's head
local function caption(body: BasePart, text: string, color: Color3): BillboardGui
	local bb = Instance.new("BillboardGui")
	bb.Name = "GoalCaption"
	bb.Size = UDim2.fromOffset(80, 28)
	bb.StudsOffset = Vector3.new(0, body.Size.Y / 2 + 1.6, 0)
	bb.MaxDistance = 90
	bb.LightInfluence = 0
	local label = Instance.new("TextLabel")
	label.Name = "Word"
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.GothamBold
	label.TextSize = 20
	label.Text = text
	label.TextColor3 = color
	label.TextStrokeTransparency = 0.3
	label.Parent = bb
	bb.Parent = body
	return bb
end

local IRON = Color3.fromRGB(44, 40, 38)
local WOOD = Color3.fromRGB(78, 64, 52)
local ROCK = Color3.fromRGB(54, 48, 46)

-- ===== keep the lamp lit =====
-- Foes come in waves; some go for the lamp and some for the heroes. The lamp
-- isn't a foe and no hero can hurt it: only a foe beside it can (StrikeLamp).

local function buildLamp(g)
	local model = Instance.new("Model")
	model.Name = "GoalLamp"
	local foot = CFrame.new(g.room.center + Vector3.new(0, FOOT, 0))
	-- heroes and foes walk through it, so nobody is stuck on it or shielded by it
	local bowl = drawn(model, "Props", "GoalLamp", foot, 7.5)
	if not bowl then
		part(model, "Base", Vector3.new(3, 0.8, 3), foot * CFrame.new(0, 0.4, 0), ROCK, Enum.Material.Slate)
		part(model, "Post", Vector3.new(0.7, 6, 0.7), foot * CFrame.new(0, 3.6, 0), WOOD, Enum.Material.Wood)
		part(model, "Tray", Vector3.new(2, 0.3, 2), foot * CFrame.new(0, 6.7, 0), IRON, Enum.Material.Metal)
	end
	local flame = part(model, "Flame", Vector3.new(1.2, 1.6, 1.2), foot * CFrame.new(0, bowl and 6.2 or 7.7, 0), Theme.Ember.FlameHot, Enum.Material.Neon)
	if bowl then flame.Transparency = 1 end -- the model has a flame of its own
	local fire = Instance.new("Fire")
	fire.Heat = 10
	fire.Size = 7
	fire.Color = Color3.fromRGB(255, 165, 55)
	fire.SecondaryColor = Color3.fromRGB(255, 70, 15)
	fire.Parent = flame
	g.flame, g.fire, g.bowl = flame, fire, bowl
	g.light = light(flame, Theme.Ember.Light, 2.6, 34)
	model.Parent = g.floorData.model -- and it goes with the floor
end

local function lampWave(g)
	g.wave += 1
	g.nextWave = TUNE.lamp.WaveEvery
	local pool = Enemies.poolForFloor(g.floor)
	local spots = pointsAwayFrom(g, standing(g), 14)
	for _ = 1, g.waves[g.wave] do
		-- all dice are thrown every time, so a daily's foes are the same for everyone
		local enemyId = g.rng:Pick(pool)
		local at = g.rng:Pick(spots) + Vector3.new(g.rng:Int(-4, 4), 0, g.rng:Int(-4, 4))
		local forLamp = g.rng:Chance(TUNE.lamp.ForLamp) and not Enemies[enemyId].Ranged
		if g.wave > 1 then
			services.EnemyService:EffectNear({ name = "Summon", cframe = CFrame.new(at.X, g.room.center.Y + FOOT, at.Z), color = Enemies[enemyId].Color })
		end
		spawnFoe(g, enemyId, at, { rng = g.rng, goal = forLamp and "lamp" or nil })
	end
end

GOALS.lamp = {
	holds = true,
	begin = "Keep the lamp lit: don't let the foes put it out.",
	won = "The lamp still burns. The dark draws back.",
	lost = "The lamp is out. Finish off the foes.",
	start = function(g)
		local T = TUNE.lamp
		g.left = T.Time
		g.hard = T.Hard
		g.health = T.Health
		g.wave = 0
		-- share the room's foes out over the waves, the odd ones first
		local count = math.clamp(math.round(g.rng:Int(GameConfig.RoomFoes(g.floor)) * T.Foes), T.Waves, 16)
		g.waves = {}
		for i = 1, T.Waves do
			g.waves[i] = math.floor(count / T.Waves) + (i <= count % T.Waves and 1 or 0)
		end
		buildLamp(g)
		lampWave(g)
	end,
	step = function(g, dt: number)
		g.left -= dt
		if g.left <= 0 then
			finish(g, true)
			return
		end
		local clear = g.room.enemyCount <= 0
		if g.wave >= #g.waves then
			if clear then finish(g, true) end -- nobody left to keep it from
			return
		end
		g.nextWave -= dt
		if clear then g.nextWave = math.min(g.nextWave, TUNE.lamp.EarlyWave) end
		if g.nextWave <= 0 then lampWave(g) end
	end,
	view = function(g)
		return { left = math.max(0, math.ceil(g.left)), frac = math.clamp(math.ceil(g.health / TUNE.lamp.Health * 100) / 100, 0, 1) }
	end,
	tidy = function(g, success: boolean?)
		if success == nil then return end
		for _, foe in roomFoes(g) do
			if not success then
				foe:SetAttribute("Goal", nil) -- on to the heroes
			else
				local hum = foe:FindFirstChildOfClass("Humanoid")
				if hum and hum.Health > 0 then crumble(foe) end
			end
		end
		if success then
			g.room.enemyCount = 0
			pay(g, g.room.center + Vector3.new(0, FOOT, 0), 0, TUNE.lamp.Gold + TUNE.lamp.GoldPerFloor * g.floor, 2)
			-- one that was being summoned as the time ran out comes too late
			task.delay(1.2, function()
				if #heroes(g) == 0 then return end
				for _, foe in roomFoes(g) do crumble(foe) end
			end)
		else
			g.light.Enabled = false
			g.flame.Material = Enum.Material.Slate
			g.flame.Color = IRON
			g.fire.Enabled = false
			local skin = g.bowl and g.bowl:FindFirstChildOfClass("SurfaceAppearance")
			if skin then skin.Color = Color3.fromRGB(96, 96, 106) end -- its carved flame goes dark too
		end
	end,
}

local function lampGoal(foe: Model): any
	local runId, roomId = foe:GetAttribute("RunOwnerUserId"), foe:GetAttribute("RoomId")
	for g in live do
		if g.id == "lamp" and g.runId == runId and g.room.id == roomId then return g end
	end
	return nil
end

-- what a foe that is after the lamp walks to; nil once there is nothing to put out
function RoomGoals:LampFor(foe: Model): BasePart?
	local g = lampGoal(foe)
	return g and g.flame or nil
end

-- a foe's blow lands on the lamp
function RoomGoals:StrikeLamp(foe: Model)
	local g = lampGoal(foe)
	if not g or g.paused then return end
	g.health -= foe:GetAttribute("Elite") and TUNE.lamp.EliteBlow or TUNE.lamp.Blow
	services.EnemyService:EffectNear({ name = "SlamImpact", cframe = CFrame.new(g.room.center + Vector3.new(0, FOOT, 0)), radius = 4 })
	if g.health <= 0 then
		finish(g, false)
	else
		-- it burns lower as it takes blows
		g.light.Brightness = 0.8 + 1.8 * g.health / TUNE.lamp.Health
		g.fire.Size = 2.5 + 4.5 * g.health / TUNE.lamp.Health
	end
end

-- ===== break the nests =====
-- A nest is hittable like any foe (tag "Enemy", a Humanoid, a HitRadius), but it
-- is a thing: attribute Prop keeps on-kill effects off it, and it never fires
-- ServerEvents.EnemyDied, so it isn't a kill, a codex entry or a gear roll.

-- the parts of the room where a nest fits, off the paths between the doors
local function nestSpots(g, n: number): { Vector3 }
	local room = g.room
	local foot = room.center + Vector3.new(0, FOOT, 0)
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	local skip: { Instance } = { workspace.Enemies }
	for _, p in Players:GetPlayers() do
		if p.Character then table.insert(skip, p.Character) end
	end
	params.FilterDescendantsInstances = skip
	local clear, tight = {}, {}
	-- the odd points of the ring lie toward the corners, the even ones before the doors
	for _, i in g.rng:Shuffle({ 1, 3, 5, 7 }) do
		local out = room.spawnPoints[i]
		if not out then continue end
		local way = (out - room.center) * Vector3.new(1, 0, 1)
		local found: Vector3? = nil
		for _, k in { 0.8, 0.65, 0.95, 0.5 } do
			local at = foot + way * k
			if #workspace:GetPartBoundsInBox(CFrame.new(at + Vector3.new(0, 4.5, 0)), Vector3.new(8, 5, 8), params) == 0 then
				found = at
				break
			end
		end
		if found then table.insert(clear, found) else table.insert(tight, foot + way * 0.65) end
	end
	for _, at in tight do table.insert(clear, at) end
	return { table.unpack(clear, 1, math.min(n, #clear)) }
end

local GLOW = Color3.fromRGB(150, 220, 90)

local function buildNest(g, at: Vector3, health: number): (Model, Humanoid)
	local model = Instance.new("Model")
	model.Name = "Nest"
	local foot = CFrame.new(at) * CFrame.Angles(0, math.random() * math.pi * 2, 0)
	local body = part(model, "HumanoidRootPart", Vector3.new(5, 3.6, 5), foot * CFrame.new(0, 1.7, 0), ROCK, Enum.Material.Slate)
	local glowing: BasePart = body
	if drawn(model, "Props", "Nest", foot, 3.4) then
		body.Transparency = 1
	else
		part(model, "Heap", Vector3.new(6.6, 1.6, 6), foot * CFrame.new(0, 0.7, 0) * CFrame.Angles(0, 0.7, 0.05), IRON, Enum.Material.Basalt)
		part(model, "Crown", Vector3.new(3.4, 1.4, 3.6), foot * CFrame.new(0.2, 3.9, 0) * CFrame.Angles(0.1, 0.5, 0.08), IRON, Enum.Material.Basalt)
		glowing = part(model, "Maw", Vector3.new(2.4, 0.4, 2.4), foot * CFrame.new(0.2, 4.6, 0) * CFrame.Angles(0.1, 0.5, 0.08), GLOW, Enum.Material.Neon)
		for i = 1, 3 do -- spines
			local turn = CFrame.Angles(0, i * math.pi * 2 / 3, 0)
			part(model, "Spine", Vector3.new(0.6, 4, 0.6), foot * turn * CFrame.new(0, 3.2, -2.6) * CFrame.Angles(math.rad(-24), 0, 0), WOOD, Enum.Material.Wood)
		end
	end
	light(glowing, GLOW, 0.8, 13)
	-- solid to heroes; foes step through it, so none is ever stuck behind one
	body.CanCollide = true
	body.CanQuery = true
	body.CollisionGroup = "LowDecor"
	local hum = Instance.new("Humanoid")
	hum.MaxHealth = health
	hum.Health = health
	hum.WalkSpeed = 0
	hum.AutoRotate = false
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.Viewer
	hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOn
	hum.Parent = model
	model.PrimaryPart = body
	model:SetAttribute("Prop", true)
	model:SetAttribute("IsBoss", false)
	model:SetAttribute("HitRadius", 4.2)
	model:SetAttribute("Floor", g.floor)
	model:SetAttribute("RunOwnerUserId", g.runId)
	model:SetAttribute("RoomId", g.room.id)
	model.Parent = workspace.Enemies
	CollectionService:AddTag(model, "Enemy")
	return model, hum
end

-- a weak foe crawls out, on the side of the room's centre
local function sendBrood(g, at: Vector3): Model?
	local inward = (g.room.center - at) * Vector3.new(1, 0, 1)
	inward = inward.Magnitude > 1 and inward.Unit or Vector3.xAxis
	local spot = at + inward * 5 + Vector3.new(0, 2, 0)
	local e = spawnFoe(g, g.brood, spot, { noElite = true })
	if not e then return nil end
	e:SetAttribute("Brood", true)
	e:SetAttribute("XPValue", 0)
	e:SetAttribute("GoldValue", 0)
	g.born += 1
	return e
end

local function nestDown(g, nest, smashed: boolean)
	if nest.broken or g.over or #heroes(g) == 0 then return end
	nest.broken = true
	g.broken += 1
	nest.model:SetAttribute("Dead", true)
	if smashed then
		services.EnemyService:EffectNear({ name = "SlamImpact", cframe = CFrame.new(nest.at), radius = 8 })
		local xp, gold = roomWorth(g.floor)
		local share = TUNE.nests.Pay / #g.nests
		pay(g, nest.at, xp * share, gold * share)
	end
	task.delay(0.1, function() nest.model:Destroy() end)
	local hero = heroes(g)[1]
	if hero then services.RoomController:OnEnemyDied(hero, nest.model) end
	if g.broken >= #g.nests then
		finish(g, true)
	elseif smashed then
		say(g, ("Nest broken. %d left."):format(#g.nests - g.broken), "Uncommon")
	end
end

GOALS.nests = {
	holds = true,
	begin = "Break the nests: foes keep coming until all three are smashed.",
	won = "The nests are broken.",
	lost = "The nests wither. Finish off the foes.",
	start = function(g)
		local T = TUNE.nests
		g.hard = T.Hard
		g.broken = 0
		g.born = 0
		g.nests = {}
		local fewest, most = GameConfig.RoomFoes(g.floor)
		local times = 1
		for _, b in T.Brood do
			if g.floor >= b[1] then g.brood, times = b[2], b[3] end
		end
		g.most = math.round((fewest + most) / 2 * times)
		local spots = nestSpots(g, T.Count)
		-- the first foe tells what floor, party and pacts do to health here
		local first = sendBrood(g, spots[1])
		local hum = first and first:FindFirstChildOfClass("Humanoid")
		local scale = hum and hum.MaxHealth / Enemies[g.brood].MaxHealth or GameConfig.GetFloorDifficulty(g.floor)
		for i, at in spots do
			if i > 1 then sendBrood(g, at) end
			local model, body = buildNest(g, at, T.Health * scale)
			local nest = { model = model, hum = body, at = at, broken = false, wait = T.Every * (0.6 + 0.3 * i) }
			g.nests[i] = nest
			g.room.enemyCount += 1
			body.Died:Once(function() nestDown(g, nest, true) end)
		end
	end,
	step = function(g, dt: number)
		local T = TUNE.nests
		local alive = g.room.enemyCount - (#g.nests - g.broken)
		local cap = T.Alive + T.AlivePerFriend * (#heroes(g) - 1)
		for _, nest in g.nests do
			if nest.broken then continue end
			if not nest.model.Parent or nest.hum.Health <= 0 then
				nestDown(g, nest, nest.model.Parent ~= nil)
				if g.over then return end
				continue
			end
			nest.wait -= dt
			if nest.wait <= 0 and alive < cap and g.born < g.most then
				nest.wait = T.Every
				if sendBrood(g, nest.at) then alive += 1 end
			end
		end
	end,
	view = function(g)
		return { done = g.broken, of = #g.nests }
	end,
	tidy = function(g)
		for _, nest in g.nests or {} do
			if nest.broken then continue end
			nest.broken = true
			nest.model:Destroy()
			g.room.enemyCount = math.max(0, g.room.enemyCount - 1)
		end
	end,
}

-- ===== catch the thief =====
-- It wears the Imp's model: small, hunched and mean, the nearest thing here to a
-- goblin, and its walking gait (EnemyId "Thief" has none of its own) keeps the
-- wings folded. It never hits back. A hero who gets close, or who beats its
-- health down, has caught it.

local SACK = Color3.fromRGB(120, 92, 60)

local function buildThief(g, at: Vector3)
	local T = TUNE.thief
	local size = (Enemies.Imp :: any).Size
	local friends = math.max(0, #heroes(g) - 1)
	local model = services.EnemyService.BuildRig({
		Id = "Thief", Name = "Sack Thief", Visual = "Imp", Size = size,
		Color = Color3.fromRGB(130, 150, 80), MoveSpeed = T.Run,
	}, T.Health * GameConfig.GetFloorDifficulty(g.floor) * (1 + GameConfig.PartyHealthPerHero * friends)) :: Model
	local body = model.PrimaryPart :: BasePart
	-- the sack rides on the drawn body, so it sways with the steps
	local back = (model:FindFirstChild("VisualRoot", true) or body) :: BasePart
	local function carry(name: string, shape: Enum.PartType, s: Vector3, cf: CFrame, color: Color3, material: Enum.Material): Part
		local p = part(model, name, s, body.CFrame * cf, color, material)
		p.Shape = shape
		p.Anchored = false
		p.Massless = true
		local w = Instance.new("WeldConstraint")
		w.Part0 = back
		w.Part1 = p
		w.Parent = p
		return p
	end
	local sack: BasePart
	local bag = drawn(model, "Props", "LootSack", body.CFrame * CFrame.new(0, -0.9, size.Z / 2 + 0.6), 3)
	if bag then
		bag.Anchored = false
		bag.Massless = true
		local w = Instance.new("WeldConstraint")
		w.Part0 = back
		w.Part1 = bag
		w.Parent = bag
		sack = bag
	else
		sack = carry("Sack", Enum.PartType.Ball, Vector3.new(3, 3, 3), CFrame.new(0, 0.5, size.Z / 2 + 0.7), SACK, Enum.Material.Fabric)
		carry("Knot", Enum.PartType.Block, Vector3.new(0.8, 0.9, 0.8), CFrame.new(0, 2.2, size.Z / 2 + 0.5), WOOD, Enum.Material.Fabric)
		carry("Coin", Enum.PartType.Ball, Vector3.new(0.8, 0.8, 0.8), CFrame.new(0.5, 2.0, size.Z / 2 + 1), Color3.fromRGB(255, 205, 90), Enum.Material.Neon)
	end
	light(sack, Color3.fromRGB(255, 205, 90), 2, 16)
	g.gloat = caption(body, "Ha ha!", Color3.fromRGB(255, 215, 120))
	g.gloat.Enabled = false
	model:SetAttribute("EnemyId", "Thief")
	model:SetAttribute("Tint", SACK)
	model:SetAttribute("Prop", true)
	model:SetAttribute("IsBoss", false)
	model:SetAttribute("Floor", g.floor)
	model:SetAttribute("RunOwnerUserId", g.runId)
	model:SetAttribute("RoomId", g.room.id)
	model:PivotTo(CFrame.new(at + Vector3.new(0, size.Y, 0)))
	model.Parent = workspace.Enemies
	if body:CanSetNetworkOwnership() then body:SetNetworkOwner(nil) end
	CollectionService:AddTag(model, "Enemy")
	g.model = model
	g.body = body
	g.hum = model:FindFirstChildOfClass("Humanoid")
end

-- somewhere to run: inside the room, in the open, and away from the heroes
local function fleeSpot(g, stand: { BasePart }): Vector3
	local room, here = g.room, g.body.Position
	local best, bestScore = here, -math.huge
	local turn = math.random() * math.pi * 2
	for i = 1, 10 do
		local a = turn + i * math.pi / 5
		local to = Vector3.new(
			math.clamp(here.X + math.cos(a) * 26, room.triggerMin.X + 5, room.triggerMax.X - 5), here.Y,
			math.clamp(here.Z + math.sin(a) * 26, room.triggerMin.Z + 5, room.triggerMax.Z - 5))
		local way = to - here
		if way.Magnitude < 8 then continue end
		-- how close the run passes the nearest hero, and how far from them it ends
		local score = math.huge
		for _, root in stand do
			local rel = Vector3.new(root.Position.X - here.X, 0, root.Position.Z - here.Z)
			local along = math.clamp(rel:Dot(way.Unit), 0, way.Magnitude)
			score = math.min(score, (rel - way.Unit * along).Magnitude * 1.2 + Util.flatDistance(root.Position, to) * 0.5)
		end
		score += way.Magnitude * 0.2
		if score > bestScore and services.EnemyService:HasLineOfSight(here, to) then best, bestScore = to, score end
	end
	return best
end

local function thiefRests(g, seconds: number)
	g.running = false
	g.phase = seconds
	g.fleeTo = nil
	g.hum.WalkSpeed = 0
	g.hum:MoveTo(g.body.Position)
	g.gloat.Enabled = true
end

-- a dark hole with a rim of stones opens under it
local function openHole(g)
	local at = Vector3.new(g.body.Position.X, g.room.center.Y + FOOT, g.body.Position.Z)
	local model = Instance.new("Model")
	model.Name = "ThiefHole"
	local pit = part(model, "Pit", Vector3.new(0.3, 7, 7), CFrame.new(at) * CFrame.Angles(0, 0, math.rad(90)), Color3.new(0, 0, 0), Enum.Material.SmoothPlastic)
	pit.Shape = Enum.PartType.Cylinder
	for i = 1, 6 do
		local a = i * math.pi / 3
		part(model, "Rim", Vector3.new(2.6, 0.9, 1.3), CFrame.new(at) * CFrame.Angles(0, a, 0) * CFrame.new(0, 0.1, 3.6) * CFrame.Angles(0.2, 0, 0.1 * (i % 3)), ROCK, Enum.Material.Slate)
	end
	model.Parent = g.floorData.model
	Debris:AddItem(model, 5)
end

GOALS.thief = {
	holds = true,
	begin = "Catch the thief: get close to it, or bring it down.",
	won = "Caught! The sack is yours.",
	lost = "The thief slipped away.",
	start = function(g)
		local T = TUNE.thief
		g.left = T.Time
		g.hard = T.Hard
		g.speed = T.Run
		g.running = false -- it lets them come a little closer first
		g.phase = 0.5
		g.stumbleAt = 0
		local stand = standing(g)
		local at, far = g.room.spawnPoints[1] or g.room.center + Vector3.new(0, 4, 0), -1
		for _, spot in g.room.spawnPoints do
			local d = nearest(spot, stand)
			if d < math.huge and d > far then at, far = spot, d end
		end
		buildThief(g, at)
		g.lastHealth = g.hum.Health
		g.room.enemyCount += 1
		g.hum.Died:Once(function() finish(g, true) end)
	end,
	step = function(g, dt: number, stand: { BasePart })
		local T = TUNE.thief
		if g.sinking then
			g.sinking -= dt
			if g.sinking <= 0 then finish(g, false) end
			return
		end
		local body, hum = g.body :: BasePart, g.hum :: Humanoid
		if hum.Health <= 0 then finish(g, true) return end
		if not g.model.Parent or not body.Parent then finish(g, false) return end
		g.left -= dt
		local near = nearest(body.Position, stand)
		if near <= T.Reach then finish(g, true) return end
		if g.left <= 0 then
			-- too late: down it goes, and nothing can stop it
			g.sinking = 0.7
			g.gloat.Enabled = true
			g.model:SetAttribute("DamageTakenMult", 0)
			openHole(g)
			body.Anchored = true
			TweenService:Create(body, TweenInfo.new(0.65, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { CFrame = body.CFrame - Vector3.new(0, 8, 0) }):Play()
			return
		end
		local now = os.clock()
		if hum.Health < g.lastHealth and now >= g.stumbleAt then
			g.stumbleAt = now + T.StumbleEvery
			thiefRests(g, math.max(T.Stumble, g.running and 0 or g.phase))
		end
		g.lastHealth = hum.Health
		if now < ((g.model:GetAttribute("StunnedUntil") :: number?) or 0) then
			hum.WalkSpeed = 0
			return
		end
		if not g.running then
			g.phase -= dt
			if g.phase > 0 or near > T.Wary then return end
			g.running = true
			g.phase = T.Burst
			g.gloat.Enabled = false
			g.movedFrom, g.movedAt = body.Position, now
		end
		g.phase -= dt
		if g.phase <= 0 then
			g.speed *= T.Tire
			thiefRests(g, T.Rest)
			return
		end
		hum.WalkSpeed = g.speed * (1 - ((g.model:GetAttribute("Slowed") :: number?) or 0))
		-- caught on a rock: hop, and try another way
		if not g.movedAt or Util.flatDistance(body.Position, g.movedFrom) > 2 then
			g.movedFrom, g.movedAt = body.Position, now
		elseif now - g.movedAt > 0.6 then
			g.movedAt = now
			g.fleeTo = nil
			hum.Jump = true
		end
		if not g.fleeTo or now >= g.fleeAt or Util.flatDistance(body.Position, g.fleeTo) < 4 then
			g.fleeTo = fleeSpot(g, stand)
			g.fleeAt = now + 0.6
			hum:MoveTo(g.fleeTo)
		end
	end,
	pause = function(g)
		if not g.sinking and g.model.Parent then g.hum.WalkSpeed = 0 end
	end,
	view = function(g)
		return { left = math.max(0, math.ceil(g.left)) }
	end,
	tidy = function(g, success: boolean?)
		g.room.enemyCount = 0
		local model = g.model :: Model?
		if not model then return end
		if success == nil then
			model:Destroy()
			return
		end
		local at = g.body.Position
		local xp = roomWorth(g.floor)
		if success then
			local ground = Vector3.new(at.X, g.room.center.Y + FOOT, at.Z)
			pay(g, ground, xp * TUNE.thief.XPCaught, TUNE.thief.Gold + TUNE.thief.GoldPerFloor * g.floor, 4)
			g.gloat.Enabled = false
			crumble(model)
		else
			pay(g, at, xp * TUNE.thief.XPLost, 0)
			model:Destroy()
		end
	end,
}

-- ===== the quiet room =====
-- The room's ordinary foes, asleep (attribute Goal = "asleep" holds their AI).

local function wake(g, foe: Model, loud: boolean)
	local s = g.sleepers[foe]
	if not s then return end
	g.sleepers[foe] = nil
	s.conn:Disconnect()
	s.caption:Destroy()
	if foe.Parent then
		foe:SetAttribute("DamageTakenMult", s.mult)
		foe:SetAttribute("Goal", nil)
	end
	local body = foe.PrimaryPart
	if not loud or not body then return end
	-- some of the others hear it (and they don't wake more in turn)
	local heard = {}
	for other in g.sleepers do
		local root = other.PrimaryPart
		if root and Util.flatDistance(root.Position, body.Position) <= TUNE.quiet.Noise and math.random() < TUNE.quiet.NoiseChance then
			table.insert(heard, other)
		end
	end
	for _, other in heard do wake(g, other, false) end
end

local function wakeAll(g)
	local all = {}
	for foe in g.sleepers or {} do table.insert(all, foe) end
	for _, foe in all do wake(g, foe, false) end
end

local ASLEEP = Color3.fromRGB(170, 190, 230)
local STIRRING = Color3.fromRGB(255, 190, 90)

GOALS.quiet = {
	holds = false, -- an ordinary fight, once they are up
	begin = "The foes here are asleep. Strike first: it hurts them twice as much.",
	won = "All is quiet again.",
	lost = "They are all awake!",
	start = function(g)
		local T = TUNE.quiet
		g.hard = T.Hard
		g.sleepers = {}
		local pool = Enemies.poolForFloor(g.floor)
		local spots = pointsAwayFrom(g, standing(g), T.Apart)
		for _ = 1, math.min(g.rng:Int(GameConfig.RoomFoes(g.floor)), 14) do
			local enemyId = g.rng:Pick(pool)
			local at = g.rng:Pick(spots) + Vector3.new(g.rng:Int(-5, 5), 0, g.rng:Int(-5, 5))
			local foe = spawnFoe(g, enemyId, at, { rng = g.rng, goal = "asleep" })
			local hum = foe and foe:FindFirstChildOfClass("Humanoid")
			if not foe or not hum then continue end
			local mult = foe:GetAttribute("DamageTakenMult") :: number?
			foe:SetAttribute("DamageTakenMult", (mult or 1) * T.FirstHit)
			local full = hum.Health
			g.sleepers[foe] = {
				mult = mult, near = 0,
				caption = caption(foe.PrimaryPart :: BasePart, "z z z", ASLEEP),
				conn = hum.HealthChanged:Connect(function(h: number)
					if h < full then wake(g, foe, true) end
				end),
			}
		end
	end,
	step = function(g, dt: number, stand: { BasePart })
		local T = TUNE.quiet
		local up = {}
		for foe, s in g.sleepers do
			local body = foe.PrimaryPart
			if not foe.Parent or not body then
				table.insert(up, foe)
				continue
			end
			local close = nearest(body.Position, stand) <= T.WakeAt
			s.near = close and s.near + dt or math.max(0, s.near - dt)
			if s.close ~= close then
				s.close = close
				local word = s.caption:FindFirstChild("Word") :: TextLabel
				word.Text = close and "?" or "z z z"
				word.TextColor3 = close and STIRRING or ASLEEP
			end
			if s.near >= T.WakeAfter then table.insert(up, foe) end
		end
		for _, foe in up do wake(g, foe, true) end
	end,
	view = function(g)
		local n = 0
		for _ in g.sleepers do n += 1 end
		return { done = n, of = g.room.enemyCount }
	end,
	tidy = function(g) wakeAll(g) end,
}

-- ===== for RoomController =====

-- Which rooms of a new floor have a goal: from the run's seed, on dice of their
-- own, so a daily is the same for everyone and nothing else about a seed changes.
function RoomGoals:Assign(player: Player, floorData, floor: number)
	local fights = {}
	for _, room in floorData.rooms do
		room.goal = nil
		room.goalHolds = false
		if (room.roomType == nil or room.roomType == "combat") and not room.isSpawn and not room.isExit and not room.shade then
			table.insert(fights, room)
		end
	end
	if floor < TUNE.FromFloor then return end
	table.sort(fights, function(a, b) return a.id < b.id end)
	local rs = services.RunManager:GetRunState(player)
	local rng = RNG.new((rs and rs.Seed or floorData.origin.X) + floor * 7561 + 40503)
	local goals = rng:Shuffle(IDS)
	local n = 0
	for _, room in rng:Shuffle(fights) do
		if n >= TUNE.MostPerFloor then break end
		if rng:Chance(TUNE.Chance) then
			n += 1
			room.goal = goals[n]
		end
	end
end

-- A sealed room with a goal: bring in its foes and start its clock. Returns how
-- many there are; with none, RoomController falls back to an ordinary fight.
function RoomGoals:Start(player: Player, st, room): number
	local kind = GOALS[room.goal]
	if not kind then return 0 end
	local rs = services.RunManager:GetRunState(player)
	local g: any = {
		id = room.goal, room = room, floorData = st.floorData, floor = st.floor, runId = st.runId,
		rng = RNG.new((rs and rs.Seed or st.floorData.origin.X) + room.id * 911 + st.floor * 17 + 90001),
		hard = 60, over = false, paused = false, told = {},
	}
	room.enemyCount = 0
	live[g] = true
	local ok, err = pcall(kind.start, g)
	if not ok or room.enemyCount <= 0 then
		warn(("[RoomGoals] %s did not start: %s"):format(g.id, tostring(err)))
		g.over = true
		live[g] = nil
		pcall(kind.tidy, g, nil)
		for _, foe in roomFoes(g) do foe:Destroy() end
		room.enemyCount = 0
		room.goal = nil
		return 0
	end
	room.goalHolds = kind.holds
	say(g, kind.begin, "Rare")
	task.spawn(function()
		local fine, why = pcall(function()
			show(g, kind.view(g))
			run(g)
		end)
		if not fine then
			warn(("[RoomGoals] %s: %s"):format(g.id, tostring(why)))
			finish(g, false) -- the room must open whatever went wrong
		end
	end)
	return room.enemyCount
end

-- ===== for tests (server only: no remote reaches these) =====

-- give a fight room nobody has entered this goal
function RoomGoals:Force(room, goalId: string): boolean
	if not GOALS[goalId] or room.entered or room.isSpawn or room.isExit then return false end
	if room.roomType ~= nil and room.roomType ~= "combat" then return false end
	room.goal = goalId
	return true
end

-- the goal a hero's run is on right now
function RoomGoals:Active(player: Player): any
	local runId = services.RunManager:RunId(player)
	for g in live do
		if g.runId == runId then return g end
	end
	return nil
end

function RoomGoals:Init(s)
	services = s
	RoomGoals.BroodDied:Connect(function(foe: Model)
		local hero = services.RunManager:OwnerOf(foe:GetAttribute("RunOwnerUserId"))
		if hero then services.RoomController:OnEnemyDied(hero, foe) end
	end)
end

return RoomGoals
