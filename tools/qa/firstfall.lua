-- Duskfall QA: when the revive is offered (Studio only; not part of the game).
-- Never on a player's first run, unless they hold a feather; from the second
-- run on, once a run. Set QAStore; put this into a Script in
-- ServerScriptService. Results: FirstFallLog, FirstFallDone.
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local SSS = game.ServerScriptService.Server
local RM, DS, CB = require(SSS.RunManager), require(SSS.DataService), require(SSS.CombatService)
local lines, bad = {}, 0
local function check(ok, what)
	if not ok then bad += 1 end
	table.insert(lines, (ok and "ok   " or "BAD  ") .. what)
	workspace:SetAttribute("FirstFallLog", table.concat(lines, "\n"))
end
local p = game.Players:GetPlayers()[1]
while not DS:Get(p) or not p.Character do task.wait(0.2) end
local prof = DS:Get(p)
prof.TutorialDone, prof.HeroPicked, prof.SeenIntro = true, true, true
prof.Store = prof.Store or {}
-- one run up to a killing blow: true when the hero went down instead of dying
local function fall(what: string, runs: number, feathers: number): (boolean, any)
	prof.TotalRuns, prof.SavedRun = runs, nil
	prof.Store.Feathers, prof.Store.AutoFeather = feathers, false
	RM:StartRun(p, "Warrior")
	local rs
	local t = os.clock()
	repeat task.wait(0.1); rs = RM:GetRunState(p) until (rs and rs.Floor_ and p.Character and p.Character.PrimaryPart) or os.clock() - t > 30
	task.wait(3)
	rs.LastStandUsed = true
	workspace:SetAttribute("FirstFallCase", what)
	t = os.clock()
	while RM:GetRunState(p) == rs and not rs.Downed and os.clock() - t < 20 do
		for _, f in p.Character:GetChildren() do if f:IsA("ForceField") then f:Destroy() end end
		CB:ApplyDamageToPlayer(p, 90, p.Character:GetPivot().Position + Vector3.new(4, 0, 0))
		task.wait(0.4)
	end
	return rs.Downed == true, rs
end
local function over(rs)
	local t = os.clock()
	while RM:GetRunState(p) == rs and os.clock() - t < 20 do task.wait(0.2) end
	return RM:GetRunState(p) ~= rs
end
local function home()
	task.wait(3)
	require(SSS.PlayerManager):SendToHub(p, true)
	task.wait(3)
end
local function run()
	local down, rs = fall("first", 0, 0)
	check(not down and over(rs), "first run: the hero dies, nothing is offered")
	check(prof.TotalRuns == 1, "and it counts as a finished run: " .. tostring(prof.TotalRuns))
	home()
	down, rs = fall("second", 1, 0)
	check(down and rs.PanelOffer == true, "second run: the revive is offered")
	CB:HandleReviveChoice(p, "giveup")
	check(over(rs), "giving up ends it")
	home()
	down, rs = fall("feather", 0, 1)
	check(down and rs.PanelOffer == true, "first run with a feather in hand: they may use it")
	CB:HandleReviveChoice(p, "use")
	task.wait(3.5)
	local hum = p.Character:FindFirstChildOfClass("Humanoid")
	check(not rs.Downed and hum.Health > 1 and prof.Store.Feathers == 0, "and they rise for it")
	local before = hum.Health
	CB:ApplyDamageToPlayer(p, 10, p.Character:GetPivot().Position + Vector3.new(4, 0, 0))
	check(hum.Health < before, "and can be hurt again")
end
local ok, err = xpcall(run, debug.traceback)
if not ok then check(false, tostring(err)) end
pcall(function() RM:EndRun(p, "Quit") end)
table.insert(lines, bad == 0 and "ALL RIGHT" or bad .. " BAD")
workspace:SetAttribute("FirstFallLog", table.concat(lines, "\n"))
workspace:SetAttribute("FirstFallDone", true)
