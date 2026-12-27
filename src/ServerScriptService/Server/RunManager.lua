local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Classes = require(ReplicatedStorage.Shared.Classes)
local Weapons = require(ReplicatedStorage.Shared.Weapons)
local HeroLooks = require(ReplicatedStorage.Shared.HeroLooks)
local Upgrades = require(ReplicatedStorage.Shared.Upgrades)
local Abilities = require(ReplicatedStorage.Shared.Abilities)
local Enemies = require(ReplicatedStorage.Shared.Enemies)
local Potions = require(ReplicatedStorage.Shared.Potions)
local Pacts = require(ReplicatedStorage.Shared.Pacts)
local Prestige = require(ReplicatedStorage.Shared.Prestige)
local Daily = require(ReplicatedStorage.Shared.Daily)
local Contests = require(ReplicatedStorage.Shared.Contests)
local Lessons = require(ReplicatedStorage.Shared.Lessons)
local MetaShop = require(ReplicatedStorage.Shared.MetaShop)
local YardRules = require(ReplicatedStorage.Shared.YardRules)
local RNG = require(ReplicatedStorage.Shared.RNG)
local Util = require(ReplicatedStorage.Shared.Util)
local Net = require(ReplicatedStorage.Shared.Net)
local Stairs = require(ReplicatedStorage.Shared.Stairs)
local ServerEvents = require(script.Parent.ServerEvents)
local RunManager = {}
local services
local runs: { [Player]: any } = {}
-- Every run has its own plot of the world. A deep floor of 12 rooms can wander
-- about 1,800 studs from its first one, so plots stand far enough apart that no
-- two can touch, and a finished run's plot is used again: far from the centre
-- of the world, movement gets jittery.
local PLOT = 4000
local PLOTS_ACROSS = 4
function RunManager:Init(s)
	services = s
	ServerEvents.EnemyDied:Connect(function(enemy, killer, info)
		RunManager:_onEnemyDied(enemy, killer, info)
	end)
end

-- ===== shared runs =====
-- A run belongs to a group: one hero alone, or a party on the same floor.
-- Each hero keeps their own runState (class, boons, gold, level); the group
-- shares the floor, its rooms, its foes and its loose gold. Foes, orbs and
-- geodes carry the group's Id: the hero's UserId for a solo run, a negative
-- number for a party's (so it can't clash with a solo run started later).
local groups: { [number]: any } = {}
local partyRuns = 0
local starting: { [Player]: boolean } = {}

-- plots lent out for a camp under raid (CampRaids)
local borrowed: { [number]: boolean } = {}
local function plotOrigin(plot: number): Vector3
	return Vector3.new((1 + plot % PLOTS_ACROSS) * PLOT, 200, plot // PLOTS_ACROSS * PLOT)
end
function RunManager:TakePlot(): (number, Vector3)
	local taken = table.clone(borrowed)
	for _, g in groups do taken[g.Plot] = true end
	local plot = 0
	while taken[plot] do plot += 1 end
	borrowed[plot] = true
	return plot, plotOrigin(plot)
end
function RunManager:GivePlot(plot: number)
	borrowed[plot] = nil
end

local function newGroup(leader: Player, coop: boolean)
	local id = leader.UserId
	if coop then
		partyRuns += 1
		id = -partyRuns
	end
	local taken = {}
	for _, other in groups do taken[other.Plot] = true end
	for plot in borrowed do taken[plot] = true end
	local plot = 0
	while taken[plot] do plot += 1 end
	local g = {
		Id = id, Coop = coop, Members = {} :: { Player },
		Plot = plot, Origin = plotOrigin(plot),
		Vote = nil :: any, AdvancingUntil = 0,
	}
	groups[id] = g
	return g
end

local function living(g): { Player }
	local out = {}
	for _, p in g.Members do
		local rs = runs[p]
		if rs and rs.Alive and rs.Group == g then table.insert(out, p) end
	end
	return out
end

-- everyone alive in the player's run, themselves included
function RunManager:Members(player: Player): { Player }
	local rs = runs[player]
	return rs and rs.Group and living(rs.Group) or {}
end
-- the heroes who own a foe, an orb or a geode, by the id it carries
function RunManager:MembersOf(id: number?): { Player }
	local g = id and groups[id]
	return g and living(g) or {}
end
-- the id of every run in this server
function RunManager:RunIds(): { number }
	local out = {}
	for id in groups do table.insert(out, id) end
	return out
end
-- is this run between two floors, or voting to leave one?
function RunManager:IsMoving(player: Player): boolean
	local rs = runs[player]
	local g = rs and rs.Group
	return g == nil or g.Vote ~= nil or os.clock() < g.AdvancingUntil
end
function RunManager:OwnerOf(id: number?): Player?
	return RunManager:MembersOf(id)[1]
end
function RunManager:RunId(player: Player): number
	local rs = runs[player]
	return rs and rs.Group and rs.Group.Id or player.UserId
end
function RunManager:IsCoop(player: Player): boolean
	local rs = runs[player]
	return rs ~= nil and rs.Group ~= nil and rs.Group.Coop == true
end
-- friends in the run who are still on their feet
function RunManager:StandingAllies(player: Player): number
	local n = 0
	for _, p in RunManager:Members(player) do
		if p ~= player and not runs[p].Downed then n += 1 end
	end
	return n
end

-- nobody left standing: the downed have no one to wait for
function RunManager:CheckWipe(g)
	if not g or not g.Coop then return end
	local list = living(g)
	for _, p in list do
		if not runs[p].Downed then return end
	end
	for _, p in list do
		local rs = runs[p]
		if rs and rs.Downed then services.CombatService:OnWipe(p, rs) end
	end
end

-- Moving on together: a hero alone goes at once. In a party the first to ask
-- starts a countdown; everyone goes when all have agreed or time is up.
-- On a floor with two stairs the same countdown is a vote on which one to take
-- (rules: Stairs.decide), and heroes may change their mind until it is over.
local VOTE_TIME = 20

local function votersOf(g, v): { Stairs.Voter }
	local out = {}
	for _, p in living(g) do table.insert(out, { pick = v.yes[p], downed = runs[p].Downed == true }) end
	return out
end
-- the counts on everyone's panel, sent when they changed
local function showStairs(g, v)
	local lit, dark, of = Stairs.tally(votersOf(g, v))
	for _, p in living(g) do
		local key = ("%d/%d/%d/%s"):format(lit, dark, of, tostring(v.yes[p]))
		if v.told[p] ~= key then
			v.told[p] = key
			Net:Get(Net.Names.StairVote):FireClient(p, {
				lit = lit, dark = dark, of = of, mine = v.yes[p], left = math.max(0, math.ceil(v.endsAt - os.clock())),
			})
		end
	end
end
local function checkStairs(g, v, timeUp: boolean)
	if g.Vote ~= v then return end
	local voters = votersOf(g, v)
	local way = Stairs.decide(voters, timeUp)
	if not way and not timeUp and not Stairs.isOff(voters) then showStairs(g, v) return end
	g.Vote = nil
	local list = living(g)
	for _, p in list do
		Net:Get(Net.Names.StairVote):FireClient(p, { over = true })
		if way and #list > 1 then
			Net:Get(Net.Names.Notify):FireClient(p, { text = ("The party takes the <b>%s stair</b>."):format(way), rarity = "Rare" })
		end
	end
	if way then task.spawn(v.go, list[1], way) end
end
local function voteStairs(g, player: Player, go: (Player, string?) -> (), stair: string)
	local v = g.Vote
	if not v then
		v = { yes = {}, go = go, stairs = true, told = {}, endsAt = os.clock() + VOTE_TIME }
		g.Vote = v
		for _, p in living(g) do
			if p == player then continue end
			Net:Get(Net.Names.Notify):FireClient(p, {
				text = ("<b>%s</b> is at the %s stair. Go to the one you want: you all leave in %d seconds."):format(player.DisplayName, stair, VOTE_TIME),
				rarity = "Rare",
			})
		end
		-- looked at twice a second as well, so a hero who falls, rises or leaves in
		-- the middle of it never holds the others up
		task.spawn(function()
			while g.Vote == v and os.clock() < v.endsAt do
				task.wait(0.5)
				checkStairs(g, v, false)
			end
			checkStairs(g, v, true)
		end)
	end
	v.yes[player] = stair
	checkStairs(g, v, false)
end

local function checkVote(g)
	local v = g.Vote
	if not v then return end
	if v.stairs then checkStairs(g, v, false) return end
	local list = living(g)
	-- everyone who asked to go has left: the others were never asked
	local asked = false
	for _, p in list do asked = asked or v.yes[p] == true end
	if not asked then
		g.Vote = nil
		return
	end
	for _, p in list do
		if not v.yes[p] and not runs[p].Downed then return end
	end
	g.Vote = nil
	if list[1] then task.spawn(v.go, list[1]) end
end
-- something came up (a trial): nobody goes anywhere now
function RunManager:CallOffVote(player: Player)
	local rs = runs[player]
	local v = rs and rs.Group and rs.Group.Vote
	if not v then return end
	rs.Group.Vote = nil
	if not v.stairs then return end
	for _, p in living(rs.Group) do Net:Get(Net.Names.StairVote):FireClient(p, { over = true }) end
end
-- What this floor has already paid the hero (a chest, the boss, a geode). A run cut
-- off by leaving the game comes back to the start of the same floor, and the same
-- seed builds the same rooms: they don't pay twice.
function RunManager:Paid(player: Player, what: string): boolean
	local rs = runs[player]
	local paid = rs and rs.PaidHere
	return type(paid) == "table" and paid.floor == rs.Floor and paid[what] == true
end
function RunManager:NotePaid(player: Player, what: string)
	local rs = runs[player]
	if not rs then return end
	if type(rs.PaidHere) ~= "table" or rs.PaidHere.floor ~= rs.Floor then rs.PaidHere = { floor = rs.Floor } end
	rs.PaidHere[what] = true
end
-- `stair`: the one this hero stands at, on a floor with two; `go` is told which won
function RunManager:MoveOn(player: Player, go: (Player, string?) -> (), stair: string?)
	local rs = runs[player]
	if not rs or not rs.Alive then return end
	local g = rs.Group
	if #living(g) <= 1 then
		go(player, stair)
		return
	end
	if stair then
		voteStairs(g, player, go, stair)
		return
	end
	if g.Vote then
		g.Vote.yes[player] = true
	else
		local v = { yes = { [player] = true }, go = go }
		g.Vote = v
		for _, p in living(g) do
			Net:Get(Net.Names.Notify):FireClient(p, {
				text = p == player and ("Waiting for your party. You all move on in %d seconds."):format(VOTE_TIME)
					or ("<b>%s</b> is ready to move on. Join them, or be pulled along in %d seconds."):format(player.DisplayName, VOTE_TIME),
				rarity = "Rare",
			})
		end
		task.delay(VOTE_TIME, function()
			if g.Vote ~= v then return end
			g.Vote = nil
			local first = living(g)[1]
			if first then go(first) end
		end)
	end
	checkVote(g)
end

-- Take a hero out of the world of their run. The floor, its foes and its
-- drops go with the last one out.
local function clearRunWorld(player: Player, runState)
	local g = runState.Group
	services.RoomController:Leave(player)
	player:SetAttribute("RunFloor", nil)
	player:SetAttribute("Downed", nil)
	if g then
		local i = table.find(g.Members, player)
		if i then table.remove(g.Members, i) end
		-- the ground goes now, or when friends go on down: hold a living hero still,
		-- or they fall out of the world behind the end screen (SendToHub lets them go)
		local hero = player.Character
		local alive = hero and Util.getHumanoid(hero)
		local heroRoot = Util.getRoot(hero)
		if heroRoot and alive and alive.Health > 0 then
			heroRoot.Anchored = true
			heroRoot.AssemblyLinearVelocity = Vector3.zero
		end
		if #g.Members == 0 then
			if runState.Floor_ and runState.Floor_.model then runState.Floor_.model:Destroy() end
			for _, enemy in game:GetService("CollectionService"):GetTagged("Enemy") do
				if enemy:GetAttribute("RunOwnerUserId") == g.Id then enemy:Destroy() end
			end
			services.DropService:ClearForOwner(g.Id)
			if groups[g.Id] == g then groups[g.Id] = nil end
		else
			for _, p in living(g) do
				Net:Get(Net.Names.Notify):FireClient(p, {
					text = ("<b>%s</b> is out of the run."):format(player.DisplayName), rarity = "Common",
				})
			end
			checkVote(g)
			task.defer(function() RunManager:CheckWipe(g) end)
		end
	end
	services.CombatService:ClearPlayer(player)
	services.DropService:ClearForOwner(player.UserId)
	services.AbilityService:Clear(player)
	services.UpgradeService:Clear(player)
	services.SpecialRooms:Clear(player)
end

function RunManager:GetRunState(player: Player)
	return runs[player]
end
function RunManager:GetFloorModel(player: Player): Model?
	local rs = runs[player]
	return rs and rs.Floor_ and rs.Floor_.model or nil
end
local selectedClass: { [Player]: string } = {}
local playedFor: (any) -> number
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
		if not player.Parent then return saved end -- gone: nothing to remember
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
	-- the weapon bag marks what this run turned up
	local runState = runs[player]
	if runState and runState.ClassId == classId then
		runState.Found = runState.Found or {}
		runState.Found[weaponId] = true
	end
	local aura = Weapons.auraOf(weaponId)
	Net:Get(Net.Names.Notify):FireClient(player, {
		text = ("Found: %s%s%s"):format(w.Name, aura and (", aura " .. aura.Name) or "", isNew and " (added to your armory)" or ""), rarity = w.Rarity,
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
		char:SetAttribute("AttackReach", w.Range) -- limits the client's touch/gamepad assist
	end
end
-- swap the run's weapon (from loot or the shop)
function RunManager:EquipWeapon(player: Player, weaponId: string)
	local runState = runs[player]
	local w = Weapons[weaponId]
	if not runState or not w then return end
	if not runState.Practice then services.DataService:Discover(player, "Weapons", weaponId) end
	runState.WeaponId = weaponId
	-- a new weapon starts its "every Nth hit" count from nothing
	runState.SigHits = nil
	-- one the armory doesn't hold (an evolution) stays in the bag for this run
	if not RunManager:OwnsWeapon(services.DataService:Get(player), runState.ClassId, weaponId) then
		runState.Found = runState.Found or {}
		runState.Found[weaponId] = true
	end
	if player.Character then
		player.Character:SetAttribute("WeaponId", weaponId)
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
		-- the heroes' paths (Shared/Paths)
		HealPower = 1, SummonPower = 1, RaiseChance = 0, BleedChance = 0, PoisonChance = 0, Regen = 0,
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
-- how fast the hero walks right now: frozen while picking a boon, a jog when
-- no fight is on (RoomController says which)
local function applyWalkSpeed(runState, hum: Humanoid)
	if services.UpgradeService:IsChoosing(runState.Player) then
		hum.WalkSpeed = 0
		return
	end
	local speed = runState.DerivedStats.MoveSpeed
	if runState.Travelling then
		speed = math.max(speed, math.min(GameConfig.TravelSpeedCap, speed * GameConfig.TravelSpeedMult))
	end
	if os.clock() < (runState.ChilledUntil or 0) then speed *= 1 - runState.Chill end
	hum.WalkSpeed = speed
end

-- Frost slows a hero by `frac` for `dur` seconds. A second dose only lasts
-- longer or bites harder, it never adds up, and it always wears off by itself.
local MAX_CHILL = 0.45
function RunManager:Chill(player: Player, frac: number, dur: number)
	local runState = runs[player]
	local hum = Util.getHumanoid(player.Character)
	if not runState or not runState.DerivedStats or not hum then return end
	local now = os.clock()
	local live = now < (runState.ChilledUntil or 0)
	frac = math.min(frac, MAX_CHILL)
	runState.Chill = live and math.max(runState.Chill, frac) or frac
	runState.ChilledUntil = math.max(runState.ChilledUntil or 0, now + dur)
	applyWalkSpeed(runState, hum)
	local root = Util.getRoot(player.Character)
	if root then
		services.EnemyService:EffectNear({ name = "Status", cframe = root.CFrame, target = player.Character, kind = "chill", time = dur })
	end
	task.delay(dur + 0.05, function()
		-- a later dose has its own end
		if runs[player] ~= runState or os.clock() < runState.ChilledUntil then return end
		local h = Util.getHumanoid(player.Character)
		if h then applyWalkSpeed(runState, h) end
	end)
end

function RunManager:SetTravelling(player: Player, on: boolean)
	local runState = runs[player]
	if not runState or not runState.DerivedStats or (runState.Travelling == true) == on then return end
	runState.Travelling = on
	local hum = Util.getHumanoid(player.Character)
	if hum then applyWalkSpeed(runState, hum) end
end
function RunManager:DeriveStats(runState)
	local class = Classes[runState.ClassId]
	local base = class.BaseStats
	local mod = runState.Modifiers
	local lvl = runState.Level
	local soft = GameConfig.HealthMultSoft
	local healthMult = mod.MaxHealthMult > soft and soft + (mod.MaxHealthMult - soft) / 2 or mod.MaxHealthMult
	local stats = {
		MaxHealth = math.floor(base.MaxHealth * healthMult * (1 + 0.04 * (lvl - 1))),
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
		applyWalkSpeed(runState, hum)
	end
end
-- one hero's side of a new run in group `g`; nil when they can't start
local function prepareRun(player: Player, classId: string, seed: number?, pactIds: any?, opts: any?, g): any
	if runs[player] then return end
	local profile = services.DataService:Get(player)
	if not profile then return end
	local class = Classes[classId]
	local practice = opts ~= nil and opts.practice == true
	if not class or not (profile.UnlockedClasses[classId] or practice) then
		Net:Get(Net.Names.Notify):FireClient(player, { text = "That class is locked.", rarity = "Common" })
		return
	end
	-- the character may still be loading (just respawned) or dead and about to
	-- respawn: wait for a live one instead of silently not starting the run
	local character = player.Character
	local cur = character and Util.getHumanoid(character)
	if not character or not character.Parent or (cur and cur.Health <= 0) then
		-- (not for ever: a friend who quits right now must not hold up the party)
		local since = os.clock()
		repeat
			task.wait(0.1)
			character = player.Character
			cur = character and Util.getHumanoid(character)
		until (character and character.Parent and cur and cur.Health > 0) or not player.Parent or os.clock() - since > 12
		if not character or not cur or cur.Health <= 0 then return end
	end
	local hum = character:WaitForChild("Humanoid", 5) :: Humanoid?
	if not hum or not character:WaitForChild("HumanoidRootPart", 5) then
		-- that body was lost while we waited: take the one that replaced it
		character = player.Character
		hum = character and Util.getHumanoid(character)
		if not hum or hum.Health <= 0 or not Util.getRoot(character) then return end
	end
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
	-- the marks of past prestiges, and how much tougher they make the dark
	local prestige = services.PrestigeService:ApplyToRun(profile, classId, modifiers)
	if not practice then services.DataService:Discover(player, "Weapons", startWeapon) end
	-- Daily Descent: today's shared seed; the first attempt of the day is ranked
	local daily = opts and opts.daily and Daily.day() or nil
	local dailyRanked = false
	if daily then
		seed = Daily.seedFor(daily)
		dailyRanked = profile.LastDailyRun ~= daily
		profile.LastDailyRun = daily -- set at the start, so quitting can't reroll it
	end
	-- the Weekly Descent and the Boss Rush: this week's seed, for everyone
	local contest: string? = opts and opts.contest or nil
	local week = Contests.week()
	local rule = contest == "weekly" and Contests.ruleFor(week) or nil
	local firstOfWeek = false
	if contest == "rush" and (profile.BestFloor or 0) < Contests.RUSH_FROM then
		Net:Get(Net.Names.Notify):FireClient(player, { text = ("The Boss Rush opens once you reach floor %d."):format(Contests.RUSH_FROM), rarity = "Common" })
		return
	end
	if contest then
		seed = Contests.seedFor(week, contest)
		if type(profile.Contests) ~= "table" or profile.Contests.week ~= week then profile.Contests = { week = week } end
		if contest == "weekly" then
			firstOfWeek = not profile.Contests.went
			profile.Contests.went = true -- at the start, so quitting can't reroll it
		end
		for name, k in rule and rule.Hero or {} do modifiers[name] *= k end
	end
	local runState = {
		Player = player,
		ClassId = classId,
		WeaponId = startWeapon,
		AbilityId = services.MonetizationService and services.MonetizationService:AbilityFor(player, classId, class.Ability) or class.Ability,
		AbilityRank = abilityRank,
		Prestige = prestige,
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
		Group = g,
		ArenaOrigin = g.Origin,
		Floor_ = nil,
		BossFloorCleared = 0,
		Rerolls = 1,
		SetBonuses = {},
		Pacts = {},
		Heat = 0,
		_since = os.clock(), -- see playedFor
	}
	runState.Daily = daily
	runState.DailyRanked = dailyRanked
	runState.Contest = contest
	runState.Week = contest and week or nil
	runState.Rule = rule and rule.Id or nil
	runState.FirstOfWeek = firstOfWeek or nil
	if practice then
		-- the practice yard (Server/Yard): like the rush it counts for nothing down here
		runState.Practice = YardRules.DEPTHS[1]
		runState.Rush = true
		runState.RushBosses, runState.RushTime = 0, 0
		runState.KeyStart = true
		runState.YardEnds = not profile.UnlockedClasses[classId] and os.clock() + YardRules.TRY_SECONDS or nil
		Net:Get(Net.Names.Notify):FireClient(player, {
			text = runState.YardEnds and ("Try the <b>%s</b> for %d minutes. Nothing here counts."):format(class.Name, YardRules.TRY_SECONDS // 60)
				or "The practice yard. Nothing here counts.", rarity = "Rare",
		})
	elseif contest == "rush" then
		runState.Rush = true
		runState.RushBosses, runState.RushTime = 0, 0
		runState.KeyStart = true -- (it starts deep: no prestige, no bounty for a run)
	end
	-- Pacts of the Deep, once the hero has reached deep enough; the daily's
	-- featured pact applies to everyone
	if daily then
		runState.Pacts, runState.Heat = Pacts.sanitize({ Daily.pactFor(daily) })
		Net:Get(Net.Names.Notify):FireClient(player, {
			text = dailyRanked and ("Daily Descent · %s · ranked attempt"):format(Daily.label(daily))
			or "Daily Descent · practice (today's ranked attempt is spent)",
			rarity = "Epic",
		})
	elseif practice then
		runState.Pacts = {}
	elseif contest then
		runState.Pacts = Pacts.sanitize(rule and rule.Pacts or {}) -- (part of the rule: they pay no Heat)
		Net:Get(Net.Names.Notify):FireClient(player, {
			text = rule and ("Weekly Descent · <b>%s</b>\n%s"):format(rule.Name, rule.Desc)
			or "Boss Rush · every boss in a row. The clock runs while you fight.", rarity = "Epic",
		})
	elseif g.Coop then
		-- the leader's pacts bind the whole party, and pay the whole party
		runState.Pacts, runState.Heat = Pacts.sanitize(g.Pacts)
	elseif (profile.BestFloor or 0) >= Pacts.UNLOCK_FLOOR then
		runState.Pacts, runState.Heat = Pacts.sanitize(pactIds)
	end
	runs[player] = runState
	table.insert(g.Members, player)
	character:SetAttribute("WeaponId", runState.WeaponId)
	character:SetAttribute("WeaponGlow", Weapons[runState.WeaponId] and (Weapons[runState.WeaponId].Relic and "Relic" or Weapons[runState.WeaponId].Rarity) or nil)
	-- the client paces its roll by this (Tumbler shortens it)
	character:SetAttribute("RollCooldownMult", modifiers.RollCooldownMult ~= 1 and modifiers.RollCooldownMult or nil)
	character:SetAttribute("WeaponFamily", Weapons.familyOf(runState.WeaponId))
	character:SetAttribute("HeroLook", HeroLooks.encode(HeroLooks.of(profile, classId)))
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
	for l = 2, startLevel do
		if services.UpgradeService.boonLevel(l) then services.UpgradeService:Offer(player, runState) end
	end
	-- a Descent Key: start past a boss already beaten, with the levels and gold
	-- those floors would have given
	-- (a party always starts at the top: the key stays unspent)
	local deep = (not daily) and not contest and not practice and not g.Coop and services.MonetizationService and services.MonetizationService:TakeDeepStart(player) or nil
	if deep then
		local skipped = deep - 1
		runState.Floor = skipped
		runState.KeyStart = true -- a bought head start can't buy a prestige rank
		runState.BossFloorCleared = math.floor(skipped / 5)
		runState.KeyBosses = runState.BossFloorCleared -- (skipped, not beaten)
		runState.Gold += skipped * 45
		-- about the level a run would have reached by then: 5-6 past the first
		-- boss, 10 past floor 10 (GameConfig XP curve; change them together)
		local bonus = math.min(26, math.floor(skipped * 0.8 + 0.5))
		local boons = 0
		for _ = 1, bonus do
			runState.Level += 1
			if services.UpgradeService.boonLevel(runState.Level) then
				boons += 1
				services.UpgradeService:Offer(player, runState)
			end
		end
		runState.XPToNext = GameConfig.GetXPToLevel(runState.Level)
		Net:Get(Net.Names.Notify):FireClient(player, {
			text = ("Descent Key: starting on <b>floor %d</b> with %d boons to choose."):format(deep, boons), rarity = "Epic",
		})
	end
	if not practice then ServerEvents.RunStarted:Fire(player, runState) end
	if services.LightingController then services.LightingController:ApplyCave(player, 1) end
	if practice then return runState end
	if seed then -- (only worth a word to someone who chose it)
		Net:Get(Net.Names.Notify):FireClient(player, {
			text = ("Run started — Seed %d"):format(runState.Seed), rarity = "Rare",
		})
	end
	if runState.Heat > 0 then
		Net:Get(Net.Names.Notify):FireClient(player, {
			text = ("Pacts of the Deep — Heat %d  (+%d%% Echoes)"):format(runState.Heat, math.floor(Pacts.ECHO_PER_HEAT * runState.Heat * 100 + 0.5)),
			rarity = "Epic",
		})
	end
	return runState
end

local function dropGroup(g)
	if #g.Members == 0 and groups[g.Id] == g then groups[g.Id] = nil end
end

-- why this hero can't go down with the party right now, or nil
local function cantJoin(player: Player): string?
	if runs[player] or starting[player] then return "is already in a run" end
	if not services.DataService:Get(player) then return "is still loading" end
	if RunManager:GetSavedRun(player) then return "has a saved run to finish or abandon first" end
	local hum = player.Character and Util.getHumanoid(player.Character)
	if not hum or hum.Health <= 0 then return "isn't on their feet" end
	return nil
end

local function tellAll(list: { Player }, text: string, rarity: string)
	for _, p in list do Net:Get(Net.Names.Notify):FireClient(p, { text = text, rarity = rarity }) end
end

local PARTY_COUNTDOWN = 4
local function startParty(player: Player, classId: string, seed: number?, pactIds: any?)
	tellAll(services.PartyService:Members(player), ("<b>%s</b> is leading the party down in %d seconds…"):format(player.DisplayName, PARTY_COUNTDOWN), "Epic")
	starting[player] = true
	task.wait(PARTY_COUNTDOWN)
	starting[player] = nil
	if not player.Parent or runs[player] then return end
	-- the party may have changed while we counted
	local party = services.PartyService:Members(player)
	if #party < 2 then
		tellAll({ player }, "Your party is gone. Start again to go down alone.", "Common")
		return
	end
	local ready = {}
	for _, p in party do
		local why = cantJoin(p)
		if not why then
			table.insert(ready, p)
		else
			tellAll(party, ("<b>%s</b> %s, so they stay behind."):format(p.DisplayName, why), "Common")
		end
	end
	if not table.find(ready, player) then return end
	local coop = #ready > 1
	local g = newGroup(player, coop)
	local profile = services.DataService:Get(player)
	g.Pacts = profile and (profile.BestFloor or 0) >= Pacts.UNLOCK_FLOOR and pactIds or nil
	seed = seed or RNG.new().Seed
	for _, p in ready do
		starting[p] = true
		local ok, err = pcall(prepareRun, p, p == player and classId or RunManager:GetSelectedClass(p), seed, pactIds, nil, g)
		starting[p] = nil
		if not ok then warn("[RunManager] party start: " .. tostring(err)) end
	end
	local first = living(g)[1]
	if not first then dropGroup(g) return end
	RunManager:AdvanceFloor(first)
	for _, p in living(g) do RunManager:_startHUDLoop(p) end
end

function RunManager:StartRun(player: Player, classId: string, seed: number?, pactIds: any?, opts: any?)
	if runs[player] or starting[player] then return end
	if #services.PartyService:Members(player) > 1 then
		local leader = services.PartyService:Leader(player)
		if opts and opts.daily then
			tellAll({ player }, "The Daily Descent is walked alone. Leave the party to try it.", "Common")
		elseif opts and (opts.contest or opts.practice) then
			tellAll({ player }, "That one is walked alone. Leave the party to try it.", "Common")
		elseif leader ~= player then
			tellAll({ player }, ("<b>%s</b> leads the party and starts the run. Leave the party to go alone."):format(leader.DisplayName), "Common")
		else
			startParty(player, classId, seed, pactIds)
		end
		return
	end
	starting[player] = true
	local g = newGroup(player, false)
	local ok, err = pcall(prepareRun, player, classId, seed, pactIds, opts, g)
	starting[player] = nil
	if not ok then warn("[RunManager] start: " .. tostring(err)) end
	if not runs[player] then dropGroup(g) return end
	RunManager:AdvanceFloor(player)
	RunManager:_startHUDLoop(player)
end
-- the deepest floor this hero has cleared; crossing a tenth floor gives them
-- a new home lobby (SanctuaryService.homeBand)
function RunManager:_noteCleared(player: Player, floor: number)
	local profile = services.DataService:Get(player)
	if not profile or floor <= 0 or runs[player] and runs[player].Rush then return end
	local S = services.SanctuaryService
	local before = S and S.homeBand(profile) or 0
	profile.Cleared = math.max(profile.Cleared or 0, floor)
	ServerEvents.FloorCleared:Fire(player, floor)
	local after = S and S.homeBand(profile) or 0
	if S and after > before then
		Net:Get(Net.Names.Notify):FireClient(player, {
			text = ("New home unlocked: <b>%s</b>. Between runs you'll return there now."):format(S.NAMES[after]),
			rarity = "Legendary",
		})
	end
end

-- the foes and loose drops of a run
local function clearFoes(id: number)
	for _, enemy in game:GetService("CollectionService"):GetTagged("Enemy") do
		if enemy:GetAttribute("RunOwnerUserId") == id then enemy:Destroy() end
	end
	services.DropService:ClearForOwner(id)
end

-- Take the whole group to the next floor. Going down mends some health;
-- `noHeal` when a hero is only put back on the floor they left (leaving the
-- game and coming back must not be a free heal). `stair`: the way down they took
-- (Shared/Stairs), nil when there was only the one
function RunManager:AdvanceFloor(player: Player, noHeal: boolean?, stair: string?)
	local lead = runs[player]
	if not lead or not lead.Alive then return end
	local g = lead.Group
	-- building a floor takes a moment; a second call must not skip one
	if os.clock() < g.AdvancingUntil then return end
	services.CampService:Settle(living(g), true) -- before anyone is held or moved
	g.AdvancingUntil = os.clock() + 12
	g.Vote = nil
	local floor = lead.Practice or lead.Floor + (lead.Rush and Contests.RUSH_STEP or 1)
	local oldFloor = lead.Floor_
	-- (a run saved on a dark floor comes back to it)
	local dark = Stairs.canBeDark(floor) and (stair == Stairs.DARK or lead.DarkFloor == floor)
	for _, p in living(g) do
		local rs = runs[p]
		-- a friend carried down the stairs gets back up
		if rs.Downed and g.Coop then services.CombatService:ReviveAlly(p, 0.3) end
		if rs.Floor >= 1 then RunManager:_noteCleared(p, rs.Floor) end
		rs.Floor = floor
		rs.DarkFloor = dark and floor or nil
		if floor > 1 then rs.Rerolls = math.max(rs.Rerolls or 0, math.min(3, (rs.Rerolls or 0) + 1)) end
		-- freeze the hero BEFORE the old floor goes: a hero left standing on
		-- nothing fell into the void (and the fall net then put them back on the
		-- floor that no longer existed)
		rs.FloorToken = (rs.FloorToken or 0) + 1
		rs.AwaitingRest = false
		rs.AwaitingDawn = false
		local heldRoot = Util.getRoot(p.Character)
		if heldRoot then
			heldRoot.Anchored = true
			heldRoot.AssemblyLinearVelocity = Vector3.zero
		end
		rs.FloorHeld = heldRoot ~= nil
		rs.SafeCFrame = nil
		rs.Floor_ = nil
		services.DropService:ClearForOwner(p.UserId)
		if not lead.Practice then Net:Get(Net.Names.FloorSoon):FireClient(p, { floor = floor, dark = dark }) end
	end
	services.RoomController:Stop(player)
	clearFoes(g.Id)
	-- Building yields: other runs go on meanwhile, and heroes may leave this one.
	-- The old floor stays under their feet until the next one is whole (both
	-- stand at the run's origin, but never in the same frame)
	local floorData = services.FloorGenerator:Build(floor, lead.Seed, g.Origin, Stairs.gloom(dark, lead.Pacts.Snuffed == true), lead.Rush)
	if oldFloor and oldFloor.model then oldFloor.model:Destroy() end
	local members = living(g)
	if #members == 0 then
		-- they all left while it was being built (their next run may carry this
		-- one's id by now, so its foes and drops are not ours to clear)
		if floorData.model then floorData.model:Destroy() end
		return
	end
	-- whatever the old floor still let loose while we were building
	clearFoes(g.Id)
	-- set for everyone first: whoever leaves last from here on clears it away
	for _, p in members do runs[p].Floor_ = floorData end
	-- every 10 floors the exit room holds a rest site
	if RunManager.isRestFloor(floor) and not lead.Rush and not (floor == GameConfig.FinalFloor and not lead.Endless) then
		local exitRoom = floorData.rooms and floorData.rooms[floorData.exitRoomId]
		if exitRoom and exitRoom.center and floorData.model then
			RunManager:_buildRestSite(floorData.model, exitRoom.center)
		end
	end
	if not lead.Rush then
		-- some floors have a second way down
		services.DarkStair:Place(floorData, floor, lead.Seed)
		-- a fallen hero's shade may wait here
		services.ShadeService:Place(members, floorData, floor)
		services.PactRules:Haunt(members, floorData, floor)
		services.StrangerService:Place(floorData, floor, lead.Seed)
	end
	-- a Soul Geode may have grown here
	if services.SoulService and not lead.Rush then services.SoulService:MaybeSpawnGeode(members[1], runs[members[1]], floorData, floor) end
	for i, p in members do
		local rs = runs[p]
		-- Last Stand comes back on every floor
		rs.LastStandUsed = false
		-- each band of floors is a biome with its own fog and grade
		if services.LightingController then services.LightingController:ApplyCave(p, floor) end
		local root = Util.getRoot(p.Character)
		if root then
			-- hold the hero still until their device has the new floor: the client
			-- simulates its own character, and a slow connection would drop it
			-- straight through rooms that haven't arrived yet
			local token = rs.FloorToken
			-- side by side, not inside each other
			local spot = floorData.spawnCFrame * CFrame.new(({ 0, 4, -4, 0 })[i] or 0, 0, i > 3 and 4 or 0)
			if lead.Practice then spot = services.Yard.spot(floorData) end
			root.Anchored = true
			root.AssemblyLinearVelocity = Vector3.zero
			root.CFrame = spot
			rs.SafeCFrame = spot
			task.delay(6, function() RunManager:FloorReady(p, token) end)
		end
		local healed = 0
		local hum = Util.getHumanoid(p.Character)
		if not noHeal and hum and hum.Health > 0 and not services.StrangerService:Fasts(rs) then
			local before = hum.Health
			hum.Health = math.min(hum.MaxHealth, before + hum.MaxHealth * (rs.Rush and Contests.RUSH_HEAL or GameConfig.FloorHeal))
			healed = math.floor((hum.Health - before) / hum.MaxHealth * 100 + 0.5)
		end
		p:SetAttribute("RunFloor", floor)
		if not rs.Rush then ServerEvents.FloorReached:Fire(p, floor) end
		RunManager:_readyFor(p, rs, floor)
		local profile = services.DataService:Get(p)
		if profile and not rs.Rush and floor > (profile.BestFloor or 0) then
			profile.BestFloor = floor
		end
		Net:Get(Net.Names.FloorChanged):FireClient(p, {
			floor = floor, isBoss = GameConfig.IsBossFloor(floor), rooms = floorData.roomCount, healed = healed, dark = dark, practice = rs.Practice ~= nil,
		})
	end
	task.wait(0.4)
	g.AdvancingUntil = 0
	members = living(g)
	if #members > 0 then services.RoomController:StartFloor(members, floorData, floor) end
end
-- ===== the Weekly Descent's and the Boss Rush's own =====

-- a weapon put in the hero's hand for this run only: never the one they hold
local function lend(player: Player, rs, floor: number, rank: number?)
	local dice = RNG.new(rs.Seed + floor * 4421)
	for _ = 1, 6 do
		local id = Weapons.classDropId(rs.ClassId, rank or Weapons.dropRank(floor, true, dice), dice)
		if id and id ~= rs.WeaponId then
			if rs.Lent then rs.Found[rs.Lent] = nil end
			RunManager:EquipWeapon(player, id)
			if not RunManager:OwnsWeapon(services.DataService:Get(player), rs.ClassId, id) then rs.Lent = id else rs.Lent = nil end
			return
		end
	end
end

-- what a hero gets on the way into a floor of a shared run
function RunManager:_readyFor(player: Player, rs, floor: number)
	if rs.Rule == "Borrowed" then lend(player, rs, floor) end
	if not rs.Rush then return end
	-- the level a run would have reached by here (as a Descent Key gives)
	local level = math.min(GameConfig.MaxRunLevel, 1 + math.floor((floor - 1) * 0.8 + 0.5))
	if rs.Practice then level = math.max(level, YardRules.LEVEL) end
	while rs.Level < level do
		rs.Level += 1
		rs.XP = 0
		-- (the yard opens with a fight, not with a choice)
		if not (rs.Practice and floor == YardRules.DEPTHS[1]) and services.UpgradeService.boonLevel(rs.Level) then services.UpgradeService:Offer(player, rs) end
	end
	rs.XPToNext = GameConfig.GetXPToLevel(rs.Level)
	RunManager:DeriveStats(rs)
	-- and a weapon to match, if theirs is behind
	local mine = Weapons[rs.WeaponId]
	local rank = math.min(4, floor // 10 + 1)
	if (Weapons.RANK[mine and mine.Rarity] or 1) < rank and not (rs.Practice and rs.WeaponPicked) then lend(player, rs, floor, rank) end
end

-- the boss of a hall is dead: stop the clock
function RunManager:RushBeaten(player: Player)
	local rs = runs[player]
	if not rs or not rs.Rush or not rs.RushFrom then return end
	rs.RushTime += os.clock() - rs.RushFrom
	rs.RushFrom = nil
	rs.RushBosses += 1
	Net:Get(Net.Names.Notify):FireClient(player, {
		text = ("<b>%d of %d</b> down.  %s"):format(rs.RushBosses, Enemies.rushLength(), Contests.clock(rs.RushTime)), rarity = "Epic",
	})
end
-- the door shuts behind the hero: the clock runs (RoomController)
function RunManager:RushBegins(player: Player)
	local rs = runs[player]
	if rs and rs.Rush then rs.RushFrom = os.clock() end
end
-- at the way out of a hall: on to the next, or done
function RunManager:RushOn(player: Player)
	local rs = runs[player]
	if not rs or not rs.Rush then return end
	services.RoomController:Stop(player)
	if rs.RushBosses >= Enemies.rushLength() then
		RunManager:EndRun(player, "rush")
	else
		RunManager:AdvanceFloor(player)
	end
end

-- a contest's run is over: its Echoes, its board, and what the summary says
local function settleContest(player: Player, rs, profile, echoes: number): (number, any)
	local book = type(profile.Contests) == "table" and profile.Contests.week == rs.Week and profile.Contests or { week = rs.Week }
	if Contests.week() == rs.Week then profile.Contests = book end
	if rs.Rush then
		local all = rs.RushBosses >= Enemies.rushLength()
		echoes = rs.RushBosses * Contests.RUSH_ECHOES
		if all and not book.rushDone then
			book.rushDone = true
			echoes += Contests.RUSH_ALL
		end
		local score = Contests.rushScore(rs.RushBosses, rs.RushTime)
		local better = rs.RushBosses > 0 and score > (book.rush or 0)
		if better then
			book.rush = score
			services.DailyService:Submit(player, "rush", rs.Week, score)
		end
		return echoes, { kind = "rush", bosses = rs.RushBosses, of = Enemies.rushLength(), time = rs.RushTime, best = better }
	end
	if rs.FirstOfWeek then echoes = math.floor(echoes * Contests.ECHO_MULT) end
	local better = rs.Floor > (book.weekly or 0)
	if better then
		book.weekly = rs.Floor
		services.DailyService:Submit(player, "weekly", rs.Week, rs.Floor)
	end
	return echoes, { kind = "weekly", rule = rs.Rule, first = rs.FirstOfWeek, best = better }
end

-- weapon loot is rare and only ever for this hero's class. Its rarity
-- follows the floor band (see Weapons.dropRank). It lands on the floor,
-- where the player can equip it for this run, and it is kept in the
-- class's armory either way.
-- A boss alone can drop a relic: a unique Legendary with its own
-- signature ability, one of each per class, at a 4% chance.
local function rollWeapon(player: Player, runState, info, dropPos: Vector3?)
	local relicId = nil
	if info.isBoss and math.random() < 0.04 then
		local profile = services.DataService:Get(player)
		local owned = {}
		for _, id in (profile and profile.Inventory and profile.Inventory[runState.ClassId]) or {} do owned[id] = true end
		relicId = Weapons.relicDropId(runState.ClassId, owned)
	end
	if relicId then
		RunManager:AddWeapon(player, runState.ClassId, relicId)
		if dropPos then services.DropService:SpawnWeapon(player.UserId, dropPos, relicId) end
		Net:Get(Net.Names.Notify):FireClient(player, {
			text = ("<b>A relic!</b> %s fell from the boss."):format(Weapons[relicId].Name), rarity = "Legendary",
		})
	elseif math.random() < (info.isBoss and 0.35 or (info.isElite and 0.06 or 0.012)) then
		local rank = Weapons.dropRank(runState.Floor or 1, info.isBoss == true)
		local wid = Weapons.classDropId(runState.ClassId, rank)
		if wid then
			RunManager:AddWeapon(player, runState.ClassId, wid)
			if dropPos then
				services.DropService:SpawnWeapon(player.UserId, dropPos, wid)
			end
		end
	end
end

-- Every hero in the run is paid for every foe: XP, gear and weapons are
-- rolled per hero, and the gold that drops is worth its full value to each.
-- seconds spent in this run, over every sitting
function playedFor(runState): number
	return math.floor((runState.Played or 0) + os.clock() - (runState._since or os.clock()))
end
RunManager.PlayedFor = playedFor
function RunManager.RushDone(runState): boolean return runState.Rush == true and (runState.RushBosses or 0) >= Enemies.rushLength() end

function RunManager:_onEnemyDied(enemy: Model, killer: Player?, info)
	local runId = enemy:GetAttribute("RunOwnerUserId")
	local members = RunManager:MembersOf(runId)
	if #members == 0 then return end
	local first = runs[members[1]]
	local floorMult = 1 + (first.Floor - 1) * GameConfig.RewardFloorGrowth
	local dropPos = enemy.PrimaryPart and enemy.PrimaryPart.Position
	or (first.Floor_ and first.Floor_.rooms[first.Floor_.spawnRoomId].center)
	for i, p in members do
		local runState = runs[p]
		if not runState then continue end
		RunManager:_awardXP(p, runState, math.floor((info.xp or 0) * floorMult * runState.Modifiers.XPMult))
		services.CombatService:OnKill(p)
		services.DataService:Discover(p, "Foes", enemy:GetAttribute("EnemyId"))
		-- (a boss pays its spoils once, however often its floor is played over)
		-- (the Boss Rush pays in Echoes alone)
		local again = runState.Rush or info.isBoss == true and RunManager:Paid(p, "boss")
		if not again then services.GearService:OnKill(p, runState.Floor, info) end
		if p == killer then runState.Kills = (runState.Kills or 0) + 1 end
		-- Sanguine set bonus: kills heal
		if (runState.Modifiers.KillHealPct or 0) > 0 and not runState.Downed then
			local hum = Util.getHumanoid(p.Character)
			if hum then
				services.CombatService:Sustain(p, hum.MaxHealth * runState.Modifiers.KillHealPct) -- (Sustain's pool is the limit)
			end
		end
		local feed = runState.Rule and Contests.ById[runState.Rule].Feed
		if feed and p == killer and not runState.Downed then -- (not for a foe that blew itself up)
			local hum = Util.getHumanoid(p.Character)
			if hum and hum.Health > 0 then hum.Health = math.min(hum.MaxHealth, hum.Health + hum.MaxHealth * feed) end
		end
		if info.isBoss then
			runState.BossFloorCleared += 1
			RunManager:NotePaid(p, "boss")
			if services.SoulService and not runState.Rush then services.SoulService:OnBossKilled(p, enemy:GetAttribute("EnemyId")) end
		end
		-- (potions are gone from the game: nothing drops them any more)
		-- each hero's find lands a step apart, so two never sit in one spot
		if not again then rollWeapon(p, runState, info, dropPos and dropPos + Vector3.new((i - 1) * 3, 0, 0)) end
	end
	if dropPos then
		-- each hero's own gold bonuses apply when it's picked up
		local gold = (info.gold or 0) * GameConfig.GoldScale * floorMult
		services.DropService:SpawnDrops(runId, dropPos, services.PactRules:Withhold(enemy, first, gold, info.isBoss == true), info.isBoss == true, true)
	end
	services.RoomController:OnEnemyDied(members[1], enemy)
end
-- this hero's multiplier on gold from foes
function RunManager:GoldMult(player: Player): number
	local rs = runs[player]
	local dark = RunManager:OnDarkFloor(player) and Stairs.TUNE.Gold or 1
	return rs and rs.Modifiers.GoldMult * ((rs.Pacts and rs.Pacts.Lean) and 0.65 or 1) * dark or 1
end
-- is the hero on a dark floor, and not off it raiding a camp?
function RunManager:OnDarkFloor(player: Player): boolean
	return Stairs.isDark(runs[player]) and not services.RoomController:IsAway(player)
end
function RunManager:_awardXP(player, runState, amount)
	if runState.Level >= GameConfig.MaxRunLevel then return end
	runState.XP += amount
	while runState.XP >= runState.XPToNext and runState.Level < GameConfig.MaxRunLevel do
		runState.XP -= runState.XPToNext
		runState.Level += 1
		runState.XPToNext = GameConfig.GetXPToLevel(runState.Level)
		RunManager:DeriveStats(runState)
		local boon = services.UpgradeService.boonLevel(runState.Level)
		Net:Get(Net.Names.Notify):FireClient(player, {
			text = boon and ("Level %d!"):format(runState.Level) or ("Level %d! Next boon at level %d."):format(runState.Level, runState.Level + 1),
			rarity = "Rare",
		})
		local r = Util.getRoot(player.Character)
		-- only the run sees it: everyone else is far away
		local shine = { name = "LevelUp", userId = player.UserId, cframe = r and r.CFrame }
		for _, p in living(runState.Group) do Net:Get(Net.Names.PlayEffect):FireClient(p, shine) end
		if boon then services.UpgradeService:Offer(player, runState) end
	end
end
-- Echoes a run is worth if it ended now (before the win, Daily and pass bonuses)
local function echoesFor(runState): number
	local echoes = runState.Floor * 12 + runState.Level * 6 + math.floor(runState.Gold / 8)
	return math.floor(echoes * Pacts.echoMult(runState.Heat or 0))
end
-- what cashing in the saved run would pay
function RunManager:SavedWorth(player: Player): number
	local saved = RunManager:GetSavedRun(player)
	if not saved or not saved.Floor or not saved.Level or not saved.Gold then return 0 end
	local echoes = echoesFor(saved)
	if saved.Won then echoes = math.floor(echoes * 1.5) + 300 end
	if saved.Daily and saved.DailyRanked then echoes = math.floor(echoes * Daily.ECHO_MULT) end
	if saved.Contest and saved.FirstOfWeek then echoes = math.floor(echoes * Contests.ECHO_MULT) end
	if services.MonetizationService then echoes = math.floor(echoes * services.MonetizationService:EchoMult(player)) end
	return math.floor(echoes * services.PrestigeService:EchoMult(player, saved.ClassId))
end
function RunManager:EndRun(player: Player, reason: string)
	local runState = runs[player]
	if not runState or runState._ending then return end
	runState._ending = true -- (some of this waits: it must not run twice)
	services.CampService:Settle({ player })
	runState.Alive = false
	if runState._diedConn then runState._diedConn:Disconnect() end
	if runState.Practice then
		-- out of the yard: no summary, nothing kept
		clearRunWorld(player, runState)
		runs[player] = nil
		services.Yard:Over(player, runState)
		if player.Parent and reason ~= "leave" then
			services.PlayerManager:SyncProfile(player)
			services.PlayerManager:SendToHub(player, true)
		end
		return
	end
	local profile = services.DataService:Get(player)
	-- the last foe to land a blow slew the hero only if they died of it
	local killer = reason == "death" and runState.LastHitBy or nil
	local echoes = 0
	-- the dead leave a shade behind, on the floor where they fell
	local contest = nil
	local shadeFloor = reason == "death" and not runState.Rush and services.ShadeService:Remember(player, runState) or nil
	if profile then
		echoes = echoesFor(runState)
		-- reaching the dawn is worth half again, plus a flat purse
		if runState.Won then echoes = math.floor(echoes * 1.5) + 300 end
		if runState.Daily and runState.DailyRanked then
			echoes = math.floor(echoes * Daily.ECHO_MULT)
			local best = profile.DailyBest
			if type(best) ~= "table" or best.day ~= runState.Daily then best = { day = runState.Daily, floor = 0 } end
			best.floor = math.max(best.floor, runState.Floor)
			profile.DailyBest = best
			services.DailyService:Submit(player, "daily", runState.Daily, runState.Floor)
		end
		if runState.Contest then echoes, contest = settleContest(player, runState, profile, echoes) end
		-- the Echo Lantern pass
		if services.MonetizationService then
			echoes = math.floor(echoes * services.MonetizationService:EchoMult(player))
		end
		echoes = math.floor(echoes * services.PrestigeService:EchoMult(player, runState.ClassId))
		profile.Echoes += echoes
		if services.MonetizationService then services.MonetizationService:LanternLater(player, echoes) end
		if services.Analytics then services.Analytics:Echoes(player, echoes, "Gameplay", "RunReward") end
		if (runState.Heat or 0) > 0 and runState.Floor >= 15 then
			profile.BestHeat = math.max(profile.BestHeat or 0, runState.Heat)
		end
		profile.TotalRuns = (profile.TotalRuns or 0) + 1
		profile.LastRun = {
			floor = runState.Floor, class = runState.ClassId, reason = reason,
			killedBy = killer, killerId = killer and runState.LastHitId or nil, byBoss = killer ~= nil and runState.LastHitBoss,
			newBest = not runState.Rush and runState.Floor > (runState.StartBest or 0) and (profile.TotalRuns or 0) > 1,
			kills = runState.Kills or 0, gear = runState.GearFound or 0, heat = runState.Heat or 0,
		}
		if not runState.Rush and runState.Floor > (profile.BestFloor or 0) then
			profile.BestFloor = runState.Floor
		end
		services.ChronicleService:Write(player, runState, { reason = reason, killer = killer, echoes = echoes, seconds = playedFor(runState) })
	end
	ServerEvents.RunEnded:Fire(player, { floor = runState.Floor, echoes = echoes })
	clearRunWorld(player, runState)
	Net:Get(Net.Names.RunEnded):FireClient(player, {
		floor = runState.Floor, level = runState.Level,
		gold = runState.Gold, echoes = echoes, seed = runState.Seed,
		reason = reason, gearFound = runState.GearFound or 0, daily = runState.Daily ~= nil, dailyRanked = runState.DailyRanked == true,
		boons = runState.UpgradeStacks, classId = runState.ClassId,
		killedBy = killer,
		-- what the hero can learn from it (Shared/Lessons)
		killedById = killer and runState.LastHitId or nil,
		nextStep = reason == "death" and profile and Lessons.nextStep(profile, runState.ClassId) or nil,
		won = runState.Won == true,
		kills = runState.Kills or 0, seconds = playedFor(runState),
		contest = contest,
		newBest = not runState.Rush and runState.Floor > (runState.StartBest or 0) and (runState.StartBest or 0) > 0,
		prevBest = runState.StartBest or 0, shadeFloor = shadeFloor,
		prestige = reason == "prestige" and runState.NewPrestige or nil,
		-- where the way out leads: a lair once floor 10 is cleared, else the castle
		home = profile and services.SanctuaryService and services.SanctuaryService.NAMES[services.SanctuaryService.homeBand(profile)] or nil,
	})
	runs[player] = nil
	-- (before the save, which can take a while: they may have pressed the way out by then)
	local token = os.clock()
	respawnToken[player] = token
	task.delay(45, function()
		if respawnToken[player] ~= token then return end
		respawnToken[player] = nil
		if player.Parent and not runs[player] then services.PlayerManager:SendToHub(player, true) end
	end)
	services.DataService:Save(player)
	services.PlayerManager:SyncProfile(player)
end
-- the final boss is down and the hero stands at the last door
local function creditWin(player: Player, runState)
	RunManager:_noteCleared(player, runState.Floor)
	if runState.Won then return end
	runState.Won = true
	local profile = services.DataService:Get(player)
	if profile then
		profile.Wins = (profile.Wins or 0) + 1
		profile.WinsByClass = profile.WinsByClass or {}
		profile.WinsByClass[runState.ClassId] = (profile.WinsByClass[runState.ClassId] or 0) + 1
	end
	if services.Analytics then services.Analytics:Custom(player, "Victory", runState.Floor) end
	ServerEvents.RunWon:Fire(player)
end
function RunManager:ReachDawn(player: Player)
	local runState = runs[player]
	if not runState or not runState.Alive then return end
	creditWin(player, runState)
	runState.AwaitingDawn = true
	Net:Get(Net.Names.ShowDawn):FireClient(player, {
		floor = runState.Floor, prestige = services.PrestigeService:InfoFor(player, runState),
	})
end

-- "prestige:Might" -> "Might" (what the rest site, dawn and lobby panels send)
function RunManager.prestigeMark(choice: string): string?
	return choice:match("^prestige:(%a+)$")
end
-- end this run for a prestige rank; false when it isn't allowed
function RunManager:PrestigeRun(player: Player, markId: string): boolean
	local runState = runs[player]
	if not runState or not runState.Alive then return false end
	if not services.PrestigeService:Take(player, runState, markId) then return false end
	runState.NewPrestige = (runState.Prestige or 0) + 1
	RunManager:_noteCleared(player, runState.Floor)
	RunManager:EndRun(player, "prestige")
	return true
end

function RunManager:HandleDawnChoice(player: Player, choice: string)
	local runState = runs[player]
	if not runState or not runState.Alive or not runState.AwaitingDawn then return end
	local mark = RunManager.prestigeMark(choice)
	-- (refused: the panel is still up, so the hero can choose something else)
	if mark then RunManager:PrestigeRun(player, mark) return end
	runState.AwaitingDawn = false
	if choice == "endless" then
		RunManager:MoveOn(player, function(p)
			for _, m in RunManager:Members(p) do
				local rs = runs[m]
				creditWin(m, rs) -- a friend who never reached the door won too
				rs.Endless = true
				Net:Get(Net.Names.Notify):FireClient(m, {
					text = "Beyond the Dusk: the dark goes on, and so do you. Your victory is already counted.", rarity = "Legendary",
				})
			end
			services.RoomController:Stop(p)
			RunManager:AdvanceFloor(p)
		end)
	else
		RunManager:EndRun(player, "victory")
	end
end

function RunManager:HandleRespawnChoice(player: Player, choice: string)
	if runs[player] then return end
	respawnToken[player] = nil
	-- after a death the only way out is the castle (no instant restart)
	services.PlayerManager:SendToHub(player, true)
	-- a new player's first gift waits until they know what Echoes are for
	task.delay(2, function()
		if player.Parent then services.MetaService:ClaimDaily(player, true) end
	end)
end
-- The HUD goes out when something on it changed. The boons and what is counted
-- from them ride along only when they changed, and once every HUD_FULL seconds
-- everything is sent: the client ignores the HUD while a run's summary is up,
-- so it has to be able to catch up.
local HUD_FULL = 1
-- (boons only ever stack up, so nothing can be missing from `now`)
local function sameBoons(now: { [string]: number }, sent: { [string]: number }): boolean
	for id, n in now do
		if sent[id] ~= n then return false end
	end
	return true
end
function RunManager:PushHUD(player: Player)
	local runState = runs[player]
	if not runState then return end
	local sent = runState._hud
	if not sent then
		-- the learned skills are settled when a run starts
		local extra = {}
		for i, id in runState.ExtraAbilities or {} do
			local a = Abilities[id]
			table.insert(extra, { slot = i + 1, id = id, name = a and a.Name or id, glyph = a and (a :: any).Glyph })
		end
		sent = { fullAt = -math.huge, values = {}, boons = {}, extra = extra }
		runState._hud = sent
	end
	local hum = Util.getHumanoid(player.Character)
	local profile = services.DataService:Get(player)
	local d: any = {
		health = hum and math.floor(hum.Health) or 0,
		maxHealth = hum and math.floor(hum.MaxHealth) or 0,
		mana = math.floor(runState.Mana or 0),
		maxMana = math.floor((runState.DerivedStats and runState.DerivedStats.MaxMana) or 100),
		level = runState.Level,
		xp = math.floor(runState.XP),
		xpToNext = runState.XPToNext,
		gold = runState.Gold,
		floor = runState.Floor,
		dark = Stairs.isDark(runState),
		classId = runState.ClassId,
		weaponName = (Weapons[runState.WeaponId] or {}).Name,
		weaponRarity = (Weapons[runState.WeaponId] or {}).Rarity,
		rerolls = runState.Rerolls,
		abilityName = (Abilities[runState.AbilityId] or {}).Name,
		extraAbilities = sent.extra,
		abilityCooldown = services.AbilityService:GetCooldown(player),
		enemiesRemaining = services.RoomController:CurrentRoomEnemies(player),
		seed = runState.Seed,
		rush = runState.Practice and "Practice" or runState.Rush and ("%d/%d  %s"):format(runState.RushBosses, Enemies.rushLength(),
			Contests.clock(runState.RushTime + (runState.RushFrom and os.clock() - runState.RushFrom or 0))) or nil,
		rule = runState.Rule,
		echoes = profile and profile.Echoes or 0,
	}
	local now = os.clock()
	local full = now - sent.fullAt >= HUD_FULL or not sameBoons(runState.UpgradeStacks, sent.boons)
	if not full then
		local changed = false
		for k, v in d do
			if sent.values[k] ~= v then changed = true break end
		end
		if not changed then return end
	end
	sent.values = d
	if full then
		sent.fullAt = now
		sent.boons = table.clone(runState.UpgradeStacks)
		d.build = Upgrades.tagCounts(runState.UpgradeStacks)
		d.boons = sent.boons
		local evo = Weapons.evolutionOf(runState.WeaponId)
		if evo then
			local set = Upgrades.Sets[evo.Set]
			d.evolution = {
				set = evo.Set, setName = set and set.Name or evo.Set,
				have = d.build[evo.Set] or 0,
				need = Weapons.EVOLVE_AT, into = (Weapons[evo.Into] or {}).Name,
			}
		end
	end
	Net:Get(Net.Names.UpdateHUD):FireClient(player, d)
end
-- the client says the floor under it has loaded (or the 6s fallback fires)
function RunManager:FloorReady(player: Player, token: number?)
	local rs = runs[player]
	if rs and token and token ~= rs.FloorToken then return end
	if rs and rs.FloorHeld and rs.Floor_ then
		rs.FloorHeld = nil
		services.CombatService.Evade(player, 1) -- a moment to look around
	end
	if rs and rs.Downed then return end -- down heroes stay where they fell
	local root = Util.getRoot(player.Character)
	if root and root.Anchored then
		root.Anchored = false
		-- the fallback is spent: it must not wake a hero who lies down at once
		if rs then rs.FloorToken = (rs.FloorToken or 0) + 1 end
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
	-- one loop per run, which ends with it (a second would double the mana)
	local rs = runs[player]
	if not rs or rs._hudLoop then return end
	rs._hudLoop = true
	task.spawn(function()
		while runs[player] == rs do
			catchFall(player, rs)
			if rs.DerivedStats then
				local maxMana = rs.DerivedStats.MaxMana or 100
				rs.Mana = math.min(maxMana, (rs.Mana or maxMana) + 2 * (rs.Modifiers.ManaRegenMult or 1))
			end
			-- the Hungry Dark: a fight eats at the hero, but never the last tenth
			local drain = rs.Rule and Contests.ById[rs.Rule].Drain
			if drain and not rs.Downed and not services.EnemyService:IsOwnerFrozen(rs.Group.Id) and services.RoomController:FightOn(player) then
				local hum = Util.getHumanoid(player.Character)
				if hum and hum.Health > hum.MaxHealth * 0.1 then
					hum.Health = math.max(hum.MaxHealth * 0.1, hum.Health - hum.MaxHealth * drain * 0.2)
				end
			end
			RunManager:PushHUD(player)
			task.wait(0.2)
		end
	end)
end
-- everyone close enough to see it: clients skip effects 260 studs from their
-- camera (Effects.FAR_FX), and other runs are a thousand studs away
local EFFECT_RANGE = 400
function RunManager:PlayEffectAll(name: string, cframe: CFrame)
	local d = { name = name, cframe = cframe }
	for _, p in Players:GetPlayers() do
		local root = Util.getRoot(p.Character)
		if not root or (root.Position - cframe.Position).Magnitude < EFFECT_RANGE then
			Net:Get(Net.Names.PlayEffect):FireClient(p, d)
		end
	end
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
	RushFrom = true, AwaitingRest = true, Alive = true, Group = true, WipeTold = true, PanelOffer = true,
	Travelling = true, BeastUntil = true, Ward = true, Counter = true, FloorHeld = true,
	Chill = true, ChilledUntil = true, WindReadyAt = true, -- (server clock times mean nothing elsewhere)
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
		prestige = services.PrestigeService:InfoFor(player, runState),
	})
end

function RunManager:HandleRestChoice(player: Player, choice: string)
	local runState = runs[player]
	if not runState or not runState.Alive or not runState.AwaitingRest then return end
	local mark = RunManager.prestigeMark(choice)
	if mark then RunManager:PrestigeRun(player, mark) return end
	runState.AwaitingRest = false
	if choice == "continue" then
		RunManager:MoveOn(player, function(p)
			services.RoomController:Stop(p)
			RunManager:AdvanceFloor(p)
		end)
	elseif choice == "lobby" then
		RunManager:SuspendRun(player)
	end
	-- "stay": the panel closed; walking back to the door asks again
end

local function snapshot(runState, player: Player)
	local saved = {}
	services.PathService:EndFor(player) -- a buff still running must not be saved for good
	runState.Played, runState._since = playedFor(runState), os.clock()
	for k, v in runState do
		if typeof(k) == "string" and not NOT_SAVED[k] and k:sub(1, 1) ~= "_" then
			local c = storable(v, 0)
			if c ~= nil then saved[k] = c end
		end
	end
	local hum = Util.getHumanoid(player.Character)
	saved.HealthFrac = (hum and hum.MaxHealth > 0) and math.clamp(hum.Health / hum.MaxHealth, 0.05, 1) or 1
	-- boons still waiting to be picked come back on resume
	-- (some may not have been offered yet: the run was only just picked up)
	saved.OwedBoons = services.UpgradeService:OwedCount(player) + (runState._owed or 0)
	saved.SavedAt = os.time()
	return saved
end

function RunManager:SuspendRun(player: Player)
	local runState = runs[player]
	local profile = services.DataService:Get(player)
	if not runState or not profile then return end
	services.CampService:Settle({ player })
	-- resting at a camp means the floor was cleared
	RunManager:_noteCleared(player, runState.Floor)
	profile.SavedRun = snapshot(runState, player)
	if runState._diedConn then runState._diedConn:Disconnect() end
	runState.Alive = false
	clearRunWorld(player, runState)
	runs[player] = nil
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
local function restore(player: Player, saved, g)
	local runState = table.clone(saved)
	runState.Player = player
	runState.Group = g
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
	-- (runs saved before these were left out)
	runState.Chill, runState.ChilledUntil, runState.WindReadyAt = nil, nil, nil
	if runState.KeyStart and not runState.KeyBosses then runState.KeyBosses = runState.BossFloorCleared end
	runState.ArenaOrigin = g.Origin
	runState._since = os.clock()
	return runState
end

-- one hero's side of picking a saved run back up in group `g`
local function resumeOne(player: Player, saved, g): any
	local profile = services.DataService:Get(player)
	local character = player.Character
	local hum = character and Util.getHumanoid(character)
	if not profile or not character or not hum or hum.Health <= 0 then return nil end
	local runState = restore(player, saved, g)
	local frac = saved.HealthFrac or 1
	profile.SavedRun = nil
	runs[player] = runState
	table.insert(g.Members, player)
	selectedClass[player] = runState.ClassId
	local w = Weapons[runState.WeaponId]
	character:SetAttribute("WeaponId", runState.WeaponId)
	character:SetAttribute("WeaponGlow", w and (w.Relic and "Relic" or w.Rarity) or nil)
	character:SetAttribute("RollCooldownMult", runState.Modifiers.RollCooldownMult ~= 1 and runState.Modifiers.RollCooldownMult or nil)
	character:SetAttribute("WeaponFamily", Weapons.familyOf(runState.WeaponId))
	character:SetAttribute("HeroLook", HeroLooks.encode(HeroLooks.of(profile, runState.ClassId)))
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
	Net:Get(Net.Names.Notify):FireClient(player, {
		text = ("The descent resumes: floor %d."):format(runState.Floor + 1), rarity = "Rare",
	})
	return runState
end

-- level-ups that were waiting when the run was saved
local function offerOwed(player: Player, runState, owed: number)
	owed = math.min(30, owed)
	if owed <= 0 or not runState then return end
	runState._owed = owed
	task.delay(1.5, function()
		if runs[player] ~= runState then return end
		runState._owed = nil
		for _ = 1, owed do services.UpgradeService:Offer(player, runState) end
	end)
end

function RunManager:ResumeRun(player: Player)
	if runs[player] or starting[player] then return end
	local saved = RunManager:GetSavedRun(player)
	if not saved then return end
	-- a party that rested together picks its run up together: the leader
	-- resumes, and friends saved at the same floor come along. (A run cut off
	-- by leaving the game, or a Daily, goes on alone.)
	local group = { player }
	if not saved.Disconnected and not saved.Daily and not saved.Contest then
		local party = services.PartyService:Members(player)
		local leader = services.PartyService:Leader(player)
		if #party > 1 and leader ~= player then
			tellAll({ player }, ("<b>%s</b> leads the party and resumes the run. Leave the party to go alone."):format(leader.DisplayName), "Common")
			return
		end
		for _, p in party do
			if p == player then continue end
			local s = RunManager:GetSavedRun(p)
			local hum = p.Character and Util.getHumanoid(p.Character)
			if s and s.Floor == saved.Floor and not s.Daily and not s.Contest and not runs[p] and not starting[p] and hum and hum.Health > 0 then
				table.insert(group, p)
			else
				tellAll(party, ("<b>%s</b> has no run saved at floor %d, so they stay behind."):format(p.DisplayName, saved.Floor or 0), "Common")
			end
		end
	end
	local g = newGroup(player, #group > 1)
	local owed = {}
	for _, p in group do
		local s = RunManager:GetSavedRun(p)
		local rs = s and resumeOne(p, s, g)
		if rs then
			owed[p] = s.OwedBoons or 0
			rs._owed = owed[p] -- (leaving while the floor is still being built keeps them)
			-- one floor for all of them: the leader's
			rs.Seed, rs.Endless, rs.Floor = saved.Seed, saved.Endless, saved.Floor
		end
	end
	local first = living(g)[1]
	if not first then dropGroup(g) return end
	RunManager:AdvanceFloor(first, saved.Disconnected)
	for _, p in living(g) do
		RunManager:_startHUDLoop(p)
		offerOwed(p, runs[p], owed[p] or 0)
	end
end

-- give the saved run up: it ends as if it ended there, Echoes and all
function RunManager:AbandonSavedRun(player: Player)
	if runs[player] then return end
	local profile = services.DataService:Get(player)
	local saved = RunManager:GetSavedRun(player)
	if not profile or not saved then return end
	profile.SavedRun = nil
	local g = newGroup(player, false)
	runs[player] = restore(player, saved, g)
	table.insert(g.Members, player)
	RunManager:EndRun(player, "abandoned")
end
-- the same, for a prestige rank
function RunManager:PrestigeSavedRun(player: Player, markId: string)
	if runs[player] or starting[player] then return end
	local profile = services.DataService:Get(player)
	local saved = RunManager:GetSavedRun(player)
	local info = saved and services.PrestigeService:InfoFor(player, saved)
	if not profile or not info or not info.ready or not Prestige.ById[markId] then return end
	profile.SavedRun = nil
	local g = newGroup(player, false)
	runs[player] = restore(player, saved, g)
	table.insert(g.Members, player)
	RunManager:PrestigeRun(player, markId)
end
function RunManager:CleanupPlayer(player: Player)
	if runs[player] then
		if not RunManager:SaveRunOnLeave(player) then
			RunManager:EndRun(player, "leave")
		end
	end
	selectedClass[player] = nil
	respawnToken[player] = nil
	starting[player] = nil
	-- a run they left before it began
	local g = groups[player.UserId]
	if g then dropGroup(g) end
end

-- Leaving mid-run keeps the run: it's saved at the start of the floor the
-- hero was on, and rejoining puts them straight back there. (A hero who is
-- down and waiting on a revive has lost the fight: that run ends.)
function RunManager:SaveRunOnLeave(player: Player): boolean
	local runState = runs[player]
	local profile = services.DataService:Get(player)
	if runState then pcall(services.CampService.Settle, services.CampService, { player }) end -- (a hero knocked out on a raid isn't lost)
	-- (a Boss Rush is one sitting: leaving ends it)
	if not runState or not profile or not runState.Alive or runState.Downed or runState.Rush
		or (runState.Won and not runState.Endless) then return false end
	local saved = snapshot(runState, player)
	-- (a floor that was already won stays won)
	local won = runState.Floor_ ~= nil and (runState.Floor ~= GameConfig.FinalFloor or runState.Endless == true)
	for _, room in won and runState.Floor_.rooms or {} do won = won and room.cleared == true end
	saved.Floor = won and runState.Floor or math.max(0, (runState.Floor or 1) - 1)
	saved.Disconnected = true
	-- (coming back to the next floor heals nothing: that was the fast)
	if won then saved.Fasting = nil end
	profile.SavedRun = saved
	if runState._diedConn then runState._diedConn:Disconnect() end
	runState.Alive = false
	pcall(clearRunWorld, player, runState)
	runs[player] = nil
	return true
end
return RunManager