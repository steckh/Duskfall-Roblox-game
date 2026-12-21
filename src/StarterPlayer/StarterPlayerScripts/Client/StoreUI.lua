--!strict
-- StoreUI (client)
-- The Store: Soul Shards, Echoes, run aids (Phoenix Feathers, Descent Keys),
-- passes (Grimoire, Exalted Armory, Echo Lantern) and the Robux heroes.
-- Catalogue and prices come from Shared/Monetization; what the player owns comes
-- from the server's StoreData. Buying opens Roblox's own purchase prompt.
-- Premium looks stay in the Wardrobe.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MarketplaceService = game:GetService("MarketplaceService")
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")
local Net = require(ReplicatedStorage.Shared.Net)
local Theme = require(ReplicatedStorage.Shared.Theme)
local Monetization = require(ReplicatedStorage.Shared.Monetization)
local IconFactory = require(script.Parent.IconFactory)

local StoreUI = {}
local player = Players.LocalPlayer
local gui: ScreenGui
local panel: Frame
local balance: TextLabel
local tabsFrame: Frame
local body: ScrollingFrame
local tabButtons: { [string]: TextButton } = {}
local current = "Shards"
local last: any = nil

local COL = Theme.UI
local SOUL = Color3.fromRGB(140, 220, 255)
local FONT_H, FONT_B, FONT_R = Theme.Fonts.Header, Theme.Fonts.Bold, Theme.Fonts.Regular
local ROBUX = utf8.char(0xE002)
local TABS = { "Shards", "Echoes", "Run aids", "Passes", "Heroes" }

local function make(class: string, props, children: { Instance }?): any
	local o = Instance.new(class)
	for k, v in props do (o :: any)[k] = v end
	for _, c in children or {} do c.Parent = o end
	return o
end
local function corner(px: number) return make("UICorner", { CornerRadius = UDim.new(0, px) }) end
local function stroke(c: Color3, t: number?, th: number?) return make("UIStroke", { Color = c, Transparency = t or 0.3, Thickness = th or 1 }) end
local function label(props)
	local l = make("TextLabel", { BackgroundTransparency = 1, Font = FONT_R, TextSize = 14, TextColor3 = COL.text,
		TextXAlignment = Enum.TextXAlignment.Left, RichText = true, TextWrapped = true })
	for k, v in props do (l :: any)[k] = v end
	return l
end
local function send(action) Net:Get(Net.Names.StoreAction):FireServer(action) end

local function close() if gui then gui.Enabled = false end end

-- a price / action button in a card's bottom-right corner
local function button(parent: Instance, text: string, color: Color3?, onClick: (() -> ())?): TextButton
	local enabled = onClick ~= nil
	local b = make("TextButton", {
		Text = text, Font = FONT_B, TextSize = 15, AutoButtonColor = enabled, RichText = true,
		TextColor3 = enabled and COL.bg or COL.dim, BackgroundColor3 = enabled and (color or SOUL) or COL.panel2,
		Size = UDim2.new(0, 120, 0, 32), Position = UDim2.new(1, -130, 1, -42), BorderSizePixel = 0,
	}, { corner(8) })
	if onClick then b.Activated:Connect(onClick) end
	b.Parent = parent
	return b
end

local function card(parent: Instance, order: number, icon: string, color: Color3, title: string, blurb: string, badge: string?, rarity: string?): Frame
	local c = make("Frame", {
		-- white fill so the gradient's colours show as they are
		BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, LayoutOrder = order,
	}, { corner(12), stroke(color, 0.35),
		make("UIGradient", { Rotation = 90, Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, color:Lerp(COL.panel2, 0.72)),
			ColorSequenceKeypoint.new(0.55, COL.panel2),
			ColorSequenceKeypoint.new(1, COL.panel),
		}) }) })
	IconFactory.make(icon, { size = 56, color = color, rarity = rarity or "Epic", position = UDim2.fromOffset(14, 14), parent = c, zIndex = 2 })
	label({ Text = title, Font = FONT_B, TextSize = 17, Size = UDim2.new(1, -90, 0, 22), Position = UDim2.fromOffset(80, 14) }).Parent = c
	label({ Text = blurb, TextSize = 13, TextColor3 = COL.dim, TextYAlignment = Enum.TextYAlignment.Top,
		Size = UDim2.new(1, -92, 1, -84), Position = UDim2.fromOffset(80, 38) }).Parent = c
	if badge then
		local b = label({ Text = badge, Font = FONT_B, TextSize = 12, TextColor3 = COL.bg, TextXAlignment = Enum.TextXAlignment.Center,
			BackgroundTransparency = 0, BackgroundColor3 = COL.gold, Size = UDim2.fromOffset(90, 20), Position = UDim2.new(1, -98, 0, -8),
			ZIndex = 3 })
		corner(6).Parent = b
		b.Parent = c
	end
	c.Parent = parent
	return c
end

local function priceText(price: number) return ("%s %d"):format(ROBUX, price) end

local function grid(order: number, cellH: number): Frame
	local g = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -8, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = order }, {
		make("UIGridLayout", { CellSize = UDim2.new(0.333, -10, 0, cellH), CellPadding = UDim2.fromOffset(12, 14), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	g.Parent = body
	return g
end

local function heading(order: number, text: string, sub: string?)
	label({ Text = text .. (sub and ('   <font size="13" color="#%s">%s</font>'):format(COL.dim:ToHex(), sub) or ""),
		Font = FONT_H, TextSize = 19, TextColor3 = COL.gold, Size = UDim2.new(1, -8, 0, 30), LayoutOrder = order }).Parent = body
end

local function productCards(section: string, order: number)
	local g = grid(order, 150)
	local i = 0
	for _, p in Monetization.Products do
		if p.Section == section then
			i += 1
			local c = card(g, i, p.Icon, p.Color, p.Name, p.Blurb, p.Badge, section == "Shards" and "Legendary" or "Epic")
			if p.ProductId ~= 0 then
				button(c, priceText(p.Price), p.Color, function()
					MarketplaceService:PromptProductPurchase(player, p.ProductId)
				end)
			else
				button(c, "Coming soon", nil, nil)
			end
		end
	end
end

-- Run aids: what you hold, and how it's used
local function runAids(d)
	heading(1, "Your run aids")
	local row = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -8, 0, 168), LayoutOrder = 2 }, {
		make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 12) }),
	})
	row.Parent = body
	-- feathers
	local f = make("Frame", { BackgroundColor3 = COL.panel, BorderSizePixel = 0, Size = UDim2.new(0.5, -6, 1, 0) },
		{ corner(12), stroke(Color3.fromRGB(255, 150, 70), 0.5) })
	IconFactory.make("wing", { size = 48, color = Color3.fromRGB(255, 150, 70), rarity = "Epic", position = UDim2.fromOffset(14, 14), parent = f, zIndex = 2 })
	label({ Text = ("Phoenix Feathers: <b>%d</b>"):format(d.feathers), Font = FONT_B, TextSize = 17,
		Size = UDim2.new(1, -80, 0, 22), Position = UDim2.fromOffset(72, 16) }).Parent = f
	label({ Text = "On a killing blow, one burns and you rise at half health. At most one per run.",
		TextSize = 13, TextColor3 = COL.dim, Size = UDim2.new(1, -84, 0, 40), Position = UDim2.fromOffset(72, 42) }).Parent = f
	local tog = make("TextButton", {
		Text = d.autoFeather and "✓ Use automatically" or "Saving them (off)", Font = FONT_B, TextSize = 14,
		TextColor3 = d.autoFeather and COL.bg or COL.text, BackgroundColor3 = d.autoFeather and COL.good or COL.panel2,
		Size = UDim2.new(0, 190, 0, 32), Position = UDim2.new(0, 72, 1, -46), BorderSizePixel = 0,
	}, { corner(8) })
	tog.Activated:Connect(function() send({ op = "feather", on = not d.autoFeather }) end)
	tog.Parent = f
	f.Parent = row
	-- descent keys
	local k = make("Frame", { BackgroundColor3 = COL.panel, BorderSizePixel = 0, Size = UDim2.new(0.5, -6, 1, 0) },
		{ corner(12), stroke(Color3.fromRGB(120, 230, 160), 0.5) })
	IconFactory.make("scroll", { size = 48, color = Color3.fromRGB(120, 230, 160), rarity = "Epic", position = UDim2.fromOffset(14, 14), parent = k, zIndex = 2 })
	label({ Text = ("Descent Keys: <b>%d</b>"):format(d.deepStarts), Font = FONT_B, TextSize = 17,
		Size = UDim2.new(1, -80, 0, 22), Position = UDim2.fromOffset(72, 16) }).Parent = k
	local note
	if #d.deepFloors == 0 then
		note = "Beat the first boss (floor 5) to open a starting point past it."
	elseif d.deepArm then
		note = ("Armed: your next run starts on <b>floor %d</b>. Pick it again to cancel."):format(d.deepArm)
	else
		note = "Pick where your next run starts. Only floors past bosses you've reached."
	end
	label({ Text = note, TextSize = 13, TextColor3 = COL.dim, Size = UDim2.new(1, -84, 0, 40), Position = UDim2.fromOffset(72, 42) }).Parent = k
	local floors = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -84, 0, 34), Position = UDim2.new(0, 72, 1, -48) }, {
		make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6) }),
	})
	-- the deepest six starting points
	local list = d.deepFloors
	for i = math.max(1, #list - 5), #list do
		local fl = list[i]
		local armed = d.deepArm == fl
		local ok = d.deepStarts > 0
		local b = make("TextButton", {
			Text = ("F%d"):format(fl), Font = FONT_B, TextSize = 14, AutoButtonColor = ok,
			TextColor3 = armed and COL.bg or (ok and COL.text or COL.dim),
			BackgroundColor3 = armed and Color3.fromRGB(120, 230, 160) or COL.panel2,
			Size = UDim2.fromOffset(46, 32), BorderSizePixel = 0,
		}, { corner(8) })
		if ok then b.Activated:Connect(function() send({ op = "deep", floor = (not armed) and fl or nil }) end) end
		b.Parent = floors
	end
	floors.Parent = k
	k.Parent = row
	heading(3, "Buy run aids")
	productCards("Run aids", 4)
end

local function passes(d)
	heading(1, "Passes", "bought once, yours forever")
	local g = grid(2, 170)
	for i, p in Monetization.Passes do
		local c = card(g, i, p.Icon, p.Color, p.Name, p.Blurb, nil, "Legendary")
		if d.owned[p.Id] then
			button(c, "✓ Owned", COL.good, nil).TextColor3 = COL.good
		elseif p.PassId ~= 0 then
			button(c, priceText(p.Price), p.Color, function()
				MarketplaceService:PromptGamePassPurchase(player, p.PassId)
			end)
		else
			button(c, "Coming soon", nil, nil)
		end
	end
	-- the Grimoire's ability picker, for the hero in hand
	if d.owned.Grimoire then
		heading(3, ("Grimoire: %s's ability"):format(d.className), d.inRun and "change it in the castle" or "pick one, then start a run")
		local g2 = grid(4, 64)
		for i, a in d.abilities do
			local chosen = (d.abilityChoice or d.classAbility) == a.id
			local own = a.id == d.classAbility
			local b = make("TextButton", {
				Text = ("<b>%s</b>\n<font size=\"12\">%s</font>"):format(a.name, own and "its own" or ("from the " .. a.from)),
				RichText = true, Font = FONT_R, TextSize = 15, AutoButtonColor = true, LayoutOrder = i,
				TextColor3 = chosen and COL.bg or COL.text, BackgroundColor3 = chosen and Color3.fromRGB(200, 140, 255) or COL.panel,
				BorderSizePixel = 0,
			}, { corner(10), stroke(Color3.fromRGB(200, 140, 255), chosen and 0 or 0.6) })
			b.Activated:Connect(function() send({ op = "ability", id = a.id }) end)
			b.Parent = g2
		end
	end
	label({ Text = "Premium looks (slash colours, auras, trails) are in the Wardrobe: open the castle menu and pick <b>Looks</b>.",
		TextSize = 13, TextColor3 = COL.dim, Size = UDim2.new(1, -8, 0, 36), LayoutOrder = 9 }).Parent = body
end

local function heroes(d)
	heading(1, "Heroes", "each one unlocks for good")
	local g = grid(2, 150)
	for i, h in d.heroes do
		local c = card(g, i, "crown", h.color or COL.gold, h.name, ("Signature ability: %s."):format(h.ability or "?"), nil, "Legendary")
		if h.owned then
			button(c, "✓ Owned", COL.good, nil).TextColor3 = COL.good
		elseif h.passId ~= 0 then
			button(c, "Get hero", COL.gold, function()
				MarketplaceService:PromptGamePassPurchase(player, h.passId)
			end)
		else
			button(c, "Coming soon", nil, nil)
		end
	end
end

local function render()
	local d = last
	if not d then return end
	balance.Text = ('<font color="#%s">◆</font> %d Shards     <font color="#%s">●</font> %d Echoes     <font color="#%s">✦</font> %d Feathers     <font color="#%s">✧</font> %d Keys')
		:format(SOUL:ToHex(), d.shards, COL.echo:ToHex(), d.echoes, Color3.fromRGB(255, 150, 70):ToHex(), d.feathers,
			Color3.fromRGB(120, 230, 160):ToHex(), d.deepStarts)
	for name, b in tabButtons do
		local on = name == current
		b.BackgroundColor3 = on and SOUL or COL.panel
		b.TextColor3 = on and COL.bg or COL.text
	end
	for _, c in body:GetChildren() do
		if c:IsA("GuiObject") then c:Destroy() end
	end
	if current == "Shards" then
		heading(1, "Soul Shards", "for the Soul Tree in the castle")
		label({ Text = "Bosses (first defeat) and Soul Geodes still give shards free. These just get you there sooner.",
			TextSize = 13, TextColor3 = COL.dim, Size = UDim2.new(1, -8, 0, 20), LayoutOrder = 2 }).Parent = body
		productCards("Shards", 3)
	elseif current == "Echoes" then
		heading(1, "Echoes", "for the Echo Forge, the Smith, heroes and the Wardrobe")
		productCards("Echoes", 2)
	elseif current == "Run aids" then
		runAids(d)
	elseif current == "Passes" then
		passes(d)
	elseif current == "Heroes" then
		heroes(d)
	end
end

local function build()
	gui = make("ScreenGui", { Name = "StoreGui", ResetOnSpawn = false, IgnoreGuiInset = true, Enabled = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 21 })
	local shade = make("TextButton", { Text = "", AutoButtonColor = false, BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.35, Size = UDim2.fromScale(1, 1) })
	shade.Activated:Connect(close)
	shade.Parent = gui
	panel = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(1080, 640),
		BackgroundColor3 = COL.panel2, BorderSizePixel = 0,
	}, { corner(14), stroke(COL.gold, 0.5, 2),
		-- a UIGradient multiplies the fill: light keys over the panel colour
		make("UIGradient", { Rotation = 90, Color = ColorSequence.new(Color3.fromRGB(255, 240, 230), Color3.fromRGB(110, 100, 115)) }) })
	local scale = make("UIScale", {})
	scale.Parent = panel
	local function fit()
		local cam = workspace.CurrentCamera
		if not cam then return end
		local v = cam.ViewportSize
		scale.Scale = math.min(1, (v.X - 24) / 1080, (v.Y - GuiService:GetGuiInset().Y - 24) / 640)
	end
	fit()
	if workspace.CurrentCamera then workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fit) end

	label({ Text = "Store", Font = FONT_H, TextSize = 30, TextColor3 = COL.gold, Size = UDim2.new(0, 200, 0, 36), Position = UDim2.fromOffset(24, 14) }).Parent = panel
	balance = label({ Font = FONT_B, TextSize = 16, TextXAlignment = Enum.TextXAlignment.Right,
		Size = UDim2.new(1, -300, 0, 36), Position = UDim2.fromOffset(220, 14) })
	balance.Parent = panel
	local closeBtn = make("TextButton", { Text = "X", Font = FONT_B, TextSize = 20, TextColor3 = COL.text,
		BackgroundColor3 = COL.panel, Size = UDim2.fromOffset(40, 40), Position = UDim2.new(1, -54, 0, 12), BorderSizePixel = 0 }, { corner(8) })
	closeBtn.Activated:Connect(close)
	closeBtn.Parent = panel

	tabsFrame = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(0, 170, 1, -90), Position = UDim2.fromOffset(20, 70) }, {
		make("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	for i, name in TABS do
		local b = make("TextButton", { Text = name, Font = FONT_B, TextSize = 17, LayoutOrder = i,
			Size = UDim2.new(1, 0, 0, 44), BackgroundColor3 = COL.panel, TextColor3 = COL.text, BorderSizePixel = 0 }, { corner(10) })
		b.Activated:Connect(function() current = name; render() end)
		b.Parent = tabsFrame
		tabButtons[name] = b
	end
	label({ Text = "Prices are in Robux and shown before you buy. Every item is exactly what it says: nothing random.",
		TextSize = 12, TextColor3 = COL.dim, LayoutOrder = 99, Size = UDim2.new(1, 0, 0, 64) }).Parent = tabsFrame
	tabsFrame.Parent = panel

	body = make("ScrollingFrame", {
		BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 5, ScrollBarImageColor3 = COL.stroke,
		Size = UDim2.new(1, -230, 1, -90), Position = UDim2.fromOffset(206, 70),
		CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
	}, { make("UIListLayout", { Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder }),
		make("UIPadding", { PaddingTop = UDim.new(0, 10), PaddingRight = UDim.new(0, 4) }) })
	body.Parent = panel

	panel.Parent = gui
	gui.Parent = player:WaitForChild("PlayerGui")
	UserInputService.InputBegan:Connect(function(input)
		if gui.Enabled and (input.KeyCode == Enum.KeyCode.Escape or input.KeyCode == Enum.KeyCode.ButtonB) then close() end
	end)
end

function StoreUI:Show(d)
	if not gui then build() end
	last = d
	if d.open then gui.Enabled = true end
	if gui.Enabled then render() end
end

function StoreUI:IsOpen(): boolean
	return gui ~= nil and gui.Enabled
end

function StoreUI:Init(_ctx)
	build()
end

return StoreUI
