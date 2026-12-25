--!strict
-- GoalPanel (client)
-- The small panel at the top while a room has a goal: what to do, the time left,
-- how many nests are down, how the lamp holds. The server decides all of it
-- (Server/RoomGoals) and sends a line when something on it changes.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Net = require(ReplicatedStorage.Shared.Net)
local Theme = require(ReplicatedStorage.Shared.Theme)
local UIKit = require(script.Parent.UIKit)
local UIController = require(script.Parent.UIController)

local GoalPanel = {}

local COL = Theme.UI
local TUTORIAL = 74 -- the training card's height and a gap, while it is up

-- each goal's name, colour, and the line under it (from what the server sent)
local GOALS: { [string]: { title: string, color: Color3, line: (any) -> string } } = {
	lamp = { title = "Keep the lamp lit", color = COL.accent, line = function(d)
		return ("Keep the foes off it. Lamp: %d%%"):format(math.floor((d.frac or 0) * 100 + 0.5))
	end },
	nests = { title = "Break the nests", color = COL.good, line = function(d)
		return ("Nests broken: %d/%d"):format(d.done or 0, d.of or 0)
	end },
	thief = { title = "Catch the thief", color = COL.gold, line = function()
		return "Get close or bring it down."
	end },
	quiet = { title = "The quiet room", color = COL.echo, line = function(d)
		if (d.done or 0) == 0 then return "They are awake. Finish them off." end
		return ("Tread softly. Asleep: %d of %d"):format(d.done or 0, d.of or 0)
	end },
}

local panel: any
local title: TextLabel
local clock: TextLabel
local line: TextLabel
local fill: Frame
local track: Frame
local shown: string? = nil -- the goal on the panel

local function place()
	-- between the vitals and the map buttons, where a boss's bar would be (a goal
	-- room never has a boss); under Roblox's own buttons on a phone
	local down = UIKit.topbar()
	local y = UIKit.compact() and down + 2 or 12
	local gui = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
	local training = gui and gui:FindFirstChild("Tutorial")
	if training and training:IsA("ScreenGui") and training.Enabled then y += TUTORIAL end
	panel.Position = UDim2.new(0.5, 0, 0, y)
	panel.Size = UDim2.fromOffset(math.min(310, UIKit.canvas().X - 540), track.Visible and 66 or 54)
end

local function hide()
	shown = nil
	panel.Visible = false
end

local function show(d: any)
	local goal = GOALS[d.id]
	if not goal then return end
	title.Text = goal.title
	title.TextColor3 = goal.color
	line.Text = goal.line(d)
	clock.Text = d.left and ("%d:%02d"):format(d.left // 60, d.left % 60) or ""
	clock.TextColor3 = d.left and d.left <= 5 and COL.bad or COL.text
	-- the lamp's health, or the nests done
	local frac = d.frac or (d.id == "nests" and (d.done or 0) / math.max(1, d.of or 1)) or nil
	track.Visible = frac ~= nil
	if frac then
		fill.Size = UDim2.fromScale(math.clamp(frac, 0, 1), 1)
		fill.BackgroundColor3 = d.frac and frac < 0.35 and COL.bad or goal.color
	end
	if shown ~= d.id then
		shown = d.id
		place()
		panel.Visible = true
	end
end

function GoalPanel:Init()
	panel = UIKit.slab({
		Name = "GoalPanel", AnchorPoint = Vector2.new(0.5, 0), Size = UDim2.fromOffset(310, 66), Visible = false,
	})
	title = UIKit.text(panel, "", "head", { Position = UDim2.fromOffset(14, 6), Size = UDim2.new(1, -76, 0, 22) })
	clock = UIKit.text(panel, "", "head", {
		Font = Theme.Fonts.Bold, TextSize = 20, TextXAlignment = Enum.TextXAlignment.Right,
		Position = UDim2.new(1, -64, 0, 6), Size = UDim2.fromOffset(50, 22),
	})
	line = UIKit.text(panel, "", "body", { Position = UDim2.fromOffset(14, 28), Size = UDim2.new(1, -28, 0, 20) })
	fill = UIKit.bar(panel, UDim2.fromOffset(14, 52), UDim2.new(1, -28, 0, 6), COL.accent, 1)
	track = fill.Parent :: Frame
	panel.Parent = UIController:HudFrame() -- so it hides with the rest of the HUD
	UIKit.onResize("goal", place)

	Net:Get(Net.Names.RoomGoal).OnClientEvent:Connect(function(d)
		if type(d) ~= "table" then return end
		if d.over then
			if d.id == shown then hide() end
		else
			show(d)
		end
	end)
	-- the server says when it is over; these are for a word that got lost on the way out
	for _, name in { Net.Names.FloorChanged, Net.Names.RunEnded, Net.Names.OpenHub, Net.Names.SanctuaryInfo } do
		Net:Get(name).OnClientEvent:Connect(hide)
	end
end

return GoalPanel
