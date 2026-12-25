--!strict
-- StairPanel (client)
-- The small panel at the top while a party chooses between the lit stair and the
-- dark one: both counts, this hero's own choice and the time left. The server
-- counts (RunManager, by the rules in Shared/Stairs) and sends a line when a vote
-- changes; the clock runs down here.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local Stairs = require(ReplicatedStorage.Shared.Stairs)
local Theme = require(ReplicatedStorage.Shared.Theme)
local UIKit = require(script.Parent.UIKit)
local UIController = require(script.Parent.UIController)

local StairPanel = {}

local COL = Theme.UI
local TUTORIAL = 74 -- the training card's height and a gap, while it is up

local panel: any
local clock: TextLabel
local lit: TextLabel
local dark: TextLabel
local endsAt = 0
local turn = 0

local function place()
	-- where a room's goal is shown (GoalPanel): no goal is on once the way is open
	local y = UIKit.compact() and UIKit.topbar() + 2 or 12
	local gui = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
	local training = gui and gui:FindFirstChild("Tutorial")
	if training and training:IsA("ScreenGui") and training.Enabled then y += TUTORIAL end
	panel.Position = UDim2.new(0.5, 0, 0, y)
	panel.Size = UDim2.fromOffset(math.min(310, UIKit.canvas().X - 540), 72)
end

local function hide()
	turn += 1
	panel.Visible = false
end

local function tick()
	clock.Text = tostring(math.max(0, math.ceil(endsAt - os.clock())))
end

local function show(d: any)
	endsAt = os.clock() + (tonumber(d.left) or 0)
	lit.Text = ("%sLit: %d"):format(d.mine == Stairs.LIT and "> " or "", d.lit or 0)
	dark.Text = ("%sDark: %d of %d"):format(d.mine == Stairs.DARK and "> " or "", d.dark or 0, d.of or 0)
	tick()
	if panel.Visible then return end
	turn += 1
	local mine = turn
	place()
	panel.Visible = true
	task.spawn(function()
		while turn == mine do
			task.wait(0.25)
			if turn ~= mine then return end
			tick()
			-- (the server says when it is over; this is for a word that got lost)
			if os.clock() > endsAt + 5 then hide() end
		end
	end)
end

function StairPanel:Init()
	panel = UIKit.slab({
		Name = "StairPanel", AnchorPoint = Vector2.new(0.5, 0), Size = UDim2.fromOffset(310, 72), Visible = false,
	})
	UIKit.text(panel, "Which way down?", "head", { Position = UDim2.fromOffset(14, 6), Size = UDim2.new(1, -66, 0, 22) })
	clock = UIKit.text(panel, "", "head", {
		Font = Theme.Fonts.Bold, TextSize = 20, TextXAlignment = Enum.TextXAlignment.Right,
		Position = UDim2.new(1, -54, 0, 6), Size = UDim2.fromOffset(40, 22),
	})
	lit = UIKit.text(panel, "", "strong", { TextColor3 = COL.gold, Position = UDim2.fromOffset(14, 28), Size = UDim2.new(0.4, -14, 0, 20) })
	dark = UIKit.text(panel, "", "strong", { TextColor3 = COL.echo, Position = UDim2.new(0.4, 6, 0, 28), Size = UDim2.new(0.6, -20, 0, 20) })
	UIKit.text(panel, "The dark needs more than half.", "small", { Position = UDim2.fromOffset(14, 48), Size = UDim2.new(1, -28, 0, 18) })
	panel.Parent = UIController:HudFrame() -- so it hides with the rest of the HUD
	UIKit.onResize("stairs", place)

	Net:Get(Net.Names.StairVote).OnClientEvent:Connect(function(d)
		if type(d) ~= "table" then return end
		if d.over then hide() else show(d) end
	end)
	for _, name in { Net.Names.FloorChanged, Net.Names.RunEnded, Net.Names.OpenHub, Net.Names.SanctuaryInfo } do
		Net:Get(name).OnClientEvent:Connect(hide)
	end
end

return StairPanel
