-- Duskfall QA: server half of ui_tour (Studio only; not part of the game).
-- Set the workspace attribute UiOpen to "soul" (opens the Soul Tree for the
-- player), "run Mage" (starts a run), "xp 500" (levels up, so boons are offered)
-- "shop" (a merchant's stock, with gold to spend) or "quit". Needs the attribute QAStore, so only a test save is touched.
local SSS = game.ServerScriptService.Server
local RM, DS, SS = require(SSS.RunManager), require(SSS.DataService), require(SSS.SoulService)
assert(workspace:GetAttribute("QAStore"), "set QAStore first")
local p = game.Players:GetPlayers()[1] or game.Players.PlayerAdded:Wait()
while not DS:Get(p) do task.wait(0.2) end
local prof = DS:Get(p)
prof.TutorialDone, prof.HeroPicked, prof.SeenIntro = true, true, true
local function go()
	local word, rest = tostring(workspace:GetAttribute("UiOpen")):match("^(%a+) ?(.*)$")
	if word == "soul" then SS:OpenFor(p)
	elseif word == "run" then prof.UnlockedClasses[rest] = true RM:StartRun(p, rest)
	elseif word == "xp" then RM:_awardXP(p, RM:GetRunState(p), tonumber(rest) or 100)
	elseif word == "shop" then RM:GetRunState(p).Gold = 400 require(SSS.SpecialRooms):OpenShop(p, { id = 9001 })
	elseif word == "quit" then RM:EndRun(p, "Quit") end
end
workspace:GetAttributeChangedSignal("UiOpen"):Connect(go)
workspace:SetAttribute("UiReady", true)
