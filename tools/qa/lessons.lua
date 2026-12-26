-- Duskfall QA: the end screen's lesson (Studio only; not part of the game).
-- Every foe, boss and danger of the dungeon has its tip, the advice fits what
-- the profile holds, and a real death shows both. Set QAStore; put this into a
-- Script in ServerScriptService. Results: LessonLog, LessonDone. The end screen
-- is left up to be looked at.
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local SSS = game.ServerScriptService.Server
local Shared = game.ReplicatedStorage.Shared
local RM, DS, ES, CB = require(SSS.RunManager), require(SSS.DataService), require(SSS.EnemyService), require(SSS.CombatService)
local Lessons, Enemies, Hazards, Gear, SoulTree = require(Shared.Lessons), require(Shared.Enemies), require(Shared.Hazards), require(Shared.Gear), require(Shared.SoulTree)
local lines, bad = {}, 0
local function check(ok, what)
	if not ok then bad += 1 end
	table.insert(lines, (ok and "ok   " or "FAIL ") .. what)
	workspace:SetAttribute("LessonLog", table.concat(lines, "\n"))
end
-- the texts
local missing, long, n = {}, {}, 0
for id, def in Enemies do
	if type(def) == "table" and def.Name and def.MaxHealth then
		n += 1
		local text = Lessons.dodge(id, def.Name)
		if not text then table.insert(missing, id) elseif #text > 118 then table.insert(long, id) end
		if def.IsBoss and not Lessons.BOSSES[id] then table.insert(missing, id .. " (boss)") end
		if def.Behavior and not Lessons.MOVES[def.Behavior] and not def.IsBoss then table.insert(missing, id .. ":" .. def.Behavior) end
	end
end
for kind, name in Hazards.SLAYER do if Lessons.dodge("Slime", name) ~= Lessons.HAZARDS[kind] or not Lessons.HAZARDS[kind] then table.insert(missing, kind) end end
check(#missing == 0, n .. " foes and every danger have a tip " .. table.concat(missing, " "))
check(#long == 0, "tips fit two lines " .. table.concat(long, " "))
check(Lessons.dodge("nobody", "Ana's Shade") == Lessons.MOVES.shade, "a shade has its own")
-- the advice
local function profile(t) t.MetaLevels = t.MetaLevels or {}; t.Soul = t.Soul or SoulTree.newSoul(); return t end
local rng = Random.new(3)
local helm = Gear.roll(rng, 10, 3, "Helm"); helm.id = "a"
local poor = Gear.roll(rng, 1, 1, "Helm"); poor.id, poor.rarity, poor.affixes = "b", "Common", {}
local says = Lessons.nextStep(profile({ Echoes = 5000, Gear = { Stash = { helm }, Equip = {} } }), "Warrior")
check(says and says:find("slot is empty") ~= nil, "an empty slot first: " .. tostring(says))
says = Lessons.nextStep(profile({ Echoes = 0, Gear = { Stash = { helm, poor }, Equip = { Warrior = { Helm = "b" } } } }), "Warrior")
check(says and says:find("beats what you wear") ~= nil, "then a better piece: " .. tostring(says))
says = Lessons.nextStep(profile({ Echoes = 0, Gear = { Stash = { helm }, Equip = { Mage = { Helm = "a" } } } }), "Warrior")
check(says and not says:find("Gear"), "never what another hero wears: " .. tostring(says))
says = Lessons.nextStep(profile({ Echoes = 130 }), "Warrior")
check(says and says:find("Fortitude 1") ~= nil, "an upgrade within reach: " .. tostring(says))
local soul = SoulTree.newSoul(); soul.Shards = 30
says = Lessons.nextStep(profile({ Echoes = 0, Soul = soul }), "Warrior")
check(says and says:find("Soul Tree") ~= nil, "shards to spend: " .. tostring(says))
says = Lessons.nextStep(profile({ Echoes = 40 }), "Warrior")
check(says and says:find("60 more Echoes") ~= nil, "or how far off it is: " .. tostring(says))
-- a real death
local p = game.Players:GetPlayers()[1]
while not DS:Get(p) or not p.Character do task.wait(0.2) end
local prof = DS:Get(p)
prof.TutorialDone, prof.HeroPicked, prof.SeenIntro, prof.SavedRun, prof.Echoes = true, true, true, nil, 0
local sent
local Net = require(Shared.Net)
RM:StartRun(p, "Warrior")
local rs
repeat task.wait(0.1); rs = RM:GetRunState(p) until rs and rs.Floor_ and p.Character and p.Character.PrimaryPart
task.wait(3)
rs.ReviveOffered, rs.LastStandUsed = true, true
local foe = ES:Spawn("Brute", p.Character:GetPivot().Position + Vector3.new(0, 0, -6), 7, rs.RunId or RM:RunId(p), { noElite = true })
task.wait(0.3)
local t = os.clock()
while RM:GetRunState(p) == rs and os.clock() - t < 20 do
	for _, f in p.Character:GetChildren() do if f:IsA("ForceField") then f:Destroy() end end
	if foe and foe.PrimaryPart then CB:ApplyDamageToPlayer(p, 90, foe.PrimaryPart.Position) end
	task.wait(0.4)
end
check(RM:GetRunState(p) == nil and rs.LastHitId == "Brute", "died of the Brute: " .. tostring(rs.LastHitId))
table.insert(lines, bad == 0 and "ALL RIGHT" or bad .. " WRONG")
workspace:SetAttribute("LessonLog", table.concat(lines, "\n"))
workspace:SetAttribute("LessonDone", true)
