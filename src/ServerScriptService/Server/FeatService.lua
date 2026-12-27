--!strict
-- FeatService
-- Notices the deeds of Shared/Feats, writes them into profile.Feats and looks
-- after the title a hero wears. Feats that a profile already shows (floors,
-- wins, trophies, the Codex) are read off it on joining, on every floor and at
-- the end of a run, so older heroes get theirs too. The rest are told by the bus
-- or, where that has no signal, by the service that knows: Shade, Stranger,
-- Promise, Raised, Combo, Raid, RoomCleared, Hurt.
--
-- rs.HurtOn and rs.DarkStairs are kept in the run's state and saved
-- with it: leaving the game and coming back must not make a hero unhurt.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Codex = require(ReplicatedStorage.Shared.Codex)
local Feats = require(ReplicatedStorage.Shared.Feats)
local Mastery = require(ReplicatedStorage.Shared.Mastery)
local Net = require(ReplicatedStorage.Shared.Net)
local Trophies = require(ReplicatedStorage.Shared.Trophies)
local Util = require(ReplicatedStorage.Shared.Util)
local Weapons = require(ReplicatedStorage.Shared.Weapons)
local ServerEvents = require(script.Parent.ServerEvents)

local FeatService = {}
local services
local T = Feats.TUNE

local hurtAt: { [Player]: number } = {}
local felled: { [Player]: { number } } = {} -- when their last foes fell
local risen: { [Instance]: number } = setmetatable({}, { __mode = "k" }) :: any -- bosses, since when

-- the profile's book, made on first use and mended if something broke it
function FeatService.Book(profile: any): any
	local b = profile.Feats
	if type(b) ~= "table" then b = {}; profile.Feats = b end
	for _, k in { "Done", "N", "Met", "Ten", "Combos" } do
		if type(b[k]) ~= "table" then b[k] = {} end
	end
	return b
end

local function count(t: any): number
	local n = 0
	for _ in t do n += 1 end
	return n
end

local function done(player: Player, id: string)
	local profile = services.DataService:Get(player)
	local f = Feats.ById[id]
	if not profile or not f then return end
	local book = FeatService.Book(profile)
	if book.Done[id] then return end
	book.Done[id] = true
	book.N[id] = nil
	if not book.Known then return end -- (an old hero's first look: CatchUp says it all at once)
	Net:Get(Net.Names.Notify):FireClient(player, {
		text = ("<b>Feat: %s.</b> You may call yourself <b>%s</b> now. Titles are chosen in the Codex."):format(f.Name, f.Title), rarity = "Legendary", icon = "star",
	})
	services.PlayerManager:SyncProfile(player)
end

-- how far a hero is with a feat that takes many: it never goes back
local function reach(player: Player, id: string, n: number)
	local profile = services.DataService:Get(player)
	local f = Feats.ById[id]
	if not profile or not f then return end
	local book = FeatService.Book(profile)
	if book.Done[id] or n <= (tonumber(book.N[id]) or 0) then return end
	if n >= (f.Of or 1) then done(player, id) else book.N[id] = n end
end

local function add(player: Player, id: string, n: number?)
	local profile = services.DataService:Get(player)
	if profile then reach(player, id, (tonumber(FeatService.Book(profile).N[id]) or 0) + (n or 1)) end
end

-- a run that counts: the practice yard doesn't
local function runOf(player: Player): any
	local rs = services.RunManager:GetRunState(player)
	return rs and not rs.Practice and rs or nil
end

-- ===== what the profile shows =====

function FeatService:CatchUp(player: Player)
	local profile = services.DataService:Get(player)
	if not profile then return end
	local cleared = services.SanctuaryService.clearedOf(profile)
	for _, f in Feats.LIST do
		if f.Floor and cleared >= f.Floor then done(player, f.Id) end
	end
	if (profile.Wins or 0) >= 1 then done(player, "Dawn") end
	if type(profile.Prestige) == "table" then
		for _, p in profile.Prestige do
			if type(p) == "table" and (tonumber(p.Rank) or 0) >= 1 then done(player, "Prestige") break end
		end
	end
	if Mastery.best(profile.Mastery) >= #Mastery.RANKS then done(player, "Weapon") end
	local shelf = 0
	for _, id in Trophies.ORDER do
		if type(profile.Trophies) == "table" and (tonumber(profile.Trophies[id]) or 0) >= 1 then shelf += 1 end
	end
	reach(player, "Trophies", shelf)
	local known, met = 0, type(profile.Codex) == "table" and profile.Codex.Foes or {}
	for _, id in Codex.FOE_ORDER do
		if (tonumber(met[id]) or 0) > 0 then known += 1 end
	end
	reach(player, "Foes", known)
	local book = FeatService.Book(profile)
	if book.Known then return end
	book.Known = true
	local n = count(book.Done)
	if n == 0 then return end
	Net:Get(Net.Names.Notify):FireClient(player, {
		text = ("<b>Feats</b> are written down now, and %d %s already yours. Each gives you a title: see the Codex."):format(n, n == 1 and "is" or "are"), rarity = "Legendary", icon = "star",
	})
	services.PlayerManager:SyncProfile(player)
end

-- ===== what others tell =====

function FeatService:Shade(player: Player, mine: boolean, friends: boolean)
	if mine then done(player, "OwnShade") elseif friends then done(player, "FriendShade") end
end

function FeatService:Stranger(player: Player, id: string)
	local profile = services.DataService:Get(player)
	if not profile then return end
	local met = FeatService.Book(profile).Met
	met[id] = true
	reach(player, "Met", count(met))
end

function FeatService:Promise(player: Player, kept: boolean)
	if kept then add(player, "Kept") else done(player, "Broken") end
end

function FeatService:Raised(player: Player) add(player, "Raise") end

function FeatService:Combo(player: Player, id: string)
	local profile = services.DataService:Get(player)
	if not profile then return end
	local made = FeatService.Book(profile).Combos
	if made[id] then return end
	made[id] = true
	reach(player, "Combos", count(made))
end

function FeatService:Raid(player: Player, raider: boolean) add(player, raider and "Raider" or "Defender") end

-- a blow landed. One that floors a hero never gets to PlayerDamaged: CombatService
-- says so itself
function FeatService:Hurt(player: Player)
	hurtAt[player] = os.clock()
	local rs = runOf(player)
	if rs then rs.HurtOn = rs.Floor end
end

-- a fight was won (RoomController)
function FeatService:RoomCleared(player: Player)
	local rs = runOf(player)
	local hum = Util.getHumanoid(player.Character)
	if rs and not rs.Downed and hum and hum.Health > 0 and hum.Health < hum.MaxHealth * T.Edge then done(player, "Edge") end
end

-- ===== titles =====

-- the feat title a hero chose to wear, or nil
function FeatService:TitleFor(player: Player): string?
	local profile = services.DataService:Get(player)
	if not profile then return nil end
	local book = FeatService.Book(profile)
	local f = type(book.Title) == "string" and Feats.ById[book.Title]
	return f and book.Done[f.Id] and f.Title or nil
end

function FeatService:Wear(player: Player, id: string)
	local profile = services.DataService:Get(player)
	if not profile then return end
	local book = FeatService.Book(profile)
	if id ~= "" and not book.Done[id] then return end
	book.Title = id ~= "" and id or nil
	services.PrestigeService:Badge(player)
	services.PlayerManager:SyncProfile(player)
end

function FeatService:Payload(profile: any): any
	local book = FeatService.Book(profile)
	return { done = book.Done, n = book.N, title = book.Title }
end

-- ===== the bus =====

local function onBoss(player: Player, rs: any, foe: Model)
	local since = risen[foe]
	if since then
		if (hurtAt[player] or -math.huge) < since then done(player, "BossUnhurt") end
		if os.clock() - since <= T.SwiftBoss then done(player, "BossSwift") end
	end
	if rs.Floor >= T.CommonBoss and Weapons.rank(rs.WeaponId) == 1 then done(player, "BossCommon") end
	if (rs.Heat or 0) >= T.Heat then done(player, "Heat") end
end

function FeatService:Init(s)
	services = s
	local function watch(foe: Instance)
		if foe:GetAttribute("IsBoss") then risen[foe] = os.clock() end
	end
	CollectionService:GetInstanceAddedSignal("Enemy"):Connect(watch)

	ServerEvents.PlayerDamaged:Connect(function(player) FeatService:Hurt(player) end)

	ServerEvents.EnemyDied:Connect(function(enemy, killer, info)
		if not enemy then return end
		for _, p in services.RunManager:MembersOf(enemy:GetAttribute("RunOwnerUserId")) do
			local rs = runOf(p)
			if not rs then continue end
			if info and info.isBoss then onBoss(p, rs, enemy) end
			if enemy:GetAttribute("ByTheRoom") then add(p, "Traps") end -- (Hazards)
		end
		if killer and runOf(killer) then
			local now, list = os.clock(), felled[killer] or {}
			felled[killer] = list
			table.insert(list, now)
			while list[1] and now - list[1] > T.HarvestTime do table.remove(list, 1) end
			if #list >= T.HarvestKills then done(killer, "Harvest") end
		end
	end)

	ServerEvents.GoldCollected:Connect(function(player)
		local rs = runOf(player)
		if rs and rs.Gold >= T.Gold then done(player, "Gilded") end
	end)

	ServerEvents.RoomGoalDone:Connect(function(player, goal, success)
		local id = success and ({ quiet = "Quiet", thief = "Thief", lamp = "Lamp" })[goal]
		if id then add(player, id) end
	end)

	-- (the floor left behind: rs still speaks of it)
	ServerEvents.FloorCleared:Connect(function(player, floor)
		FeatService:CatchUp(player)
		local rs = runOf(player)
		local profile = services.DataService:Get(player)
		if not rs or rs.Rush or rs.Floor ~= floor or not profile then return end
		local unhurt = rs.HurtOn ~= floor and not rs.Downed
		if unhurt and floor >= T.UnhurtFloor then done(player, "FloorUnhurt") end
		if unhurt and rs.DarkFloor == floor then done(player, "DarkUnhurt") end
		if floor < T.FastFloor or rs.KeyStart then return end
		if floor == T.FastFloor and services.RunManager.PlayedFor(rs) <= T.FastTime then done(player, "Fast10") end
		local ten = FeatService.Book(profile).Ten
		ten[rs.ClassId] = true
		reach(player, "Heroes5", count(ten))
		reach(player, "HeroesAll", count(ten))
	end)

	ServerEvents.FloorReached:Connect(function(player, floor)
		local rs = runOf(player)
		if not rs then return end
		if rs.DarkFloor == floor then
			rs.DarkStairs = (rs.DarkStairs or 0) + 1
			if rs.DarkStairs >= T.DarkInARun then done(player, "Dark4") end
		end
		if rs.Contest == "weekly" and floor >= T.WeeklyFloor then done(player, "Weekly") end
	end)

	ServerEvents.RunWon:Connect(function(player)
		if services.RunManager:IsCoop(player) then done(player, "PartyWin") end
	end)

	ServerEvents.RunEnded:Connect(function(player)
		local rs = runOf(player)
		if rs and rs.Contest == "rush" and services.RunManager.RushDone(rs) then done(player, "Rush") end
		FeatService:CatchUp(player)
	end)

	local function join(player: Player)
		while player.Parent == Players and not services.DataService:Get(player) do task.wait(0.5) end
		task.wait(8) -- after the loading screen
		if player.Parent == Players then FeatService:CatchUp(player) end
	end
	Players.PlayerAdded:Connect(join)
	for _, p in Players:GetPlayers() do task.spawn(join, p) end
	Players.PlayerRemoving:Connect(function(p) hurtAt[p], felled[p] = nil, nil end)
end

return FeatService
