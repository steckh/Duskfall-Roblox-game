--!strict
-- SpecialRooms
-- Logic for non-combat rooms:
--   * Shop    : spend run GOLD on randomized boons (gives gold a purpose).
--   * Treasure: a free boon pick + a burst of gold/health orbs.
--   * Altar   : one-time choice — heal to full OR a permanent run boon.
--
-- Shops open a client panel (OpenShop remote) and purchases come back via
-- BuyShopItem. Treasure/altar resolve immediately on the server and notify.
-- All effects reuse the existing Upgrades boon pool + RunManager stat derivation.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Upgrades = require(ReplicatedStorage.Shared.Upgrades)
local Potions = require(ReplicatedStorage.Shared.Potions)
local Util = require(ReplicatedStorage.Shared.Util)
local Net = require(ReplicatedStorage.Shared.Net)
local RNG = require(ReplicatedStorage.Shared.RNG)

local SpecialRooms = {}
local services

-- pending shop offers: pending[player] = { roomId, items = { [id] = {boonId, cost} } }
local pending: { [Player]: any } = {}

function SpecialRooms:Init(s)
	services = s
end

-- price a boon by rarity (run gold)
local RARITY_PRICE = {
	Common = 40, Uncommon = 75, Rare = 130, Epic = 220, Legendary = 350,
}

local function pickBoons(runState, count: number)
	local rng = RNG.new(os.clock() * 1e6 % 2147483647)
	local poolEntries = Upgrades.weightedPool(runState.UpgradeStacks)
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

-- ===== SHOP =====
function SpecialRooms:OpenShop(player, room, pedestal)
	local runState = services.RunManager:GetRunState(player)
	if not runState then return end

	local boons = pickBoons(runState, 3)
	local items = {}
	local clientItems = {}
	for i, b in boons do
		local cost = RARITY_PRICE[b.Rarity] or 100
		local key = "slot" .. i
		items[key] = { boonId = b.Id, cost = cost }
		table.insert(clientItems, {
			slot = key, id = b.Id, name = b.Name, description = b.Description,
			rarity = b.Rarity, cost = cost,
		})
	end
	pending[player] = { roomId = room.id, items = items }

	-- also stock a couple of potions (potion prices are a touch cheaper)
	local rng = RNG.new(runState.Seed + room.id * 7 + 99)
	for i = 1, 2 do
		local pid = Potions.randomId(rng)
		local p = Potions[pid]
		local cost = math.floor((RARITY_PRICE[p.Rarity] or 100) * 0.6)
		local key = "pot" .. i
		items[key] = { kind = "potion", potionId = pid, cost = cost }
		table.insert(clientItems, {
			slot = key, id = pid, name = p.Name, description = p.Description,
			rarity = p.Rarity, cost = cost,
		})
	end

	Net:Get(Net.Names.OpenShop):FireClient(player, {
		gold = runState.Gold,
		items = clientItems,
	})
end

function SpecialRooms:BuyShopItem(player, slot: string)
	local p = pending[player]
	if not p then return end
	local entry = p.items[slot]
	if not entry then return end
	local runState = services.RunManager:GetRunState(player)
	if not runState then return end

	if runState.Gold < entry.cost then
		Net:Get(Net.Names.Notify):FireClient(player, { text = "Not enough gold.", rarity = "Common" })
		return
	end

	-- potion purchase: add to inventory (if there's room) instead of applying a boon
	if entry.kind == "potion" then
		local potion = Potions[entry.potionId]
		if not potion then return end
		if #runState.Potions >= 5 then
			Net:Get(Net.Names.Notify):FireClient(player, { text = "Potion bag is full.", rarity = "Common" })
			return
		end
		runState.Gold -= entry.cost
		services.RunManager:GivePotion(player, entry.potionId)
		p.items[slot] = nil
		Net:Get(Net.Names.Notify):FireClient(player, { text = "Bought: " .. potion.Name, rarity = potion.Rarity })
	else
		local boon = Upgrades[entry.boonId]
		if not boon then return end
		runState.Gold -= entry.cost
		boon.Apply(runState)
		runState.UpgradeStacks[entry.boonId] = (runState.UpgradeStacks[entry.boonId] or 0) + 1
		services.RunManager:DeriveStats(runState)
		p.items[slot] = nil  -- sold out
		Net:Get(Net.Names.Notify):FireClient(player, { text = "Bought: " .. boon.Name, rarity = boon.Rarity })
	end

	-- refresh the shop panel with updated gold + remaining items (boons or potions)
	local remaining = {}
	for s, e in p.items do
		if e.kind == "potion" then
			local pp = Potions[e.potionId]
			if pp then
				table.insert(remaining, {
					slot = s, id = pp.Id, name = pp.Name, description = pp.Description,
					rarity = pp.Rarity, cost = e.cost,
				})
			end
		else
			local b = Upgrades[e.boonId]
			if b then
				table.insert(remaining, {
					slot = s, id = b.Id, name = b.Name, description = b.Description,
					rarity = b.Rarity, cost = e.cost,
				})
			end
		end
	end
	Net:Get(Net.Names.OpenShop):FireClient(player, { gold = runState.Gold, items = remaining })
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

	-- free boon (single, decent rarity bias by just picking from pool)
	local boons = pickBoons(runState, 1)
	if boons[1] then
		boons[1].Apply(runState)
		runState.UpgradeStacks[boons[1].Id] = (runState.UpgradeStacks[boons[1].Id] or 0) + 1
		services.RunManager:DeriveStats(runState)
		Net:Get(Net.Names.Notify):FireClient(player, { text = "Treasure: " .. boons[1].Name .. "!", rarity = boons[1].Rarity })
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
	local boons = pickBoons(runState, 1)
	local boon = boons[1]
	if boon then
		boon.Apply(runState)
		runState.UpgradeStacks[boon.Id] = (runState.UpgradeStacks[boon.Id] or 0) + 1
		services.RunManager:DeriveStats(runState)
		recolorRarityCrystal(services.RunManager:GetFloorModel(player), room.id, boon.Rarity)
		Net:Get(Net.Names.Notify):FireClient(player, {
			text = "The altar grants: " .. boon.Name .. "!", rarity = boon.Rarity,
		})
	end
	services.RunManager:PushHUD(player)
end

function SpecialRooms:Clear(player)
	pending[player] = nil
end

return SpecialRooms
