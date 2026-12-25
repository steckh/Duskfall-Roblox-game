--!strict
-- PactRules
-- The Pacts that change how a run is played, not just its numbers (Shared/Pacts):
--   Haunted    a shade waits on the floor before each boss
--   Purse      foes drop no gold; a room cleared without being hurt pays double
--   HotGround  a hero who fights in one spot sets the ground there on fire
--   Grudge     foes that see a friend die are faster for a while
-- Unquiet (a hazard in every fight) is one line in Hazards:Assign.
-- A run's pacts are the same for everyone in it, and a saved run keeps them.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Classes = require(ReplicatedStorage.Shared.Classes)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Net = require(ReplicatedStorage.Shared.Net)
local RNG = require(ReplicatedStorage.Shared.RNG)
local Shades = require(ReplicatedStorage.Shared.Shades)
local Util = require(ReplicatedStorage.Shared.Util)
local ServerEvents = require(script.Parent.ServerEvents)

local PactRules = {}
local services

PactRules.TUNE = {
	purse = { Pay = 2 }, -- x the gold its foes held back
	ground = {
		Near = 5,        -- moving less than this is standing still
		Wait = 3,        -- seconds of it
		Help = 10,       -- but not this near a fallen friend
		Warn = 1,
		Burn = 4,
		Radius = 5,
		Hero = 0.1,      -- of max health, at most once a second (Hazards:Hurt)
		Foe = 0.06,      -- a second; half that for elites, none for bosses
	},
	grudge = { Reach = 30, Time = 4 },
}
local TUNE = PactRules.TUNE

local STEP = 0.2

-- when each hero last lost health to a blow, or lay on the ground
local hurtAt: { [Player]: number } = {}
-- run id -> { stand = { [Player]: { at, time } }, fires = { { at, room, left, warn, tick, by } } }
local ground: { [number]: any } = {}

local function pactsOf(runId: number?): { [string]: boolean }
	local first = services.RunManager:OwnerOf(runId)
	local rs = first and services.RunManager:GetRunState(first)
	return rs and rs.Pacts or {}
end

-- ===== Haunted =====

-- A floor is ready (after ShadeService:Place, before its goals are dealt). Every
-- fifth floor is a boss's, so its shade waits on the one before. From the run's
-- seed: a Daily Descent with this pact has the same one for everybody.
function PactRules:Haunt(members: { Player }, floorData: any, floor: number)
	local rs = members[1] and services.RunManager:GetRunState(members[1])
	if not rs or not rs.Pacts or not rs.Pacts.Haunted then return end
	if floor < Shades.FIRST_FLOOR or not GameConfig.IsBossFloor(floor + 1) or GameConfig.IsBossFloor(floor) then return end
	local rooms = {}
	for _, room in floorData.rooms do
		if room.shade then return end -- a real one waits here already
		if not room.isSpawn and not room.isExit and (room.roomType == nil or room.roomType == "combat") then table.insert(rooms, room) end
	end
	if #rooms == 0 then return end
	table.sort(rooms, function(a, b) return a.id < b.id end)
	local rng = RNG.new(rs.Seed + floor * 3907 + 51001)
	local room, class = rng:Pick(rooms), rng:Pick(Classes.getOrdered())
	local rec = Shades.clean({ class = class.Id, weapon = class.StartingWeapon, floor = floor })
	if not rec then return end
	room.shade = { rec = rec, name = "Nameless Shade", label = "Nameless Shade", line = "nobody remembers it", made = true }
end

-- ===== Purse =====

-- What a dead foe leaves: its gold, or nil when the room holds it back. A boss
-- pays as ever, and so does a foe that belongs to no room of the floor.
function PactRules:Withhold(enemy: Model, runState: any, gold: number, isBoss: boolean): number?
	if isBoss or not runState.Pacts or not runState.Pacts.Purse then return gold end
	local id = enemy:GetAttribute("RoomId")
	local room = id and runState.Floor_ and runState.Floor_.rooms[id]
	if not room or room.cleared then return gold end
	-- (a camp's room can see several fights: what one didn't pay is lost)
	if room.purseOf ~= room.sealedAt then room.purse, room.purseOf = 0, room.sealedAt end
	room.purse = (room.purse or 0) + gold
	return nil
end

local function payPurse(folk: { Player }, room: any)
	local held = room.purseOf == room.sealedAt and room.purse or 0
	room.purse = nil
	if held <= 0 then return end
	for _, p in folk do
		local rs = services.RunManager:GetRunState(p)
		if not rs then continue end
		if rs.Downed or (hurtAt[p] or -math.huge) >= (room.sealedAt or 0) then
			Net:Get(Net.Names.Notify):FireClient(p, { text = "You were hurt: the purse stays shut.", rarity = "Common" })
			continue
		end
		local gold = math.max(1, math.floor(held * TUNE.purse.Pay * services.RunManager:GoldMult(p)))
		rs.Gold += gold
		ServerEvents.GoldCollected:Fire(p, gold)
		local root = Util.getRoot(p.Character)
		Net:Get(Net.Names.CombatFeedback):FireClient(p, {
			kind = "pickup", orbKind = "gold", position = root and root.Position or room.center, amount = gold,
		})
		Net:Get(Net.Names.Notify):FireClient(p, { text = ("Not a scratch: <b>%d gold</b>."):format(gold), rarity = "Epic" })
	end
	-- (their gold on the HUD)
	for _, p in folk do services.RunManager:PushHUD(p) end
end

-- a room's fight is won (RoomController). Nothing in here may keep its doors shut
function PactRules:RoomCleared(folk: { Player }, room: any)
	local ok, err = pcall(payPurse, folk, room)
	if not ok then warn("[PactRules] purse: " .. tostring(err)) end
end

-- ===== Hot Ground =====

local function tendGround(runId: number, members: { Player }, dt: number)
	local T = TUNE.ground
	local g = ground[runId]
	if not g then
		g = { stand = {}, fires = {} }
		ground[runId] = g
	end
	-- it starts afresh after a boon, and ends with the fight
	if not services.RoomController:FightOn(members[1]) or services.EnemyService:IsOwnerFrozen(runId) then
		table.clear(g.stand)
		table.clear(g.fires)
		return
	end
	local up: { [Player]: BasePart } = {}
	local fallen: { Vector3 } = {}
	for _, p in members do
		local rs, root = services.RunManager:GetRunState(p), Util.getRoot(p.Character)
		if rs and rs.Downed and root then table.insert(fallen, root.Position) end
	end
	-- helping a friend up means standing still: the ground stays cool there
	local function helping(at: Vector3): boolean
		for _, f in fallen do
			if Util.flatDistance(f, at) < T.Help then return true end
		end
		return false
	end
	for _, p in members do
		local rs = services.RunManager:GetRunState(p)
		local root, hum = Util.getRoot(p.Character), Util.getHumanoid(p.Character)
		if not rs or rs.Downed or not root or not hum or hum.Health <= 0 or services.UpgradeService:IsChoosing(p) then
			g.stand[p] = nil
			continue
		end
		up[p] = root
		local _, _, roomId = services.RoomController:Whereabouts(p)
		local room = rs.Floor_ and roomId and rs.Floor_.rooms[roomId]
		if not room or room.cleared or not room.entered or helping(root.Position) then
			g.stand[p] = nil
			continue
		end
		local s = g.stand[p]
		if not s or Util.flatDistance(s.at, root.Position) > T.Near then
			g.stand[p] = { at = root.Position, time = 0 }
			continue
		end
		s.time += dt
		if s.time < T.Wait then continue end
		g.stand[p] = nil
		local at = services.Hazards.Ground(rs.Floor_.model, root.Position, T.Radius, room.center.Y + 1.5)
		table.insert(g.fires, { at = at, room = room, warn = T.Warn, left = T.Burn, tick = 0, by = p, tried = {} })
		services.EnemyService:EffectNear({ name = "SlamWarn", cframe = CFrame.new(at), radius = T.Radius, time = T.Warn })
		services.EnemyService:EffectNear({ name = "Patch", kind = "fire", cframe = CFrame.new(at), radius = T.Radius, arm = T.Warn, time = T.Warn + T.Burn })
	end
	for i = #g.fires, 1, -1 do
		local f = g.fires[i]
		if f.warn > 0 then
			f.warn -= dt
			continue
		end
		f.left -= dt
		if f.left <= 0 or f.room.cleared then
			table.remove(g.fires, i)
			continue
		end
		for p, root in up do
			if Util.flatDistance(root.Position, f.at) <= T.Radius and math.abs(root.Position.Y - f.at.Y) < 6
				and os.clock() - (f.tried[p] or 0) >= 1 and not services.CombatService.Untouchable(p) then
				-- (once a second even if it was dodged)
				f.tried[p] = os.clock()
				services.Hazards:Hurt(p, T.Hero, "ground")
			end
		end
		f.tick -= dt
		if f.tick <= 0 then
			f.tick = 1
			services.Hazards:Scorch(runId, f.room.id, f.at, T.Radius, T.Foe, f.by)
		end
	end
end

-- ===== Grudge =====

local function onDeath(model: Model)
	local runId = model:GetAttribute("RunOwnerUserId") :: number?
	local roomId, body = model:GetAttribute("RoomId"), model.PrimaryPart
	if not roomId or not body or not pactsOf(runId).Grudge then return end
	local T = TUNE.grudge
	for _, e in services.EnemyService:GetEnemiesNear(body.Position, T.Reach) do
		if e == model or e:GetAttribute("RunOwnerUserId") ~= runId or e:GetAttribute("RoomId") ~= roomId then continue end
		if e:GetAttribute("IsBoss") or e:GetAttribute("Prop") or e:GetAttribute("Goal") == "asleep" then continue end
		local root = e.PrimaryPart
		if not root or not services.EnemyService:HasLineOfSight(root.Position + Vector3.yAxis, body.Position + Vector3.yAxis) then continue end
		-- (EnemyService reads it, as for a drummer's beat)
		e:SetAttribute("RalliedUntil", math.max((e:GetAttribute("RalliedUntil") :: number?) or 0, os.clock() + T.Time))
		services.EnemyService:EffectNear({ name = "Status", cframe = root.CFrame, target = e, kind = "rally", time = T.Time })
	end
end

-- ===== the loop =====

local function look(dt: number)
	local seen: { [number]: boolean } = {}
	for _, runId in services.RunManager:RunIds() do
		seen[runId] = true
		local members = services.RunManager:MembersOf(runId)
		if #members == 0 then continue end
		local pacts = pactsOf(runId)
		if pacts.Purse then
			-- going down is being hurt, and the blow that does it isn't announced
			for _, p in members do
				local rs = services.RunManager:GetRunState(p)
				if rs and rs.Downed then hurtAt[p] = os.clock() end
			end
		end
		if pacts.HotGround then tendGround(runId, members, dt) end
	end
	for runId in ground do
		if not seen[runId] then ground[runId] = nil end
	end
end

-- the fires of a hero's run (tests)
function PactRules:Fires(player: Player): { any }
	local g = ground[services.RunManager:RunId(player)]
	return g and g.fires or {}
end

function PactRules:Init(s)
	services = s
	ServerEvents.PlayerDamaged:Connect(function(player: Player)
		local char = player.Character
		if char and not char:FindFirstChildOfClass("ForceField") then hurtAt[player] = os.clock() end
	end)
	ServerEvents.EnemyDied:Connect(onDeath)
	Players.PlayerRemoving:Connect(function(player) hurtAt[player] = nil end)
	task.spawn(function()
		local last = os.clock()
		while true do
			task.wait(STEP)
			local now = os.clock()
			local ok, err = pcall(look, math.min(now - last, 0.5))
			last = now
			if not ok then warn("[PactRules] " .. tostring(err)) end
		end
	end)
end

return PactRules
