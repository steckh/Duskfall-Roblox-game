--!strict
-- WeaponBag
-- Swapping weapons during a run. The client (Client/WeaponBagUI) asks for the
-- bag or for a swap by id; everything is checked here. The bag is the class's
-- armory, its starting weapon and whatever this run turned up
-- (runState.Found). A swap lasts for the run: the armory's pick for the next
-- one stays as it was.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Net = require(ReplicatedStorage.Shared.Net)
local Classes = require(ReplicatedStorage.Shared.Classes)
local Weapons = require(ReplicatedStorage.Shared.Weapons)

local WeaponBag = {}
local services

local SWAP_WAIT = 1.5 -- seconds between swaps
local nextSwap: { [Player]: number } = {}
local nextAsk: { [Player]: number } = {}

local function send(player: Player)
	local rs = services.RunManager:GetRunState(player)
	if not rs then return end
	local profile = services.DataService:Get(player)
	local found = rs.Found or {}
	local list, seen = {}, {}
	local function put(id: string?)
		if not id or seen[id] or type(Weapons[id]) ~= "table" then return end
		seen[id] = true
		table.insert(list, { id = id, found = found[id] == true })
	end
	put(rs.WeaponId)
	local class = Classes[rs.ClassId]
	put(class and class.StartingWeapon)
	for _, id in (profile and profile.Inventory and profile.Inventory[rs.ClassId]) or {} do put(id) end
	for id in found do put(id) end
	Net:Get(Net.Names.WeaponBag):FireClient(player, {
		held = rs.WeaponId, weapons = list, wait = math.max(0, (nextSwap[player] or 0) - os.clock()),
	})
end

local function swap(player: Player, id: any)
	local rs = services.RunManager:GetRunState(player)
	if not rs or type(id) ~= "string" or type(Weapons[id]) ~= "table" then return end
	local now = os.clock()
	if now < (nextSwap[player] or 0) or rs.WeaponId == id then return end
	if not rs.Alive or rs.Downed or services.UpgradeService:IsChoosing(player) then return end
	local profile = services.DataService:Get(player)
	if not services.RunManager:OwnsWeapon(profile, rs.ClassId, id) and not (rs.Found and rs.Found[id]) then return end
	if rs.Rule == "Borrowed" then
		Net:Get(Net.Names.Notify):FireClient(player, { text = "This week the floor picks your weapon.", rarity = "Common" })
		return
	end
	nextSwap[player] = now + SWAP_WAIT
	-- (the attack timer keeps running: swapping is not a way to hit sooner)
	services.RunManager:EquipWeapon(player, id)
	rs.WeaponPicked = true -- (the yard lends no other over one they chose)
end

function WeaponBag:Init(s)
	services = s
	Net:Get(Net.Names.WeaponBag).OnServerEvent:Connect(function(player)
		if os.clock() < (nextAsk[player] or 0) then return end
		nextAsk[player] = os.clock() + 0.2
		send(player)
	end)
	Net:Get(Net.Names.WeaponSwap).OnServerEvent:Connect(function(player, id)
		swap(player, id)
		send(player) -- also after a refusal, so the screen shows what is true
	end)
	Players.PlayerRemoving:Connect(function(player)
		nextSwap[player] = nil
		nextAsk[player] = nil
	end)
end

return WeaponBag
