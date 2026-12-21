--!strict
-- WeaponAuras
-- Runs the passives of Epic and Legendary weapons (the data is Weapons.AURAS;
-- Shared/WeaponAuraFX draws them). CombatService calls OnHit for every weapon
-- hit and OnKill for every kill; one slow tick shared by all heroes does the
-- rest. A hero's aura follows runState.WeaponId, so swapping weapons, going
-- down or ending the run stops it, and a freshly drawn weapon starts its
-- timers from the top (swapping back and forth gains nothing).
--
-- Aura damage is dealt as a proc: it can't trigger traits, signatures, boons
-- or another aura.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Net = require(ReplicatedStorage.Shared.Net)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Util = require(ReplicatedStorage.Shared.Util)
local Weapons = require(ReplicatedStorage.Shared.Weapons)
local ServerEvents = require(script.Parent.ServerEvents)

local WeaponAuras = {}
local services

local TICK = 0.5
local MOVING = 5 -- studs a second that count as being on the move

type State = { weaponId: string, aura: Weapons.Aura, readyAt: number, burnAt: number, hits: number,
	boostUntil: number, movedAt: number, target: Model?, targetAt: number }
local states: { [Player]: State } = {}

-- the hero's live aura, or nil while it doesn't work
local function stateOf(player: Player): (State?, any)
	local rs = services.RunManager:GetRunState(player)
	if not rs or not rs.Alive then
		states[player] = nil
		return nil, nil
	end
	local st: State? = states[player]
	if not st or st.weaponId ~= rs.WeaponId then
		local aura = Weapons.auraOf(rs.WeaponId)
		if not aura then
			states[player] = nil
			return nil, rs
		end
		local now = os.clock()
		st = { weaponId = rs.WeaponId, aura = aura, readyAt = now + (aura.every or 0), burnAt = now + 1, hits = 0,
			boostUntil = 0, movedAt = 0, target = nil, targetAt = 0 }
		states[player] = st
	end
	if rs.Downed then return nil, rs end
	return st, rs
end

-- damage a second of the hero's basic attack, crits aside
local function dpsOf(rs): number
	local w = Weapons[rs.WeaponId]
	local stats = rs.DerivedStats
	if not w or not stats or not stats.DamageMult then return 0 end
	return (w.Damage + stats.Damage) * stats.DamageMult * GameConfig.GlobalDamageMultiplier * stats.AttackSpeed / w.Cooldown
end

local function hurt(player: Player, enemy: Model, dmg: number, kind: string, from: Vector3?, knock: number?)
	if dmg <= 0 then return end
	services.CombatService:ApplyDamageToEnemy(enemy, dmg, {
		attacker = player, dot = kind, sig = true, knockFrom = from, knockback = knock,
	})
end

-- foes in reach with no wall between
local function foesNear(at: Vector3, radius: number): { Model }
	local out = {}
	for _, e in services.EnemyService:GetEnemiesNear(at, radius) do
		local r = e.PrimaryPart
		if r and services.EnemyService:HasLineOfSight(at + Vector3.new(0, 1, 0), r.Position) then table.insert(out, e) end
	end
	return out
end

local function fx(d)
	Net:Get(Net.Names.PlayEffect):FireAllClients(d)
end

-- ===== on a hit =====
-- what the next hit after `every` seconds sets off
local function burst(player: Player, st: State, rs, enemy: Model, at: Vector3)
	local a = st.aura
	local dmg = dpsOf(rs) * (a.share or 0)
	if a.kind == "star" then
		fx({ name = "Pulse", cframe = CFrame.new(at), radius = 5, color = a.Color })
		hurt(player, enemy, dmg, "aura")
	elseif a.kind == "quake" then
		fx({ name = "SlamImpact", cframe = CFrame.new(at - Vector3.new(0, 2, 0)), radius = (a.radius or 9) * 0.6 })
		for _, e in foesNear(at, a.radius or 9) do
			services.CombatService.Stun(e, a.time or 0.5)
			hurt(player, e, dmg, "aura")
		end
	elseif a.kind == "rift" then
		fx({ name = "Pulse", cframe = CFrame.new(at), radius = a.radius, color = a.Color })
		for _, e in foesNear(at, a.radius or 10) do
			-- dragged by how far they stand, so nobody shoots out the other side
			local r = e.PrimaryPart :: BasePart
			hurt(player, e, dmg, "aura", at, -math.min(35, (r.Position - at).Magnitude * 4))
		end
	end
end

-- a weapon hit is about to land for `amount`; returns what it should deal
function WeaponAuras:OnHit(player: Player, enemy: Model, hum: Humanoid, amount: number, weaponId: string): number
	local st, rs = stateOf(player)
	-- an arrow still flying when its bow was put away does nothing extra
	if not st or st.weaponId ~= weaponId then return amount end
	local a = st.aura
	local now = os.clock()
	local root = enemy.PrimaryPart
	if a.kind == "wounded" then
		if hum.MaxHealth > 0 and hum.Health / hum.MaxHealth < (a.below or 0.5) then amount *= 1 + (a.bonus or 0) end
	elseif a.kind == "rime" then
		if enemy:GetAttribute("Slowed") then amount *= 1 + (a.bonus or 0) end
	elseif a.kind == "gale" then
		if now - st.movedAt <= 1 then amount *= 1 + (a.bonus or 0) end
	elseif a.kind == "fortune" then
		if now < st.boostUntil then amount *= 1 + (a.bonus or 0) end
	elseif a.kind == "scorch" then
		st.target, st.targetAt = enemy, now
	elseif a.kind == "echo" then
		st.hits += 1
		if st.hits >= (a.count or 5) then
			st.hits = 0
			local again = amount * (a.share or 0.5)
			task.delay(0.12, function()
				if enemy.Parent and services.RunManager:GetRunState(player) == rs then hurt(player, enemy, again, "aura") end
			end)
		end
	elseif (a.kind == "star" or a.kind == "quake" or a.kind == "rift") and now >= st.readyAt and root then
		st.readyAt = now + (a.every or 5)
		local at = root.Position
		-- after this hit has landed, so it is never the one that got there first
		task.defer(function()
			if services.RunManager:GetRunState(player) == rs then burst(player, st, rs, enemy, at) end
		end)
	end
	return amount
end

-- ===== on a kill =====
function WeaponAuras:OnKill(player: Player)
	local st, rs = stateOf(player)
	if not st then return end
	local a = st.aura
	if a.kind == "siphon" then
		local hum = Util.getHumanoid(player.Character)
		if hum then services.CombatService:Sustain(player, hum.MaxHealth * (a.share or 0)) end
	elseif a.kind == "fortune" then
		rs.Gold += a.gold or 0
		st.boostUntil = os.clock() + (a.time or 3)
		services.RunManager:PushHUD(player)
	end
end

-- ===== the tick =====
local function step(player: Player, now: number)
	local st, rs = stateOf(player)
	if not st or services.UpgradeService:IsChoosing(player) then return end
	local root = Util.getRoot(player.Character)
	local hum = Util.getHumanoid(player.Character)
	if not root or not hum or hum.Health <= 0 then return end
	local a = st.aura
	if a.kind == "gale" then
		local v = root.AssemblyLinearVelocity
		if Vector3.new(v.X, 0, v.Z).Magnitude > MOVING then st.movedAt = now end
	elseif a.kind == "zap" then
		if now < st.readyAt then return end
		local best, bestD = nil, math.huge
		for _, e in foesNear(root.Position, a.radius or 26) do
			local d = ((e.PrimaryPart :: BasePart).Position - root.Position).Magnitude
			if d < bestD then best, bestD = e, d end
		end
		-- nobody in sight: it stays charged
		if not best then return end
		st.readyAt = now + (a.every or 3)
		fx({ name = "Lightning", cframe = CFrame.new((best.PrimaryPart :: BasePart).Position) })
		hurt(player, best, dpsOf(rs) * (a.share or 0), "chain")
	elseif a.kind == "scorch" or a.kind == "rime" then
		if now < st.burnAt then return end
		st.burnAt = now + 1
		local at: Vector3? = root.Position
		if a.kind == "scorch" and Weapons[st.weaponId].Type == "Ranged" then
			local t = st.target
			at = (t and t.Parent and t.PrimaryPart and now - st.targetAt < 2.5) and t.PrimaryPart.Position or nil
		end
		if not at then return end
		local dmg = a.kind == "scorch" and dpsOf(rs) * (a.share or 0) or 0
		for _, e in foesNear(at, a.radius or 9) do
			if a.kind == "rime" then
				services.CombatService.Slow(e, a.slow or 0.3, 1.5)
			else
				hurt(player, e, dmg, "burn")
			end
		end
	end
end

function WeaponAuras:Init(s)
	services = s
	-- the ward: part of the hit is given back the moment it lands
	ServerEvents.PlayerDamaged:Connect(function(player: Player, amount: number)
		local st = stateOf(player)
		if not st or st.aura.kind ~= "aegis" or os.clock() < st.readyAt then return end
		local char = player.Character
		local hum = Util.getHumanoid(char)
		if not hum or hum.Health <= 0 or char:FindFirstChildOfClass("ForceField") then return end
		st.readyAt = os.clock() + (st.aura.every or 10)
		hum.Health = math.min(hum.MaxHealth, hum.Health + amount * (st.aura.share or 0))
		local root = Util.getRoot(char)
		if root then fx({ name = "Pulse", cframe = root.CFrame, radius = 7, color = st.aura.Color }) end
	end)
	Players.PlayerRemoving:Connect(function(player) states[player] = nil end)
	task.spawn(function()
		while true do
			task.wait(TICK)
			local now = os.clock()
			for _, player in Players:GetPlayers() do
				local ok, err = pcall(step, player, now)
				if not ok then warn("[WeaponAuras] " .. tostring(err)) end
			end
		end
	end)
end

return WeaponAuras
