--!strict
-- ShadeService
-- Shades of fallen heroes. A hero who dies on floor 4 or deeper leaves one: a
-- small record on their profile, and a copy in a store of its own that their
-- friends' servers can read. In a later run it waits in a side room on the floor
-- where they fell; beating it wins back half the gold it carried and a piece of
-- gear. Where nobody's own shade waits, a friend's may.
--
-- One shade a run at most, never in a Daily Descent (which is the same for
-- everyone). RunManager says when a hero dies and when a floor is ready;
-- RoomController spawns the shade with its room. The Haunted pact adds nameless
-- ones (PactRules:Haunt; room.shade.made), which pay less.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Net = require(ReplicatedStorage.Shared.Net)
local Shades = require(ReplicatedStorage.Shared.Shades)
local ServerEvents = require(script.Parent.ServerEvents)

local ShadeService = {}
local services

local STORE = GameConfig.StorePrefix .. "Shades_v1"
local LOOK_UP = 12      -- friends looked up when a hero first starts a run here
local LIST_PAGES = 4    -- of their friends list
local KEEP = 30         -- friends known to have left a shade, remembered for next time
local SPARE = 25        -- reads always left for saves and everything else

type Kin = { id: string, name: string, rec: Shades.Record }
local kin: { [Player]: { Kin } } = {} -- friends' shades, once looked up

local function store(): any
	local ok, s = pcall(function() return DataStoreService:GetDataStore(STORE) end)
	return ok and s or nil
end

-- which friends left one, and which of theirs this hero has beaten (its `at`)
local function beatenOf(profile: any): { [string]: number }
	if type(profile.Kin) ~= "table" then profile.Kin = {} end
	return profile.Kin
end

-- ===== leaving one =========================================================

-- the hero is dead; what they were goes into the dark. Returns the floor it
-- will wait on, or nil when they left none.
function ShadeService:Remember(player: Player, runState: any): number?
	local profile = services.DataService:Get(player)
	local char = player.Character
	if not profile or runState.Daily or runState.Contest then return nil end
	local rec = Shades.clean({
		class = runState.ClassId, weapon = runState.WeaponId, floor = runState.Floor, gold = runState.Gold, at = os.time(),
		look = char and char:GetAttribute("HeroLook"), gear = char and char:GetAttribute("GearLook"),
	})
	if not rec then return nil end
	profile.Shade = rec
	-- (a temp profile must not write over the real one's shade)
	if profile._canSave then
		task.spawn(function()
			local s = store()
			if s then pcall(function() s:SetAsync("u_" .. player.UserId, rec) end) end
		end)
	end
	return rec.floor
end

-- ===== friends' shades =====================================================

local function lookUp(player: Player)
	local profile = services.DataService:Get(player)
	local s = store()
	if kin[player] or not profile or not s then return end
	local found: { Kin } = {}
	kin[player] = found
	local names: { [string]: string } = {}
	local order: { string } = {}
	pcall(function()
		local pages = Players:GetFriendsAsync(player.UserId)
		for page = 1, LIST_PAGES do
			for _, f in pages:GetCurrentPage() do
				local id = tostring(f.Id)
				if not names[id] then
					names[id] = f.DisplayName or f.Username
					table.insert(order, id)
				end
			end
			if pages.IsFinished or page == LIST_PAGES then break end
			pages:AdvanceToNextPageAsync()
		end
	end)
	-- those who left one before come first, then others by chance, so over a few
	-- sessions everyone who plays is found
	local beaten = beatenOf(profile)
	local rank: { [string]: number } = {}
	for _, id in order do rank[id] = (beaten[id] and 0 or 1) + math.random() end
	table.sort(order, function(a, b) return rank[a] < rank[b] end)
	for i = 1, math.min(LOOK_UP, #order) do
		if not player.Parent then return end
		if DataStoreService:GetRequestBudgetForRequestType(Enum.DataStoreRequestType.GetAsync) < SPARE then break end
		local id = order[i]
		local ok, raw = pcall(function() return s:GetAsync("u_" .. id) end)
		local rec = ok and Shades.clean(raw) or nil
		if rec then
			table.insert(found, { id = id, name = names[id], rec = rec })
			local known = 0
			for _ in beaten do known += 1 end
			if not beaten[id] and known < KEEP then beaten[id] = 0 end
		end
		task.wait(0.25)
	end
end

-- ===== meeting one =========================================================

local function pickRoom(floorData: any): any
	local rooms = {}
	for _, room in floorData.rooms do
		if not room.isSpawn and not room.isExit and not room.goal and (room.roomType == nil or room.roomType == "combat") then
			table.insert(rooms, room)
		end
	end
	return #rooms > 0 and rooms[math.random(#rooms)] or nil
end

-- A floor is ready and nobody walks it yet: does a shade wait here? Sets
-- room.shade = { rec, name, label, userId, kinOf }, which RoomController reads.
function ShadeService:Place(members: { Player }, floorData: any, floor: number)
	if floor < Shades.FIRST_FLOOR then return end
	for _, p in members do
		local rs = services.RunManager:GetRunState(p)
		if not rs or rs.Daily or rs.Contest or rs.ShadeMet then return end
	end
	local room = pickRoom(floorData)
	if not room then return end
	for _, p in members do
		local profile = services.DataService:Get(p)
		local rec = profile and Shades.clean(profile.Shade)
		if rec and floor >= rec.floor and floor <= rec.floor + Shades.LATE then
			room.shade = { rec = rec, userId = p.UserId, name = p.DisplayName .. "'s Shade",
				label = #members == 1 and "Your Shade" or p.DisplayName .. "'s Shade" }
			return
		end
	end
	local choices = {}
	for _, p in members do
		local profile = services.DataService:Get(p)
		if not profile then continue end
		local beaten = beatenOf(profile)
		for _, k in kin[p] or {} do
			if math.abs(k.rec.floor - floor) <= Shades.FRIEND_REACH and beaten[k.id] ~= k.rec.at then
				table.insert(choices, k)
			end
		end
	end
	if #choices == 0 or math.random() >= Shades.FRIEND_CHANCE then return end
	local k = choices[math.random(#choices)]
	room.shade = { rec = k.rec, kinId = k.id, name = k.name .. "'s Shade", label = k.name .. "'s Shade" }
end

local function dress(model: Model, shade: any)
	local body = model.PrimaryPart :: BasePart
	local def = shade.def
	local plate = Instance.new("BillboardGui")
	plate.Name = "ShadeTag"
	plate.Size = UDim2.fromOffset(260, 42)
	plate.StudsOffset = Vector3.new(0, def.Size.Y / 2 + 2.4, 0)
	plate.MaxDistance = 90
	plate.LightInfluence = 0
	for i, text in { def.Name, shade.line or ("fell on floor %d"):format(shade.rec.floor) } do
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Position = UDim2.fromOffset(0, i == 1 and 0 or 22)
		label.Size = UDim2.new(1, 0, 0, i == 1 and 22 or 18)
		label.Font = i == 1 and Enum.Font.GothamBold or Enum.Font.GothamMedium
		label.TextSize = i == 1 and 17 or 13
		label.TextColor3 = i == 1 and Shades.COLOR or Color3.fromRGB(206, 198, 224)
		label.TextStrokeTransparency = 0.35
		label.Text = text
		label.Parent = plate
	end
	plate.Parent = body
	local smoke = Instance.new("ParticleEmitter")
	smoke.Name = "ShadeSmoke"
	smoke.Texture = "rbxasset://textures/particles/smoke_main.dds"
	smoke.Color = ColorSequence.new(Color3.fromRGB(84, 58, 140), Color3.fromRGB(26, 18, 44))
	smoke.LightEmission = 0.25
	smoke.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.9), NumberSequenceKeypoint.new(1, 2.4) })
	smoke.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.7), NumberSequenceKeypoint.new(1, 1) })
	smoke.Lifetime = NumberRange.new(0.8, 1.4)
	smoke.Rate = 12
	smoke.Speed = NumberRange.new(0.5, 1.5)
	smoke.Acceleration = Vector3.new(0, 2, 0)
	smoke.Parent = body
	local light = Instance.new("PointLight")
	light.Name = "ShadeLight"
	light.Color = Shades.COLOR
	light.Brightness = 1.1
	light.Range = 14
	light.Parent = body
end
ShadeService.Dress = dress -- (the shade that guards a camp, see CampRaids)

-- the room's fight begins: put its shade in it
function ShadeService:Spawn(room: any, floor: number, runId: number): Model?
	local shade = room.shade
	if not shade then return nil end
	local rec = shade.rec :: Shades.Record
	local def = Shades.foe(rec, shade.name, floor)
	shade.def = def
	local model = services.EnemyService:Spawn("Shade", room.center + Vector3.new(0, 3, 0), floor, runId, { noElite = true, def = def })
	if not model then return nil end
	dress(model, shade)
	model:SetAttribute("ShadeRoom", room.id)
	for _, p in services.RunManager:MembersOf(runId) do
		local rs = services.RunManager:GetRunState(p)
		if rs and not shade.made then rs.ShadeMet = floor end
		local mine = shade.userId == p.UserId
		Net:Get(Net.Names.Notify):FireClient(p, {
			text = mine and "<b>Your shade</b> waits here. It remembers how you fought."
				or ("<b>%s</b> waits here."):format(shade.name),
			rarity = "Epic",
		})
	end
	return model
end

-- beaten: gold for the run, gear for each hero, and the record is settled
local function onFallen(model: Model)
	local roomId = model:GetAttribute("ShadeRoom")
	if not roomId then return end
	local runId = model:GetAttribute("RunOwnerUserId") :: number
	local members = services.RunManager:MembersOf(runId)
	local first = members[1] and services.RunManager:GetRunState(members[1])
	local room = first and first.Floor_ and first.Floor_.rooms[roomId]
	local shade = room and room.shade
	if not shade or shade.beaten then return end
	shade.beaten = true
	local floor = first.Floor
	local at = model.PrimaryPart and model.PrimaryPart.Position or room.center
	local gold = Shades.purse(shade.rec, floor, shade.userId ~= nil)
	if shade.made then gold = math.floor(gold * Shades.MADE_PAY) end
	services.DropService:SpawnDrops(runId, at, gold, false)
	for _, p in members do
		local profile = services.DataService:Get(p)
		local mine = shade.userId == p.UserId
		if profile and mine and type(profile.Shade) == "table" and profile.Shade.at == shade.rec.at then profile.Shade = nil end
		if profile and shade.kinId then beatenOf(profile)[shade.kinId] = shade.rec.at end
		services.FeatService:Shade(p, mine, shade.kinId ~= nil)
		if not shade.made then services.GearService:Drop(p, floor, mine and 3 or 2) end
		Net:Get(Net.Names.Notify):FireClient(p, {
			text = mine and ("Your shade is laid to rest. You take back <b>%d gold</b>."):format(gold)
				or ("<b>%s</b> is laid to rest. It leaves <b>%d gold</b>."):format(shade.name, gold),
			rarity = "Legendary",
		})
	end
end

-- for tests: a friend's shade without a friend
function ShadeService:_addKin(player: Player, id: string, name: string, raw: any)
	kin[player] = kin[player] or {}
	local rec = Shades.clean(raw)
	if rec then table.insert(kin[player], { id = id, name = name, rec = rec }) end
end

function ShadeService:Init(s)
	services = s
	ServerEvents.EnemyDied:Connect(onFallen)
	ServerEvents.RunStarted:Connect(function(player) task.spawn(lookUp, player) end)
	Players.PlayerRemoving:Connect(function(player) kin[player] = nil end)
end

return ShadeService
