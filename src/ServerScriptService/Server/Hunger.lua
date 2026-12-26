--!strict
-- Hunger
-- What the Hollow has inside them. Fighting fills their hunger; full, their
-- ability (Abilities.LetItOut) lets it out, and for a few seconds they are
-- something else: faster, stronger, harder to hurt.
--
-- The client is told through attributes. On the player: Hunger (0 to 100, nil
-- for any other hero) and BeastEnds (server time, while changed), for their own
-- screen. On the character: Beast, for everyone who draws them (Client/BeastForm).
--
-- What the paths add (Shared/Paths): HungerKill, seconds each kill adds while
-- changed; HungerGuard, less damage taken while changed; HungerKept, how much is
-- left in the end; HungerSplit, the chance that a kill tears a shadow loose.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Util = require(ReplicatedStorage.Shared.Util)

local Hunger = {}
local services

local TUNE = {
	PerFoe = 2.2,        -- hunger for each foe a swing or an ability hits...
	MaxPerBlow = 3,      -- ...counting this many of them
	PerKill = 5,
	Time = 8,            -- seconds changed
	Awake = 2,           -- more with the ability awakened
	LongestExtra = 6,    -- the most that kills can add to one change
	Damage = 1.35, AttackSpeed = 1.2, MoveSpeed = 1.18, Guard = 0.2,
	SplitLife = 8, SplitDamage = 0.55,
}
Hunger.TUNE = TUNE
local TICK, HOLD = 0.2, 0.55
local HERO, SKILL = "Hollow", "LetItOut" -- (the Grimoire can give the skill to any hero)

local function runOf(player: Player): any
	local run = services.RunManager:GetRunState(player)
	return run and (run.ClassId == HERO or run.AbilityId == SKILL) and run or nil
end

local function fx(player: Player, data: any)
	local root = Util.getRoot(player.Character)
	if not root then return end
	data.name, data.cframe, data.userId = "Path", root.CFrame, player.UserId
	data.color = data.color or Color3.fromRGB(150, 90, 235)
	services.CombatService.PlayNear(root.Position, data)
end

local function show(player: Player, run: any?)
	local changed = run ~= nil and run.BeastUntil ~= nil
	player:SetAttribute("Hunger", run and math.floor(run.Hunger or 0) or nil)
	player:SetAttribute("BeastEnds", changed and workspace:GetServerTimeNow() + (run.BeastUntil - os.clock()) or nil)
	if player.Character then player.Character:SetAttribute("Beast", changed or nil) end
end

function Hunger:Of(player: Player): number
	local run = runOf(player)
	return run and run.Hunger or 0
end
function Hunger:Full(player: Player): boolean return Hunger:Of(player) >= 100 end
function Hunger:Changed(player: Player): boolean
	local run = runOf(player)
	return run ~= nil and run.BeastUntil ~= nil and os.clock() < run.BeastUntil
end

function Hunger:Add(player: Player, amount: number)
	local run = runOf(player)
	if not run or not run.Alive or run.Downed or run.BeastUntil then return end
	local before = run.Hunger or 0
	run.Hunger = math.clamp(before + amount, 0, 100)
	if math.floor(before) ~= math.floor(run.Hunger) then player:SetAttribute("Hunger", math.floor(run.Hunger)) end
end

-- a blow of theirs landed. One swing reaches several foes in the same moment:
-- only the first few of them feed
local blows: { [Player]: { at: number, n: number } } = {}
function Hunger:OnHit(player: Player)
	if not runOf(player) then return end
	local now = os.clock()
	local b = blows[player]
	if not b or now - b.at > 0.12 then
		b = { at = now, n = 0 }
		blows[player] = b
	end
	b.n += 1
	if b.n <= TUNE.MaxPerBlow then Hunger:Add(player, TUNE.PerFoe) end
end

local function shadow(player: Player, run: any, at: Vector3)
	local d = run.DerivedStats
	services.PathService:Summon(player, run, "Shade", at, {
		life = TUNE.SplitLife, damage = ((d and d.Damage or 6) + 6) * TUNE.SplitDamage, scale = 0.72, color = Color3.fromRGB(140, 96, 220),
	})
end

function Hunger:OnKill(player: Player, enemy: Model)
	local run = runOf(player)
	if not run or not run.Alive then return end
	Hunger:Add(player, TUNE.PerKill)
	local m = run.Modifiers
	if run.BeastUntil and (m.HungerKill or 0) > 0 then
		local more = math.min(m.HungerKill, TUNE.LongestExtra - (run.BeastExtra or 0))
		if more > 0 then
			run.BeastExtra = (run.BeastExtra or 0) + more
			run.BeastUntil += more
		end
	end
	local root = enemy.PrimaryPart
	if root and (m.HungerSplit or 0) > 0 and not enemy:GetAttribute("Brood") and math.random() < m.HungerSplit then
		shadow(player, run, root.Position)
	end
end

-- out it comes. True when it did
function Hunger:Change(player: Player): boolean
	local run = runOf(player)
	if not run or not run.Alive or run.Downed or run.BeastUntil then return false end
	run.Hunger = 100
	run.BeastExtra = 0
	run.BeastUntil = os.clock() + TUNE.Time + ((run.AbilityRank or 0) >= 3 and TUNE.Awake or 0)
	show(player, run)
	Hunger:Hold(player, run)
	fx(player, { kind = "smoke", radius = 7 })
	fx(player, { kind = "nova", radius = 13 })
	-- a Swarm comes apart a little every time
	if (run.Modifiers.HungerSplit or 0) > 0 then
		local root = Util.getRoot(player.Character)
		if root then
			for i = -1, 1, 2 do shadow(player, run, (root.CFrame * CFrame.new(i * 4, 0, 1)).Position) end
		end
	end
	return true
end

-- kept out for `secs` more
function Hunger:Longer(player: Player, secs: number)
	local run = runOf(player)
	if run and run.BeastUntil then
		run.BeastUntil += secs
		show(player, run)
	end
end

-- and back in
function Hunger:Return(player: Player, run: any)
	run.BeastUntil = nil
	run.Hunger = 100 * math.clamp(run.Modifiers.HungerKept or 0, 0, 0.6)
	show(player, run)
	fx(player, { kind = "smoke", radius = 5 })
end

-- what being changed is worth, held up a moment at a time
function Hunger:Hold(player: Player, run: any)
	services.PathService:Buff(player, "Beast", {
		DamageMult = { mult = TUNE.Damage }, AbilityDamageMult = { mult = TUNE.Damage },
		AttackSpeedMult = { mult = TUNE.AttackSpeed }, MoveSpeedMult = { mult = TUNE.MoveSpeed },
		-- (LightGuard: a guard that no boon rewrites, see Lamps)
		LightGuard = { add = TUNE.Guard + (run.Modifiers.HungerGuard or 0) },
	}, HOLD)
end

local last = os.clock()
-- one turn of the loop (and for tests)
function Hunger:Step()
	local now = os.clock()
	local dt = math.min(now - last, 2)
	last = now
	for _, p in Players:GetPlayers() do
		local run = runOf(p)
		if not run or not run.Alive then
			if p:GetAttribute("Hunger") ~= nil then show(p, nil) end
			continue
		end
		if p:GetAttribute("Hunger") == nil then show(p, run) end
		if not run.BeastUntil then continue end
		-- a boon being picked stops the clock, as it stops the foes
		if run.FloorHeld or services.EnemyService:IsOwnerFrozen(services.RunManager:RunId(p)) then
			run.BeastUntil += dt
			show(p, run)
		end
		if run.Downed or now >= run.BeastUntil then
			Hunger:Return(p, run)
		else
			Hunger:Hold(p, run)
			show(p, run)
		end
	end
end

function Hunger:Init(s)
	services = s
	Players.PlayerRemoving:Connect(function(player) blows[player] = nil end)
	task.spawn(function()
		while true do
			task.wait(TICK)
			local ok, err = pcall(function() Hunger:Step() end)
			if not ok then warn("[Hunger] " .. tostring(err)) end
		end
	end)
end

return Hunger
