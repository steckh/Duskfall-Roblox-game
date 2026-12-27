--!strict
-- StrangerService
-- The travellers of Shared/Strangers: puts one in every "stranger" room, shows a
-- hero their two offers, does what was agreed, and keeps count of the promises
-- (errands) and favors a hero carries from floor to floor.
--
-- In the run's state: Errands { { id, deal, task, left, of, by } } and Favors
-- { { field, op, n, by } }, both saved with a run; `by` is the last floor they
-- hold on. In a party everyone deals for themselves; only the Prisoner's fight is
-- everyone's, and so is what it pays.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local Strangers = require(ReplicatedStorage.Shared.Strangers)
local Util = require(ReplicatedStorage.Shared.Util)
local Weapons = require(ReplicatedStorage.Shared.Weapons)
local CastleFolk = require(script.Parent.CastleFolk)
local ServerEvents = require(script.Parent.ServerEvents)

local StrangerService = {}
local services

-- how each thing sits in the hand
local GRIP: { [string]: CFrame } = {
	Tome = CFrame.new(-0.1, -0.1, -0.15), Lantern = CFrame.new(0, -0.7, -0.1), LootSack = CFrame.new(0, -0.8, -0.1),
	Sword = CFrame.new(0, -1.5, 0) * CFrame.Angles(math.rad(180), 0, 0), Mace = CFrame.new(0, -0.9, 0) * CFrame.Angles(math.rad(180), 0, 0),
}
local REACH = 14 -- how near a hero has to stay to close a deal

local function tell(player: Player, text: string, rarity: string?)
	Net:Get(Net.Names.Notify):FireClient(player, { text = text, rarity = rarity or "Rare" })
end

-- floor-one coins in this floor's money
local function goldOn(rs: any): (number) -> number
	return function(n: number): number return services.SpecialRooms.Price(rs, n) end
end

-- ===== the traveller in the room =====

local function find(folder: string, name: string): Instance?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local f = assets and assets:FindFirstChild(folder)
	return f and f:FindFirstChild(name)
end

-- something of theirs on the ground beside them
local function lay(model: Model, name: string, at: Vector3, turn: number, size: number)
	local found = find("Props", name)
	if not found then return end
	local thing = found:Clone()
	local m: Model
	if thing:IsA("Model") then m = thing else
		m = Instance.new("Model")
		thing.Parent = m
	end
	local _, box = m:GetBoundingBox()
	m:ScaleTo(m:GetScale() * size / math.max(box.X, box.Y, box.Z))
	local cf, now = m:GetBoundingBox()
	m:PivotTo(CFrame.new(at + Vector3.new(0, now.Y / 2, 0)) * CFrame.Angles(0, turn, 0) * cf:ToObjectSpace(m:GetPivot()))
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then d.Anchored, d.CanTouch, d.CollisionGroup = true, false, "LowDecor" end
	end
	m.Name = "StrangerThing"
	m.Parent = model
end

local function place(floorData: any, floor: number, seed: number)
	local model = floorData.model
	if not model then return end
	for _, room in floorData.rooms do
		if room.roomType ~= "stranger" then continue end
		local who = Strangers.pick(seed, floor)
		room.stranger = who.Id
		local body = find("Heroes", who.Body)
		local at = room.center + Vector3.new(0, 1.5, 0)
		-- the spot that answers the interact key, body or no body
		local spot = Instance.new("Part")
		spot.Name = "Interactable"
		spot.Size, spot.Position = Vector3.new(4, 5, 4), at + Vector3.new(0, 3, 0)
		spot.Anchored, spot.CanCollide, spot.CanQuery, spot.CanTouch, spot.Transparency = true, false, false, false, 1
		spot:SetAttribute("RoomId", room.id)
		spot:SetAttribute("InteractType", "stranger")
		local lamp = Instance.new("PointLight")
		lamp.Color, lamp.Brightness, lamp.Range, lamp.Shadows, lamp.Parent = who.Color:Lerp(Color3.fromRGB(255, 214, 170), 0.5), 1.1, 22, false, spot
		spot.Parent = model

		if body then
			local npc = body:Clone() :: Model
			local root = npc:FindFirstChild("HumanoidRootPart") :: BasePart
			root.PivotOffset = CFrame.identity
			local feet = (npc:GetAttribute("Feet") :: number?) or -3
			-- they face the way in that is nearest the start
			local way: Vector3? = nil
			for _, dw in room.doorways or {} do
				local c = room.doorCenters and room.doorCenters[dw.dir]
				if c and (not way or dw.toId < (room.wayId or math.huge)) then way, room.wayId = c, dw.toId end
			end
			local stand = at - Vector3.new(0, feet, 0)
			local look = way and Vector3.new(way.X, stand.Y, way.Z) or stand + Vector3.zAxis
			npc:PivotTo(CFrame.lookAt(stand, look))
			for _, d in npc:GetDescendants() do
				if d:IsA("BasePart") then d.CanCollide, d.CanTouch, d.CanQuery, d.CastShadow = false, false, false, false end
			end
			root.Anchored = true
			-- worn cloth of their own, so nobody takes them for a hero (only the part
			-- of the texture that is marked as cloth takes it: see Client/HeroBody)
			for _, d in npc:GetChildren() do
				local cloth = d:FindFirstChildOfClass("SurfaceAppearance")
				if cloth and cloth.AlphaMode == Enum.AlphaMode.TintMask then cloth.Color = who.Cloth end
				if d.Name == "Fold" and d:IsA("BasePart") then d.Color = who.Cloth:Lerp(Color3.new(), 0.5) end
			end
			if who.Held then CastleFolk.carry(npc, who.Held[1], who.Held[2], who.Held[3], who.Held[4], GRIP[who.Held[3]] or CFrame.identity) end
			local head = npc:FindFirstChild("Head") :: BasePart
			local bb = Instance.new("BillboardGui")
			bb.Name, bb.Size, bb.StudsOffset, bb.MaxDistance = "Who", UDim2.fromOffset(260, 56), Vector3.new(0, 2.2, 0), 60
			bb.Adornee, bb.Parent = head, head
			for i, text in { who.Name, "[E] Talk" } do
				local l = Instance.new("TextLabel")
				l.BackgroundTransparency, l.Position, l.Size = 1, UDim2.fromScale(0, (i - 1) * 0.56), UDim2.fromScale(1, i == 1 and 0.56 or 0.4)
				l.Font, l.TextSize, l.TextStrokeTransparency = i == 1 and Enum.Font.Fondamento or Enum.Font.GothamMedium, i == 1 and 26 or 15, 0.3
				l.TextColor3 = i == 1 and who.Color:Lerp(Color3.new(1, 1, 1), 0.25) or Color3.fromRGB(235, 228, 215)
				l.Text, l.Name, l.Parent = text, i == 1 and "Title" or "Hint", bb
			end
			npc.Name = "Stranger_" .. who.Id
			npc.Parent = model
			room.strangerBody = npc
			CollectionService:AddTag(npc, "CastleFolk") -- (so they breathe and look at you: Client/HubLife)
			if who.Prop then
				lay(model, who.Prop, at + npc:GetPivot().RightVector * 4.2 + npc:GetPivot().LookVector * -1, 0.5, who.Prop == "LogSeat" and 3.6 or 2.6)
			end
		end
	end
end

-- called by RunManager once the floor stands in the world (which must go on without them)
function StrangerService:Place(floorData: any, floor: number, seed: number)
	local ok, err = pcall(place, floorData, floor, seed)
	if not ok then warn("[StrangerService] not placed: " .. tostring(err)) end
end

-- ===== what an effect does =====

local function mend(rs: any)
	services.RunManager:DeriveStats(rs)
end

-- change one of the run's modifiers for good, or take that change back
local function shift(player: Player, rs: any, field: string, op: string, n: number, undo: boolean?)
	services.PathService:Bare(player, rs, function()
		local m = rs.Modifiers
		if op == "x" then m[field] = (m[field] or 1) * (undo and 1 / n or n) else m[field] = (m[field] or 0) + (undo and -n or n) end
	end)
	mend(rs)
end

local function gold(player: Player, rs: any, n: number)
	rs.Gold = math.max(0, rs.Gold + n)
	services.RunManager:PushHUD(player)
end

-- why this hero can't pay, or nil
local function short(player: Player, rs: any, deal: Strangers.Deal): string?
	for _, e in deal.Cost do
		if e.kind == "gold" and rs.Gold < goldOn(rs)(e.n or 0) then return "Not enough gold" end
		if e.kind == "health" then
			local hum = Util.getHumanoid(player.Character)
			if not hum or hum.Health <= hum.MaxHealth * ((e.n or 0) + 0.05) then return "Too little health" end
		end
		if e.kind == "fight" and (services.CampRaids:Active(player) or services.RoomController:FightOn(player)) then return "Not while another fight goes on" end
		if e.kind == "fast" and rs.Fasting then return "You are fasting already" end
	end
	for _, e in deal.Gain do
		if e.kind == "heal" then
			local hum = Util.getHumanoid(player.Character)
			if not hum or hum.Health >= hum.MaxHealth then return "You are not hurt" end
		end
		if e.kind == "errand" then
			for _, o in rs.Errands or {} do if o.task == e.task then return "You have a promise like it to keep" end end
		end
	end
	return nil
end

local DO: { [string]: (Player, any, any, any) -> () } = {
	gold = function(player, rs, e) gold(player, rs, goldOn(rs)(e.n)) end,
	heal = function(player, _rs, e)
		local hum = Util.getHumanoid(player.Character)
		if hum and hum.Health > 0 then hum.Health = math.min(hum.MaxHealth, hum.Health + hum.MaxHealth * e.n) end
	end,
	boon = function(player, rs, e)
		local boon = services.SpecialRooms.PickBoons(rs, 1, e.n)[1] or services.SpecialRooms.PickBoons(rs, 1, 2)[1]
		services.UpgradeService:Grant(player, rs, boon and boon.Id or "GoldCache", "A gift")
	end,
	gear = function(player, rs, e) services.GearService:Drop(player, rs.Floor or 1, e.n) end,
	weapon = function(player, rs, e)
		local id = nil
		for _ = 1, 8 do -- (not the one they hold)
			id = Weapons.classDropId(rs.ClassId, math.min(5, Weapons.dropRank(rs.Floor or 1, false) + e.n))
			if id ~= rs.WeaponId then break end
		end
		if not id then return end
		services.RunManager:AddWeapon(player, rs.ClassId, id)
		services.RunManager:EquipWeapon(player, id)
		tell(player, ("<b>%s</b> is yours."):format(Weapons[id].Name), Weapons[id].Rarity)
	end,
	rerolls = function(player, rs, e)
		rs.Rerolls = (rs.Rerolls or 0) + e.n
		services.RunManager:PushHUD(player)
	end,
	map = function(player)
		services.RunManager:NotePaid(player, "map") -- (still theirs if they leave the game and come back)
		services.RoomController:ShowMap(player)
	end,
	mod = function(player, rs, e) shift(player, rs, e.field, e.op, e.n) end,
	favor = function(player, rs, e)
		rs.Favors = rs.Favors or {}
		table.insert(rs.Favors, { field = e.field, op = e.op, n = e.n, by = rs.Floor + e.floors - 1, text = e.text })
		shift(player, rs, e.field, e.op, e.n)
	end,
	errand = function(_player, rs, e, from)
		rs.Errands = rs.Errands or {}
		table.insert(rs.Errands, { id = from.id, deal = from.deal, task = e.task, left = e.n, of = e.n, by = rs.Floor + e.floors - 1 })
	end,
	-- (the trial of the Combat Shrine, prize and all: SpecialRooms:TrialReward)
	fight = function(player, _rs, _e, from)
		from.room.trialPos = from.room.center + Vector3.new(0, 3, 0)
		services.RoomController:StartTrial(player, from.room)
	end,
	fast = function(_player, rs) rs.Fasting = true end,
}
local TAKE: { [string]: (Player, any, any, any) -> () } = {
	gold = function(player, rs, e) gold(player, rs, -goldOn(rs)(e.n)) end,
	health = function(player, _rs, e)
		local hum = Util.getHumanoid(player.Character)
		if hum and hum.Health > 0 then hum.Health = math.max(1, hum.Health - hum.MaxHealth * e.n) end
	end,
	maxHealth = function(player, rs, e) shift(player, rs, "MaxHealthMult", "x", 1 - e.n) end,
	favor = DO.favor, fight = DO.fight, fast = DO.fast,
}

-- ===== the talk =====

local function errandOf(o: any): any
	local who = Strangers.ById[o.id]
	local deal = who and who.Deals[o.deal]
	for _, e in deal and deal.Gain or {} do if e.kind == "errand" then return e, who end end
	return nil
end

-- the promises and favors a hero carries, for their build sheet
local function carried(rs: any): { any }
	local out = {}
	for _, o in rs.Errands or {} do
		local e, who = errandOf(o)
		if e then
			table.insert(out, { name = who.Name, color = who.Color, text = ("%s. %d of %d so far."):format(
				Strangers.task(e, o.by - (e.floors or 1) + 1), o.of - o.left, o.of) })
		end
	end
	for _, f in rs.Favors or {} do
		table.insert(out, { name = "A stranger's favor", text = ("%s, through floor %d."):format(tostring(f.text), f.by) })
	end
	if rs.Fasting then table.insert(out, { name = "Fasting", text = "No healing on the next stair down." }) end
	return out
end
function StrangerService:Sync(player: Player)
	local rs = services.RunManager:GetRunState(player)
	if rs then Net:Get(Net.Names.StrangerTalk):FireClient(player, { carried = carried(rs) }) end
end

local function dealt(player: Player, room: any): boolean
	return services.RunManager:Paid(player, "room" .. room.id) or room.fought == true
end

function StrangerService:Talk(player: Player, room: any)
	local rs = services.RunManager:GetRunState(player)
	local who = Strangers.ById[room.stranger or ""]
	if not rs or not who then return end
	if dealt(player, room) then
		tell(player, ("<b>%s</b> nods. Your business is done."):format(who.Name), "Common")
		return
	end
	local floor = rs.Floor or 1
	local coins = goldOn(rs)
	local deals = {}
	for i, d in who.Deals do
		local give, get, promise = {}, {}, false
		for _, e in d.Cost do table.insert(give, Strangers.words(e, floor, coins)) end
		for _, e in d.Gain do
			if e.kind == "errand" then
				promise = true
				table.insert(give, Strangers.words(e, floor, coins))
				table.insert(get, Strangers.words(e.reward, floor, coins))
			else
				table.insert(get, Strangers.words(e, floor, coins))
			end
		end
		deals[i] = { title = d.Title, promise = promise, give = table.concat(give, "\n"), get = table.concat(get, "\n"), no = short(player, rs, d) }
	end
	Net:Get(Net.Names.StrangerTalk):FireClient(player, {
		id = who.Id, line = who.Lines[(floor + room.id) % #who.Lines + 1], gold = rs.Gold, deals = deals,
	})
end

-- a hero takes offer `n` of the stranger they stand with
function StrangerService:Take(player: Player, n: number)
	local rs = services.RunManager:GetRunState(player)
	local room = services.RoomController:RoomHere(player)
	if not rs or rs.Downed or not room or room.roomType ~= "stranger" then return end
	local who = Strangers.ById[room.stranger or ""]
	local deal = who and who.Deals[n]
	local root = Util.getRoot(player.Character)
	if not deal or not root or not room.cleared or dealt(player, room) then return end
	if Util.flatDistance(root.Position, room.center) > REACH then
		tell(player, "Move closer to talk.", "Common")
		return
	end
	local no = short(player, rs, deal)
	if no then tell(player, no .. ".", "Common") return end

	local fight = false
	for _, e in deal.Cost do fight = fight or e.kind == "fight" end
	-- (a fight is only settled once it is won, by SpecialRooms:TrialReward: whoever
	-- drops out of the game in the middle of it may start it again)
	if not fight then services.RunManager:NotePaid(player, "room" .. room.id) end
	services.FeatService:Stranger(player, who.Id)
	local from = { id = who.Id, deal = n, room = room }
	for _, e in deal.Cost do
		TAKE[e.kind](player, rs, e, from)
	end
	-- (what a fight pays comes at its end)
	if fight then
		room.fought = true
		-- nobody fights from behind a window
		for _, p in services.RunManager:Members(player) do Net:Get(Net.Names.StrangerTalk):FireClient(p, { over = true }) end
	else
		room.settled = room.settled or {}
		room.settled[player] = true
		for _, e in deal.Gain do DO[e.kind](player, rs, e, from) end
	end
	local head = room.strangerBody and room.strangerBody:FindFirstChild("Head")
	services.CombatService.PlayNear(room.center, { name = "Summon", cframe = CFrame.new(room.center + Vector3.new(0, 1.6, 0)), color = who.Color })
	tell(player, ("<b>%s</b>: %s"):format(who.Name, deal.Done), "Rare")
	if head and (fight or not services.RunManager:IsCoop(player)) then
		local bb = head:FindFirstChild("Who")
		local hint = bb and bb:FindFirstChild("Hint") :: TextLabel?
		if hint then hint.Text = "" end
	end
	if services.BountyService then
		for _, p in fight and services.RunManager:Members(player) or { player } do
			if not fight or not (room.settled and room.settled[p]) then services.BountyService:RoomOpened(p) end
		end
	end
	services.RunManager:PushHUD(player)
	StrangerService:Sync(player)
end

-- ===== promises =====

local function settle(player: Player, rs: any, i: number, kept: boolean)
	local o = table.remove(rs.Errands, i)
	local e, who = errandOf(o)
	if not e then return end
	if kept or e.fail then services.FeatService:Promise(player, kept) end
	if kept then
		tell(player, ("A promise kept. <b>%s</b> pays what was agreed."):format(who.Name), "Legendary")
		DO[e.reward.kind](player, rs, e.reward, { id = o.id, deal = o.deal })
	elseif e.fail then
		tell(player, ("A promise broken. <b>%s</b> takes what was agreed."):format(who.Name), "Epic")
		TAKE[e.fail.kind](player, rs, e.fail, { id = o.id, deal = o.deal })
	else
		tell(player, ("Too late for <b>%s</b>. The promise lapses."):format(who.Name), "Common")
	end
	StrangerService:Sync(player)
end

local function step(player: Player, rs: any, i: number)
	local o = rs.Errands[i]
	o.left -= 1
	if o.left <= 0 then settle(player, rs, i, true) return end
	-- a word now and then
	local e, who = errandOf(o)
	if e and (o.task == "tall" or o.left == math.floor(o.of / 2) or o.left == 5) then
		tell(player, ("%s: %d of %d."):format(who.Name, o.of - o.left, o.of), "Uncommon")
	end
	StrangerService:Sync(player)
end

local function each(rs: any, task: string, fn: (number) -> ())
	for i = #(rs.Errands or {}), 1, -1 do
		if rs.Errands[i] and rs.Errands[i].task == task then fn(i) end
	end
end

-- a fight was won (RoomController); `hurt` a hero who is on the ground
function StrangerService:RoomCleared(player: Player)
	local rs = services.RunManager:GetRunState(player)
	if not rs or not rs.Errands then return end
	each(rs, "tall", function(i)
		local hum = Util.getHumanoid(player.Character)
		if hum and not rs.Downed and hum.Health >= hum.MaxHealth * Strangers.HALF then step(player, rs, i) else settle(player, rs, i, false) end
	end)
end

-- does this hero go down the next stair unhealed? (once)
function StrangerService:Fasts(rs: any): boolean
	if not rs.Fasting then return false end
	rs.Fasting = nil
	return true
end

function StrangerService:Init(s)
	services = s
	ServerEvents.EnemyDied:Connect(function(enemy)
		for _, p in enemy and services.RunManager:MembersOf(enemy:GetAttribute("RunOwnerUserId")) or {} do
			local rs = services.RunManager:GetRunState(p)
			if rs and rs.Errands then each(rs, "kills", function(i) step(p, rs, i) end) end
		end
	end)
	-- what was promised for a floor ends with it
	ServerEvents.FloorReached:Connect(function(player, floor)
		local rs = services.RunManager:GetRunState(player)
		if not rs then return end
		for i = #(rs.Errands or {}), 1, -1 do
			if rs.Errands[i].by < floor then settle(player, rs, i, false) end
		end
		for i = #(rs.Favors or {}), 1, -1 do
			local f = rs.Favors[i]
			if f.by < floor then
				table.remove(rs.Favors, i)
				shift(player, rs, f.field, f.op, f.n, true)
				tell(player, "A stranger's favor wears off.", "Common")
			end
		end
		StrangerService:Sync(player)
	end)
end

return StrangerService
