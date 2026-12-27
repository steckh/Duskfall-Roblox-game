--!strict
-- RoomController
-- Runtime logic for the multi-room floor:
--   * detects when the player walks into a room (bounds check each tick)
--   * on first entry: seals the room's doorways with barriers and spawns its
--     enemies (skips the spawn room, which is safe)
--   * tracks per-room kills; when a room is cleared, lifts its barriers
--   * once every room on the floor is clear, the exit door opens to descend
--
-- One floor is active per run, shared by everyone in it (a party walks the same
-- rooms). RunManager owns the floorData and calls StartFloor / Stop / Leave;
-- this controller drives the per-room state machine.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Util = require(ReplicatedStorage.Shared.Util)
local Net = require(ReplicatedStorage.Shared.Net)
local Enemies = require(ReplicatedStorage.Shared.Enemies)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Contests = require(ReplicatedStorage.Shared.Contests)
local RNG = require(ReplicatedStorage.Shared.RNG)
local Stairs = require(ReplicatedStorage.Shared.Stairs)

local RoomController = {}
local services

-- active[player] = { floorData, floor, loopConn, current, asked, told, open, runId, away, raided }
-- Heroes in one party point at the same table; `current`, `asked` and `told` are
-- per hero.
local active: { [Player]: any } = {}

-- the heroes on this floor right now
-- the exit gate appears with its room: shut with stone until the way is open,
-- then a glowing veil
local function lightExit(door: BasePart, open: boolean)
	local glow = door:GetAttribute("Glow") :: Color3?
	if not glow then
		glow = door.Color
		door:SetAttribute("Glow", glow)
	end
	door.Material = open and Enum.Material.Neon or Enum.Material.Rock
	door.Color = open and glow :: Color3 or Color3.fromRGB(54, 60, 72)
	door.Transparency = 0
	if open then -- the stone flares up, then thins to a veil
		TweenService:Create(door, TweenInfo.new(1.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Transparency = 0.45 }):Play()
	end
	for _, d in door:GetChildren() do
		if d:IsA("BasePart") then d.Transparency = 0
		elseif d:IsA("PointLight") then d.Enabled = open
		elseif d:IsA("ParticleEmitter") then d.Enabled = open end
	end
end

local function folks(st): { Player }
	local out = {}
	for p, s in active do
		if s == st and p.Parent then table.insert(out, p) end
	end
	return out
end
local function tellAll(st, payload)
	for _, p in folks(st) do Net:Get(Net.Names.Notify):FireClient(p, payload) end
end
local function pushAll(st)
	for _, p in folks(st) do RoomController:_pushMinimap(p) end
end

-- rooms still to clear on this floor (a merchant or a shrine counts once visited)
local function roomsLeft(st): number
	local n = 0
	for _, room in st.floorData.rooms do
		if not room.cleared then n += 1 end
	end
	return n
end
local function roomsText(n: number): string
	return n == 1 and "1 room" or n .. " rooms"
end

-- After a room was cleared: open the way down once none are left, and say so
-- (once a floor). Returns whether this was the last one.
local function openWayDown(st): boolean
	if st.open or roomsLeft(st) > 0 then return false end
	st.open = true
	local exitRoom = st.floorData.rooms[st.floorData.exitRoomId]
	if exitRoom and exitRoom.exitDoor then lightExit(exitRoom.exitDoor, true) end
	services.DarkStair:Open(st.floorData)
	if exitRoom and exitRoom.darkStair then
		-- whoever happens to stand at the lit stair is not taken down it before
		-- they could choose: they press Use, or walk off and come back
		for _, p in folks(st) do
			local root = Util.getRoot(p.Character)
			if root and (root.Position - exitRoom.exitDoor.Position).Magnitude <= 8 then st.asked[p] = true end
		end
	end
	tellAll(st, {
		text = exitRoom and exitRoom.darkStair and "Every room is clear. Two ways down are open: one lit, one dark."
			or "Every room is clear. The way down is open.",
		rarity = "Rare",
	})
	return true
end

local BARRIER_HEIGHT = 38
local DOOR_WIDTH = 16
local LOOK_EVERY = 1 / 20 -- seconds between checks of where a run's heroes stand
local TEND_EVERY = 1      -- seconds between checks of where a fight's foes are
local GONE_AFTER = 4      -- a fight with no foe left alive this long is over
local STRAY = 10          -- studs outside its room before a foe is fetched back

function RoomController:Init(s)
	services = s
end

local DIR_OFFSET = {
	N = Vector3.new(0, 0, 1), S = Vector3.new(0, 0, -1),
	E = Vector3.new(1, 0, 0), W = Vector3.new(-1, 0, 0),
}

-- raise a solid stone gate from the floor across each doorway of a room
local GATE_RISE_TIME = 0.5
local showPreviews: (Player, any, any) -> () -- defined with the door previews below

local function sealRoom(room)
	room.sealedAt = os.clock() -- (PactRules: who was hurt since)
	for _, dw in room.doorways do
		local c = room.doorCenters[dw.dir]
		if not c then continue end
		local horizontal = (dw.dir == "N" or dw.dir == "S")
		local gate = Instance.new("Part")
		gate.Anchored = true
		gate.CanCollide = true
		gate.Size = horizontal
			and Vector3.new(DOOR_WIDTH + 2, BARRIER_HEIGHT, 4)
			or Vector3.new(4, BARRIER_HEIGHT, DOOR_WIDTH + 2)
		gate.Color = Color3.fromRGB(54, 60, 72)
		gate.Material = Enum.Material.Rock
		gate.Name = "RoomGate"
		-- start sunk into the ground, then rise
		local upPos = Vector3.new(c.X, c.Y, c.Z)
		local downPos = upPos - Vector3.new(0, BARRIER_HEIGHT, 0)
		gate.CFrame = CFrame.new(downPos)
		gate.Parent = room._barrierFolder
		table.insert(room.barriers, gate)
		TweenService:Create(gate, TweenInfo.new(GATE_RISE_TIME, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
			CFrame = CFrame.new(upPos),
		}):Play()
	end
end

local function unsealRoom(room)
	for _, g in room.barriers do
		if g and g.Parent then
			local downPos = g.Position - Vector3.new(0, BARRIER_HEIGHT, 0)
			local tw = TweenService:Create(g, TweenInfo.new(GATE_RISE_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
				CFrame = CFrame.new(downPos),
			})
			tw:Play()
			local gate = g
			tw.Completed:Connect(function()
				if gate and gate.Parent then gate:Destroy() end
			end)
		end
	end
	table.clear(room.barriers)
end

-- spawn the enemies for a room, tagging them with this room id + run owner
local function spawnRoomEnemies(player: Player, st, room)
	local floor = st.floor
	-- from the run's seed, so a daily's foes are the same for everyone
	local run = services.RunManager:GetRunState(player)
	local rng = RNG.new((run and run.Seed or st.floorData.origin.X) + room.id * 911 + floor * 17)
	local total = 0

	if run and run.Practice then return services.Yard:Enter(player, room, floor) end
	local isBossFloor = GameConfig.IsBossFloor(floor)
	if isBossFloor and room.isExit then
		-- boss waits in the exit room on boss floors
		local rs = services.RunManager:GetRunState(player)
		local bossId = Enemies.bossForFloor(floor, rs and rs.Seed)
		local boss = services.EnemyService:Spawn(bossId, room.center + Vector3.new(0, 6, 0), floor, st.runId)
		if boss then boss:SetAttribute("RoomId", room.id); total += 1 end
		-- (in the Boss Rush it comes alone, and the clock starts)
		for _ = 1, run and run.Rush and 0 or math.min(10, 2 + math.floor(floor / 5)) do
			local sp = rng:Pick(room.spawnPoints)
			local e = services.EnemyService:Spawn(rng:Pick(Enemies.poolForFloor(floor)), sp, floor, st.runId, { rng = rng })
			if e then e:SetAttribute("RoomId", room.id); total += 1 end
		end
		tellAll(st, {
			text = floor == GameConfig.FinalFloor and "THE HEART OF DUSKFALL: the Nightmare stirs" or "BOSS ROOM",
			rarity = floor == GameConfig.FinalFloor and "Legendary" or "Epic",
		})
	else
		local fewest, most = GameConfig.RoomFoes(floor)
		local count = rng:Int(fewest, most)
		-- (the Weekly Descent may change how many)
		local rule = run and run.Rule and Contests.ById[run.Rule]
		if rule and rule.Count then count = math.max(1, math.floor(count * rule.Count + 0.5)) end
		count = math.min(count, rule and rule.Count and rule.Count > 1 and 18 or 14)
		if room.shade then -- a fallen hero, and half the usual foes
			count = math.max(1, count // 2)
			local shade = services.ShadeService:Spawn(room, floor, st.runId)
			if shade then shade:SetAttribute("RoomId", room.id); total += 1 end
		end
		local pool = Enemies.poolForFloor(floor)
		local left = count
		-- some rooms hold a squad that fights as one, and it counts among the foes
		local ids, squad = services.FoeSquads.Pick(floor, count, rng, st.squads)
		if ids then
			local sp = rng:Pick(room.spawnPoints)
			local band = {}
			for i, id in ids do
				left -= 1
				local e = services.EnemyService:Spawn(id, sp + Vector3.new((i - 1) * 4 - 4, 0, i == 1 and 0 or 5), floor, st.runId, { rng = rng })
				if e then
					e:SetAttribute("RoomId", room.id)
					total += 1
					table.insert(band, e)
				end
			end
			services.FoeSquads.Form(band, squad, folks(st))
		end
		while left > 0 do
			local sp = rng:Pick(room.spawnPoints) + Vector3.new(rng:Int(-5,5), 0, rng:Int(-5,5))
			local id = rng:Pick(pool)
			-- some come as a pack, side by side; each is one of the room's foes
			for i = 1, math.min(Enemies[id].Pack or 1, left) do
				left -= 1
				local at = i == 1 and sp or sp + Vector3.new(rng:Int(-4, 4), 0, rng:Int(-4, 4))
				local e = services.EnemyService:Spawn(id, at, floor, st.runId, { rng = rng })
				if e then e:SetAttribute("RoomId", room.id); total += 1 end
			end
		end
	end

	room.enemyCount = total
	return total
end

local function isInside(pos: Vector3, room): boolean
	return pos.X >= room.triggerMin.X and pos.X <= room.triggerMax.X
		and pos.Z >= room.triggerMin.Z and pos.Z <= room.triggerMax.Z
end

-- an enemy joined a room mid-fight (summoned or split off)
function RoomController:AddToRoom(player: Player, roomId: number, n: number)
	local st = active[player]
	if not st then return end
	local room = st.floorData.rooms[roomId]
	if not room or room.cleared then return end
	room.enemyCount = (room.enemyCount or 0) + n
end

-- a room's fight is won: open its doors, pay out, and say what is left
local function clearRoom(player: Player, st, room)
	room.cleared = true
	services.ArgusTargeting:Finish(st.runId, room.id)
	unsealRoom(room)
	showPreviews(player, st, room)
	task.delay(0.6, function()
		for _, p in folks(st) do services.DropService:CollectGold(p) end
	end)
	local trial = room.trial
	room.trial = nil
	for _, p in folks(st) do
		if services.Analytics then services.Analytics:RoomCleared(p) end
		if services.BountyService then services.BountyService:RoomCleared(p) end
		if not room.campFight then -- (that ends by the clock as well)
			services.StrangerService:RoomCleared(p)
			services.FeatService:RoomCleared(p)
		end
		if trial then services.SpecialRooms:TrialReward(p, room) end
	end
	services.PactRules:RoomCleared(folks(st), room)
	if room.isExit then services.RunManager:RushBeaten(player) end
	if room.isExit then
		-- the rooms still to do show on the map, so nobody hunts for them
		for _, other in st.floorData.rooms do other.known = true end
	end
	local camp = room.campFight
	room.campFight = nil
	if openWayDown(st) or trial or camp then
		-- that, the trial's prize or CampService says it all
	elseif room.isExit then
		tellAll(st, { text = ("The way down stays sealed. %s left to clear."):format(roomsText(roomsLeft(st))), rarity = "Rare" })
	else
		tellAll(st, { text = ("Room cleared! %s to go."):format(roomsText(roomsLeft(st))), rarity = "Uncommon" })
	end
	pushAll(st)
end

-- called when an enemy assigned to a room dies (RunManager forwards this)
function RoomController:OnEnemyDied(player: Player, enemy: Model)
	local st = active[player]
	if not st then return end
	local roomId = enemy:GetAttribute("RoomId")
	if not roomId then return end
	local room = st.floorData.rooms[roomId]
	if not room or room.cleared then return end

	room.enemyCount = math.max(0, (room.enemyCount or 1) - 1)
	if room.enemyCount <= 0 and not room.goalHolds then clearRoom(player, st, room) end
end

-- a room's goal is settled (RoomGoals): with no foe left the room is won
function RoomController:GoalOver(player: Player, room)
	room.goalHolds = false
	local st = active[player]
	if not st or room.cleared or st.floorData.rooms[room.id] ~= room then return end
	if (room.enemyCount or 0) <= 0 then clearRoom(player, st, room) end
end

-- Every room has to be cleared, so no foe may be lost where nobody can reach it:
-- one that fell through the floor or was knocked through a wall comes back, and a
-- fight whose foes have all vanished without dying ends by itself.
local function tendFoes(player: Player, st, room)
	local now = os.clock()
	if now < (room.tendAt or 0) then return end
	room.tendAt = now + TEND_EVERY
	local alive = 0
	for _, foe in CollectionService:GetTagged("Enemy") do
		if foe:GetAttribute("RunOwnerUserId") ~= st.runId or foe:GetAttribute("RoomId") ~= room.id then continue end
		local hum, body = foe:FindFirstChildOfClass("Humanoid"), foe.PrimaryPart
		if not hum or hum.Health <= 0 or not body then continue end
		alive += 1
		local at = body.Position
		if at.Y < room.center.Y - 12
			or at.X < room.triggerMin.X - STRAY or at.X > room.triggerMax.X + STRAY
			or at.Z < room.triggerMin.Z - STRAY or at.Z > room.triggerMax.Z + STRAY then
			local spot = room.spawnPoints[math.random(1, #room.spawnPoints)] or room.center
			foe:PivotTo(CFrame.new(spot + Vector3.new(0, body.Size.Y / 2 + 4, 0)))
			body.AssemblyLinearVelocity = Vector3.zero
		end
	end
	if alive > 0 or (room.enemyCount or 0) <= 0 then
		room.goneSince = nil
	elseif not room.goneSince then
		room.goneSince = now
	elseif now - room.goneSince > GONE_AFTER then
		warn(("[RoomController] floor %d room %s: %d foes vanished; room cleared"):format(st.floor, tostring(room.id), room.enemyCount))
		room.goneSince = nil
		room.enemyCount = 0
		clearRoom(player, st, room)
	end
end

-- ===== door previews (Hades) ================================================
-- Once a room is safe, each doorway to an unexplored room shows a sign naming
-- what lies beyond, so the player can choose a route.
local PREVIEW = {
	combat = { "⚔", "Foes", Color3.fromRGB(230, 220, 205) },
	shop = { "$", "Merchant", Color3.fromRGB(246, 196, 98) },
	treasure = { "▣", "Treasure", Color3.fromRGB(120, 230, 255) },
	altar = { "♦", "Altar", Color3.fromRGB(190, 110, 255) },
	chance = { "?", "Shrine of Chance", Color3.fromRGB(255, 200, 80) },
	pact = { "♥", "Blood Pact", Color3.fromRGB(230, 50, 70) },
	cursed = { "☠", "Cursed Chest", Color3.fromRGB(160, 80, 255) },
	trial = { "⚔", "Combat Shrine", Color3.fromRGB(255, 120, 60) },
	stranger = { "…", "A Stranger", Color3.fromRGB(170, 214, 200) },
	exit = { "↓", "Way Down", Color3.fromRGB(110, 230, 255) },
	boss = { "☠", "Boss", Color3.fromRGB(255, 70, 70) },
	-- fight rooms with a goal (RoomGoals)
	lamp = { "▲", "Keep the Lamp Lit", Color3.fromRGB(255, 180, 90) },
	nests = { "●", "Break the Nests", Color3.fromRGB(160, 220, 100) },
	thief = { "!", "Catch the Thief", Color3.fromRGB(255, 215, 120) },
	quiet = { "z z", "The Quiet Room", Color3.fromRGB(170, 190, 230) },
}
local SHADE_COLOR = Color3.fromRGB(176, 142, 255)
local function previewFor(st, room)
	if room.isExit then
		return GameConfig.IsBossFloor(st.floor) and PREVIEW.boss or PREVIEW.exit
	end
	if room.shade then return { "☠", room.shade.label, SHADE_COLOR } end
	return PREVIEW[room.goal or room.roomType] or PREVIEW.combat
end

function showPreviews(player: Player, st, room)
	if not room.doorways or not room.doorCenters then return end
	room.previewed = true
	for _, dw in room.doorways do
		local to = st.floorData.rooms[dw.toId]
		local door = room.doorCenters[dw.dir]
		if to and door and not to.entered and not to.signed then
			to.signed = true
			to.known = true
			local info = previewFor(st, to)
			local inward = (room.center - door) * Vector3.new(1, 0, 1)
			inward = inward.Magnitude > 0 and inward.Unit or Vector3.zero
			local floorY = room.center.Y
			local anchor = Instance.new("Part")
			anchor.Name = "DoorPreview"
			anchor.Size = Vector3.new(1, 1, 1)
			anchor.Transparency = 1
			anchor.Anchored = true
			anchor.CanCollide = false; anchor.CanQuery = false; anchor.CanTouch = false
			anchor.Position = Vector3.new(door.X, floorY + 13, door.Z) + inward * 5
			anchor:SetAttribute("PreviewFor", to.id)
			local bb = Instance.new("BillboardGui")
			bb.Size = UDim2.new(0, 150, 0, 70)
			bb.MaxDistance = 140
			bb.LightInfluence = 0
			bb.Parent = anchor
			local icon = Instance.new("TextLabel")
			icon.BackgroundTransparency = 1
			icon.Size = UDim2.new(1, 0, 0.62, 0)
			icon.Font = Enum.Font.GothamBlack
			icon.TextScaled = true
			icon.Text = info[1]
			icon.TextColor3 = info[3]
			icon.TextStrokeTransparency = 0.2
			icon.Parent = bb
			local name = Instance.new("TextLabel")
			name.BackgroundTransparency = 1
			name.Position = UDim2.new(0, 0, 0.62, 0)
			name.Size = UDim2.new(1, 0, 0.38, 0)
			name.Font = Enum.Font.GothamBold
			name.TextScaled = true
			name.Text = info[2]
			name.TextColor3 = info[3]
			name.TextStrokeTransparency = 0.3
			name.Parent = bb
			local glow = Instance.new("PointLight")
			glow.Color = info[3]; glow.Brightness = 1.5; glow.Range = 12
			glow.Parent = anchor
			anchor.Parent = st.floorData.model
		end
	end
end

local function clearPreviews(st, room)
	for _, d in st.floorData.model:GetChildren() do
		if d.Name == "DoorPreview" and d:GetAttribute("PreviewFor") == room.id then d:Destroy() end
	end
end

-- A fight seals the room: bring everyone in, so no friend is shut outside.
local function gather(player: Player, st, room)
	local lead = Util.getRoot(player.Character)
	if not lead then return end
	local at = lead.Position
	local inward = (room.center - at) * Vector3.new(1, 0, 1)
	inward = inward.Magnitude > 1 and inward.Unit or Vector3.zero
	local n = 0
	for _, p in folks(st) do
		if p == player then continue end
		local root = Util.getRoot(p.Character)
		if not root or isInside(root.Position, room) then continue end
		n += 1
		local side = inward:Cross(Vector3.yAxis) * (n % 2 == 0 and 4 or -4)
		local spot = at + inward * (2 + n) + side + Vector3.new(0, 1, 0)
		root.AssemblyLinearVelocity = Vector3.zero
		root.CFrame = root.CFrame.Rotation + spot
		st.current[p] = room.id
		local rs = services.RunManager:GetRunState(p)
		if rs then rs.SafeCFrame = CFrame.new(spot) end
		Net:Get(Net.Names.Notify):FireClient(p, { text = ("<b>%s</b> found a fight. You're pulled to their side."):format(player.DisplayName), rarity = "Uncommon" })
	end
end

-- Combat Shrine (Risk of Rain 2): seal the room and summon a wave with two
-- guaranteed elites; clearing it pays out through SpecialRooms:TrialReward
function RoomController:StartTrial(player: Player, room)
	local st = active[player]
	if not st then return end
	local floor = st.floor
	room.cleared = false
	room.trial = true
	services.RunManager:CallOffVote(player) -- (or the party would leave in the middle of it)
	gather(player, st, room)
	sealRoom(room)
	local pool = Enemies.poolForFloor(floor)
	local total = 0
	local count = math.min(12, 4 + math.floor(floor * 0.5))
	for i = 1, count do
		local sp = room.spawnPoints[((i - 1) % #room.spawnPoints) + 1]
		local e = services.EnemyService:Spawn(pool[math.random(1, #pool)], sp, floor, st.runId, { forceElite = i <= 2 })
		if e then e:SetAttribute("RoomId", room.id); total += 1 end
	end
	room.enemyCount = total
	if total == 0 then
		room.cleared = true
		room.trial = nil
		unsealRoom(room)
		openWayDown(st)
	else
		services.ArgusTargeting:Begin(player, st.runId, floor, room.id)
	end
	tellAll(st, { text = room.roomType == "stranger" and "THEY ARE BACK" or "THE TRIAL BEGINS", rarity = "Epic" })
	pushAll(st)
end

-- Monsters found the camp (CampService): shut the spawn room again. The one who
-- calls this brings the foes and ends it with GoalOver. Friends elsewhere on the
-- floor are not pulled in, and no other room starts meanwhile.
function RoomController:StartCampFight(player: Player, room): boolean
	local st = active[player]
	if not st or st.away or st.floorData.rooms[room.id] ~= room or not room.cleared then return false end
	services.RunManager:CallOffVote(player) -- (or the party would leave in the middle of it)
	room.cleared = false
	room.campFight = true
	room.goalHolds = true
	room.enemyCount = 0
	sealRoom(room)
	pushAll(st)
	return true
end

-- is a fight on anywhere on this hero's floor?
function RoomController:FightOn(player: Player): boolean
	local st = active[player]
	if not st then return false end
	for _, room in st.floorData.rooms do
		if room.entered and not room.cleared then return true end
	end
	return false
end

-- For raids (CampRaids). away: the group is off its floor, so nothing here is
-- watched. raided: heroes are fighting at the camp, so nobody jogs.
function RoomController:SetRaid(player: Player, away: boolean, raided: boolean)
	local st = active[player]
	if st then st.away, st.raided = away, raided end
end
-- the room the hero stands in, by its id; nil when they are off on a raid
function RoomController:RoomOf(player: Player): number?
	local st = active[player]
	return st and not st.away and st.current[player] or nil
end
-- the room itself, if the hero stands on their own floor
function RoomController:RoomHere(player: Player): any
	local id = RoomController:RoomOf(player)
	return id and active[player].floorData.rooms[id] or nil
end
-- every room of the floor shows on the map (a stranger sold it)
function RoomController:ShowMap(player: Player)
	local st = active[player]
	if not st then return end
	for _, room in st.floorData.rooms do room.known = true end
	pushAll(st)
end
function RoomController:IsAway(player: Player): boolean
	local st = active[player]
	return st ~= nil and st.away == true
end

local function enterRoom(player: Player, st, room)
	room.entered = true
	st.current[player] = room.id
	clearPreviews(st, room)

	if room.isSpawn then
		-- spawn room is safe; mark cleared, no seal
		room.cleared = true
		showPreviews(player, st, room)
		pushAll(st)
		return
	end
	pushAll(st)
	if room.roomType and room.roomType ~= "combat" then
		-- special room: no seal, no enemies; reveal its prop now that we're in
		room.cleared = true
		showPreviews(player, st, room)
		pushAll(st)
		for _, d in st.floorData.model:GetChildren() do
			if d:GetAttribute("SpecialPiece") == room.id then
				local shown = d:GetAttribute("ShownT")
				if shown ~= nil and d:IsA("BasePart") then
					d.Transparency = shown
				end
				local pl = d:FindFirstChildOfClass("PointLight")
				if pl then pl.Enabled = true end
				local bb = d:FindFirstChildOfClass("BillboardGui")
				if bb then bb.Enabled = true end
				for _, n in { "AltarMotes", "RevealFx" } do
					local fx = d:FindFirstChild(n)
					if fx then (fx :: ParticleEmitter).Enabled = true end
				end
			end
		end
		local ROOM_TEXT = {
			shop = "A merchant's stall. Approach and press E.",
			treasure = "A treasure chest! Approach and press E.",
			altar = "An altar hums with power. Approach and press E.",
			chance = "A Shrine of Chance. Fortune favours the bold.",
			pact = "A Blood Pact altar. Power, for a price.",
			cursed = "A Cursed Chest. Its treasure is real; so is the curse.",
			trial = "A Combat Shrine. Call the trial, if you dare.",
			stranger = "Someone is here. Approach and press E to talk.",
		}
		tellAll(st, {
			text = ROOM_TEXT[room.roomType] or "Approach and press E.", rarity = "Rare",
		})
		openWayDown(st)
		return
	end
	-- combat room: seal + spawn enemies
	-- if this is the exit room, reveal its door now (player has discovered it)
	if room.isExit and room.exitDoor then
		lightExit(room.exitDoor, false)
		services.DarkStair:Reveal(st.floorData)
	end
	gather(player, st, room)
	sealRoom(room)
	if room.isExit then services.RunManager:RushBegins(player) end
	local n = room.goal and services.RoomGoals:Start(player, st, room) or 0
	if n == 0 then n = spawnRoomEnemies(player, st, room) end
	if n == 0 then
		-- empty room safety: immediately clear
		room.cleared = true
		unsealRoom(room)
		showPreviews(player, st, room)
		openWayDown(st)
		pushAll(st)
	else
		services.ArgusTargeting:Begin(player, st.runId, st.floor, room.id)
		services.Hazards:Start(st, room)
	end
end

-- the run moves on: tear this floor's loop down and build the next (`stair`:
-- which way they took, on a floor with two)
local function descend(player: Player, stair: string?)
	RoomController:Stop(player)
	services.RunManager:AdvanceFloor(player, nil, stair)
end

-- a hero at the way out, with every room cleared
local function atExit(player: Player, st)
	local rs = services.RunManager:GetRunState(player)
	if not rs then return end
	st.asked[player] = true
	if rs.Rush then
		services.RunManager:RushOn(player)
	elseif rs.Floor == GameConfig.FinalFloor and not rs.Endless then
		-- the last door: win, or keep going into the endless dark
		services.RunManager:ReachDawn(player)
	elseif services.RunManager.isRestFloor(rs.Floor) then
		-- the rest site: keep going, or save the run and go to the lobby
		services.RunManager:OfferRest(player)
	else
		local exitRoom = st.floorData.rooms[st.floorData.exitRoomId]
		services.RunManager:MoveOn(player, descend, exitRoom.darkStair and Stairs.LIT or nil)
	end
end

-- A hero who rolled back out before the gate was up would stand outside a fight
-- that nobody can end: they are put back inside, a second and a half after it shut.
local STRAY_HERO = 11 -- studs past the trigger (which lies 8 inside the walls)
local function tendHeroes(st, room)
	if room.campFight or os.clock() - (room.sealedAt or math.huge) < 1.5 then return end
	for _, p in folks(st) do
		local rs, root = services.RunManager:GetRunState(p), Util.getRoot(p.Character)
		if not rs or rs.Downed or not root or root.Anchored then continue end
		local at, lo, hi = root.Position, room.triggerMin, room.triggerMax
		if at.X >= lo.X - STRAY_HERO and at.X <= hi.X + STRAY_HERO and at.Z >= lo.Z - STRAY_HERO and at.Z <= hi.Z + STRAY_HERO then continue end
		local spot = Vector3.new(math.clamp(at.X, lo.X + 2, hi.X - 2), room.center.Y + 4, math.clamp(at.Z, lo.Z + 2, hi.Z - 2))
		root.AssemblyLinearVelocity = Vector3.zero
		root.CFrame = root.CFrame.Rotation + spot
		st.current[p] = room.id
		rs.SafeCFrame = CFrame.new(spot)
	end
end

-- main tick: room entry and the exit door, for each hero on the floor
local function tick(st)
	if st.away then -- off raiding another camp
		for _, player in folks(st) do services.RunManager:SetTravelling(player, false) end
		return
	end
	local exitRoom = st.floorData.rooms[st.floorData.exitRoomId]
	local fight, left = nil, 0
	for _, room in st.floorData.rooms do
		if room.cleared then continue end
		left += 1
		if room.entered then fight = room end
	end
	if fight then
		local one = folks(st)[1]
		if one then tendFoes(one, st, fight) end
		tendHeroes(st, fight)
	end
	for _, player in folks(st) do
		services.RunManager:SetTravelling(player, fight == nil and not st.raided)
		if active[player] ~= st then return end -- the floor changed under us
		local root = Util.getRoot(player.Character)
		if not root then continue end
		local pos = root.Position

		for _, room in st.floorData.rooms do
			if isInside(pos, room) then
				if not room.entered then
					-- (nor while the camp is raided: a new fight would call that raid off)
					-- (nor while another room is still fought in: `gather` would empty that one)
					if not st.raided and not fight then enterRoom(player, st, room) end
				elseif st.current[player] ~= room.id then
					st.current[player] = room.id
					RoomController:_pushMinimap(player)
				end
				break
			end
		end

		-- exit door: it lets them through once every room is clear
		if exitRoom and exitRoom.cleared and exitRoom.exitDoor then
			local d = (pos - exitRoom.exitDoor.Position).Magnitude
			if d <= 7 then
				if left > 0 then
					if not st.told[player] and not fight then
						st.told[player] = true
						Net:Get(Net.Names.Notify):FireClient(player, {
							text = ("The way down is sealed. %s left to clear."):format(roomsText(left)), rarity = "Uncommon",
						})
					end
				elseif not st.asked[player] then
					atExit(player, st)
				end
			elseif d > 14 then
				st.told[player] = nil
				if st.asked[player] then
					st.asked[player] = nil -- walked away without choosing: ask again next time
					local rs = services.RunManager:GetRunState(player)
					if rs then rs.AwaitingRest = false end
				end
			end
		end
	end
end

function RoomController:StartFloor(players: { Player }, floorData, floor: number)
	for _, p in players do RoomController:Leave(p) end

	-- a folder to hold barriers for easy cleanup
	for _, room in floorData.rooms do
		room._barrierFolder = floorData.model
		room.barriers = room.barriers or {}
		room.entered = false
		room.cleared = false
		room.signed = false
		room.known = false
		for _, p in players do
			if services.RunManager:Paid(p, "map") then room.known = true end -- a map bought before they left the game
		end
	end
	services.RoomGoals:Assign(players[1], floorData, floor)
	services.Hazards:Assign(players[1], floorData, floor)

	local st = {
		floorData = floorData, floor = floor, runId = services.RunManager:RunId(players[1]),
		current = {} :: { [Player]: number }, asked = {} :: { [Player]: boolean }, told = {} :: { [Player]: boolean },
		open = false, loopConn = nil :: RBXScriptConnection?,
	}
	for _, p in players do
		active[p] = st
		st.current[p] = floorData.spawnRoomId
	end

	-- immediately "enter" the spawn room (safe)
	local spawnRoom = floorData.rooms[floorData.spawnRoomId]
	enterRoom(players[1], st, spawnRoom)

	-- walking into a room or up to the door doesn't need checking every frame:
	-- a hero at full jog covers about 2 studs between two looks
	local nextLook = 0
	st.loopConn = RunService.Heartbeat:Connect(function()
		local now = os.clock()
		if now < nextLook then return end
		nextLook = now + LOOK_EVERY
		local ok, err = pcall(tick, st)
		if not ok then warn("[RoomController] " .. tostring(err)) end
	end)

	pushAll(st)
end

-- the floor is over for everyone on it
function RoomController:Stop(player: Player)
	local st = active[player]
	if not st then return end
	if st.loopConn then st.loopConn:Disconnect() end
	services.ArgusTargeting:Finish(st.runId)
	for _, p in folks(st) do active[p] = nil end
	active[player] = nil
end

-- one hero is out; the floor goes on while anyone is left
function RoomController:Leave(player: Player)
	local st = active[player]
	if not st then return end
	active[player] = nil
	st.current[player] = nil
	st.asked[player] = nil
	st.told[player] = nil
	if #folks(st) == 0 then
		if st.loopConn then st.loopConn:Disconnect() end
		services.ArgusTargeting:Finish(st.runId)
	end
end

-- the run, floor and room a hero is in right now; nothing off a floor
function RoomController:Whereabouts(player: Player): (number?, number?, number?)
	local st = active[player]
	if not st then return nil, nil, nil end
	return st.runId, st.floor, st.current[player]
end

-- enemies left in the room the player is currently standing in (for the HUD)
function RoomController:CurrentRoomEnemies(player: Player): number
	local st = active[player]
	if not st then return 0 end
	local room = st.floorData.rooms[st.current[player]]
	if not room then return 0 end
	if room.cleared then return 0 end
	return room.enemyCount or 0
end

-- Player pressed E. Find a nearby special pedestal in the current room and trigger it.
function RoomController:HandleInteract(player: Player)
	local st = active[player]
	if not st then return end
	local root = Util.getRoot(player.Character)
	if not root then return end
	local room = st.floorData.rooms[st.current[player]]
	if room and room.isSpawn then services.CampService:Open(player, room) end
	-- a floor with two ways down: Use takes the one the hero stands at
	local way = room and room.darkStair and services.DarkStair:At(room, root.Position)
	if way then
		local run = services.RunManager:GetRunState(player)
		if not run or run.Downed then return end
		local left = roomsLeft(st)
		if left == 0 then
			services.RunManager:MoveOn(player, descend, way)
		else
			Net:Get(Net.Names.Notify):FireClient(player, {
				text = ("The %s stair is sealed. %s left to clear."):format(way, roomsText(left)), rarity = "Uncommon",
			})
		end
		return
	end
	if not room or room.roomType == "combat" then return end
	local rs = services.RunManager:GetRunState(player)
	if not rs or rs.Downed then return end

	-- must be near the pedestal
	-- (found once per room: a floor has thousands of parts to look through)
	local pedestal = room._pedestal
	if not pedestal or not pedestal.Parent then
		pedestal = nil
		for _, d in st.floorData.model:GetChildren() do
			if d:GetAttribute("RoomId") == room.id and d:GetAttribute("InteractType") then
				pedestal = d; break
			end
		end
		room._pedestal = pedestal
	end
	if not pedestal then return end
	if (root.Position - pedestal.Position).Magnitude > 11 then
		Net:Get(Net.Names.Notify):FireClient(player, { text = "Move closer to interact.", rarity = "Common" })
		return
	end

	-- a chest, altar or shrine pays each hero in a party once, on their own
	-- turn; the trial is one fight for everyone
	local turn = room
	if room.roomType ~= "trial" and services.RunManager:IsCoop(player) then
		room.turns = room.turns or {}
		turn = room.turns[player]
		if not turn then
			turn = { id = room.id, roomType = room.roomType, center = room.center, quiet = true }
			room.turns[player] = turn
		end
	end

	if room.roomType == "shop" then
		services.SpecialRooms:OpenShop(player, room, pedestal)
	elseif room.roomType == "stranger" then
		if room.cleared then services.StrangerService:Talk(player, room) end
	elseif room.roomType == "treasure" then
		if turn.used or services.RunManager:Paid(player, "room" .. room.id) then
			Net:Get(Net.Names.Notify):FireClient(player, { text = "Already looted.", rarity = "Common" })
			return
		end
		turn.used = true
		services.RunManager:NotePaid(player, "room" .. room.id)
		services.SpecialRooms:GiveTreasure(player, room, pedestal)
	elseif room.roomType == "chance" or room.roomType == "pact" or room.roomType == "cursed" or room.roomType == "trial" then
		services.SpecialRooms:UseShrine(player, turn, pedestal)
	elseif room.roomType == "altar" then
		if turn.used or services.RunManager:Paid(player, "room" .. room.id) then
			Net:Get(Net.Names.Notify):FireClient(player, { text = "The altar is spent.", rarity = "Common" })
			return
		end
		turn.used = true
		services.RunManager:NotePaid(player, "room" .. room.id)
		services.SpecialRooms:UseAltar(player, room, pedestal)
	end
end

-- send the client a fog-of-war minimap snapshot
function RoomController:_pushMinimap(player: Player)
	local st = active[player]
	if not st then return end
	local cells = {}
	for id, room in st.floorData.rooms do
		if room.entered or room.known then
			table.insert(cells, {
				known = not room.entered,
				id = id, gx = room.gridX, gy = room.gridY,
				current = (id == st.current[player]),
				cleared = room.cleared,
				isExit = room.isExit and (room.cleared or room.known),
				isSpawn = room.isSpawn,
				roomType = room.roomType,
			})
		end
	end
	Net:Get(Net.Names.Minimap):FireClient(player, {
		cells = cells,
		floor = st.floor,
		left = roomsLeft(st),
	})
end

return RoomController
