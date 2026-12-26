-- Duskfall QA: opens every menu one after another and runs ui_audit on each
-- (Studio only; not part of the game). Put ui_audit.lua beside it as the
-- ModuleScript QA_ui_audit, and paste this into a LocalScript in PlayerGui
-- while playing with the workspace attribute QAStore set. The result is the
-- attribute UiLog on PlayerGui (UiDone at the end). Screens the server opens
-- come through its own messages; for the Soul Tree, call SoulService:OpenFor(player)
-- on the server a moment after the start.
local player = game.Players.LocalPlayer
local gui = player:WaitForChild("PlayerGui")
local audit = require(gui:WaitForChild("QA_ui_audit"))
local C = player.PlayerScripts:WaitForChild("Client")
local UI, UIKit = require(C.UIController), require(C.UIKit)
local Castle, Gear, Coll, Party = require(C.CastleUI), require(C.GearUI), require(C.CollectionUI), require(C.PartyUI)
local Cosmetics = require(game.ReplicatedStorage.Shared.Cosmetics)
local Soul, Store = require(C.SoulTreeUI), require(C.StoreUI)
local Bag, Prestige, Hub, Run = require(C.WeaponBagUI), require(C.PrestigeUI), require(C.HubUI), require(C.RunUI)
local Remotes = game.ReplicatedStorage.Remotes

local lines = {}
gui:SetAttribute("UiDone", nil)
local function look(name: string)
	task.wait(1.1)
	for _, g in gui:GetChildren() do
		if g:IsA("ScreenGui") and g.Enabled then
			local ok, r = pcall(audit, g)
			local head, rest = tostring(r):match("^([^\n]*)\n?(.*)$")
			if not ok or (rest and rest ~= "") then table.insert(lines, "[" .. name .. "] " .. head .. "\n" .. (rest or "")) end
		end
	end
	gui:SetAttribute("UiLog", table.concat(lines, "\n"))
end
local function step(name: string, open: () -> (), close: (() -> ())?)
	local ok, err = pcall(open)
	if not ok then table.insert(lines, "[" .. name .. "] ERROR " .. tostring(err)) return end
	look(name)
	if close then pcall(close) end
	task.wait(0.25)
end
-- to look at one screen: set the attribute UiShow on PlayerGui to its name
local function clean()
	Castle.CloseAll(true) Gear.CloseAll() Coll.CloseAll() Party.Close() require(C.BountyUI).Close() require(C.TrophyUI).Close()
	UI:HideHub()
	Bag.Close() Prestige.Close() Hub.ClosePick()
	Store:Close()
end
local SHOW: { [string]: () -> () } = {
	hud = function() end, close = function() end,
	hub = function() UI:ShowHub() end,
	forge = function() UI:ShowForge() end, quests = function() UI:ShowQuests() end, pacts = function() UI:ShowPacts() end,
	bounties = function() UI:ShowBounties() end,
	daily = function() UI:ShowDaily("daily") end, weekly = function() UI:ShowDaily("weekly") end, rush = function() UI:ShowDaily("rush") end,
	trophies = function() UI:ShowTrophies() end, settings = function() UI:ShowSettings() end,
	stash = function() UI:ShowGear("stash") end, wares = function() UI:ShowGear("wares") end,
	armory = function() UI:ShowArmory({ id = "Warrior", name = "Warrior" }) end,
	wardrobe = function() UI:ShowWardrobe(Cosmetics.KINDS[1]) end, codex = function() UI:ShowCodex("Arsenal") end,
	mastery = function() UI:ShowCodex("Mastery") end, shines = function() UI:ShowWardrobe("Shine") end,
	party = function() Party.Open() end,
	bag = function() Bag.Open() end, build = function() Run.ShowBuild() end,
	prestige = function() Prestige.Open({ next = 1, className = "Warrior", ready = true }, function() end) end,
	pick = function() Hub.ShowPick({ classes = { { id = "Warrior", name = "Warrior", unlocked = true }, { id = "Mage", name = "Mage", unlocked = true }, { id = "Ranger", name = "Ranger", unlocked = true } } }, function() end) end,
	dawn = function() Run.ShowDawn({ canEndless = true }) end,
	respawn = function() Run.ShowRespawn() end,
	-- these two need the server to have opened the tree
	paths = function() Soul:_page("paths") end,
	tree = function() Soul:_page("tree") end,
	store = function() Remotes.StoreAction:FireServer({ op = "open" }) end,
}
gui:GetAttributeChangedSignal("UiShow"):Connect(function()
	local fn = SHOW[gui:GetAttribute("UiShow") or ""]
	if fn then
		pcall(clean)
		local name = gui:GetAttribute("UiShow")
		if name ~= "tree" and name ~= "paths" then Soul:Close() end
		local ok, err = pcall(fn)
		gui:SetAttribute("UiShown", ok and "ok" or tostring(err))
	end
end)
-- to check what is on screen now: set the attribute UiLook on PlayerGui to a name
gui:GetAttributeChangedSignal("UiLook"):Connect(function()
	local name = gui:GetAttribute("UiLook")
	if not name then return end
	gui:SetAttribute("UiLooked", nil)
	look(name)
	gui:SetAttribute("UiLooked", name)
end)
if gui:GetAttribute("UiOnlyShow") then return end

local v = workspace.CurrentCamera.ViewportSize
table.insert(lines, ("screen %dx%d scale %.2f compact %s"):format(v.X, v.Y, UIKit.scale(), tostring(UIKit.compact())))
UI:HideHub()
step("castle hud", function() UI:HideHub() end)
step("hero page", function() UI:ShowHub() end)
step("forge", function() UI:ShowForge() end, Castle.CloseAll)
step("quests", function() UI:ShowQuests() end, Castle.CloseAll)
step("bounties", function() UI:ShowBounties() end, require(C.BountyUI).Close)
step("pacts", function() UI:ShowPacts() end, Castle.CloseAll)
for _, k in { "daily", "weekly", "rush" } do step("contests " .. k, function() UI:ShowDaily(k) end, Castle.CloseAll) end
step("trophies", function() UI:ShowTrophies() end, function() require(C.TrophyUI).Close() end)
step("news", function() UI:ShowNews() end, function() require(C.NewsUI).Close() end)
step("settings", function() UI:ShowSettings() end, function() Castle.CloseAll(true) end)
step("gear stash", function() UI:ShowGear("stash") end, Gear.CloseAll)
step("gear wares", function() UI:ShowGear("wares") end, Gear.CloseAll)
step("armory", function() UI:ShowArmory({ id = "Warrior", name = "Warrior" }) end, Gear.CloseAll)
for _, k in Cosmetics.KINDS do step("wardrobe " .. k, function() UI:ShowWardrobe(k) end, Coll.CloseAll) end
for _, k in { "Foes", "Arsenal", "Mastery", "Boons", "Gear" } do step("codex " .. k, function() UI:ShowCodex(k) end, Coll.CloseAll) end
UI:HideHub()
step("party", function() Party.Open() end, Party.Close)
-- last, as nothing outside can close these two
local t0 = os.clock()
while not Soul:IsOpen() and os.clock() - t0 < 25 do task.wait(0.2) end
if Soul:IsOpen() then
	step("soul tree", function() end)
	step("paths", function() Soul:_page("paths") end, function() Soul:Close() end)
else
	table.insert(lines, "[soul tree] not opened")
end
step("store", function() Remotes.StoreAction:FireServer({ op = "open" }) end)
gui:SetAttribute("UiDone", true)
