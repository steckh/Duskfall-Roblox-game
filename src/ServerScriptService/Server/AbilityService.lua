--!strict
-- AbilityService
-- Executes class abilities on request, enforcing per-player cooldowns and
-- building the context the ability closures need (damage helper, enemy queries,
-- effect playback). Fires AbilityUsed so quests can track ability casts.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Abilities = require(ReplicatedStorage.Shared.Abilities)
local Classes = require(ReplicatedStorage.Shared.Classes)
local Util = require(ReplicatedStorage.Shared.Util)
local Net = require(ReplicatedStorage.Shared.Net)
local ServerEvents = require(script.Parent.ServerEvents)
local SoulTree = require(ReplicatedStorage.Shared.SoulTree)
local ProjectileStyles = require(ReplicatedStorage.Shared.ProjectileStyles)
local Weapons = require(ReplicatedStorage.Shared.Weapons)

-- Soul Tree rank II (Attuned) makes the ability cheaper and quicker
local function efficiency(runState): number
	return (runState.AbilityRank or 0) >= 2 and SoulTree.ABILITY_EFFICIENCY or 1
end

local AbilityService = {}
local services

local nextCast: { [Player]: { [number]: number } } = {}

function AbilityService:Init(s)
	services = s
end

function AbilityService:HandleRequest(player: Player, aimDir: Vector3?, slot: number?)
	local runState = services.RunManager:GetRunState(player)
	if not runState or not runState.Alive or runState.Downed then return end

	-- slot 1 is the hero's own ability; 2 and 3 are learned in the Soul Tree
	slot = (slot == 2 or slot == 3) and slot or 1
	local abilityId = slot == 1 and runState.AbilityId or (runState.ExtraAbilities or {})[slot - 1]
	local ability = abilityId and Abilities[abilityId]
	if not ability then return end

	local now = os.clock()
	nextCast[player] = nextCast[player] or {}
	local cd = nextCast[player][slot]
	if cd and now < cd then return end

	local root = Util.getRoot(player.Character)
	if not root then return end

	-- mana cost: block the cast if the player can't afford it
	local cost = math.floor((ability.ManaCost or 0) * efficiency(runState) + 0.5)
	if cost > 0 and (runState.Mana or 0) < cost then
		Net:Get(Net.Names.Notify):FireClient(player, { text = "Not enough mana!", rarity = "Common" })
		return
	end
	runState.Mana = (runState.Mana or 0) - cost

	local cooldown = ability.Cooldown * ((runState.Modifiers and runState.Modifiers.AbilityCooldownMult) or 1) * efficiency(runState)
	nextCast[player][slot] = now + cooldown

	local ctx = {
		player = player,
		character = player.Character,
		root = root,
		runState = runState,
		-- the Soul Tree rank of this ability (3 = Awakened)
		rank = slot == 1 and (runState.AbilityRank or 0) or 0,
		-- opts: knockback (default 20, negative pulls in), crit
		damage = function(target, amount, knockFrom, opts)
			local mult = (runState.Modifiers and runState.Modifiers.AbilityDamageMult) or 1
			local crit = opts and opts.crit
			if crit then amount *= (runState.DerivedStats.CritMult or 1.5) end
			services.CombatService:ApplyDamageToEnemy(target, amount * mult, {
				attacker = player, knockFrom = knockFrom, knockback = (opts and opts.knockback) or 20, isCrit = crit,
			})
		end,
		slow = function(enemy, frac, dur) services.CombatService.Slow(enemy, frac, dur) end,
		stun = function(enemy, dur) services.CombatService.Stun(enemy, dur) end,
		bleed = function(enemy, total, dur) services.CombatService.Dot(enemy, player, total, dur or 3, "bleed") end,
		chain = function(enemy, amount, jumps) services.CombatService.Chain(enemy, player, amount, jumps) end,
		heal = function(frac)
			local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
			if hum and hum.Health > 0 then hum.Health = math.min(hum.MaxHealth, hum.Health + hum.MaxHealth * frac) end
		end,
		-- a projectile like the weapon's, from the hero
		shoot = function(dir, damage, opts)
			services.ProjectileService:FirePlayerProjectile({
				origin = root.Position + Vector3.new(0, 2, 0), direction = dir,
				speed = (opts and opts.speed) or 140, range = (opts and opts.range) or 70,
				pierce = (opts and opts.pierce) or 0, damage = damage * ((runState.Modifiers and runState.Modifiers.AbilityDamageMult) or 1),
				color = opts and opts.color, owner = player,
				style = (opts and opts.style) or ProjectileStyles.forWeapon(Weapons[runState.WeaponId]),
				size = opts and opts.size,
			})
		end,
		-- where the hero is aiming (the client's last aim, else facing)
		aim = function(): Vector3
			if aimDir then return aimDir end
			local d = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
			return d.Magnitude > 0.01 and d.Unit or Vector3.zAxis
		end,
		enemiesNear = function(pos, radius)
			return services.EnemyService:GetEnemiesNear(pos, radius)
		end,
		-- every client animates the caster and draws the effect in the class colour
		playEffect = function(name, cframe, extra)
			local class = Classes[runState.ClassId]
			local d = { name = name, cframe = cframe, userId = player.UserId, color = class and class.Color, classId = runState.ClassId }
			if extra then for k, v in extra do d[k] = v end end
			Net:Get(Net.Names.PlayEffect):FireAllClients(d)
		end,
	}

	ability.Execute(ctx)
	ServerEvents.AbilityUsed:Fire(player, ability.Id)

	-- tell client the cooldown so the UI can show it
	Net:Get(Net.Names.Notify):FireClient(player, {
		text = nil, cooldown = cooldown, abilityName = ability.Name, kind = "ability", slot = slot,
	})
end

function AbilityService:GetCooldown(player: Player): number
	local runState = services.RunManager:GetRunState(player)
	if not runState then return 0 end
	local ability = Abilities[runState.AbilityId]
	return ability and ability.Cooldown * efficiency(runState) or 0
end

function AbilityService:Clear(player: Player)
	nextCast[player] = nil
end

return AbilityService
