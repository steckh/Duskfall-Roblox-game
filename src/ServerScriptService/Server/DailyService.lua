--!strict
-- DailyService
-- The boards of the shared runs: one OrderedDataStore per UTC day for the Daily
-- Descent (each player's deepest floor on their ranked attempt), one per week for
-- the Weekly Descent and the Boss Rush (Shared/Contests: the best of all their
-- attempts). Everything is pcall-guarded; in an unpublished place a board is
-- simply empty.

local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local Daily = require(ReplicatedStorage.Shared.Daily)
local Contests = require(ReplicatedStorage.Shared.Contests)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local DailyService = {}
local services

local BOARD_TTL = 60
local boardCache: { [string]: { at: number, rows: { any }, ok: boolean } } = {}
local loading: { [string]: boolean } = {}
local nameCache: { [number]: string } = {}

local STORES = { daily = "DailyDescent", weekly = "WeeklyDescent", rush = "BossRush" }
local function now(kind: string): number
	return kind == "daily" and Daily.day() or Contests.week()
end

local function store(kind: string, day: number)
	local ok, s = pcall(function()
		return DataStoreService:GetOrderedDataStore(GameConfig.StorePrefix .. STORES[kind], tostring(day))
	end)
	return ok and s or nil
end

local function nameOf(userId: number): string
	if nameCache[userId] then return nameCache[userId] end
	local p = Players:GetPlayerByUserId(userId)
	local name = p and p.DisplayName or nil
	if not name then
		local ok, n = pcall(function() return Players:GetNameFromUserIdAsync(userId) end)
		name = ok and n or ("Hero " .. userId)
	end
	nameCache[userId] = name :: string
	return name :: string
end

function DailyService:Init(s)
	services = s
	Net:Get(Net.Names.RequestDailyBoard).OnServerEvent:Connect(function(player, kind)
		local which = type(kind) == "string" and STORES[kind] and kind or "daily"
		task.spawn(function()
			local board = DailyService:GetBoard(which, now(which))
			if player.Parent then Net:Get(Net.Names.DailyBoard):FireClient(player, board) end
		end)
	end)
end

-- record an attempt; the board keeps the better one
function DailyService:Submit(player: Player, kind: string, day: number, floor: number)
	local s = store(kind, day)
	if not s then return end
	task.spawn(function()
		pcall(function()
			s:UpdateAsync(tostring(player.UserId), function(old)
				if type(old) == "number" and old >= floor then return nil end
				return floor
			end)
		end)
		boardCache[kind .. day] = nil
	end)
end

-- top of a board: { ok, kind, day, rows = { {rank, userId, name, floor} } }; `floor`
-- is whatever it is sorted by (the rush: Contests.readRush)
function DailyService:GetBoard(kind: string, day: number)
	local id = kind .. day
	-- one request at a time: whoever asks meanwhile gets its answer
	while loading[id] do task.wait(0.1) end
	local cached = boardCache[id]
	if cached and os.clock() - cached.at < BOARD_TTL then
		return { ok = cached.ok, kind = kind, day = day, rows = cached.rows }
	end
	loading[id] = true
	local rows = {}
	local ok = false
	local s = store(kind, day)
	if s then
		ok = pcall(function()
			local page = s:GetSortedAsync(false, Daily.BOARD_SIZE):GetCurrentPage()
			for i, entry in page do
				local uid = tonumber(entry.key) or 0
				table.insert(rows, { rank = i, userId = uid, name = nameOf(uid), floor = entry.value })
			end
		end)
	end
	boardCache[id] = { at = os.clock(), rows = rows, ok = ok }
	loading[id] = nil
	return { ok = ok, kind = kind, day = day, rows = rows }
end

return DailyService
