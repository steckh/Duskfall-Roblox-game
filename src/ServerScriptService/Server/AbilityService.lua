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

local AbilityService = {}
local services

local nextCast: { [Player]: number } = {}

function AbilityService:Init(s)
	services = s
end

function AbilityService:HandleRequest(player: Player)
	local runState = services.RunManager:GetRunState(player)
	if not runState or not runState.Alive then return end

	local ability = Abilities[runState.AbilityId]
	if not ability then return end

	local now = os.clock()
	local cd = nextCast[player]
	if cd and now < cd then return end

	local root = Util.getRoot(player.Character)
	if not root then return end

	-- mana cost: block the cast if the player can't afford it
	local cost = ability.ManaCost or 0
	if cost > 0 and (runState.Mana or 0) < cost then
		Net:Get(Net.Names.Notify):FireClient(player, { text = "Not enough mana!", rarity = "Common" })
		return
	end
	runState.Mana = (runState.Mana or 0) - cost

	local cooldown = ability.Cooldown * ((runState.Modifiers and runState.Modifiers.AbilityCooldownMult) or 1)
	nextCast[player] = now + cooldown

	local ctx = {
		player = player,
		character = player.Character,
		root = root,
		runState = runState,
		damage = function(target, amount, knockFrom)
			local mult = (runState.Modifiers and runState.Modifiers.AbilityDamageMult) or 1
			services.CombatService:ApplyDamageToEnemy(target, amount * mult, {
				attacker = player, knockFrom = knockFrom, knockback = 20,
			})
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
		text = nil, cooldown = cooldown, abilityName = ability.Name, kind = "ability",
	})
end

function AbilityService:GetCooldown(player: Player): number
	local runState = services.RunManager:GetRunState(player)
	if not runState then return 0 end
	local ability = Abilities[runState.AbilityId]
	return ability and ability.Cooldown or 0
end

function AbilityService:Clear(player: Player)
	nextCast[player] = nil
end

return AbilityService
