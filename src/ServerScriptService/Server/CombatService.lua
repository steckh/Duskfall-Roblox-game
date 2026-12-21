--!strict
-- CombatService
-- The authoritative combat core. Resolves player attacks (melee cone / ranged
-- projectile / AoE burst), computes outgoing damage from the run's derived stats
-- (crit, multipliers, lifesteal), and applies incoming damage to players
-- (armor, dodge, thorns). Enemy HP lives on the enemy Humanoid.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Weapons = require(ReplicatedStorage.Shared.Weapons)
local Util = require(ReplicatedStorage.Shared.Util)
local Net = require(ReplicatedStorage.Shared.Net)
local Monetization = require(ReplicatedStorage.Shared.Monetization)
local ProjectileStyles = require(ReplicatedStorage.Shared.ProjectileStyles)
local ServerEvents = require(script.Parent.ServerEvents)

local CombatService = {}
local services

-- per-player attack gate
local nextAttackTime: { [Player]: number } = {}
-- swings in a row (Cleave weapons)
local swingStreak: { [Player]: { n: number, at: number } } = {}

-- dodge roll (Hades / Dead Cells): a short dash with invulnerability frames
local DODGE_COOLDOWN = 0.8
local DODGE_IFRAMES = 0.34
local lastDodge: { [Player]: number } = {}
local iframesUntil: { [Player]: number } = {}

-- cursed (Cursed Chest): damage taken x3 until this many kills
local CURSE_MULT = 3
local curseKills: { [Player]: number } = {}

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
end


-- ===== outgoing damage from a run's stats =====
local function computeOutgoing(runState, weapon): (number, boolean)
	local stats = runState.DerivedStats
	local base = (weapon.Damage + stats.Damage) * stats.DamageMult * GameConfig.GlobalDamageMultiplier

	-- Berserker legendary: scale by missing health
	if runState.Modifiers.BerserkerActive then
		local hum = Util.getHumanoid(runState.Player.Character)
		if hum and hum.MaxHealth > 0 then
			local missing = 1 - (hum.Health / hum.MaxHealth)
			base *= (1 + missing) -- up to +100%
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
	Net:Get(Net.Names.PlayEffect):FireAllClients({ name = "Status", target = enemy, kind = kind, time = dur })
end

-- damage over time: `total` spread over `dur` in half-second ticks
local function dot(enemy: Model, player: Player, total: number, dur: number, kind: string)
	local n = (enemy:GetAttribute("Dots") :: number?) or 0
	if n >= MAX_DOTS or total < 1 then return end
	enemy:SetAttribute("Dots", n + 1)
	statusFx(enemy, kind, dur)
	if kind == "burn" then
		enemy:SetAttribute("BurnUntil", math.max(os.clock() + dur, (enemy:GetAttribute("BurnUntil") :: number?) or 0))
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
		Net:Get(Net.Names.PlayEffect):FireAllClients({ name = "Chain", points = points })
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
	end
end

-- abilities use the same statuses
CombatService.Slow = function(enemy: Model, frac: number, dur: number) slow(enemy, frac, dur, "chill") end
CombatService.Stun = stun
CombatService.Dot = function(enemy: Model, player: Player, total: number, dur: number, kind: string) dot(enemy, player, total, dur, kind) end
CombatService.Chain = chain

-- ===== apply damage to an enemy =====
-- opts = { attacker(Player?), knockFrom(Vector3?), knockback(number?), isCrit(bool?) }
function CombatService:ApplyDamageToEnemy(enemy: Model, amount: number, opts)
	opts = opts or {}
	local hum = enemy:FindFirstChildOfClass("Humanoid")
	local root = enemy.PrimaryPart
	if not hum or hum.Health <= 0 or not root then return end
	-- Shielded elites shrug off part of every hit
	amount *= (enemy:GetAttribute("DamageTakenMult") :: number?) or 1

	-- record last attacker for kill credit
	if opts.attacker then
		enemy:SetAttribute("LastAttackerUserId", opts.attacker.UserId)
		local runState = services.RunManager:GetRunState(opts.attacker)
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
		-- lifesteal (capped so it can't make you unkillable)
		if runState and runState.Modifiers.Lifesteal > 0 then
			-- lifesteal is capped low: staying alive should cost something
			local heal = amount * math.min(0.08, runState.Modifiers.Lifesteal)
			local phum = Util.getHumanoid(opts.attacker.Character)
			if phum then phum.Health = math.min(phum.MaxHealth, phum.Health + heal) end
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
	local hitBefore = amount
	hum:TakeDamage(amount)
	if sig then CombatService:_signature(enemy, opts.attacker, sig, sigProc, hitBefore, hum.Health <= 0) end
	if not opts.dot then services.EnemyService:FlashHit(enemy) end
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
		})
	end
end

-- ===== apply damage to a player =====
function CombatService:ApplyDamageToPlayer(player: Player, amount: number, fromPos: Vector3?)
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

	if runState then
		-- dodge
		if runState.Modifiers.DodgeChance > 0 and math.random() < runState.Modifiers.DodgeChance then
			Net:Get(Net.Names.CombatFeedback):FireClient(player, {
				kind = "dodge",
				position = (Util.getRoot(player.Character) :: BasePart).Position,
			})
			return
		end
		-- armor (flat reduction): blocks at most 60% of any hit, so stacking it
		-- softens small hits a lot without making you immune
		amount = math.max(1, amount * 0.4, amount - runState.DerivedStats.Armor)
		-- gear's damage reduction (percent, capped in Gear)
		local dr = runState.Modifiers.DamageReductionPct or 0
		if dr > 0 then amount = math.max(1, amount * (1 - dr)) end
		if curseKills[player] then amount *= CURSE_MULT end
		-- thorns reflect to attacker source (handled where enemies hit; reflect on the nearest enemy)
		if runState.Modifiers.ThornsPct > 0 and fromPos then
			local reflect = amount * math.min(0.75, runState.Modifiers.ThornsPct)
			for _, enemy in services.EnemyService:GetEnemiesNear(fromPos, 4) do
				CombatService:ApplyDamageToEnemy(enemy, reflect, { attacker = player })
				break
			end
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
			runState.LastHitBoss = best:GetAttribute("IsBoss") == true or best:GetAttribute("Boss") == true
		end
	end
	-- Last Stand (Soul Tree): once per floor, a killing blow leaves 1 health
	-- (not while a spawn shield is up: that hit wouldn't land anyway)
	if runState and runState.Modifiers.LastStand and not runState.LastStandUsed and amount >= hum.Health
		and not player.Character:FindFirstChildOfClass("ForceField") then
		runState.LastStandUsed = true
		amount = math.max(0, hum.Health - 1)
		iframesUntil[player] = os.clock() + 2
		local r = Util.getRoot(player.Character)
		Net:Get(Net.Names.PlayEffect):FireAllClients({ name = "LastStand", userId = player.UserId, cframe = r and r.CFrame })
		Net:Get(Net.Names.Notify):FireClient(player, { text = "<b>Last Stand!</b> You cling on.", rarity = "Legendary" })
	end
	-- a Phoenix Feather (Store): once per run, rise at half health instead
	if runState and amount >= hum.Health and services.MonetizationService
		and services.MonetizationService:UseFeather(player, runState) then
		amount = 0
		hum.Health = hum.MaxHealth * Monetization.FEATHER_HEAL
		iframesUntil[player] = os.clock() + 2.5
		local r = Util.getRoot(player.Character)
		Net:Get(Net.Names.PlayEffect):FireAllClients({ name = "Phoenix", userId = player.UserId, cframe = r and r.CFrame })
		Net:Get(Net.Names.Notify):FireClient(player, { text = "<b>A Phoenix Feather burns.</b> You rise again.", rarity = "Legendary" })
	end
	-- no feather burned: once per run the hero goes down instead of dying,
	-- and is offered a revive (a feather they hold, or one to buy)
	if runState and amount >= hum.Health and not runState.ReviveOffered and not runState.FeatherUsed then
		CombatService:_goDown(player, runState, hum)
		return
	end
	hum:TakeDamage(amount)
	ServerEvents.PlayerDamaged:Fire(player, amount, fromPos)

	Net:Get(Net.Names.CombatFeedback):FireClient(player, {
		kind = "hurt",
		amount = math.floor(amount),
	})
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
		Net:Get(Net.Names.PlayEffect):FireAllClients({ name = "Pulse", userId = player.UserId,
			cframe = pr and pr.CFrame or CFrame.new(c), radius = sig.radius, flavour = "arcane", color = Color3.fromRGB(255, 220, 140) })
		blast(c, sig.radius or 14, hit * sig.mult, enemy)
	elseif sig.kind == "lightning" and proc then
		Net:Get(Net.Names.PlayEffect):FireAllClients({ name = "Lightning", cframe = CFrame.new(at) })
		CombatService:ApplyDamageToEnemy(enemy, hit * sig.mult, { attacker = player, sig = true })
		local jumps = 0
		for _, e in services.EnemyService:GetEnemiesNear(at, 16) do
			if e ~= enemy and e.PrimaryPart and jumps < 2 then
				jumps += 1
				Net:Get(Net.Names.PlayEffect):FireAllClients({ name = "Lightning", cframe = CFrame.new(e.PrimaryPart.Position) })
				CombatService:ApplyDamageToEnemy(e, hit * sig.mult, { attacker = player, sig = true })
			end
		end
	elseif sig.kind == "meteor" and proc then
		Net:Get(Net.Names.PlayEffect):FireAllClients({ name = "Meteorite", cframe = CFrame.new(at) })
		task.delay(0.45, function()
			blast(at, sig.radius or 10, hit * sig.mult, nil)
		end)
	elseif sig.kind == "nova" and killed then
		Net:Get(Net.Names.PlayEffect):FireAllClients({ name = "Explosion", cframe = CFrame.new(at) })
		blast(at, sig.radius or 12, hit * sig.mult, enemy)
	end
end

-- ===== downed: the revive offer =====
local REVIVE_WINDOW = 20 -- seconds to decide
local REVIVE_BUYING = 45 -- once the purchase prompt is open

local function featherProduct()
	for _, p in Monetization.Products do
		if p.Id == "Feather1" then return p end
	end
	return nil
end

function CombatService:_goDown(player: Player, runState, hum: Humanoid)
	runState.ReviveOffered = true
	runState.Downed = true
	hum.Health = 1
	iframesUntil[player] = math.huge
	local root = Util.getRoot(player.Character)
	if root then root.Anchored = true end
	local token = {}
	runState.DownToken = token
	local p = featherProduct()
	local profile = services.DataService:Get(player)
	local feathers = profile and profile.Store and profile.Store.Feathers or 0
	Net:Get(Net.Names.ReviveOffer):FireClient(player, {
		seconds = REVIVE_WINDOW, feathers = feathers,
		productId = p and p.ProductId or 0, price = p and p.Price or 0,
	})
	task.delay(REVIVE_WINDOW, function()
		if runState.DownToken == token and runState.Downed and not runState.Buying then
			CombatService:_stayDown(player, runState)
		end
	end)
end

-- give up (or time ran out): the death goes through as normal
function CombatService:_stayDown(player: Player, runState)
	if not runState.Downed then return end
	runState.Downed = false
	runState.DownToken = nil
	iframesUntil[player] = 0
	local root = Util.getRoot(player.Character)
	if root then root.Anchored = false end
	local hum = Util.getHumanoid(player.Character)
	if hum and hum.Health > 0 then hum.Health = 0 end
end

-- burn one feather and rise; false when the player has none
function CombatService:TryRevive(player: Player): boolean
	local runState = services.RunManager:GetRunState(player)
	if not runState or not runState.Downed then return false end
	local profile = services.DataService:Get(player)
	local s = profile and profile.Store
	if not s or (s.Feathers or 0) <= 0 then return false end
	s.Feathers -= 1
	runState.FeatherUsed = true
	runState.Downed = false
	runState.Buying = false
	runState.DownToken = nil
	local hum = Util.getHumanoid(player.Character)
	local root = Util.getRoot(player.Character)
	if root then root.Anchored = false end
	if hum then hum.Health = hum.MaxHealth * Monetization.FEATHER_HEAL end
	iframesUntil[player] = os.clock() + 3
	Net:Get(Net.Names.PlayEffect):FireAllClients({ name = "Phoenix", userId = player.UserId, cframe = root and root.CFrame })
	Net:Get(Net.Names.Notify):FireClient(player, { text = "<b>A Phoenix Feather burns.</b> You rise again.", rarity = "Legendary" })
	Net:Get(Net.Names.ReviveOffer):FireClient(player, { done = true })
	if services.MonetizationService then services.MonetizationService:Push(player, false) end
	return true
end

function CombatService:HandleReviveChoice(player: Player, choice: string)
	local runState = services.RunManager:GetRunState(player)
	if not runState or not runState.Downed then return end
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

	local root = Util.getRoot(player.Character)
	if not root then return end

	local now = os.clock()
	if now < (nextAttackTime[player] or 0) then return end

	local weapon = Weapons[runState.WeaponId] or Weapons.Sword
	local cooldown = weapon.Cooldown / runState.DerivedStats.AttackSpeed
	nextAttackTime[player] = now + cooldown
	if player.Character then player.Character:SetAttribute("AttackInterval", cooldown) end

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

	local flatDir = Vector3.new(dir.X, 0, dir.Z)
	if flatDir.Magnitude < 0.01 then flatDir = root.CFrame.LookVector end
	flatDir = flatDir.Unit
	Net:Get(Net.Names.PlayEffect):FireAllClients({
		name = "Swing", weaponType = weapon.Type, userId = player.UserId,
		position = root.Position + flatDir * ((weapon.Range or 9) * 0.5) + Vector3.new(0, 1, 0),
		dirX = flatDir.X, dirZ = flatDir.Z,
		range = weapon.Range or 9,
		color = weapon.Color,
	})
end

function CombatService:_resolveMelee(player, runState, weapon, root, dir)
	-- A forward wedge: only enemies that are (a) within range, (b) within the
	-- swing arc, and (c) actually in front of the player get hit. We sample from
	-- a point slightly ahead of the player so the hit area reads as a strike in
	-- the swing direction rather than a ring around the body.
	local flatDir = Vector3.new(dir.X, 0, dir.Z)
	if flatDir.Magnitude < 0.01 then flatDir = root.CFrame.LookVector end
	flatDir = flatDir.Unit
	local cone = weapon.ConeAngle or 55
	-- aim assist for narrow weapons (spears, rapiers): turn the thrust toward
	-- the nearest enemy in reach that's roughly where you're aiming
	if cone < 50 then
		local best, bestScore = nil, math.huge
		for _, enemy in services.EnemyService:GetEnemiesNear(root.Position, weapon.Range + 2) do
			local er = enemy.PrimaryPart
			if er then
				local to = Vector3.new(er.Position.X - root.Position.X, 0, er.Position.Z - root.Position.Z)
				local d = to.Magnitude
				if d > 0.1 and d <= weapon.Range + 2 and to.Unit:Dot(flatDir) >= math.cos(math.rad(cone + 30)) then
					-- prefer what's closest to the aim line, then what's closest
					local score = (1 - to.Unit:Dot(flatDir)) * 20 + d * 0.1
					if score < bestScore then best, bestScore = to.Unit, score end
				end
			end
		end
		if best then flatDir = best end
	end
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
			Net:Get(Net.Names.PlayEffect):FireAllClients({ name = "Cleave", cframe = CFrame.lookAt(root.Position, root.Position + flatDir), range = weapon.Range })
		end
	end

	for _, enemy in services.EnemyService:GetEnemiesNear(origin, weapon.Range + 4) do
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
		if dist <= weapon.Range + radius * 0.75 and inArc then
			local dmg, crit = computeOutgoing(runState, weapon)
			CombatService:ApplyDamageToEnemy(enemy, dmg * cleave, {
				attacker = player, knockFrom = root.Position,
				knockback = knock, isCrit = crit, weaponId = weapon.Id,
			})
		end
	end
end

function CombatService:_resolveRanged(player, runState, weapon, root, dir)
	-- a light snap: an enemy within a few degrees of the shot gets it dead-on.
	-- Magic (tomes, staves, wands) snaps wider and its bolts seek their target.
	local magic = weapon.Family == "Tome" or weapon.Family == "Staff" or weapon.Family == "Wand"
	local target: Model? = nil
	do
		local flatDir = Vector3.new(dir.X, 0, dir.Z)
		if flatDir.Magnitude > 0.01 then
			flatDir = flatDir.Unit
			local best, bestDot = nil, math.cos(math.rad(magic and 20 or 8))
			for _, enemy in services.EnemyService:GetEnemiesNear(root.Position, weapon.Range or 90) do
				local er = enemy.PrimaryPart
				if er then
					local to = Vector3.new(er.Position.X - root.Position.X, 0, er.Position.Z - root.Position.Z)
					if to.Magnitude > 0.5 then
						local d = to.Unit:Dot(flatDir)
						if d > bestDot then best, bestDot, target = to.Unit, d, enemy end
					end
				end
			end
			dir = best or flatDir
		end
	end
	local shots = 1 + runState.Modifiers.ProjectilesAdd
	local pierce = (weapon.Pierce or 0) + runState.Modifiers.PierceAdd
	local spread = 8 -- degrees between extra shots
	for i = 1, shots do
		local offset = (i - (shots + 1) / 2) * spread
		local rotated = CFrame.Angles(0, math.rad(offset), 0) * CFrame.new(dir)
		local sdir = rotated.Position
		local dmg, crit = computeOutgoing(runState, weapon)
		services.ProjectileService:FirePlayerProjectile({
			origin = root.Position + Vector3.new(0, 2, 0),
			direction = sdir,
			speed = weapon.ProjectileSpeed or 100,
			range = weapon.Range, pierce = pierce,
			damage = dmg, color = weapon.Color, owner = player, weaponId = weapon.Id,
			style = ProjectileStyles.forWeapon(weapon), knockback = weapon.Knockback,
			homing = magic and math.rad(240) or nil, target = magic and target or nil,
		})
		if crit then
			Net:Get(Net.Names.CombatFeedback):FireClient(player, { kind = "critflash" })
		end
	end
end

function CombatService:_resolveAoE(player, runState, weapon, root)
	local hitAt = {}
	for _, enemy in services.EnemyService:GetEnemiesNear(root.Position, weapon.Range) do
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
	Net:Get(Net.Names.PlayEffect):FireAllClients({
		name = "Pulse", userId = player.UserId, cframe = root.CFrame, radius = weapon.Range,
		color = weapon.Color, flavour = flavour,
	})
	if flavour == "storm" then
		for _, p in hitAt do
			Net:Get(Net.Names.PlayEffect):FireAllClients({ name = "Lightning", cframe = CFrame.new(p) })
		end
	elseif flavour == "fire" then
		for _, p in hitAt do
			Net:Get(Net.Names.PlayEffect):FireAllClients({ name = "Explosion", cframe = CFrame.new(p) })
		end
	end
end

-- The client moves its own character (it owns the physics); the server only
-- grants the i-frames, paces the cooldown and tells other clients to animate.
function CombatService:Dodge(player: Player, dir: Vector3?)
	local runState = services.RunManager:GetRunState(player)
	if not runState or not runState.Alive then return end
	local now = os.clock()
	-- a little slack for network jitter on the client's own cooldown
	local rollCd = DODGE_COOLDOWN * (runState.Modifiers.RollCooldownMult or 1)
	if now - (lastDodge[player] or -math.huge) < rollCd * 0.85 then return end
	lastDodge[player] = now
	iframesUntil[player] = now + DODGE_IFRAMES
	local root = Util.getRoot(player.Character)
	if root then
		Net:Get(Net.Names.PlayEffect):FireAllClients({
			name = "Roll", userId = player.UserId, cframe = root.CFrame,
			dir = dir,
		})
	end
end

function CombatService:ClearPlayer(player: Player)
	lastDodge[player] = nil
	iframesUntil[player] = nil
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
