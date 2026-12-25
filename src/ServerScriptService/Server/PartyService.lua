--!strict
-- PartyService
-- Who plays with whom. A party is up to MAX heroes with one leader; only the
-- leader starts a run, and RunManager then puts the whole party on one shared
-- floor (see RunManager's "shared runs"). Parties outlive runs, and live only
-- in this server.
--
-- PartyAction (client -> server): invite | accept | decline | kick | leave | sync
-- PartyState  (server -> client): { max, leader, members, invites }

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Net = require(ReplicatedStorage.Shared.Net)

local PartyService = {}
local services

PartyService.MAX = 4
local INVITE_TIME = 60 -- seconds an invite stays open
local INVITE_AGAIN = 10 -- seconds before the same hero can be asked again

type Party = { Members: { Player } } -- Members[1] leads
local partyOf: { [Player]: Party } = {}
-- invites[to][from] = when it was sent
local invites: { [Player]: { [Player]: number } } = {}
local lastAsk: { [Player]: { [Player]: number } } = {}
local lastAction: { [Player]: number } = {}

local function tell(player: Player, text: string, rarity: string?)
	Net:Get(Net.Names.Notify):FireClient(player, { text = text, rarity = rarity or "Common" })
end

-- (`to`: who is told, for what the two of them have done together)
local function entry(p: Player, to: Player?)
	local e: any = { id = p.UserId, name = p.DisplayName }
	if to and to ~= p then e.title, e.next = services.BondService:FriendInfo(to, p) end
	return e
end

function PartyService:Push(player: Player)
	if player.Parent ~= Players then return end
	local party = partyOf[player]
	local members, asks = {}, {}
	if party then
		for _, p in party.Members do table.insert(members, entry(p, player)) end
	end
	for from, at in invites[player] or {} do
		if os.clock() - at < INVITE_TIME and from.Parent == Players then table.insert(asks, entry(from)) end
	end
	Net:Get(Net.Names.PartyState):FireClient(player, {
		max = PartyService.MAX,
		leader = party and party.Members[1].UserId or nil,
		members = members,
		invites = asks,
	})
	services.PrestigeService:Badge(player)
end

local function pushAll(party: Party)
	for _, p in party.Members do PartyService:Push(p) end
end

-- everyone in the player's party (just the player when they have none)
function PartyService:Members(player: Player): { Player }
	local party = partyOf[player]
	return party and table.clone(party.Members) or { player }
end

function PartyService:Leader(player: Player): Player
	local party = partyOf[player]
	return party and party.Members[1] or player
end

local function remove(player: Player)
	local party = partyOf[player]
	if not party then return end
	partyOf[player] = nil
	local i = table.find(party.Members, player)
	if i then table.remove(party.Members, i) end
	if #party.Members == 1 then
		-- a party of one is no party
		local last = party.Members[1]
		partyOf[last] = nil
		table.clear(party.Members)
		PartyService:Push(last)
	else
		if i == 1 and party.Members[1] then
			tell(party.Members[1], "You lead the party now.", "Uncommon")
		end
		pushAll(party)
	end
	PartyService:Push(player)
end

local function invite(from: Player, to: Player)
	if from == to then return end
	local party = partyOf[from]
	if party and #party.Members >= PartyService.MAX then
		tell(from, ("Your party is full (%d heroes)."):format(PartyService.MAX))
		return
	end
	if partyOf[to] then
		tell(from, partyOf[to] == party and "They're already with you." or (to.DisplayName .. " is already in a party."))
		return
	end
	local asked = lastAsk[from] or {}
	lastAsk[from] = asked
	if os.clock() - (asked[to] or -math.huge) < INVITE_AGAIN then return end
	asked[to] = os.clock()
	invites[to] = invites[to] or {}
	invites[to][from] = os.clock()
	PartyService:Push(to)
	tell(from, ("Invited <b>%s</b> to your party."):format(to.DisplayName), "Uncommon")
	task.delay(INVITE_TIME + 1, function()
		if to.Parent and invites[to] and invites[to][from] then
			if os.clock() - invites[to][from] >= INVITE_TIME then
				invites[to][from] = nil
				PartyService:Push(to)
			end
		end
	end)
end

local function accept(player: Player, from: Player)
	local at = invites[player] and invites[player][from]
	if not at then return end
	invites[player][from] = nil
	if os.clock() - at >= INVITE_TIME then
		tell(player, "That invite has run out.")
		PartyService:Push(player)
		return
	end
	local party = partyOf[from]
	if party and #party.Members >= PartyService.MAX then
		tell(player, "That party is full.")
		PartyService:Push(player)
		return
	end
	if partyOf[player] then
		if partyOf[player] == party then PartyService:Push(player) return end
		remove(player)
		party = partyOf[from]
	end
	if not party then
		party = { Members = { from } }
		partyOf[from] = party
	end
	local p = party :: Party
	table.insert(p.Members, player)
	partyOf[player] = p
	for _, m in p.Members do
		if m ~= player then tell(m, ("<b>%s</b> joined the party."):format(player.DisplayName), "Rare") end
	end
	tell(player, ("You joined <b>%s</b>'s party. They start the run."):format(p.Members[1].DisplayName), "Rare")
	if services.RunManager:GetRunState(p.Members[1]) then
		tell(player, "They're in a run now: you'll go down together on the next one.", "Common")
	end
	pushAll(p)
end

function PartyService:Handle(player: Player, op: any, id: any)
	if typeof(op) ~= "string" then return end
	if op == "sync" then
		PartyService:Push(player)
		return
	end
	local now = os.clock()
	if now - (lastAction[player] or -math.huge) < 0.25 then return end
	lastAction[player] = now
	if op == "leave" then
		local party = partyOf[player]
		if not party then return end
		local rest = table.clone(party.Members)
		remove(player)
		for _, m in rest do
			if m ~= player then tell(m, player.DisplayName .. " left the party.") end
		end
		return
	end
	if typeof(id) ~= "number" or id ~= id then return end
	local other = Players:GetPlayerByUserId(id)
	if not other then return end
	if op == "invite" then
		invite(player, other)
	elseif op == "accept" then
		accept(player, other)
	elseif op == "decline" then
		if invites[player] and invites[player][other] then
			invites[player][other] = nil
			PartyService:Push(player)
		end
	elseif op == "kick" then
		local party = partyOf[player]
		if party and party.Members[1] == player and other ~= player and partyOf[other] == party then
			remove(other)
			tell(other, "You were removed from the party.")
		end
	end
end

-- a friend who came in through "Invite friends" finds the invite waiting
local function fromLink(player: Player)
	local ok, data = pcall(function() return player:GetJoinData() end)
	local launch = ok and data and data.LaunchData
	local id = typeof(launch) == "string" and tonumber(launch:match("^party:(%d+)$"))
	if not id then return end
	task.wait(4) -- let their screen load first
	local host = Players:GetPlayerByUserId(id)
	if not host or host == player or player.Parent ~= Players then return end
	-- the link carries only a number, so check they really are friends
	local ok2, friends = pcall(function() return player:IsFriendsWithAsync(id) end)
	if ok2 and friends then invite(host, player) end
end

function PartyService:Init(s)
	services = s
	Net:Get(Net.Names.PartyAction).OnServerEvent:Connect(function(player, op, id)
		PartyService:Handle(player, op, id)
	end)
	Players.PlayerAdded:Connect(fromLink)
	Players.PlayerRemoving:Connect(function(player)
		remove(player)
		invites[player] = nil
		lastAsk[player] = nil
		lastAction[player] = nil
		for to, from in invites do
			if from[player] then
				from[player] = nil
				PartyService:Push(to)
			end
		end
		for _, asked in lastAsk do asked[player] = nil end
	end)
end

return PartyService
