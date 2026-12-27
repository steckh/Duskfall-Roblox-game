--!strict
-- DataService
-- Loads and saves persistent player profiles via DataStore, with retries,
-- autosave, and a safe BindToClose flush. All meta-progression lives here:
-- Echoes, unlocked classes, meta-shop levels, quest progress, best floor.
--
-- Resilient to environments where DataStores are unavailable (e.g. an
-- unpublished Studio place): in that case it transparently falls back to
-- in-memory temp profiles so the whole game still boots and plays, it just
-- won't persist between sessions.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Quests = require(ReplicatedStorage.Shared.Quests)
local Classes = require(ReplicatedStorage.Shared.Classes)
local SkillTree = require(ReplicatedStorage.Shared.SkillTree)
local RetiredHeroes = require(script.Parent.RetiredHeroes)
local Net = require(ReplicatedStorage.Shared.Net)

local DataService = {}
DataService.__index = DataService

-- Resolve the DataStore lazily and safely. In an unpublished place,
-- GetDataStore throws, so we guard it and treat DataStores as unavailable
-- rather than crashing the whole server boot.
local store: any = nil
local storeResolved = false
local function getStore(): any?
	if storeResolved then return store end
	storeResolved = true
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(GameConfig.DataStoreName)
	end)
	if ok then
		store = result
	else
		store = nil
		warn("[DataService] DataStores unavailable (publish the place to enable saving). Running on temp profiles.")
	end
	return store
end

local profiles: { [Player]: any } = {}

-- A brand-new profile.
local function defaultProfile()
	local unlocked = {}
	-- the starting class is free
	unlocked[GameConfig.StartingClass] = true
	for _, c in Classes.getOrdered() do
		if c.UnlockCost == 0 then unlocked[c.Id] = true end
	end

	local questProgress = {}
	for _, startId in Quests.LineStarts do
		questProgress[startId] = { progress = 0, completed = false, active = true }
	end

	-- per-class Forge skill trees: each class starts with its 100-point spread and
	-- zero unspent points (points are earned by playing that class).
	local skillLevels = {}
	local skillPoints = {}
	for _, c in Classes.getOrdered() do
		skillLevels[c.Id] = SkillTree.defaultLevels(c.Id)
		skillPoints[c.Id] = 0
	end

	return {
		Echoes = 0,
		UnlockedClasses = unlocked,
		MetaLevels = {},          -- [metaUpgradeId] = level
		QuestProgress = questProgress,
		SkillLevels = skillLevels,
		SkillPoints = skillPoints,
		Inventory = {},          -- [classId] = { weaponId, weaponId, ... }
		EquippedWeapon = {},     -- [classId] = weaponId (overrides StartingWeapon)
		HeroLook = {},           -- [classId] = { Body, Dye } (see Shared/HeroLooks)
		BestFloor = 0,
		Cleared = 0,             -- deepest floor cleared: picks the home lobby
		BestHeat = 0,
		Friends = {},             -- [userId] = { B, W, T } (see Shared/Bonds, TITLES)
		Prestige = {},            -- [classId] = { Rank, Marks } (see Shared/Prestige)
		SeenIntro = false,
		TutorialDone = false,
		HeroPicked = false,      -- chose a hero on the first-join screen
		SelectedClass = nil,     -- last hero picked in the Hub
		Codex = { Foes = {}, Weapons = {}, Boons = {}, Gear = {} }, -- see Shared/Codex
		Gear = { Stash = {}, Equip = {}, NextId = 1 }, -- see GearService
		Lair = { HoardDay = 0, Keeps = {}, Sets = {} }, -- see LairService
		Trophies = {}, -- [boss id] = grade (see Shared/Trophies)
		Mastery = {}, -- [weapon family] = foes felled with it (see Shared/Mastery)
		Chronicle = {}, -- the last runs, see ChronicleService
		Feats = {}, -- see Shared/Feats and FeatService
		TotalRuns = 0,
		TotalKills = 0,
		LastDailyClaim = 0,
		DailyStreak = 0,         -- days in a row the daily reward was claimed
		Version = 1,
	}
end

-- the profile's Codex, created on first use (profiles from before it existed)
function DataService:Codex(player: Player)
	local profile = self:Get(player)
	if not profile then return nil end
	local c = profile.Codex
	if type(c) ~= "table" then c = {}; profile.Codex = c end
	c.Foes = c.Foes or {}
	c.Weapons = c.Weapons or {}
	c.Boons = c.Boons or {}
	c.Gear = c.Gear or {}
	c.Uniques = c.Uniques or {}
	c.Sets = c.Sets or {}
	return c
end

-- note a discovery: kind is "Foes" (counts kills), "Weapons" or "Boons"
function DataService:Discover(player: Player, kind: string, id: string?)
	if type(id) ~= "string" then return end
	local c = self:Codex(player)
	if not c or not c[kind] then return end
	if kind == "Foes" then
		c.Foes[id] = (c.Foes[id] or 0) + 1
	else
		c[kind][id] = true
	end
end

local releasing: { [number]: number } = {} -- by UserId: last saves on their way
local function key(player: Player): string
	return "u_" .. tostring(player.UserId)
end

-- ===== session lock =====
-- A server writes { job, t } into the profile while it holds the player, and
-- refreshes t at every autosave. Another server that finds a fresh lock waits
-- for it to be released (the old server saves on leave): about 20 seconds, and
-- no longer than the lock is fresh. After that it takes it over, since that
-- server has crashed or let the player go. A server whose lock was
-- taken stops saving, so an old server can never overwrite newer progress.
local LOCK_STALE = GameConfig.DataStoreAutoSaveInterval * 3 + 60
local LOAD_TRIES = 6

local function lockedElsewhere(old): boolean
	local lock = type(old) == "table" and old._lock
	return type(lock) == "table" and lock.job ~= game.JobId
		and os.time() - (tonumber(lock.t) or 0) < LOCK_STALE
end

-- Load with retries. Returns a profile table (default on total failure so the
-- player can still play; we just won't save over good data — see _canSave).
function DataService:Load(player: Player)
	local activeStore = getStore()
	-- back in the same server while their last save is still on its way: wait for it
	local since = os.clock()
	while releasing[player.UserId] and os.clock() - since < 20 do task.wait(0.1) end

	local data, ok
	if activeStore then
		for attempt = 1, LOAD_TRIES do
			local blocked = false
			local err
			ok = pcall(function()
				data = activeStore:UpdateAsync(key(player), function(old)
					blocked = false
					if lockedElsewhere(old) and attempt < LOAD_TRIES then
						blocked = true
						return nil -- leave it: another server still has this player
					end
					local new = type(old) == "table" and old or defaultProfile()
					new._lock = { job = game.JobId, t = os.time() }
					return new
				end)
			end)
			if ok and not blocked then break end
			if ok and blocked then
				ok = false
				if not player.Parent then break end
				task.wait(1 + attempt)
				continue
			end
			-- Capture the failure reason. If DataStores are simply unavailable
			-- (unpublished place / Studio API access off), retrying just burns
			-- seconds of backoff and stalls the join, so bail immediately to a
			-- temp profile. Only genuinely transient errors get retried.
			local _, msg = pcall(function()
				activeStore:GetAsync(key(player))
			end)
			err = tostring(msg)
			-- (in Studio only: a live server's passing errors mention the "API" too)
			if RunService:IsStudio() and (string.find(err, "not allowed")
				or string.find(err, "publish")
				or string.find(err, "StudioAccessToApisNotAllowed")
				or string.find(err, "API")) then
				break
			end
			if not player.Parent then break end
			task.wait(2 * attempt)
		end
	else
		ok = false
	end

	local profile
	if ok then
		profile = data or defaultProfile()
		profile._lock = nil
		profile._canSave = true
	else
		if activeStore then
			warn("[DataService] Load failed for " .. player.Name .. " — running on a temp profile (won't save).")
			task.delay(8, function()
				if not player.Parent then return end
				Net:Get(Net.Names.Notify):FireClient(player, {
					text = "Roblox couldn't load your save. It is safe, but nothing you do now is kept. Please leave and join again.", rarity = "Legendary",
				})
			end)
		end
		profile = defaultProfile()
		profile._canSave = false
	end

-- migrate / ensure required quests exist
	for _, startId in Quests.LineStarts do
		if profile.QuestProgress[startId] == nil
			and not DataService:_isLineTouched(profile, startId) then
			profile.QuestProgress[startId] = { progress = 0, completed = false, active = true }
		end
	end

	RetiredHeroes.migrate(profile)

	-- heroes that became free later are free for existing profiles too
	profile.UnlockedClasses = profile.UnlockedClasses or {}
	for _, c in Classes.getOrdered() do
		if c.UnlockCost == 0 then profile.UnlockedClasses[c.Id] = true end
	end

	profiles[player] = profile
	if not player.Parent then
		-- left while loading: hand the lock straight back
		DataService:Release(player)
	end
	return profile
end

-- has any quest in this line been started/completed already?
function DataService:_isLineTouched(profile, startId: string): boolean
	local id: string? = startId
	while id do
		local q = Quests[id]
		if not q then break end
		local p = profile.QuestProgress[id]
		if p and (p.completed or p.progress > 0) then return true end
		id = q.Next
	end
	return false
end

function DataService:Get(player: Player)
	return profiles[player]
end

local function write(player: Player, profile, release: boolean?): boolean
	if not profile._canSave then return false end
	local activeStore = getStore()
	if not activeStore then return false end
	local stolen = false
	local ok = pcall(function()
		activeStore:UpdateAsync(key(player), function(old)
			stolen = false
			if type(old) == "table" and type(old._lock) == "table" and old._lock.job ~= game.JobId then
				stolen = true
				return nil -- another server took this player over: don't overwrite it
			end
			-- copied only now, in one go: the store can keep us waiting, and a copy
			-- made before that would mix old numbers with tables filled since (a
			-- receipt marked as paid without its Echoes)
			local toSave = table.clone(profile)
			toSave._canSave = nil
			toSave._lock = if release then nil else { job = game.JobId, t = os.time() }
			return toSave
		end)
	end)
	if stolen then
		warn("[DataService] " .. player.Name .. " is active on another server; this server stops saving them.")
		profile._canSave = false
		return false
	end
	if not ok then
		warn("[DataService] Save failed for " .. player.Name)
	end
	return ok
end

-- One write per profile at a time. Saves asked for while one is on its way
-- share the next one, instead of each joining Roblox's queue for the same key
-- (which drops requests once it is full). That next write starts after they
-- asked, so it holds everything they wanted saved.
type Write = { done: boolean, ok: boolean }
local queued: { [any]: Write } = {}
local busy: { [any]: boolean } = {}

local function send(player: Player, profile, w: Write, release: boolean)
	local ran, ok = pcall(write, player, profile, release)
	w.ok = ran and ok == true
	w.done = true
end

-- returns true when the profile is safely written. `release` drops this
-- server's lock (the player is leaving).
function DataService:Save(player: Player, release: boolean?): boolean
	local profile = profiles[player]
	if not profile or not profile._canSave then return false end
	local w: Write = queued[profile] or { done = false, ok = false }
	if release then
		-- never held back: it has to reach the store before a rejoin loads.
		-- It also answers whoever was waiting for the next write
		queued[profile] = nil
		send(player, profile, w, true)
		return w.ok
	end
	queued[profile] = w
	if not busy[profile] then
		busy[profile] = true
		task.spawn(function()
			while queued[profile] do
				local due = queued[profile]
				queued[profile] = nil
				send(player, profile, due, false)
			end
			busy[profile] = nil
		end)
	end
	while not w.done do task.wait() end
	return w.ok
end

-- the last save of a hero who leaves: tried a few times, for nothing comes after it
local function saveLast(player: Player)
	releasing[player.UserId] = (releasing[player.UserId] or 0) + 1
	for try = 1, 4 do
		if DataService:Save(player, true) then break end
		local profile = profiles[player]
		if not profile or not profile._canSave or not getStore() or try == 4 then break end
		task.wait(try)
	end
	local n = releasing[player.UserId] - 1
	releasing[player.UserId] = n > 0 and n or nil
end
function DataService:Release(player: Player)
	saveLast(player)
	profiles[player] = nil
end

function DataService:Init(s)
	DataService._services = s
	-- autosave loop
	task.spawn(function()
		while true do
			task.wait(GameConfig.DataStoreAutoSaveInterval)
			-- (a list: heroes come and go while the saves run)
			local list = {}
			for player in profiles do table.insert(list, player) end
			for _, player in list do DataService:Save(player) end
		end
	end)

	-- flush on shutdown: every save in parallel, releasing the locks, and
	-- wait for them (Roblox allows ~30s)
	-- (Studio too: stopping a playtest closes the server, and skipping this
	-- lost everything since the last autosave)
	game:BindToClose(function()
		local rm = DataService._services and DataService._services.RunManager
		local pending = 0
		for player in profiles do
			pending += 1
			task.spawn(function()
				-- a run still going is kept in the profile; one that can't be (a hero
				-- who is down, the Boss Rush, a run already won) ends and pays out
				if rm then pcall(function() rm:CleanupPlayer(player) end) end
				saveLast(player)
				pending -= 1
			end)
		end
		local t0 = os.clock()
		while pending > 0 and os.clock() - t0 < 25 do task.wait(0.1) end
	end)
end

return DataService
