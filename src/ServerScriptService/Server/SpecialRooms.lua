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
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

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
	local scaled = base * (1 + GameConfig.ShopPriceGrowth * math.max(0, (runState.Floor or 1) - 1))
	return math.max(5, math.floor(scaled / 5 + 0.5) * 5)
end

SpecialRooms.Price = price

local SLOT_ORDER = { "b1", "b2", "b3", "b4", "w1", "h1" }

local function pickBoons(runState, count: number, minRank: number?)
	local rng = RNG.new(os.clock() * 1e6 % 2147483647)
	local weapon = Weapons[runState.WeaponId]
	local poolEntries = Upgrades.weightedPool(runState.UpgradeStacks, minRank, weapon and weapon.Type)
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

SpecialRooms.PickBoons = pickBoons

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
	-- the back shelf: one Rare-or-better boon, at a premium
	local top = shelf.items.b4
	if not (top and top.sold) then
		local taken = {}
		for i = 1, 3 do local e = shelf.items["b" .. i]; if e then taken[e.id] = true end end
		for _, up in pickBoons(runState, 4, 3) do
			if not taken[up.Id] then
				shelf.items.b4 = { kind = "boon", id = up.Id, cost = price(runState, (RARITY_PRICE[up.Rarity] or 130) * 1.25) }
				break
			end
		end
	end
	local cur = shelf.items.w1
	if not (cur and cur.sold) then
		-- the shop sells this hero's weapons, at the floor band's rarity
		local wid = Weapons.classDropId(runState.ClassId, Weapons.dropRank(runState.Floor or 1, false))
		if wid then
			shelf.items.w1 = { kind = "weapon", id = wid, cost = price(runState, (RARITY_PRICE[Weapons[wid].Rarity] or 100) * 1.1) }
		end
	end
	-- (no potion shelf: potions are gone from the game)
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
			local diff = math.floor(Weapons.dps(e.id) + 0.5) - math.floor(Weapons.dps(runState.WeaponId) + 0.5) -- as the card counts it
			item.id = e.id
			item.name = w.Name
			item.rarity = w.Rarity
			item.stats = Weapons.statLine(e.id)
			local tr = Weapons.traitOf(e.id)
			item.description = ("%s%s%d DPS vs your %s. Equips now and joins your armory.")
				:format(tr and (tr.Name .. ": " .. Weapons.traitText(tr) .. " ") or "", diff >= 0 and "+" or "", diff, (Weapons[runState.WeaponId] or {}).Name or "weapon")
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
		shelf.items.h1 = { kind = "heal", cost = price(runState, 60) }
		shops[player][key] = shelf
	end
	openShop[player] = key
	send(player)
end

-- a merchant sells to those who stand in the shop, not to a message from afar
local function atShop(player: Player, runState): boolean
	local id = services.RoomController:RoomOf(player)
	local here = not runState.Downed and id ~= nil and openShop[player] == id + (runState.Floor or 0) * 1000
	if not here and not runState.Downed then
		Net:Get(Net.Names.Notify):FireClient(player, { text = "The Merchant is too far away.", rarity = "Common" })
	end
	return here
end

function SpecialRooms:RerollShop(player)
	local runState = services.RunManager:GetRunState(player)
	local shelf = currentShelf(player)
	if not runState or not shelf or not atShop(player, runState) then return end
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
	if not runState or not shelf or not atShop(player, runState) then return end
	local entry = shelf.items[slot]
	if not entry or entry.sold then return end
	if runState.Gold < entry.cost then
		Net:Get(Net.Names.Notify):FireClient(player, { text = "Not enough gold.", rarity = "Common" })
		return
	end

	if entry.kind == "potion" then
		return -- potions are gone from the game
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
			local fx = d:FindFirstChild("AltarMotes")
			if fx then (fx :: ParticleEmitter).Color = ColorSequence.new(col); (fx :: ParticleEmitter).Rate = 30 end
		end
	end
end

local function openChestLid(model, roomId: number)
	if not model then return end
	for _, d in model:GetChildren() do
		if d.Name == "ChestLid" and d:GetAttribute("RoomId") == roomId and not d:GetAttribute("LidOpen") then
			d:SetAttribute("LidOpen", true)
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
	if services.BountyService then services.BountyService:RoomOpened(player) end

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
	else
		-- every boon already taken: the altar pays out instead
		services.UpgradeService:Grant(player, runState, "GoldCache", "The altar grants")
	end
	if services.BountyService then services.BountyService:RoomOpened(player) end
	services.RunManager:PushHUD(player)
end

-- ===== RISK SHRINES =====
local function notify(player, text, rarity)
	Net:Get(Net.Names.Notify):FireClient(player, { text = text, rarity = rarity or "Rare" })
end

local function setHint(pedestal, text: string)
	local bb = pedestal:FindFirstChild("ShrineLabel")
	local hint = bb and bb:FindFirstChild("Hint")
	if hint then (hint :: TextLabel).Text = text end
end

-- (in a party each hero has their own turn at a shrine: `quiet` marks one
-- hero's turn, and the shrine itself stays lit for the others)
local function spend(pedestal, room)
	room.used = true
	if room.quiet then return end
	setHint(pedestal, "Spent")
	local pl = pedestal:FindFirstChildOfClass("PointLight")
	if pl then pl.Brightness = 0.6 end
	local fx = pedestal:FindFirstChildOfClass("ParticleEmitter")
	if fx then fx.Enabled = false end
	if pedestal.Transparency < 1 then pedestal.Transparency = 0.6 end
end

local function burst(player, pos: Vector3, color: Color3)
	services.CombatService.PlayNear(pos, { name = "Summon", cframe = CFrame.new(pos), color = color })
end

-- Shrine of Chance (Risk of Rain 2): pay gold; it may answer with a boon.
-- Each offering costs more; after two gifts it goes quiet.
local CHANCE_ODDS = 0.45
function SpecialRooms:UseShrine(player, room, pedestal)
	local runState = services.RunManager:GetRunState(player)
	if not runState then return end
	local kind = room.roomType
	-- (spent before this hero left the game and came back to the floor)
	if room.used or services.RunManager:Paid(player, "room" .. room.id) then
		notify(player, "The shrine is silent.", "Common")
		return
	end
	-- one fight at a time: a trial would call off a raid, or empty a camp under attack
	if kind == "trial" and (services.CampRaids:Active(player) or services.RoomController:FightOn(player)) then
		notify(player, "Not while another fight goes on.", "Common")
		return
	end
	local pos = pedestal.Position

	if kind == "chance" then
		room.tries = room.tries or 0
		room.gifts = room.gifts or 0
		local cost = price(runState, 25 * (1.5 ^ room.tries))
		if runState.Gold < cost then
			notify(player, ("The shrine asks for %d gold."):format(cost), "Common")
			return
		end
		runState.Gold -= cost
		room.tries += 1
		if math.random() < CHANCE_ODDS then
			room.gifts += 1
			-- later gifts lean rarer
			local boon = pickBoons(runState, 1, room.gifts >= 2 and 3 or 2)[1]
			if boon then services.UpgradeService:Grant(player, runState, boon.Id, "The shrine grants") end
			burst(player, pos, Color3.fromRGB(255, 200, 80))
			if room.gifts >= 2 then
				spend(pedestal, room)
				services.RunManager:NotePaid(player, "room" .. room.id)
			end
		else
			notify(player, "The shrine keeps your gold.", "Common")
		end
		if not room.used and room.quiet then
			notify(player, ("It would take %d gold to ask again."):format(price(runState, 25 * (1.5 ^ room.tries))), "Common")
		elseif not room.used then
			setHint(pedestal, ("[E] Offer %d gold"):format(price(runState, 25 * (1.5 ^ room.tries))))
		end

	elseif kind == "pact" then
		-- Isaac's devil deal: max health for a Rare-or-better boon
		runState.Modifiers.MaxHealthMult *= 0.85
		local boon = pickBoons(runState, 1, 3)[1]
		if boon then services.UpgradeService:Grant(player, runState, boon.Id, "The pact grants") end
		services.RunManager:DeriveStats(runState)
		burst(player, pos, Color3.fromRGB(220, 30, 50))
		notify(player, "Your blood seals the pact. Max health -15%.", "Epic")
		spend(pedestal, room)
		services.RunManager:NotePaid(player, "room" .. room.id)

	elseif kind == "cursed" then
		-- Dead Cells' cursed chest: an Epic boon and gold, then a curse that
		-- triples damage taken until enough enemies fall
		local boon = pickBoons(runState, 1, 4)[1] or pickBoons(runState, 1, 3)[1]
		if boon then services.UpgradeService:Grant(player, runState, boon.Id, "The chest yields") end
		services.DropService:SpawnDrops(player.UserId, pos, 90, false)
		services.CombatService:Curse(player, 10)
		burst(player, pos, Color3.fromRGB(150, 60, 255))
		spend(pedestal, room)
		services.RunManager:NotePaid(player, "room" .. room.id)

	elseif kind == "trial" then
		-- the reward comes when the summoned wave is cleared
		room.trialPos = pos
		burst(player, pos, Color3.fromRGB(255, 110, 50))
		spend(pedestal, room)
		setHint(pedestal, "Survive the trial")
		services.RoomController:StartTrial(player, room)
	end
	-- a bounty may be counting these (a Shrine of Chance once, however often it is
	-- asked; the trial is everyone's)
	if services.BountyService and not room.counted then
		room.counted = true
		for _, p in kind == "trial" and services.RunManager:Members(player) or { player } do
			services.BountyService:RoomOpened(p)
		end
	end
	services.RunManager:PushHUD(player)
end

-- the Combat Shrine's prize: gear (Rare or better), gold and a Rare boon
function SpecialRooms:TrialReward(player, room)
	local runState = services.RunManager:GetRunState(player)
	if not runState then return end
	local pos = room.trialPos or room.center
	local stranger = room.roomType == "stranger"
	-- (whoever robbed the prisoner has had their share)
	if stranger and room.settled and room.settled[player] then return end
	services.RunManager:NotePaid(player, "room" .. room.id)
	services.GearService:Drop(player, runState.Floor or 1, 3)
	services.DropService:SpawnDrops(player.UserId, pos, stranger and price(runState, 60) or 60 + 10 * (runState.Floor or 1), false)
	local boon = pickBoons(runState, 1, 3)[1]
	if boon then services.UpgradeService:Grant(player, runState, boon.Id, stranger and "The prisoner shares" or "The trial rewards you with") end
	burst(player, pos, Color3.fromRGB(255, 200, 80))
	notify(player, stranger and "They won't be back. The prisoner keeps their word." or "Trial complete!", "Legendary")
	services.RunManager:PushHUD(player)
end

function SpecialRooms:Clear(player)
	shops[player] = nil
	openShop[player] = nil
end

return SpecialRooms
