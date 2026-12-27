--!strict
-- ChronicleService
-- The book of a hero's last runs, read on the Codex's page "Runs"
-- (Client/CollectionUI). RunManager:EndRun writes a run in; the client asks for
-- the book when the page is opened, so it isn't sent along with every profile.
--
-- profile.Chronicle = {
--   Runs = the newest first, at most KEEP: { at, floor, class, reason, by, level,
--     gold, echoes, kills, time, won, weapon, heat, seed, mode, coop, boons },
--   Deep = { [classId] = deepest floor }, Slain = { [enemyId] = times it slew them },
--   Time = seconds, Kills = n, Count = runs in the book so far
-- }

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Enemies = require(ReplicatedStorage.Shared.Enemies)
local Net = require(ReplicatedStorage.Shared.Net)
local Upgrades = require(ReplicatedStorage.Shared.Upgrades)

local ChronicleService = {}
local services
local KEEP = 20

function ChronicleService.Book(profile: any): any
	local b = profile.Chronicle
	if type(b) ~= "table" then b = {}; profile.Chronicle = b end
	for _, k in { "Runs", "Deep", "Slain" } do
		if type(b[k]) ~= "table" then b[k] = {} end
	end
	return b
end

function ChronicleService:Write(player: Player, rs: any, d: { reason: string, killer: string?, echoes: number, seconds: number })
	local profile = services.DataService:Get(player)
	if not profile or rs.Practice then return end
	-- a run nobody did anything in
	if d.seconds < 20 and (rs.Kills or 0) == 0 then return end
	local book = ChronicleService.Book(profile)
	local boons = {}
	for id, n in rs.UpgradeStacks or {} do
		local up = (Upgrades :: any)[id]
		if type(up) == "table" and up.Id then boons[id] = n end
	end
	table.insert(book.Runs, 1, {
		at = os.time(), floor = rs.Floor, class = rs.ClassId, reason = d.reason, by = d.killer, level = rs.Level,
		gold = rs.Gold, echoes = d.echoes, kills = rs.Kills or 0, time = d.seconds, won = rs.Won == true or nil,
		weapon = rs.WeaponId, heat = (rs.Heat or 0) > 0 and rs.Heat or nil, seed = rs.Seed,
		mode = rs.Contest or (rs.Daily and "daily") or nil, coop = services.RunManager:IsCoop(player) or nil, boons = boons,
	})
	while #book.Runs > KEEP do table.remove(book.Runs) end
	if not rs.Rush then book.Deep[rs.ClassId] = math.max(tonumber(book.Deep[rs.ClassId]) or 0, rs.Floor) end
	-- (by id, and only foes there are: a name may be a friend's shade's)
	local id = d.killer and rs.LastHitId
	if id and type((Enemies :: any)[id]) == "table" then book.Slain[id] = (tonumber(book.Slain[id]) or 0) + 1 end
	book.Time = (tonumber(book.Time) or 0) + d.seconds
	book.Kills = (tonumber(book.Kills) or 0) + (rs.Kills or 0)
	book.Count = (tonumber(book.Count) or 0) + 1
end

function ChronicleService:Send(player: Player)
	local profile = services.DataService:Get(player)
	if not profile then return end
	local b = ChronicleService.Book(profile)
	Net:Get(Net.Names.Chronicle):FireClient(player, {
		runs = b.Runs, deep = b.Deep, slain = b.Slain, time = b.Time or 0, kills = b.Kills or 0, count = b.Count or 0, now = os.time(),
	})
end

function ChronicleService:Init(s) services = s end

return ChronicleService
