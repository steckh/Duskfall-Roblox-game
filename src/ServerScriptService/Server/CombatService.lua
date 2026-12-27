--!strict
-- CombatService
-- The authoritative combat core. Resolves player attacks (melee cone / ranged
-- projectile / AoE burst), computes outgoing damage from the run's derived stats
-- (crit, multipliers, lifesteal), and applies incoming damage to players
-- (armor, dodge, thorns). Enemy HP lives on the enemy Humanoid.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Weapons = require(ReplicatedStorage.Shared.Weapons)
local Util = require(ReplicatedStorage.Shared.Util)
local Net = require(ReplicatedStorage.Shared.Net)
local Monetization = require(ReplicatedStorage.Shared.Monetization)
local ProjectileStyles = require(ReplicatedStorage.Shared.ProjectileStyles)
local ServerEvents = require(script.Parent.ServerEvents)
local FoePowers = require(script.Parent.FoePowers)

local CombatService = {}
local services

-- per-player attack gate
local nextAttackTime: { [Player]: number } = {}
-- swings in a row (Cleave weapons)
local swingStreak: { [Player]: { n: number, at: number } } = {}

-- dodge roll (Hades / Dead Cells): a short dash with invulnerability frames
local DODGE_COOLDOWN = GameConfig.RollCooldown
local DODGE_IFRAMES = 0.34
local lastDodge: { [Player]: number } = {}
local iframesUntil: { [Player]: number } = {}

-- cursed (Cursed Chest): damage taken x3 until this many kills
local CURSE_MULT = 3
local curseKills: { [Player]: number } = {}

-- what's left of each hero's healing pool (see CombatService:Sustain)
local sustain: { [Player]: { pool: number, at: number } } = {}

local function setCurseAura(player: Player, on: boolean)
	local root = Util.getRoot(player.Character)
	if not root then return end
	local old = root:FindFirstChild("CurseAura")
	if old then old:Destroy() end
	if player.Character then player.Character:SetAttribute("CurseKills", on and curseKills[player] or nil) end
	if not on then return end
	local fx = Instance.new("ParticleEmitter")
	fx.Name = "CurseAura"
	fx.Color = ColorSequence.new(Color3.fromRGB(150, 60, 255), Color3.fromRGB(40, 0, 70))
	fx.LightEmission = 0.6
	fx.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.9), NumberSequenceKeypoint.new(1, 0) })
	fx.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 1) })
	fx.Lifetime = NumberRange.new(0.8, 1.3)
	fx.Rate = 22
	fx.Speed = NumberRange.new(0.5, 1.5)
	fx.SpreadAngle = Vector2.new(180, 180)
	fx.Acceleration = Vector3.new(0, 3, 0)
	fx.Parent = root
end

function CombatService:Curse(player: Player, kills: number)
	curseKills[player] = kills
	setCurseAura(player, true)
	Net:Get(Net.Names.Notify):FireClient(player, {
		text = ("CURSED: you take triple damage until you slay %d enemies."):format(kills), rarity = "Epic",
	})
end

-- called on every kill credited to the player
function CombatService:OnKill(player: Player)
	local n = curseKills[player]
	if not n then return end
	n -= 1
	if n <= 0 then
		curseKills[player] = nil
		setCurseAura(player, false)
		Net:Get(Net.Names.Notify):FireClient(player, { text = "The curse lifts.", rarity = "Rare" })
	else
		curseKills[player] = n
		if player.Character then player.Character:SetAttribute("CurseKills", n) end
	end
end

function CombatService:Init(s)
	services = s
	-- a hero who never started a run still has rows here (dodges, evades); after
	-- everyone else's leave handlers, so nothing puts them back
	Players.PlayerRemoving:Connect(function(player)
		task.defer(function()
			nextAttackTime[player] = nil
			swingStreak[player] = nil
			lastDodge[player] = nil
			iframesUntil[player] = nil
			curseKills[player] = nil
			sustain[player] = nil
		end)
	end)
end

-- ===== who sees an effect =====
-- Every run fights in an arena of its own, a thousand studs from the next, and
-- a client draws nothing further than 260 studs from its camera (Client/Effects)
-- and hears nothing past 110. So an effect only goes to heroes near it; the
-- distance leaves room for the camera and for running toward it.
local SEEN_FROM = 450
function CombatService.Watchers(at: Vector3?): { Player }
	local out = {}
	for _, p in Players:GetPlayers() do
		local root = at and Util.getRoot(p.Character)
		-- (no body to measure from: send it, the client decides)
		if not root or (root.Position - (at :: Vector3)).Magnitude <= SEEN_FROM then table.insert(out, p) end
	end
	return out
end

local function playNear(at: Vector3?, data: any)
	local remote = Net:Get(Net.Names.PlayEffect)
	for _, p in CombatService.Watchers(at) do remote:FireClient(p, data) end
end
CombatService.PlayNear = playNear

-- ===== outgoing damage from a run's stats =====
local function computeOutgoing(runState, weapon): (number, boolean)
	local stats = runState.DerivedStats
	local base = (weapon.Damage + stats.Damage) * stats.DamageMult * GameConfig.GlobalDamageMultiplier

	-- Berserker legendary: scale by missing health
	if runState.Modifiers.BerserkerActive then
		local hum = Util.getHumanoid(runState.Player.Character)
		if hum and hum.MaxHealth > 0 then
			local missing = 1 - (hum.Health / hum.MaxHealth)
			base *= (1 + 0.7 * missing) -- up to +70%
		end
	end

	-- crit roll (Keen Edge weapons add to it)
	local trait = Weapons.traitOf(weapon.Id)
	local keen = (trait and trait.kind == "keen") and trait.power or 0
	local isCrit = math.random() < stats.CritChance + keen
	if isCrit then
		base *= stats.CritMult
	end
	return base, isCrit
end

-- ===== weapon effects (Weapons.traitOf) =====
-- Applied by weapon hits only (not abilities, thorns or the effects' own
-- ticks). Statuses live on the enemy as attributes, which EnemyService (stun)
-- and the client (visuals) read.
local MAX_DOTS = 3
local function statusFx(enemy: Model, kind: string, dur: number)
	-- tell clients at most twice a second per enemy and kind
	local key = "Fx" .. kind
	local now = os.clock()
	if now - ((enemy:GetAttribute(key) :: number?) or 0) < 0.5 then return end
	enemy:SetAttribute(key, now)
	local root = enemy.PrimaryPart
	playNear(root and root.Position, { name = "Status", target = enemy, kind = kind, time = dur })
end

-- damage over time: `total` spread over `dur` in half-second ticks
local function dot(enemy: Model, player: Player, total: number, dur: number, kind: string)
	local n = (enemy:GetAttribute("Dots") :: number?) or 0
	if n >= MAX_DOTS or total < 1 then return end
	enemy:SetAttribute("Dots", n + 1)
	statusFx(enemy, kind, dur)
	if kind == "burn" then
		enemy:SetAttribute("BurnUntil", math.max(os.clock() + dur, (enemy:GetAttribute("BurnUntil") :: number?) or 0))
		services.BondService:Burned(player, enemy)
	end
	local ticks = math.max(1, math.floor(dur / 0.5))
	task.spawn(function()
		for _ = 1, ticks do
			task.wait(0.5)
			local hum = enemy.Parent and enemy:FindFirstChildOfClass("Humanoid")
			if not hum or hum.Health <= 0 then break end
			CombatService:ApplyDamageToEnemy(enemy, total / ticks, { attacker = player, dot = kind })
		end
		if enemy.Parent then enemy:SetAttribute("Dots", math.max(0, ((enemy:GetAttribute("Dots") :: number?) or 1) - 1)) end
	end)
end

-- slow by `frac` for `dur` seconds; bosses feel half of it
local function slow(enemy: Model, frac: number, dur: number, kind: string)
	local hum = enemy:FindFirstChildOfClass("Humanoid")
	if not hum then return end
	if enemy:GetAttribute("IsBoss") then frac *= 0.5 end
	local untilT = os.clock() + dur
	enemy:SetAttribute("SlowUntil", math.max(untilT, (enemy:GetAttribute("SlowUntil") :: number?) or 0))
	statusFx(enemy, kind, dur)
	if enemy:GetAttribute("Slowed") then return end
	enemy:SetAttribute("Slowed", frac)
	local before = hum.WalkSpeed
	hum.WalkSpeed = before * (1 - frac)
	task.spawn(function()
		while enemy.Parent and os.clock() < ((enemy:GetAttribute("SlowUntil") :: number?) or 0) do task.wait(0.2) end
		if not enemy.Parent then return end
		enemy:SetAttribute("Slowed", nil)
		-- restore unless the AI has set its own speed since (a charge, enrage)
		if math.abs(hum.WalkSpeed - before * (1 - frac)) < 0.05 then hum.WalkSpeed = before end
	end)
end

local function stun(enemy: Model, dur: number)
	if enemy:GetAttribute("IsBoss") then return end
	enemy:SetAttribute("StunnedUntil", math.max(os.clock() + dur, (enemy:GetAttribute("StunnedUntil") :: number?) or 0))
	statusFx(enemy, "stun", dur)
	local hum = enemy:FindFirstChildOfClass("Humanoid")
	local root = enemy.PrimaryPart
	if hum and root then hum:MoveTo(root.Position) end
end

local function chain(enemy: Model, player: Player, amount: number, jumps: number)
	local root = enemy.PrimaryPart
	if not root then return end
	local points = { root.Position }
	local hit = { [enemy] = true }
	local from = root.Position
	for _ = 1, jumps do
		local best, bestD = nil, 14
		for _, e in services.EnemyService:GetEnemiesNear(from, 14) do
			local r = e.PrimaryPart
			if not hit[e] and r then
				local d = (r.Position - from).Magnitude
				if d < bestD then best, bestD = e, d end
			end
		end
		if not best then break end
		hit[best] = true
		from = (best.PrimaryPart :: BasePart).Position
		table.insert(points, from)
		CombatService:ApplyDamageToEnemy(best, amount * 0.45, { attacker = player, dot = "chain" })
	end
	if #points > 1 then
		playNear(points[1], { name = "Chain", points = points })
	end
end

local function applyTrait(enemy: Model, player: Player, amount: number, weaponId: string)
	local tr = Weapons.traitOf(weaponId)
	if not tr then return end
	local k = tr.kind
	if k == "bleed" then dot(enemy, player, amount * tr.power, 3, "bleed")
	elseif k == "burn" then dot(enemy, player, amount * tr.power, 2.5, "burn")
	elseif k == "chill" then slow(enemy, tr.power, 2, "chill")
	elseif k == "hobble" then slow(enemy, tr.power, 1.5, "hobble")
	elseif k == "stun" then
		if math.random() < (tr.chance or 0) then stun(enemy, tr.power) end
	elseif k == "chain" then chain(enemy, player, amount, tr.power)
	elseif k == "lit" then CombatService.Mark(enemy, tr.power, 3, "lit")
	end
end

-- abilities use the same statuses
CombatService.Slow = function(enemy: Model, frac: number, dur: number) slow(enemy, frac, dur, "chill") end
CombatService.Stun = stun
CombatService.Dot = function(enemy: Model, player: Player, total: number, dur: number, kind: string) dot(enemy, player, total, dur, kind) end
CombatService.Chain = chain
-- (`look` is the glow it wears: "mark" or "lit")
CombatService.Mark = function(enemy: Model, bonus: number, dur: number, look: string?)
	local now = os.clock()
	local live = now < ((enemy:GetAttribute("MarkUntil") :: number?) or 0)
	-- the stronger mark stays
	if live and ((enemy:GetAttribute("MarkBonus") :: number?) or 0) > bonus then return end
	enemy:SetAttribute("MarkBonus", bonus)
	enemy:SetAttribute("MarkUntil", now + dur)
	statusFx(enemy, look or "mark", dur)
end
-- nothing can touch the hero for a moment (abilities)
CombatService.Evade = function(player: Player, dur: number)
	iframesUntil[player] = math.max(iframesUntil[player] or 0, os.clock() + dur)
end
CombatService.Untouchable = function(player: Player): boolean
	return os.clock() < (iframesUntil[player] or 0)
end

-- ===== healing from fighting =====
-- Lifesteal, heal on kill and weapon siphons all draw on one pool that refills
-- slowly. Damage grows far faster than health does, so without it a deep
-- build healed faster than anything could hurt it.
function CombatService:Sustain(player: Player, amount: number)
	local hum = Util.getHumanoid(player.Character)
	if not hum or hum.Health <= 0 or hum.Health >= hum.MaxHealth or amount <= 0 then return end
	local runState = services.RunManager:GetRunState(player)
	if runState and runState.Downed then return end
	local now = os.clock()
	local s = sustain[player]
	if not s then
		s = { pool = GameConfig.SustainBurst, at = now }
		sustain[player] = s
	end
	s.pool = math.min(GameConfig.SustainBurst, s.pool + (now - s.at) * GameConfig.SustainPerSecond)
	s.at = now
	local heal = math.min(amount, s.pool * hum.MaxHealth)
	s.pool -= heal / hum.MaxHealth
	hum.Health = math.min(hum.MaxHealth, hum.Health + heal)
end

-- ===== apply damage to an enemy =====
-- opts = { attacker(Player?), knockFrom(Vector3?), knockback(number?), isCrit(bool?) }
function CombatService:ApplyDamageToEnemy(enemy: Model, amount: number, opts)
	opts = opts or {}
	-- a keg or a crystal: a blow sets it off, it has no health to lose
	if enemy:GetAttribute("Hazard") then services.Hazards:Struck(enemy, opts) return end
	local hum = enemy:FindFirstChildOfClass("Humanoid")
	local root = enemy.PrimaryPart
	if not hum or hum.Health <= 0 or not root then return end
	-- Shielded elites shrug off part of every hit
	amount *= (enemy:GetAttribute("DamageTakenMult") :: number?) or 1
	-- marked by a path's skill: everyone hits it harder
	if os.clock() < ((enemy:GetAttribute("MarkUntil") :: number?) or 0) then
		amount *= 1 + ((enemy:GetAttribute("MarkBonus") :: number?) or 0)
	end

	-- record last attacker for kill credit
	if opts.attacker then
		enemy:SetAttribute("LastAttackerUserId", opts.attacker.UserId)
		local runState = services.RunManager:GetRunState(opts.attacker)
		amount, opts.isCrit = services.BondService:OnHit(opts.attacker, enemy, amount, opts)
		-- Executioner: finish off the wounded
		local exec = runState and runState.Modifiers.ExecuteBonus or 0
		if exec > 0 and hum.MaxHealth > 0 and hum.Health / hum.MaxHealth < 0.35 then
			amount *= 1 + exec
		end
		-- Wildfire: burning foes take more
		local vuln = runState and runState.Modifiers.BurnVuln or 0
		if vuln > 0 and os.clock() < ((enemy:GetAttribute("BurnUntil") :: number?) or 0) then
			amount *= 1 + vuln
		end
		-- lifesteal is capped low: staying alive should cost something
		if runState and runState.Modifiers.Lifesteal > 0 then
			CombatService:Sustain(opts.attacker, amount * math.min(0.08, runState.Modifiers.Lifesteal))
		end
	end

	-- a relic's signature ability (weapon hits only; its own blasts don't chain)
	local sig = (opts.weaponId and opts.attacker and not opts.dot and not opts.sig) and Weapons.signatureOf(opts.weaponId) or nil
	local sigProc = false
	if sig then
		local rs = services.RunManager:GetRunState(opts.attacker)
		if rs then
			if sig.every then
				rs.SigHits = (rs.SigHits or 0) + 1
				if rs.SigHits >= sig.every then rs.SigHits = 0; sigProc = true end
			end
			if sig.kind == "heavy" and sigProc then
				amount *= sig.mult
			elseif sig.kind == "execute" and hum.MaxHealth > 0 and hum.Health / hum.MaxHealth < (sig.below or 0.25) then
				amount *= enemy:GetAttribute("IsBoss") and math.min(sig.mult, 2) or sig.mult
			end
		end
	end
	-- the weapon's aura has its say on a weapon hit, and on whatever kills
	if opts.weaponId and opts.attacker and not opts.dot and not opts.sig then
		amount = services.WeaponAuras:OnHit(opts.attacker, enemy, hum, amount, opts.weaponId, opts)
	end
	local hitBefore = amount
	-- a raised shield, a shell of ice, the ground over a digger (FoePowers)
	local blocked: string? = nil
	amount, blocked = FoePowers.soak(enemy, amount, opts)
	local healthBefore = hum.Health
	hum:TakeDamage(amount)
	if opts.attacker then
		services.ArgusTargeting:Damage(opts.attacker, enemy, healthBefore - math.max(0, hum.Health))
	end
	if opts.attacker and hum.Health <= 0 and not enemy:GetAttribute("Prop") then -- (a nest isn't a kill)
		-- (a copy or a nest's foe pays nothing, so it feeds no aura either)
		if not enemy:GetAttribute("Brood") then services.WeaponAuras:OnKill(opts.attacker, enemy, opts.aura) end
		services.PathService:OnKill(opts.attacker, enemy)
	end
	if sig then CombatService:_signature(enemy, opts.attacker, sig, sigProc, hitBefore, hum.Health <= 0) end
	if not opts.dot then services.EnemyService:FlashHit(enemy) end
	if opts.attacker and not opts.dot and not opts.sig then services.Hunger:OnHit(opts.attacker) end
	if opts.weaponId and opts.attacker and hum.Health > 0 then
		applyTrait(enemy, opts.attacker, amount, opts.weaponId)
	end
	-- Elements boons: burn, chill and arc on any hit (not from other procs)
	if opts.attacker and not opts.dot and not opts.sig and hum.Health > 0 then
		local rs = services.RunManager:GetRunState(opts.attacker)
		local m = rs and rs.Modifiers
		if m then
			if (m.BurnChance or 0) > 0 and math.random() < m.BurnChance then
				dot(enemy, opts.attacker, amount * 0.4, 2.5, "burn")
			end
			if (m.ChillChance or 0) > 0 and math.random() < m.ChillChance then
				slow(enemy, 0.3, 2, "chill")
			end
			if (m.BleedChance or 0) > 0 and math.random() < m.BleedChance then
				dot(enemy, opts.attacker, amount * 0.5, 3, "bleed")
			end
			if (m.PoisonChance or 0) > 0 and math.random() < m.PoisonChance then
				dot(enemy, opts.attacker, amount * 0.6, 4, "poison")
			end
			if (m.ChainChance or 0) > 0 and math.random() < m.ChainChance then
				chain(enemy, opts.attacker, amount, 2)
			end
		end
	end

	-- knockback
	-- (a negative knockback pulls toward knockFrom)
	if opts.knockFrom and opts.knockback and opts.knockback ~= 0 and not enemy:GetAttribute("IsBoss") then
		local dir = (root.Position - opts.knockFrom)
		dir = Vector3.new(dir.X, 0, dir.Z)
		if dir.Magnitude > 0.1 then
			root.AssemblyLinearVelocity = dir.Unit * opts.knockback
		end
	end

	-- damage number feedback to all nearby players
	if opts.attacker then
		Net:Get(Net.Names.CombatFeedback):FireClient(opts.attacker, {
			kind = "damage",
			position = root.Position,
			amount = math.floor(amount),
			crit = opts.isCrit == true,
			dot = opts.dot,
			blocked = blocked,
		})
	end
end

-- the feather panel comes once per run. Nobody is sold anything before they
-- have finished a run, so on the first one only a feather they hold brings it
local function mayOffer(player: Player, runState): boolean
	if runState.ReviveOffered or runState.FeatherUsed then return false end
	local profile = services.DataService:Get(player)
	if not profile then return false end
	return (profile.TotalRuns or 0) >= 1 or (profile.Store and profile.Store.Feathers or 0) > 0
end

-- ===== apply damage to a player =====
-- true when the blow landed; nothing when it was rolled through, dodged or warded.
-- `plain`: a hazard's (Hazards), a set share of health that armor and curses don't change
function CombatService:ApplyDamageToPlayer(player: Player, amount: number, fromPos: Vector3?, plain: boolean?): boolean?
	local hum = Util.getHumanoid(player.Character)
	if not hum or hum.Health <= 0 then return end

	-- mid-roll: the hit passes through
	if os.clock() < (iframesUntil[player] or 0) then
		local r = Util.getRoot(player.Character)
		Net:Get(Net.Names.CombatFeedback):FireClient(player, {
			kind = "evade", position = r and r.Position,
		})
		return
	end

	local runState = services.RunManager:GetRunState(player)
	-- a raised guard (the Fencer's Riposte): the hit does nothing and is answered
	local guard = runState and runState.Counter
	if guard and os.clock() < guard.untilT then
		runState.Counter = nil
		iframesUntil[player] = os.clock() + 0.5
		local r = Util.getRoot(player.Character)
		Net:Get(Net.Names.CombatFeedback):FireClient(player, { kind = "ward", text = "PARRY", position = r and r.Position })
		task.spawn(guard.answer, fromPos)
		return
	end
	-- held until their device has the floor (RunManager:FloorReady)
	if runState and runState.FloorHeld then return end
	-- picking a boon: nothing can touch you, not even what was already in the air
	if runState and services.UpgradeService:IsChoosing(player) then return end

	if runState then
		-- dodge
		if math.random() < math.min(GameConfig.DodgeCap, runState.Modifiers.DodgeChance) then
			Net:Get(Net.Names.CombatFeedback):FireClient(player, {
				kind = "dodge",
				position = (Util.getRoot(player.Character) :: BasePart).Position,
			})
			return
		end
		if not plain then
			-- armor (flat reduction): blocks only part of any hit, so stacking it
			-- softens small hits a lot without making you immune
			amount = math.max(1, amount * (1 - GameConfig.ArmorBlockCap), amount - runState.DerivedStats.Armor)
			-- damage reduction from gear and boons, and from a Lamplighter's light or the Hollow's hide
			local dr = math.min(GameConfig.DamageReductionCap, (runState.Modifiers.DamageReductionPct or 0) + (runState.Modifiers.LightGuard or 0)
				+ (runState.Modifiers.FavorGuard or 0) -- (a stranger's candle)
				+ services.BondService:Guard(player))
			if dr > 0 then amount = math.max(1, amount * (1 - dr)) end
			if curseKills[player] then amount *= CURSE_MULT end
		end
		-- foes kill in a few hits, never in one from full health
		amount = math.min(amount, hum.MaxHealth * GameConfig.HitCap)
		-- thorns reflect to attacker source (handled where enemies hit; reflect on the nearest enemy)
		if runState.Modifiers.ThornsPct > 0 and fromPos then
			local reflect = amount * math.min(0.75, runState.Modifiers.ThornsPct)
			for _, enemy in services.EnemyService:GetEnemiesNear(fromPos, 4) do
				CombatService:ApplyDamageToEnemy(enemy, reflect, { attacker = player })
				break
			end
		end
	end

	-- a ward (PathService) soaks what it can before health does
	local ward = runState and runState.Ward
	if ward and os.clock() < ward.untilT and ward.amount > 0 then
		local soaked = math.min(ward.amount, amount)
		ward.amount -= soaked
		amount -= soaked
		if amount < 1 then
			local r = Util.getRoot(player.Character)
			Net:Get(Net.Names.CombatFeedback):FireClient(player, { kind = "ward", text = "WARDED", position = r and r.Position })
			return
		end
	end

	-- remember who hit last, for the Smith's remarks after a death
	if runState and fromPos then
		local near = services.EnemyService:GetEnemiesNear(fromPos, 80)
		local best, bestD = nil, math.huge
		for _, e in near do
			local r = e.PrimaryPart
			local d = r and (r.Position - fromPos).Magnitude or math.huge
			if d < bestD then best = e; bestD = d end
		end
		if best then
			runState.LastHitBy = best.Name
			runState.LastHitId = best:GetAttribute("EnemyId")
			runState.LastHitBoss = best:GetAttribute("IsBoss") == true or best:GetAttribute("Boss") == true
		end
	end
	-- on a raid nobody dies: that blow knocks the hero out (CampRaids)
	if runState and amount >= hum.Health and services.CampRaids:Fell(player) then return end
	if runState and runState.Practice and amount >= hum.Health then return services.Yard:Fell(player, hum) end
	-- Last Stand (Soul Tree): once per floor, a killing blow leaves 1 health
	-- (not while a spawn shield is up: that hit wouldn't land anyway)
	if runState and runState.Modifiers.LastStand and not runState.LastStandUsed and amount >= hum.Health
		and not player.Character:FindFirstChildOfClass("ForceField") then
		runState.LastStandUsed = true
		amount = math.max(0, hum.Health - 1)
		iframesUntil[player] = os.clock() + 2
		local r = Util.getRoot(player.Character)
		playNear(r and r.Position, { name = "LastStand", userId = player.UserId, cframe = r and r.CFrame })
		Net:Get(Net.Names.Notify):FireClient(player, { text = "<b>Last Stand!</b> You cling on.", rarity = "Legendary" })
	end
	-- a Phoenix Feather (Store): once per run, rise at half health instead
	if runState and amount >= hum.Health and services.MonetizationService
		and services.MonetizationService:UseFeather(player, runState) then
		amount = 0
		hum.Health = hum.MaxHealth * Monetization.FEATHER_HEAL
		iframesUntil[player] = os.clock() + 2.5
		local r = Util.getRoot(player.Character)
		playNear(r and r.Position, { name = "Phoenix", userId = player.UserId, cframe = r and r.CFrame })
		Net:Get(Net.Names.Notify):FireClient(player, { text = "<b>A Phoenix Feather burns.</b> You rise again.", rarity = "Legendary" })
	end
	-- no feather burned: once per run the hero goes down instead of dying,
	-- and is offered a revive (a feather they hold, or one to buy). With a
	-- friend still standing they always go down, and the friend can raise them
	if runState and amount >= hum.Health and (mayOffer(player, runState)
		or services.RunManager:StandingAllies(player) > 0) then
		services.FeatService:Hurt(player)
		CombatService:_goDown(player, runState, hum)
		return true
	end
	hum:TakeDamage(amount)
	ServerEvents.PlayerDamaged:Fire(player, amount, fromPos)

	Net:Get(Net.Names.CombatFeedback):FireClient(player, {
		kind = "hurt",
		amount = math.floor(amount),
	})
	return true
end

-- ===== relic signatures (Weapons.signatureOf) =====
function CombatService:_signature(enemy: Model, player: Player, sig, proc: boolean, hit: number, killed: boolean)
	local root = enemy.PrimaryPart
	local at = root and root.Position
	if not at then return end
	local function blast(center: Vector3, radius: number, dmg: number, skip: Model?)
		for _, e in services.EnemyService:GetEnemiesNear(center, radius) do
			if e ~= skip then
				CombatService:ApplyDamageToEnemy(e, dmg, { attacker = player, knockFrom = center, knockback = 25, sig = true })
			end
		end
	end
	if sig.kind == "burst" and proc then
		local pr = Util.getRoot(player.Character)
		local c = pr and pr.Position or at
		playNear(c, { name = "Pulse", userId = player.UserId,
			cframe = pr and pr.CFrame or CFrame.new(c), radius = sig.radius, flavour = "arcane", color = Color3.fromRGB(255, 220, 140) })
		blast(c, sig.radius or 14, hit * sig.mult, enemy)
	elseif sig.kind == "lightning" and proc then
		playNear(at, { name = "Lightning", cframe = CFrame.new(at) })
		CombatService:ApplyDamageToEnemy(enemy, hit * sig.mult, { attacker = player, sig = true })
		local jumps = 0
		for _, e in services.EnemyService:GetEnemiesNear(at, 16) do
			if e ~= enemy and e.PrimaryPart and jumps < 2 then
				jumps += 1
				playNear(at, { name = "Lightning", cframe = CFrame.new(e.PrimaryPart.Position) })
				CombatService:ApplyDamageToEnemy(e, hit * sig.mult, { attacker = player, sig = true })
			end
		end
	elseif sig.kind == "meteor" and proc then
		playNear(at, { name = "Meteorite", cframe = CFrame.new(at) })
		task.delay(0.45, function()
			blast(at, sig.radius or 10, hit * sig.mult, nil)
		end)
	elseif sig.kind == "nova" and killed then
		playNear(at, { name = "Explosion", cframe = CFrame.new(at) })
		blast(at, sig.radius or 12, hit * sig.mult, enemy)
	end
end

-- ===== downed: the revive offer =====
local REVIVE_WINDOW = 20 -- seconds to decide
local REVIVE_BUYING = 45 -- once the purchase prompt is open
local ALLY_WINDOW = 45 -- with a friend standing, how long they have to reach you
local ALLY_HEAL = 0.4 -- health a friend raises you with

local function featherProduct()
	for _, p in Monetization.Products do
		if p.Id == "Feather1" then return p end
	end
	return nil
end

-- the prompt a friend holds to raise a downed hero
local function revivePrompt(player: Player, root: BasePart)
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "RevivePrompt"
	prompt.ActionText = "Revive"
	prompt.ObjectText = player.DisplayName
	prompt.HoldDuration = 2.5
	prompt.KeyboardKeyCode = Enum.KeyCode.F -- E already interacts with rooms
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonR1 -- (X, its default, is the roll)
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Parent = root
	prompt.Triggered:Connect(function(friend)
		local rs = services.RunManager:GetRunState(friend)
		if friend == player or not rs or not rs.Alive or rs.Downed then return end
		if not table.find(services.RunManager:Members(player), friend) then return end
		if CombatService:ReviveAlly(player, ALLY_HEAL) then
			services.FeatService:Raised(friend)
			Net:Get(Net.Names.Notify):FireClient(player, { text = ("<b>%s</b> pulls you back to your feet."):format(friend.DisplayName), rarity = "Epic" })
		end
	end)
end

function CombatService:_offerRevive(player: Player, runState, window: number, ally: boolean, offer: boolean)
	local token = {}
	runState.DownToken = token
	local p = featherProduct()
	local profile = services.DataService:Get(player)
	Net:Get(Net.Names.ReviveOffer):FireClient(player, {
		seconds = window, feathers = profile and profile.Store and profile.Store.Feathers or 0,
		productId = p and p.ProductId or 0, price = p and p.Price or 0,
		ally = ally or nil, noOffer = (not offer) or nil,
	})
	task.delay(window, function()
		if runState.DownToken == token and runState.Downed and not runState.Buying then
			CombatService:_stayDown(player, runState)
		end
	end)
end

function CombatService:_goDown(player: Player, runState, hum: Humanoid)
	local ally = services.RunManager:StandingAllies(player) > 0
	-- the feather offer comes once per run; a friend can come every time
	local offer = mayOffer(player, runState)
	runState.ReviveOffered = true
	runState.PanelOffer = offer
	runState.WipeTold = not ally
	runState.Downed = true
	player:SetAttribute("Downed", true)
	hum.Health = 1
	iframesUntil[player] = math.huge
	local root = Util.getRoot(player.Character)
	if root then
		root.Anchored = true
		if services.RunManager:IsCoop(player) then
			-- lying where they fell, so friends can see who needs help
			root.CFrame = root.CFrame * CFrame.new(0, -2, 0) * CFrame.Angles(math.rad(-90), 0, 0)
			revivePrompt(player, root)
		end
	end
	CombatService:_offerRevive(player, runState, ally and ALLY_WINDOW or REVIVE_WINDOW, ally, offer)
	if ally then services.BondService:OnFall(player) end
	if services.RunManager:IsCoop(player) then
		for _, m in services.RunManager:Members(player) do
			if m ~= player then
				Net:Get(Net.Names.Notify):FireClient(m, { text = ("<b>%s is down!</b> Reach them and hold Revive."):format(player.DisplayName), rarity = "Epic" })
			end
		end
		if not ally then services.RunManager:CheckWipe(runState.Group) end
	end
end

-- the last friend standing fell too: a hero with a feather offer gets the
-- usual time to decide, the rest are lost
function CombatService:OnWipe(player: Player, runState)
	if runState.WipeTold or runState._knockedOut then return end
	runState.WipeTold = true
	if runState.PanelOffer then
		if not runState.Buying then CombatService:_offerRevive(player, runState, REVIVE_WINDOW, false, true) end
	else
		CombatService:_stayDown(player, runState)
	end
end

-- end the downed state, whatever comes next
local function clearDown(player: Player, runState)
	runState.Downed = false
	runState.Buying = false
	runState.DownToken = nil
	player:SetAttribute("Downed", nil)
	local root = Util.getRoot(player.Character)
	if not root then return end
	local prompt = root:FindFirstChild("RevivePrompt")
	if prompt then
		prompt:Destroy()
		-- back upright, facing the way they lay
		local up = root.CFrame.UpVector * Vector3.new(1, 0, 1)
		local at = root.Position + Vector3.new(0, 2.2, 0)
		root.CFrame = up.Magnitude > 0.1 and CFrame.lookAt(at, at + up) or CFrame.new(at)
	end
	root.Anchored = false
end

-- a friend (or the way down to the next floor) puts a hero back on their feet
function CombatService:ReviveAlly(player: Player, frac: number): boolean
	local runState = services.RunManager:GetRunState(player)
	if not runState or not runState.Downed then return false end
	clearDown(player, runState)
	local hum = Util.getHumanoid(player.Character)
	local root = Util.getRoot(player.Character)
	if hum then hum.Health = math.max(1, hum.MaxHealth * frac) end
	iframesUntil[player] = os.clock() + 2.5
	playNear(root and root.Position, { name = "Phoenix", userId = player.UserId, cframe = root and root.CFrame })
	Net:Get(Net.Names.ReviveOffer):FireClient(player, { done = true })
	return true
end

-- give up (or time ran out): the death goes through as normal
function CombatService:_stayDown(player: Player, runState)
	if not runState.Downed then return end
	clearDown(player, runState)
	iframesUntil[player] = 0
	Net:Get(Net.Names.ReviveOffer):FireClient(player, { done = true })
	local hum = Util.getHumanoid(player.Character)
	if hum and hum.Health > 0 then hum.Health = 0 end
end

-- burn one feather and rise; false when the player has none
function CombatService:TryRevive(player: Player): boolean
	local runState = services.RunManager:GetRunState(player)
	if not runState or not runState.Downed or runState._knockedOut then return false end
	local profile = services.DataService:Get(player)
	local s = profile and profile.Store
	if not s or (s.Feathers or 0) <= 0 then return false end
	s.Feathers -= 1
	runState.FeatherUsed = true
	clearDown(player, runState)
	local hum = Util.getHumanoid(player.Character)
	local root = Util.getRoot(player.Character)
	if hum then hum.Health = hum.MaxHealth * Monetization.FEATHER_HEAL end
	iframesUntil[player] = os.clock() + 3
	playNear(root and root.Position, { name = "Phoenix", userId = player.UserId, cframe = root and root.CFrame })
	Net:Get(Net.Names.Notify):FireClient(player, { text = "<b>A Phoenix Feather burns.</b> You rise again.", rarity = "Legendary" })
	Net:Get(Net.Names.ReviveOffer):FireClient(player, { done = true })
	if services.MonetizationService then services.MonetizationService:Push(player, false) end
	return true
end

function CombatService:HandleReviveChoice(player: Player, choice: string)
	local runState = services.RunManager:GetRunState(player)
	if not runState or not runState.Downed or runState._knockedOut then return end -- (a raid costs no feather)
	if choice == "use" then
		CombatService:TryRevive(player)
	elseif choice == "buying" and not runState.Buying then
		-- the purchase prompt is open: hold on longer
		runState.Buying = true
		local token = runState.DownToken
		task.delay(REVIVE_BUYING, function()
			if runState.DownToken == token and runState.Downed then
				CombatService:_stayDown(player, runState)
			end
		end)
	elseif choice == "cancelled" then
		runState.Buying = false
	elseif choice == "giveup" then
		CombatService:_stayDown(player, runState)
	end
end

-- ===== resolve a player attack request =====
-- aimDirection is a unit-ish Vector3 sent from the client (we still validate cooldown).
function CombatService:HandlePlayerAttack(player: Player, aimDirection: Vector3?)
	local runState = services.RunManager:GetRunState(player)
	if not runState or not runState.Alive or runState.Downed then return end
	-- nothing can hurt a hero who is picking a boon, so they can't fight either
	if services.UpgradeService:IsChoosing(player) then return end

	local root = Util.getRoot(player.Character)
	if not root or root.Anchored then return end -- (asleep at a camp, knocked out, or still held at the stairs)

	-- a request may come a little early (the way here is never equally long), but
	-- the next one is counted from when this one was due: nobody swings faster
	local now = os.clock()
	local weapon = Weapons[runState.WeaponId] or Weapons.Sword
	local cooldown = weapon.Cooldown / runState.DerivedStats.AttackSpeed
	local due = nextAttackTime[player] or 0
	if now < due - math.min(math.max(cooldown * 0.15, 0.05), cooldown * 0.4) then return end
	nextAttackTime[player] = math.max(now, due) + cooldown
	if player.Character then
		player.Character:SetAttribute("AttackInterval", cooldown)
		player.Character:SetAttribute("AttackReach", weapon.Range) -- limits the client's touch/gamepad assist
	end

	local dir = (aimDirection and aimDirection.Magnitude > 0)
		and aimDirection.Unit
		or root.CFrame.LookVector

	if weapon.Type == "Melee" then
		CombatService:_resolveMelee(player, runState, weapon, root, dir)
	elseif weapon.Type == "Ranged" then
		CombatService:_resolveRanged(player, runState, weapon, root, dir)
	elseif weapon.Type == "AoE" then
		CombatService:_resolveAoE(player, runState, weapon, root)
	end
	services.CampRaids:OnAttack(player, weapon, dir, cooldown) -- heroes of the other side, in a live raid

	local flatDir = Vector3.new(dir.X, 0, dir.Z)
	if flatDir.Magnitude < 0.01 then flatDir = root.CFrame.LookVector end
	flatDir = flatDir.Unit
	playNear(root.Position, {
		name = "Swing", weaponType = weapon.Type, userId = player.UserId,
		position = root.Position + flatDir * ((weapon.Range or 9) * 0.5) + Vector3.new(0, 1, 0),
		dirX = flatDir.X, dirZ = flatDir.Z,
		range = weapon.Range or 9,
		color = weapon.Color,
	})
end

-- walls stop blows as well as shots. The foe counts as reachable when its middle
-- or the near side of its body is in sight, so a pillar's edge or a low crate
-- doesn't eat a fair hit.
local function strikeReaches(root: BasePart, eroot: BasePart, radius: number): boolean
	local from = root.Position + Vector3.new(0, 1, 0)
	local to = eroot.Position
	if services.EnemyService:HasLineOfSight(from, to) then return true end
	local back = Vector3.new(from.X - to.X, 0, from.Z - to.Z)
	if back.Magnitude > radius then to += back.Unit * radius end
	return services.EnemyService:HasLineOfSight(from, Vector3.new(to.X, from.Y, to.Z))
end

function CombatService:_resolveMelee(player, runState, weapon, root, dir)
	-- A forward wedge: only enemies that are (a) within range, (b) within the
	-- swing arc, and (c) actually in front of the player get hit. We sample from
	-- a point slightly ahead of the player so the hit area reads as a strike in
	-- the swing direction rather than a ring around the body.
	local flatDir = Vector3.new(dir.X, 0, dir.Z)
	if flatDir.Magnitude < 0.01 then flatDir = root.CFrame.LookVector end
	flatDir = flatDir.Unit
	-- the swing goes where the hero aims; narrow weapons (spears, rapiers) get a
	-- slightly wider arc than they look instead of turning toward a foe
	local cone = math.max(weapon.ConeAngle or 55, 38)
	local coneCos = math.cos(math.rad(cone))
	local tanCone = math.tan(math.rad(math.min(cone, 80)))
	local origin = root.Position + flatDir * (weapon.Range * 0.35)
	-- Cleave: every third swing in a row hits harder
	local tr = Weapons.traitOf(weapon.Id)
	local cleave = 1
	local knock = weapon.Knockback
	if tr and tr.kind == "cleave" then
		local now = os.clock()
		local c = swingStreak[player]
		if not c or now - c.at > weapon.Cooldown * 2 + 0.6 then c = { n = 0, at = now } end
		c.n += 1; c.at = now
		swingStreak[player] = c
		if c.n % 3 == 0 then
			cleave = 1 + tr.power
			knock *= 2.5
			playNear(root.Position, { name = "Cleave", cframe = CFrame.lookAt(root.Position, root.Position + flatDir), range = weapon.Range })
		end
	end

	for _, enemy in services.EnemyService:GetEnemiesNear(origin, weapon.Range + 4, true) do
		local eroot = enemy.PrimaryPart
		if not eroot then continue end
		local toEnemy = Vector3.new(eroot.Position.X - root.Position.X, 0, eroot.Position.Z - root.Position.Z)
		local dist = toEnemy.Magnitude
		if dist < 0.1 then continue end
		-- within reach AND within the forward arc, counting the enemy's body:
		-- a wide foe is hit when any of it is in the strike, not only its centre
		local radius = enemy:GetAttribute("HitRadius") or (math.max(eroot.Size.X, eroot.Size.Z) * 0.5 + 0.6)
		local along = toEnemy:Dot(flatDir)
		local side = (toEnemy - flatDir * along).Magnitude
		local inArc = toEnemy.Unit:Dot(flatDir) >= coneCos
			or (along > 0 and side <= math.max(1.5, along * tanCone) + radius)
		if dist <= weapon.Range + radius * 0.75 and inArc and strikeReaches(root, eroot, radius) then
			local dmg, crit = computeOutgoing(runState, weapon)
			CombatService:ApplyDamageToEnemy(enemy, dmg * cleave, {
				attacker = player, knockFrom = root.Position,
				knockback = knock, isCrit = crit, weaponId = weapon.Id,
			})
		end
	end
end

function CombatService:_resolveRanged(player, runState, weapon, root, dir)
	-- shots fly exactly where the hero aims: no snapping, no seeking
	local flatDir = Vector3.new(dir.X, 0, dir.Z)
	if flatDir.Magnitude < 0.01 then
		flatDir = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
	end
	dir = flatDir.Magnitude > 0.01 and flatDir.Unit or Vector3.zAxis
	-- a weapon looses one shot of its own; any more come from boons and hit softer
	local ownShots = 1
	local shots = ownShots + runState.Modifiers.ProjectilesAdd
	local pierce = (weapon.Pierce or 0) + runState.Modifiers.PierceAdd
	local spread = 8 -- degrees between extra shots
	for i = 1, shots do
		-- the first shot goes dead ahead; extras fan out to alternate sides
		local offset = math.floor(i / 2) * (i % 2 == 0 and 1 or -1) * spread
		local rotated = CFrame.Angles(0, math.rad(offset), 0) * CFrame.new(dir)
		local sdir = rotated.Position
		local dmg, crit = computeOutgoing(runState, weapon)
		if i > ownShots then dmg *= GameConfig.ExtraShotDamage end
		services.ProjectileService:FirePlayerProjectile({
			origin = root.Position + Vector3.new(0, 2, 0),
			direction = sdir,
			speed = weapon.ProjectileSpeed or 100,
			range = weapon.Range, pierce = pierce,
			damage = dmg, color = weapon.Color, owner = player, weaponId = weapon.Id,
			style = ProjectileStyles.forWeapon(weapon), knockback = weapon.Knockback,
		})
		if crit then
			Net:Get(Net.Names.CombatFeedback):FireClient(player, { kind = "critflash" })
		end
	end
end

function CombatService:_resolveAoE(player, runState, weapon, root)
	local hitAt = {}
	for _, enemy in services.EnemyService:GetEnemiesNear(root.Position, weapon.Range, true) do
		local eroot = enemy.PrimaryPart
		if not eroot or not strikeReaches(root, eroot, enemy:GetAttribute("HitRadius") or 2) then continue end
		local dmg, crit = computeOutgoing(runState, weapon)
		CombatService:ApplyDamageToEnemy(enemy, dmg, {
			attacker = player, knockFrom = root.Position,
			knockback = weapon.Knockback, isCrit = crit, weaponId = weapon.Id,
		})
		if enemy.PrimaryPart and #hitAt < 4 then table.insert(hitAt, enemy.PrimaryPart.Position) end
	end
	-- the burst everyone sees: a ring the size of the reach, flavoured by the weapon
	local trait = Weapons.traitOf and Weapons.traitOf(weapon.Id)
	local kind = (trait and trait.kind) or ""
	local flavour = (weapon.Id == "Inferno" or kind == "burn") and "fire"
		or ((weapon.Id == "StormCaller" or kind == "chain") and "storm")
		or ((weapon.Id == "FrostNova" or kind == "chill") and "frost")
		or "arcane"
	playNear(root.Position, {
		name = "Pulse", userId = player.UserId, cframe = root.CFrame, radius = weapon.Range,
		color = weapon.Color, flavour = flavour,
	})
	if flavour == "storm" then
		for _, p in hitAt do
			playNear(p, { name = "Lightning", cframe = CFrame.new(p) })
		end
	elseif flavour == "fire" then
		for _, p in hitAt do
			playNear(p, { name = "Explosion", cframe = CFrame.new(p) })
		end
	end
end

-- The client moves its own character (it owns the physics); the server only
-- grants the i-frames, paces the cooldown and tells other clients to animate.
function CombatService:Dodge(player: Player, dir: Vector3?)
	local runState = services.RunManager:GetRunState(player)
	if not runState or not runState.Alive or runState.Downed then return end
	local now = os.clock()
	local root = Util.getRoot(player.Character)
	if root and root.Anchored then return end -- (asleep or knocked out)
	-- a little slack for network jitter on the client's own cooldown
	local rollCd = DODGE_COOLDOWN * (runState.Modifiers.RollCooldownMult or 1)
	if now - (lastDodge[player] or -math.huge) < rollCd * 0.85 then return end
	lastDodge[player] = now
	iframesUntil[player] = math.max(iframesUntil[player] or 0, now + DODGE_IFRAMES)
	if root then
		playNear(root.Position, {
			name = "Roll", userId = player.UserId, cframe = root.CFrame,
			dir = dir,
		})
	end
	services.WeaponAuras:OnRoll(player)
end

-- when the hero last rolled (os.clock); 0 if they haven't
function CombatService:LastRoll(player: Player): number
	return lastDodge[player] or 0
end

function CombatService:ClearPlayer(player: Player)
	lastDodge[player] = nil
	iframesUntil[player] = nil
	sustain[player] = nil
	if curseKills[player] then
		curseKills[player] = nil
		setCurseAura(player, false)
	end
	nextAttackTime[player] = nil
	swingStreak[player] = nil
	if player.Character then
		local hum = Util.getHumanoid(player.Character)
		if hum then hum.AutoRotate = true end
	end
end

return CombatService
