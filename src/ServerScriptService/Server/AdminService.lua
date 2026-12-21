-- AdminService
-- An owner-only toolbox for live servers: grant currency, unlock heroes, skip
-- a floor, clear foes, heal, and post a message to everyone in the server.
--
-- Who counts as an admin is decided here on the server only:
--   * a user-owned experience: the owner (game.CreatorId)
--   * a group-owned experience: the group's owner rank (255)
--   * any player while testing in Studio
-- Every request is checked again, so a client that sends the remote
-- without being an admin gets nothing. There are no other ways in.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextService = game:GetService("TextService")

local Net = require(ReplicatedStorage.Shared.Net)
local Classes = require(ReplicatedStorage.Shared.Classes)

local AdminService = {}
local services

local isAdminCache: { [number]: boolean } = {}
local lastAction: { [number]: number } = {}

local MAX_AMOUNT = 1000000

local function computeAdmin(player: Player): boolean
	if RunService:IsStudio() then return true end
	if game.CreatorType == Enum.CreatorType.User then
		return player.UserId == game.CreatorId
	end
	if game.CreatorType == Enum.CreatorType.Group then
		local ok, rank = pcall(function() return player:GetRankInGroup(game.CreatorId) end)
		return ok and rank >= 255
	end
	return false
end

function AdminService:IsAdmin(player: Player): boolean
	local v = isAdminCache[player.UserId]
	if v == nil then
		v = computeAdmin(player)
		isAdminCache[player.UserId] = v
	end
	return v
end

local function tell(player: Player, text: string, rarity: string?)
	Net:Get(Net.Names.Notify):FireClient(player, { text = text, rarity = rarity or "Rare" })
end

-- "" or "me" is the admin; otherwise a player in this server, by the start
-- of their name or display name
local function findTarget(admin: Player, name: any): Player?
	if typeof(name) ~= "string" then return admin end
	name = string.lower((name:gsub("^%s+", ""):gsub("%s+$", "")))
	if name == "" or name == "me" then return admin end
	for _, p in Players:GetPlayers() do
		if string.lower(p.Name) == name then return p end
	end
	for _, p in Players:GetPlayers() do
		if string.sub(string.lower(p.Name), 1, #name) == name
			or string.sub(string.lower(p.DisplayName), 1, #name) == name then
			return p
		end
	end
	return nil
end

local function amountOf(v: any): number?
	local n = tonumber(v)
	if not n or n ~= n then return nil end
	n = math.floor(n)
	if n < 1 then return nil end
	return math.min(n, MAX_AMOUNT)
end

local function store(profile)
	profile.Store = type(profile.Store) == "table" and profile.Store or {}
	local s = profile.Store
	s.Feathers = s.Feathers or 0
	s.DeepStarts = s.DeepStarts or 0
	return s
end

local function refresh(target: Player)
	services.PlayerManager:SyncProfile(target)
	if services.MonetizationService and services.MonetizationService.Push then
		pcall(services.MonetizationService.Push, services.MonetizationService, target)
	end
end

local ops = {}

ops.echoes = function(admin, target, profile, n)
	profile.Echoes = (profile.Echoes or 0) + n
	return ("Gave %d Echoes to %s"):format(n, target.Name)
end

ops.shards = function(admin, target, profile, n)
	services.SoulService:GrantShards(target, n)
	return ("Gave %d Soul Shards to %s"):format(n, target.Name)
end

ops.feathers = function(admin, target, profile, n)
	local s = store(profile)
	s.Feathers += math.min(n, 999)
	return ("Gave %d Phoenix Feathers to %s"):format(math.min(n, 999), target.Name)
end

ops.keys = function(admin, target, profile, n)
	local s = store(profile)
	s.DeepStarts += math.min(n, 999)
	return ("Gave %d Descent Keys to %s"):format(math.min(n, 999), target.Name)
end

ops.heroes = function(admin, target, profile)
	profile.UnlockedClasses = profile.UnlockedClasses or {}
	for _, c in Classes.getOrdered() do profile.UnlockedClasses[c.Id] = true end
	return ("Unlocked every hero for %s"):format(target.Name)
end

ops.heal = function(admin, target)
	local hum = target.Character and target.Character:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then return nil, "They have no living hero." end
	hum.Health = hum.MaxHealth
	return ("Healed %s"):format(target.Name)
end

ops.clear = function(admin, target)
	if not services.RunManager:GetRunState(target) then return nil, "They aren't in a run." end
	local n = 0
	local folder = workspace:FindFirstChild("Enemies")
	for _, m in (folder and folder:GetChildren() or {}) do
		if m:GetAttribute("RunOwnerUserId") == services.RunManager:RunId(target) then
			local hum = m:FindFirstChildOfClass("Humanoid")
			if hum and hum.Health > 0 then
				hum.Health = 0
				n += 1
			end
		end
	end
	return ("Cleared %d foes on %s's floor"):format(n, target.Name)
end

ops.floor = function(admin, target)
	local rs = services.RunManager:GetRunState(target)
	if not rs or not rs.Alive then return nil, "They aren't in a run." end
	local next = (rs.Floor or 0) + 1
	task.spawn(services.RunManager.AdvanceFloor, services.RunManager, target)
	return ("Sent %s to floor %d"):format(target.Name, next)
end

local function announce(admin: Player, text: any)
	if typeof(text) ~= "string" then return end
	text = string.sub(text, 1, 140)
	if text:match("^%s*$") then return end
	local ok, filtered = pcall(function()
		local result = TextService:FilterStringAsync(text, admin.UserId)
		return result:GetNonChatStringForBroadcastAsync()
	end)
	if not ok or not filtered then
		warn("[AdminService] filter: " .. tostring(filtered))
		tell(admin, "That message couldn't be sent.", "Common")
		return
	end
	for _, p in Players:GetPlayers() do
		Net:Get(Net.Names.Notify):FireClient(p, { text = "<b>📣</b> " .. filtered, rarity = "Legendary" })
	end
end

function AdminService:Handle(admin: Player, action: any)
	if not AdminService:IsAdmin(admin) then return end
	if typeof(action) ~= "table" then return end
	local now = os.clock()
	if now - (lastAction[admin.UserId] or 0) < 0.25 then return end
	lastAction[admin.UserId] = now

	local op = action.op
	if op == "announce" then
		announce(admin, action.text)
		return
	end
	local fn = typeof(op) == "string" and ops[op]
	if not fn then return end

	local target = findTarget(admin, action.target)
	if not target then
		tell(admin, "No player by that name in this server.", "Common")
		return
	end
	local profile = services.DataService:Get(target)
	if not profile then
		tell(admin, "Their save hasn't loaded yet.", "Common")
		return
	end
	local n = amountOf(action.amount) or 0
	if (op == "echoes" or op == "shards" or op == "feathers" or op == "keys") and n < 1 then
		tell(admin, "Enter an amount first.", "Common")
		return
	end

	local msg, err = fn(admin, target, profile, n)
	if not msg then
		tell(admin, err or "Couldn't do that.", "Common")
		return
	end
	refresh(target)
	tell(admin, msg, "Rare")
	print(("[Admin] %s (%d): %s"):format(admin.Name, admin.UserId, msg))
end

function AdminService:Init(s)
	services = s
	Net:Get(Net.Names.AdminAction).OnServerEvent:Connect(function(player, action)
		local ok, err = pcall(AdminService.Handle, AdminService, player, action)
		if not ok then warn("[AdminService] " .. tostring(err)) end
	end)
	local function mark(player: Player)
		task.spawn(function()
			if AdminService:IsAdmin(player) then player:SetAttribute("DuskAdmin", true) end
		end)
	end
	Players.PlayerAdded:Connect(mark)
	for _, p in Players:GetPlayers() do mark(p) end
	Players.PlayerRemoving:Connect(function(p)
		isAdminCache[p.UserId] = nil
		lastAction[p.UserId] = nil
	end)
end

return AdminService
