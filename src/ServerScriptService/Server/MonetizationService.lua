--!strict
-- MonetizationService
-- Grants Robux-gated hero classes when the player owns the matching Game Pass.
-- On join (and whenever a purchase finishes) it checks ownership and writes the
-- unlock straight into the profile's UnlockedClasses, so the rest of the game
-- (hero select, StartRun) treats an owned gated class exactly like any unlocked
-- one -- no special-casing needed elsewhere.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Monetization = require(ReplicatedStorage.Shared.Monetization)

local MonetizationService = {}
local services

-- cache: [userId][passId] = bool, so we don't hammer the web API
local ownsCache: { [number]: { [number]: boolean } } = {}

local function checkOwns(player: Player, passId: number): boolean
	if passId == 0 then return false end  -- not configured yet
	ownsCache[player.UserId] = ownsCache[player.UserId] or {}
	local cached = ownsCache[player.UserId][passId]
	if cached ~= nil then return cached end
	local ok, owns = pcall(function()
		return MarketplaceService:UserOwnsGamePassAsync(player.UserId, passId)
	end)
	owns = ok and owns == true
	ownsCache[player.UserId][passId] = owns
	return owns
end

-- does this player own a Game Pass? (cached; false for an unset 0 ID)
function MonetizationService:Owns(player: Player, passId: number): boolean
	return checkOwns(player, passId)
end

-- check every gated class for this player and unlock the ones they own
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
	if changed and services.PlayerManager then
		services.PlayerManager:SyncProfile(player)
	end
end

function MonetizationService:Init(s)
	services = s

	-- when a Game Pass purchase completes, grant the class immediately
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
		if services.PlayerManager then services.PlayerManager:SyncProfile(player) end
	end)

	-- check anyone already in, and everyone who joins
	for _, p in Players:GetPlayers() do
		task.spawn(function() MonetizationService:RefreshFor(p) end)
	end
	Players.PlayerAdded:Connect(function(p)
		-- small delay so DataService has created the profile first
		task.delay(1.5, function()
			if p.Parent then MonetizationService:RefreshFor(p) end
		end)
	end)
	Players.PlayerRemoving:Connect(function(p)
		ownsCache[p.UserId] = nil
	end)
end

return MonetizationService
