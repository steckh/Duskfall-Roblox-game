--!strict
-- RoomController
-- Runtime logic for the multi-room floor:
--   * detects when the player walks into a room (bounds check each tick)
--   * on first entry: seals the room's doorways with barriers and spawns its
--     enemies (skips the spawn room, which is safe)
--   * tracks per-room kills; when a room is cleared, lifts its barriers
--   * the exit room, once cleared, lets the exit door be used to descend
--
-- One floor is active per player at a time. RunManager owns the floorData and
-- calls StartFloor / Stop; this controller drives the per-room state machine.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Util = require(ReplicatedStorage.Shared.Util)
local Net = require(ReplicatedStorage.Shared.Net)
local Enemies = require(ReplicatedStorage.Shared.Enemies)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local RNG = require(ReplicatedStorage.Shared.RNG)

local RoomController = {}
local services

-- active[player] = { floorData, currentRoomId, loopConn, floor }
local active: { [Player]: any } = {}

local BARRIER_HEIGHT = 38
local DOOR_WIDTH = 16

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
	local TweenService = game:GetService("TweenService")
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
	local TweenService = game:GetService("TweenService")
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
	local rng = RNG.new(st.floorData.origin.X + room.id * 911 + floor * 17)
	local total = 0

	local isBossFloor = GameConfig.IsBossFloor(floor)
	if isBossFloor and room.isExit then
		-- boss waits in the exit room on boss floors
		local rs = services.RunManager:GetRunState(player)
		local bossId = Enemies.bossForFloor(floor, rs and rs.Seed)
		local boss = services.EnemyService:Spawn(bossId, room.center + Vector3.new(0, 6, 0), floor, player.UserId)
		if boss then boss:SetAttribute("RoomId", room.id); total += 1 end
		for _ = 1, 2 + math.floor(floor / 5) do
			local sp = rng:Pick(room.spawnPoints)
			local e = services.EnemyService:Spawn(rng:Pick(Enemies.poolForFloor(floor)), sp, floor, player.UserId)
			if e then e:SetAttribute("RoomId", room.id); total += 1 end
		end
		Net:Get(Net.Names.Notify):FireClient(player, {
			text = floor == GameConfig.FinalFloor and "THE HEART OF DUSKFALL: the Nightmare stirs" or "BOSS ROOM",
			rarity = floor == GameConfig.FinalFloor and "Legendary" or "Epic",
		})
	else
		local base = 3 + math.floor(floor * 0.8)
		local count = rng:Int(base, base + 3)
		count = math.min(count, 14)
		local pool = Enemies.poolForFloor(floor)
		for _ = 1, count do
			local sp = rng:Pick(room.spawnPoints) + Vector3.new(rng:Int(-5,5), 0, rng:Int(-5,5))
			local e = services.EnemyService:Spawn(rng:Pick(pool), sp, floor, player.UserId)
			if e then e:SetAttribute("RoomId", room.id); total += 1 end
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

-- called when an enemy assigned to a room dies (RunManager forwards this)
function RoomController:OnEnemyDied(player: Player, enemy: Model)
	local st = active[player]
	if not st then return end
	local roomId = enemy:GetAttribute("RoomId")
	if not roomId then return end
	local room = st.floorData.rooms[roomId]
	if not room or room.cleared then return end

	room.enemyCount = math.max(0, (room.enemyCount or 1) - 1)
	if room.enemyCount <= 0 then
		room.cleared = true
		unsealRoom(room)
		showPreviews(player, st, room)
		task.delay(0.6, function() services.DropService:CollectGold(player) end)
		if services.Analytics then services.Analytics:RoomCleared(player) end
		if room.trial then
			room.trial = nil
			services.SpecialRooms:TrialReward(player, room)
		elseif room.isExit then
			-- light the exit door fully + tell client it's usable
			if room.exitDoor then room.exitDoor.Transparency = 0 end
			Net:Get(Net.Names.Notify):FireClient(player, { text = "The exit is open. Step through the door.", rarity = "Rare" })
		else
			Net:Get(Net.Names.Notify):FireClient(player, { text = "Room cleared!", rarity = "Uncommon" })
		end
		RoomController:_pushMinimap(player)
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
	exit = { "↓", "Way Down", Color3.fromRGB(110, 230, 255) },
	boss = { "☠", "Boss", Color3.fromRGB(255, 70, 70) },
}
local function previewFor(st, room)
	if room.isExit then
		return GameConfig.IsBossFloor(st.floor) and PREVIEW.boss or PREVIEW.exit
	end
	return PREVIEW[room.roomType] or PREVIEW.combat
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

-- Combat Shrine (Risk of Rain 2): seal the room and summon a wave with two
-- guaranteed elites; clearing it pays out through SpecialRooms:TrialReward
function RoomController:StartTrial(player: Player, room)
	local st = active[player]
	if not st then return end
	local floor = st.floor
	room.cleared = false
	room.trial = true
	sealRoom(room)
	local pool = Enemies.poolForFloor(floor)
	local total = 0
	local count = math.min(12, 4 + math.floor(floor * 0.5))
	for i = 1, count do
		local sp = room.spawnPoints[((i - 1) % #room.spawnPoints) + 1]
		local e = services.EnemyService:Spawn(pool[math.random(1, #pool)], sp, floor, player.UserId, { forceElite = i <= 2 })
		if e then e:SetAttribute("RoomId", room.id); total += 1 end
	end
	room.enemyCount = total
	if total == 0 then
		room.cleared = true
		room.trial = nil
		unsealRoom(room)
	end
	Net:Get(Net.Names.Notify):FireClient(player, { text = "THE TRIAL BEGINS", rarity = "Epic" })
	RoomController:_pushMinimap(player)
end

local function enterRoom(player: Player, st, room)
	room.entered = true
	st.currentRoomId = room.id
	clearPreviews(st, room)

	if room.isSpawn then
		-- spawn room is safe; mark cleared, no seal
		room.cleared = true
		showPreviews(player, st, room)
		RoomController:_pushMinimap(player)
		return
	end
	RoomController:_pushMinimap(player)
	if room.roomType and room.roomType ~= "combat" then
		-- special room: no seal, no enemies; reveal its prop now that we're in
		room.cleared = true
		showPreviews(player, st, room)
		RoomController:_pushMinimap(player)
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
		}
		Net:Get(Net.Names.Notify):FireClient(player, {
			text = ROOM_TEXT[room.roomType] or "Approach and press E.", rarity = "Rare",
		})
		return
	end
	-- combat room: seal + spawn enemies
	-- if this is the exit room, reveal its door now (player has discovered it)
	if room.isExit and room.exitDoor then
		room.exitDoor.Transparency = 0.25
		room.exitDoor.Material = Enum.Material.Neon
		local dl = room.exitDoor:FindFirstChildOfClass("PointLight")
		if dl then dl.Enabled = true end
	end
	sealRoom(room)
	local n = spawnRoomEnemies(player, st, room)
	if n == 0 then
		-- empty room safety: immediately clear
		room.cleared = true
		unsealRoom(room)
	end
end

-- main per-player tick: detect room entry + exit-door use
local function tick(player: Player)
	local st = active[player]
	if not st then return end
	local root = Util.getRoot(player.Character)
	if not root then return end
	local pos = root.Position

	-- room entry detection (only enter a not-yet-entered room when inside its bounds)
	for _, room in st.floorData.rooms do
		if not room.entered and isInside(pos, room) then
			enterRoom(player, st, room)
			break
		end
	end

	-- exit door: if standing near a cleared exit room's door, descend
	local exitRoom = st.floorData.rooms[st.floorData.exitRoomId]
	if exitRoom and exitRoom.cleared and exitRoom.exitDoor then
		local d = (pos - exitRoom.exitDoor.Position).Magnitude
		local rs = services.RunManager:GetRunState(player)
		local final = rs and rs.Floor == GameConfig.FinalFloor and not rs.Endless
		if d <= 7 then
			if not final and rs and services.RunManager.isRestFloor(rs.Floor) then
				-- the rest site: keep going, or save the run and go to the lobby
				if not st.restAsked then
					st.restAsked = true
					services.RunManager:OfferRest(player)
				end
			elseif final then
				-- the last door: win, or keep going into the endless dark
				if not st.dawnAsked then
					st.dawnAsked = true
					services.RunManager:ReachDawn(player)
				end
			else
				RoomController:Stop(player)
				services.RunManager:AdvanceFloor(player)
			end
		elseif d > 14 then
			st.dawnAsked = nil -- walked away without choosing: ask again next time
			if st.restAsked then
				st.restAsked = nil
				if rs then rs.AwaitingRest = false end
			end
		end
	end
end

function RoomController:StartFloor(player: Player, floorData, floor: number)
	RoomController:Stop(player)

	-- a folder to hold barriers for easy cleanup
	for _, room in floorData.rooms do
		room._barrierFolder = floorData.model
		room.barriers = room.barriers or {}
		room.entered = false
		room.cleared = false
		room.signed = false
		room.known = false
	end

	local st = { floorData = floorData, currentRoomId = floorData.spawnRoomId, floor = floor }
	active[player] = st

	-- immediately "enter" the spawn room (safe)
	local spawnRoom = floorData.rooms[floorData.spawnRoomId]
	enterRoom(player, st, spawnRoom)

	st.loopConn = RunService.Heartbeat:Connect(function()
		local ok, err = pcall(tick, player)
		if not ok then warn("[RoomController] " .. tostring(err)) end
	end)

	RoomController:_pushMinimap(player)
end

function RoomController:Stop(player: Player)
	local st = active[player]
	if not st then return end
	if st.loopConn then st.loopConn:Disconnect() end
	active[player] = nil
end

-- enemies left in the room the player is currently standing in (for the HUD)
function RoomController:CurrentRoomEnemies(player: Player): number
	local st = active[player]
	if not st then return 0 end
	local room = st.floorData.rooms[st.currentRoomId]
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
	local room = st.floorData.rooms[st.currentRoomId]
	if not room or room.roomType == "combat" then return end

	-- must be near the pedestal
	local pedestal
	for _, d in st.floorData.model:GetChildren() do
		if d:GetAttribute("RoomId") == room.id and d:GetAttribute("InteractType") then
			pedestal = d; break
		end
	end
	if not pedestal then return end
	if (root.Position - pedestal.Position).Magnitude > 11 then
		Net:Get(Net.Names.Notify):FireClient(player, { text = "Move closer to interact.", rarity = "Common" })
		return
	end

	if room.roomType == "shop" then
		services.SpecialRooms:OpenShop(player, room, pedestal)
	elseif room.roomType == "treasure" then
		if room.used then
			Net:Get(Net.Names.Notify):FireClient(player, { text = "Already looted.", rarity = "Common" })
			return
		end
		room.used = true
		services.SpecialRooms:GiveTreasure(player, room, pedestal)
	elseif room.roomType == "chance" or room.roomType == "pact" or room.roomType == "cursed" or room.roomType == "trial" then
		services.SpecialRooms:UseShrine(player, room, pedestal)
	elseif room.roomType == "altar" then
		if room.used then
			Net:Get(Net.Names.Notify):FireClient(player, { text = "The altar is spent.", rarity = "Common" })
			return
		end
		room.used = true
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
				current = (id == st.currentRoomId),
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
	})
end

return RoomController
