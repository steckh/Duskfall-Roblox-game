--!strict
-- ArgusTargeting
-- Joins Studio86's ARGUS target picker (the Argus folder, not in this
-- repository) to Duskfall's co-op fights. Off by default, and with it off every
-- foe picks its target exactly as before.
--
--   on:     game.ServerScriptService:SetAttribute("ArgusTargeting", true)
--   off:    the same with false; every fight is dropped and foes go back at once
--   report: in Studio, also set "ArgusDebug"; "ArgusReport" then holds counts,
--           reasons, the last scores and the time spent. Neither reaches clients.
--
-- Solo runs and Daily Descents never get here. One ARGUS instance lives per
-- sealed fight, from RoomController's seal to its clear.

local CollectionService = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local Util = require(ReplicatedStorage.Shared.Util)

local ArgusTargeting = {}
local services

-- how far a foe weighs tactics (who hurts it, who heals) over who is closest
local SKILL = { normal = 0.45, elite = 0.65, boss = 0.8 }
-- a shooter far off is chased unless another hero is this close (EnemyService)
local IN_ITS_FACE = 14

type Fight = { api: any, settings: any, run: string, room: string, runId: number, roomId: number, scale: number, alarm: Vector3? }
-- what each foe remembers: its target, and where it last saw them
type Memory = { current: number?, last: Vector3? }

local kit: any = nil
local on = false
local debugOn = false
local fights: { [number]: { [number]: Fight } } = {}
local minds: { [Model]: Memory } = setmetatable({}, { __mode = "k" }) :: any

local tally = { decisions = 0, seconds = 0, worst = 0, reasons = {} :: { [string]: number }, last = nil :: any }
local reportedAt = 0

local function report(reason: string, took: number, id: number?, scores: any)
	tally.decisions += 1
	tally.seconds += took
	tally.worst = math.max(tally.worst, took)
	tally.reasons[reason] = (tally.reasons[reason] or 0) + 1
	local named = {}
	for user, score in scores or {} do named[tostring(user)] = math.floor(score * 1000) / 1000 end
	tally.last = { target = id, reason = reason, scores = named }
	if os.clock() - reportedAt < 2 then return end
	reportedAt = os.clock()
	ServerScriptService:SetAttribute("ArgusReport", HttpService:JSONEncode({
		decisions = tally.decisions,
		averageMicroseconds = math.floor(tally.seconds / tally.decisions * 1e6),
		worstMicroseconds = math.floor(tally.worst * 1e6),
		reasons = tally.reasons, last = tally.last,
	}))
end

local function drop(f: Fight)
	f.api.destroy()
	local rooms = fights[f.runId]
	if rooms and rooms[f.roomId] == f then
		rooms[f.roomId] = nil
		if next(rooms) == nil then fights[f.runId] = nil end
	end
end

local function readFlags()
	debugOn = RunService:IsStudio() and ServerScriptService:GetAttribute("ArgusDebug") == true
	local want = ServerScriptService:GetAttribute("ArgusTargeting") == true
	if want and not kit then
		local folder = script.Parent:FindFirstChild("Argus")
		local module = folder and folder:FindFirstChild("Duskfall")
		if not module then
			warn("[Argus] switched on, but its modules aren't in this place")
			return
		end
		kit = require(module) :: any
	end
	on = want
	if not on then
		for _, rooms in fights do
			for _, f in table.clone(rooms) do drop(f) end
		end
		table.clear(fights)
		table.clear(minds)
	end
end

function ArgusTargeting:Init(s)
	services = s
	ServerScriptService:GetAttributeChangedSignal("ArgusTargeting"):Connect(readFlags)
	ServerScriptService:GetAttributeChangedSignal("ArgusDebug"):Connect(readFlags)
	readFlags()
end

-- the run and floor a hero is on, and the room RoomController has them in
local function whereIs(player: Player): (string?, string?)
	local runId, floor, room = services.RoomController:Whereabouts(player)
	if not runId then return nil, nil end
	return runId .. "/" .. floor, tostring(room)
end

-- a fight was sealed and its foes stand: `by` is the hero who walked in
function ArgusTargeting:Begin(by: Player, runId: number, floor: number, roomId: number)
	if not on then return end
	local members = services.RunManager:MembersOf(runId)
	if #members < 2 then return end
	for _, p in members do
		local rs = services.RunManager:GetRunState(p)
		if rs and (rs.Daily or rs.Contest) then return end
	end
	-- four seconds of a hero's work, about: what an ordinary foe here can take
	local health, n = 0, 0
	for _, foe in CollectionService:GetTagged("Enemy") do
		if foe:GetAttribute("RunOwnerUserId") == runId and foe:GetAttribute("RoomId") == roomId and not foe:GetAttribute("IsBoss") then
			local hum = foe:FindFirstChildOfClass("Humanoid")
			if hum then health += hum.MaxHealth; n += 1 end
		end
	end
	local old = fights[runId] and fights[runId][roomId]
	if old then drop(old) end
	local run, room = runId .. "/" .. floor, tostring(roomId)
	local settings = { enabled = true, daily = false, debug = debugOn }
	local root = Util.getRoot(by.Character)
	fights[runId] = fights[runId] or {}
	fights[runId][roomId] = {
		api = kit.new(run, room, settings), settings = settings, run = run, room = room, runId = runId, roomId = roomId,
		scale = n > 0 and math.max(1, health / n) or 100,
		-- the gates give away where one hero came in, and nothing about the rest
		alarm = root and root.Position or nil,
	}
end

function ArgusTargeting:Finish(runId: number, roomId: number?)
	local rooms = fights[runId]
	if not rooms then return end
	for id, f in table.clone(rooms) do
		if roomId == nil or id == roomId then drop(f) end
	end
end

-- the ARGUS fight this foe belongs to; nil means "choose as always"
function ArgusTargeting:FightOf(model: Model): Fight?
	if not on then return nil end
	local runId, roomId = model:GetAttribute("RunOwnerUserId") :: number?, model:GetAttribute("RoomId") :: number?
	local rooms = runId and fights[runId]
	local f = rooms and roomId and rooms[roomId]
	if not f then return nil end
	-- friends left: a run of one is played by the old rules
	if #services.RunManager:MembersOf(runId) < 2 then
		drop(f)
		return nil
	end
	return f
end

local function finite(x: number): boolean
	return x == x and math.abs(x) < math.huge
end

local function credit(player: Player, f: Fight?, damage: number, support: number)
	if not f or not finite(damage) or not finite(support) or (damage <= 0 and support <= 0) then return end
	local rs = services.RunManager:GetRunState(player)
	if not rs or not rs.Alive then return end
	local run, room = whereIs(player)
	if run and room then f.api.record(run, room, player.UserId, os.clock(), damage, support) end
end

-- health a foe really lost to a hero (CombatService)
function ArgusTargeting:Damage(player: Player, foe: Model, lost: number)
	if on then credit(player, ArgusTargeting:FightOf(foe), lost, 0) end
end

-- health a hero really gave back to a friend (PathService)
function ArgusTargeting:Support(healer: Player, friend: Player, healed: number)
	if not on or healer == friend then return end
	local rm = services.RunManager
	local runId = rm:RunId(healer)
	if rm:RunId(friend) ~= runId then return end
	local _, _, room = services.RoomController:Whereabouts(healer)
	local rooms = fights[runId]
	credit(healer, rooms and room and rooms[room], 0, healed)
end

-- Pick a target. Returns "legacy" when the old rules must decide; otherwise the
-- hero and their root, or nothing plus the place a hero was last seen.
-- `sees` is the foe's own line of sight, `shooter` the hero its long-range
-- grudge is on right now (EnemyService checks and times that).
function ArgusTargeting:Choose(f: Fight, model: Model, sees: (BasePart) -> boolean, shooter: Player?): (string, Player?, BasePart?, Vector3?)
	local t0 = os.clock()
	local body = model.PrimaryPart
	if not body then return "legacy", nil, nil, nil end
	local mind = minds[model]
	if not mind then
		mind = { current = nil, last = f.alarm }
		minds[model] = mind
	end
	local players = {}
	local known: { [number]: { player: Player, root: BasePart } } = {}
	local faced = false
	for _, p in services.RunManager:MembersOf(f.runId) do
		local rs = services.RunManager:GetRunState(p)
		-- (a hero choosing a boon is left alone, as always)
		if not rs or services.UpgradeService:IsChoosing(p) then continue end
		local root = Util.getRoot(p.Character)
		local hum = Util.getHumanoid(p.Character)
		if not root or not hum or hum.MaxHealth <= 0 then continue end
		local distance = Util.flatDistance(body.Position, root.Position)
		local health = hum.Health / hum.MaxHealth
		if not finite(distance) or not finite(health) then continue end
		local run, room = whereIs(p)
		local observed = sees(root)
		if p ~= shooter and observed and not rs.Downed and distance <= IN_ITS_FACE then faced = true end
		known[p.UserId] = { player = p, root = root }
		table.insert(players, {
			id = p.UserId, run = run, room = room, alive = rs.Alive == true, downed = rs.Downed == true,
			observed = observed, distance = distance, health = health,
			control = 0, -- Duskfall doesn't keep score of slows and stuns by hero
		})
	end
	local id, reason, scores = f.api.select({
		run = f.run, room = f.room, now = os.clock(), current = mind.current,
		skill = model:GetAttribute("IsBoss") and SKILL.boss or model:GetAttribute("Elite") and SKILL.elite or SKILL.normal,
		scale = f.scale, players = players,
		retaliate = shooter and not faced and shooter.UserId or nil,
	})
	if debugOn then report(reason, os.clock() - t0, id, scores) end
	if reason == "legacy" then return "legacy", nil, nil, nil end
	mind.current = id
	local pick = id and known[id]
	if pick then
		mind.last = pick.root.Position
		return reason, pick.player, pick.root, nil
	end
	-- nobody in sight: go and look where a hero was last seen, once
	if mind.last and Util.flatDistance(body.Position, mind.last) < 4 then mind.last = nil end
	return reason, nil, nil, mind.last
end

return ArgusTargeting
