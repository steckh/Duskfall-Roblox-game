--!strict
-- Net
-- Creates and caches every RemoteEvent the game uses. Both client and server
-- require this module, so the remote names can never drift out of sync.
-- Remotes are created lazily under ReplicatedStorage/Remotes.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Net = {}

-- The full list of remotes. Add new ones here only.
Net.Names = {
	-- client -> server
	StartRun = "StartRun",
	SelectHero = "SelectHero",
	SetLook = "SetLook", -- client -> server: a hero's body and outfit colour
	OpenHub = "OpenHub",
	ShowRespawnChoice = "ShowRespawnChoice",
	RespawnChoice = "RespawnChoice",
	ReviveOffer = "ReviveOffer", -- server -> client: you're down, revive?
	ReviveChoice = "ReviveChoice", -- client -> server: "use" | "buying" | "giveup"
	DawnChoice = "DawnChoice",
	RestChoice = "RestChoice", -- client -> server: "continue" | "lobby" | "stay" | "prestige:<Mark>"
	SanctuaryAction = "SanctuaryAction", -- client -> server: "resume" | "abandon" | "prestige:<Mark>"
	UsePotion = "UsePotion",
	SelectClass = "SelectClass",
	RequestAttack = "RequestAttack",
	RequestAbility = "RequestAbility",
	AbilityAim = "AbilityAim", -- client -> server: the aim while a path's ability goes on
	SelectUpgrade = "SelectUpgrade",
	BuyMetaUpgrade = "BuyMetaUpgrade",
	BuyTrophy = "BuyTrophy", -- client -> server: a boss's id
	UnlockClass = "UnlockClass",
	SoulData = "SoulData",
	SoulAction = "SoulAction",
	StoreData = "StoreData",
	StoreAction = "StoreAction",
	ClaimDaily = "ClaimDaily",
	RequestInteract = "RequestInteract",
	BuyShopItem = "BuyShopItem",
	RerollUpgrade = "RerollUpgrade",
	RerollShop = "RerollShop",
	StrangerDeal = "StrangerDeal", -- client -> server: which of the stranger's offers (n)
	EquipWeapon = "EquipWeapon",
	WeaponBag = "WeaponBag", -- both ways: ask for the run's weapons / { held, weapons, wait }
	WeaponSwap = "WeaponSwap", -- client -> server: hold this one (weaponId)
	RequestDodge = "RequestDodge",
	MarkIntroSeen = "MarkIntroSeen",
	MarkTutorialDone = "MarkTutorialDone",
	RequestDailyBoard = "RequestDailyBoard",
	GearAction = "GearAction",
	Chronicle = "Chronicle", -- client -> server: send me the book; server -> client: the last runs (ChronicleService)
	FeatTitle = "FeatTitle", -- client -> server: the feat whose title to wear ("" for none)
	CosmeticAction = "CosmeticAction",
	SaveSettings = "SaveSettings",
	AdminAction = "AdminAction", -- owner only; checked on the server
	CampAction = "CampAction", -- (op, n?): sleep | wake | camps | raid n | defend (CampService)
	PartyAction = "PartyAction", -- (op, userId?): invite | accept | decline | kick | leave | sync

	-- server -> client
	ShowDawn = "ShowDawn",
	RestOffer = "RestOffer", -- server -> client: the rest site every 10 floors
	SanctuaryInfo = "SanctuaryInfo", -- server -> client: you're in a lobby with a saved run
	Projectile = "Projectile",
	ProjectileEnd = "ProjectileEnd",
	UpdateHUD = "UpdateHUD",
	ShowUpgradeChoices = "ShowUpgradeChoices",
	CombatFeedback = "CombatFeedback",
	Notify = "Notify",
	QuestUpdate = "QuestUpdate",
	BountyUpdate = "BountyUpdate", -- the goals of the day and the week, see BountyService
	FloorSoon = "FloorSoon",
	FloorChanged = "FloorChanged",
	FloorReady = "FloorReady",
	RunEnded = "RunEnded",
	ProfileSync = "ProfileSync",
	PlayEffect = "PlayEffect",
	Minimap = "Minimap",
	RoomGoal = "RoomGoal", -- { id, left?, done?, of?, frac? } while a room's goal is on, { over, id } after
	YardAction = "YardAction", -- "foes", "deeper" or "leave", from the practice yard
	YardInfo = "YardInfo",     -- { on, left?, dps, best, floor, deeper? } or { on = false, timeUp, hero, tried, castle } (Client/YardPanel)
	StairVote = "StairVote", -- { lit, dark, of, mine?, left } while a party picks a stair, { over } after (Client/StairPanel)
	CampState = "CampState", -- { kind, ... }: the campfire's panel, sleep and raids (Client/CampUI)
	OpenShop = "OpenShop",
	StrangerTalk = "StrangerTalk", -- { id, line, gold, deals } to open the talk, { carried } what a hero has promised (Client/StrangerUI)
	DailyBoard = "DailyBoard",
	Signal = "Signal", -- both ways: a word or a gesture to friends (id, place) / { id, at, by, name }
	PartyState = "PartyState", -- { max, leader, members, invites }
	LightScene = "LightScene", -- which light this player stands in (Shared/LightScenes)
}

local function getRemotesFolder(): Folder
	local folder = ReplicatedStorage:FindFirstChild("Remotes")
	if not folder then
		if RunService:IsServer() then
			folder = Instance.new("Folder")
			folder.Name = "Remotes"
			folder.Parent = ReplicatedStorage
		else
			-- client waits for the server to build it
			folder = ReplicatedStorage:WaitForChild("Remotes", 10)
		end
	end
	return folder :: Folder
end

local cache: { [string]: RemoteEvent } = {}

function Net:Get(name: string): RemoteEvent
	if cache[name] then
		return cache[name]
	end
	local folder = getRemotesFolder()
	local remote = folder:FindFirstChild(name)
	if not remote then
		if RunService:IsServer() then
			remote = Instance.new("RemoteEvent")
			remote.Name = name
			remote.Parent = folder
		else
			remote = folder:WaitForChild(name, 10)
		end
	end
	cache[name] = remote :: RemoteEvent
	return cache[name]
end

-- Server-only: pre-create all remotes at startup.
function Net:Init()
	assert(RunService:IsServer(), "Net:Init must run on the server")
	for _, name in Net.Names do
		Net:Get(name)
	end
end

return Net
