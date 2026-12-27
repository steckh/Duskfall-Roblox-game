--!strict
-- StrangerUI (client)
-- The talk with a stranger met in the dungeon: who they are, what they say, and
-- their two offers side by side, each with what it costs and what it gives. The
-- server writes the words (Server/StrangerService) and does the deal; it also
-- sends what a hero has promised, which the build sheet shows.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local Strangers = require(ReplicatedStorage.Shared.Strangers)
local Theme = require(ReplicatedStorage.Shared.Theme)
local UIKit = require(script.Parent.UIKit)

local StrangerUI = {}

local COL = Theme.UI
local create = UIKit.create

local S: any
local win: any
local line: TextLabel
local row: Frame
local last: any = nil

local function side(card: any, y: number, h: number, head: string, text: string, color: Color3)
	UIKit.text(card, head, "small", { TextColor3 = COL.dim, Position = UDim2.fromOffset(16, y), Size = UDim2.new(1, -32, 0, 18) })
	UIKit.text(card, text, "body", {
		TextColor3 = color, TextWrapped = true, TextTruncate = Enum.TextTruncate.AtEnd, TextYAlignment = Enum.TextYAlignment.Top,
		Position = UDim2.fromOffset(16, y + 19), Size = UDim2.new(1, -32, 0, h - 19),
	})
end

local function draw()
	local d = last
	if not d then return end
	UIKit.clear(row)
	local first: GuiObject? = nil
	local tall = row.AbsoluteSize.Y / UIKit.scale()
	-- the two halves share what is left between the title and the button
	local room = math.max(110, tall - 44 - UIKit.TOUCH - 18)
	for i, deal in d.deals do
		local card = UIKit.card(row, { Name = "Deal_" .. i, LayoutOrder = i, Size = UDim2.new(1 / #d.deals, -6, 1, 0) })
		UIKit.text(card, deal.title, "head", { TextSize = 18, TextColor3 = COL.gold, Position = UDim2.fromOffset(16, 12), Size = UDim2.new(1, -32, 0, 24) })
		local free = deal.give == ""
		local cut = free and 40 or math.floor(room * (deal.promise and 0.6 or 0.42))
		side(card, 42, cut, deal.promise and "You promise" or "You give", free and "Nothing" or deal.give, (free or deal.promise) and COL.text or COL.bad)
		side(card, 42 + cut + 4, room - cut - 4, "You get", deal.get, COL.good)
		local b = UIKit.button(card, deal.no or "Agree", deal.no and "quiet" or "primary", UDim2.new(1, -24, 0, UIKit.TOUCH), UDim2.new(0, 12, 1, -UIKit.TOUCH - 10), function()
			if deal.no then return end
			win:close(true)
			Net:Get(Net.Names.StrangerDeal):FireServer(i)
		end)
		b.Name = "Agree_" .. i
		UIKit.setButton(b, { on = deal.no == nil })
		if not first and not deal.no then first = b end
	end
	win.first = function() return first end
end

local function show(d: any)
	local who = Strangers.ById[d.id]
	if not who or type(d.deals) ~= "table" then return end
	last = d
	win.title.Text = who.Name
	line.Text = ("“%s”"):format(tostring(d.line or ""))
	win:money("Gold", ("● %d"):format(d.gold or 0), COL.gold)
	win:open()
	draw()
end

function StrangerUI.Close()
	if win then win:close(true) end
end

function StrangerUI.Init(shared: any)
	S = shared
	win = UIKit.window({ parent = S.gui, name = "StrangerOverlay", title = "A stranger", w = 760, h = 470 })
	line = UIKit.text(win.body, "", "body", {
		TextColor3 = COL.text, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Center, TextYAlignment = Enum.TextYAlignment.Center,
		Position = UDim2.fromOffset(24, 0), Size = UDim2.new(1, -48, 0, 46),
	})
	row = create("Frame", { Name = "Deals", BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 54), Size = UDim2.new(1, 0, 1, -54 - UIKit.TOUCH - 10), Parent = win.body }, { UIKit.list(12, true) })
	local on = UIKit.button(win.body, "Walk on", "quiet", UDim2.fromOffset(200, UIKit.TOUCH), UDim2.new(0.5, -100, 1, -UIKit.TOUCH), function() win:close() end)
	on.Name = "WalkOn"
	win.onLayout = function() if win.isOpen then draw() end end
	win.onClose = function()
		local who = last and Strangers.ById[last.id]
		if who then S.ctx.toast(("<b>%s</b>: %s"):format(who.Name, who.Bye)) end
	end

	Net:Get(Net.Names.StrangerTalk).OnClientEvent:Connect(function(d)
		if type(d) ~= "table" then return end
		if d.over then StrangerUI.Close() elseif d.carried then S.carried = d.carried else show(d) end
	end)
	for _, name in { Net.Names.FloorChanged, Net.Names.RunEnded, Net.Names.OpenHub, Net.Names.SanctuaryInfo, Net.Names.ShowUpgradeChoices } do
		Net:Get(name).OnClientEvent:Connect(StrangerUI.Close)
	end
	Net:Get(Net.Names.RunEnded).OnClientEvent:Connect(function() S.carried = nil end)
	game:GetService("Players").LocalPlayer:GetAttributeChangedSignal("Downed"):Connect(StrangerUI.Close)
end

return StrangerUI
