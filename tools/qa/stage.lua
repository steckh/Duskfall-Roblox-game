-- Duskfall QA: a stage to look at things on (Studio only; not part of the game).
-- Set QAStore before Play, put this in a Script in ServerScriptService, then set
-- the workspace attribute Stage; StageDone answers.
--   "run Mage 5"      a shielded hero on that floor, foes gone
--   "combo Shatter"   that combined ability's effect 9 studs ahead
--   "signal look"     a word ahead of the hero, or a gesture ("signal wave")
--   "foe Skeleton 3"  so many of them standing ahead
--   "live Skeleton 3" the same, free to act
--   "hazard flood"    an untouched room of this floor gets it, and the hero in it
--   "weapon FirstWolf" that weapon in hand
--   "path Hollow/Beast" the next run is on that path
--   "look F:Crimson"  the hero's body and colour
--   "cast 2"          the first, second or third skill, ready at once
--   "beast"           the Hollow full, and let out ("beast full": only full)
--   "home"            back to the castle
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local SSS = game.ServerScriptService.Server
local RM, DS, ES, RC = require(SSS.RunManager), require(SSS.DataService), require(SSS.EnemyService), require(SSS.RoomController)
local Net = require(game.ReplicatedStorage.Shared.Net)
local CS = game:GetService("CollectionService")
local p = game.Players:GetPlayers()[1] or game.Players.PlayerAdded:Wait()
while not DS:Get(p) or not p.Character do task.wait(0.2) end
local prof = DS:Get(p)
prof.TutorialDone, prof.HeroPicked, prof.SeenIntro = true, true, true
for _, c in require(game.ReplicatedStorage.Shared.Classes).getOrdered() do prof.UnlockedClasses[c.Id] = true end

local function root(): BasePart return (p.Character :: any).HumanoidRootPart end
local function ahead(n: number): Vector3
	local r = root()
	local at = r.Position + r.CFrame.LookVector * n
	local params = RaycastParams.new()
	params.FilterDescendantsInstances = { p.Character :: any }
	local hit = workspace:Raycast(at + Vector3.new(0, 4, 0), Vector3.new(0, -20, 0), params)
	return hit and hit.Position or at
end
local DO: { [string]: (...string) -> () } = {}
function DO.home() if RM:GetRunState(p) then RM:EndRun(p, "Quit") task.wait(1) RM:HandleRespawnChoice(p, "hub") task.wait(2) end end
function DO.run(class: string, floor: string?)
	DO.home()
	prof.SavedRun = nil
	RM:StartRun(p, class, 4242)
	local t = os.clock()
	repeat task.wait(0.2) until (RM:GetRunState(p) and RM:GetRunState(p).Floor_) or os.clock() - t > 25
	local st = RM:GetRunState(p)
	st.XPToNext = 1e9
	if tonumber(floor or 1) > 1 then
		st.Floor = tonumber(floor) - 1
		RM:AdvanceFloor(p)
	end
	task.wait(3)
	local ff = Instance.new("ForceField")
	ff.Visible = false
	ff.Parent = p.Character
end
function DO.combo(id: string) Net:Get(Net.Names.PlayEffect):FireClient(p, { name = "Combo", id = id, cframe = CFrame.new(ahead(9) + Vector3.new(0, 2.5, 0)) }) end
function DO.weapon(id: string) RM:EquipWeapon(p, id) end
function DO.path(id: string) 
	local w = id:split("/")
	prof.Soul.Paths[w[1]] = { Active = w[2], Steps = { [w[2]] = 3 } }
end
function DO.look(text: string)
	local rs = RM:GetRunState(p)
	prof.HeroLook = prof.HeroLook or {}
	local w = text:split(":")
	if rs then prof.HeroLook[rs.ClassId] = { Body = w[1], Dye = w[2] } end;
	(p.Character :: any):SetAttribute("HeroLook", text)
end
function DO.cast(slot: string?)
	local AS = require(SSS.AbilityService)
	AS:Clear(p)
	RM:GetRunState(p).Mana = 1000
	AS:HandleRequest(p, root().CFrame.LookVector, tonumber(slot or 1))
end
function DO.beast(only: string?)
	RM:GetRunState(p).Hunger = 100
	p:SetAttribute("Hunger", 100)
	if not only then DO.cast("1") end
end
function DO.signal(id: string) Net:Get(Net.Names.Signal):FireClient(p, { id = id, at = ahead(12), by = p.UserId, name = p.DisplayName }) end
function DO.foe(id: string, n: string?)
	for _, e in CS:GetTagged("Enemy") do e:Destroy() end
	for i = 1, tonumber(n or 1) do
		local e = ES:Spawn(id, ahead(14) + Vector3.new((i - 1) * 5, 3, 0), RM:GetRunState(p).Floor, RM:RunId(p), { noElite = true })
		if e and e.PrimaryPart then e.PrimaryPart.Anchored = true end
	end
end
function DO.live(id: string, n: string?)
	DO.foe(id, n)
	for _, e in CS:GetTagged("Enemy") do if e.PrimaryPart then e.PrimaryPart.Anchored = false end end
end
function DO.hazard(id: string)
	local HZ, floor = require(SSS.Hazards), RM:GetRunState(p).Floor_
	for i, room in floor.rooms do
		if not room.entered and HZ:Force(room, floor, id, i) then
			root().CFrame = CFrame.new(room.center + Vector3.new(0, 4, 18))
			workspace:SetAttribute("StageAt", room.center)
			return
		end
	end
	error("no room takes it")
end
local n = 0
workspace:GetAttributeChangedSignal("Stage"):Connect(function()
	local order = workspace:GetAttribute("Stage")
	if not order then return end
	workspace:SetAttribute("Stage", nil)
	local w = order:split(" ")
	local ok, err = pcall(DO[w[1]], table.unpack(w, 2))
	n += 1
	workspace:SetAttribute("StageDone", n .. " " .. order .. " " .. (ok and "ok" or tostring(err)))
end)
workspace:SetAttribute("StageDone", "ready")
