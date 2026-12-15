local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Classes = require(ReplicatedStorage.Shared.Classes)
local Weapons = require(ReplicatedStorage.Shared.Weapons)
local Abilities = require(ReplicatedStorage.Shared.Abilities)
local Enemies = require(ReplicatedStorage.Shared.Enemies)
local Potions = require(ReplicatedStorage.Shared.Potions)
local MetaShop = require(ReplicatedStorage.Shared.MetaShop)
local RNG = require(ReplicatedStorage.Shared.RNG)
local Util = require(ReplicatedStorage.Shared.Util)
local Net = require(ReplicatedStorage.Shared.Net)
local ServerEvents = require(script.Parent.ServerEvents)
local RunManager = {}
local services
local runs: { [Player]: any } = {}
local arenaIndexCounter = 0
function RunManager:Init(s)
services = s
ServerEvents.EnemyDied:Connect(function(enemy, killer, info)
RunManager:_onEnemyDied(enemy, killer, info)
end)
end
function RunManager:GetRunState(player: Player)
return runs[player]
end
function RunManager:GetFloorModel(player: Player): Model?
local rs = runs[player]
return rs and rs.Floor_ and rs.Floor_.model or nil
end
local selectedClass: { [Player]: string } = {}
local lastPlayedClass: { [Player]: string } = {}
local respawnToken: { [Player]: number } = {}
function RunManager:SetSelectedClass(player: Player, classId: string)
local profile = services.DataService:Get(player)
if not Classes[classId] then return end
if profile and not profile.UnlockedClasses[classId] then
Net:Get(Net.Names.Notify):FireClient(player, { text = "That hero is locked.", rarity = "Common" })
return
end
selectedClass[player] = classId
Net:Get(Net.Names.Notify):FireClient(player, { text = (Classes[classId].Name) .. " selected.", rarity = "Uncommon" })
end
function RunManager:GetSelectedClass(player: Player): string
return selectedClass[player] or "Warrior"
end
local POTION_SLOTS = 5
function RunManager:GivePotion(player: Player, potionId: string): boolean
local runState = runs[player]
if not runState or not runState.Alive then return false end
if not Potions[potionId] then return false end
if #runState.Potions >= POTION_SLOTS then return false end
table.insert(runState.Potions, potionId)
Net:Get(Net.Names.Notify):FireClient(player, {
text = "Found: " .. Potions[potionId].Name .. " (press " .. #runState.Potions .. ")",
rarity = Potions[potionId].Rarity,
})
RunManager:PushHUD(player)
return true
end
function RunManager:UsePotion(player: Player, slot: number)
local runState = runs[player]
if not runState or not runState.Alive then return end
local id = runState.Potions[slot]
if not id then return end
local potion = Potions[id]
if not potion then return end
table.remove(runState.Potions, slot)
local hum = Util.getHumanoid(player.Character)
if potion.HealPct and hum then
hum.Health = math.min(hum.MaxHealth, hum.Health + hum.MaxHealth * potion.HealPct)
end
if potion.Buff then
local b = potion.Buff
local m = runState.Modifiers
if m[b.Field] ~= nil then
if b.Mult then m[b.Field] *= b.Mult end
if b.Add then m[b.Field] += b.Add end
RunManager:DeriveStats(runState)
task.delay(b.Duration, function()
if runs[player] ~= runState then return end
if b.Mult then m[b.Field] /= b.Mult end
if b.Add then m[b.Field] -= b.Add end
if runState.Alive then RunManager:DeriveStats(runState) end
end)
end
end
Net:Get(Net.Names.Notify):FireClient(player, { text = potion.Name .. " used!", rarity = potion.Rarity })
RunManager:PushHUD(player)
end
local function neutralModifiers()
return {
DamageMult = 1, MaxHealthMult = 1, MoveSpeedMult = 1, AttackSpeedMult = 1,
CritChanceAdd = 0, CritMultAdd = 0, ArmorAdd = 0, Lifesteal = 0,
ProjectilesAdd = 0, PierceAdd = 0, ExplodeOnKillChance = 0,
ThornsPct = 0, DodgeChance = 0, XPMult = 1, GoldMult = 1,
AbilityDamageMult = 1,
MaxManaAdd = 0,
BerserkerActive = false,
}
end
local function applyMetaUpgrades(profile, modifiers): number
local startLevel = 1
for id, level in (profile.MetaLevels or {}) do
local up = MetaShop[id]
if not up or level <= 0 then continue end
if up.Field == "StartingLevel" then
startLevel += up.PerLevel * level
elseif up.Field:sub(-4) == "Mult" then
modifiers[up.Field] *= (1 + up.PerLevel * level)
else
modifiers[up.Field] += up.PerLevel * level
end
end
return startLevel
end
function RunManager:DeriveStats(runState)
local class = Classes[runState.ClassId]
local base = class.BaseStats
local mod = runState.Modifiers
local lvl = runState.Level
local stats = {
MaxHealth = math.floor(base.MaxHealth * mod.MaxHealthMult * (1 + 0.04 * (lvl - 1))),
Damage = base.Damage + (lvl - 1) * 1.0,
DamageMult = mod.DamageMult,
MoveSpeed = base.MoveSpeed * mod.MoveSpeedMult,
AttackSpeed = base.AttackSpeed * mod.AttackSpeedMult,
CritChance = Util.clamp(base.CritChance + mod.CritChanceAdd, 0, 1),
CritMult = base.CritMult + mod.CritMultAdd,
Armor = base.Armor + mod.ArmorAdd,
MaxMana = 100 + (mod.MaxManaAdd or 0),
}
runState.DerivedStats = stats
runState.Mana = math.min(runState.Mana or stats.MaxMana, stats.MaxMana)
local hum = Util.getHumanoid(runState.Player.Character)
if hum then
local ratio = hum.MaxHealth > 0 and (hum.Health / hum.MaxHealth) or 1
hum.MaxHealth = stats.MaxHealth
hum.Health = math.clamp(stats.MaxHealth * ratio, 1, stats.MaxHealth)
-- respect states that override movement: frozen while picking a boon,
-- slowed while the shield is raised
local player = runState.Player
if services.UpgradeService:IsChoosing(player) then
hum.WalkSpeed = 0
elseif services.CombatService:IsBlocking(player) then
hum.WalkSpeed = stats.MoveSpeed * 0.55
else
hum.WalkSpeed = stats.MoveSpeed
end
end
end
function RunManager:StartRun(player: Player, classId: string, seed: number?)
if runs[player] then return end
local profile = services.DataService:Get(player)
if not profile then return end
local class = Classes[classId]
if not class or not profile.UnlockedClasses[classId] then
Net:Get(Net.Names.Notify):FireClient(player, { text = "That class is locked.", rarity = "Common" })
return
end
local character = player.Character or player.CharacterAdded:Wait()
local hum = Util.getHumanoid(character)
if not hum then return end
local modifiers = neutralModifiers()
local startLevel = applyMetaUpgrades(profile, modifiers)
if services.SkillService then
services.SkillService:ApplyToModifiers(profile, classId, modifiers)
end
arenaIndexCounter += 1
local origin = Vector3.new(arenaIndexCounter * 1000, 200, 0)
local runState = {
Player = player,
ClassId = classId,
WeaponId = class.StartingWeapon,
AbilityId = class.Ability,
Level = startLevel,
XP = 0,
XPToNext = GameConfig.GetXPToLevel(startLevel),
Gold = 0,
Floor = 0,
Seed = seed or RNG.new().Seed,
Alive = true,
Modifiers = modifiers,
UpgradeStacks = {},
Potions = {},
DerivedStats = {},
ArenaOrigin = origin,
Floor_ = nil,
BossFloorCleared = 0,
}
runs[player] = runState
character:SetAttribute("WeaponFamily", Weapons.familyOf(runState.WeaponId))
RunManager:DeriveStats(runState)
if hum then hum.Health = hum.MaxHealth end
local diedConn
diedConn = hum.Died:Connect(function()
if diedConn then diedConn:Disconnect() end
RunManager:EndRun(player, "death")
end)
runState._diedConn = diedConn
for _ = 2, startLevel do
services.UpgradeService:Offer(player, runState)
end
ServerEvents.RunStarted:Fire(player, runState)
if services.LightingController then services.LightingController:ApplyCave() end
Net:Get(Net.Names.Notify):FireClient(player, {
text = ("Run started — Seed %d"):format(runState.Seed), rarity = "Rare",
})
RunManager:AdvanceFloor(player)
RunManager:_startHUDLoop(player)
end
function RunManager:AdvanceFloor(player: Player)
local runState = runs[player]
if not runState or not runState.Alive then return end
runState.Floor += 1
local floor = runState.Floor
if runState.Floor_ and runState.Floor_.model then
runState.Floor_.model:Destroy()
end
services.RoomController:Stop(player)
for _, enemy in game:GetService("CollectionService"):GetTagged("Enemy") do
if enemy:GetAttribute("RunOwnerUserId") == player.UserId then enemy:Destroy() end
end
services.DropService:ClearForOwner(player.UserId)
local floorData = services.FloorGenerator:Build(floor, runState.Seed, runState.ArenaOrigin)
runState.Floor_ = floorData
-- each band of floors is a biome with its own fog and grade
if services.LightingController then services.LightingController:ApplyCave(floor) end
local root = Util.getRoot(player.Character)
if root then
root.CFrame = floorData.spawnCFrame
end
ServerEvents.FloorReached:Fire(player, floor)
local profile = services.DataService:Get(player)
if profile and floor > (profile.BestFloor or 0) then
profile.BestFloor = floor
end
Net:Get(Net.Names.FloorChanged):FireClient(player, {
floor = floor, isBoss = GameConfig.IsBossFloor(floor), rooms = floorData.roomCount,
})
task.wait(0.4)
services.RoomController:StartFloor(player, floorData, floor)
end
function RunManager:_onEnemyDied(enemy: Model, killer: Player?, info)
local ownerId = enemy:GetAttribute("RunOwnerUserId")
if not ownerId then return end
local owner = Players:GetPlayerByUserId(ownerId)
if not owner then return end
local runState = runs[owner]
if not runState or not runState.Alive then return end
local floorMult = 1 + (runState.Floor - 1) * 0.1
local xp = math.floor((info.xp or 0) * floorMult * runState.Modifiers.XPMult)
local gold = math.floor((info.gold or 0) * floorMult * runState.Modifiers.GoldMult)
RunManager:_awardXP(owner, runState, xp)
local dropPos = enemy.PrimaryPart and enemy.PrimaryPart.Position
or (runState.Floor_ and runState.Floor_.rooms[runState.Floor_.spawnRoomId].center)
if dropPos then
services.DropService:SpawnDrops(owner.UserId, dropPos, gold, info.isBoss == true)
end
if info.isBoss then
runState.BossFloorCleared += 1
RunManager:GivePotion(owner, Potions.randomId())
elseif math.random() < 0.10 then
RunManager:GivePotion(owner, Potions.randomId())
end
if info.isBoss or math.random() < 0.08 then
local _wid = Weapons.randomDropId()
if _wid then
local _prof = services.DataService:Get(owner)
if _prof then
local _cid = runState.ClassId
_prof.Inventory = _prof.Inventory or {}
_prof.Inventory[_cid] = _prof.Inventory[_cid] or {}
table.insert(_prof.Inventory[_cid], _wid)
local _w = Weapons[_wid]
Net:Get(Net.Names.Notify):FireClient(owner, { text = "Found: "..(_w and _w.Name or _wid).."!", rarity = (_w and _w.Rarity) or "Common" })
end
end
end
services.RoomController:OnEnemyDied(owner, enemy)
end
function RunManager:_awardXP(player, runState, amount)
if runState.Level >= GameConfig.MaxRunLevel then return end
runState.XP += amount
while runState.XP >= runState.XPToNext and runState.Level < GameConfig.MaxRunLevel do
runState.XP -= runState.XPToNext
runState.Level += 1
runState.XPToNext = GameConfig.GetXPToLevel(runState.Level)
RunManager:DeriveStats(runState)
Net:Get(Net.Names.Notify):FireClient(player, { text = "Level " .. runState.Level .. "!", rarity = "Rare" })
services.UpgradeService:Offer(player, runState)
end
end
function RunManager:EndRun(player: Player, reason: string)
local runState = runs[player]
if not runState then return end
runState.Alive = false
if runState._diedConn then runState._diedConn:Disconnect() end
local profile = services.DataService:Get(player)
local echoes = 0
if profile then
echoes = runState.Floor * 12 + runState.Level * 6 + math.floor(runState.Gold / 8)
profile.Echoes += echoes
profile.TotalRuns = (profile.TotalRuns or 0) + 1
if services.SkillService then
local earned = services.SkillService:AwardPoints(player, runState.ClassId, runState.Floor, runState.Kills or 0)
if earned and earned > 0 then
Net:Get(Net.Names.Notify):FireClient(player, {
text = ("+%d skill points (%s)"):format(earned, runState.ClassId), rarity = "Uncommon",
})
end
end
if runState.Floor > (profile.BestFloor or 0) then
profile.BestFloor = runState.Floor
end
end
ServerEvents.RunEnded:Fire(player, { floor = runState.Floor, echoes = echoes })
services.RoomController:Stop(player)
if runState.Floor_ and runState.Floor_.model then
runState.Floor_.model:Destroy()
end
for _, enemy in game:GetService("CollectionService"):GetTagged("Enemy") do
if enemy:GetAttribute("RunOwnerUserId") == player.UserId then
enemy:Destroy()
end
end
services.CombatService:ClearPlayer(player)
services.DropService:ClearForOwner(player.UserId)
services.AbilityService:Clear(player)
services.UpgradeService:Clear(player)
services.SpecialRooms:Clear(player)
Net:Get(Net.Names.RunEnded):FireClient(player, {
floor = runState.Floor, level = runState.Level,
gold = runState.Gold, echoes = echoes, seed = runState.Seed,
reason = reason,
})
runs[player] = nil
services.DataService:Save(player)
services.PlayerManager:SyncProfile(player)
lastPlayedClass[player] = runState and runState.ClassId or selectedClass[player]
local token = os.clock()
respawnToken[player] = token
task.delay(45, function()
if player.Parent and respawnToken[player] == token and not runs[player] then
respawnToken[player] = nil
services.PlayerManager:SendToHub(player, true)
end
end)
end
function RunManager:HandleRespawnChoice(player: Player, choice: string)
if runs[player] then return end
respawnToken[player] = nil
if choice == "dungeon" then
local classId = lastPlayedClass[player] or selectedClass[player] or "Warrior"
if not player.Character then player:LoadCharacter() end
task.wait(0.1)
RunManager:StartRun(player, classId, nil)
else
services.PlayerManager:SendToHub(player, true)
end
end
function RunManager:PushHUD(player: Player)
local runState = runs[player]
if not runState then return end
local hum = Util.getHumanoid(player.Character)
local profile = services.DataService:Get(player)
Net:Get(Net.Names.UpdateHUD):FireClient(player, {
health = hum and math.floor(hum.Health) or 0,
maxHealth = hum and math.floor(hum.MaxHealth) or 0,
mana = math.floor(runState.Mana or 0),
maxMana = math.floor((runState.DerivedStats and runState.DerivedStats.MaxMana) or 100),
level = runState.Level,
xp = math.floor(runState.XP),
xpToNext = runState.XPToNext,
gold = runState.Gold,
floor = runState.Floor,
classId = runState.ClassId,
weaponName = (Weapons[runState.WeaponId] or {}).Name,
abilityName = (Abilities[runState.AbilityId] or {}).Name,
abilityCooldown = services.AbilityService:GetCooldown(player),
enemiesRemaining = services.RoomController:CurrentRoomEnemies(player),
seed = runState.Seed,
echoes = profile and profile.Echoes or 0,
potions = (function()
local out = {}
for _, pid in runState.Potions do
local p = Potions[pid]
if p then table.insert(out, { id = pid, name = p.Name, color = p.Color }) end
end
return out
end)(),
})
end
function RunManager:_startHUDLoop(player: Player)
task.spawn(function()
while runs[player] do
local rs = runs[player]
if rs and rs.DerivedStats then
local maxMana = rs.DerivedStats.MaxMana or 100
rs.Mana = math.min(maxMana, (rs.Mana or maxMana) + 2)
end
RunManager:PushHUD(player)
task.wait(0.2)
end
end)
end
function RunManager:PlayEffectAll(name: string, cframe: CFrame)
Net:Get(Net.Names.PlayEffect):FireAllClients({ name = name, cframe = cframe })
end
function RunManager:CleanupPlayer(player: Player)
if runs[player] then
RunManager:EndRun(player, "leave")
end
end
return RunManager