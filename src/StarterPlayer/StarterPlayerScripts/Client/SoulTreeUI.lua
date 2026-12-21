--!strict
-- SoulTreeUI (client)
-- The Soul Tree screen, opened at the tree in the castle. Draws the SoulData
-- payload (see Server/SoulService) in three columns: stat nodes, passives and
-- the current hero's ability ranks, and sends SoulAction to spend or reset.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GuiService = game:GetService("GuiService")
local MarketplaceService = game:GetService("MarketplaceService")
local Monetization = require(ReplicatedStorage.Shared.Monetization)
local RESET = Monetization.product("SoulReset")
local Net = require(ReplicatedStorage.Shared.Net)
local Theme = require(ReplicatedStorage.Shared.Theme)
local IconFactory = require(script.Parent.IconFactory)

local SoulTreeUI = {}
local gui: ScreenGui
local panel: Frame
local shardLabel: TextLabel
local resetBtn: TextButton?
local resetText = "Reset tree"
local sourceLabel: TextLabel
local cols: { [string]: ScrollingFrame } = {}
local abilityHead: TextLabel
local last

local COL = Theme.UI
local SOUL = Color3.fromRGB(140, 220, 255)
local FONT_H, FONT_B, FONT_R = Theme.Fonts.Header, Theme.Fonts.Bold, Theme.Fonts.Regular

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
		TextXAlignment = Enum.TextXAlignment.Left, RichText = true })
	for k, v in props do (l :: any)[k] = v end
	return l
end

local function send(action) Net:Get(Net.Names.SoulAction):FireServer(action) end

local function close()
	if gui then gui.Enabled = false end
end

-- rank pips under a node's name
local function pips(parent: Instance, have: number, max: number, color: Color3, pos: UDim2)
	local row = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 8), Position = pos }, {
		make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 4) }),
	})
	for i = 1, max do
		make("Frame", { Size = UDim2.fromOffset(16, 6), BorderSizePixel = 0,
			BackgroundColor3 = i <= have and color or COL.locked, BackgroundTransparency = i <= have and 0 or 0.3 }, { corner(3) }).Parent = row
	end
	row.Parent = parent
end

-- the buy button on a card: cost when affordable, else why not
local function buyButton(parent: Instance, text: string, enabled: boolean, onClick: () -> ())
	local b = make("TextButton", {
		Text = text, Font = FONT_B, TextSize = 13, AutoButtonColor = enabled, RichText = true,
		TextColor3 = enabled and COL.bg or COL.dim, BackgroundColor3 = enabled and SOUL or COL.panel2,
		Size = UDim2.new(0, 118, 0, 26), Position = UDim2.new(1, -126, 1, -34), BorderSizePixel = 0, TextWrapped = true,
	}, { corner(6) })
	if enabled then b.Activated:Connect(onClick) end
	b.Parent = parent
	return b
end

local function nodeCard(n, order: number, parent: Instance)
	local maxed = n.have >= n.ranks
	local color = n.kind == "passive" and Color3.fromRGB(255, 205, 120) or SOUL
	local card = make("Frame", {
		BackgroundColor3 = n.have > 0 and color:Lerp(COL.panel, 0.86) or COL.panel, BorderSizePixel = 0,
		Size = UDim2.new(1, -6, 0, 92), LayoutOrder = order,
	}, { corner(10), stroke(n.have > 0 and color or COL.stroke, n.have > 0 and 0.2 or 0.55) })
	IconFactory.make(n.icon, { size = 44, color = n.have > 0 and color or Color3.fromRGB(110, 104, 116),
		rarity = n.kind == "passive" and "Epic" or "Rare", dim = n.have == 0,
		position = UDim2.fromOffset(10, 10), parent = card, zIndex = 2 })
	label({ Text = n.name, Font = FONT_B, TextSize = 16, Size = UDim2.new(1, -70, 0, 18), Position = UDim2.fromOffset(62, 8) }).Parent = card
	if n.ranks > 1 then
		pips(card, n.have, n.ranks, color, UDim2.fromOffset(62, 29))
	end
	local body
	if n.kind == "passive" then
		body = n.next or n.now or ""
	elseif maxed then
		body = ("<b>%s</b>  (max)"):format(n.now)
	else
		body = n.have > 0 and ("<b>%s</b>  →  %s"):format(n.now, n.next) or ("Next: %s"):format(n.next)
	end
	label({ Text = body, TextSize = 13, TextColor3 = COL.dim, TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top,
		Size = UDim2.new(1, -196, 0, 48), Position = UDim2.fromOffset(62, n.ranks > 1 and 40 or 30) }).Parent = card
	if maxed then
		label({ Text = n.kind == "passive" and "Unlocked" or "Maxed", Font = FONT_B, TextSize = 13, TextColor3 = color,
			TextXAlignment = Enum.TextXAlignment.Right, Size = UDim2.new(0, 110, 0, 20), Position = UDim2.new(1, -120, 1, -30) }).Parent = card
	else
		local ok = n.blocker == nil
		buyButton(card, ok and ("◆ %d  %s"):format(n.cost, n.kind == "passive" and "Unlock" or "Rank up") or n.blocker, ok, function()
			send({ op = "node", id = n.id })
		end)
	end
	card.Parent = parent
end

local function abilityCards(d, parent: Instance)
	local color = d.classColor or SOUL
	local lum = 0.3 * color.R + 0.59 * color.G + 0.11 * color.B
	if lum < 0.4 then color = color:Lerp(Color3.fromRGB(170, 130, 255), 0.5) end
	abilityHead.Text = ('%s  ·  <font color="#%s">%s</font>'):format(d.className, color:ToHex(), d.abilityName)
	local intro = label({ Text = d.abilityDesc .. "\n<i>Ranks belong to this hero. Switch heroes in the castle to rank theirs.</i>",
		TextSize = 13, TextColor3 = COL.dim, TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top,
		Size = UDim2.new(1, -6, 0, 58), LayoutOrder = 0 })
	intro.Parent = parent
	for i, r in d.abilityRanks do
		local got = d.abilityRank >= i
		local nextUp = d.abilityRank + 1 == i
		local card = make("Frame", {
			BackgroundColor3 = got and color:Lerp(COL.panel, 0.84) or COL.panel, BorderSizePixel = 0,
			Size = UDim2.new(1, -6, 0, i == 3 and 104 or 86), LayoutOrder = i,
		}, { corner(10), stroke(got and color or COL.stroke, got and 0.15 or 0.55, i == 3 and got and 2 or 1) })
		label({ Text = ("%s  <font color=\"#%s\">%s</font>"):format(string.rep("I", i), (got and color or COL.dim):ToHex(), r.name),
			Font = FONT_H, TextSize = 17, Size = UDim2.new(1, -20, 0, 22), Position = UDim2.fromOffset(12, 8) }).Parent = card
		label({ Text = r.text, TextSize = 13, TextColor3 = got and COL.text or COL.dim, TextWrapped = true,
			TextYAlignment = Enum.TextYAlignment.Top, Size = UDim2.new(1, -150, 0, 52), Position = UDim2.fromOffset(12, 32) }).Parent = card
		if got then
			label({ Text = "✓ Ranked", Font = FONT_B, TextSize = 13, TextColor3 = color, TextXAlignment = Enum.TextXAlignment.Right,
				Size = UDim2.new(0, 110, 0, 20), Position = UDim2.new(1, -120, 1, -30) }).Parent = card
		elseif nextUp then
			local ok = d.shards >= r.cost
			buyButton(card, ok and ("◆ %d  Rank up"):format(r.cost) or ("Needs ◆ %d"):format(r.cost), ok, function()
				send({ op = "ability" })
			end)
		else
			label({ Text = ("◆ %d · after %s"):format(r.cost, d.abilityRanks[i - 1].name), TextSize = 12, TextColor3 = COL.dim,
				TextXAlignment = Enum.TextXAlignment.Right, Size = UDim2.new(0, 150, 0, 20), Position = UDim2.new(1, -160, 1, -30) }).Parent = card
		end
		card.Parent = parent
	end
	-- more abilities for this hero: learned one after the other
	for i, sl in d.slots or {} do
		local card = make("Frame", {
			BackgroundColor3 = sl.learned and color:Lerp(COL.panel, 0.84) or COL.panel, BorderSizePixel = 0,
			Size = UDim2.new(1, -6, 0, 92), LayoutOrder = 10 + i,
		}, { corner(10), stroke(sl.learned and color or COL.stroke, sl.learned and 0.15 or 0.55) })
		label({ Text = ("New ability  <font color=\"#%s\">%s</font>  (key %s)"):format((sl.learned and color or COL.dim):ToHex(), sl.name, sl.key),
			Font = FONT_H, TextSize = 16, Size = UDim2.new(1, -20, 0, 22), Position = UDim2.fromOffset(12, 8) }).Parent = card
		label({ Text = sl.desc, TextSize = 13, TextColor3 = sl.learned and COL.text or COL.dim, TextWrapped = true,
			TextYAlignment = Enum.TextYAlignment.Top, Size = UDim2.new(1, -150, 0, 52), Position = UDim2.fromOffset(12, 32) }).Parent = card
		if sl.learned then
			label({ Text = "✓ Learned", Font = FONT_B, TextSize = 13, TextColor3 = color, TextXAlignment = Enum.TextXAlignment.Right,
				Size = UDim2.new(0, 110, 0, 20), Position = UDim2.new(1, -120, 1, -30) }).Parent = card
		elseif sl.nextUp then
			local ok = d.shards >= sl.cost
			buyButton(card, ok and ("◆ %d  Learn"):format(sl.cost) or ("Needs ◆ %d"):format(sl.cost), ok, function()
				send({ op = "slot" })
			end)
		else
			label({ Text = ("◆ %d · learn the one above first"):format(sl.cost), TextSize = 12, TextColor3 = COL.dim,
				TextXAlignment = Enum.TextXAlignment.Right, Size = UDim2.new(0, 200, 0, 20), Position = UDim2.new(1, -210, 1, -30) }).Parent = card
		end
		card.Parent = parent
	end
end

local function render(d)
	last = d
	resetText = (d.spent or 0) > 0 and ("Reset tree: R$ %d, every shard returned"):format(RESET and RESET.Price or 0)
		or "Nothing to reset yet"
	if resetBtn then resetBtn.Text = resetText end
	shardLabel.Text = ('<font color="#%s">◆</font> %d Soul Shard%s'):format(SOUL:ToHex(), d.shards, d.shards == 1 and "" or "s")
	sourceLabel.Text = ("Earned %d in all  ·  %d spent  ·  Bosses defeated %d/%d (+%d each, first time only)  ·  Geodes mined %d")
		:format(d.earned, d.spent, d.bossesDone, d.bossesTotal, d.bossShards, d.geodes)
	for _, c in cols do
		for _, ch in c:GetChildren() do
			if ch:IsA("GuiObject") then ch:Destroy() end
		end
	end
	local order = 0
	for _, n in d.nodes do
		order += 1
		nodeCard(n, order, n.kind == "passive" and cols.passive or cols.stat)
	end
	abilityCards(d, cols.ability)
end

local function column(title: string, x: number, w: number): (ScrollingFrame, TextLabel)
	local head = label({ Text = title, Font = FONT_H, TextSize = 18, TextColor3 = COL.gold,
		Size = UDim2.new(w, -16, 0, 24), Position = UDim2.new(x, 8, 0, 96) })
	head.Parent = panel
	local sf = make("ScrollingFrame", {
		BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 5, ScrollBarImageColor3 = COL.stroke,
		Size = UDim2.new(w, -16, 1, -178), Position = UDim2.new(x, 8, 0, 124),
		CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
	}, { make("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }) })
	sf.Parent = panel
	return sf, head
end

local function build()
	gui = make("ScreenGui", { Name = "SoulTreeGui", ResetOnSpawn = false, IgnoreGuiInset = true, Enabled = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 20 })
	local shade = make("TextButton", { Text = "", AutoButtonColor = false, BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.35, Size = UDim2.fromScale(1, 1) })
	shade.Activated:Connect(close)
	shade.Parent = gui
	panel = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(1060, 620),
		BackgroundColor3 = COL.bg, BorderSizePixel = 0,
	}, { corner(14), stroke(SOUL, 0.5, 2),
		make("UIGradient", { Rotation = 90, Color = ColorSequence.new(Color3.fromRGB(26, 30, 44), Color3.fromRGB(14, 12, 18)) }) })
	-- fit smaller screens
	local scale = make("UIScale", {})
	scale.Parent = panel
	local function fit()
		local cam = workspace.CurrentCamera
		if not cam then return end
		local v = cam.ViewportSize
		local inset = GuiService:GetGuiInset()
		scale.Scale = math.min(1, (v.X - 24) / 1060, (v.Y - inset.Y - 24) / 620)
	end
	fit()
	if workspace.CurrentCamera then workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fit) end

	label({ Text = "The Soul Tree", Font = FONT_H, TextSize = 28, TextColor3 = SOUL,
		Size = UDim2.new(0.5, 0, 0, 34), Position = UDim2.fromOffset(24, 14) }).Parent = panel
	shardLabel = label({ Font = FONT_B, TextSize = 24, TextXAlignment = Enum.TextXAlignment.Right,
		Size = UDim2.new(0.5, -80, 0, 34), Position = UDim2.new(0.5, 0, 0, 14) })
	shardLabel.Parent = panel
	sourceLabel = label({ TextSize = 13, TextColor3 = COL.dim, Size = UDim2.new(1, -48, 0, 18), Position = UDim2.fromOffset(24, 50) })
	sourceLabel.Parent = panel
	label({ Text = "Shards are rare: each boss gives some the first time you defeat it, and Soul Geodes sometimes grow in the dungeon. They're kept forever, for every hero.",
		TextSize = 12, TextColor3 = COL.dim, TextTransparency = 0.25, TextWrapped = true,
		Size = UDim2.new(1, -48, 0, 18), Position = UDim2.fromOffset(24, 70) }).Parent = panel

	cols.stat = column("Body", 0, 0.36)
	cols.passive = column("Passives", 0.36, 0.3)
	local abilityCol
	abilityCol, abilityHead = column("Ability", 0.66, 0.34)
	cols.ability = abilityCol

	local closeBtn = make("TextButton", { Text = "X", Font = FONT_B, TextSize = 20, TextColor3 = COL.text,
		BackgroundColor3 = COL.panel, Size = UDim2.fromOffset(40, 40), Position = UDim2.new(1, -54, 0, 14), BorderSizePixel = 0 }, { corner(8) })
	closeBtn.Activated:Connect(close)
	closeBtn.Parent = panel
	local reset = make("TextButton", { Text = resetText, Font = FONT_B, TextSize = 13,
		TextColor3 = COL.dim, BackgroundColor3 = COL.panel, Size = UDim2.fromOffset(290, 32), Position = UDim2.new(0, 24, 1, -46),
		BorderSizePixel = 0 }, { corner(8), stroke(COL.stroke, 0.5) })
	local armed = false
	reset.Activated:Connect(function()
		if not armed then
			armed = true
			reset.Text = "Click again to reset everything"
			reset.TextColor3 = COL.bad
			task.delay(3, function()
				armed = false
				reset.Text = resetText
				reset.TextColor3 = COL.dim
			end)
			return
		end
		armed = false
		reset.Text = resetText
		reset.TextColor3 = COL.dim
		if not last or (last.spent or 0) <= 0 then return end
		if RESET and RESET.ProductId ~= 0 then
			MarketplaceService:PromptProductPurchase(Players.LocalPlayer, RESET.ProductId)
		else
			reset.Text = "Soul Rewind isn't on sale yet"
		end
	end)
	reset.Parent = panel
	resetBtn = reset
	label({ Text = "Press Esc or click outside to close", TextSize = 12, TextColor3 = COL.dim, TextXAlignment = Enum.TextXAlignment.Right,
		Size = UDim2.new(0.5, -24, 0, 32), Position = UDim2.new(0.5, 0, 1, -46) }).Parent = panel

	panel.Parent = gui
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	game:GetService("UserInputService").InputBegan:Connect(function(input)
		if gui.Enabled and (input.KeyCode == Enum.KeyCode.Escape or input.KeyCode == Enum.KeyCode.ButtonB) then close() end
	end)
end

function SoulTreeUI:Show(d)
	if not gui then build() end
	if not d or not d.open then return end
	render(d)
	gui.Enabled = true
end

function SoulTreeUI:IsOpen(): boolean
	return gui ~= nil and gui.Enabled
end

function SoulTreeUI:Init(_c)
	build()
end

return SoulTreeUI
