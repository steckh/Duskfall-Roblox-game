-- Duskfall QA: weapon mastery (Studio only; not part of the game). Counting by
-- kind, ranks, what they open, damaged saves. Set QAStore, put this into a
-- Script in ServerScriptService. Results: MasteryLog, MasteryDone.
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local SSS = game.ServerScriptService.Server
local Shared = game.ReplicatedStorage.Shared
local RM, DS, CB, ES, CS, MS = require(SSS.RunManager), require(SSS.DataService), require(SSS.CombatService), require(SSS.EnemyService), require(SSS.CosmeticService), require(SSS.MasteryService)
local M, Cos, Weapons = require(Shared.Mastery), require(Shared.Cosmetics), require(Shared.Weapons)
local lines, bad, errors = {}, 0, {}
local function check(ok, what) if not ok then bad += 1 end table.insert(lines, (ok and "ok   " or "FAIL ") .. what) workspace:SetAttribute("MasteryLog", table.concat(lines, "\n")) end
game:GetService("LogService").MessageOut:Connect(function(m, k) if k == Enum.MessageType.MessageError and #errors < 8 then table.insert(errors, m) end end)
local p = game.Players:GetPlayers()[1]
while not DS:Get(p) or not p.Character do task.wait(0.2) end
local prof = DS:Get(p)
prof.TutorialDone, prof.HeroPicked, prof.SeenIntro, prof.SavedRun = true, true, true, nil
prof.Mastery = nil

check(M.rank(nil) == 0 and M.rank(149) == 0 and M.rank(150) == 1 and M.rank(600) == 2 and M.rank(1e6) == 3, "ranks at 150, 600, 2500")
local packed = M.pack({ Sword = 700, Bow = 150, Crossbow = 3000, Axe = 3 })
check(M.read(packed, "Sword") == 2 and M.read(packed, "Bow") == 1 and M.read(packed, "Crossbow") == 3 and M.read(packed, "Axe") == 0, "packed and read back: " .. packed)
local missing = {}
for id, w in Weapons do if type(w) == "table" and w.Id and not M.NAME[Weapons.familyOf(id)] then table.insert(missing, id) end end
check(#missing == 0, "every weapon is of a kind that counts " .. table.concat(missing, ","))

RM:StartRun(p, "Warrior", 4242)
local t = os.clock()
repeat task.wait(0.1) until (RM:GetRunState(p) and RM:GetRunState(p).Floor_) or os.clock() - t > 15
task.wait(1)
local rs = RM:GetRunState(p)
rs.XPToNext = math.huge
local function fell(id)
	local e = ES:Spawn(id, p.Character.PrimaryPart.Position + Vector3.new(0, 2, 8), 1, RM:RunId(p), { noElite = true })
	task.wait(0.2)
	CB:ApplyDamageToEnemy(e, 1e8, { attacker = p })
	task.wait(0.4)
end
local book = MS.Book(prof)
fell("Skeleton")
check(book.Sword == 1, "a foe felled with a sword counts for swords: " .. tostring(book.Sword))
rs.WeaponId = "FrayedBow"
fell("Skeleton")
check(book.Bow == 1 and book.Sword == 1, "with a bow, for bows")
fell("Boss_SlimeKing")
check(book.Bow == 11, "a boss counts for ten: " .. tostring(book.Bow))
rs.WeaponId = "RustySword"

check(not CS:Owns(p, prof, "ShineWhetted"), "no shine yet")
CS:Equip(p, "ShineWhetted")
check(CS:Equipped(p, prof, "Shine") == "ShineNone", "and none can be worn")
book.Sword = 149
fell("Skeleton")
check(CS:Owns(p, prof, "ShineWhetted") and CS:Owns(p, prof, "ShineMoss") and not CS:Owns(p, prof, "ShineKindled"), "the 150th opens the first two")
check(p.Character:GetAttribute("WeaponMastery") == "Sword1", "the hero carries the rank: " .. tostring(p.Character:GetAttribute("WeaponMastery")))
CS:Equip(p, "ShineWhetted")
check(p.Character:GetAttribute("CosmeticShine") == "ShineWhetted", "worn")
book.Sword = 2499
fell("Skeleton")
check(CS:Owns(p, prof, "ShineMasterwork") and p.Character:GetAttribute("WeaponMastery") == "Sword3", "the 2500th opens the last")
workspace:SetAttribute("MasteryReady", true)
t = os.clock()
while workspace:GetAttribute("MasteryHold") and os.clock() - t < 120 do task.wait(0.2) end
for i, raw in { "x", { Sword = "x" }, { Sword = -5 }, { Sword = 0 / 0 }, { Nope = 1e9 } } do
	prof.Mastery = raw
	local ok = pcall(function() CS:Apply(p) MS:Add(p, "Sword", 1) end)
	check(ok and MS.Book(prof).Sword == 1 and CS:Equipped(p, prof, "Shine") == "ShineNone", "damaged book " .. i .. " is mended")
end
RM:EndRun(p, "Quit")
check(#errors == 0, "no errors " .. table.concat(errors, "\n"))
table.insert(lines, bad == 0 and "ALL RIGHT" or bad .. " WRONG")
workspace:SetAttribute("MasteryLog", table.concat(lines, "\n"))
workspace:SetAttribute("MasteryDone", true)
