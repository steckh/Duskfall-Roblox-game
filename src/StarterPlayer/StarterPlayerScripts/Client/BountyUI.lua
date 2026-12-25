-- BountyUI: the goals of the day and the week (Shared/Bounties).
-- The server sends them whole, with their words and progress, and pays them by
-- itself: this only shows them. It is reached from the home screen (the castle and
-- the lobbies share it) and from a run's menu.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Net = require(ReplicatedStorage.Shared.Net)
local Theme = require(ReplicatedStorage.Shared.Theme)
local IconFactory = require(script.Parent.IconFactory)
local UIKit = require(script.Parent.UIKit)

local BountyUI = {}
local COL = Theme.UI
local create = UIKit.create

local S: any -- shared with the other screens, see UIController
local win: any
local list: ScrollingFrame
local times: { [string]: TextLabel } = {}
local dot: Frame? = nil -- on the home screen's button
local data: any = nil -- the last BountyUpdate
local gotAt = 0 -- when it came, to count the time left down from there
local seenDay = 0 -- the day whose goals were looked at

-- "3d 4h", "5h 12m" or "12m"
local function span(seconds: number): string
	local m = math.max(1, math.ceil(seconds / 60))
	local h, d = m // 60, m // 1440
	if d > 0 then return ("%dd %dh"):format(d, h % 24) end
	return h > 0 and ("%dh %02dm"):format(h, m % 60) or ("%dm"):format(m)
end

local function drawTimes()
	if not data then return end
	local gone = os.clock() - gotAt
	for name, left in { Today = data.dayLeft, ["This week"] = data.weekLeft } do
		if times[name] then times[name].Text = ("New in %s"):format(span(left - gone)) end
	end
end

-- "Today", with the time left at the right
local function heading(name: string, order: number)
	local h = create("Frame", { Name = "Heading", BackgroundTransparency = 1, LayoutOrder = order, Size = UDim2.new(1, 0, 0, 24), Parent = list })
	UIKit.text(h, name, "head", { TextColor3 = COL.gold, Size = UDim2.new(0.5, 0, 1, 0) })
	times[name] = UIKit.text(h, "", "small", { TextXAlignment = Enum.TextXAlignment.Right, Position = UDim2.fromScale(0.5, 0), Size = UDim2.new(0.5, -12, 1, 0) })
end

local function card(b: any, order: number)
	local small = win.small
	local y = small and 6 or 10
	local c = UIKit.card(list, { Name = "Bounty_" .. b.id, LayoutOrder = order, Size = UDim2.new(1, 0, 0, small and 68 or 78), BackgroundTransparency = b.done and 0.6 or 0 })
	IconFactory.make(b.icon, {
		size = 44, color = b.done and COL.good or COL.gold, dim = b.done, zIndex = 1, parent = c, position = UDim2.new(0, 10, 0.5, 0), anchor = Vector2.new(0, 0.5),
	} :: any)
	UIKit.text(c, b.text, "head", { TextSize = 16, TextColor3 = b.done and COL.dim or COL.text, Position = UDim2.fromOffset(66, y), Size = UDim2.new(1, -200, 0, 22) })
	UIKit.text(c, b.done and "Done" or ("+%d ◈"):format(b.echoes), "strong", {
		TextColor3 = b.done and COL.good or COL.echo, TextXAlignment = Enum.TextXAlignment.Right, Position = UDim2.new(1, -130, 0, y), Size = UDim2.fromOffset(116, 22),
	})
	UIKit.text(c, b.done and ("Paid: %d Echoes."):format(b.echoes) or b.note, "small", { Position = UDim2.fromOffset(66, y + 20), Size = UDim2.new(1, -80, 0, 20) })
	if b.done then return end
	UIKit.bar(c, UDim2.fromOffset(66, y + 44), UDim2.new(1, -182, 0, 8), COL.gold, b.have / math.max(b.target, 1))
	UIKit.text(c, ("%d / %d"):format(b.have, b.target), "small", {
		TextXAlignment = Enum.TextXAlignment.Right, Position = UDim2.new(1, -110, 0, y + 38), Size = UDim2.fromOffset(96, 20),
	})
end

local function draw()
	UIKit.clear(list)
	table.clear(times)
	if not data then
		UIKit.empty(list, "The bounties are on their way.")
		return
	end
	heading("Today", 1)
	for i, b in data.daily do card(b, 1 + i) end
	heading("This week", 20)
	for i, b in data.weekly do card(b, 20 + i) end
	drawTimes()
end

-- a dot while today's goals haven't been looked at
local function drawDot()
	if not dot then
		local button = S.gui:FindFirstChild("Nav_Bounties", true)
		if not button then return end
		dot = create("Frame", {
			Name = "Dot", BackgroundColor3 = COL.gold, BorderSizePixel = 0, AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -12, 0.5, 0), Size = UDim2.fromOffset(8, 8), Visible = false, Parent = button,
		}, { UIKit.corner(4) })
	end
	(dot :: Frame).Visible = data ~= nil and data.day ~= seenDay
end

local function look()
	if data then seenDay = data.day end
	drawDot()
end

function BountyUI.Show()
	if not win then
		win = UIKit.window({ parent = S.gui, name = "BountiesOverlay", title = "Bounties", w = 720, h = 510, z = 30 })
		list = UIKit.scroll(win.body, UDim2.new(), UDim2.fromScale(1, 1), UIKit.list(6))
		-- a turned phone or another window size: the cards have two heights
		win.onLayout = function() if win.isOpen then draw() end end
	end
	if win.isOpen then return end
	win:open()
	draw()
	look()
	-- the time left goes on while the window is open
	local mine = {}
	win.ticking = mine
	task.spawn(function()
		while win.isOpen and win.ticking == mine do
			drawTimes()
			task.wait(5)
		end
	end)
end

function BountyUI.Close()
	if win then win:close(true) end
end

function BountyUI.Init(shared: any)
	S = shared
	Net:Get(Net.Names.BountyUpdate).OnClientEvent:Connect(function(d: any)
		data = d
		gotAt = os.clock()
		if win and win.isOpen then
			draw()
			look()
		else
			drawDot()
		end
	end)
	S.ui:AddRunMenu(35, "Bounties", "target", "Bounties", nil, function() BountyUI.Show() end)
end

return BountyUI
