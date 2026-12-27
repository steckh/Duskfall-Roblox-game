--!strict
-- PlayerManager
-- Owns the player lifecycle: loads their profile on join, drops them in the Hub,
-- pushes their meta-progression to the client (ProfileSync + quests), teleports
-- them back to the Hub when a run ends, and releases their data on leave.
--
-- This is the bridge between persistent data (DataService) and the live world.
-- RunManager and MetaService call into SyncProfile / SendToHub here.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Net = require(ReplicatedStorage.Shared.Net)
local Classes = require(ReplicatedStorage.Shared.Classes)
local Weapons = require(ReplicatedStorage.Shared.Weapons)
local HeroLooks = require(ReplicatedStorage.Shared.HeroLooks)
local Monetization = require(ReplicatedStorage.Shared.Monetization)
local Daily = require(ReplicatedStorage.Shared.Daily)
local Contests = require(ReplicatedStorage.Shared.Contests)
local Hub = require(script.Parent.Hub)

local PlayerManager = {}
local services

-- Build the snapshot of meta-progression the client UI needs (class select,
-- meta shop, currency display, daily reward state).
local function buildProfilePayload(player: Player)
	local profile = services.DataService:Get(player)
	if not profile then return nil end

	-- ordered class list with unlock/cost info so the client doesn't need DataService
	local classList = {}
	for _, c in Classes.getOrdered() do
		-- the class's armory: its starter plus every weapon found as it, best first
		local owned = { c.StartingWeapon }
		for _, wid in (profile.Inventory and profile.Inventory[c.Id]) or {} do
			if Weapons[wid] and not table.find(owned, wid) then table.insert(owned, wid) end
		end
		table.sort(owned, function(a, b)
			if Weapons.rank(a) ~= Weapons.rank(b) then return Weapons.rank(a) > Weapons.rank(b) end
			return Weapons.dps(a) > Weapons.dps(b)
		end)
		local equipped = (profile.EquippedWeapon and profile.EquippedWeapon[c.Id]) or c.StartingWeapon
		if not table.find(owned, equipped) then equipped = c.StartingWeapon end
		table.insert(classList, {
			id = c.Id,
			name = c.Name,
			description = c.Description,
			weapon = c.StartingWeapon,
			ability = c.Ability,
			unlockCost = c.UnlockCost,
			unlocked = profile.UnlockedClasses[c.Id] == true,
			robuxGated = Monetization.isGated(c.Id),
			robuxId = Monetization.gamePassId(c.Id) or 0,
			weapons = owned,
			equipped = equipped,
			look = HeroLooks.of(profile, c.Id),
		})
	end

	return {
		echoes = profile.Echoes,
		unlockedClasses = profile.UnlockedClasses,
		metaLevels = profile.MetaLevels,
		bestFloor = profile.BestFloor,
		bestHeat = profile.BestHeat or 0,
		prestige = type(profile.Prestige) == "table" and profile.Prestige or {}, -- see Shared/Prestige
		wins = profile.Wins or 0,
		seenIntro = profile.SeenIntro == true,
		-- veterans from before the tutorial existed skip it
		tutorialDone = profile.TutorialDone == true or (profile.TotalRuns or 0) >= 2,
		-- veterans who already played a run skip the first-join hero pick
		heroPicked = profile.HeroPicked == true or (profile.TotalRuns or 0) >= 1,
		selectedClass = services.RunManager:GetSelectedClass(player),
		gear = services.GearService:Payload(player, profile),
		cosmetics = services.CosmeticService:Payload(player, profile),
		settings = profile.Settings or {},
		daily = (function()
			local day = Daily.day()
			local best = profile.DailyBest
			return {
				day = day, pact = Daily.pactFor(day), seed = Daily.seedFor(day),
				played = profile.LastDailyRun == day,
				best = (type(best) == "table" and best.day == day) and best.floor or nil,
				secondsLeft = Daily.secondsLeft(),
			}
		end)(),
		contests = (function()
			local week = Contests.week()
			local book = type(profile.Contests) == "table" and profile.Contests.week == week and profile.Contests or {}
			return { week = week, went = book.went == true, weekly = book.weekly, rush = book.rush, rushDone = book.rushDone == true }
		end)(),
		feats = services.FeatService:Payload(profile),
		mastery = type(profile.Mastery) == "table" and profile.Mastery or {},
		codex = (function()
			local c = profile.Codex or {}
			local weapons = table.clone(c.Weapons or {})
			-- everything already in an armory counts as found
			for _, list in profile.Inventory or {} do
				for _, wid in list do weapons[wid] = true end
			end
			-- anything in the stash counts as found too (older profiles)
			local gear, uniques, sets = table.clone(c.Gear or {}), table.clone(c.Uniques or {}), table.clone(c.Sets or {})
			local g = profile.Gear
			for _, it in (type(g) == "table" and g.Stash) or {} do
				gear[it.base] = true
				if it.unique then uniques[it.unique] = true end
				if it.set then sets[it.set] = true end
			end
			return { foes = c.Foes or {}, weapons = weapons, boons = c.Boons or {}, gear = gear, uniques = uniques, sets = sets }
		end)(),
		totalRuns = profile.TotalRuns,
		totalKills = profile.TotalKills,
		lastRun = profile.LastRun,
		lastDailyClaim = profile.LastDailyClaim,
		classes = classList,
	}
end

-- Push the full profile snapshot + quest state to one player.
-- the player list shows each hero's deepest floor
local function leaderstats(player: Player, profile)
	local ls = player:FindFirstChild("leaderstats")
	if not ls then
		ls = Instance.new("Folder")
		ls.Name = "leaderstats"
		local best = Instance.new("IntValue")
		best.Name = "Best Floor"
		best.Parent = ls
		ls.Parent = player
	end
	local v = ls:FindFirstChild("Best Floor")
	if v then v.Value = profile.BestFloor or 0 end
	-- the castle's all-time board
	if services.LeaderboardService then services.LeaderboardService:Note(player, profile.BestFloor or 0) end
end

function PlayerManager:SyncProfile(player: Player)
	local payload = buildProfilePayload(player)
	if not payload then return end
	local profile = services.DataService:Get(player)
	if profile then leaderstats(player, profile) end
	services.PrestigeService:Badge(player)
	if profile then services.TrophyService:Show(player, profile) end
	Net:Get(Net.Names.ProfileSync):FireClient(player, payload)
	-- quests ride their own remote
	if services.QuestService then
		services.QuestService:Sync(player)
	end
	if services.BountyService then services.BountyService:Sync(player) end
end

-- Teleport a player to the Hub. `fromRun` just tags that we're coming back from
-- a finished run (the character's stats were mutated by the run, so we restore
-- sane Hub defaults here).
function PlayerManager:SendToHub(player: Player, _fromRun: boolean?)
	local character = player.Character
	if not character then return end
	-- a hero with a saved run belongs in that depth's lobby, not the castle
	local saved = services.RunManager and services.RunManager:GetSavedRun(player)
	if saved and saved.Disconnected and not services.RunManager:GetRunState(player) then
		-- they left mid-run: put them straight back on that floor
		if not player:GetAttribute("ResumePending") then
			player:SetAttribute("ResumePending", true)
			task.delay(2.5, function()
				player:SetAttribute("ResumePending", nil)
				if player.Parent and not services.RunManager:GetRunState(player) then
					Net:Get(Net.Names.Notify):FireClient(player, {
						text = "Welcome back: your run picks up where you left it.", rarity = "Epic",
					})
					services.RunManager:ResumeRun(player)
				end
			end)
		end
	elseif saved and services.SanctuaryService and not services.RunManager:GetRunState(player) then
		local home = services.SanctuaryService.homeBand(services.DataService:Get(player))
		services.SanctuaryService:SendTo(player, math.max(home, services.SanctuaryService.bandFor(saved.Floor or 10)))
		return
	end
	-- past floor 10 the castle is behind you: home is your depth's lobby
	if services.SanctuaryService and not services.RunManager:GetRunState(player) then
		local home = services.SanctuaryService.homeBand(services.DataService:Get(player))
		if home >= 1 then
			services.SanctuaryService:SendTo(player, home)
			return
		end
	end
	local hum = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if hum then
		hum.MaxHealth = 100
		hum.Health = 100
		hum.WalkSpeed = 24
	end
	if root then
		root.Anchored = false
		root.CFrame = Hub.spawnCFrame()
		-- kill any residual velocity from knockback during the run
		root.AssemblyLinearVelocity = Vector3.zero
	end
	if services.LightingController then services.LightingController:ApplyHub(player) end
	PlayerManager:ApplyHeroLook(player)
end

-- the player picked a body and colour for a hero, or a body for all of them ("*")
function PlayerManager:SetLook(player: Player, classId: string, body: any, dye: any)
	local profile = services.DataService:Get(player)
	if not profile then return end
	if type(profile.HeroLook) ~= "table" then profile.HeroLook = {} end
	if classId == "*" then
		for _, c in Classes.getOrdered() do
			local l = HeroLooks.of(profile, c.Id)
			profile.HeroLook[c.Id] = HeroLooks.clean({ Body = body, Dye = l.Dye })
		end
	elseif Classes[classId] and Classes[classId].Id == classId then
		profile.HeroLook[classId] = HeroLooks.clean({ Body = body, Dye = dye })
	else
		return
	end
	PlayerManager:ApplyHeroLook(player)
	PlayerManager:SyncProfile(player)
end

-- in the Hub the hero carries the selected class's weapon (the run sets its
-- own WeaponFamily; without either the gear falls back to sword and shield)
function PlayerManager:ApplyHeroLook(player: Player)
	local character = player.Character
	if not character or services.RunManager:GetRunState(player) then return end
	local profile = services.DataService:Get(player)
	local classId = services.RunManager:GetSelectedClass(player)
	local class = Classes[classId]
	if not class then return end
	local weaponId = class.StartingWeapon
	local chosen = profile and profile.EquippedWeapon and profile.EquippedWeapon[classId]
	if chosen and services.RunManager:OwnsWeapon(profile, classId, chosen) then weaponId = chosen end
	character:SetAttribute("WeaponFamily", nil) -- relaxed, unarmed stance in the Hub
	character:SetAttribute("WeaponGlow", nil)
	character:SetAttribute("WeaponId", weaponId)
	character:SetAttribute("HeroFamily", Weapons.familyOf(weaponId))
	character:SetAttribute("HeroLook", HeroLooks.encode(HeroLooks.of(profile, classId)))
	character:SetAttribute("HeroOutfit", classId)
	if profile then character:SetAttribute("GearLook", services.GearService:LookFor(profile, classId)) end
	services.CosmeticService:Apply(player)
	services.PrestigeService:Badge(player)
end

-- Heroes wear their class outfit, so the avatar's own clothes and
-- accessories (jackets, wings, back items...) would poke through it. Hair
-- stays; helms and hoods already hide it when they need to.
local function stripAvatarWear(inst: Instance)
	if inst:IsA("Shirt") or inst:IsA("Pants") or inst:IsA("ShirtGraphic") then
		inst:Destroy()
	elseif inst:IsA("Accessory") and inst.AccessoryType ~= Enum.AccessoryType.Hair then
		inst:Destroy()
	end
end

local function onCharacterAdded(player: Player, character: Model)
	for _, c in character:GetChildren() do stripAvatarWear(c) end
	character.ChildAdded:Connect(function(c) task.defer(stripAvatarWear, c) end)
	local hum = character:WaitForChild("Humanoid", 5)
	-- no auto-jump on phones: bumping into anything made the hero hop
	if hum and hum:IsA("Humanoid") then hum.AutoJumpEnabled = false end
	-- no passive health regen: drop Roblox's default "Health" script
	task.spawn(function()
		local regen = character:WaitForChild("Health", 5)
		if regen and regen:IsA("Script") then regen:Destroy() end
	end)
	-- Land in the hub on (re)spawn unless an active run is repositioning us.
	task.defer(function()
		if services.RunManager and services.RunManager:GetRunState(player) then
			return -- a run owns this character's placement
		end
		PlayerManager:SendToHub(player)
	end)
end

function PlayerManager:OnPlayerAdded(player: Player)
	services.DataService:Load(player)

	player.CharacterAdded:Connect(function(character)
		onCharacterAdded(player, character)
	end)
	if player.Character then
		onCharacterAdded(player, player.Character)
	end

	-- Sync shortly after join. We fire twice (fast, then a safety resend) so that
	-- if the client's listeners weren't ready for the first one, the second lands.
	task.delay(0.1, function()
		if player.Parent then PlayerManager:SyncProfile(player) end
	end)
	task.delay(1.0, function()
		if player.Parent then PlayerManager:SyncProfile(player) end
	end)
	-- the login streak pays out by itself a moment after joining
	task.delay(5, function()
		-- (a new player's first one comes after their first run)
		local profile = services.DataService:Get(player)
		if player.Parent and profile and (profile.TotalRuns or 0) >= 1 then services.MetaService:ClaimDaily(player, true) end
	end)
end

function PlayerManager:OnPlayerRemoving(player: Player)
	if services.RunManager then
		services.RunManager:CleanupPlayer(player)
	end
	services.DataService:Release(player)
end

function PlayerManager:Init(s)
	services = s
end

return PlayerManager
