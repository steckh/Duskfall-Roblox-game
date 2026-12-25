-- Duskfall balance bot, server half (Studio only; not part of the game).
-- Walks a hero through real runs with no protection: bot_client.lua does the
-- fighting with the same messages a player's device sends. Reports how long
-- each floor took, the health lost and where the hero fell.
--
-- Use: set the workspace attribute QAStore (test saves), paste this into a
-- Script in ServerScriptService and bot_client.lua into a LocalScript in
-- PlayerScripts while playing (PlayerGui is emptied when the hero respawns). Read the workspace attribute "BotLog".
-- BotClasses "Warrior,Mage" and BotFloors 6 narrow it. BotFrom 5 goes straight to
-- floor 5 at BotLevel (5) with 85% health, as heroes get there; BotTimes 2 plays
-- each hero twice.
local SSS = game.ServerScriptService.Server
local RM = require(SSS.RunManager)
local RC = require(SSS.RoomController) -- (Use: for the lit stair, on a floor with two)
local DS = require(SSS.DataService)
local CombatService = require(SSS.CombatService)
local CS = game:GetService("CollectionService")

local CLASSES = (workspace:GetAttribute("BotClasses") or "Warrior,Mage,Ranger"):split(",")
local FLOORS = workspace:GetAttribute("BotFloors") or 6

local lines = {}
local function log(s) table.insert(lines, s); workspace:SetAttribute("BotLog", table.concat(lines, "\n")) end
workspace:SetAttribute("BotDone", nil)

local p = game.Players:GetPlayers()[1]
local prof = DS:Get(p)
for _, id in CLASSES do prof.UnlockedClasses[id] = true end
prof.TutorialDone = true; prof.HeroPicked = true; prof.SeenIntro = true
-- BotXP "40,54,1.4" tries another level curve; BotMeta 0.5 plays an account
-- with half of every permanent upgrade
local xp = workspace:GetAttribute("BotXP")
if xp then
	local G = require(game.ReplicatedStorage.Shared.GameConfig)
	local v = xp:split(",")
	G.BaseXPToLevel, G.XPCurveScale, G.XPCurvePower = tonumber(v[1]), tonumber(v[2]), tonumber(v[3])
	log("xp curve " .. xp .. ", level 5 takes " .. G.GetXPToLevel(5))
end
local meta = workspace:GetAttribute("BotMeta")
if meta then
	prof.MetaLevels = prof.MetaLevels or {}
	for _, up in require(game.ReplicatedStorage.Shared.MetaShop).getOrdered() do
		prof.MetaLevels[up.Id] = math.floor(up.MaxLevel * meta)
	end
end
-- BotPath 1, 2, 3 (4): every hero walks that path of theirs to mastery
local Paths = require(game.ReplicatedStorage.Shared.Paths)
local pathNo = workspace:GetAttribute("BotPath")
if pathNo then
	prof.Soul = prof.Soul or { Shards = 0, Nodes = {}, Ability = {}, Paths = {}, Bosses = {} }
	prof.Soul.Paths = prof.Soul.Paths or {}
	for _, id in CLASSES do
		local list = Paths.ByClass[id]
		local path = list[(pathNo - 1) % #list + 1]
		prof.Soul.Paths[id] = { Active = path.Id, Steps = { [path.Id] = 3 } }
	end
end

local function foes()
	local n = 0
	for _, e in CS:GetTagged("Enemy") do
		if e:GetAttribute("RunOwnerUserId") == RM:RunId(p) and e.Parent then n += 1 end
	end
	return n
end
-- a boss still up, and how much of it is left
local function bossLeft(): string
	for _, e in CS:GetTagged("Enemy") do
		local h = e:FindFirstChildOfClass("Humanoid")
		if h and tostring(e:GetAttribute("EnemyId") or e.Name):find("Boss_", 1, true) and e:GetAttribute("RunOwnerUserId") == RM:RunId(p) then
			return (", %s %.0f%% left"):format(e:GetAttribute("EnemyId") or e.Name, h.Health / h.MaxHealth * 100)
		end
	end
	return ""
end
local function hum() return p.Character and p.Character:FindFirstChildOfClass("Humanoid") end
local function tp(pos)
	local r = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
	if r then r.CFrame = CFrame.new(pos) end
end

local lost, last = 0, nil
task.spawn(function()
	while task.wait(0.05) do
		local h = hum()
		if h then
			if last and h.Health < last then lost += last - h.Health end
			last = h.Health
		end
	end
end)

local FROM = workspace:GetAttribute("BotFrom") or 1
local order = {}
for _ = 1, workspace:GetAttribute("BotTimes") or 1 do
	for _, id in CLASSES do table.insert(order, id) end
end
for _, classId in order do
	workspace:SetAttribute("BotClass", classId)
	RM:StartRun(p, classId)
	task.wait(2)
	if FROM > 1 then
		local st = RM:GetRunState(p)
		while not st.Floor_ do task.wait(0.1) end
		local want = workspace:GetAttribute("BotLevel") or 5
		while st.Level < want do
			RM:_awardXP(p, st, st.XPToNext - st.XP)
			task.wait(2)
		end
		st.Floor = FROM - 1
		RM:AdvanceFloor(p)
		task.wait(1.5)
		local h = hum()
		if h then h.Health = h.MaxHealth * 0.85 end
	end
	local over = nil
	for _ = FROM, FLOORS do
		local st = RM:GetRunState(p)
		if not st then over = "no run" break end
		local tBuild = os.clock()
		while not st.Floor_ and os.clock() - tBuild < 15 do task.wait(0.1) end
		local floor, fd, t0 = st.Floor, st.Floor_, os.clock()
		if not fd then over = "floor never built" break end
		lost = 0
		local slowest = 0
		while not over do
			local r = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
			if not r then task.wait(0.2) continue end
			local best, bd, others = nil, nil, false
			for _, room in fd.rooms do if not room.entered and room.id ~= fd.exitRoomId then others = true end end
			for _, room in fd.rooms do
				if not room.entered and not (others and room.id == fd.exitRoomId) then
					local d = (room.center - r.Position).Magnitude
					if not bd or d < bd then best, bd = room, d end
				end
			end
			if not best then break end
			tp(best.center + Vector3.new(0, 4, 0))
			task.wait(1)
			local rt = os.clock()
			-- (between the waves of a lamp room nobody is there for a moment)
			while foes() > 0 or (best.entered and not best.cleared) do
				task.wait(0.1)
				local s = RM:GetRunState(p)
				if not s or s.Downed or not s.Alive then over = "fell" break end
				if os.clock() - rt > 150 then over = "stuck in " .. tostring(best.roomType) .. " with " .. foes() .. " foes" break end
			end
			slowest = math.max(slowest, os.clock() - rt)
			task.wait(0.6)
			local s = RM:GetRunState(p)
			if not s or s.Downed or not s.Alive then over = "fell" end
		end
		local s = RM:GetRunState(p)
		local h = hum()
		local boons = 0
		for _, n in (s and s.UpgradeStacks or {}) do boons += n end
		log(("%s f%d %s: %.0fs, slowest room %.0fs, lost %.0f of %.0f, left %.0f, level %d, boons %d, gold %d%s"):format(classId, floor,
			over or "cleared", os.clock() - t0, slowest, lost, h and h.MaxHealth or 0, h and h.Health or 0,
			s and s.Level or 0, boons, s and s.Gold or 0, over and bossLeft() or ""))
		if over then break end
		local door = fd.rooms[fd.exitRoomId].exitDoor
		for _ = 1, 60 do
			local n = RM:GetRunState(p)
			if not n or n.Floor ~= floor then break end
			if n.AwaitingRest then RM:HandleRestChoice(p, "continue") else tp(door.Position + Vector3.new(0, 1, 0)) RC:HandleInteract(p) end
			task.wait(0.25)
		end
		task.wait(1.5)
	end
	local s = RM:GetRunState(p)
	if s and s.Downed then CombatService:HandleReviveChoice(p, "giveup") end
	task.wait(2)
	if RM:GetRunState(p) then RM:EndRun(p, "Quit") end
	task.wait(4)
end
workspace:SetAttribute("BotDone", true)
