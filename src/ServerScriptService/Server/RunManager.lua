local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Classes = require(ReplicatedStorage.Shared.Classes)
local Weapons = require(ReplicatedStorage.Shared.Weapons)
local Upgrades = require(ReplicatedStorage.Shared.Upgrades)
local Abilities = require(ReplicatedStorage.Shared.Abilities)
local Enemies = require(ReplicatedStorage.Shared.Enemies)
local Potions = require(ReplicatedStorage.Shared.Potions)
local Pacts = require(ReplicatedStorage.Shared.Pacts)
local Daily = require(ReplicatedStorage.Shared.Daily)
local MetaShop = require(ReplicatedStorage.Shared.MetaShop)
local RNG = require(ReplicatedStorage.Shared.RNG)
local Util = require(ReplicatedStorage.Shared.Util)
local Net = require(ReplicatedStorage.Shared.Net)
local ServerEvents = require(script.Parent.ServerEvents)
local RunManager = {}
local services
local runs: { [Player]: any } = {}
local arenaIndexCounter = 0
function RunManager:Init(s)
	services = s
	ServerEvents.EnemyDied:Connect(function(enemy, killer, info)
		RunManager:_onEnemyDied(enemy, killer, info)
	end)
end
function RunManager:GetRunState(player: Player)
	return runs[player]
end
function RunManager:GetFloorModel(player: Player): Model?
	local rs = runs[player]
	return rs and rs.Floor_ and rs.Floor_.model or nil
end
local selectedClass: { [Player]: string } = {}
local lastPlayedClass: { [Player]: string } = {}
local respawnToken: { [Player]: number } = {}
function RunManager:SetSelectedClass(player: Player, classId: string)
	local profile = services.DataService:Get(player)
	if not Classes[classId] then return end
	if profile and not profile.UnlockedClasses[classId] then
		Net:Get(Net.Names.Notify):FireClient(player, { text = "That hero is locked.", rarity = "Common" })
		return
	end
	selectedClass[player] = classId
	if profile then
		profile.SelectedClass = classId
		profile.HeroPicked = true
	end
	Net:Get(Net.Names.Notify):FireClient(player, { text = (Classes[classId].Name) .. " selected.", rarity = "Uncommon" })
	services.PlayerManager:ApplyHeroLook(player)
end
function RunManager:GetSelectedClass(player: Player): string
	local profile = services.DataService:Get(player)
	local saved = profile and profile.SelectedClass
	if not selectedClass[player] and saved and Classes[saved] and profile.UnlockedClasses[saved] then
		selectedClass[player] = saved
	end
	return selectedClass[player] or "Warrior"
end
-- ===== weapons =====
-- does this profile own the weapon for the class? (its starter always counts)
function RunManager:OwnsWeapon(profile, classId: string, weaponId: string): boolean
	local class = Classes[classId]
	if not class or not Weapons[weaponId] then return false end
	if class.StartingWeapon == weaponId then return true end
	local inv = profile and profile.Inventory and profile.Inventory[classId]
	return inv ~= nil and table.find(inv, weaponId) ~= nil
end
-- keep a found weapon in the class's armory (once per weapon)
function RunManager:AddWeapon(player: Player, classId: string, weaponId: string)
	local profile = services.DataService:Get(player)
	local w = Weapons[weaponId]
	if not profile or not w then return end
	profile.Inventory = profile.Inventory or {}
	profile.Inventory[classId] = profile.Inventory[classId] or {}
	local inv = profile.Inventory[classId]
	local isNew = table.find(inv, weaponId) == nil
	if isNew then table.insert(inv, weaponId) end
	Net:Get(Net.Names.Notify):FireClient(player, {
		text = ("Found: %s%s"):format(w.Name, isNew and " (added to your armory)" or ""), rarity = w.Rarity,
	})
end
-- seconds between attacks with the current weapon and attack speed; clients
-- pace the swing animation (and their attack requests) by it
function RunManager:PublishAttackInterval(runState)
	local char = runState.Player and runState.Player.Character
	local w = Weapons[runState.WeaponId]
	local speed = runState.DerivedStats and runState.DerivedStats.AttackSpeed
	if char and w and speed and speed > 0 then
		char:SetAttribute("AttackInterval", w.Cooldown / speed)
	end
end
-- swap the run's weapon (from loot or the shop)
function RunManager:EquipWeapon(player: Player, weaponId: string)
	local runState = runs[player]
	local w = Weapons[weaponId]
	if not runState or not w then return end
	services.DataService:Discover(player, "Weapons", weaponId)
	runState.WeaponId = weaponId
	if player.Character then
		player.Character:SetAttribute("WeaponGlow", Weapons[weaponId] and (Weapons[weaponId].Relic and "Relic" or Weapons[weaponId].Rarity) or nil)
		player.Character:SetAttribute("WeaponFamily", Weapons.familyOf(weaponId))
	end
	RunManager:PublishAttackInterval(runState)
	Net:Get(Net.Names.Notify):FireClient(player, { text = "Equipped: " .. w.Name, rarity = w.Rarity })
	RunManager:PushHUD(player)
	-- picking up a weapon whose set the run already holds evolves it at once
	RunManager:CheckEvolution(player)
end
-- a weapon whose family's set reaches EVOLVE_AT boons becomes its relic
function RunManager:CheckEvolution(player: Player)
	local runState = runs[player]
	if not runState or not runState.Alive then return end
	local evo = Weapons.evolutionOf(runState.WeaponId)
	if not evo then return end
	local have = Upgrades.tagCounts(runState.UpgradeStacks)[evo.Set] or 0
	if have < Weapons.EVOLVE_AT then return end
	local from = Weapons[runState.WeaponId]
	local into = Weapons[evo.Into]
	if not from or not into then return end
	RunManager:EquipWeapon(player, evo.Into)
	runState.Evolved = (runState.Evolved or 0) + 1
	Net:Get(Net.Names.Notify):FireClient(player, {
		text = ("%s evolves into %s!"):format(from.Name, into.Name), rarity = "Legendary",
	})
	Net:Get(Net.Names.PlayEffect):FireClient(player, { name = "SetBonus", color = into.Color })
end
local POTION_SLOTS = 5
function RunManager:GivePotion(player: Player, potionId: string): boolean
	local runState = runs[player]
	if not runState or not runState.Alive then return false end
	if not Potions[potionId] then return false end
	if #runState.Potions >= POTION_SLOTS then return false end
	table.insert(runState.Potions, potionId)
	Net:Get(Net.Names.Notify):FireClient(player, {
		text = "Found: " .. Potions[potionId].Name .. " (press " .. #runState.Potions .. ")",
		rarity = Potions[potionId].Rarity,
	})
	RunManager:PushHUD(player)
	return true
end
function RunManager:UsePotion(player: Player, slot: number)
	if true then return end -- potions are gone from the game
	local runState = runs[player]
	if not runState or not runState.Alive then return end
	local id = runState.Potions[slot]
	if not id then return end
	local potion = Potions[id]
	if not potion then return end
	table.remove(runState.Potions, slot)
	local hum = Util.getHumanoid(player.Character)
	if potion.HealPct and hum then
		hum.Health = math.min(hum.MaxHealth, hum.Health + hum.MaxHealth * potion.HealPct)
	end
	if potion.Buff then
		local b = potion.Buff
		local m = runState.Modifiers
		if m[b.Field] ~= nil then
			if b.Mult then m[b.Field] *= b.Mult end
			if b.Add then m[b.Field] += b.Add end
			RunManager:DeriveStats(runState)
			task.delay(b.Duration, function()
				if runs[player] ~= runState then return end
				if b.Mult then m[b.Field] /= b.Mult end
				if b.Add then m[b.Field] -= b.Add end
				if runState.Alive then RunManager:DeriveStats(runState) end
			end)
		end
	end
	Net:Get(Net.Names.Notify):FireClient(player, { text = potion.Name .. " used!", rarity = potion.Rarity })
	RunManager:PushHUD(player)
end
local function neutralModifiers()
	return {
		DamageMult = 1, MaxHealthMult = 1, MoveSpeedMult = 1, AttackSpeedMult = 1,
		CritChanceAdd = 0, CritMultAdd = 0, ArmorAdd = 0, Lifesteal = 0,
		ProjectilesAdd = 0, PierceAdd = 0, ExplodeOnKillChance = 0,
		ThornsPct = 0, DodgeChance = 0, XPMult = 1, GoldMult = 1,
		AbilityDamageMult = 1,
		MaxManaAdd = 0,
		BerserkerActive = false,
		KillHealPct = 0, AbilityCooldownMult = 1, ExtraChoices = 0,
		DamageReductionPct = 0, ExecuteBonus = 0,
		BurnChance = 0, ChillChance = 0, ChainChance = 0, BurnVuln = 0,
		-- the Soul Tree's passives
		RollCooldownMult = 1, ManaRegenMult = 1, LastStand = false, GeodeChanceMult = 1,
	}
end
local function applyMetaUpgrades(profile, modifiers): number
	local startLevel = 1
	for id, level in (profile.MetaLevels or {}) do
		local up = MetaShop[id]
		if not up or level <= 0 then continue end
		if up.Field == "StartingLevel" then
			startLevel += up.PerLevel * level
		elseif up.Field:sub(-4) == "Mult" then
			modifiers[up.Field] *= (1 + up.PerLevel * level)
		else
			modifiers[up.Field] += up.PerLevel * level
		end
	end
	return startLevel
end
function RunManager:DeriveStats(runState)
	local class = Classes[runState.ClassId]
	local base = class.BaseStats
	local mod = runState.Modifiers
	local lvl = runState.Level
	local stats = {
		MaxHealth = math.floor(base.MaxHealth * mod.MaxHealthMult * (1 + 0.04 * (lvl - 1))),
		Damage = base.Damage + (lvl - 1) * 1.0,
		DamageMult = mod.DamageMult,
		-- ceilings keep a stacked build fast but in control (and out of walls)
		MoveSpeed = base.MoveSpeed * math.min(GameConfig.MoveSpeedCap, mod.MoveSpeedMult),
		AttackSpeed = base.AttackSpeed * math.min(GameConfig.AttackSpeedCap, mod.AttackSpeedMult),
		CritChance = Util.clamp(base.CritChance + mod.CritChanceAdd, 0, GameConfig.CritChanceCap),
		CritMult = base.CritMult + mod.CritMultAdd,
		Armor = base.Armor + mod.ArmorAdd,
		MaxMana = 100 + (mod.MaxManaAdd or 0),
	}
	runState.DerivedStats = stats
	runState.Mana = math.min(runState.Mana or stats.MaxMana, stats.MaxMana)
	RunManager:PublishAttackInterval(runState)
	local hum = Util.getHumanoid(runState.Player.Character)
	if hum then
		local ratio = hum.MaxHealth > 0 and (hum.Health / hum.MaxHealth) or 1
		hum.MaxHealth = stats.MaxHealth
		hum.Health = math.clamp(stats.MaxHealth * ratio, 1, stats.MaxHealth)
		-- respect states that override movement: frozen while picking a boon
		local player = runState.Player
		if services.UpgradeService:IsChoosing(player) then
			hum.WalkSpeed = 0
		else
			hum.WalkSpeed = stats.MoveSpeed
		end
	end
end
function RunManager:StartRun(player: Player, classId: string, seed: number?, pactIds: any?, opts: any?)
	if runs[player] then return end
	local profile = services.DataService:Get(player)
	if not profile then return end
	local class = Classes[classId]
	if not class or not profile.UnlockedClasses[classId] then
		Net:Get(Net.Names.Notify):FireClient(player, { text = "That class is locked.", rarity = "Common" })
		return
	end
	-- the character may still be loading (just respawned) or dead and about to
	-- respawn: wait for a live one instead of silently not starting the run
	local character = player.Character
	local cur = character and Util.getHumanoid(character)
	if not character or not character.Parent or (cur and cur.Health <= 0) then
		character = player.CharacterAdded:Wait()
	end
	local hum = character:WaitForChild("Humanoid", 5) :: Humanoid?
	if not hum or not character:WaitForChild("HumanoidRootPart", 5) then return end
	if runs[player] or not player.Parent then return end
	-- the armory's pick for this class, if the profile still owns it
	local startWeapon = class.StartingWeapon
	local chosen = profile.EquippedWeapon and profile.EquippedWeapon[classId]
	if chosen and RunManager:OwnsWeapon(profile, classId, chosen) then startWeapon = chosen end
	local modifiers = neutralModifiers()
	local startLevel = applyMetaUpgrades(profile, modifiers)
	if services.SkillService then
		services.SkillService:ApplyToModifiers(profile, classId, modifiers)
	end
	-- the Soul Tree: stats and passives, and how far this hero's ability is ranked
	local abilityRank = services.SoulService and services.SoulService:ApplyToRun(profile, classId, modifiers) or 0
	-- the hero's worn armor and charm
	services.GearService:ApplyToRun(profile, classId, modifiers)
	arenaIndexCounter += 1
	local origin = Vector3.new(arenaIndexCounter * 1000, 200, 0)
	services.DataService:Discover(player, "Weapons", startWeapon)
	-- Daily Descent: today's shared seed; the first attempt of the day is ranked
	local daily = opts and opts.daily and Daily.day() or nil
	local dailyRanked = false
	if daily then
		seed = Daily.seedFor(daily)
		dailyRanked = profile.LastDailyRun ~= daily
		profile.LastDailyRun = daily -- set at the start, so quitting can't reroll it
	end
	local runState = {
		Player = player,
		ClassId = classId,
		WeaponId = startWeapon,
		AbilityId = services.MonetizationService and services.MonetizationService:AbilityFor(player, classId, class.Ability) or class.Ability,
		AbilityRank = abilityRank,
		ExtraAbilities = services.SoulService and services.SoulService:ExtraAbilities(profile, classId) or {},
		Level = startLevel,
		XP = 0,
		XPToNext = GameConfig.GetXPToLevel(startLevel),
		Gold = 0,
		Floor = 0,
		Seed = seed or RNG.new().Seed,
		Alive = true,
		Modifiers = modifiers,
		UpgradeStacks = {},
		Potions = {},
		DerivedStats = {},
		-- the record going in (BestFloor rises as the hero descends)
		StartBest = profile.BestFloor or 0,
		ArenaOrigin = origin,
		Floor_ = nil,
		BossFloorCleared = 0,
		Rerolls = 1,
		SetBonuses = {},
		Pacts = {},
		Heat = 0,
	}
	runState.Daily = daily
	runState.DailyRanked = dailyRanked
	-- Pacts of the Deep, once the hero has reached deep enough; the daily's
	-- featured pact applies to everyone
	if daily then
		runState.Pacts, runState.Heat = Pacts.sanitize({ Daily.pactFor(daily) })
		Net:Get(Net.Names.Notify):FireClient(player, {
			text = dailyRanked and ("Daily Descent · %s · ranked attempt"):format(Daily.label(daily))
			or "Daily Descent · practice (today's ranked attempt is spent)",
			rarity = "Epic",
		})
	elseif (profile.BestFloor or 0) >= Pacts.UNLOCK_FLOOR then
		runState.Pacts, runState.Heat = Pacts.sanitize(pactIds)
	end
	runs[player] = runState
	character:SetAttribute("WeaponGlow", Weapons[runState.WeaponId] and (Weapons[runState.WeaponId].Relic and "Relic" or Weapons[runState.WeaponId].Rarity) or nil)
	-- the client paces its roll by this (Tumbler shortens it)
	character:SetAttribute("RollCooldownMult", modifiers.RollCooldownMult ~= 1 and modifiers.RollCooldownMult or nil)
	character:SetAttribute("WeaponFamily", Weapons.familyOf(runState.WeaponId))
	character:SetAttribute("HeroOutfit", classId)
	character:SetAttribute("GearLook", services.GearService:LookFor(profile, classId))
	services.CosmeticService:Apply(player)
	RunManager:DeriveStats(runState)
	if hum then hum.Health = hum.MaxHealth end
	local diedConn
	diedConn = hum.Died:Connect(function()
		if diedConn then diedConn:Disconnect() end
		RunManager:EndRun(player, "death")
	end)
	runState._diedConn = diedConn
	for _ = 2, startLevel do
		services.UpgradeService:Offer(player, runState)
	end
	-- a Descent Key: start past a boss already beaten, with the levels and gold
	-- those floors would have given
	local deep = (not daily) and services.MonetizationService and services.MonetizationService:TakeDeepStart(player) or nil
	if deep then
		local skipped = deep - 1
		runState.Floor = skipped
		runState.BossFloorCleared = math.floor(skipped / 5)
		runState.Gold += skipped * 45
		-- about the level a run would have reached by then (GameConfig XP curve)
		local bonus = math.min(26, math.floor(skipped * 1.2 + 0.5))
		for _ = 1, bonus do
			runState.Level += 1
			services.UpgradeService:Offer(player, runState)
		end
		runState.XPToNext = GameConfig.GetXPToLevel(runState.Level)
		Net:Get(Net.Names.Notify):FireClient(player, {
			text = ("Descent Key: starting on <b>floor %d</b> with %d boons to choose."):format(deep, bonus), rarity = "Epic",
		})
	end
	ServerEvents.RunStarted:Fire(player, runState)
	if services.LightingController then services.LightingController:ApplyCave() end
	Net:Get(Net.Names.Notify):FireClient(player, {
		text = ("Run started — Seed %d"):format(runState.Seed), rarity = "Rare",
	})
	if runState.Heat > 0 then
		Net:Get(Net.Names.Notify):FireClient(player, {
			text = ("Pacts of the Deep — Heat %d  (+%d%% Echoes)"):format(runState.Heat, math.floor(Pacts.ECHO_PER_HEAT * runState.Heat * 100 + 0.5)),
			rarity = "Epic",
		})
	end
	RunManager:AdvanceFloor(player)
	RunManager:_startHUDLoop(player)
end
-- the deepest floor this hero has cleared; crossing a tenth floor gives them
-- a new home lobby (SanctuaryService.homeBand)
function RunManager:_noteCleared(player: Player, floor: number)
	local profile = services.DataService:Get(player)
	if not profile or floor <= 0 then return end
	local S = services.SanctuaryService
	local before = S and S.homeBand(profile) or 0
	profile.Cleared = math.max(profile.Cleared or 0, floor)
	local after = S and S.homeBand(profile) or 0
	if S and after > before then
		Net:Get(Net.Names.Notify):FireClient(player, {
			text = ("New home unlocked: <b>%s</b>. Between runs you'll return there now."):format(S.NAMES[after]),
			rarity = "Legendary",
		})
	end
end

function RunManager:AdvanceFloor(player: Player)
	local runState = runs[player]
	if not runState or not runState.Alive then return end
	if runState.Floor >= 1 then RunManager:_noteCleared(player, runState.Floor) end
	runState.Floor += 1
	if runState.Floor > 1 then runState.Rerolls = math.min(3, (runState.Rerolls or 0) + 1) end
	local floor = runState.Floor
	-- freeze the hero BEFORE the old floor goes: building the next one takes a
	-- moment, and a hero left standing on nothing fell into the void (and the
	-- fall net then put them back on the floor that no longer existed)
	runState.FloorToken = (runState.FloorToken or 0) + 1
	local heldRoot = Util.getRoot(player.Character)
	if heldRoot then
		heldRoot.Anchored = true
		heldRoot.AssemblyLinearVelocity = Vector3.zero
	end
	runState.SafeCFrame = nil
	local oldFloor = runState.Floor_
	runState.Floor_ = nil
	if oldFloor and oldFloor.model then
		oldFloor.model:Destroy()
	end
	services.RoomController:Stop(player)
	for _, enemy in game:GetService("CollectionService"):GetTagged("Enemy") do
		if enemy:GetAttribute("RunOwnerUserId") == player.UserId then enemy:Destroy() end
	end
	services.DropService:ClearForOwner(player.UserId)
	local floorData = services.FloorGenerator:Build(floor, runState.Seed, runState.ArenaOrigin)
	runState.Floor_ = floorData
	-- every 10 floors the exit room holds a rest site
	if RunManager.isRestFloor(floor) and not (floor == GameConfig.FinalFloor and not runState.Endless) then
		local exitRoom = floorData.rooms and floorData.rooms[floorData.exitRoomId]
		if exitRoom and exitRoom.center and floorData.model then
			RunManager:_buildRestSite(floorData.model, exitRoom.center)
		end
	end
	-- Last Stand comes back on every floor; a Soul Geode may have grown here
	runState.LastStandUsed = false
	if services.SoulService then services.SoulService:MaybeSpawnGeode(player, runState, floorData, floor) end
	-- each band of floors is a biome with its own fog and grade
	if services.LightingController then services.LightingController:ApplyCave(floor) end
	local root = Util.getRoot(player.Character)
	if root then
		-- hold the hero still until their device has the new floor: the client
		-- simulates its own character, and a slow connection would drop it
		-- straight through rooms that haven't arrived yet
		local token = runState.FloorToken
		root.Anchored = true
		root.AssemblyLinearVelocity = Vector3.zero
		root.CFrame = floorData.spawnCFrame
		runState.SafeCFrame = floorData.spawnCFrame
		task.delay(6, function() RunManager:FloorReady(player, token) end)
	end
	ServerEvents.FloorReached:Fire(player, floor)
	local profile = services.DataService:Get(player)
	if profile and floor > (profile.BestFloor or 0) then
		profile.BestFloor = floor
	end
	Net:Get(Net.Names.FloorChanged):FireClient(player, {
		floor = floor, isBoss = GameConfig.IsBossFloor(floor), rooms = floorData.roomCount,
	})
	task.wait(0.4)
	services.RoomController:StartFloor(player, floorData, floor)
end
function RunManager:_onEnemyDied(enemy: Model, killer: Player?, info)
	local ownerId = enemy:GetAttribute("RunOwnerUserId")
	if not ownerId then return end
	local owner = Players:GetPlayerByUserId(ownerId)
	if not owner then return end
	local runState = runs[owner]
	if not runState or not runState.Alive then return end
	local floorMult = 1 + (runState.Floor - 1) * GameConfig.RewardFloorGrowth
	local xp = math.floor((info.xp or 0) * floorMult * runState.Modifiers.XPMult)
	local gold = math.floor((info.gold or 0) * GameConfig.GoldScale * floorMult * runState.Modifiers.GoldMult * ((runState.Pacts and runState.Pacts.Lean) and 0.65 or 1))
	RunManager:_awardXP(owner, runState, xp)
	services.CombatService:OnKill(owner)
	services.DataService:Discover(owner, "Foes", enemy:GetAttribute("EnemyId"))
	services.GearService:OnKill(owner, runState.Floor, info)
	-- Sanguine set bonus: kills heal
	if (runState.Modifiers.KillHealPct or 0) > 0 then
		local hum = Util.getHumanoid(owner.Character)
		if hum and hum.Health > 0 then
			hum.Health = math.min(hum.MaxHealth, hum.Health + hum.MaxHealth * math.min(0.025, runState.Modifiers.KillHealPct))
		end
	end
	local dropPos = enemy.PrimaryPart and enemy.PrimaryPart.Position
	or (runState.Floor_ and runState.Floor_.rooms[runState.Floor_.spawnRoomId].center)
	if dropPos then
		services.DropService:SpawnDrops(owner.UserId, dropPos, gold, info.isBoss == true)
	end
	if info.isBoss then
		runState.BossFloorCleared += 1
		if services.SoulService then services.SoulService:OnBossKilled(owner, enemy:GetAttribute("EnemyId")) end
	end
	-- (potions are gone from the game: nothing drops them any more)
	-- weapon loot is rare and only ever for this hero's class. Its rarity
	-- follows the floor band (see Weapons.dropRank). It lands on the floor,
	-- where the player can equip it for this run, and it is kept in the
	-- class's armory either way.
	-- A boss alone can drop a relic: a unique Legendary with its own
	-- signature ability, one of each per class, at a 4% chance.
	local relicId = nil
	if info.isBoss and math.random() < 0.04 then
		local profile = services.DataService:Get(owner)
		local owned = {}
		for _, id in (profile and profile.Inventory and profile.Inventory[runState.ClassId]) or {} do owned[id] = true end
		relicId = Weapons.relicDropId(runState.ClassId, owned)
	end
	if relicId then
		RunManager:AddWeapon(owner, runState.ClassId, relicId)
		if dropPos then services.DropService:SpawnWeapon(owner.UserId, dropPos, relicId) end
		Net:Get(Net.Names.Notify):FireClient(owner, {
			text = ("<b>A relic!</b> %s fell from the boss."):format(Weapons[relicId].Name), rarity = "Legendary",
		})
	elseif math.random() < (info.isBoss and 0.35 or (info.isElite and 0.06 or 0.012)) then
		local rank = Weapons.dropRank(runState.Floor or 1, info.isBoss == true)
		local wid = Weapons.classDropId(runState.ClassId, rank)
		if wid then
			RunManager:AddWeapon(owner, runState.ClassId, wid)
			if dropPos then
				services.DropService:SpawnWeapon(owner.UserId, dropPos, wid)
			end
		end
	end
	services.RoomController:OnEnemyDied(owner, enemy)
end
function RunManager:_awardXP(player, runState, amount)
	if runState.Level >= GameConfig.MaxRunLevel then return end
	runState.XP += amount
	while runState.XP >= runState.XPToNext and runState.Level < GameConfig.MaxRunLevel do
		runState.XP -= runState.XPToNext
		runState.Level += 1
		runState.XPToNext = GameConfig.GetXPToLevel(runState.Level)
		RunManager:DeriveStats(runState)
		Net:Get(Net.Names.Notify):FireClient(player, { text = "Level " .. runState.Level .. "!", rarity = "Rare" })
		local r = Util.getRoot(player.Character)
		Net:Get(Net.Names.PlayEffect):FireAllClients({ name = "LevelUp", userId = player.UserId, cframe = r and r.CFrame })
		services.UpgradeService:Offer(player, runState)
	end
end
function RunManager:EndRun(player: Player, reason: string)
	local runState = runs[player]
	if not runState then return end
	runState.Alive = false
	if runState._diedConn then runState._diedConn:Disconnect() end
	local profile = services.DataService:Get(player)
	local echoes = 0
	if profile then
		echoes = runState.Floor * 12 + runState.Level * 6 + math.floor(runState.Gold / 8)
		echoes = math.floor(echoes * Pacts.echoMult(runState.Heat or 0))
		-- reaching the dawn is worth half again, plus a flat purse
		if runState.Won then echoes = math.floor(echoes * 1.5) + 300 end
		if runState.Daily and runState.DailyRanked then
			echoes = math.floor(echoes * Daily.ECHO_MULT)
			local best = profile.DailyBest
			if type(best) ~= "table" or best.day ~= runState.Daily then best = { day = runState.Daily, floor = 0 } end
			best.floor = math.max(best.floor, runState.Floor)
			profile.DailyBest = best
			services.DailyService:Submit(player, runState.Daily, runState.Floor)
		end
		-- the Echo Lantern pass
		if services.MonetizationService then
			echoes = math.floor(echoes * services.MonetizationService:EchoMult(player))
		end
		profile.Echoes += echoes
		if services.Analytics then services.Analytics:Echoes(player, echoes, "Gameplay", "RunReward") end
		if (runState.Heat or 0) > 0 and runState.Floor >= 15 then
			profile.BestHeat = math.max(profile.BestHeat or 0, runState.Heat)
		end
		profile.TotalRuns = (profile.TotalRuns or 0) + 1
		profile.LastRun = {
			floor = runState.Floor, class = runState.ClassId, reason = reason,
			killedBy = runState.LastHitBy, byBoss = runState.LastHitBoss,
			newBest = runState.Floor > (runState.StartBest or 0) and (profile.TotalRuns or 0) > 1,
			kills = runState.Kills or 0, gear = runState.GearFound or 0, heat = runState.Heat or 0,
		}
		if runState.Floor > (profile.BestFloor or 0) then
			profile.BestFloor = runState.Floor
		end
	end
	ServerEvents.RunEnded:Fire(player, { floor = runState.Floor, echoes = echoes })
	services.RoomController:Stop(player)
	if runState.Floor_ and runState.Floor_.model then
		runState.Floor_.model:Destroy()
	end
	for _, enemy in game:GetService("CollectionService"):GetTagged("Enemy") do
		if enemy:GetAttribute("RunOwnerUserId") == player.UserId then
			enemy:Destroy()
		end
	end
	services.CombatService:ClearPlayer(player)
	services.DropService:ClearForOwner(player.UserId)
	services.AbilityService:Clear(player)
	services.UpgradeService:Clear(player)
	services.SpecialRooms:Clear(player)
	Net:Get(Net.Names.RunEnded):FireClient(player, {
		floor = runState.Floor, level = runState.Level,
		gold = runState.Gold, echoes = echoes, seed = runState.Seed,
		reason = reason, gearFound = runState.GearFound or 0, daily = runState.Daily ~= nil, dailyRanked = runState.DailyRanked == true,
		boons = runState.UpgradeStacks, classId = runState.ClassId,
		killedBy = reason ~= "victory" and runState.LastHitBy or nil,
		won = runState.Won == true,
		newBest = runState.Floor > (runState.StartBest or 0) and (runState.StartBest or 0) > 0,
		prevBest = runState.StartBest or 0,
	})
	runs[player] = nil
	services.DataService:Save(player)
	services.PlayerManager:SyncProfile(player)
	lastPlayedClass[player] = runState and runState.ClassId or selectedClass[player]
	local token = os.clock()
	respawnToken[player] = token
	task.delay(45, function()
		if player.Parent and respawnToken[player] == token and not runs[player] then
			respawnToken[player] = nil
			services.PlayerManager:SendToHub(player, true)
		end
	end)
end
-- the final boss is down and the hero stands at the last door
function RunManager:ReachDawn(player: Player)
	local runState = runs[player]
	if not runState or not runState.Alive then return end
	RunManager:_noteCleared(player, runState.Floor)
	if not runState.Won then
		runState.Won = true
		local profile = services.DataService:Get(player)
		if profile then
			profile.Wins = (profile.Wins or 0) + 1
			profile.WinsByClass = profile.WinsByClass or {}
			profile.WinsByClass[runState.ClassId] = (profile.WinsByClass[runState.ClassId] or 0) + 1
		end
		if services.Analytics then services.Analytics:Custom(player, "Victory", runState.Floor) end
	end
	runState.AwaitingDawn = true
	Net:Get(Net.Names.ShowDawn):FireClient(player, { floor = runState.Floor })
end

function RunManager:HandleDawnChoice(player: Player, choice: string)
	local runState = runs[player]
	if not runState or not runState.Alive or not runState.AwaitingDawn then return end
	runState.AwaitingDawn = false
	if choice == "endless" then
		runState.Endless = true
		Net:Get(Net.Names.Notify):FireClient(player, {
			text = "Beyond the Dusk: the dark goes on, and so do you. Your victory is already counted.", rarity = "Legendary",
		})
		services.RoomController:Stop(player)
		RunManager:AdvanceFloor(player)
	else
		RunManager:EndRun(player, "victory")
	end
end

function RunManager:HandleRespawnChoice(player: Player, choice: string)
	if runs[player] then return end
	respawnToken[player] = nil
	-- after a death the only way out is the castle (no instant restart)
	services.PlayerManager:SendToHub(player, true)
end
function RunManager:PushHUD(player: Player)
	local runState = runs[player]
	if not runState then return end
	local hum = Util.getHumanoid(player.Character)
	local profile = services.DataService:Get(player)
	Net:Get(Net.Names.UpdateHUD):FireClient(player, {
		health = hum and math.floor(hum.Health) or 0,
		maxHealth = hum and math.floor(hum.MaxHealth) or 0,
		mana = math.floor(runState.Mana or 0),
		maxMana = math.floor((runState.DerivedStats and runState.DerivedStats.MaxMana) or 100),
		level = runState.Level,
		xp = math.floor(runState.XP),
		xpToNext = runState.XPToNext,
		gold = runState.Gold,
		floor = runState.Floor,
		classId = runState.ClassId,
		weaponName = (Weapons[runState.WeaponId] or {}).Name,
		weaponRarity = (Weapons[runState.WeaponId] or {}).Rarity,
		build = Upgrades.tagCounts(runState.UpgradeStacks),
		boons = runState.UpgradeStacks,
		evolution = (function()
			local evo = Weapons.evolutionOf(runState.WeaponId)
			if not evo then return nil end
			local set = Upgrades.Sets[evo.Set]
			return {
				set = evo.Set, setName = set and set.Name or evo.Set,
				have = Upgrades.tagCounts(runState.UpgradeStacks)[evo.Set] or 0,
				need = Weapons.EVOLVE_AT, into = (Weapons[evo.Into] or {}).Name,
			}
		end)(),
		rerolls = runState.Rerolls,
		abilityName = (Abilities[runState.AbilityId] or {}).Name,
		extraAbilities = (function()
			local out = {}
			for i, id in runState.ExtraAbilities or {} do
				local a = Abilities[id]
				table.insert(out, { slot = i + 1, id = id, name = a and a.Name or id })
			end
			return out
		end)(),
		abilityCooldown = services.AbilityService:GetCooldown(player),
		enemiesRemaining = services.RoomController:CurrentRoomEnemies(player),
		seed = runState.Seed,
		echoes = profile and profile.Echoes or 0,
		potions = (function()
			local out = {}
			for _, pid in runState.Potions do
				local p = Potions[pid]
				if p then table.insert(out, { id = pid, name = p.Name, color = p.Color }) end
			end
			return out
		end)(),
	})
end
-- the client says the floor under it has loaded (or the 6s fallback fires)
function RunManager:FloorReady(player: Player, token: number?)
	local rs = runs[player]
	if rs and token and token ~= rs.FloorToken then return end
	local root = Util.getRoot(player.Character)
	if root and root.Anchored then
		root.Anchored = false
	end
end
-- the safety net: a hero who falls out of the floor is put back where they
-- last stood
local function catchFall(player: Player, rs)
	local fd = rs.Floor_
	local char = player.Character
	local root = Util.getRoot(char)
	if not fd or not fd.spawnCFrame or not root or root.Anchored then return end
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then return end
	if root.Position.Y < fd.spawnCFrame.Position.Y - 50 then
		local fellAt = root.Position
		root.AssemblyLinearVelocity = Vector3.zero
		root.CFrame = rs.SafeCFrame or fd.spawnCFrame
		rs.Falls = (rs.Falls or 0) + 1
		local safe = (rs.SafeCFrame or fd.spawnCFrame).Position
		warn(("[RunManager] caught %s falling on floor %d (fall %d) at %d,%d -> back to %d,%d,%d"):format(
			player.Name, rs.Floor or 0, rs.Falls, fellAt.X, fellAt.Z, safe.X, safe.Y, safe.Z))
		if services.Analytics then services.Analytics:Custom(player, "FellThroughFloor", rs.Floor or 0) end
	elseif hum.FloorMaterial ~= Enum.Material.Air then
		rs.SafeCFrame = root.CFrame + Vector3.new(0, 2, 0)
	end
end
function RunManager:_startHUDLoop(player: Player)
	task.spawn(function()
		while runs[player] do
			local rs = runs[player]
			catchFall(player, rs)
			if rs and rs.DerivedStats then
				local maxMana = rs.DerivedStats.MaxMana or 100
				rs.Mana = math.min(maxMana, (rs.Mana or maxMana) + 2 * (rs.Modifiers.ManaRegenMult or 1))
			end
			RunManager:PushHUD(player)
			task.wait(0.2)
		end
	end)
end
function RunManager:PlayEffectAll(name: string, cframe: CFrame)
	Net:Get(Net.Names.PlayEffect):FireAllClients({ name = name, cframe = cframe })
end


-- ===== rest sites and saved runs =====
-- Every 10 floors (10, 20, 30...) the exit door is a rest site: keep going,
-- or return to that depth's lobby with the run saved in the profile.
-- RunManager:SuspendRun / ResumeRun / AbandonSavedRun. While a run is saved
-- the castle's upgrades are locked (RunManager:UpgradesLocked).

function RunManager.isRestFloor(floor: number): boolean
	return floor > 0 and floor % 10 == 0
end

-- run-only values that are not saved (instances, timers, per-floor state)
local NOT_SAVED = {
	Player = true, ArenaOrigin = true, Floor_ = true, DerivedStats = true, SafeCFrame = true,
	FloorToken = true, DownToken = true, Downed = true, Buying = true, AwaitingDawn = true,
	AwaitingRest = true, Alive = true,
}
-- a copy that a DataStore can hold: numbers, strings, booleans and tables of them
local function storable(v, depth: number): any
	local t = typeof(v)
	if t == "number" then
		if v ~= v then return nil end
		return math.clamp(v, -1e12, 1e12)
	elseif t == "string" or t == "boolean" then
		return v
	elseif t == "table" and depth < 6 then
		local out = {}
		local n = #v
		for k, x in v do
			local kt = typeof(k)
			-- a DataStore table is a list or a dictionary, never both
			if (n == 0 and kt == "string") or (n > 0 and kt == "number" and k >= 1 and k <= n and k % 1 == 0) then
				local c = storable(x, depth + 1)
				if c ~= nil then out[k] = c end
			end
		end
		return out
	end
	return nil
end

function RunManager:GetSavedRun(player: Player)
	local profile = services.DataService:Get(player)
	local saved = profile and profile.SavedRun
	return type(saved) == "table" and saved or nil
end

-- the castle's upgrades wait until a saved run is finished
function RunManager:UpgradesLocked(player: Player, quiet: boolean?): boolean
	if not RunManager:GetSavedRun(player) then return false end
	if not quiet then
		Net:Get(Net.Names.Notify):FireClient(player, {
			text = "You have a saved run. Resume it or abandon it before upgrading or starting another.", rarity = "Common",
		})
	end
	return true
end

-- a campfire with bedrolls in the exit room of a rest floor
function RunManager:_buildRestSite(parent: Instance, center: Vector3)
	local site = Instance.new("Model")
	site.Name = "RestSite"
	local function part(props)
		local p = Instance.new("Part")
		p.Anchored = true
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		for k, v in props do (p :: any)[k] = v end
		p.Parent = site
		return p
	end
	-- find the floor under the room's centre
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { parent }
	local hit = workspace:Raycast(center + Vector3.new(0, 30, 0), Vector3.new(0, -80, 0), params)
	local base = hit and hit.Position or center
	local o = CFrame.new(base)
	part({ Name = "Stones", Shape = Enum.PartType.Cylinder, Size = Vector3.new(1, 7, 7), CanCollide = false,
		CFrame = o * CFrame.new(0, 0.5, 0) * CFrame.Angles(0, 0, math.rad(90)), Material = Enum.Material.Cobblestone, Color = Color3.fromRGB(96, 90, 86) })
	local fire = part({ Name = "Embers", Size = Vector3.new(2.4, 1, 2.4), CanCollide = false, CFrame = o * CFrame.new(0, 1.1, 0),
		Material = Enum.Material.Neon, Color = Color3.fromRGB(255, 130, 40) })
	local f = Instance.new("Fire"); f.Color = Color3.fromRGB(255, 150, 50); f.SecondaryColor = Color3.fromRGB(200, 60, 20); f.Size = 6; f.Parent = fire
	local l = Instance.new("PointLight"); l.Color = Color3.fromRGB(255, 170, 90); l.Range = 30; l.Brightness = 2; l.Parent = fire
	for i = 1, 3 do
		local a = i * math.pi * 2 / 3
		part({ Name = "Bedroll", Size = Vector3.new(3, 0.6, 6), CanCollide = false,
			CFrame = o * CFrame.new(math.cos(a) * 7, 0.3, math.sin(a) * 7) * CFrame.Angles(0, -a, 0),
			Material = Enum.Material.Fabric, Color = ({ Color3.fromRGB(130, 56, 44), Color3.fromRGB(64, 90, 66), Color3.fromRGB(110, 92, 58) })[i] })
	end
	site.Parent = parent
end

-- the hero reached the exit of floor 10, 20, 30...: ask what next
function RunManager:OfferRest(player: Player)
	local runState = runs[player]
	if not runState or not runState.Alive or runState.AwaitingRest then return end
	runState.AwaitingRest = true
	-- the rest site lives up to its name, a little
	if not runState.Rested or runState.Rested < runState.Floor then
		runState.Rested = runState.Floor
		local hum = Util.getHumanoid(player.Character)
		if hum and hum.Health > 0 then hum.Health = math.min(hum.MaxHealth, hum.Health + hum.MaxHealth * 0.25) end
	end
	local band = services.SanctuaryService.bandFor(runState.Floor)
	Net:Get(Net.Names.RestOffer):FireClient(player, {
		floor = runState.Floor, lobby = services.SanctuaryService.NAMES[band],
	})
end

function RunManager:HandleRestChoice(player: Player, choice: string)
	local runState = runs[player]
	if not runState or not runState.Alive or not runState.AwaitingRest then return end
	runState.AwaitingRest = false
	if choice == "continue" then
		services.RoomController:Stop(player)
		RunManager:AdvanceFloor(player)
	elseif choice == "lobby" then
		RunManager:SuspendRun(player)
	end
	-- "stay": the panel closed; walking back to the door asks again
end

-- tear down what a run has in the world (floor, foes, drops, timers)
local function clearRunWorld(player: Player, runState)
	services.RoomController:Stop(player)
	if runState.Floor_ and runState.Floor_.model then runState.Floor_.model:Destroy() end
	for _, enemy in game:GetService("CollectionService"):GetTagged("Enemy") do
		if enemy:GetAttribute("RunOwnerUserId") == player.UserId then enemy:Destroy() end
	end
	services.CombatService:ClearPlayer(player)
	services.DropService:ClearForOwner(player.UserId)
	services.AbilityService:Clear(player)
	services.UpgradeService:Clear(player)
	services.SpecialRooms:Clear(player)
end

local function snapshot(runState, player: Player)
	local saved = {}
	for k, v in runState do
		if typeof(k) == "string" and not NOT_SAVED[k] and k:sub(1, 1) ~= "_" then
			local c = storable(v, 0)
			if c ~= nil then saved[k] = c end
		end
	end
	local hum = Util.getHumanoid(player.Character)
	saved.HealthFrac = (hum and hum.MaxHealth > 0) and math.clamp(hum.Health / hum.MaxHealth, 0.05, 1) or 1
	-- boons still waiting to be picked come back on resume
	saved.OwedBoons = services.UpgradeService:OwedCount(player)
	saved.SavedAt = os.time()
	return saved
end

function RunManager:SuspendRun(player: Player)
	local runState = runs[player]
	local profile = services.DataService:Get(player)
	if not runState or not profile then return end
	-- resting at a camp means the floor was cleared
	RunManager:_noteCleared(player, runState.Floor)
	profile.SavedRun = snapshot(runState, player)
	if runState._diedConn then runState._diedConn:Disconnect() end
	runState.Alive = false
	clearRunWorld(player, runState)
	runs[player] = nil
	lastPlayedClass[player] = runState.ClassId
	services.DataService:Save(player)
	services.PlayerManager:SyncProfile(player)
	local root = Util.getRoot(player.Character)
	if root then root.Anchored = false end
	Net:Get(Net.Names.Notify):FireClient(player, {
		text = ("Run saved at floor %d. Resume it here whenever you're ready, even after leaving the game."):format(runState.Floor),
		rarity = "Epic",
	})
	services.SanctuaryService:SendTo(player, services.SanctuaryService.bandFor(runState.Floor))
end

-- rebuild a live run from the saved one (shared by resume and abandon)
local function restore(player: Player, saved)
	local runState = table.clone(saved)
	runState.Player = player
	runState.Alive = true
	runState.DerivedStats = {}
	runState.Modifiers = runState.Modifiers or neutralModifiers()
	runState.UpgradeStacks = runState.UpgradeStacks or {}
	runState.Potions = runState.Potions or {}
	runState.SetBonuses = runState.SetBonuses or {}
	runState.Pacts = runState.Pacts or {}
	runState.HealthFrac = nil
	runState.SavedAt = nil
	runState.Disconnected = nil
	runState.OwedBoons = nil
	arenaIndexCounter += 1
	runState.ArenaOrigin = Vector3.new(arenaIndexCounter * 1000, 200, 0)
	return runState
end

function RunManager:ResumeRun(player: Player)
	if runs[player] then return end
	local profile = services.DataService:Get(player)
	local saved = RunManager:GetSavedRun(player)
	if not profile or not saved then return end
	local character = player.Character
	local hum = character and Util.getHumanoid(character)
	if not character or not hum or hum.Health <= 0 then return end
	local runState = restore(player, saved)
	local frac = saved.HealthFrac or 1
	profile.SavedRun = nil
	runs[player] = runState
	selectedClass[player] = runState.ClassId
	local w = Weapons[runState.WeaponId]
	character:SetAttribute("WeaponGlow", w and (w.Relic and "Relic" or w.Rarity) or nil)
	character:SetAttribute("RollCooldownMult", runState.Modifiers.RollCooldownMult ~= 1 and runState.Modifiers.RollCooldownMult or nil)
	character:SetAttribute("WeaponFamily", Weapons.familyOf(runState.WeaponId))
	character:SetAttribute("HeroOutfit", runState.ClassId)
	character:SetAttribute("GearLook", services.GearService:LookFor(profile, runState.ClassId))
	services.CosmeticService:Apply(player)
	RunManager:DeriveStats(runState)
	hum.Health = math.max(1, hum.MaxHealth * frac)
	local diedConn
	diedConn = hum.Died:Connect(function()
		if diedConn then diedConn:Disconnect() end
		RunManager:EndRun(player, "death")
	end)
	runState._diedConn = diedConn
	if services.LightingController then services.LightingController:ApplyCave(runState.Floor + 1) end
	Net:Get(Net.Names.Notify):FireClient(player, {
		text = ("The descent resumes: floor %d."):format(runState.Floor + 1), rarity = "Rare",
	})
	RunManager:AdvanceFloor(player)
	RunManager:_startHUDLoop(player)
	-- level-ups that were waiting when the run was saved
	local owed = math.min(30, saved.OwedBoons or 0)
	if owed > 0 then
		task.delay(1.5, function()
			if runs[player] ~= runState then return end
			for _ = 1, owed do services.UpgradeService:Offer(player, runState) end
		end)
	end
end

-- give the saved run up: it ends as if it ended there, Echoes and all
function RunManager:AbandonSavedRun(player: Player)
	if runs[player] then return end
	local profile = services.DataService:Get(player)
	local saved = RunManager:GetSavedRun(player)
	if not profile or not saved then return end
	profile.SavedRun = nil
	runs[player] = restore(player, saved)
	RunManager:EndRun(player, "abandoned")
end
function RunManager:CleanupPlayer(player: Player)
	if runs[player] then
		if not RunManager:SaveRunOnLeave(player) then
			RunManager:EndRun(player, "leave")
		end
	end
end

-- Leaving mid-run keeps the run: it's saved at the start of the floor the
-- hero was on, and rejoining puts them straight back there. (A hero who is
-- down and waiting on a revive has lost the fight: that run ends.)
function RunManager:SaveRunOnLeave(player: Player): boolean
	local runState = runs[player]
	local profile = services.DataService:Get(player)
	if not runState or not profile or not runState.Alive or runState.Downed or runState.Won then return false end
	local saved = snapshot(runState, player)
	saved.Floor = math.max(0, (runState.Floor or 1) - 1)
	saved.Disconnected = true
	profile.SavedRun = saved
	if runState._diedConn then runState._diedConn:Disconnect() end
	runState.Alive = false
	pcall(clearRunWorld, player, runState)
	runs[player] = nil
	return true
end
return RunManager