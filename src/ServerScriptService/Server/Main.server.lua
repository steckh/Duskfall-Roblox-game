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
	EnemyService = require(server.EnemyService),
	DungeonGenerator = require(server.DungeonGenerator),
	UpgradeService = require(server.UpgradeService),
	QuestService = require(server.QuestService),
	AbilityService = require(server.AbilityService),
	MetaService = require(server.MetaService),
	RunManager = require(server.RunManager),
	PlayerManager = require(server.PlayerManager),
	DropService = require(server.DropService),
	LightingController = require(server.LightingController),
	FloorGenerator = require(server.FloorGenerator),
	RoomController = require(server.RoomController),
	SpecialRooms = require(server.SpecialRooms),
	Hub = require(server.Hub),
	MonetizationService = require(server.MonetizationService),
	SkillService = require(server.SkillService),
	DailyService = require(server.DailyService),
	GearService = require(server.GearService),
	CosmeticService = require(server.CosmeticService),
	Analytics = require(server.Analytics),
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
	"CombatService",
	"UpgradeService",
	"QuestService",
	"AbilityService",
	"MetaService",
	"DropService",
	"LightingController",
	"FloorGenerator",
	"RoomController",
	"SpecialRooms",
	"Hub",
	"MonetizationService",
	"SkillService",
	"DailyService",
	"GearService",
	"CosmeticService",
	"RunManager",
	"PlayerManager",
}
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

onServer(Net.Names.StartRun, function(player, classId, seed, pacts, mode)
	if typeof(classId) ~= "string" then return end
	-- the Daily Descent: the server picks the seed and pact, not the client
	if mode == "daily" then
		services.RunManager:StartRun(player, classId, nil, nil, { daily = true })
		return
	end
	local cleanSeed = nil
	if typeof(seed) == "number" and seed == seed then -- not NaN
		cleanSeed = math.floor(seed)
	end
	services.RunManager:StartRun(player, classId, cleanSeed, pacts)
end)

onServer(Net.Names.SelectClass, function(player, classId)
	-- "SelectClass" is a lightweight preview/confirm hook; the actual run starts
	-- via StartRun. We simply re-sync so the UI can reflect any unlock state.
	services.PlayerManager:SyncProfile(player)
end)

onServer(Net.Names.RequestAttack, function(player, aimDirection)
	local dir = nil
	if typeof(aimDirection) == "Vector3" then
		dir = aimDirection
	end
	services.CombatService:HandlePlayerAttack(player, dir)
end)

onServer(Net.Names.RequestAbility, function(player)
	services.AbilityService:HandleRequest(player)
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
	services.MetaService:EquipWeapon(player, classId, weaponId)
end)

onServer(Net.Names.BuyMetaUpgrade, function(player, upgradeId)
	if typeof(upgradeId) ~= "string" then return end
	services.MetaService:BuyMetaUpgrade(player, upgradeId)
end)

onServer(Net.Names.UnlockClass, function(player, classId)
	if typeof(classId) ~= "string" then return end
	services.MetaService:UnlockClass(player, classId)
end)

onServer(Net.Names.UpgradeSkill, function(player, skillId)
	if typeof(skillId) ~= "string" then return end
	services.SkillService:Upgrade(player, skillId)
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
	services.RunManager:SetSelectedClass(player, classId)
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

onServer(Net.Names.SetBlocking, function(player, isBlocking, facing)
	-- facing is the client's aim direction; without it the shield's frontal-arc
	-- check has nothing to compare against and never blocks a hit.
	local cleanFacing = nil
	if typeof(facing) == "Vector3" and facing.Magnitude == facing.Magnitude and facing.Magnitude < math.huge then
		cleanFacing = facing
	end
	services.CombatService:SetBlocking(player, isBlocking == true, cleanFacing)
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
	}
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
