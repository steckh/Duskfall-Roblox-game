--!strict
-- RestUI (client)
-- Two screens for the rest sites (every 10 floors) and saved runs:
--   * the rest choice at the exit door: keep descending, or return to the
--     lobby for that depth with the run saved
--   * the saved-run tab: a small tab at the left edge that opens to show
--     what's saved, with Resume and Abandon (the lobby's portal and shrine do
--     the same). It hides while a menu is open, so it never covers one.
-- Both also offer prestige (PrestigeUI), as the quieter choice.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Net = require(ReplicatedStorage.Shared.Net)
local Theme = require(ReplicatedStorage.Shared.Theme)
local PrestigeUI = require(script.Parent.PrestigeUI)
local UIKit = require(script.Parent.UIKit)
local UISkin = require(script.Parent.UISkin)

local RestUI = {}
local player = Players.LocalPlayer
local gui: ScreenGui
local rest: any = nil
local lobbyPanel: Frame?

local COL = Theme.UI

local function choose(choice: string)
	Net:Get(Net.Names.RestChoice):FireServer(choice)
end
local function act(kind: string)
	Net:Get(Net.Names.SanctuaryAction):FireServer(kind)
end

function RestUI:CloseRest()
	if rest then
		rest:destroy()
		rest = nil
	end
end
function RestUI:CloseLobby()
	if lobbyPanel then lobbyPanel:Destroy(); lobbyPanel = nil end
end

-- the rest site at the exit of floor 10, 20, 30...
function RestUI:ShowRest(d)
	RestUI:CloseRest()
	-- among the other menus, so the prestige panel can open over it
	local win = UIKit.window({
		parent = player:WaitForChild("PlayerGui"):WaitForChild("RogueUI"), name = "RestOverlay", title = "A place to rest", w = 620, h = d.prestige and 372 or 312, z = 34,
	})
	rest = win
	win.title.TextColor3 = COL.gold
	local up = d.prestige and UIKit.TOUCH + 8 or 0
	local words = UIKit.scroll(win.body, UDim2.new(), UDim2.new(1, 0, 1, -64 - up), UIKit.list(10))
	UIKit.para(words, ("Floor %d is behind you, and the fire has mended you a little."):format(d.floor or 10), "body", 1)
	UIKit.para(words, ("Keep descending, or save the run and return to <b>%s</b>. It waits for you there, even after you leave the game. Castle upgrades stay locked while it's saved.")
		:format(d.lobby or "the lobby"), "body", 2, COL.dim)
	local go = UIKit.button(win.body, "Keep descending", "primary", UDim2.new(0.5, -6, 0, 52), UDim2.new(0, 0, 1, -52 - up), function()
		choose("continue")
		RestUI:CloseRest()
	end)
	go.Name = "Continue"
	UIKit.button(win.body, "Save and leave", "quiet", UDim2.new(0.5, -6, 0, 52), UDim2.new(0.5, 6, 1, -52 - up), function()
		choose("lobby")
		RestUI:CloseRest()
	end).Name = "Save"
	-- the server may refuse a prestige: this window stays until the run ends
	PrestigeUI.slot(win.body, d.prestige, UDim2.new(0, 0, 1, -UIKit.TOUCH), UDim2.new(1, 0, 0, UIKit.TOUCH), choose)
	win.first = function() return go end
	-- × means staying a while; walking back to the door asks again
	win.onClose = function()
		choose("stay")
		if rest == win then rest = nil end
		task.delay(0.2, function() win:destroy() end)
	end
	win:open()
end

-- in a lobby with a saved run
function RestUI:ShowLobby(d)
	RestUI:CloseRest()
	-- the server sends this a few times while a client loads in: keep a tab
	-- the hero has already opened as they left it
	local wasOpen = lobbyPanel ~= nil and lobbyPanel:GetAttribute("Open") == true
	RestUI:CloseLobby()

	local root = UIKit.create("Frame", { Name = "SavedRun", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }) :: Frame
	local card: Frame
	local function setOpen(open: boolean)
		card.Visible = open
		root:SetAttribute("Open", open)
	end
	-- lines up under the Store and Party buttons
	UIKit.sideButton(root, "SavedRunTab", 3, "hourglass", COL.gold, "Saved run", function() setOpen(not card.Visible) end)

	local extra = d.prestige and UIKit.TOUCH + 8 or 0
	card = UIKit.card(root, {
		Name = "Card", BackgroundColor3 = COL.panel, BackgroundTransparency = 0.04, Active = true, Position = UDim2.fromOffset(172, 88), Size = UDim2.fromOffset(330, 236 + extra),
	})
	UIKit.pad(16, 12).Parent = card
	UIKit.text(card, "Your saved run", "head", { Size = UDim2.new(1, 0, 0, 24) })
	UIKit.text(card, ("%s, level %d, floor %d cleared, %d gold.\nIt waits for you, even after you leave the game."):format(d.className or "Hero", d.level or 1, d.floor or 10, d.gold or 0), "small", {
		TextWrapped = true, Position = UDim2.fromOffset(0, 28), Size = UDim2.new(1, 0, 0, 38),
	})
	UIKit.button(card, "Resume descent", "primary", UDim2.new(1, 0, 0, UIKit.TOUCH), UDim2.fromOffset(0, 72), function() act("resume") end)
	PrestigeUI.slot(card, d.prestige, UDim2.fromOffset(0, 128), UDim2.new(1, 0, 0, UIKit.TOUCH), act)
	-- giving a run up is a choice with a reward, never the only way on
	local worth = "Abandon run" .. (d.worth and d.worth > 0 and ("  ·  +%d Echoes"):format(d.worth) or "")
	local confirm = false
	local ab: TextButton
	ab = UIKit.button(card, worth, "danger", UDim2.new(1, 0, 0, UIKit.TOUCH), UDim2.fromOffset(0, 128 + extra), function()
		if not confirm then
			confirm = true
			ab.Text = "This ends the run. Tap again"
			task.delay(3, function()
				if ab.Parent then confirm = false; ab.Text = worth end
			end)
			return
		end
		act("abandon")
	end)
	UIKit.text(card, "Pays its Echoes and unlocks upgrades again.", "small", { Position = UDim2.new(0, 0, 1, -24), Size = UDim2.new(1, 0, 0, 20) })
	setOpen(wasOpen)

	-- out of the way of every menu
	local function show() root.Visible = not (UISkin.MenuOpen() or UIKit.anyOpen()) end
	show()
	root.Parent = gui
	lobbyPanel = root
	task.spawn(function()
		while lobbyPanel == root do
			show()
			task.wait(0.15)
		end
	end)
end

function RestUI:Init()
	gui = UIKit.create("ScreenGui", {
		Name = "RestUI", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 20, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	})
	UIKit.fit(gui)
	gui.Parent = player:WaitForChild("PlayerGui")
end

return RestUI
