--!strict
-- PartyUI (client)
-- Playing with friends, up to four heroes in one dungeon:
--   * a Party button under the Store button in the castle; in a run a line in
--     the run's menu, and a row per friend under the vitals (tap one for the panel)
--   * the panel: invites waiting, your party, who else is here, and Roblox's own
--     invite prompt for friends who aren't in this server yet
--   * a card at the top of the screen when somebody invites you
--   * a marker over a friend who is down, so they can be found and raised
-- The server (PartyService) owns the party; this only shows PartyState and asks.
-- P or D-pad up opens the panel, for first person and gamepads.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GuiService = game:GetService("GuiService")
local SocialService = game:GetService("SocialService")
local UserInputService = game:GetService("UserInputService")
local Net = require(ReplicatedStorage.Shared.Net)
local Theme = require(ReplicatedStorage.Shared.Theme)
local Classes = require(ReplicatedStorage.Shared.Classes)
local UIController = require(script.Parent.UIController)
local UIKit = require(script.Parent.UIKit)
local UISkin = require(script.Parent.UISkin)

local PartyUI = {}
local player = Players.LocalPlayer
local ctx: any

local COL = Theme.UI
local ROW_W, ROW_GAP = 240, 6 -- teammate rows, as wide as the vitals
local POPUP_TIME = 25 -- seconds an invite card stays up
local INVITE_WAIT = 10 -- the server takes another invite to the same hero after this
local POPUP_TOP = 90 -- the invite card, under the top bar and a boss's name
local TOAST_TOP = 12 -- where notices start on their own while a menu is open

type Entry = { id: number, name: string }
type State = { max: number, leader: number?, members: { Entry }, invites: { Entry } }
local state: State = { max = 4, leader = nil, members = {}, invites = {} }

local gui: ScreenGui
local castleBtn: TextButton
local castleLabel: TextLabel
local castleDot: Frame -- an invite is waiting
local rowHolder: Frame
local rows: { any } = {}
local win: any
local list: ScrollingFrame
local popup: Frame
local popupText: TextLabel
local popupHint: TextLabel

local invited: { [number]: number } = {} -- userId -> when they can be asked again
local classSeen: { [number]: string } = {} -- the last hero each player wore
local asked: { [number]: boolean } = {} -- invites a card has already been shown for
local queue: { Entry } = {} -- cards still to show
local shown: Entry? = nil
local markers: { [number]: BillboardGui } = {}

local make = UIKit.create

local function send(op: string, id: number?)
	Net:Get(Net.Names.PartyAction):FireServer(op, id)
end

-- the hero a player is wearing (their body may be too far away to be loaded,
-- so the last one seen is kept)
local function classOf(id: number): any
	local p = Players:GetPlayerByUserId(id)
	local worn = p and p.Character and p.Character:GetAttribute("HeroOutfit")
	if typeof(worn) == "string" then classSeen[id] = worn end
	return Classes[classSeen[id] or ""]
end

-- everyone in the party but you
local function mates(): { Entry }
	local out = {}
	for _, m in state.members do
		if m.id ~= player.UserId then table.insert(out, m) end
	end
	return out
end

local function inParty(id: number): boolean
	for _, m in state.members do
		if m.id == id then return true end
	end
	return false
end

-- ===== friends from outside this server =====

-- Roblox's invite prompt; the link brings them here with an invite waiting
function PartyUI.InviteFriends()
	local ok, can = pcall(function() return SocialService:CanSendGameInviteAsync(player) end)
	local sent = false
	if ok and can then
		sent = pcall(function()
			local options = Instance.new("ExperienceInviteOptions")
			options.LaunchData = "party:" .. player.UserId
			SocialService:PromptGameInvite(player, options)
		end)
	end
	if not sent then UIController:Toast("Invites can't be sent from here right now.") end
end

-- ===== the panel =====

local render: () -> ()

local function heading(order: number, text: string)
	UIKit.text(list, text, "head", { TextColor3 = COL.gold, TextYAlignment = Enum.TextYAlignment.Bottom, Size = UDim2.new(1, 0, 0, 24), LayoutOrder = order })
end

local function note(order: number, text: string)
	UIKit.para(list, text, "small", order, COL.dim)
end

-- one hero: name, a line under it, and room for `right` px of buttons
local function heroRow(order: number, name: string, sub: string, subColor: Color3, right: number): Frame
	return UIKit.row(list, { order = order, h = 60, title = name, sub = sub, subColor = subColor, rightWidth = right })
end

-- a button in a row, `x` px from its right edge
local function rowButton(row: Instance, name: string, text: string, x: number, w: number, onClick: () -> (), color: Color3?): TextButton
	local b = UIKit.button(row, text, "quiet", UDim2.fromOffset(w, UIKit.TOUCH), UDim2.new(1, -x - w, 0.5, -UIKit.TOUCH / 2), onClick)
	b.Name = name
	if color then UIKit.setButton(b, { color = color }) end
	return b
end

-- a hero's line in the lists: their class, and the floor if they're on a run
local function describe(id: number): (string, Color3)
	local class = classOf(id)
	local p = Players:GetPlayerByUserId(id)
	local floor = p and p:GetAttribute("RunFloor")
	local text = class and class.Name or "Hero"
	if typeof(floor) == "number" then text ..= "  ·  Floor " .. floor end
	return text, class and class.Color or COL.dim
end

local function fill()
	UIKit.clear(list)
	local order = 0
	local function nextOrder(): number
		order += 1
		return order
	end

	if #state.invites > 0 then
		heading(nextOrder(), "Invites")
		for _, e in state.invites do
			local row = heroRow(nextOrder(), e.name, "invites you to their party", COL.dim, 164)
			rowButton(row, "Join_" .. e.id, "Join", 78, 82, function() send("accept", e.id) end, COL.good)
			rowButton(row, "No_" .. e.id, "No", 8, 64, function() send("decline", e.id) end)
		end
	end

	local leading = state.leader == player.UserId
	heading(nextOrder(), #state.members > 0 and ("Your party  %d/%d"):format(#state.members, state.max) or "Your party")
	if #state.members == 0 then
		note(nextOrder(), "Nobody yet. Invite a hero below, or bring a friend into this server.")
	end
	for _, m in state.members do
		local text, color = describe(m.id)
		local you = m.id == player.UserId
		local lead = m.id == state.leader
		local kick = leading and not you
		-- what the two of you are to each other, and what is next
		local title = m.title and (", " .. m.title) or ""
		if m.next then text ..= "  ·  " .. m.next end
		local row = heroRow(nextOrder(), m.name .. title .. (you and "  (you)" or ""), (lead and "Leader  ·  " or "") .. text, color, kick and 92 or 0)
		if kick then rowButton(row, "Kick_" .. m.id, "Kick", 8, 80, function() send("kick", m.id) end, COL.bad) end
	end
	if #state.members > 0 then
		local b = UIKit.button(list, "Leave party", "danger", UDim2.new(1, 0, 0, UIKit.TOUCH), nil, function() send("leave") end)
		b.Name = "Leave"
		b.LayoutOrder = nextOrder()
	end

	heading(nextOrder(), "Heroes here")
	local full = #state.members >= state.max
	local found = false
	for _, p in Players:GetPlayers() do
		if p == player or inParty(p.UserId) then continue end
		found = true
		local id = p.UserId
		local text, color = describe(id)
		local row = heroRow(nextOrder(), p.DisplayName, text, color, 116)
		local waiting = (invited[id] or 0) > os.clock()
		local b = rowButton(row, "Invite_" .. id, full and "Party full" or waiting and "Invited" or "Invite", 8, 104, function()
			if full or (invited[id] or 0) > os.clock() then return end
			invited[id] = os.clock() + INVITE_WAIT
			send("invite", id)
			render()
			task.delay(INVITE_WAIT + 0.1, function() render() end)
		end)
		UIKit.setButton(b, { on = not full and not waiting })
	end
	if not found then note(nextOrder(), "No one else is in this server yet.") end
end

function render()
	if not win.isOpen then return end
	local scroll = list.CanvasPosition
	win:redraw(fill)
	-- the list has no height until it is laid out again
	task.defer(function() list.CanvasPosition = scroll end)
end

local function buildPanel()
	win = UIKit.window({ parent = gui, name = "PartyOverlay", title = "Party", w = 520, h = 560 })
	list = UIKit.scroll(win.body, UDim2.new(), UDim2.new(1, 0, 1, -110), UIKit.list(8))
	UIKit.text(win.body, "The leader starts the run. Everyone keeps their own hero, boons, gold and rewards.", "small", {
		TextWrapped = true, Size = UDim2.new(1, 0, 0, 36), Position = UDim2.new(0, 0, 1, -100),
	})
	local b = UIKit.button(win.body, "Invite friends to this server", "primary", UDim2.new(1, 0, 0, 52), UDim2.new(0, 0, 1, -52), PartyUI.InviteFriends)
	b.Name = "InviteFriends"
	win.first = function()
		local first = state.invites[1]
		return first and list:FindFirstChild("Join_" .. first.id, true) or b
	end
end

-- ===== the invite card =====

-- notices over a menu wait below the card
local function placePopup()
	UIController:SetToastTop(popup.Visible and POPUP_TOP + popup.Size.Y.Offset + 8 or TOAST_TOP)
end

-- put away the card on screen and show the next one waiting, if any
local function nextPopup()
	local e = table.remove(queue, 1)
	shown = e
	popup.Visible = e ~= nil
	if e then
		popupText.Text = e.name .. " invites you to their party"
		local input = UserInputService.PreferredInput
		local touch = input == Enum.PreferredInput.Touch
		popupHint.Visible = not touch
		popupHint.Text = input == Enum.PreferredInput.Gamepad and "D-pad ↑ opens your party" or "P opens your party"
		popup.Size = UDim2.fromOffset(380, touch and 114 or 134)
		task.delay(POPUP_TIME, function()
			if shown == e then nextPopup() end
		end)
	end
	placePopup()
end

local function buildPopup()
	popup = UIKit.card(gui, {
		Name = "InviteCard", BackgroundColor3 = COL.panel, BackgroundTransparency = 0.04, Active = true, Size = UDim2.fromOffset(380, 134),
		AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, POPUP_TOP), Visible = false, ZIndex = 40,
	})
	popupText = UIKit.text(popup, "", "strong", { TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.new(1, -28, 0, 38), Position = UDim2.fromOffset(14, 10) })
	local function answer(op: string)
		local e = shown
		if not e then return end
		send(op, e.id)
		nextPopup()
	end
	local join = UIKit.button(popup, "Join", "primary", UDim2.new(0.5, -18, 0, UIKit.TOUCH), UDim2.fromOffset(14, 54), function() answer("accept") end)
	join.Name = "Join"
	UIKit.button(popup, "No", "quiet", UDim2.new(0.5, -18, 0, UIKit.TOUCH), UDim2.new(0.5, 4, 0, 54), function() answer("decline") end).Name = "No"
	popupHint = UIKit.text(popup, "", "small", { TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.new(1, 0, 0, 20), Position = UDim2.fromOffset(0, 108) })
end

-- ===== opening and closing =====

function PartyUI.Close()
	win:close()
end

function PartyUI.Open()
	-- never over a boon pick, a shop or the run's summary
	if win.isOpen or UISkin.MenuOpen() or UIKit.anyOpen() then return end
	if ctx.intro and ctx.intro:IsPlaying() then return end
	-- the panel lists the invites itself
	table.clear(queue)
	nextPopup()
	win:open()
	render()
end

function PartyUI.Toggle()
	if win.isOpen then PartyUI.Close() else PartyUI.Open() end
end

-- ===== the button and the teammate rows =====

local function buildButtons()
	castleBtn = UIKit.sideButton(gui, "PartyButton", 2, "helm", COL.echo, "Party", PartyUI.Toggle)
	castleBtn.Visible = false
	castleLabel = castleBtn:FindFirstChild("Label") :: TextLabel
	castleDot = castleBtn:FindFirstChild("Dot") :: Frame
	UIController:AddRunMenu(20, "Party", "helm", "Party", "P", PartyUI.Toggle)
	-- the rows live in the HUD, which places them, hides and shifts them
	rowHolder = make("Frame", { Name = "PartyRows", BackgroundTransparency = 1, Size = UDim2.fromOffset(ROW_W, 0), Parent = UIController:HudFrame() })
end

local function buildRows()
	for _, r in rows do r.frame:Destroy() end
	rows = {}
	-- tall enough for a thumb on touch
	local rowH = UIKit.touch() and UIKit.TOUCH or 40
	for i, m in mates() do
		local f = UIKit.card(rowHolder, {
			Name = "Mate_" .. m.id, BackgroundColor3 = COL.panel, BackgroundTransparency = 0.35, Selectable = false,
			Size = UDim2.new(1, 0, 0, rowH), Position = UDim2.fromOffset(0, (i - 1) * (rowH + ROW_GAP)),
		}, true)
		UIKit.text(f, (m.id == state.leader and "★ " or "") .. m.name, "tag", { TextColor3 = COL.text, Size = UDim2.new(1, -108, 0, 20), Position = UDim2.fromOffset(10, 3) })
		local class = UIKit.text(f, "", "small", { TextXAlignment = Enum.TextXAlignment.Right, Size = UDim2.fromOffset(90, 20), Position = UDim2.new(1, -100, 0, 3) })
		local fillBar = UIKit.bar(f, UDim2.new(0, 10, 1, -14), UDim2.new(1, -20, 0, 6), COL.hp, 1)
		-- takes the bar's place while there's no health worth showing
		local status = UIKit.text(f, "", "small", { Size = UDim2.new(1, -20, 0, 18), Position = UDim2.new(0, 10, 1, -20) })
		f.Activated:Connect(function() PartyUI.Toggle() end)
		table.insert(rows, { id = m.id, frame = f, class = class, track = fillBar.Parent, fill = fillBar, status = status })
	end
	local h = #rows > 0 and #rows * (rowH + ROW_GAP) - ROW_GAP or 0
	rowHolder.Size = UDim2.fromOffset(ROW_W, h)
	UIController:SetPartyRows(h)
end

local function updateRows()
	local myFloor = player:GetAttribute("RunFloor")
	for _, r in rows do
		local p = Players:GetPlayerByUserId(r.id)
		local char = p and p.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		local floor = p and p:GetAttribute("RunFloor")
		-- their health is only known while their body is loaded here
		local here = floor ~= nil and floor == myFloor and hum ~= nil and char:FindFirstChild("HumanoidRootPart") ~= nil
		local down = p ~= nil and p:GetAttribute("Downed") == true
		local class = classOf(r.id)
		r.class.Text = class and class.Name or ""
		r.class.TextColor3 = class and class.Color or COL.dim
		r.status.Text = down and "Down" or floor == nil and "between runs" or not here and ("Floor " .. tostring(floor)) or ""
		r.status.TextColor3 = down and COL.bad or COL.dim
		r.track.Visible = here and not down
		if here then
			r.fill.Size = UDim2.fromScale(math.clamp(hum.Health / math.max(hum.MaxHealth, 1), 0, 1), 1)
		end
	end
end

-- ===== friends who are down =====

local function updateMarkers()
	local wanted: { [number]: boolean } = {}
	for _, m in mates() do
		local p = Players:GetPlayerByUserId(m.id)
		local root = p and p.Character and p.Character:FindFirstChild("HumanoidRootPart")
		if not p or not root or p:GetAttribute("Downed") ~= true then continue end
		wanted[m.id] = true
		local bb = markers[m.id]
		if not bb then
			bb = make("BillboardGui", {
				Name = "DownMarker", ResetOnSpawn = false, AlwaysOnTop = true, LightInfluence = 0,
				Size = UDim2.fromOffset(136, 30), StudsOffsetWorldSpace = Vector3.new(0, 4, 0),
			}, {
				make("TextLabel", {
					Text = "Down · revive", Font = Theme.Fonts.Bold, TextSize = 16, TextColor3 = Color3.new(1, 1, 1),
					BackgroundColor3 = Color3.fromRGB(150, 30, 38), BackgroundTransparency = 0.15, BorderSizePixel = 0,
					Size = UDim2.new(1, -4, 1, -4), Position = UDim2.fromOffset(2, 2),
				}, { UIKit.corner(8), make("UIStroke", { Color = Color3.fromRGB(255, 130, 120), Thickness = 1.5, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }) }),
			}) :: BillboardGui
			bb.Parent = player:FindFirstChildOfClass("PlayerGui")
			markers[m.id] = bb
		end
		bb.Adornee = root :: BasePart
	end
	for id, bb in markers do
		if not wanted[id] then
			bb:Destroy()
			markers[id] = nil
		end
	end
end

-- the revive prompt on your own body is for your friends to hold
local function hideOwnPrompt()
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	local prompt = root and root:FindFirstChild("RevivePrompt")
	if prompt and prompt:IsA("ProximityPrompt") then prompt.Enabled = false end
end

-- ===== state =====

local function onState(d: any)
	state = { max = d.max or 4, leader = d.leader, members = d.members or {}, invites = d.invites or {} }
	castleLabel.Text = #state.members > 0 and ("Party %d/%d"):format(#state.members, state.max) or "Party"
	castleDot.Visible = #state.invites > 0
	UIController:SetRunBadge(#state.invites > 0)
	-- a card for each invite not seen before; none for those that are gone
	local open: { [number]: boolean } = {}
	for _, e in state.invites do
		open[e.id] = true
		if not asked[e.id] and not win.isOpen then table.insert(queue, e) end
		asked[e.id] = true
	end
	for id in asked do
		if not open[id] then asked[id] = nil end
	end
	for i = #queue, 1, -1 do
		if not open[queue[i].id] then table.remove(queue, i) end
	end
	if not shown or not open[shown.id] then nextPopup() end
	buildRows()
	updateRows()
	updateMarkers()
	render()
end

function PartyUI:Init(c)
	ctx = c
	gui = make("ScreenGui", {
		Name = "PartyUI", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 18,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}) :: ScreenGui
	UIKit.fit(gui)
	buildButtons()
	buildPanel()
	buildPopup()
	gui.Parent = player:WaitForChild("PlayerGui")

	Net:Get(Net.Names.PartyState).OnClientEvent:Connect(function(d)
		local ok, err = pcall(onState, d or {})
		if not ok then warn("[PartyUI] " .. tostring(err)) end
	end)
	Players.PlayerAdded:Connect(function() render() end)
	Players.PlayerRemoving:Connect(function(p)
		invited[p.UserId] = nil
		classSeen[p.UserId] = nil
		task.delay(0.2, render) -- once they're off the list
	end)
	player:GetAttributeChangedSignal("Downed"):Connect(hideOwnPrompt)

	UserInputService.InputBegan:Connect(function(input, processed)
		if processed then return end
		if input.KeyCode == Enum.KeyCode.P or (input.KeyCode == Enum.KeyCode.DPadUp and not GuiService.SelectedObject) then
			PartyUI.Toggle()
		end
	end)

	task.spawn(function()
		local wasInRun = ctx.state.inRun
		while gui.Parent do
			local menu = UISkin.MenuOpen() or (ctx.intro ~= nil and ctx.intro:IsPlaying())
			castleBtn.Visible = not ctx.state.inRun and not menu and not UIKit.anyOpen()
			-- a boon pick, the run's end or its start takes the screen from the panel
			if menu or ctx.state.inRun ~= wasInRun then PartyUI.Close() end
			wasInRun = ctx.state.inRun
			if ctx.state.inRun then updateRows() end
			updateMarkers()
			hideOwnPrompt()
			task.wait(0.2)
		end
	end)
	send("sync")
end

return PartyUI
