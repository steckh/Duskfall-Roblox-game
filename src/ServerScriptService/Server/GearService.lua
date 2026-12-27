--!strict
-- GearService
-- Owns each profile's gear: the shared stash, every hero's worn loadout,
-- drops during runs, and the Smith (upgrade with Echoes, salvage for Echoes).
-- Profile shape: Gear = { Stash = { item... }, Equip = { [classId] = { [slot] = id } }, NextId = n }

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local Gear = require(ReplicatedStorage.Shared.Gear)
local Classes = require(ReplicatedStorage.Shared.Classes)
local Daily = require(ReplicatedStorage.Shared.Daily)
local Stairs = require(ReplicatedStorage.Shared.Stairs)

local GearService = {}
local services
local rng = Random.new()

local function gearOf(profile)
	local g = profile.Gear
	if type(g) ~= "table" then g = {}; profile.Gear = g end
	g.Stash = g.Stash or {}
	g.Equip = g.Equip or {}
	g.NextId = g.NextId or 1
	return g
end

local function find(g, id: string)
	for i, item in g.Stash do
		if item.id == id then return item, i end
	end
	return nil, nil
end

-- the items a hero is wearing, in slot order
function GearService:Worn(profile, classId: string): { any }
	local g = gearOf(profile)
	local loadout = g.Equip[classId] or {}
	local out = {}
	for _, slot in Gear.SLOTS do
		local id = loadout[slot]
		local item = id and find(g, id)
		if item then table.insert(out, item) end
	end
	return out
end

-- fold a hero's worn gear into a run's starting modifiers
function GearService:ApplyToRun(profile, classId: string, modifiers)
	local totals = Gear.totals(self:Worn(profile, classId))
	Gear.applyToModifiers(totals, modifiers)
end

-- "Helm=Iron:Rare;Chest=Leather:Epic" for the hero model's armor visuals
-- What each hero wears in a slot with no gear in it, so a class reads at a
-- glance (looks only: no stats). The client tints these "Class" pieces in the
-- hero's colour and adds the class extras (hats, robes, quiver...).
local OUTFITS = Gear.OUTFITS

function GearService:LookFor(profile, classId: string): string
	local parts = {}
	local filled = {}
	for _, item in self:Worn(profile, classId) do
		local base = Gear.BASES[item.base]
		if base then
			filled[base.Slot] = true
			table.insert(parts, ("%s=%s:%s:%s"):format(base.Slot, base.Look, item.rarity, item.set or ""))
		end
	end
	for slot, look in OUTFITS[classId] or {} do
		if not filled[slot] then table.insert(parts, ("%s=%s:Class:"):format(slot, look)) end
	end
	return table.concat(parts, ";")
end

local function publishLook(player: Player)
	if services.PlayerManager and services.PlayerManager.ApplyHeroLook then
		services.PlayerManager:ApplyHeroLook(player)
	end
end

-- worth less than the other: by rarity, then by how far it was upgraded, then by its stats
local function weaker(a, b): boolean
	local ra, rb = Gear.RANK[a.rarity] or 1, Gear.RANK[b.rarity] or 1
	if ra ~= rb then return ra < rb end
	local pa, pb = a.plus or 0, b.plus or 0
	if pa ~= pb then return pa < pb end
	return Gear.score(a) < Gear.score(b)
end

-- Put a new piece in the stash. A full stash melts its weakest piece that nobody
-- wears, which can be the new one itself unless `keep` (it was paid for).
-- Returns the piece, and the one that was melted for it with what it gave.
function GearService:Add(player: Player, item, keep: boolean?): (any, any, number?)
	local profile = services.DataService:Get(player)
	if not profile then return nil end
	local g = gearOf(profile)
	item.id = "g" .. g.NextId
	g.NextId += 1
	local melted, gave = nil, nil
	table.insert(g.Stash, item)
	if #g.Stash > Gear.STASH_CAP then
		local worn = {}
		for _, loadout in g.Equip do for _, id in loadout do worn[id] = true end end
		local worst, worstIdx = nil, nil
		for i, it in g.Stash do
			if not worn[it.id] and not (keep and it == item) and (not worst or weaker(it, worst)) then
				worst, worstIdx = it, i
			end
		end
		if worst and worstIdx then
			table.remove(g.Stash, worstIdx)
			melted, gave = worst, Gear.salvageValue(worst)
			profile.Echoes += gave
			if services.Analytics then services.Analytics:Echoes(player, gave, "Salvage", "AutoSalvage") end
		end
	end
	services.DataService:Discover(player, "Gear", item.base)
	if item.unique then services.DataService:Discover(player, "Uniques", item.unique) end
	if item.set then services.DataService:Discover(player, "Sets", item.set) end
	return item, melted, gave
end

local function tellMelted(player: Player, melted: any, gave: number?)
	if not melted then return end
	Net:Get(Net.Names.Notify):FireClient(player, {
		text = ("Your stash is full: %s was melted for %d Echoes."):format(Gear.nameOf(melted), gave or 0), rarity = "Common",
	})
end

-- a drop during a run: straight into the stash, announced
function GearService:Drop(player: Player, floor: number, minRank: number?)
	local luck = services.RunManager:OnDarkFloor(player) and Stairs.TUNE.GearLuck or nil
	local item, melted, gave = self:Add(player, Gear.roll(rng, floor, minRank, nil, luck))
	if not item then return end
	local runState = services.RunManager:GetRunState(player)
	if runState then runState.GearFound = (runState.GearFound or 0) + 1 end
	Net:Get(Net.Names.Notify):FireClient(player, {
		text = ("Gear found: %s %s"):format(item.rarity, Gear.nameOf(item)), rarity = item.rarity,
	})
	tellMelted(player, melted, gave)
end

-- roll for gear when a run's enemy dies
function GearService:OnKill(player: Player, floor: number, info)
	if info.isBoss then
		self:Drop(player, floor, 3)
	elseif info.isElite then
		if rng:NextNumber() < 0.3 then self:Drop(player, floor, 2) end
	elseif rng:NextNumber() < 0.035 then
		self:Drop(player, floor)
	end
end

local function sync(player: Player)
	services.PlayerManager:SyncProfile(player)
end

function GearService:Equip(player: Player, classId: string, id: string)
	if services.RunManager:GetRunState(player) then return end
	local profile = services.DataService:Get(player)
	if not profile or not Classes[classId] or not profile.UnlockedClasses[classId] then return end
	local g = gearOf(profile)
	local item = find(g, id)
	local base = item and Gear.BASES[item.base]
	if not base then return end
	g.Equip[classId] = g.Equip[classId] or {}
	g.Equip[classId][base.Slot] = id
	publishLook(player)
	sync(player)
end

function GearService:Unequip(player: Player, classId: string, slot: string)
	if services.RunManager:GetRunState(player) then return end
	local profile = services.DataService:Get(player)
	if not profile then return end
	local g = gearOf(profile)
	if g.Equip[classId] then g.Equip[classId][slot] = nil end
	publishLook(player)
	sync(player)
end

function GearService:Upgrade(player: Player, id: string)
	if services.RunManager:GetRunState(player) then return end
	local profile = services.DataService:Get(player)
	if not profile then return end
	local item = find(gearOf(profile), id)
	if not item then return end
	local cost = Gear.upgradeCost(item)
	if not cost then return end
	if profile.Echoes < cost then
		Net:Get(Net.Names.Notify):FireClient(player, { text = ("Need %d Echoes."):format(cost), rarity = "Common" })
		return
	end
	profile.Echoes -= cost
	if services.Analytics then services.Analytics:Echoes(player, -cost, "Upgrade", "GearUpgrade") end
	item.plus = (item.plus or 0) + 1
	Net:Get(Net.Names.Notify):FireClient(player, { text = "Forged: " .. Gear.nameOf(item), rarity = item.rarity })
	publishLook(player)
	sync(player)
end

function GearService:Salvage(player: Player, id: string)
	if services.RunManager:GetRunState(player) then return end
	local profile = services.DataService:Get(player)
	if not profile then return end
	local g = gearOf(profile)
	local item, idx = find(g, id)
	if not item or not idx then return end
	for _, loadout in g.Equip do
		for slot, wid in loadout do
			if wid == id then loadout[slot] = nil end
		end
	end
	table.remove(g.Stash, idx)
	local value = Gear.salvageValue(item)
	profile.Echoes += value
	if services.Analytics then services.Analytics:Echoes(player, value, "Salvage", "Salvage") end
	Net:Get(Net.Names.Notify):FireClient(player, { text = ("Salvaged %s for %d Echoes"):format(Gear.nameOf(item), value), rarity = "Common" })
	publishLook(player)
	sync(player)
end

-- put the strongest piece of the stash in every slot
function GearService:WearBest(player: Player, classId: string)
	if services.RunManager:GetRunState(player) then return end
	local profile = services.DataService:Get(player)
	if not profile or not Classes[classId] or not profile.UnlockedClasses[classId] then return end
	local g = gearOf(profile)
	local loadout = g.Equip[classId] or {}
	g.Equip[classId] = loadout
	local best, changed = {}, 0
	for _, item in g.Stash do
		local base = Gear.BASES[item.base]
		if base then
			local b = best[base.Slot]
			local score = Gear.score(item)
			-- a tie keeps what is worn
			if not b or score > b.score or (score == b.score and loadout[base.Slot] == item.id) then
				best[base.Slot] = { id = item.id, score = score }
			end
		end
	end
	for slot, b in best do
		if loadout[slot] ~= b.id then
			loadout[slot] = b.id
			changed += 1
		end
	end
	Net:Get(Net.Names.Notify):FireClient(player, {
		text = changed > 0 and ("%d %s changed for something better"):format(changed, changed == 1 and "piece" or "pieces") or "Already wearing the best you have", rarity = "Common",
	})
	publishLook(player)
	sync(player)
end

-- melt down every plain piece nobody wears (Gear.isSpare)
function GearService:SalvageSpares(player: Player)
	if services.RunManager:GetRunState(player) then return end
	local profile = services.DataService:Get(player)
	if not profile then return end
	local g = gearOf(profile)
	local worn = {}
	for _, loadout in g.Equip do for _, id in loadout do worn[id] = true end end
	local count, value = 0, 0
	for i = #g.Stash, 1, -1 do
		local item = g.Stash[i]
		if Gear.isSpare(item, worn) then
			count += 1
			value += Gear.salvageValue(item)
			table.remove(g.Stash, i)
		end
	end
	if count == 0 then return end
	profile.Echoes += value
	if services.Analytics then services.Analytics:Echoes(player, value, "Salvage", "Salvage") end
	Net:Get(Net.Names.Notify):FireClient(player, { text = ("Salvaged %d %s for %d Echoes"):format(count, count == 1 and "piece" or "pieces", value), rarity = "Common" })
	sync(player)
end

-- reroll a piece's bonus stats for Echoes
function GearService:Reforge(player: Player, id: string)
	if services.RunManager:GetRunState(player) then return end
	local profile = services.DataService:Get(player)
	if not profile then return end
	local item = find(gearOf(profile), id)
	if not item then return end
	local cost = Gear.reforgeCost(item)
	if not cost then return end
	if profile.Echoes < cost then
		Net:Get(Net.Names.Notify):FireClient(player, { text = ("Need %d Echoes."):format(cost), rarity = "Common" })
		return
	end
	profile.Echoes -= cost
	if services.Analytics then services.Analytics:Echoes(player, -cost, "Upgrade", "Reforge") end
	Gear.reforge(rng, item)
	Net:Get(Net.Names.Notify):FireClient(player, { text = "Reforged: " .. Gear.nameOf(item), rarity = item.rarity })
	sync(player)
end

-- the Smith's daily wares, with what this player already bought today
local function wares(player: Player, profile)
	local day = Daily.day()
	local bought = profile.SmithBought
	if type(bought) ~= "table" or bought.day ~= day then
		-- (his rack is laid out once a day: a new best floor shows in tomorrow's)
		bought = { day = day, ids = {}, best = profile.BestFloor or 0 }
		profile.SmithBought = bought
	end
	local list = Gear.waresFor(day, player.UserId, bought.best or profile.BestFloor or 0)
	for _, item in list do item.sold = bought.ids[item.id] == true end
	return list
end

function GearService:Buy(player: Player, wareId: string)
	if services.RunManager:GetRunState(player) then return end
	local profile = services.DataService:Get(player)
	if not profile then return end
	for _, item in wares(player, profile) do
		if item.id == wareId and not item.sold then
			local price = Gear.price(item)
			if profile.Echoes < price then
				Net:Get(Net.Names.Notify):FireClient(player, { text = ("Need %d Echoes."):format(price), rarity = "Common" })
				return
			end
			profile.Echoes -= price
			if services.Analytics then services.Analytics:Echoes(player, -price, "Shop", "SmithWare") end
			profile.SmithBought.ids[wareId] = true
			item.id, item.sold = nil, nil
			local added, melted, gave = self:Add(player, item, true)
			Net:Get(Net.Names.Notify):FireClient(player, { text = "Bought: " .. Gear.nameOf(added), rarity = added.rarity })
			tellMelted(player, melted, gave)
			sync(player)
			return
		end
	end
	-- not on the rack (any more): show them what is
	Net:Get(Net.Names.Notify):FireClient(player, { text = "The Smith has laid out new wares.", rarity = "Common" })
	sync(player)
end

-- what the client's Gear screen needs
function GearService:Payload(player: Player, profile)
	local g = gearOf(profile)
	return {
		stash = g.Stash, equip = g.Equip, wares = wares(player, profile),
		waresReset = Daily.secondsLeft(),
	}
end

function GearService:Init(s)
	services = s
	Net:Get(Net.Names.GearAction).OnServerEvent:Connect(function(player, action, a, b)
		if typeof(action) ~= "string" then return end
		if services.RunManager:UpgradesLocked(player) then return end
		if action == "equip" and typeof(a) == "string" and typeof(b) == "string" then
			GearService:Equip(player, a, b)
		elseif action == "unequip" and typeof(a) == "string" and typeof(b) == "string" then
			GearService:Unequip(player, a, b)
		elseif action == "upgrade" and typeof(a) == "string" then
			GearService:Upgrade(player, a)
		elseif action == "salvage" and typeof(a) == "string" then
			GearService:Salvage(player, a)
		elseif action == "best" and typeof(a) == "string" then
			GearService:WearBest(player, a)
		elseif action == "spares" then
			GearService:SalvageSpares(player)
		elseif action == "reforge" and typeof(a) == "string" then
			GearService:Reforge(player, a)
		elseif action == "buy" and typeof(a) == "string" then
			GearService:Buy(player, a)
		end
	end)
end

return GearService
