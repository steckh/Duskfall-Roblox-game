-- NewsUI: the News page, with what changed in each update (Shared/News).
-- The castle's notice board and the castle menu's News button open it. A
-- returning hero who hasn't been told about the newest update gets one notice
-- and a dot on that button, which goes once the page has been opened
-- (Server/NewsBoard decides who, and remembers it).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local News = require(ReplicatedStorage.Shared.News)
local Theme = require(ReplicatedStorage.Shared.Theme)
local UIKit = require(script.Parent.UIKit)

local NewsUI = {}
local player = Players.LocalPlayer
local COL = Theme.UI
local create = UIKit.create

local S: any -- shared with the other screens, see UIController
local win: any
local dot: any
local read, told = false, false

local function build()
	win = UIKit.window({ parent = S.gui, name = "NewsOverlay", title = "What's New", w = 680, h = 580, z = 30 })
	local list = UIKit.scroll((UIKit.page(win.body)), UDim2.new(), UDim2.fromScale(1, 1), UIKit.list(6))
	local order = 0
	local function line(text: string, style: string, color: Color3?): TextLabel
		order += 1
		local l = UIKit.para(list, text, style, order, color)
		l.RichText = false -- plain words: a stray < or & in them stays as typed
		return l
	end
	local entries = News.released()
	for i, e in entries do
		line(e.Title, "head", COL.gold).TextSize = 21
		line(e.Date, "small", COL.dim)
		for _, text in e.Lines do line("•  " .. text, "body") end
		if i < #entries then
			order += 1
			create("Frame", { Name = "Gap", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 14), LayoutOrder = order, Parent = list })
		end
	end
	if #entries == 0 then UIKit.empty(list, "Nothing new yet.") end
end

function NewsUI.Show()
	read = true
	if dot then dot.Visible = false end
	if not win then build() end
	win:open()
end

function NewsUI.Close()
	if win then win:close(true) end
end

local function hint()
	if read or told or player:GetAttribute("NewsHint") == nil then return end
	told = true
	if dot then dot.Visible = true end
	-- on a slow device the loading screen may still be up, and would hide it
	local gui = player:FindFirstChild("PlayerGui")
	while gui and gui:FindFirstChild("DuskfallLoading") do task.wait(0.5) end
	if read then return end
	-- (the depth lobbies have no board, but every one has a Heroes stand)
	S.ui:Toast("Duskfall has changed since you were last here. Read it under <b>News</b> at the Heroes stand.", "Rare", "rune")
end

function NewsUI.Init(shared: any)
	S = shared
	local button = S.gui:FindFirstChild("Nav_News", true)
	if button then
		-- as on the Daily button (HubUI)
		dot = create("Frame", {
			Name = "Dot", BackgroundColor3 = COL.gold, BorderSizePixel = 0, AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -12, 0.5, 0), Size = UDim2.fromOffset(8, 8), Visible = false, Parent = button,
		}, { UIKit.corner(4) })
	end
	player:GetAttributeChangedSignal("NewsHint"):Connect(hint)
	task.spawn(hint)
end

return NewsUI
