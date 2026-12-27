--!strict
-- AbilityService
-- Executes class abilities on request, enforcing per-player cooldowns and
-- building the context the ability closures need (damage helper, enemy queries,
-- effect playback). Fires AbilityUsed so quests can track ability casts.

local Players = game:GetService("Players")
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

-- where each hero aims while an ability is still going (the client sends it
-- for a moment after a cast), so later shots and lunges follow the aim
local lastAim: { [Player]: { dir: Vector3, at: number } } = {}

function AbilityService:Init(s)
	services = s
	-- an aim can arrive outside a run, which Clear never sees
	Players.PlayerRemoving:Connect(function(player)
		task.defer(function() AbilityService:Clear(player) end)
	end)
end

local EARLY = 0.15 -- seconds a cast may come before its time

function AbilityService:HandleAim(player: Player, dir: any)
	if typeof(dir) ~= "Vector3" then return end
	local flat = Vector3.new(dir.X, 0, dir.Z)
	if flat ~= flat or flat.Magnitude < 0.01 then return end
	lastAim[player] = { dir = flat.Unit, at = os.clock() }
end

-- What an ability can do besides hitting things (see Shared/PathAbilities).
-- `free` gives the cast back: its mana and its cooldown.
local function pathTools(ctx: any, player: Player, runState: any, ability: any, free: (string?) -> (), ready: () -> ())
	local paths, combat = services.PathService, services.CombatService
	local color = ability.Color or (Classes[runState.ClassId] or {}).Color
	ctx.color = color
	ctx.summonPower = runState.Modifiers.SummonPower or 1
	ctx.me = { player = player, root = ctx.root }

	local function live(): boolean
		return ctx.root.Parent ~= nil and runState.Alive == true and not runState.Downed
			and services.RunManager:GetRunState(player) == runState
	end
	local floor = runState.Floor
	-- later, if the hero is still up and on the same floor
	ctx.after = function(t: number, fn: () -> ())
		task.delay(t, function()
			if live() and runState.Floor == floor then fn() end
		end)
	end
	-- again and again for `dur` seconds; `fn` returning true stops it early
	ctx.every = function(dur: number, tick: number, fn: (number) -> any)
		task.spawn(function()
			for i = 1, math.max(1, math.floor(dur / tick + 0.5)) do
				if not live() or runState.Floor ~= floor then return end
				if fn(i) then return end
				task.wait(tick)
			end
		end)
	end
	ctx.fx = function(kind: string, at: Vector3, opts: any?)
		local d = table.clone(opts or {})
		d.name, d.kind, d.cframe, d.color = "Path", kind, CFrame.new(at), color
		combat.PlayNear(at, d)
	end
	-- (`dist`: how far behind it takes off, for a move that carries the body)
	ctx.pose = function(name: string, dist: number?)
		combat.PlayNear(ctx.root.Position, { name = "Path", kind = "pose", pose = name, dist = dist, cframe = ctx.root.CFrame, userId = player.UserId })
	end
	ctx.moveTo = function(spot: Vector3, dir: Vector3) ctx.root.CFrame = CFrame.lookAt(spot, spot + dir) end
	ctx.canSee = function(enemy: Model): boolean
		local r = enemy.PrimaryPart
		return r ~= nil and services.EnemyService:HasLineOfSight(ctx.root.Position + Vector3.new(0, 1.5, 0), r.Position)
	end

	-- the hero and the friends in the same run near `at` (the hero's own spot)
	ctx.allies = function(radius: number, at: Vector3?): { any }
		local out = {}
		local from = at or ctx.root.Position
		for _, p in services.RunManager:Members(player) do
			local rs = services.RunManager:GetRunState(p)
			local root = Util.getRoot(p.Character)
			if rs and rs.Alive and not rs.Downed and root and (root.Position - from).Magnitude <= radius then
				table.insert(out, { player = p, root = root })
			end
		end
		return out
	end
	ctx.healHero = function(h: any, frac: number) paths:Heal(h.player, frac, runState) end
	ctx.wardHero = function(h: any, frac: number, dur: number) paths:Ward(h.player, frac, dur, runState) end
	ctx.buffHero = function(h: any, id: string, changes: any, dur: number) paths:Buff(h.player, id, changes, dur) end
	ctx.summon = function(kind: string, at: Vector3, opts: any)
		opts.color = opts.color or color
		return paths:Summon(player, runState, kind, at, opts)
	end

	ctx.mark = function(enemy: Model, bonus: number, dur: number) combat.Mark(enemy, bonus, dur) end
	ctx.dot = function(enemy: Model, total: number, dur: number, kind: string)
		combat.Dot(enemy, player, total * (runState.Modifiers.AbilityDamageMult or 1), dur, kind)
	end
	ctx.evade = function(dur: number) combat.Evade(player, dur) end
	-- the next hit within `dur` does nothing and calls `answer(from)`
	ctx.counter = function(dur: number, answer: (Vector3?) -> ())
		runState.Counter = { untilT = os.clock() + dur, answer = function(from) if live() then answer(from) end end }
	end
	-- a price in health; it never kills
	ctx.payHealth = function(frac: number)
		local hum = Util.getHumanoid(player.Character)
		if hum and hum.Health > 0 then hum.Health = math.max(1, hum.Health - hum.MaxHealth * frac) end
	end
	ctx.lamps = services.Lamps
	ctx.hunger = services.Hunger
	ctx.refund = free
	ctx.ready = ready
end

function AbilityService:HandleRequest(player: Player, aimDir: Vector3?, slot: number?)
	local runState = services.RunManager:GetRunState(player)
	if not runState or not runState.Alive or runState.Downed or services.UpgradeService:IsChoosing(player) then return end

	-- slot 1 is the hero's own ability; 2 and 3 are learned in the Soul Tree
	slot = (slot == 2 or slot == 3) and slot or 1
	local abilityId = slot == 1 and runState.AbilityId or (runState.ExtraAbilities or {})[slot - 1]
	local ability = abilityId and Abilities[abilityId]
	if not ability then return end

	local now = os.clock()
	nextCast[player] = nextCast[player] or {}
	local function tellCooldown(left: number)
		Net:Get(Net.Names.Notify):FireClient(player, {
			text = nil, cooldown = left, abilityName = ability.Name, kind = "ability", slot = slot,
		})
	end
	-- (a moment early is on time: two requests never take equally long to get here)
	local due = nextCast[player][slot] or 0
	if now < due - EARLY then tellCooldown(due - now) return end

	local root = Util.getRoot(player.Character)
	if not root or root.Anchored then return end -- (asleep or knocked out)

	-- mana cost: block the cast if the player can't afford it
	local cost = math.floor((ability.ManaCost or 0) * efficiency(runState) + 0.5)
	if cost > 0 and (runState.Mana or 0) < cost then
		Net:Get(Net.Names.Notify):FireClient(player, { text = "Not enough mana!", rarity = "Common", kind = "refused", slot = slot })
		return
	end
	runState.Mana = (runState.Mana or 0) - cost

	local cooldown = ability.Cooldown * ((runState.Modifiers and runState.Modifiers.AbilityCooldownMult) or 1) * efficiency(runState)
	nextCast[player][slot] = math.max(now, due) + cooldown

	local ctx: any
	ctx = {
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
				sure = opts and opts.sure,
			})
			services.BondService:Landed(player, ability.Id, target, amount * mult)
		end,
		slow = function(enemy, frac, dur) services.CombatService.Slow(enemy, frac, dur) end,
		stun = function(enemy, dur) services.CombatService.Stun(enemy, dur) end,
		bleed = function(enemy, total, dur) services.CombatService.Dot(enemy, player, total, dur or 3, "bleed") end,
		chain = function(enemy, amount, jumps) services.CombatService.Chain(enemy, player, amount, jumps) end,
		heal = function(frac)
			local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
			if hum and hum.Health > 0 then hum.Health = math.min(hum.MaxHealth, hum.Health + hum.MaxHealth * frac * (runState.Modifiers.HealPower or 1)) end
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
			local live = lastAim[player]
			if live and live.at > now + 0.05 then return live.dir end
			if aimDir then return aimDir end
			local d = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
			return d.Magnitude > 0.01 and d.Unit or Vector3.zAxis
		end,
		-- the point `dist` along `dir`, or just short of the first wall
		reach = function(from: Vector3, dir: Vector3, dist: number): Vector3
			local hit = workspace:Raycast(from, dir * (dist + 2), services.EnemyService:LOSParams())
			return from + dir * math.max(0, hit and math.min(dist, hit.Distance - 2) or dist)
		end,
		enemiesNear = function(pos, radius)
			services.Hazards:Sweep(player, pos, radius) -- (kegs and crystals within go off)
			return services.EnemyService:GetEnemiesNear(pos, radius)
		end,
		-- every client near animates the caster and draws the effect in the class colour
		playEffect = function(name, cframe, extra)
			local class = Classes[runState.ClassId]
			local d = { name = name, cframe = cframe, userId = player.UserId, color = class and class.Color, classId = runState.ClassId }
			if extra then for k, v in extra do d[k] = v end end
			services.CombatService.PlayNear(cframe and cframe.Position, d)
		end,
	}

	-- back to ready at once (a kill with Execution, or a cast that found nobody)
	local readied = false
	local function ready()
		readied = true
		nextCast[player][slot] = 0
		tellCooldown(0)
	end
	local function refund(why: string?)
		runState.Mana = math.min(runState.DerivedStats.MaxMana or 100, (runState.Mana or 0) + cost)
		ready()
		if why then Net:Get(Net.Names.Notify):FireClient(player, { text = why, rarity = "Common" }) end
	end
	pathTools(ctx, player, runState, ability, refund, ready)

	ability.Execute(ctx)
	-- (nothing done in the practice yard counts)
	if not runState.Practice then ServerEvents.AbilityUsed:Fire(player, ability.Id) end

	-- tell client the cooldown so the UI can show it
	if not readied then tellCooldown(cooldown) end
end

-- take `secs` off every ability still cooling down (auras)
function AbilityService:Shave(player: Player, secs: number)
	local casts = nextCast[player]
	if not casts then return end
	local now = os.clock()
	local any = false
	for slot, at in casts do
		if at > now then
			casts[slot] = at - secs
			any = true
		end
	end
	if any then Net:Get(Net.Names.Notify):FireClient(player, { kind = "shave", time = secs }) end
end

function AbilityService:GetCooldown(player: Player): number
	local runState = services.RunManager:GetRunState(player)
	if not runState then return 0 end
	local ability = Abilities[runState.AbilityId]
	return ability and ability.Cooldown * ((runState.Modifiers and runState.Modifiers.AbilityCooldownMult) or 1) * efficiency(runState) or 0
end

function AbilityService:Clear(player: Player)
	nextCast[player] = nil
	lastAim[player] = nil
end

return AbilityService
