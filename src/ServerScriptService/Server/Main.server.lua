--!strict
-- Main (server bootstrap)
-- This is the single Script that boots the whole backend. It:
--   1. pre-creates all RemoteEvents
--   2. builds the Hub
--   3. constructs every service into one `services` table
--   4. injects that table into each service via :Init(services)
--   5. wires client->server RemoteEvents to the right service methods
--   6. wires the player lifecycle to PlayerManager
--
-- Services never require each other directly (that would risk circular requires);
-- instead they reach siblings lazily through the shared `services` table.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)

local server = script.Parent

-- ===== construct services =====
local services = {
	DataService = require(server.DataService),
	ProjectileService = require(server.ProjectileService),
	CombatService = require(server.CombatService),
	WeaponAuras = require(server.WeaponAuras),
	WeaponBag = require(server.WeaponBag),
	PathService = require(server.PathService),
	Lamps = require(server.Lamps),
	Hunger = require(server.Hunger),
	EnemyService = require(server.EnemyService),
	ArgusTargeting = require(server.ArgusTargeting),
	DungeonGenerator = require(server.DungeonGenerator),
	UpgradeService = require(server.UpgradeService),
	QuestService = require(server.QuestService),
	BountyService = require(server.BountyService),
	AbilityService = require(server.AbilityService),
	MetaService = require(server.MetaService),
	RunManager = require(server.RunManager),
	PlayerManager = require(server.PlayerManager),
	DropService = require(server.DropService),
	LightingController = require(server.LightingController),
	FloorGenerator = require(server.FloorGenerator),
	RoomController = require(server.RoomController),
	RoomGoals = require(server.RoomGoals),
	DarkStair = require(server.DarkStair),
	Yard = require(server.Yard),
	FoeSquads = require(server.FoeSquads),
	Hazards = require(server.Hazards),
	PactRules = require(server.PactRules),
	SpecialRooms = require(server.SpecialRooms),
	Hub = require(server.Hub),
	NewsBoard = require(server.NewsBoard),
	TrophyService = require(server.TrophyService),
	MasteryService = require(server.MasteryService),
	BadgeAwards = require(server.BadgeAwards),
	MonetizationService = require(server.MonetizationService),
	SkillService = require(server.SkillService),
	SoulService = require(server.SoulService),
	DailyService = require(server.DailyService),
	GearService = require(server.GearService),
	CosmeticService = require(server.CosmeticService),
	Analytics = require(server.Analytics),
	SanctuaryService = require(server.SanctuaryService),
	LeaderboardService = require(server.LeaderboardService),
	AdminService = require(server.AdminService),
	PartyService = require(server.PartyService),
	BondService = require(server.BondService),
	PrestigeService = require(server.PrestigeService),
	ShadeService = require(server.ShadeService),
	CampService = require(server.CampService),
	CampRaids = require(server.CampRaids),
	StrangerService = require(server.StrangerService),
	FeatService = require(server.FeatService),
	ChronicleService = require(server.ChronicleService),
}

local Hub = require(server.Hub)

-- ===== boot =====
Net:Init()

-- Init order: DataService first (autosave + BindToClose), then everything else.
-- Order is otherwise flexible because services resolve each other at call time.
local initOrder = {
	"DataService",
	"Analytics",
	"ProjectileService",
	"DungeonGenerator",
	"EnemyService",
	"ArgusTargeting",
	"CombatService",
	"WeaponAuras",
	"WeaponBag",
	"PathService",
	"Lamps",
	"Hunger",
	"UpgradeService",
	"QuestService",
	"BountyService",
	"AbilityService",
	"MetaService",
	"DropService",
	"LightingController",
	"FloorGenerator",
	"RoomController",
	"RoomGoals",
	"Hazards",
	"Yard",
	"FoeSquads",
	"PactRules",
	"SpecialRooms",
	"Hub",
	"NewsBoard", -- after the Hub: it stands in it
	"MasteryService",
	"TrophyService", -- and so does its shelf
	"BadgeAwards",
	"MonetizationService",
	"SkillService",
	"SoulService",
	"DailyService",
	"GearService",
	"CosmeticService",
	"SanctuaryService",
	"LeaderboardService",
	"AdminService",
	"PartyService",
	"BondService",
	"PrestigeService",
	"RunManager",
	"ShadeService", -- after RunManager: a kill is paid before its shade is
	"CampService",
	"CampRaids",
	"ChronicleService",
	"FeatService", -- after RunManager and the rest: it reads what they wrote
	"StrangerService",
	"PlayerManager",
}
for name, svc in services do
	if svc.Init and not table.find(initOrder, name) then warn("[Main] never started: " .. name) end
end
for _, name in initOrder do
	local svc = services[name]
	if svc and svc.Init then
		svc:Init(services)
	end
end

-- ===== wire client -> server remotes =====
local function onServer(remoteName: string, handler: (Player, ...any) -> ())
	Net:Get(remoteName).OnServerEvent:Connect(function(player, ...)
		-- defensive: never let one bad client packet take down the handler loop
		local ok, err = pcall(handler, player, ...)
		if not ok then
			warn(("[%s] handler error: %s"):format(remoteName, tostring(err)))
		end
	end)
end

-- a saved run (rest sites, every 10 floors) locks the castle's upgrades
local function locked(player: Player): boolean
	return services.RunManager:UpgradesLocked(player)
end

onServer(Net.Names.YardAction, function(player, what) services.Yard:HandleAction(player, what) end)

onServer(Net.Names.StartRun, function(player, classId, seed, pacts, mode)
	if locked(player) then return end
	if typeof(classId) ~= "string" then return end
	-- the Daily Descent: the server picks the seed and pact, not the client
	if mode == "daily" then
		services.RunManager:StartRun(player, classId, nil, nil, { daily = true })
		return
	elseif mode == "practice" then
		services.RunManager:StartRun(player, classId, nil, nil, { practice = true })
		return
	elseif mode == "weekly" or mode == "rush" then
		services.RunManager:StartRun(player, classId, nil, nil, { contest = mode })
		return
	end
	local cleanSeed = nil
	if typeof(seed) == "number" and math.abs(seed) < 2 ^ 53 then -- (not NaN, not infinite)
		cleanSeed = math.floor(seed)
	end
	services.RunManager:StartRun(player, classId, cleanSeed, pacts)
end)

onServer(Net.Names.FloorReady, function(player)
	services.RunManager:FloorReady(player)
end)
onServer(Net.Names.SelectClass, function(player, classId)
	-- "SelectClass" is a lightweight preview/confirm hook; the actual run starts
	-- via StartRun. We simply re-sync so the UI can reflect any unlock state.
	services.PlayerManager:SyncProfile(player)
end)

onServer(Net.Names.RequestAttack, function(player, aimDirection)
	local dir = nil
	if typeof(aimDirection) == "Vector3" and aimDirection.Magnitude == aimDirection.Magnitude and aimDirection.Magnitude < 1e4 then
		dir = aimDirection
	end
	services.CombatService:HandlePlayerAttack(player, dir)
end)

onServer(Net.Names.RequestAbility, function(player, aim, slot)
	-- the client's aim, flattened; anything malformed falls back to facing
	local clean = nil
	if typeof(aim) == "Vector3" and aim.Magnitude == aim.Magnitude and aim.Magnitude < 1e4 then
		local flat = Vector3.new(aim.X, 0, aim.Z)
		if flat.Magnitude > 0.01 then clean = flat.Unit end
	end
	services.AbilityService:HandleRequest(player, clean, typeof(slot) == "number" and slot or 1)
end)

onServer(Net.Names.AbilityAim, function(player, aim)
	services.AbilityService:HandleAim(player, aim)
end)

onServer(Net.Names.SelectUpgrade, function(player, upgradeId)
	if typeof(upgradeId) ~= "string" then return end
	services.UpgradeService:HandleSelect(player, upgradeId)
end)

onServer(Net.Names.RerollUpgrade, function(player)
	services.UpgradeService:Reroll(player)
end)

onServer(Net.Names.RerollShop, function(player)
	services.SpecialRooms:RerollShop(player)
end)

onServer(Net.Names.EquipWeapon, function(player, classId, weaponId)
	if typeof(classId) ~= "string" or typeof(weaponId) ~= "string" then return end
	if locked(player) then return end
	services.MetaService:EquipWeapon(player, classId, weaponId)
end)

onServer(Net.Names.BuyMetaUpgrade, function(player, upgradeId)
	if typeof(upgradeId) ~= "string" then return end
	if locked(player) then return end
	services.MetaService:BuyMetaUpgrade(player, upgradeId)
end)

onServer(Net.Names.BuyTrophy, function(player, id)
	if locked(player) then return end
	services.TrophyService:Buy(player, id)
end)

onServer(Net.Names.UnlockClass, function(player, classId)
	if typeof(classId) ~= "string" then return end
	if locked(player) then return end
	services.MetaService:UnlockClass(player, classId)
end)

onServer(Net.Names.StoreAction, function(player, action)
	services.MonetizationService:HandleAction(player, action)
end)

onServer(Net.Names.SoulAction, function(player, action)
	if typeof(action) == "table" and action.op ~= nil and action.op ~= "open" and locked(player) then return end
	services.SoulService:HandleAction(player, action)
end)

onServer(Net.Names.ClaimDaily, function(player)
	services.MetaService:ClaimDaily(player)
end)

onServer(Net.Names.RequestInteract, function(player)
	if services.RunManager:GetRunState(player) then
		services.RoomController:HandleInteract(player)
	else
		services.Hub:HandleInteract(player)
	end
end)

onServer(Net.Names.SelectHero, function(player, classId)
	if typeof(classId) ~= "string" then return end
	if locked(player) then
		-- the menu has already moved on: put it back on the hero of the saved run
		Net:Get(Net.Names.Notify):FireClient(player, { kind = "hero", hero = services.RunManager:GetSelectedClass(player) })
		return
	end
	services.RunManager:SetSelectedClass(player, classId)
end)

onServer(Net.Names.SetLook, function(player, classId, body, dye)
	if typeof(classId) ~= "string" then return end
	services.PlayerManager:SetLook(player, classId, body, dye)
end)

onServer(Net.Names.RestChoice, function(player, choice)
	services.RunManager:HandleRestChoice(player, tostring(choice))
end)
onServer(Net.Names.DawnChoice, function(player, choice)
	services.RunManager:HandleDawnChoice(player, tostring(choice))
end)
onServer(Net.Names.ReviveChoice, function(player, choice)
	services.CombatService:HandleReviveChoice(player, tostring(choice))
end)
onServer(Net.Names.RespawnChoice, function(player, choice)
	services.RunManager:HandleRespawnChoice(player, tostring(choice))
end)

onServer(Net.Names.UsePotion, function(player, slot)
	if typeof(slot) ~= "number" then return end
	services.RunManager:UsePotion(player, slot)
end)

onServer(Net.Names.BuyShopItem, function(player, slot)
	if typeof(slot) ~= "string" then return end
	services.SpecialRooms:BuyShopItem(player, slot)
end)

onServer(Net.Names.Chronicle, function(player) services.ChronicleService:Send(player) end)

onServer(Net.Names.FeatTitle, function(player, id)
	if typeof(id) ~= "string" or #id > 40 then return end
	services.FeatService:Wear(player, id)
end)

onServer(Net.Names.StrangerDeal, function(player, n)
	if typeof(n) ~= "number" or n % 1 ~= 0 then return end
	services.StrangerService:Take(player, n)
end)



onServer(Net.Names.MarkIntroSeen, function(player)
	local profile = services.DataService:Get(player)
	if profile then profile.SeenIntro = true end
	services.Analytics:Onboarding(player, services.Analytics.ONBOARDING.IntroFinished)
end)

-- player options (audio, shake, damage numbers): validated, then kept on the profile
onServer(Net.Names.SaveSettings, function(player, s)
	local profile = services.DataService:Get(player)
	if not profile or type(s) ~= "table" then return end
	local function vol(v) return (type(v) == "number" and v == v) and math.clamp(math.floor(v * 4 + 0.5) / 4, 0, 1) or 1 end
	profile.Settings = {
		music = vol(s.music), sfx = vol(s.sfx),
		shake = s.shake ~= false, numbers = s.numbers ~= false,
		rmbAbility = s.rmbAbility == true,
		fx = (s.fx == "low" or s.fx == "high") and s.fx or "auto",
		campRaids = s.campRaids ~= false,
	}
	services.CampService:SettingChanged(player)
end)

onServer(Net.Names.CampAction, function(player, op, arg)
	if typeof(op) ~= "string" then return end
	services.CampService:HandleAction(player, op, arg)
end)

onServer(Net.Names.MarkTutorialDone, function(player)
	local profile = services.DataService:Get(player)
	if profile then profile.TutorialDone = true end
end)

onServer(Net.Names.RequestDodge, function(player, dir)
	local clean = nil
	if typeof(dir) == "Vector3" and dir.Magnitude == dir.Magnitude and dir.Magnitude < math.huge then
		clean = Vector3.new(dir.X, 0, dir.Z)
	end
	services.CombatService:Dodge(player, clean)
end)

-- ===== player lifecycle =====
Players.PlayerAdded:Connect(function(player)
	services.PlayerManager:OnPlayerAdded(player)
end)
Players.PlayerRemoving:Connect(function(player)
	services.PlayerManager:OnPlayerRemoving(player)
end)
-- handle anyone already in-game when the script starts (Studio play solo)
for _, player in Players:GetPlayers() do
	task.spawn(function()
		services.PlayerManager:OnPlayerAdded(player)
	end)
end

print("[RoguelikeRPG] Server booted.")
