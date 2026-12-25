-- Duskfall QA: looks, paths, saved runs, prestige and lairs, on the server
-- (Studio only; not part of the game). Set the workspace attribute QAStore
-- before Play. Results: workspace attribute SavesLog (SavesDone at the end).
local SSS = game.ServerScriptService.Server
local Shared = game.ReplicatedStorage.Shared
local RM, DS, PM, SS, PS, PR = require(SSS.RunManager), require(SSS.DataService), require(SSS.PlayerManager), require(SSS.SoulService), require(SSS.PathService), require(SSS.PrestigeService)
local Lair = require(SSS.LairService)
local Paths, Looks, SoulTree = require(Shared.Paths), require(Shared.HeroLooks), require(Shared.SoulTree)

local lines, bad = {}, 0
local function log(s) table.insert(lines, s); workspace:SetAttribute("SavesLog", table.concat(lines, "\n")) end
local function check(name: string, ok: any, got: any?)
	if not ok then bad += 1 end
	log((ok and "ok    " or "WRONG ") .. name .. ((not ok and got ~= nil) and ("  got " .. tostring(got)) or ""))
end
game:GetService("LogService").MessageOut:Connect(function(msg, kind)
	if msg:find("ContentId", 1, true) then return end -- (pictures of the tester's own avatar)
	if kind == Enum.MessageType.MessageError and not msg:find("TexturePack") then bad += 1 log("ERROR " .. msg:sub(1, 220)) end
end)

local p = game.Players:GetPlayers()[1] or game.Players.PlayerAdded:Wait()
while not DS:Get(p) or not p.Character do task.wait(0.2) end
local prof = DS:Get(p)
prof.TutorialDone, prof.HeroPicked, prof.SeenIntro = true, true, true
if RM:GetRunState(p) then RM:EndRun(p, "Quit") task.wait(1) end
prof.SavedRun = nil

local function begin(classId: string)
	RM:StartRun(p, classId)
	local t = os.clock()
	while not (RM:GetRunState(p) and RM:GetRunState(p).Floor_) and os.clock() - t < 12 do task.wait(0.1) end
	task.wait(0.5)
	return RM:GetRunState(p)
end

local function looks()
	PM:SetLook(p, "Mage", "F", "Crimson")
	check("look is kept", Looks.encode(Looks.of(prof, "Mage")) == "F:Crimson", Looks.encode(Looks.of(prof, "Mage")))
	PM:SetLook(p, "Mage", 5, { "x" })
	check("nonsense becomes the original look", Looks.encode(Looks.of(prof, "Mage")) == "M:Own", Looks.encode(Looks.of(prof, "Mage")))
	PM:SetLook(p, "Nobody", "F", "Black")
	check("an unknown hero is ignored", prof.HeroLook.Nobody == nil)
	PM:SetLook(p, "Assassin", "M", "Black")
	PM:SetLook(p, "*", "F")
	check("choosing for all keeps colours", Looks.encode(Looks.of(prof, "Assassin")) == "F:Black", Looks.encode(Looks.of(prof, "Assassin")))
end

local function shards()
	prof.Soul = { Shards = 10, Earned = 0, Nodes = {}, Ability = {}, Slots = { Warrior = 2, Mage = 1 }, Bosses = {} }
	prof.UnlockedClasses.Warrior = true
	RM:EndRun(p, "Quit")
	SS:OpenFor(p)
	check("old slots pay back 4+8+4", prof.Soul.Shards == 26, prof.Soul.Shards)
	SS:OpenFor(p)
	check("they pay back only once", prof.Soul.Shards == 26, prof.Soul.Shards)
	local id = RM:GetSelectedClass(p)
	local mine = Paths.ByClass[id]
	for _ = 1, 4 do SS:HandleAction(p, { op = "path", id = mine[1].Id }) end
	check("a path costs 2+4+6, then stops", prof.Soul.Shards == 14, prof.Soul.Shards)
	SS:HandleAction(p, { op = "path", id = mine[2].Id, walk = true })
	check("a path not opened can't be walked", prof.Soul.Paths[id].Active == mine[1].Id, prof.Soul.Paths[id].Active)
	SS:HandleAction(p, { op = "path", id = mine[2].Id })
	SS:HandleAction(p, { op = "path", id = mine[1].Id, walk = true })
	check("changing back is free", prof.Soul.Paths[id].Active == mine[1].Id and prof.Soul.Shards == 12, prof.Soul.Shards)
	for other, list in Paths.ByClass do
		if other ~= id then SS:HandleAction(p, { op = "path", id = list[1].Id }) check("another hero's path is refused", prof.Soul.Shards == 12, prof.Soul.Shards) break end
	end
	check("spent adds up", SoulTree.spent(prof.Soul) == 14, SoulTree.spent(prof.Soul))
	SS:ResetTree(p)
	check("Soul Rewind returns everything", prof.Soul.Shards == 26 and next(prof.Soul.Paths) == nil, prof.Soul.Shards)
end

-- a profile that played the old Duelist, moved to the Warrior on a table of its own
local function retired()
	local Retired = require(SSS.RetiredHeroes)
	local old: any = {
		SelectedClass = "Duelist",
		UnlockedClasses = { Warrior = true, Duelist = true },
		HeroLook = { Duelist = "F:Teal", Mage = "M:Own" },
		EquippedWeapon = { Duelist = "BentSpear", Warrior = "RustySword" },
		Gear = { Equip = { Duelist = { Helm = 1 }, Warrior = { Helm = 2 } } },
		Inventory = { Duelist = { "BentSpear", "RustySword" }, Warrior = { "RustySword" } },
		SkillLevels = { Duelist = { Might = 60, Vigor = 55 }, Warrior = { Might = 100 } },
		SkillPoints = { Duelist = 5, Warrior = 3 },
		Prestige = { Duelist = { Rank = 2, Marks = { "Might", "Might" } }, Warrior = { Rank = 1, Marks = { "Might" } } },
		WinsByClass = { Duelist = 4, Warrior = 1 },
		Soul = { Shards = 1, Ability = { Duelist = 2, Mage = 1 },
			Paths = { Duelist = { Active = "Fencer", Steps = { Fencer = 3, Spellblade = 1 } }, Mage = { Active = "Warlock", Steps = { Warlock = 1 } } } },
		SavedRun = { ClassId = "Duelist", Floor = 7 },
	}
	Retired.migrate(old)
	local left = old.SelectedClass == "Duelist" or old.SavedRun.ClassId == "Duelist"
	for _, t in { old.UnlockedClasses, old.HeroLook, old.EquippedWeapon, old.Gear.Equip, old.Inventory, old.SkillLevels, old.SkillPoints, old.Prestige, old.WinsByClass, old.Soul.Ability, old.Soul.Paths } do
		if t.Duelist ~= nil then left = true end
	end
	check("nothing of the Duelist is left", not left)
	check("weapons move over, none twice", #old.Inventory.Warrior == 2, table.concat(old.Inventory.Warrior, ","))
	check("earned skill points move over (3+5+15)", old.SkillPoints.Warrior == 23, old.SkillPoints.Warrior)
	check("the higher prestige is kept", old.Prestige.Warrior.Rank == 2, old.Prestige.Warrior.Rank)
	check("wins add up", old.WinsByClass.Warrior == 5, old.WinsByClass.Warrior)
	check("shards come back (1 + 5 + 14)", old.Soul.Shards == 20, old.Soul.Shards)
	check("other heroes are untouched", old.Soul.Ability.Mage == 1 and old.Soul.Paths.Mage.Active == "Warlock" and old.HeroLook.Mage == "M:Own" and old.EquippedWeapon.Warrior == "RustySword")
	Retired.migrate(old)
	check("moving again changes nothing", old.Soul.Shards == 20 and old.SkillPoints.Warrior == 23 and old.WinsByClass.Warrior == 5)
end

local function saved()
	prof.UnlockedClasses.Assassin = true
	prof.Soul.Paths = { Assassin = { Active = "Shadowdancer", Steps = { Shadowdancer = 3 } } }
	PM:SetLook(p, "Assassin", "F", "Teal")
	local run = begin("Assassin")
	if not run then check("a run starts", false) return end
	check("the run shows the look", p.Character:GetAttribute("HeroLook") == "F:Teal", p.Character:GetAttribute("HeroLook"))
	check("two path skills", #run.ExtraAbilities == 2, #run.ExtraAbilities)
	local dmg, speed = run.Modifiers.DamageMult, run.Modifiers.MoveSpeedMult
	PS:Buff(p, "Test", { DamageMult = { mult = 1.3 }, MoveSpeedMult = { mult = 1.2 } }, 60)
	PS:Ward(p, 0.25, 60)
	PS:Summon(p, run, "Shade", p.Character.HumanoidRootPart.Position, { life = 60, damage = 5 })
	check("the buff is on", math.abs(run.Modifiers.DamageMult - dmg * 1.3) < 1e-6 and PS:Allies(p) == 1)
	run.Floor = 10
	RM:SuspendRun(p)
	task.wait(1)
	local s = prof.SavedRun
	check("the run is saved without the buff", s and math.abs(s.Modifiers.DamageMult - dmg) < 1e-6 and math.abs(s.Modifiers.MoveSpeedMult - speed) < 1e-6, s and s.Modifiers.DamageMult)
	check("no ward, no allies left", s and s.Ward == nil and PS:Allies(p) == 0)
	local ok, err = pcall(function() return game:GetService("HttpService"):JSONEncode(s) end)
	check("the save can be stored", ok, err)
	RM:ResumeRun(p)
	local t = os.clock()
	while not (RM:GetRunState(p) and RM:GetRunState(p).Floor_) and os.clock() - t < 15 do task.wait(0.1) end
	task.wait(1)
	run = RM:GetRunState(p)
	check("it resumes on floor 11", run and run.Floor == 11, run and run.Floor)
	check("with its skills and damage", run and #run.ExtraAbilities == 2 and math.abs(run.Modifiers.DamageMult - dmg) < 1e-6)
	-- prestige from a saved run
	run.Floor = 10
	RM:SuspendRun(p)
	task.wait(1)
	local rank = prof.Prestige.Assassin and prof.Prestige.Assassin.Rank or 0
	local info = PR:InfoFor(p, prof.SavedRun)
	local echoes = prof.Echoes or 0
	RM:PrestigeSavedRun(p, "Might")
	task.wait(1)
	check("prestige is allowed at floor 10", info and info.ready, info and info.why)
	check("the rank goes up by one", prof.Prestige.Assassin and prof.Prestige.Assassin.Rank == rank + 1)
	check("and the run is spent, its Echoes paid", prof.SavedRun == nil and RM:GetRunState(p) == nil and (prof.Echoes or 0) > echoes, (prof.Echoes or 0) - echoes)
	run = begin("Assassin")
	check("a new run carries the mark", run and run.Prestige == rank + 1 and run.Modifiers.DamageMult > dmg, run and run.Modifiers.DamageMult)
	run.Floor = 10
	check("floor 10 is not enough for rank 2", not PR:InfoFor(p, run).ready)
	RM:EndRun(p, "Quit")
	task.wait(1)
end

local function lairs()
	local services = { DataService = DS, PlayerManager = PM, RunManager = RM }
	prof.Lair = nil
	for band = 1, 3 do
		local lore = require(SSS.LairLore).Lairs[band]
		if not lore then continue end
		local e = prof.Echoes or 0
		for i = 1, 3 do Lair.takeKeepsake(services, p, band, i) end
		local got = (prof.Echoes or 0) - e
		for i = 1, 3 do Lair.takeKeepsake(services, p, band, i) end
		check(("lair %d keepsakes pay once (%d)"):format(band, got), got > 0 and (prof.Echoes or 0) - e == got, (prof.Echoes or 0) - e)
	end
	local e = prof.Echoes or 0
	Lair.openHoard(services, p, 1)
	local got = (prof.Echoes or 0) - e
	Lair.openHoard(services, p, 2)
	check(("one hoard a day (%d)"):format(got), (prof.Echoes or 0) - e == got, (prof.Echoes or 0) - e)
end

for _, t in { { "looks", looks }, { "shards", shards }, { "retired", retired }, { "saved", saved }, { "lairs", lairs } } do
	local name, fn = t[1] :: string, t[2] :: any
	local ok, err = pcall(fn)
	if not ok then bad += 1 log("TEST ERROR " .. name .. ": " .. tostring(err)) end
end
log(bad == 0 and "ALL RIGHT" or bad .. " WRONG")
workspace:SetAttribute("SavesDone", true)
