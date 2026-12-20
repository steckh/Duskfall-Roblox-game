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
local ServerEvents = require(script.Parent.ServerEvents)

local CombatService = {}
local services

-- per-player attack gate
local nextAttackTime: { [Player]: number } = {}
-- per-player block state (true while holding RMB). Server-authoritative.
local blocking: { [Player]: boolean } = {}
-- the world-space facing direction the player is defending toward (XZ unit vector)
local blockFacing: { [Player]: Vector3 } = {}

local BLOCK_ARC_DEG = 130   -- frontal protection arc width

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

-- Called from the SetBlocking remote. Tracks block state + facing, applies a
-- movement penalty, faces the character toward the aim, and flips the shield pose.
function CombatService:SetBlocking(player: Player, isBlocking: boolean, facing: Vector3?)
	local runState = services.RunManager:GetRunState(player)
	if isBlocking and (not runState or not runState.Alive) then return end
	blocking[player] = isBlocking and true or nil

	local root = Util.getRoot(player.Character)
	if isBlocking and typeof(facing) == "Vector3" and facing.Magnitude > 0.01 then
		local flat = Vector3.new(facing.X, 0, facing.Z).Unit
		blockFacing[player] = flat
		-- turn the character to face where they're blocking (shield points there)
		if root then
			local pos = root.Position
			root.CFrame = CFrame.lookAt(pos, pos + flat)
		end
	elseif not isBlocking then
		blockFacing[player] = nil
	end

	local hum = Util.getHumanoid(player.Character)
	if hum and runState then
		local base = runState.DerivedStats.MoveSpeed or 16
		if services.UpgradeService:IsChoosing(player) then
			hum.WalkSpeed = 0 -- stay frozen while a boon choice is open
		else
			hum.WalkSpeed = isBlocking and (base * 0.55) or base
		end
		-- while blocking we hold facing, so stop auto-rotate fighting us
		hum.AutoRotate = not isBlocking
	end
	local char = player.Character
	if char then
		char:SetAttribute("Blocking", isBlocking == true)
	end
end

function CombatService:IsBlocking(player: Player): boolean
	return blocking[player] == true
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

	-- crit roll
	local isCrit = math.random() < stats.CritChance
	if isCrit then
		base *= stats.CritMult
	end
	return base, isCrit
end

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
		-- lifesteal (capped so it can't make you unkillable)
		if runState and runState.Modifiers.Lifesteal > 0 then
			local heal = amount * math.min(0.3, runState.Modifiers.Lifesteal)
			local phum = Util.getHumanoid(opts.attacker.Character)
			if phum then phum.Health = math.min(phum.MaxHealth, phum.Health + heal) end
		end
	end

	hum:TakeDamage(amount)
	services.EnemyService:FlashHit(enemy)

	-- knockback
	if opts.knockFrom and opts.knockback and opts.knockback > 0 and not enemy:GetAttribute("IsBoss") then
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

	-- blocking negates damage only for hits coming from the frontal arc
	-- (where the shield faces). Hits from the side/back still land.
	if blocking[player] then
		local root = Util.getRoot(player.Character)
		local facing = blockFacing[player]
		local blocked = false
		if root and facing and fromPos then
			local toAttacker = (fromPos - root.Position)
			toAttacker = Vector3.new(toAttacker.X, 0, toAttacker.Z)
			if toAttacker.Magnitude > 0.01 then
				local cosHalf = math.cos(math.rad(BLOCK_ARC_DEG / 2))
				if facing:Dot(toAttacker.Unit) >= cosHalf then
					blocked = true
				end
			end
		elseif root and facing and not fromPos then
			-- no source position (rare) -> give the player the block
			blocked = true
		end
		if blocked then
			Net:Get(Net.Names.CombatFeedback):FireClient(player, {
				kind = "block",
				position = (Util.getRoot(player.Character) :: BasePart).Position,
			})
			return
		end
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
			local reflect = amount * runState.Modifiers.ThornsPct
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
	hum:TakeDamage(amount)
	ServerEvents.PlayerDamaged:Fire(player, amount, fromPos)

	Net:Get(Net.Names.CombatFeedback):FireClient(player, {
		kind = "hurt",
		amount = math.floor(amount),
	})
end

-- ===== resolve a player attack request =====
-- aimDirection is a unit-ish Vector3 sent from the client (we still validate cooldown).
function CombatService:HandlePlayerAttack(player: Player, aimDirection: Vector3?)
	local runState = services.RunManager:GetRunState(player)
	if not runState or not runState.Alive then return end
	-- can't swing while the shield is raised
	if blocking[player] then return end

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
	local coneCos = math.cos(math.rad(weapon.ConeAngle or 55))
	local origin = root.Position + flatDir * (weapon.Range * 0.35)

	for _, enemy in services.EnemyService:GetEnemiesNear(origin, weapon.Range) do
		local eroot = enemy.PrimaryPart
		if not eroot then continue end
		local toEnemy = Vector3.new(eroot.Position.X - root.Position.X, 0, eroot.Position.Z - root.Position.Z)
		local dist = toEnemy.Magnitude
		if dist < 0.1 then continue end
		-- must be within reach AND within the forward arc
		if dist <= weapon.Range and toEnemy.Unit:Dot(flatDir) >= coneCos then
			local dmg, crit = computeOutgoing(runState, weapon)
			CombatService:ApplyDamageToEnemy(enemy, dmg, {
				attacker = player, knockFrom = root.Position,
				knockback = weapon.Knockback, isCrit = crit,
			})
		end
	end
end

function CombatService:_resolveRanged(player, runState, weapon, root, dir)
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
			damage = dmg, color = weapon.Color, owner = player,
		})
		-- record crit on the projectile feedback path is approximate; fine for MVP
		if crit then
			Net:Get(Net.Names.CombatFeedback):FireClient(player, { kind = "critflash" })
		end
	end
end

function CombatService:_resolveAoE(player, runState, weapon, root)
	for _, enemy in services.EnemyService:GetEnemiesNear(root.Position, weapon.Range) do
		local dmg, crit = computeOutgoing(runState, weapon)
		CombatService:ApplyDamageToEnemy(enemy, dmg, {
			attacker = player, knockFrom = root.Position,
			knockback = weapon.Knockback, isCrit = crit,
		})
	end
end

-- The client moves its own character (it owns the physics); the server only
-- grants the i-frames, paces the cooldown and tells other clients to animate.
function CombatService:Dodge(player: Player, dir: Vector3?)
	local runState = services.RunManager:GetRunState(player)
	if not runState or not runState.Alive then return end
	local now = os.clock()
	-- a little slack for network jitter on the client's own cooldown
	if now - (lastDodge[player] or -math.huge) < DODGE_COOLDOWN * 0.85 then return end
	lastDodge[player] = now
	iframesUntil[player] = now + DODGE_IFRAMES
	if blocking[player] then self:SetBlocking(player, false) end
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
	blocking[player] = nil
	blockFacing[player] = nil
	if player.Character then
		player.Character:SetAttribute("Blocking", false)
		local hum = Util.getHumanoid(player.Character)
		if hum then hum.AutoRotate = true end
	end
end

return CombatService
