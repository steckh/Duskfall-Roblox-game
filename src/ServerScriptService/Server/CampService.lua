--!strict
-- CampService
-- The campfire at the start of every floor (numbers and rules: Shared/Camps).
--   * its panel: sleep, or raid another camp (the raids are in CampRaids)
--   * sleeping: a big heal, once a floor for each hero, during which monsters may
--     find the camp. That fight is an ordinary one in the spawn room, shut in by
--     RoomController:StartCampFight and always over within Monsters.Hard seconds.
--   * camp records: from floor 4 a group's camp is kept for other heroes to raid,
--     and what became of it is told to its owner when they are next online
--
-- Records live in one DataStore, not in MemoryStore: a camp should wait for days,
-- and its owner may be away as long. Keys: "u_<id>" one hero's camp, "i_<n>" a
-- list of up to 40 camps for six floors, "m_<id>" what an owner has yet to hear.
-- A store that fails only means fewer camps to raid.

local CollectionService = game:GetService("CollectionService")
local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Camps = require(ReplicatedStorage.Shared.Camps)
local Enemies = require(ReplicatedStorage.Shared.Enemies)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Gear = require(ReplicatedStorage.Shared.Gear)
local Net = require(ReplicatedStorage.Shared.Net)
local Util = require(ReplicatedStorage.Shared.Util)
local Weapons = require(ReplicatedStorage.Shared.Weapons)

local CampService = {}
local services

local TUNE = Camps.TUNE
local STEP = 0.1 -- seconds between two looks at a sleep
local STORE = GameConfig.StorePrefix .. "Camps_v1"

-- the dice that decide whether monsters come (tests load them)
CampService.Roll = function(): number return math.random() end

-- who sleeps, or has slept, at a run's camp on the floor it is on
-- { runId, floorData, floor, room, asleep = { [Player]: sleep }, kept = { [Player]: done }, raided, fight, over }
local naps: { [number]: any } = {}

local function tell(player: Player, text: string, rarity: string?)
	Net:Get(Net.Names.Notify):FireClient(player, { text = text, rarity = rarity or "Common" })
end
local function send(player: Player, data: any)
	if player.Parent then Net:Get(Net.Names.CampState):FireClient(player, data) end
end

local function spawnRoomOf(rs: any): any
	local fd = rs and rs.Floor_
	return fd and fd.rooms[fd.spawnRoomId]
end

-- is this hero's body at the fire of their own floor?
local function atFire(player: Player, slack: number): boolean
	local room = spawnRoomOf(services.RunManager:GetRunState(player))
	local root = Util.getRoot(player.Character)
	return room ~= nil and room.camp ~= nil and root ~= nil
		and (root.Position - room.camp.fire).Magnitude <= TUNE.Reach + slack
end

-- the heroes still on the nap's floor
local function heroesOn(nap: any): { Player }
	local out = {}
	for _, p in services.RunManager:MembersOf(nap.runId) do
		local rs = services.RunManager:GetRunState(p)
		if rs and rs.Floor_ == nap.floorData then table.insert(out, p) end
	end
	return out
end

local function napOf(player: Player): any
	local rs = services.RunManager:GetRunState(player)
	if not rs or not rs.Alive or not rs.Floor_ then return nil end
	local id = services.RunManager:RunId(player)
	local nap = naps[id]
	if not nap or nap.floorData ~= rs.Floor_ then
		nap = { runId = id, floorData = rs.Floor_, floor = rs.Floor, room = spawnRoomOf(rs), asleep = {}, kept = {}, raided = false, over = false }
		naps[id] = nap
	end
	return nap
end

-- ===== sleep ================================================================

-- hand the dice of a sleeper who got up to one they had not covered yet
local function passOn(nap: any)
	for _, sl in nap.asleep do
		if sl.rollAt then return end
	end
	for _, sl in nap.asleep do
		if sl.due then
			sl.rollAt = math.min(0.95, math.max(sl.done + 0.05, TUNE.Monsters.Early + math.random() * (TUNE.Monsters.Late - TUNE.Monsters.Early)))
			return
		end
	end
end

-- `why`: "rested", "up" (their own choice), "raid", "fight" (elsewhere) or "away"
local function wake(nap: any, player: Player, why: string)
	local sl = nap.asleep[player]
	if not sl then return end
	nap.asleep[player] = nil
	if why == "raid" and sl.done < 1 then nap.kept[player] = sl.done end
	passOn(nap)
	local root = Util.getRoot(player.Character)
	local rs = services.RunManager:GetRunState(player)
	if root and rs == sl.rs and not rs.Downed then
		-- beside the bed; or upright where a friend's fight has pulled them
		local lying = (root.Position - sl.lie.Position).Magnitude < 4
		root.AssemblyLinearVelocity = Vector3.zero
		root.CFrame = lying and sl.stand or CFrame.new(root.Position + Vector3.new(0, 1.5, 0))
		rs.SafeCFrame = root.CFrame
		root.Anchored = false
	end
	send(player, { kind = "awake", why = why })
end

local function whyNoSleep(player: Player, rs: any, nap: any): string?
	if rs.Floor < TUNE.Sleep.FromFloor then return ("Heroes sleep from floor %d on."):format(TUNE.Sleep.FromFloor) end
	if services.RoomController:FightOn(player) then return "Not while a fight is on." end
	if services.CampRaids:Active(player) then return "Not during a raid." end
	if services.RunManager:IsMoving(player) or services.UpgradeService:IsChoosing(player) then return "Not right now." end
	if not nap.kept[player] and rs.SleptFloor == rs.Floor then return "You have slept on this floor already." end
	local hum = Util.getHumanoid(player.Character)
	if not hum or hum.Health >= hum.MaxHealth - 1 then return "You aren't hurt. Save your sleep." end
	return nil
end

-- a place round the fire (the bedroll first, then the ground), how to lie on it,
-- and where to stand up
local function bedFor(nap: any): (number, CFrame, CFrame)
	local camp = nap.room.camp
	local used = {}
	for _, sl in nap.asleep do used[sl.place] = true end
	local place = 1
	while used[place] do place += 1 end
	local bed = camp.bed
	if place > 1 then
		local a = math.rad(({ 70, 120, 165 })[(place - 2) % 3 + 1])
		local out = Vector3.new(math.cos(a), 0, math.sin(a))
		bed = CFrame.lookAt(camp.fire + out * 7, camp.fire + out * 8)
	end
	local out = (bed.Position - camp.fire) * Vector3.new(1, 0, 1)
	out = out.Magnitude > 0.1 and out.Unit or Vector3.xAxis
	local up = camp.fire + out * 3.8 + Vector3.new(0, 3.4, 0)
	return place, bed * CFrame.new(0, 0.8, 0) * CFrame.Angles(math.rad(90), 0, 0), CFrame.lookAt(up, up + out)
end

local function runNap(nap: any)
	local last = os.clock()
	while next(nap.asleep) do
		task.wait(STEP)
		local now = os.clock()
		local dt = math.min(now - last, 0.5)
		last = now
		for player, sl in table.clone(nap.asleep) do
			local hum, root = Util.getHumanoid(player.Character), Util.getRoot(player.Character)
			local rs = services.RunManager:GetRunState(player)
			if rs ~= sl.rs or not rs.Alive or rs.Floor_ ~= nap.floorData or not hum or hum.Health <= 0 or not root then
				nap.asleep[player] = nil
				passOn(nap)
			elseif services.RoomController:FightOn(player) then
				wake(nap, player, "fight")
			elseif not root.Anchored then
				wake(nap, player, "up")
			else
				local part = math.min(dt / TUNE.Sleep.Time, 1 - sl.done)
				sl.done += part
				hum.Health = math.min(hum.MaxHealth, hum.Health + hum.MaxHealth * TUNE.Sleep.Heal * part)
				if sl.done >= 0.999 then wake(nap, player, "rested") end
			end
		end
		-- one throw for everyone asleep at that moment
		for _, sl in nap.asleep do
			if not sl.rollAt or sl.done < sl.rollAt then continue end
			sl.rollAt = nil
			local n = 0
			for _, other in nap.asleep do
				n += 1
				other.due = false
			end
			if not nap.raided and CampService.Roll() < Camps.raidChance(nap.floor, n) then CampService:_monsters(nap) end
			break
		end
	end
	nap.running = false
end

local function sleep(player: Player)
	local rs = services.RunManager:GetRunState(player)
	local nap = napOf(player)
	local root = Util.getRoot(player.Character)
	if not nap or nap.asleep[player] or not root or rs.Downed or not nap.room.camp then return end
	local why = whyNoSleep(player, rs, nap)
	if why then
		tell(player, why)
		return
	end
	rs.SleptFloor = rs.Floor -- (kept with a saved run: leaving the game is no second night)
	local place, lie, stand = bedFor(nap)
	local kept = nap.kept[player]
	nap.kept[player] = nil
	local sl: any = { rs = rs, done = kept or 0, lie = lie, stand = stand, place = place, due = kept == nil and not nap.raided }
	nap.asleep[player] = sl
	passOn(nap)
	root.Anchored = true
	root.AssemblyLinearVelocity = Vector3.zero
	root.CFrame = lie
	rs.SafeCFrame = stand
	send(player, { kind = "sleep", time = TUNE.Sleep.Time * (1 - sl.done), danger = sl.due })
	CampService:Record(player)
	if not nap.running then
		nap.running = true
		task.spawn(function()
			local ok, err = pcall(runNap, nap)
			if ok then return end
			warn("[CampService] sleep: " .. tostring(err))
			nap.running = false
			for p in table.clone(nap.asleep) do pcall(wake, nap, p, "up") end
			table.clear(nap.asleep)
		end)
	end
end

function CampService:AnyAsleep(runId: number): boolean
	local nap = naps[runId]
	return nap ~= nil and next(nap.asleep) ~= nil
end
function CampService:WakeAll(runId: number, why: string)
	local nap = naps[runId]
	if not nap then return end
	for p in table.clone(nap.asleep) do wake(nap, p, why) end
end

-- ===== monsters at the camp =================================================

local function foesIn(nap: any): { Model }
	local out = {}
	for _, foe in CollectionService:GetTagged("Enemy") do
		if foe:GetAttribute("RunOwnerUserId") == nap.runId and foe:GetAttribute("RoomId") == nap.room.id then
			local hum = foe:FindFirstChildOfClass("Humanoid")
			if hum and hum.Health > 0 then table.insert(out, foe :: Model) end
		end
	end
	return out
end

-- it falls apart where it stands. Not a kill: nobody is paid for it
function CampService.Crumble(foe: Model)
	CollectionService:RemoveTag(foe, "Enemy")
	foe:SetAttribute("StunnedUntil", os.clock() + 60)
	foe:SetAttribute("Dead", true)
	local body = foe.PrimaryPart
	if body then
		body.Anchored = true
		body.CanCollide = false
		body.CanQuery = false
	end
	task.delay(0.8, function() foe:Destroy() end)
end

-- a line on the panel, sent when something on it changed
local function show(m: any, player: Player, view: any?)
	local key = view and ("%s/%s"):format(tostring(view.left), tostring(view.foes)) or nil
	if m.told[player] == key then return end
	m.told[player] = key
	if view then send(player, view) else send(player, { kind = "over", id = "monsters" }) end
end

-- the end of it. won: every foe is dead; nil: the floor went away under it
local function endMonsters(nap: any, won: boolean?)
	local m = nap.fight
	if not m then return end
	nap.fight = nil
	for p in table.clone(m.told) do show(m, p, nil) end
	if won == nil then return end
	for _, foe in foesIn(nap) do CampService.Crumble(foe) end
	local folk = heroesOn(nap)
	local room = nap.room
	room.enemyCount = 0
	if won then
		local gold = Camps.purse(TUNE.Monsters, nap.floor)
		services.DropService:_spawnOrb("gold", room.camp.fire + Vector3.new(0, 1, 0), nap.runId, gold, true)
		-- the fire burns brighter for the rest of the floor
		local ember = room.camp.ember
		local fire = ember and ember:FindFirstChildOfClass("Fire")
		if fire then
			fire.Size *= 1.5
			fire.Heat = 11
		end
	else
		table.clear(nap.kept)
	end
	for _, p in folk do
		tell(p, not won and "The monsters drift off into the dark."
			or nap.kept[p] and "The camp is safe, and the fire burns brighter. You can finish your sleep."
			or "The camp is safe, and the fire burns brighter.", won and "Epic" or "Uncommon")
	end
	if not room.cleared and folk[1] then services.RoomController:GoalOver(folk[1], room) end
end

local function runMonsters(nap: any, m: any)
	local t = TUNE.Monsters
	local room = nap.room
	local first, second = Camps.waves(nap.floor)
	local pool = Enemies.poolForFloor(nap.floor)
	local wave, waveAt, queue = 0, 0, 0
	local clock, alone = 0, 0
	local last = os.clock()
	while nap.fight == m do
		task.wait(0.2)
		local now = os.clock()
		local dt = math.min(now - last, 1)
		last = now
		if nap.fight ~= m then return end
		local folk = heroesOn(nap)
		if #folk == 0 or not nap.floorData.model.Parent then
			endMonsters(nap, nil)
			return
		end
		-- (RoomController ends a fight whose foes have vanished)
		if room.cleared then
			endMonsters(nap, true)
			return
		end
		local here, elsewhere = 0, 0
		for _, p in folk do
			local rs = services.RunManager:GetRunState(p)
			if rs.Downed then continue end
			local _, _, at = services.RoomController:Whereabouts(p)
			if at == room.id then here += 1 else elsewhere += 1 end
		end
		-- everything waits while a boon is picked, or while a hero alone is down
		if services.EnemyService:IsOwnerFrozen(nap.runId) or here + elsewhere == 0 then continue end
		clock += dt
		alone = here == 0 and alone + dt or 0
		-- time is up; or all at the camp are down and their friends stand outside the gates
		if clock > t.Hard or alone > 3 then
			endMonsters(nap, false)
			return
		end
		local alive = #foesIn(nap)
		if wave == 0 and clock >= t.Warning then
			wave, waveAt, queue = 1, clock, first
		elseif wave == 1 and (clock - waveAt >= t.SecondWave or (queue == 0 and alive <= 2)) then
			wave, waveAt, queue = 2, clock, queue + second
		end
		while queue > 0 and alive < t.Alive do
			queue -= 1
			local dw = room.doorways[math.random(#room.doorways)]
			local door = room.doorCenters[dw.dir]
			local inward = (room.center - door) * Vector3.new(1, 0, 1)
			inward = inward.Unit
			local at = Vector3.new(door.X, room.center.Y + 4, door.Z) + inward * (9 + math.random() * 4)
				+ inward:Cross(Vector3.yAxis) * (math.random() * 10 - 5)
			local foe = services.EnemyService:Spawn(pool[math.random(#pool)], at, nap.floor, nap.runId)
			if foe then
				foe:SetAttribute("RoomId", room.id)
				room.enemyCount += 1
				alive += 1
			end
		end
		if wave == 1 and queue == 0 and not m.targeting then
			m.targeting = true
			services.ArgusTargeting:Begin(folk[1], nap.runId, nap.floor, room.id)
		end
		if wave == 2 and queue == 0 and room.enemyCount <= 0 then
			endMonsters(nap, true)
			return
		end
		local view = {
			kind = "event", id = "monsters", left = math.ceil(t.Hard - clock), foes = room.enemyCount + queue + (wave < 2 and second or 0),
		}
		for _, p in folk do show(m, p, view) end
		for p in table.clone(m.told) do
			if not table.find(folk, p) then show(m, p, nil) end
		end
	end
end

-- monsters have found the sleepers
function CampService:_monsters(nap: any): boolean
	local lead = next(nap.asleep) or heroesOn(nap)[1]
	if not lead or nap.fight or nap.raided or not services.RoomController:StartCampFight(lead, nap.room) then return false end
	nap.raided = true
	local m = { told = {} }
	nap.fight = m
	for p in table.clone(nap.asleep) do
		wake(nap, p, "raid")
		services.CombatService.Evade(p, TUNE.Monsters.Safe)
	end
	for _, p in heroesOn(nap) do
		local _, _, at = services.RoomController:Whereabouts(p)
		send(p, { kind = "horn" })
		tell(p, at == nap.room.id and "<b>Monsters have found the camp!</b>" or "Monsters have found the camp. The gates are shut until it is over.", "Legendary")
	end
	task.spawn(function()
		local ok, err = pcall(runMonsters, nap, m)
		if ok then return end
		warn("[CampService] monsters: " .. tostring(err))
		pcall(endMonsters, nap, false) -- the room must open whatever went wrong
	end)
	return true
end

-- ===== the panel ============================================================

function CampService:Open(player: Player, _room: any)
	local rs = services.RunManager:GetRunState(player)
	local nap = napOf(player)
	if not nap or rs.Downed or nap.asleep[player] or not atFire(player, 0) then return end
	if services.UpgradeService:IsChoosing(player) then return end
	if services.RoomController:FightOn(player) or services.CampRaids:Active(player) then return end
	send(player, {
		kind = "panel", floor = rs.Floor, again = nap.kept[player] ~= nil, danger = not nap.raided and nap.kept[player] == nil,
		noSleep = whyNoSleep(player, rs, nap), noRaid = services.CampRaids:WhyNot(player),
	})
	-- look up friends' camps now, so the list of raids needs no long wait
	if rs.Floor >= TUNE.Raid.FromFloor and not rs.Daily and not rs.Contest then task.spawn(function() CampService:_lookUp(player) end) end
end

local lastAsk: { [Player]: number } = {}
function CampService:HandleAction(player: Player, op: string, arg: any)
	local rs = services.RunManager:GetRunState(player)
	if not rs or not rs.Alive then return end
	if op == "wake" then
		local nap = naps[services.RunManager:RunId(player)]
		if nap then wake(nap, player, "up") end
		return
	end
	if os.clock() - (lastAsk[player] or 0) < 0.25 then return end
	lastAsk[player] = os.clock()
	if rs.Downed then return end
	if op == "defend" then
		services.CampRaids:Defend(player)
		return
	end
	if not atFire(player, 6) then return end
	if op == "sleep" then
		sleep(player)
	elseif op == "camps" then
		services.CampRaids:Offer(player)
	elseif op == "raid" and type(arg) == "number" and arg == arg then
		services.CampRaids:Choose(player, math.floor(arg))
	end
end

-- Heroes are about to change floor, leave or end their run. Nothing here waits:
-- a hero who quits is saved right after. `down`: the group goes down the stairs.
function CampService:Settle(list: { Player }, down: boolean?)
	-- (everyone first: the camp itself goes with the first of them below)
	if down then
		for _, player in list do
			local nap = naps[services.RunManager:RunId(player)]
			if nap then wake(nap, player, "away") end
		end
	end
	for _, player in list do
		if down then CampService:Record(player) end
		services.CampRaids:Leave(player)
		local id = services.RunManager:RunId(player)
		local nap = naps[id]
		if not nap then continue end
		wake(nap, player, "away")
		nap.kept[player] = nil
		if nap.fight and nap.fight.told[player] then show(nap.fight, player, nil) end
		local left = 0
		for _, p in services.RunManager:MembersOf(id) do
			if p ~= player then left += 1 end
		end
		if down or left == 0 then
			endMonsters(nap, nil)
			naps[id] = nil
		end
	end
end

-- ===== records ==============================================================

local waiting: { [number]: { [number]: any } } = {} -- list -> hero -> their camp, or false to forget it
local wroteList: { [number]: number } = {}
local wroteOwn: { [Player]: number } = {}
local lists: { [number]: { at: number, camps: { Camps.Record } } } = {}
type Circle = { friends: { [number]: boolean }, camps: { Camps.Record }, done: boolean }
local circles: { [Player]: Circle } = {}

local function store(): any
	local ok, s = pcall(function() return DataStoreService:GetDataStore(STORE) end)
	return ok and s or nil
end
local function canAsk(kind: Enum.DataStoreRequestType): boolean
	local ok, n = pcall(function() return DataStoreService:GetRequestBudgetForRequestType(kind) end)
	return ok and n >= TUNE.Records.Spare
end

function CampService:RaidsOn(player: Player): boolean
	local profile = services.DataService:Get(player)
	local s = profile and profile.Settings
	return type(s) ~= "table" or s.campRaids ~= false
end

-- 0-30: the weapon in hand and the armor worn
function CampService:PowerOf(player: Player): number
	local rs = services.RunManager:GetRunState(player)
	local profile = services.DataService:Get(player)
	if not rs or not profile then return 0 end
	local n = Weapons.rank(rs.WeaponId)
	for _, item in services.GearService:Worn(profile, rs.ClassId) do n += Gear.RANK[item.rarity] or 1 end
	return math.clamp(n, 0, 30)
end

-- what others would raid if they came now; nil for heroes whose camp isn't kept
function CampService:RecordOf(player: Player): Camps.Record?
	local rs = services.RunManager:GetRunState(player)
	if not rs or rs.Practice or rs.Daily or rs.Contest or not CampService:RaidsOn(player) then return nil end
	local char = player.Character
	return Camps.clean({
		id = player.UserId, name = player.DisplayName, class = rs.ClassId, weapon = rs.WeaponId, floor = rs.Floor,
		look = char and char:GetAttribute("HeroLook"), gear = char and char:GetAttribute("GearLook"),
		power = CampService:PowerOf(player), at = os.time(),
	}, os.time())
end

function CampService:Record(player: Player)
	local profile = services.DataService:Get(player)
	local rec = CampService:RecordOf(player)
	-- (a temp profile must not write over the real one's camp)
	if not rec or not profile or not profile._canSave then return end
	local band = Camps.band(rec.floor)
	waiting[band] = waiting[band] or {}
	waiting[band][rec.id] = rec
	-- which lists hold this hero, so they can be taken off again
	if type(profile.CampLists) ~= "table" then profile.CampLists = {} end
	if not table.find(profile.CampLists, band) then table.insert(profile.CampLists, band) end
	if os.clock() - (wroteOwn[player] or -math.huge) < TUNE.Records.WriteEvery then return end
	wroteOwn[player] = os.clock()
	task.spawn(function()
		local s = store()
		if s and canAsk(Enum.DataStoreRequestType.SetIncrementAsync) then pcall(function() s:SetAsync("u_" .. rec.id, rec) end) end
	end)
end

-- "Camp raids" switched off: take their camp out of the store as well
function CampService:SettingChanged(player: Player)
	local profile = services.DataService:Get(player)
	if not profile or CampService:RaidsOn(player) or type(profile.CampLists) ~= "table" or not profile._canSave then return end
	for _, band in profile.CampLists do
		if type(band) ~= "number" then continue end
		waiting[band] = waiting[band] or {}
		waiting[band][player.UserId] = false
	end
	profile.CampLists = nil
	wroteOwn[player] = nil
	local key = "u_" .. player.UserId
	task.spawn(function()
		local s = store()
		if s then pcall(function() s:RemoveAsync(key) end) end
	end)
end

-- at most one write a minute for each list
local function flush()
	for band, camps in table.clone(waiting) do
		if os.clock() - (wroteList[band] or -math.huge) < TUNE.Records.WriteEvery then continue end
		if not canAsk(Enum.DataStoreRequestType.UpdateAsync) then return end
		local s = store()
		if not s then
			table.clear(waiting)
			return
		end
		waiting[band] = nil
		wroteList[band] = os.clock()
		local new, gone = {}, {}
		for id, rec in camps do
			if rec then table.insert(new, rec) else gone[id] = true end
		end
		local merged = nil
		local ok = pcall(function()
			s:UpdateAsync("i_" .. band, function(old)
				merged = Camps.merge(old, new, os.time(), gone)
				return merged
			end)
		end)
		if ok and merged then
			lists[band] = { at = os.clock(), camps = merged }
		else
			-- not written: they go with the next try, unless something newer is waiting
			local again = waiting[band] or {}
			for id, rec in camps do
				if again[id] == nil then again[id] = rec end
			end
			waiting[band] = again
		end
	end
end

local function readList(band: number): { Camps.Record }
	local had = lists[band]
	if had and os.clock() - had.at < TUNE.Records.ReadEvery then return had.camps end
	local s = store()
	if not s or not canAsk(Enum.DataStoreRequestType.GetAsync) then return had and had.camps or {} end
	local ok, raw = pcall(function() return s:GetAsync("i_" .. band) end)
	local camps = ok and Camps.merge(raw, {}, os.time()) or had and had.camps or {}
	lists[band] = { at = os.clock(), camps = camps }
	return camps
end

local function readOwn(id: number): Camps.Record?
	local s = store()
	if not s or not canAsk(Enum.DataStoreRequestType.GetAsync) then return nil end
	local ok, raw = pcall(function() return s:GetAsync("u_" .. id) end)
	local rec = ok and Camps.clean(raw, os.time()) or nil
	return rec and rec.id == id and rec or nil
end

-- who this hero's friends are, and the camps of a few of them (once a session)
function CampService:_lookUp(player: Player): Circle
	local c = circles[player]
	if c then
		local since = os.clock()
		while not c.done and os.clock() - since < 5 do task.wait(0.1) end
		return c
	end
	c = { friends = {}, camps = {}, done = false }
	circles[player] = c
	local order: { number } = {}
	pcall(function()
		local pages = Players:GetFriendsAsync(player.UserId)
		for page = 1, 4 do
			for _, f in pages:GetCurrentPage() do
				if not c.friends[f.Id] then
					c.friends[f.Id] = true
					table.insert(order, f.Id)
				end
			end
			if pages.IsFinished or page == 4 then break end
			pages:AdvanceToNextPageAsync()
		end
	end)
	for i = 1, math.min(TUNE.Records.FriendsLooked, #order) do
		local id = table.remove(order, math.random(#order)) :: number
		local rec = readOwn(id)
		if rec then table.insert(c.camps, rec) end
	end
	c.done = true
	if not player.Parent then circles[player] = nil end
	return c
end

local function paybackOf(profile: any): number?
	local p = profile and profile.CampPayback
	if type(p) ~= "table" or type(p.id) ~= "number" or type(p.at) ~= "number" then return nil end
	return os.time() - p.at < TUNE.Records.Days * 86400 and p.id or nil
end

-- camps to offer the leader of `members`. Yields while the store is read.
function CampService:SavedCamps(player: Player, members: { Player }, floor: number, want: number): ({ Camps.Record }, { [number]: boolean }, number?)
	local circle = CampService:_lookUp(player)
	local found = table.clone(circle.camps)
	for _, band in Camps.bandsNear(floor) do
		for _, rec in readList(band) do table.insert(found, rec) end
	end
	local owed = paybackOf(services.DataService:Get(player))
	local rec = owed and readOwn(owed)
	if rec then table.insert(found, rec) end
	local never = {}
	for _, p in members do never[p.UserId] = true end
	return Camps.pick(found, {
		floor = floor, now = os.time(), want = want, never = never, friends = circle.friends, payback = owed, jitter = math.random,
	}), circle.friends, owed
end

-- ===== what an owner is told ================================================

-- a raid on a saved camp is over; its owner hears of it when next online
function CampService:Report(ownerId: number, raider: Player, held: boolean)
	local entry = { id = raider.UserId, by = Camps.cleanName(raider.DisplayName), held = held, at = os.time() }
	local mine = services.DataService:Get(raider)
	if not mine or not mine._canSave then return end
	if type(mine.CampPayback) == "table" and mine.CampPayback.id == ownerId then mine.CampPayback = nil end -- settled
	local owner = Players:GetPlayerByUserId(ownerId)
	if owner and services.DataService:Get(owner) then -- in this very server
		CampService:Deliver(owner, { entry })
		return
	end
	task.spawn(function()
		local s = store()
		if not s or not canAsk(Enum.DataStoreRequestType.UpdateAsync) then return end
		pcall(function()
			s:UpdateAsync("m_" .. ownerId, function(old)
				local list = type(old) == "table" and old or {}
				table.insert(list, entry)
				while #list > TUNE.Records.Mail do table.remove(list, 1) end
				return list
			end)
		end)
	end)
end

-- the one message for all the raids since; returns it (tests), nil for none
function CampService:Deliver(player: Player, raw: any): string?
	local profile = services.DataService:Get(player)
	if not profile or type(raw) ~= "table" then return nil end
	local n, held, last = 0, 0, nil
	for i = 1, math.min(#raw, TUNE.Records.Mail) do
		local e = raw[i]
		if type(e) ~= "table" then continue end
		n += 1
		if e.held == true then held += 1 end
		last = e
	end
	if not last then return nil end
	local by = Camps.cleanName(last.by)
	if type(last.id) == "number" and last.id == last.id and last.id ~= player.UserId then
		profile.CampPayback = { id = last.id, at = os.time() }
	end
	local day = os.time() // 86400
	local paid = type(profile.CampDay) == "table" and profile.CampDay.day == day and tonumber(profile.CampDay.echoes) or 0
	local echoes = Camps.heldEchoes(held, paid)
	if echoes > 0 then
		profile.CampDay = { day = day, echoes = paid + echoes }
		profile.Echoes += echoes
		services.Analytics:Echoes(player, echoes, "Gameplay", "CampHeld")
		services.PlayerManager:SyncProfile(player)
	end
	local text
	if n == 1 then
		text = held == 1 and ("<b>%s</b> raided your camp. Your shade held it."):format(by)
			or ("<b>%s</b> raided your camp and got away with an ember."):format(by)
	else
		text = ("Your camp was raided %d times, last by <b>%s</b>. Your shade held %d of them."):format(n, by, held)
	end
	if echoes > 0 then text ..= (" +%d Echoes."):format(echoes) end
	tell(player, text, held > 0 and "Epic" or "Rare")
	return text
end

local function readMail(player: Player)
	local since = os.clock()
	while player.Parent and not services.DataService:Get(player) do
		if os.clock() - since > 90 then return end
		task.wait(1)
	end
	task.wait(8) -- once they can see it
	local profile = services.DataService:Get(player)
	local s = store()
	if not player.Parent or not profile or not profile._canSave or not s then return end
	if not canAsk(Enum.DataStoreRequestType.UpdateAsync) then return end
	local got = nil
	local ok = pcall(function()
		s:UpdateAsync("m_" .. player.UserId, function(old)
			got = old
			if type(old) ~= "table" or #old == 0 then return nil end
			return {}
		end)
	end)
	if ok and player.Parent then CampService:Deliver(player, got) end
end

-- ===== for tests (server only: no remote reaches these) =====

function CampService:Nap(player: Player): any
	return naps[services.RunManager:RunId(player)]
end
function CampService:Counts(): (number, number)
	local n, m = 0, 0
	for _, nap in naps do
		if next(nap.asleep) then n += 1 end
		if nap.fight then m += 1 end
	end
	return n, m
end

function CampService:Init(s)
	services = s
	Players.PlayerAdded:Connect(function(player) task.spawn(readMail, player) end)
	for _, player in Players:GetPlayers() do task.spawn(readMail, player) end
	Players.PlayerRemoving:Connect(function(player)
		lastAsk[player] = nil
		wroteOwn[player] = nil
		circles[player] = nil
	end)
	task.spawn(function()
		while true do
			task.wait(5)
			local ok, err = pcall(flush)
			if not ok then warn("[CampService] records: " .. tostring(err)) end
		end
	end)
end

return CampService
