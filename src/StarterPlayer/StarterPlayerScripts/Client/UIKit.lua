-- UIKit: the parts every menu is made of, so they all look and act alike.
--   window   the shell: dimmed screen, one panel with a thin gold edge, title
--            left, currencies right, × in the top right corner
--   tabs, card, row, button, sideButton, scroll, grid, bar, text, para, empty
--   fit      one scale for every ScreenGui. Menus are drawn for 1280x720; a
--            small screen keeps text readable and windows fill it instead
-- Buttons come in three kinds: primary (one filled per screen), quiet, danger.

local GuiService = game:GetService("GuiService")
local MarketplaceService = game:GetService("MarketplaceService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Theme = require(ReplicatedStorage.Shared.Theme)
local IconFactory = require(script.Parent.IconFactory)

local UIKit = {}

local COL = Theme.UI
local BOLD, REGULAR, HEADER = Theme.Fonts.Bold, Theme.Fonts.Regular, Theme.Fonts.Header
UIKit.GOLD = Color3.fromRGB(214, 168, 92) -- the one accent line on a window
UIKit.RAISED = COL.panel2:Lerp(COL.text, 0.1) -- quiet buttons, on panels and cards alike
UIKit.TOUCH = 48 -- the least height of anything you tap (about 41px on a phone)

local DIM = 0.3 -- how clear the world stays behind a menu (InputController reads < 0.5 as "a menu is open")
local MOVE = TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local LEAVE = TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.In)

-- ===== instances =====

local function create(class: string, props: { [string]: any }?, children: { Instance }?): any
	local o = Instance.new(class)
	for k, v in props or {} do
		if k ~= "Parent" then (o :: any)[k] = v end
	end
	for _, c in children or {} do c.Parent = o end
	-- the parent goes last, so nothing is laid out half built
	if props and props.Parent then o.Parent = props.Parent end
	return o
end
UIKit.create = create

function UIKit.corner(px: number): UICorner
	return create("UICorner", { CornerRadius = UDim.new(0, px) })
end
local corner = UIKit.corner

function UIKit.pad(x: number, y: number?): UIPadding
	local v = y or x
	return create("UIPadding", {
		PaddingLeft = UDim.new(0, x), PaddingRight = UDim.new(0, x), PaddingTop = UDim.new(0, v), PaddingBottom = UDim.new(0, v),
	})
end

function UIKit.list(gap: number, horizontal: boolean?): UIListLayout
	return create("UIListLayout", {
		Padding = UDim.new(0, gap), SortOrder = Enum.SortOrder.LayoutOrder,
		FillDirection = horizontal and Enum.FillDirection.Horizontal or Enum.FillDirection.Vertical,
	})
end

-- destroy the frames, labels and buttons in a holder, not its layout
function UIKit.clear(holder: Instance)
	for _, c in holder:GetChildren() do
		if c:IsA("GuiObject") then c:Destroy() end
	end
end

function UIKit.gamepad(): boolean
	return UserInputService.PreferredInput == Enum.PreferredInput.Gamepad
end
function UIKit.touch(): boolean
	return UserInputService.PreferredInput == Enum.PreferredInput.Touch
end

-- ===== one scale for every screen =====

local fitted: { UIScale } = {}
local resizers: { [any]: () -> () } = {}
local reference: ScreenGui? = nil

local function screenSize(): Vector2
	-- a ScreenGui leaves out the notch, the camera's viewport doesn't
	if reference and reference.AbsoluteSize.X > 0 then return reference.AbsoluteSize end
	local cam = workspace.CurrentCamera
	return cam and cam.ViewportSize or Vector2.new(1280, 720)
end

function UIKit.scale(): number
	local v = screenSize()
	local floor = math.min(0.86, v.X / 800, v.Y / 420)
	return math.clamp(math.min(v.X / 1280, v.Y / 720), floor, 1.25)
end

-- the screen in the units sizes are written in
function UIKit.canvas(): Vector2
	return screenSize() / UIKit.scale()
end

-- a phone: windows fill the screen and lists take the room of margins
function UIKit.compact(): boolean
	return UIKit.canvas().Y < 560
end

-- Roblox's own buttons across the top: how far down they reach, and where the
-- free stretch between them starts and ends
function UIKit.topbar(): (number, number, number)
	local s = UIKit.scale()
	local size = screenSize()
	local down, left, right = GuiService:GetGuiInset().Y, 0, size.X
	local ok, free = pcall(function() return GuiService.TopbarInset end)
	if ok and typeof(free) == "Rect" and free.Width > 0 then
		left, right = free.Min.X, math.min(free.Max.X, size.X)
	elseif down > 0 then
		left = 120
	end
	return down / s, left / s, right / s
end

local function refit()
	local s = UIKit.scale()
	for _, u in fitted do u.Scale = s end
	for _, fn in resizers do fn() end
end

local pending = false
local function refitSoon()
	if pending then return end
	pending = true
	task.defer(function()
		pending = false
		refit()
	end)
end

-- give a ScreenGui the shared scale
function UIKit.fit(gui: ScreenGui)
	table.insert(fitted, create("UIScale", { Scale = UIKit.scale(), Parent = gui }))
	if not reference then
		reference = gui
		gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(refitSoon)
		workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(refitSoon)
		pcall(function() GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(refitSoon) end)
		refitSoon()
	end
end

-- run `fn` now and whenever the screen changes; `key` replaces or removes it
function UIKit.onResize(key: any, fn: (() -> ())?)
	resizers[key] = fn
	if fn then fn() end
end

-- ===== text =====

local STYLES: { [string]: { any } } = {
	title = { HEADER, 24, COL.text },
	head = { BOLD, 18, COL.text },
	strong = { BOLD, 15, COL.text },
	body = { REGULAR, 16, COL.text },
	small = { REGULAR, 14, COL.dim },
	tag = { BOLD, 14, COL.dim },
}

-- a label in one of the shared styles; `props` overrides or adds
function UIKit.text(parent: Instance?, text: string, style: string, props: { [string]: any }?): TextLabel
	local st = STYLES[style]
	local p: { [string]: any } = {
		Text = text, Font = st[1], TextSize = st[2], TextColor3 = st[3], BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
		Size = UDim2.new(1, 0, 0, st[2] + 6),
	}
	for k, v in props or {} do p[k] = v end
	-- wrapped text reads from the top, and shows all of itself
	if p.TextWrapped then
		if not (props and props.TextTruncate) then p.TextTruncate = Enum.TextTruncate.None end
		if not (props and props.TextYAlignment) then p.TextYAlignment = Enum.TextYAlignment.Top end
	end
	p.Parent = parent
	return create("TextLabel", p)
end

-- a paragraph that grows with its text, for a scrolling column
function UIKit.para(parent: Instance?, text: string, style: string, order: number, color: Color3?): TextLabel
	return UIKit.text(parent, text, style, {
		TextWrapped = true, RichText = true, AutomaticSize = Enum.AutomaticSize.Y, Size = UDim2.new(1, 0, 0, 0), LayoutOrder = order,
		TextColor3 = color or COL.text,
	})
end

-- one sentence where a list has nothing in it
function UIKit.empty(parent: Instance, text: string): TextLabel
	return UIKit.text(parent, text, "body", {
		Name = "Empty", TextColor3 = COL.dim, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Center, Size = UDim2.new(1, 0, 0, 96),
	})
end

-- ===== buttons =====

local KINDS = {
	primary = { COL.accent, COL.bg },
	quiet = { UIKit.RAISED, COL.text },
	danger = { COL.panel, COL.bad },
}

-- change a button's text, kind, or whether it can be pressed (`on`)
function UIKit.setButton(b: TextButton, o: { text: string?, kind: string?, on: boolean?, color: Color3? })
	if o.text then b.Text = o.text end
	if o.kind then b:SetAttribute("Kind", o.kind) end
	if o.on ~= nil then b:SetAttribute("Off", not o.on) end
	local kind = b:GetAttribute("Kind") :: string
	local off = b:GetAttribute("Off") == true
	local k = KINDS[kind] or KINDS.quiet
	b.BackgroundColor3 = off and COL.panel2 or k[1]
	b.BackgroundTransparency = off and 0.35 or 0
	b.TextColor3 = off and COL.dim or o.color or k[2]
	-- Roblox darkens a pressed button by itself; a dead one shouldn't react
	b.AutoButtonColor = not off
	local edge = b:FindFirstChild("Edge") :: UIStroke?
	if edge then
		edge.Enabled = kind == "danger" or off
		edge.Color = (kind == "danger" and not off) and COL.bad or COL.stroke
		edge.Transparency = off and 0.6 or 0.25
	end
end

function UIKit.button(parent: Instance?, text: string, kind: string, size: UDim2, pos: UDim2?, onClick: (() -> ())?): TextButton
	local b = create("TextButton", {
		Name = "Button", Text = text, Font = BOLD, TextSize = kind == "primary" and 18 or 16, Size = size, Position = pos or UDim2.new(),
		BorderSizePixel = 0, TextTruncate = Enum.TextTruncate.AtEnd,
	}, { corner(8), create("UIStroke", { Name = "Edge", Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }) })
	UIKit.setButton(b, { kind = kind })
	if onClick then
		b.Activated:Connect(function()
			if not b:GetAttribute("Off") then onClick() end
		end)
	end
	b.Parent = parent
	return b
end

-- what a price button says: the price, or how much is missing
function UIKit.price(verb: string, cost: number, have: number, unit: string): (string, boolean)
	if have >= cost then return ("%s  ·  %d %s"):format(verb, cost, unit), true end
	return ("Need %d more %s"):format(math.ceil(cost - have), unit), false
end

-- a pass's price in Robux, asked of Roblox once, so a button can name it
-- before the purchase prompt does
local passPrices: { [number]: number } = {}
function UIKit.passPrice(passId: number, fn: (number) -> ())
	if passPrices[passId] then fn(passPrices[passId]); return end
	task.spawn(function()
		local ok, info = pcall(function()
			return MarketplaceService:GetProductInfo(passId, Enum.InfoType.GamePass)
		end)
		if ok and info and info.PriceInRobux then
			passPrices[passId] = info.PriceInRobux
			fn(info.PriceInRobux)
		end
	end)
end
UIKit.ROBUX = utf8.char(0xE002)

-- a round-cornered square with a drawn icon
function UIKit.iconButton(parent: Instance?, glyph: string, color: Color3, name: string, pos: UDim2, onClick: () -> ()): TextButton
	local b = create("TextButton", {
		Name = name, Text = "", AutoButtonColor = true, BackgroundColor3 = COL.panel, BackgroundTransparency = 0.3, BorderSizePixel = 0,
		Size = UDim2.fromOffset(UIKit.TOUCH, UIKit.TOUCH), Position = pos,
	}, { corner(10) })
	UIKit.glyph(b, glyph, color, 26, UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5))
	b.Activated:Connect(onClick)
	b.Parent = parent
	return b
end

-- the castle's own buttons, stacked at the left edge: Store, Party, saved run.
-- An icon, a word, and a "Dot" that lights up when something waits there
function UIKit.sideButton(parent: Instance?, name: string, place: number, glyph: string, color: Color3, text: string, onClick: () -> ()): TextButton
	local b = create("TextButton", {
		Name = name, Text = "", AutoButtonColor = true, BackgroundColor3 = COL.panel, BackgroundTransparency = 0.25, BorderSizePixel = 0,
		Size = UDim2.fromOffset(140, UIKit.TOUCH), Position = UDim2.fromOffset(16, 88 + (place - 1) * (UIKit.TOUCH + 8)),
	}, { corner(10) })
	UIKit.glyph(b, glyph, color, 20, UDim2.new(0, 12, 0.5, 0), Vector2.new(0, 0.5))
	UIKit.text(b, text, "strong", { Name = "Label", Position = UDim2.fromOffset(42, 0), Size = UDim2.new(1, -46, 1, 0) })
	create("Frame", {
		Name = "Dot", BackgroundColor3 = COL.bad, BorderSizePixel = 0, Size = UDim2.fromOffset(12, 12), Position = UDim2.new(1, -8, 0, -4), Visible = false, Parent = b,
	}, { corner(6) })
	b.Activated:Connect(onClick)
	b.Parent = parent
	return b
end

-- the bare drawing, without a badge around it
function UIKit.glyph(parent: Instance, glyph: string, color: Color3, size: number, pos: UDim2?, anchor: Vector2?): Frame
	local f = create("Frame", {
		Name = "Glyph", BackgroundTransparency = 1, Size = UDim2.fromOffset(size, size), Position = pos or UDim2.new(), AnchorPoint = anchor or Vector2.zero,
	})
	IconFactory.glyph(glyph, f, color, nil, 1, size)
	f.Parent = parent
	return f
end

-- ===== cards and rows =====

-- a flat card; as a button when it can be picked
function UIKit.card(parent: Instance?, props: { [string]: any }?, asButton: boolean?): any
	local p: { [string]: any } = { BackgroundColor3 = COL.panel2, BorderSizePixel = 0 }
	if asButton then p.Text = ""; p.AutoButtonColor = true end
	for k, v in props or {} do p[k] = v end
	p.Parent = nil
	local c = create(asButton and "TextButton" or "Frame", p, {
		corner(10),
		create("UIStroke", { Name = "Edge", Thickness = 2, Color = COL.gold, Enabled = false, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }),
	})
	c.Parent = parent
	return c
end

-- ring the card that is picked or worn
function UIKit.mark(card: Instance, color: Color3?)
	local e = card:FindFirstChild("Edge") :: UIStroke?
	if not e then return end
	e.Enabled = color ~= nil
	if color then e.Color = color end
end

-- a list row: icon, title over a line of detail, and a value on the right
function UIKit.row(parent: Instance?, o: { [string]: any }): any
	local h = o.h or 64
	local card = UIKit.card(nil, {
		Name = o.name or "Row", Size = UDim2.new(1, 0, 0, h), LayoutOrder = o.order or 0,
		BackgroundTransparency = o.faint and 0.5 or 0,
	}, o.onClick ~= nil)
	local x = 12
	if o.icon then
		local size = math.min(h - 16, 48)
		IconFactory.make(o.icon, {
			size = size, color = o.iconColor or COL.gold, rarity = o.rarity or "Common", dim = o.dim, zIndex = 1, parent = card,
			position = UDim2.new(0, 8, 0.5, 0), anchor = Vector2.new(0, 0.5),
		} :: any)
		x = size + 20
	end
	local right = o.rightWidth or (o.right and 120 or 0)
	local two = o.sub ~= nil and o.sub ~= ""
	local w = UDim2.new(1, -x - right - 16, 0, 22)
	UIKit.text(card, o.title or "", "head", {
		Name = "Title", TextSize = 16, TextColor3 = o.titleColor or COL.text, RichText = o.rich == true, Size = w,
		Position = UDim2.new(0, x, 0.5, two and -21 or -11),
	})
	if two then
		UIKit.text(card, o.sub, "small", {
			Name = "Sub", RichText = o.rich == true, TextColor3 = o.subColor or COL.dim, Size = w, Position = UDim2.new(0, x, 0.5, 1),
		})
	end
	if o.right then
		UIKit.text(card, o.right, "strong", {
			Name = "Right", TextColor3 = o.rightColor or COL.dim, TextXAlignment = Enum.TextXAlignment.Right, RichText = o.rich == true,
			Size = UDim2.new(0, right, 0, 22), Position = UDim2.new(1, -right - 12, 0.5, o.rightSub and -21 or -11),
		})
	end
	if o.rightSub then
		UIKit.text(card, o.rightSub, "small", {
			Name = "RightSub", TextColor3 = o.rightSubColor or COL.dim, TextXAlignment = Enum.TextXAlignment.Right,
			Size = UDim2.new(0, right, 0, 22), Position = UDim2.new(1, -right - 12, 0.5, 1),
		})
	end
	if o.mark then UIKit.mark(card, o.mark) end
	if o.onClick then card.Activated:Connect(o.onClick) end
	card.Parent = parent
	return card
end

function UIKit.scroll(parent: Instance?, pos: UDim2, size: UDim2, layout: Instance?): ScrollingFrame
	return create("ScrollingFrame", {
		BackgroundTransparency = 1, BorderSizePixel = 0, Position = pos, Size = size, Selectable = false,
		ScrollBarThickness = 5, ScrollBarImageColor3 = COL.stroke, ScrollingDirection = Enum.ScrollingDirection.Y,
		CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, Parent = parent,
	}, {
		layout or UIKit.list(8),
		-- room for a picked card's ring, and for the scroll bar
		create("UIPadding", { PaddingLeft = UDim.new(0, 2), PaddingRight = UDim.new(0, 10), PaddingTop = UDim.new(0, 2), PaddingBottom = UDim.new(0, 4) }),
	})
end

-- a scrolling grid whose cells are at least `minW` wide and fill the row
function UIKit.grid(parent: Instance?, pos: UDim2, size: UDim2, minW: number, h: number, gap: number?): ScrollingFrame
	local g = gap or 12
	local layout = create("UIGridLayout", {
		CellSize = UDim2.fromOffset(minW, h), CellPadding = UDim2.fromOffset(g, g), SortOrder = Enum.SortOrder.LayoutOrder,
	})
	local s = UIKit.scroll(parent, pos, size, layout)
	local function fit()
		local w = s.AbsoluteSize.X / UIKit.scale() - 14
		if w < 60 then return end
		local n = math.max(1, math.floor((w + g) / (minW + g)))
		layout.CellSize = UDim2.fromOffset(math.floor((w - g * (n - 1)) / n), h)
	end
	s:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	fit()
	return s
end

-- a thin progress bar; returns its fill (set the X scale)
function UIKit.bar(parent: Instance?, pos: UDim2, size: UDim2, color: Color3, frac: number?): Frame
	local track = create("Frame", { Name = "Bar", BackgroundColor3 = COL.bg, BackgroundTransparency = 0.2, BorderSizePixel = 0, Position = pos, Size = size }, { corner(4) })
	local fill = create("Frame", {
		Name = "Fill", BackgroundColor3 = color, BorderSizePixel = 0, Size = UDim2.fromScale(math.clamp(frac or 0, 0, 1), 1), Parent = track,
	}, { corner(4) })
	track.Parent = parent
	return fill
end

-- a row of text tabs, the open one gold and underlined
function UIKit.tabs(parent: Instance?, pos: UDim2, size: UDim2, items: { { any } }, onPick: (any) -> ()): (any) -> ()
	local bar = create("ScrollingFrame", {
		Name = "Tabs", BackgroundTransparency = 1, BorderSizePixel = 0, Position = pos, Size = size, Selectable = false,
		ScrollBarThickness = 0, ScrollingDirection = Enum.ScrollingDirection.X, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.X,
	}, { UIKit.list(4, true) })
	local buttons: { [any]: TextButton } = {}
	for i, it in items do
		local b = create("TextButton", {
			Name = "Tab_" .. tostring(it[1]), Text = it[2], Font = BOLD, TextSize = 16, TextColor3 = COL.dim, BackgroundTransparency = 1,
			AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.new(0, 0, 0, UIKit.TOUCH), LayoutOrder = i,
		}, { UIKit.pad(12, 0) })
		create("Frame", {
			Name = "Line", BackgroundColor3 = COL.gold, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 2), Position = UDim2.new(0, 0, 1, -8), Visible = false, Parent = b,
		})
		b.Activated:Connect(function() onPick(it[1]) end)
		b.Parent = bar
		buttons[it[1]] = b
	end
	bar.Parent = parent
	return function(id: any)
		for k, b in buttons do
			b.TextColor3 = k == id and COL.gold or COL.dim
			local line = b:FindFirstChild("Line") :: Frame?
			if line then line.Visible = k == id end
		end
	end
end

-- ===== windows =====

local stack: { any } = {} -- open windows, the newest last

local function firstButton(root: Instance, skip: Instance?): GuiObject?
	for _, d in root:GetDescendants() do
		if d:IsA("GuiButton") and d.Selectable and d.Visible and d ~= skip and not d:GetAttribute("Off") then return d end
	end
	return nil
end

local function focus(win: any)
	if not UIKit.gamepad() then return end
	local pick = win.first and win.first()
	GuiService.SelectedObject = pick or firstButton(win.body, nil) or win.closeButton
end

local mouseFreed = false
local function freeMouse()
	local want = #stack > 0
	if want == mouseFreed then return end
	mouseFreed = want
	if want then
		UserInputService.MouseIconEnabled = true
		-- first person locks the mouse again every frame
		RunService:BindToRenderStep("UIKitMouse", Enum.RenderPriority.Camera.Value + 1, function()
			if UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter then
				UserInputService.MouseBehavior = Enum.MouseBehavior.Default
			end
		end)
	else
		RunService:UnbindFromRenderStep("UIKitMouse")
	end
end

-- put a screen on the stack of open menus: it frees the mouse, B (or Esc)
-- closes the newest one, and a gamepad starts on its first button. A screen
-- has: overlay, body, closeButton, stay, clear, first() and close()
function UIKit.push(win: any)
	if table.find(stack, win) then return end
	-- the newest window goes on top, whichever screen opened it
	win.z0 = win.z0 or win.overlay.ZIndex
	win.overlay.ZIndex = win.z0
	local top = stack[#stack]
	if top and top.overlay.Parent == win.overlay.Parent and win.overlay.ZIndex <= top.overlay.ZIndex then
		win.overlay.ZIndex = top.overlay.ZIndex + 1
	end
	table.insert(stack, win)
	freeMouse()
	-- once the screen has filled itself in
	task.defer(function()
		if stack[#stack] == win then focus(win) end
	end)
end

function UIKit.pop(win: any)
	local at = table.find(stack, win)
	if not at then return end
	table.remove(stack, at)
	freeMouse()
	local sel = GuiService.SelectedObject
	if sel and sel:IsDescendantOf(win.overlay) then GuiService.SelectedObject = nil end
	local below = stack[#stack]
	if below and GuiService.SelectedObject == nil then focus(below) end
end

-- rebuild part of a screen without losing a gamepad's place in it
function UIKit.redraw(win: any, fn: () -> ())
	local sel = GuiService.SelectedObject
	local name = sel and sel:IsDescendantOf(win.overlay) and sel.Name or nil
	fn()
	if not name or stack[#stack] ~= win then return end
	local now = GuiService.SelectedObject
	if now and now:IsDescendantOf(win.overlay) then return end
	local again = win.overlay:FindFirstChild(name, true)
	if again and again:IsA("GuiButton") then GuiService.SelectedObject = again else focus(win) end
end

UserInputService.InputBegan:Connect(function(input)
	if input.KeyCode ~= Enum.KeyCode.ButtonB and input.KeyCode ~= Enum.KeyCode.Escape then return end
	local top = stack[#stack]
	if top and not top.stay then top:close() end
end)

-- the window shell. Options: parent, name, title, w, h, z, stay (no × and no
-- way out but an answer), gui (a ScreenGui to switch on and off with it).
-- Fields: overlay, panel, body, title, small (phone layout), first (what a
-- gamepad starts on), onClose, onLayout(small, w, h)
function UIKit.window(o: { [string]: any }): any
	local win: any = { isOpen = false, stay = o.stay == true, small = false }
	-- buttons all the way down: clicks and touches stop here, not in the world
	local overlay = create("TextButton", {
		Name = o.name, Text = "", AutoButtonColor = false, Selectable = false, BackgroundColor3 = COL.bg, BackgroundTransparency = DIM,
		BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), Visible = false, ZIndex = o.z or 30,
	})
	local panel = create("TextButton", {
		Name = "Panel", Text = "", AutoButtonColor = false, Selectable = false, BackgroundColor3 = COL.panel, BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(o.w, o.h), Parent = overlay,
	}, { corner(12), create("UIStroke", { Color = UIKit.GOLD, Thickness = 1, Transparency = 0.35, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }) })
	local title = UIKit.text(panel, o.title or "", "title", { Name = "Title", RichText = true })
	local money = create("Frame", { Name = "Money", BackgroundTransparency = 1, Parent = panel }, {
		create("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Right,
			VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 16), SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})
	local body = create("Frame", { Name = "Body", BackgroundTransparency = 1, Parent = panel })
	local close = create("TextButton", {
		Name = "Close", Text = "×", Font = BOLD, TextSize = 30, TextColor3 = COL.text, BackgroundTransparency = 1, AutoButtonColor = true,
		Size = UDim2.fromOffset(UIKit.TOUCH, UIKit.TOUCH), Visible = not win.stay, Modal = true, ZIndex = 5, Parent = panel,
	})
	win.overlay, win.panel, win.body, win.title, win.closeButton = overlay, panel, body, title, close

	function win.layout()
		local c = UIKit.canvas()
		local small = UIKit.compact()
		win.small = small
		local w = math.min(o.w, c.X - 16)
		local h = math.min(o.h, c.Y - (small and 12 or 48))
		local m, head = small and 16 or 24, small and 52 or 60
		panel.Size = UDim2.fromOffset(w, h)
		-- a window that reaches Roblox's top buttons starts its title past them
		local down, left, right = UIKit.topbar()
		local x0, y0 = (c.X - w) / 2, (c.Y - h) / 2
		local under = y0 < down - 6
		local tx = under and math.max(m, left - x0 + 8) or m
		local cx = under and math.max(6, x0 + w - right + 6) or 6
		title.Position = UDim2.fromOffset(tx, 0)
		title.Size = UDim2.new(0.62, -tx, 0, head)
		close.Position = UDim2.new(1, -UIKit.TOUCH - cx, 0, (head - UIKit.TOUCH) / 2)
		money.Position = UDim2.new(0.5, 0, 0, 0)
		money.Size = UDim2.new(0.5, -cx - (win.stay and m or UIKit.TOUCH + 8), 0, head)
		body.Position = UDim2.fromOffset(m, head + 4)
		body.Size = UDim2.new(1, -m * 2, 1, -(head + 4 + m))
		if win.onLayout then win.onLayout(small, w - m * 2, h - head - 4 - m) end
	end

	-- a currency in the header; nil text takes it away
	function win:money(key: string, text: string?, color: Color3?)
		local l = money:FindFirstChild(key) :: TextLabel?
		if not text then
			if l then l:Destroy() end
			return
		end
		if not l then
			l = UIKit.text(money, "", "head", { Name = key, TextSize = 16, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.new(0, 0, 1, 0) })
		end
		local label = l :: TextLabel
		label.Text = text
		label.TextColor3 = color or COL.gold
	end

	function win:open()
		if win.isOpen then return end
		win.isOpen = true
		overlay.Visible = true
		if o.gui then o.gui.Enabled = true end
		UIKit.push(win)
		if GuiService.ReducedMotionEnabled then
			panel.Position = UDim2.fromScale(0.5, 0.5)
			overlay.BackgroundTransparency = DIM
		else
			overlay.BackgroundTransparency = 0.8
			panel.Position = UDim2.new(0.5, 0, 0.5, 16)
			TweenService:Create(overlay, MOVE, { BackgroundTransparency = DIM }):Play()
			TweenService:Create(panel, MOVE, { Position = UDim2.fromScale(0.5, 0.5) }):Play()
		end
	end

	-- `quiet` skips onClose, for a screen that goes away by itself
	function win:close(quiet: boolean?)
		if not win.isOpen then return end
		win.isOpen = false
		local function hide()
			if win.isOpen then return end
			overlay.Visible = false
			if o.gui then o.gui.Enabled = false end
		end
		if GuiService.ReducedMotionEnabled then
			hide()
		else
			TweenService:Create(overlay, LEAVE, { BackgroundTransparency = 0.8 }):Play()
			TweenService:Create(panel, LEAVE, { Position = UDim2.new(0.5, 0, 0.5, 12) }):Play()
			task.delay(LEAVE.Time, hide)
		end
		UIKit.pop(win)
		if win.onClose and not quiet then win.onClose() end
	end

	function win:redraw(fn: () -> ())
		UIKit.redraw(win, fn)
	end

	function win:destroy()
		win:close(true)
		UIKit.onResize(win, nil)
		overlay:Destroy()
	end

	close.Activated:Connect(function() win:close() end)
	overlay.Activated:Connect(function()
		if not win.stay then win:close() end
	end)
	overlay.Parent = o.parent
	UIKit.onResize(win, win.layout)
	return win
end

-- is any menu open? (one marked `clear` leaves the view as it is: the revive box)
function UIKit.anyOpen(): boolean
	for _, w in stack do
		if not w.clear then return true end
	end
	return false
end

return UIKit
