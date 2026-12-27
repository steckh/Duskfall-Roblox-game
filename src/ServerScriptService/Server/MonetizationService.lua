--!strict
-- MonetizationService
-- Everything bought with Robux:
--   * Game Passes: the gated heroes (written into UnlockedClasses, so the rest of
--     the game treats them like any unlock), the Grimoire, the Exalted Armory and
--     the Echo Lantern. Cosmetic passes are read by CosmeticService.
--   * Developer Products: Soul Shards, Echoes, Phoenix Feathers, Descent Keys.
--     ProcessReceipt grants each purchase exactly once: the receipt id is stored
--     on the profile and the profile is saved before Roblox is told it's done.
-- The Store screen (Client/StoreUI) reads StoreData and sends StoreAction.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Monetization = require(ReplicatedStorage.Shared.Monetization)
local Classes = require(ReplicatedStorage.Shared.Classes)
local Abilities = require(ReplicatedStorage.Shared.Abilities)
local Weapons = require(ReplicatedStorage.Shared.Weapons)
local Net = require(ReplicatedStorage.Shared.Net)

local MonetizationService = {}
local services

local RECEIPTS_KEPT = 100

-- cache: [userId][passId] = bool, so we don't hammer the web API
local ownsCache: { [number]: { [number]: boolean } } = {}
-- a check that failed is asked again after a while, not taken for a no
local askAgainAt: { [string]: number } = {}
local ASK_AGAIN = 20

local function checkOwns(player: Player, passId: number): boolean
	if passId == 0 then return false end  -- not configured yet
	ownsCache[player.UserId] = ownsCache[player.UserId] or {}
	local cached = ownsCache[player.UserId][passId]
	if cached ~= nil then return cached end
	local key = player.UserId .. "/" .. passId
	if os.clock() < (askAgainAt[key] or 0) then return false end
	local ok, owns = pcall(function()
		return MarketplaceService:UserOwnsGamePassAsync(player.UserId, passId)
	end)
	if not ok then
		askAgainAt[key] = os.clock() + ASK_AGAIN
		return false
	end
	askAgainAt[key] = nil
	-- (bought while we were asking: that answer stands)
	if ownsCache[player.UserId] == nil then ownsCache[player.UserId] = {} end
	if ownsCache[player.UserId][passId] == nil then ownsCache[player.UserId][passId] = owns == true end
	return ownsCache[player.UserId][passId]
end

-- the profile's store state, created on first use
local function storeOf(profile)
	local s = profile.Store
	if type(s) ~= "table" then
		s = {}
		profile.Store = s
	end
	s.Feathers = s.Feathers or 0
	s.DeepStarts = s.DeepStarts or 0
	s.Receipts = s.Receipts or {}
	s.ReceiptOrder = s.ReceiptOrder or {}
	if s.AutoFeather == nil then s.AutoFeather = true end
	s.AbilityChoice = s.AbilityChoice or {}
	return s
end
MonetizationService.StoreOf = storeOf

local function notify(player: Player, text: string, rarity: string?)
	Net:Get(Net.Names.Notify):FireClient(player, { text = text, rarity = rarity or "Rare" })
end

-- does this player own a Game Pass? (cached; false for an unset 0 ID)
function MonetizationService:Owns(player: Player, passId: number): boolean
	return checkOwns(player, passId)
end

-- does this player own one of the Store's passes ("Grimoire", "Armory", "EchoBoost")?
function MonetizationService:OwnsPass(player: Player, id: string): boolean
	local pass = Monetization.pass(id)
	if not pass then return false end
	-- Studio only: test grants, since passes can't be bought in Studio
	if RunService:IsStudio() then
		local profile = services.DataService:Get(player)
		local s = profile and profile.Store
		if s and s.TestPasses and s.TestPasses[id] then return true end
	end
	return checkOwns(player, pass.PassId)
end

-- the Exalted weapons, put into every hero's armory
local function grantArmory(player: Player): boolean
	local profile = services.DataService:Get(player)
	if not profile then return false end
	profile.Inventory = profile.Inventory or {}
	local added = false
	for _, c in Classes.getOrdered() do
		profile.Inventory[c.Id] = profile.Inventory[c.Id] or {}
		local inv = profile.Inventory[c.Id]
		for _, wid in Weapons.PREMIUM do
			if not table.find(inv, wid) then
				table.insert(inv, wid)
				added = true
			end
		end
	end
	return added
end

-- ===== what the Store screen draws =====
local function payload(player: Player)
	local profile = services.DataService:Get(player)
	if not profile then return nil end
	local s = storeOf(profile)
	local soul = profile.Soul
	local classId = services.RunManager:GetSelectedClass(player)
	local class = Classes[classId]
	local owned = {}
	for _, p in Monetization.Passes do owned[p.Id] = MonetizationService:OwnsPass(player, p.Id) end
	local heroes = {}
	for _, entry in Monetization.allGated() do
		local c = Classes[entry.classId]
		table.insert(heroes, {
			classId = entry.classId, name = c and c.Name or entry.classId, passId = entry.passId,
			owned = profile.UnlockedClasses[entry.classId] == true,
			color = c and c.Color, ability = c and Abilities[c.Ability] and Abilities[c.Ability].Name,
		})
	end
	table.sort(heroes, function(a, b) return a.name < b.name end)
	local abilities = {}
	for _, c in Classes.getOrdered() do
		local a = Abilities[c.Ability]
		if a then table.insert(abilities, { id = c.Ability, name = a.Name, from = c.Name, desc = a.Description }) end
	end
	-- the old Duelist's own ability, now only learned here
	local cuts = Abilities.ThousandCuts
	table.insert(abilities, { id = cuts.Id, name = cuts.Name, from = "Duelist", desc = cuts.Description })
	return {
		shards = soul and soul.Shards or 0,
		echoes = profile.Echoes or 0,
		feathers = s.Feathers,
		deepStarts = s.DeepStarts,
		autoFeather = s.AutoFeather,
		deepArm = s.DeepArm,
		deepFloors = Monetization.deepStartFloors(profile.BestFloor or 0),
		bestFloor = profile.BestFloor or 0,
		owned = owned,
		heroes = heroes,
		classId = classId,
		className = class and class.Name or classId,
		classAbility = class and class.Ability,
		abilityChoice = s.AbilityChoice[classId],
		abilities = abilities,
		inRun = services.RunManager:GetRunState(player) ~= nil,
	}
end

function MonetizationService:Push(player: Player, open: boolean?)
	local d = payload(player)
	if not d then return end
	d.open = open == true
	Net:Get(Net.Names.StoreData):FireClient(player, d)
end

-- ===== Store actions from the client =====
function MonetizationService:HandleAction(player: Player, action)
	if typeof(action) ~= "table" then return end
	local profile = services.DataService:Get(player)
	if not profile then return end
	local s = storeOf(profile)
	local op = action.op
	if op == "open" then
		MonetizationService:Push(player, true)
		return
	elseif op == "feather" then
		s.AutoFeather = action.on == true
	elseif op == "deep" then
		-- arm a Descent Key for the next run (or disarm with no floor)
		local f = action.floor
		if f == nil then
			s.DeepArm = nil
		elseif typeof(f) == "number" and table.find(Monetization.deepStartFloors(profile.BestFloor or 0), f) then
			if s.DeepStarts <= 0 then
				notify(player, "You have no Descent Keys.", "Common")
			else
				s.DeepArm = f
				notify(player, ("Your next run starts on <b>floor %d</b>."):format(f), "Rare")
			end
		end
	elseif op == "ability" then
		if not MonetizationService:OwnsPass(player, "Grimoire") then return end
		if services.RunManager:GetRunState(player) then
			notify(player, "Choose abilities between runs.", "Common")
			return
		end
		local classId = services.RunManager:GetSelectedClass(player)
		local id = action.id
		if id == nil or (typeof(id) == "string" and Abilities[id] and not (Abilities[id] :: any).Path) then
			-- choosing the hero's own ability clears the override
			local class = Classes[classId]
			if class and id == class.Ability then id = nil end
			s.AbilityChoice[classId] = id
		end
	end
	MonetizationService:Push(player, false)
end

-- ===== hooks the run uses =====

-- the ability a hero takes into a run (a Grimoire choice, or its own)
function MonetizationService:AbilityFor(player: Player, classId: string, default: string): string
	local profile = services.DataService:Get(player)
	if not profile then return default end
	local choice = storeOf(profile).AbilityChoice[classId]
	if choice and Abilities[choice] and MonetizationService:OwnsPass(player, "Grimoire") then
		return choice
	end
	return default
end

-- at run start: spend the armed Descent Key, if any; returns the floor to start on
function MonetizationService:TakeDeepStart(player: Player): number?
	local profile = services.DataService:Get(player)
	if not profile then return nil end
	local s = storeOf(profile)
	local f = s.DeepArm
	s.DeepArm = nil
	if not f or s.DeepStarts <= 0 then return nil end
	if not table.find(Monetization.deepStartFloors(profile.BestFloor or 0), f) then return nil end
	s.DeepStarts -= 1
	return f
end

-- on a killing blow: burn a Phoenix Feather (once per run) if the player has one
function MonetizationService:UseFeather(player: Player, runState): boolean
	if runState.FeatherUsed then return false end
	local profile = services.DataService:Get(player)
	if not profile then return false end
	local s = storeOf(profile)
	if not s.AutoFeather or s.Feathers <= 0 then return false end
	s.Feathers -= 1
	runState.FeatherUsed = true
	return true
end

-- Echo Lantern: the multiplier on Echoes earned from a run
function MonetizationService:EchoMult(player: Player): number
	return MonetizationService:OwnsPass(player, "EchoBoost") and Monetization.ECHO_BOOST or 1
end

-- A run ended before Roblox could say whether they own the Lantern: what it
-- would have added is noted down and paid as soon as we know (RefreshFor).
function MonetizationService:LanternLater(player: Player, echoes: number)
	local pass = Monetization.pass("EchoBoost")
	local profile = services.DataService:Get(player)
	if not pass or pass.PassId == 0 or not profile or MonetizationService:OwnsPass(player, "EchoBoost") then return end
	local known = ownsCache[player.UserId]
	if known and known[pass.PassId] ~= nil then return end
	local s = storeOf(profile)
	s.LanternDue = (s.LanternDue or 0) + math.floor(echoes * (Monetization.ECHO_BOOST - 1))
end
local function payLantern(player: Player, profile): boolean
	local s = storeOf(profile)
	local owned = MonetizationService:OwnsPass(player, "EchoBoost")
	local pass = Monetization.pass("EchoBoost")
	local known = ownsCache[player.UserId]
	if not s.LanternDue or not (owned or pass and known and known[pass.PassId] ~= nil) then return false end
	local due = s.LanternDue
	s.LanternDue = nil
	if not owned or due <= 0 then return false end
	profile.Echoes = (profile.Echoes or 0) + due
	notify(player, ("Echo Lantern: +%d Echoes from your last run."):format(due), "Epic")
	return true
end

-- ===== granting =====

local function grantProduct(player: Player, product)
	local profile = services.DataService:Get(player)
	local g = product.Grant
	local s = storeOf(profile)
	if g.Shards and services.SoulService then services.SoulService:GrantShards(player, g.Shards) end
	if g.Echoes then
		profile.Echoes = (profile.Echoes or 0) + g.Echoes
		if services.Analytics then services.Analytics:Echoes(player, g.Echoes, "IAP", product.Id) end
	end
	if g.Feathers then
		s.Feathers += g.Feathers
		-- bought while down: rise right away
		if services.CombatService then
			task.defer(function() services.CombatService:TryRevive(player) end)
		end
	end
	if g.DeepStarts then s.DeepStarts += g.DeepStarts end
	if g.SoulReset and services.SoulService then services.SoulService:ResetTree(player) end
end

-- purchases granted here whose save hasn't gone through yet
local unsaved: { [string]: boolean } = {}

-- one Developer Product purchase. Grant once, record it, save, then confirm.
local function processReceipt(info): Enum.ProductPurchaseDecision
	local player = Players:GetPlayerByUserId(info.PlayerId)
	if not player then return Enum.ProductPurchaseDecision.NotProcessedYet end
	local profile = services.DataService:Get(player)
	if not profile then return Enum.ProductPurchaseDecision.NotProcessedYet end
	local s = storeOf(profile)
	local pid = tostring(info.PurchaseId)
	if s.Receipts[pid] and not unsaved[pid] then return Enum.ProductPurchaseDecision.PurchaseGranted end
	local product = Monetization.productByRobloxId(info.ProductId)
	if not product then
		warn(("[Monetization] unknown product %s"):format(tostring(info.ProductId)))
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	-- a profile that can't save would lose the purchase: let Roblox retry later
	-- (Studio plays without saving, unless it runs on a test save)
	local studio = RunService:IsStudio() and workspace:GetAttribute("QAStore") == nil
	if not profile._canSave and not studio then return Enum.ProductPurchaseDecision.NotProcessedYet end
	if not s.Receipts[pid] then
		unsaved[pid] = true
		s.Receipts[pid] = true
		table.insert(s.ReceiptOrder, pid)
		while #s.ReceiptOrder > RECEIPTS_KEPT do
			s.Receipts[table.remove(s.ReceiptOrder, 1)] = nil
		end
		grantProduct(player, product)
	end
	if not studio and not services.DataService:Save(player) then
		-- granted and recorded in memory only. Roblox asks again: here that tries
		-- the save once more without granting twice, and on another server it
		-- grants on the profile that never heard of it
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	unsaved[pid] = nil
	notify(player, ("Thank you! <b>%s</b> is yours."):format(product.Name), "Legendary")
	if services.PlayerManager then services.PlayerManager:SyncProfile(player) end
	MonetizationService:Push(player, false)
	if services.Analytics then services.Analytics:Custom(player, "Purchase_" .. product.Id, product.Price) end
	return Enum.ProductPurchaseDecision.PurchaseGranted
end
MonetizationService._processReceipt = processReceipt -- for the test rig

-- Studio only: give this player a pass without buying it (testing)
function MonetizationService:TestGrantPass(player: Player, id: string)
	if not RunService:IsStudio() then return end
	local profile = services.DataService:Get(player)
	if not profile then return end
	local s = storeOf(profile)
	s.TestPasses = s.TestPasses or {}
	s.TestPasses[id] = true
	if id == "Armory" then grantArmory(player) end
end

-- check every pass for this player and apply what they own
function MonetizationService:RefreshFor(player: Player)
	local profile = services.DataService:Get(player)
	if not profile then return end
	local changed = false
	for _, entry in Monetization.allGated() do
		if checkOwns(player, entry.passId) and not profile.UnlockedClasses[entry.classId] then
			profile.UnlockedClasses[entry.classId] = true
			changed = true
		end
	end
	if MonetizationService:OwnsPass(player, "Armory") and grantArmory(player) then changed = true end
	MonetizationService:OwnsPass(player, "Grimoire") -- (so the answer is there when it is needed)
	if payLantern(player, profile) then changed = true end
	if changed and services.PlayerManager then
		services.PlayerManager:SyncProfile(player)
	end
end

function MonetizationService:Init(s)
	services = s

	MarketplaceService.ProcessReceipt = processReceipt

	-- when a Game Pass purchase completes, grant it immediately
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, wasPurchased)
		if not wasPurchased then return end
		ownsCache[player.UserId] = ownsCache[player.UserId] or {}
		ownsCache[player.UserId][passId] = true
		local profile = services.DataService:Get(player)
		if not profile then return end
		for _, entry in Monetization.allGated() do
			if entry.passId == passId then
				profile.UnlockedClasses[entry.classId] = true
			end
		end
		for _, p in Monetization.Passes do
			if p.PassId == passId then
				notify(player, ("Thank you! <b>%s</b> is yours."):format(p.Name), "Legendary")
				if p.Id == "Armory" then grantArmory(player) end
			end
		end
		if services.PlayerManager then services.PlayerManager:SyncProfile(player) end
		MonetizationService:Push(player, false)
	end)

	-- check anyone already in, and everyone who joins
	local function follow(p: Player)
		-- as soon as the profile is there (a slow save, or a lock another server
		-- still holds, can take a while), and again later for a check that failed
		while p.Parent and not services.DataService:Get(p) do task.wait(0.5) end
		for _, wait in { 1, ASK_AGAIN + 5, 60 } do
			task.wait(wait)
			if not p.Parent then return end
			MonetizationService:RefreshFor(p)
		end
	end
	for _, p in Players:GetPlayers() do task.spawn(follow, p) end
	Players.PlayerAdded:Connect(function(p) task.spawn(follow, p) end)
	Players.PlayerRemoving:Connect(function(p)
		ownsCache[p.UserId] = nil
	end)
end

return MonetizationService
