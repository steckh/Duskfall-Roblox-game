--!strict
-- Lamps
-- The lamps a Lamplighter stands on the floor (ability "Waylight", and the
-- abilities of their paths, Shared/PathAbilities). A lamp belongs to the run:
-- every hero in its light is stronger, every foe in it weaker. Any number of
-- lamps on one spot do the same as one.
--
-- One loop, twice a second, does everything. A lamp goes out when its time is
-- up, when its owner stands a newer one over the limit, or when they die, leave
-- or the floor changes. Its time stands still while a hero alone picks a boon.
--
-- Here a lamp is one invisible part that nothing collides with, tagged
-- "PlantedLamp". Client/LampEffects draws the rest, the light too.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Util = require(ReplicatedStorage.Shared.Util)
local Weapons = require(ReplicatedStorage.Shared.Weapons)

local Lamps = {}
local services

Lamps.TUNE = {
	Radius = 14,        -- studs
	Life = 12,          -- seconds
	LifeAwakened = 18,  -- ...with the ability at its last Soul Tree rank
	Most = 2,           -- standing at once, for one hero
	MostAwakened = 3,
	HeroDamage = 1.12,  -- heroes in the light deal this much more
	HeroGuard = 0.10,   -- and take this much less
	FoeDamage = 0.12,   -- foes in it hit this much weaker
	FoeSlow = 0.15,     -- and walk this much slower
	BossShare = 0.5,    -- a boss feels only this much of either
	MendCap = 0.10,     -- the most a lamp may mend a hero on one floor (LampMend)
}
local TUNE = Lamps.TUNE

local TICK = 0.5
local HOLD = 0.9 -- what the light does lasts this long after a tick, so it never gaps

export type Lamp = { part: Part, at: Vector3, owner: Player, run: any, id: number, floor: any,
	untilT: number, radius: number, great: boolean }
local lamps: { Lamp } = {} -- oldest first

local dimmed: { [Model]: number } = {} -- foes in the light, until when
local mended: { [Player]: { run: any, floor: number, n: number } } = {} -- healed by lamps on this floor

-- ===== planting and putting out =====

local function awakened(run: any): boolean
	return run.AbilityId == "Waylight" and (run.AbilityRank or 0) >= 3
end

function Lamps:PutOut(lamp: Lamp)
	local at = table.find(lamps, lamp)
	if at then table.remove(lamps, at) end
	lamp.part:Destroy()
end

-- the lamps a hero has standing, oldest first (a list of its own: safe to put
-- them out while going through it)
function Lamps:Of(player: Player): { Lamp }
	local out = {}
	for _, l in lamps do
		if l.owner == player then table.insert(out, l) end
	end
	return out
end

function Lamps:ClearFor(player: Player)
	for _, l in Lamps:Of(player) do Lamps:PutOut(l) end
end

-- stand a lamp on the ground under `at`. opts: radius, life (seconds), and great:
-- a Beacon's great light, which doesn't count toward the limit
function Lamps:Plant(player: Player, run: any, at: Vector3, opts: any?): Lamp?
	local floor = run.Floor_
	-- (between two floors there is nothing to stand it on)
	if not run.Alive or not floor or services.RunManager:GetRunState(player) ~= run then return nil end
	local o = opts or {}
	local great = o.great == true
	if not great then
		local mine = {}
		for _, l in Lamps:Of(player) do
			if not l.great then table.insert(mine, l) end
		end
		local most = awakened(run) and TUNE.MostAwakened or TUNE.Most
		for i = 1, #mine - most + 1 do Lamps:PutOut(mine[i]) end
	end

	local ground = workspace:Raycast(at + Vector3.new(0, 2, 0), Vector3.new(0, -30, 0), services.EnemyService:LOSParams())
	local foot = Vector3.new(at.X, ground and ground.Position.Y or at.Y - 3, at.Z)
	local radius = o.radius or TUNE.Radius
	local part = Instance.new("Part")
	part.Name = "Lamp"
	part.Size = Vector3.new(0.2, 0.2, 0.2)
	part.CFrame = CFrame.new(foot)
	part.Transparency = 1
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part:SetAttribute("Radius", radius)
	part:SetAttribute("Great", great)
	part:SetAttribute("Color", Lamps:ColorOf(run))
	CollectionService:AddTag(part, "PlantedLamp")
	part.Parent = workspace:FindFirstChild("Lamps") or workspace

	local lamp: Lamp = {
		part = part, at = foot + Vector3.new(0, 3, 0), -- about where a hero's middle is
		owner = player, run = run, id = services.RunManager:RunId(player), floor = floor,
		untilT = os.clock() + (o.life or (awakened(run) and TUNE.LifeAwakened or TUNE.Life)),
		radius = radius, great = great,
	}
	table.insert(lamps, lamp)
	return lamp
end

-- a lamp burns in the colour of its owner's path
local PLAIN = Color3.fromRGB(255, 190, 96)
local FLAMES: { [string]: Color3 } = {
	LampMend = Color3.fromRGB(255, 222, 150), LampBurn = Color3.fromRGB(255, 128, 56), DarkBonus = Color3.fromRGB(150, 166, 255),
}
function Lamps:ColorOf(run: any): Color3
	for field, color in FLAMES do
		if (run.Modifiers[field] or 0) > 0 then return color end
	end
	return PLAIN
end

-- ===== who stands in the light =====

local function covers(l: Lamp, at: Vector3): boolean
	return Util.flatDistance(l.at, at) <= l.radius and math.abs(l.at.Y - at.Y) < 12
end

-- is this spot in the light of one of the run's lamps?
function Lamps:Lit(runId: number, at: Vector3): boolean
	for _, l in lamps do
		if l.id == runId and covers(l, at) then return true end
	end
	return false
end

local function inLight(foe: Model): boolean
	local t = dimmed[foe]
	return t ~= nil and os.clock() < t
end

-- what a foe's blows are multiplied by (EnemyService asks before each)
function Lamps:Dim(foe: Model): number
	if not inLight(foe) then return 1 end
	return 1 - TUNE.FoeDamage * (foe:GetAttribute("IsBoss") and TUNE.BossShare or 1)
end

-- ...and its walking speed. Not a CombatService.Slow: a foe holds one of those
-- at a time, and this weak one would keep a real one out.
function Lamps:Pace(foe: Model): number
	if not inLight(foe) then return 1 end
	return 1 - TUNE.FoeSlow * (foe:GetAttribute("IsBoss") and TUNE.BossShare or 1)
end

-- ===== the loop =====

local HERO_BUFF = {
	DamageMult = { mult = TUNE.HeroDamage }, AbilityDamageMult = { mult = TUNE.HeroDamage },
	-- (a field of its own: a boon rewrites DamageReductionPct, and could do it while this is on)
	LightGuard = { add = TUNE.HeroGuard },
}

-- a Beacon's lamps mend, but only so much on each floor
local function mend(player: Player, run: any, frac: number, healer: any)
	local hum = Util.getHumanoid(player.Character)
	if not hum or hum.Health <= 0 or hum.Health >= hum.MaxHealth then return end
	local m = mended[player]
	if not m or m.run ~= run or m.floor ~= run.Floor then
		m = { run = run, floor = run.Floor, n = 0 }
		mended[player] = m
	end
	local power = healer.Modifiers.HealPower or 1
	local left = TUNE.MendCap - m.n
	if left <= 0 or power <= 0 then return end
	local before = hum.Health
	services.PathService:Heal(player, math.min(frac, left / power), healer)
	m.n += math.max(0, hum.Health - before) / hum.MaxHealth
end

local function lightHeroes(id: number, list: { Lamp })
	for _, p in services.RunManager:MembersOf(id) do
		local run = services.RunManager:GetRunState(p)
		local root = Util.getRoot(p.Character)
		if not run or not run.Alive or run.Downed or not root then continue end
		local lit, best, healer = false, 0, nil
		for _, l in list do
			if covers(l, root.Position) then
				lit = true
				-- the best mender only: lamps don't add up
				local v = l.run.Modifiers.LampMend or 0
				if v > best then best, healer = v, l.run end
			end
		end
		if lit then services.PathService:Buff(p, "LampLight", HERO_BUFF, HOLD) end
		if healer then mend(p, run, best * TICK, healer) end
	end
end

local function lightFoes(id: number, list: { Lamp }, now: number, burn: boolean)
	local burning: { [Model]: boolean } = {}
	for _, l in list do
		local share = burn and l.run.Modifiers.LampBurn or 0
		for _, e in services.EnemyService:GetEnemiesNear(l.at, l.radius + 4) do
			local root = e.PrimaryPart
			local whose = e:GetAttribute("RunOwnerUserId")
			if not root or not covers(l, root.Position) or (whose ~= nil and whose ~= id) then continue end
			dimmed[e] = now + HOLD
			-- (a sleeping foe of a quiet room is left to sleep)
			if share > 0 and not burning[e] and e:GetAttribute("Goal") ~= "asleep" then
				burning[e] = true
				local d, w = l.run.DerivedStats, Weapons[l.run.WeaponId]
				local power = (d and d.Damage or 6) + (w and w.Damage or 10) * 0.6 -- as Abilities reckons it
				services.CombatService.Dot(e, l.owner, power * share * (l.run.Modifiers.AbilityDamageMult or 1), 1, "burn")
			end
		end
	end
end

local ticks, last = 0, os.clock()
-- one turn of the loop (and for tests)
function Lamps:Step()
	local now = os.clock()
	local dt = math.min(now - last, 2)
	last = now
	ticks += 1
	local byRun: { [number]: { Lamp } } = {}
	for i = #lamps, 1, -1 do
		local l = lamps[i]
		local run = l.run
		if services.RunManager:GetRunState(l.owner) ~= run or not run.Alive or run.Floor_ ~= l.floor then
			Lamps:PutOut(l)
			continue
		end
		if services.EnemyService:IsOwnerFrozen(l.id) then l.untilT += dt end
		if now >= l.untilT then
			Lamps:PutOut(l)
			continue
		end
		-- the client lets it gutter near the end
		if l.untilT - now < 2.5 and not l.part:GetAttribute("Low") then l.part:SetAttribute("Low", true) end
		byRun[l.id] = byRun[l.id] or {}
		table.insert(byRun[l.id], l)
	end
	for foe, t in dimmed do
		if now >= t or not foe.Parent then dimmed[foe] = nil end
	end
	for id, list in byRun do
		lightHeroes(id, list)
		-- (nothing burns while a boon is being picked: foes can't move away)
		lightFoes(id, list, now, ticks % 2 == 0 and not services.EnemyService:IsOwnerFrozen(id))
	end
	-- a Snuffer is at their best where no lamp reaches
	for _, p in Players:GetPlayers() do
		local run = services.RunManager:GetRunState(p)
		local bonus = run and run.Alive and not run.Downed and run.Modifiers.DarkBonus or 0
		local root = bonus > 0 and Util.getRoot(p.Character)
		if root and not Lamps:Lit(services.RunManager:RunId(p), root.Position) then
			services.PathService:Buff(p, "LampDark", { DamageMult = { mult = 1 + bonus }, AbilityDamageMult = { mult = 1 + bonus } }, HOLD)
		end
	end
end

function Lamps:Init(s)
	services = s
	local folder = Instance.new("Folder")
	folder.Name = "Lamps"
	folder.Parent = workspace
	Players.PlayerRemoving:Connect(function(player)
		Lamps:ClearFor(player)
		mended[player] = nil
	end)
	task.spawn(function()
		while true do
			task.wait(TICK)
			local ok, err = pcall(function() Lamps:Step() end)
			if not ok then warn("[Lamps] " .. tostring(err)) end
		end
	end)
end

return Lamps
