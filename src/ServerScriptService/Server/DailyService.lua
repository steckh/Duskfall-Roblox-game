--!strict
-- DailyService
-- Ranks the Daily Descent: one OrderedDataStore per UTC day holding each
-- player's deepest floor on their ranked attempt. Everything is pcall-guarded;
-- in an unpublished place the board is simply empty.

local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local Daily = require(ReplicatedStorage.Shared.Daily)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local DailyService = {}
local services

local BOARD_TTL = 60
local boardCache: { [number]: { at: number, rows: { any }, ok: boolean } } = {}
local loading: { [number]: boolean } = {}
local nameCache: { [number]: string } = {}

local function store(day: number)
	local ok, s = pcall(function()
		return DataStoreService:GetOrderedDataStore(GameConfig.StorePrefix .. "DailyDescent", tostring(day))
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
	Net:Get(Net.Names.RequestDailyBoard).OnServerEvent:Connect(function(player)
		task.spawn(function()
			Net:Get(Net.Names.DailyBoard):FireClient(player, DailyService:GetBoard(Daily.day()))
		end)
	end)
end

-- record a ranked attempt; keeps the deeper floor if somehow sent twice
function DailyService:Submit(player: Player, day: number, floor: number)
	local s = store(day)
	if not s then return end
	task.spawn(function()
		pcall(function()
			s:UpdateAsync(tostring(player.UserId), function(old)
				if type(old) == "number" and old >= floor then return nil end
				return floor
			end)
		end)
		boardCache[day] = nil
	end)
end

-- top of the day's board: { ok, day, rows = { {rank, name, floor, me?} } }
function DailyService:GetBoard(day: number)
	-- one request at a time: whoever asks meanwhile gets its answer
	while loading[day] do task.wait(0.1) end
	local cached = boardCache[day]
	if cached and os.clock() - cached.at < BOARD_TTL then
		return { ok = cached.ok, day = day, rows = cached.rows }
	end
	loading[day] = true
	local rows = {}
	local ok = false
	local s = store(day)
	if s then
		ok = pcall(function()
			local page = s:GetSortedAsync(false, Daily.BOARD_SIZE):GetCurrentPage()
			for i, entry in page do
				local uid = tonumber(entry.key) or 0
				table.insert(rows, { rank = i, userId = uid, name = nameOf(uid), floor = entry.value })
			end
		end)
	end
	boardCache[day] = { at = os.clock(), rows = rows, ok = ok }
	loading[day] = nil
	return { ok = ok, day = day, rows = rows }
end

return DailyService
