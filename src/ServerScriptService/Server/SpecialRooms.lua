--!strict
-- SpecialRooms
-- Logic for non-combat rooms:
--   * Shop    : spend run GOLD on boons, a weapon, potions and a heal. Each
--               room's stock is rolled once (and can be rerolled for gold).
--   * Treasure: a free boon pick + a burst of gold/health orbs.
--   * Altar   : one-time choice — heal to full OR a permanent run boon.
--
-- Shops open a client panel (OpenShop remote) and purchases come back via
-- BuyShopItem. Treasure/altar resolve immediately on the server and notify.
-- All effects reuse the existing Upgrades boon pool + RunManager stat derivation.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Upgrades = require(ReplicatedStorage.Shared.Upgrades)
local Potions = require(ReplicatedStorage.Shared.Potions)
local Weapons = require(ReplicatedStorage.Shared.Weapons)
local Util = require(ReplicatedStorage.Shared.Util)
local Net = require(ReplicatedStorage.Shared.Net)
local RNG = require(ReplicatedStorage.Shared.RNG)

local SpecialRooms = {}
local services

-- shops[player][key] = one room's stock; it is rolled once per room, so walking
-- out and back in shows the same shelf (sold items stay sold)
local shops: { [Player]: { [number]: any } } = {}
-- the shelf the player has open right now
local openShop: { [Player]: number } = {}

function SpecialRooms:Init(s)
	services = s
end

-- base prices in run gold, raised 10% per floor below the first
local RARITY_PRICE = {
	Common = 40, Uncommon = 75, Rare = 130, Epic = 220, Legendary = 350,
}
local function price(runState, base: number): number
	local scaled = base * (1 + 0.1 * math.max(0, (runState.Floor or 1) - 1))
	return math.max(5, math.floor(scaled / 5 + 0.5) * 5)
end

local SLOT_ORDER = { "b1", "b2", "b3", "w1", "p1", "p2", "h1" }

local function pickBoons(runState, count: number, minRank: number?)
	local rng = RNG.new(os.clock() * 1e6 % 2147483647)
	local poolEntries = Upgrades.weightedPool(runState.UpgradeStacks, minRank)
	local out = {}
	for _ = 1, count do
		if #poolEntries == 0 then break end
		local pick = rng:Weighted(poolEntries)
		for i, e in poolEntries do
			if e.value.Id == pick.Id then table.remove(poolEntries, i); break end
		end
		table.insert(out, pick)
	end
	return out
end

-- (re)fill the shelf's unsold boon, weapon and potion slots
local function stock(runState, shelf)
	local boons = pickBoons(runState, 3)
	for i = 1, 3 do
		local key = "b" .. i
		local cur = shelf.items[key]
		if not (cur and cur.sold) and boons[i] then
			shelf.items[key] = { kind = "boon", id = boons[i].Id, cost = price(runState, RARITY_PRICE[boons[i].Rarity] or 100) }
		end
	end
	local cur = shelf.items.w1
	if not (cur and cur.sold) then
		local minRank = (runState.Floor or 1) >= 8 and 3 or 2
		local wid = Weapons.randomDropId(nil, minRank) or Weapons.randomDropId()
		if wid then
			shelf.items.w1 = { kind = "weapon", id = wid, cost = price(runState, (RARITY_PRICE[Weapons[wid].Rarity] or 100) * 1.1) }
		end
	end
	for i = 1, 2 do
		local key = "p" .. i
		local c = shelf.items[key]
		if not (c and c.sold) then
			local pid = Potions.randomId()
			shelf.items[key] = { kind = "potion", id = pid, cost = price(runState, (RARITY_PRICE[Potions[pid].Rarity] or 100) * 0.6) }
		end
	end
end

local function rerollCost(runState, shelf): number
	return price(runState, 20 + 15 * shelf.rerolls)
end

-- the shelf as the client draws it
local function payload(runState, shelf)
	local items = {}
	for _, key in SLOT_ORDER do
		local e = shelf.items[key]
		if not e then continue end
		local item: { [string]: any } = { slot = key, kind = e.kind, cost = e.cost, sold = e.sold == true }
		if e.kind == "boon" then
			local d = services.UpgradeService.Describe(runState, Upgrades[e.id])
			for k, v in d do item[k] = v end
		elseif e.kind == "weapon" then
			local w = Weapons[e.id]
			local diff = math.floor(Weapons.dps(e.id) - Weapons.dps(runState.WeaponId) + 0.5)
			item.id = e.id
			item.name = w.Name
			item.rarity = w.Rarity
			item.stats = Weapons.statLine(e.id)
			item.description = ("%s%d DPS vs your %s. Equips now and joins your armory.")
				:format(diff >= 0 and "+" or "", diff, (Weapons[runState.WeaponId] or {}).Name or "weapon")
		elseif e.kind == "potion" then
			local pt = Potions[e.id]
			item.id = e.id
			item.name = pt.Name
			item.rarity = pt.Rarity
			item.description = pt.Description
		elseif e.kind == "heal" then
			item.id = "Mend"
			item.name = "Field Surgeon"
			item.rarity = "Uncommon"
			item.description = "Restore 50% of your max health."
		end
		table.insert(items, item)
	end
	return {
		gold = runState.Gold, items = items, rerollCost = rerollCost(runState, shelf),
	}
end

local function currentShelf(player: Player)
	local key = openShop[player]
	return key and shops[player] and shops[player][key]
end

local function send(player: Player)
	local runState = services.RunManager:GetRunState(player)
	local shelf = currentShelf(player)
	if not runState or not shelf then return end
	Net:Get(Net.Names.OpenShop):FireClient(player, payload(runState, shelf))
end

-- ===== SHOP =====
function SpecialRooms:OpenShop(player, room, pedestal)
	local runState = services.RunManager:GetRunState(player)
	if not runState then return end
	shops[player] = shops[player] or {}
	local key = room.id + (runState.Floor or 0) * 1000
	local shelf = shops[player][key]
	if not shelf then
		shelf = { rerolls = 0, items = {} }
		stock(runState, shelf)
		shelf.items.h1 = { kind = "heal", cost = price(runState, 30) }
		shops[player][key] = shelf
	end
	openShop[player] = key
	send(player)
end

function SpecialRooms:RerollShop(player)
	local runState = services.RunManager:GetRunState(player)
	local shelf = currentShelf(player)
	if not runState or not shelf then return end
	local cost = rerollCost(runState, shelf)
	if runState.Gold < cost then
		Net:Get(Net.Names.Notify):FireClient(player, { text = "Not enough gold.", rarity = "Common" })
		return
	end
	runState.Gold -= cost
	shelf.rerolls += 1
	stock(runState, shelf)
	send(player)
	services.RunManager:PushHUD(player)
end

function SpecialRooms:BuyShopItem(player, slot: string)
	local runState = services.RunManager:GetRunState(player)
	local shelf = currentShelf(player)
	if not runState or not shelf then return end
	local entry = shelf.items[slot]
	if not entry or entry.sold then return end
	if runState.Gold < entry.cost then
		Net:Get(Net.Names.Notify):FireClient(player, { text = "Not enough gold.", rarity = "Common" })
		return
	end

	if entry.kind == "potion" then
		if #runState.Potions >= 5 then
			Net:Get(Net.Names.Notify):FireClient(player, { text = "Potion bag is full.", rarity = "Common" })
			return
		end
		runState.Gold -= entry.cost
		services.RunManager:GivePotion(player, entry.id)
	elseif entry.kind == "boon" then
		runState.Gold -= entry.cost
		services.UpgradeService:Grant(player, runState, entry.id, "Bought")
	elseif entry.kind == "weapon" then
		runState.Gold -= entry.cost
		services.RunManager:AddWeapon(player, runState.ClassId, entry.id)
		services.RunManager:EquipWeapon(player, entry.id)
	elseif entry.kind == "heal" then
		local hum = Util.getHumanoid(player.Character)
		if not hum or hum.Health >= hum.MaxHealth then
			Net:Get(Net.Names.Notify):FireClient(player, { text = "You're already at full health.", rarity = "Common" })
			return
		end
		runState.Gold -= entry.cost
		hum.Health = math.min(hum.MaxHealth, hum.Health + hum.MaxHealth * 0.5)
	else
		return
	end
	entry.sold = true
	send(player)
	services.RunManager:PushHUD(player)
end

-- ===== TREASURE (free) =====
-- rarity -> crystal color (mirror of FloorGenerator's table)
local RARITY_CRYSTAL = {
	Common = Color3.fromRGB(180, 188, 200),
	Uncommon = Color3.fromRGB(90, 220, 130),
	Rare = Color3.fromRGB(80, 150, 255),
	Epic = Color3.fromRGB(190, 110, 255),
	Legendary = Color3.fromRGB(255, 195, 70),
}

local function recolorRarityCrystal(model, roomId: number, rarity: string)
	if not model then return end
	local col = RARITY_CRYSTAL[rarity] or RARITY_CRYSTAL.Common
	for _, d in model:GetChildren() do
		if d:GetAttribute("SpecialPiece") == roomId
			and (d:GetAttribute("IsRarityCrystal") or d:GetAttribute("AltarPiece")) then
			d.Color = col
			local pl = d:FindFirstChildOfClass("PointLight")
			if pl then pl.Color = col end
		end
	end
end

local function openChestLid(model, roomId: number)
	if not model then return end
	for _, d in model:GetChildren() do
		if d.Name == "ChestLid" and d:GetAttribute("RoomId") == roomId then
			local backZ = d:GetAttribute("HingeBackZ") or d.Position.Z
			local hinge = Vector3.new(d.Position.X, d.Position.Y, backZ)
			local offset = d.Position - hinge
			local target = CFrame.new(hinge) * CFrame.Angles(math.rad(-110), 0, 0) * CFrame.new(offset)
			game:GetService("TweenService"):Create(d, TweenInfo.new(0.5, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
				CFrame = target,
			}):Play()
		end
	end
end

function SpecialRooms:GiveTreasure(player, room, pedestal)
	local runState = services.RunManager:GetRunState(player)
	if not runState then return end

	-- a free boon, Uncommon or better
	local boons = pickBoons(runState, 1, 2)
	if boons[1] then
		services.UpgradeService:Grant(player, runState, boons[1].Id, "Treasure")
	end
	-- open the chest lid
	openChestLid(services.RunManager:GetFloorModel(player), room.id)
	-- plus a burst of orbs at the pedestal
	local pos = pedestal.Position
	services.DropService:SpawnDrops(player.UserId, pos, 60, false)
	services.DropService:SpawnDrops(player.UserId, pos, 60, false)

	services.RunManager:PushHUD(player)
end

-- ===== ALTAR (one-time buff) =====
function SpecialRooms:UseAltar(player, room, pedestal)
	local runState = services.RunManager:GetRunState(player)
	if not runState then return end

	-- the altar grants a rarity-tiered boon; the big crystal takes its rarity color
	local boons = pickBoons(runState, 1, 2)
	local boon = boons[1]
	if boon then
		services.UpgradeService:Grant(player, runState, boon.Id, "The altar grants")
		recolorRarityCrystal(services.RunManager:GetFloorModel(player), room.id, boon.Rarity)
	end
	services.RunManager:PushHUD(player)
end

function SpecialRooms:Clear(player)
	shops[player] = nil
	openShop[player] = nil
end

return SpecialRooms
