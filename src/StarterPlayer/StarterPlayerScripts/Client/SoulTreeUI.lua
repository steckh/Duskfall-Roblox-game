--!strict
-- SoulTreeUI (client)
-- The Soul Tree screen, opened at the tree in the castle. Draws the SoulData
-- payload (see Server/SoulService) as a tree growing from a soul core:
--   left branch    Body: the ranked stat nodes
--   middle branch  Passives, behind two gates (shards spent in the tree)
--   right branch   this hero's ability ranks, then its extra abilities
-- Clicking a node shows it in the panel on the right, where it's bought.
-- SoulAction is sent to spend; the reset is the Soul Rewind product.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GuiService = game:GetService("GuiService")
local MarketplaceService = game:GetService("MarketplaceService")
local TweenService = game:GetService("TweenService")
local Monetization = require(ReplicatedStorage.Shared.Monetization)
local RESET = Monetization.product("SoulReset")
local Net = require(ReplicatedStorage.Shared.Net)
local Theme = require(ReplicatedStorage.Shared.Theme)
local IconFactory = require(script.Parent.IconFactory)

local SoulTreeUI = {}
local gui: ScreenGui
local panel: Frame
local canvas: Frame
local detail: Frame
local shardLabel: TextLabel
local sourceLabel: TextLabel
local resetBtn: TextButton?
local resetText = "Reset tree"
local last
local selected: { kind: string, id: any } = { kind = "root", id = 0 }

local COL = Theme.UI
local SOUL = Color3.fromRGB(140, 220, 255)
local GOLD = Color3.fromRGB(255, 205, 120)
local BRANCH_DIM = Color3.fromRGB(70, 66, 84)
local FONT_H, FONT_B, FONT_R = Theme.Fonts.Header, Theme.Fonts.Bold, Theme.Fonts.Regular

local W, H = 1060, 640
local CANVAS_W, CANVAS_H = 700, 520
local ROOT = Vector2.new(350, 455)

-- where each node sits on the canvas
local BODY_POS = {
	Vigor = Vector2.new(250, 405), Bulwark = Vector2.new(150, 372), Might = Vector2.new(238, 322),
	Haste = Vector2.new(132, 288), Precision = Vector2.new(225, 238), Ferocity = Vector2.new(105, 196),
	Fleetfoot = Vector2.new(215, 155), Wellspring = Vector2.new(118, 108),
}
-- the branch the Body nodes grow along (Ferocity hangs off Precision)
local BODY_SPINE = { "Vigor", "Bulwark", "Might", "Haste", "Precision", "Fleetfoot", "Wellspring" }
local PASSIVE_POS = {
	SoulSiphon = Vector2.new(295, 285), Tumbler = Vector2.new(350, 262), ManaTide = Vector2.new(405, 285),
	LastStand = Vector2.new(318, 150), GeodeSense = Vector2.new(382, 150),
}
local GATE1, GATE2 = Vector2.new(350, 350), Vector2.new(350, 212)
local RANK_POS = { Vector2.new(452, 405), Vector2.new(552, 362), Vector2.new(488, 290) }
local SLOT_POS = { Vector2.new(600, 240), Vector2.new(530, 168) }

local function make(class: string, props, children: { Instance }?): any
	local o = Instance.new(class)
	for k, v in props do (o :: any)[k] = v end
	for _, c in children or {} do c.Parent = o end
	return o
end
local function corner(px: number) return make("UICorner", { CornerRadius = UDim.new(0, px) }) end
local function round() return make("UICorner", { CornerRadius = UDim.new(0.5, 0) }) end
local function stroke(c: Color3, t: number?, th: number?) return make("UIStroke", { Color = c, Transparency = t or 0.3, Thickness = th or 1 }) end
local function label(props)
	local l = make("TextLabel", { BackgroundTransparency = 1, Font = FONT_R, TextSize = 14, TextColor3 = COL.text,
		TextXAlignment = Enum.TextXAlignment.Left, RichText = true })
	for k, v in props do (l :: any)[k] = v end
	return l
end

local function send(action) Net:Get(Net.Names.SoulAction):FireServer(action) end
local function close() if gui then gui.Enabled = false end end

local function heroColor(d): Color3
	local c = d.classColor or SOUL
	local lum = 0.3 * c.R + 0.59 * c.G + 0.11 * c.B
	if lum < 0.4 then c = c:Lerp(Color3.fromRGB(170, 130, 255), 0.5) end
	return c
end

-- ===== drawing =====
local function line(a: Vector2, b: Vector2, color: Color3, lit: boolean, thick: number?)
	local d = b - a
	local f = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset((a.X + b.X) / 2, (a.Y + b.Y) / 2),
		Size = UDim2.fromOffset(d.Magnitude, thick or (lit and 4 or 3)), Rotation = math.deg(math.atan2(d.Y, d.X)),
		BackgroundColor3 = lit and color or BRANCH_DIM, BackgroundTransparency = lit and 0.1 or 0.35, BorderSizePixel = 0, ZIndex = 2,
	}, { round() })
	if lit then
		-- a soft halo around a lit branch
		make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(1, 6, 0, 10),
			BackgroundColor3 = color, BackgroundTransparency = 0.82, BorderSizePixel = 0, ZIndex = 1 }, { round() }).Parent = f
	end
	f.Parent = canvas
end

type NodeState = "maxed" | "owned" | "ready" | "locked"

-- one round node: icon, ring for its state, rank under it
local function node(pos: Vector2, size: number, icon: string, color: Color3, state: NodeState, rankText: string?, sel: { kind: string, id: any })
	local isSel = selected.kind == sel.kind and selected.id == sel.id
	local lit = state == "maxed" or state == "owned"
	local ringCol = state == "maxed" and GOLD or (state == "locked" and Color3.fromRGB(90, 86, 100) or (lit and color or SOUL))
	local btn = make("TextButton", {
		Text = "", AutoButtonColor = false, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(pos.X, pos.Y),
		Size = UDim2.fromOffset(size, size), BackgroundColor3 = lit and color:Lerp(Color3.new(0, 0, 0), 0.55) or Color3.fromRGB(22, 20, 28),
		BorderSizePixel = 0, ZIndex = 4,
	}, { round() })
	local ring = stroke(ringCol, state == "locked" and 0.5 or 0, isSel and 4 or (state == "maxed" and 3 or 2))
	ring.Parent = btn
	local ic = IconFactory.make(icon, { size = math.floor(size * 0.72), color = state == "locked" and Color3.fromRGB(110, 104, 116) or color,
		rarity = state == "maxed" and "Legendary" or "Rare", dim = state == "locked",
		anchor = Vector2.new(0.5, 0.5), position = UDim2.fromScale(0.5, 0.5), parent = btn, zIndex = 5 })
	local c = ic:FindFirstChildOfClass("UICorner")
	if c then c.CornerRadius = UDim.new(0.5, 0) end
	for _, d in ic:GetDescendants() do
		if d:IsA("GuiObject") then d.Active = false end
	end
	ic.Active = false
	if state == "ready" then
		-- ready to buy: the ring breathes
		TweenService:Create(ring, TweenInfo.new(0.9, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Transparency = 0.65 }):Play()
	end
	if isSel then
		make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(1, 18, 1, 18),
			BackgroundColor3 = Color3.new(1, 1, 1), BackgroundTransparency = 0.88, BorderSizePixel = 0, ZIndex = 3 }, { round() }).Parent = btn
	end
	if rankText then
		local pill = label({ Text = rankText, Font = FONT_B, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = state == "maxed" and GOLD or (lit and COL.text or COL.dim),
			BackgroundTransparency = 0.15, BackgroundColor3 = Color3.fromRGB(16, 14, 20),
			AnchorPoint = Vector2.new(0.5, 0), Size = UDim2.fromOffset(38, 16), Position = UDim2.new(0.5, 0, 1, -6), ZIndex = 6 })
		corner(8).Parent = pill
		pill.Parent = btn
	end
	btn.Activated:Connect(function()
		selected = sel
		if last then SoulTreeUI:_render(last) end
	end)
	btn.Parent = canvas
	return btn
end

local function gate(at: Vector2, need: number, spent: number)
	local open = spent >= need
	local f = make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(at.X, at.Y), Size = UDim2.fromOffset(92, 22),
		BackgroundColor3 = Color3.fromRGB(18, 16, 24), BorderSizePixel = 0, ZIndex = 4 },
		{ corner(11), stroke(open and GOLD or BRANCH_DIM, open and 0.2 or 0.2, 1.5) })
	label({ Text = (open and "◆ %d spent ✓" or "◆ %d spent"):format(need), Font = FONT_B, TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Center, TextColor3 = open and GOLD or COL.dim, Size = UDim2.fromScale(1, 1), ZIndex = 5 }).Parent = f
	f.Parent = canvas
end

-- ===== the detail panel =====
local function clearDetail()
	for _, ch in detail:GetChildren() do
		if ch:IsA("GuiObject") then ch:Destroy() end
	end
end

local function detailHead(icon: string, color: Color3, title: string, sub: string)
	local ic = IconFactory.make(icon, { size = 64, color = color, rarity = "Epic", position = UDim2.fromOffset(16, 16), parent = detail, zIndex = 3 })
	local c = ic:FindFirstChildOfClass("UICorner")
	if c then c.CornerRadius = UDim.new(0.5, 0) end
	label({ Text = title, Font = FONT_H, TextSize = 22, TextColor3 = color, TextWrapped = true,
		Size = UDim2.new(1, -104, 0, 28), Position = UDim2.fromOffset(92, 18) }).Parent = detail
	label({ Text = sub, Font = FONT_B, TextSize = 13, TextColor3 = COL.dim, Size = UDim2.new(1, -104, 0, 18), Position = UDim2.fromOffset(92, 50) }).Parent = detail
end

local function detailBody(text: string, y: number, h: number, color: Color3?)
	label({ Text = text, TextSize = 15, TextColor3 = color or COL.text, TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top,
		Size = UDim2.new(1, -32, 0, h), Position = UDim2.fromOffset(16, y) }).Parent = detail
end

local function detailPips(have: number, max: number, color: Color3, y: number)
	local row = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -32, 0, 10), Position = UDim2.fromOffset(16, y) }, {
		make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 5) }),
	})
	for i = 1, max do
		make("Frame", { Size = UDim2.fromOffset(28, 8), BorderSizePixel = 0,
			BackgroundColor3 = i <= have and color or COL.locked, BackgroundTransparency = i <= have and 0 or 0.3 }, { corner(4) }).Parent = row
	end
	row.Parent = detail
end

local function detailButton(text: string, enabled: boolean, color: Color3, onClick: (() -> ())?)
	local b = make("TextButton", {
		Text = text, Font = FONT_B, TextSize = 17, AutoButtonColor = enabled, RichText = true, TextWrapped = true,
		TextColor3 = enabled and COL.bg or COL.dim, BackgroundColor3 = enabled and color or COL.panel2,
		Size = UDim2.new(1, -32, 0, 46), Position = UDim2.new(0, 16, 1, -112), BorderSizePixel = 0,
	}, { corner(10), stroke(enabled and Color3.new(1, 1, 1) or COL.stroke, enabled and 0.6 or 0.5) })
	if enabled and onClick then b.Activated:Connect(onClick) end
	b.Parent = detail
end

local function showDetail(d)
	clearDetail()
	local hc = heroColor(d)
	if selected.kind == "node" then
		local n
		for _, x in d.nodes do if x.id == selected.id then n = x end end
		if not n then selected = { kind = "root", id = 0 }; return showDetail(d) end
		local color = n.kind == "passive" and GOLD or SOUL
		local maxed = n.have >= n.ranks
		detailHead(n.icon, color, n.name, n.kind == "passive" and "Passive" or ("Body  ·  rank %d of %d"):format(n.have, n.ranks))
		local y = 96
		if n.ranks > 1 then detailPips(n.have, n.ranks, color, y); y += 22 end
		if n.kind == "passive" then
			detailBody(n.next or n.now or "", y, 80)
		else
			if n.have > 0 then detailBody(("Now: <b>%s</b>"):format(n.now), y, 22); y += 26 end
			if not maxed then detailBody(("Next rank: <b>%s</b>"):format(n.next), y, 22, color) end
		end
		if maxed then
			detailButton(n.kind == "passive" and "✓ Unlocked" or "✓ Maxed", false, color)
		else
			local ok = n.blocker == nil
			detailButton(ok and ("Spend ◆ %d"):format(n.cost) or n.blocker, ok, color, function() send({ op = "node", id = n.id }) end)
		end
	elseif selected.kind == "rank" then
		local i = selected.id :: number
		local r = d.abilityRanks[i]
		local got = d.abilityRank >= i
		detailHead(({ "burst", "rune", "crown" })[i] or "star", hc, r.name, ("%s  ·  rank %d of 3"):format(d.abilityName, i))
		detailBody(r.text ~= "" and r.text or "Awakens this ability.", 100, 70)
		detailBody("<i>Ranks belong to this hero. Switch heroes in the castle to rank theirs.</i>", 176, 44, COL.dim)
		if got then
			detailButton("✓ Ranked", false, hc)
		elseif d.abilityRank + 1 == i then
			local ok = d.shards >= r.cost
			detailButton(ok and ("Spend ◆ %d"):format(r.cost) or ("Needs ◆ %d"):format(r.cost), ok, hc, function() send({ op = "ability" }) end)
		else
			detailButton(("◆ %d  ·  rank %s first"):format(r.cost, d.abilityRanks[i - 1].name), false, hc)
		end
	elseif selected.kind == "slot" then
		local i = selected.id :: number
		local sl = (d.slots or {})[i]
		if not sl then selected = { kind = "root", id = 0 }; return showDetail(d) end
		detailHead("star", hc, sl.name, ("New ability  ·  key %s"):format(sl.key))
		detailBody(sl.desc, 100, 90)
		detailBody("<i>Learned for this hero only.</i>", 196, 22, COL.dim)
		if sl.learned then
			detailButton("✓ Learned", false, hc)
		elseif sl.nextUp then
			local ok = d.shards >= sl.cost
			detailButton(ok and ("Learn  ·  ◆ %d"):format(sl.cost) or ("Needs ◆ %d"):format(sl.cost), ok, hc, function() send({ op = "slot" }) end)
		else
			detailButton(("◆ %d  ·  learn the one before first"):format(sl.cost), false, hc)
		end
	else
		detailHead("gem", SOUL, "Soul Core", ("%d shard%s to spend"):format(d.shards, d.shards == 1 and "" or "s"))
		detailBody(("Every hero shares this tree. Shards are rare: each boss gives <b>%d</b> the first time you defeat it, and Soul Geodes sometimes grow in the dungeon.")
			:format(d.bossShards), 100, 90)
		detailBody(("Bosses defeated: <b>%d/%d</b>\nGeodes mined: <b>%d</b>\nShards earned: <b>%d</b>  ·  spent: <b>%d</b>")
			:format(d.bossesDone, d.bossesTotal, d.geodes, d.earned, d.spent), 196, 90, COL.dim)
		detailBody("Pick a glowing node to see it and spend shards.", 292, 40, SOUL)
	end
	-- the reset, at the bottom of the panel
	local reset = make("TextButton", { Text = resetText, Font = FONT_B, TextSize = 13, TextWrapped = true,
		TextColor3 = COL.dim, BackgroundColor3 = COL.panel, Size = UDim2.new(1, -32, 0, 40), Position = UDim2.new(0, 16, 1, -56),
		BorderSizePixel = 0 }, { corner(8), stroke(COL.stroke, 0.5) })
	local armed = false
	reset.Activated:Connect(function()
		if not last or (last.spent or 0) <= 0 then return end
		if not armed then
			armed = true
			reset.Text = "Click again to buy Soul Rewind"
			reset.TextColor3 = COL.bad
			task.delay(3, function()
				if reset.Parent then armed = false; reset.Text = resetText; reset.TextColor3 = COL.dim end
			end)
			return
		end
		armed = false
		reset.Text = resetText
		reset.TextColor3 = COL.dim
		if RESET and RESET.ProductId ~= 0 then
			MarketplaceService:PromptProductPurchase(Players.LocalPlayer, RESET.ProductId)
		else
			reset.Text = "Soul Rewind isn't on sale yet"
		end
	end)
	reset.Parent = detail
	resetBtn = reset
end

-- ===== the tree =====
function SoulTreeUI:_render(d)
	last = d
	resetText = (d.spent or 0) > 0 and ("Soul Rewind (R$ %d): reset the tree, every shard returned"):format(RESET and RESET.Price or 0)
		or "Nothing to reset yet"
	shardLabel.Text = ('<font color="#%s">◆</font> %d Soul Shard%s'):format(SOUL:ToHex(), d.shards, d.shards == 1 and "" or "s")
	sourceLabel.Text = ("Earned %d  ·  spent %d  ·  bosses %d/%d"):format(d.earned, d.spent, d.bossesDone, d.bossesTotal)
	for _, ch in canvas:GetChildren() do
		if ch:IsA("GuiObject") and ch.Name ~= "Backdrop" then ch:Destroy() end
	end
	local byId = {}
	for _, n in d.nodes do byId[n.id] = n end
	local hc = heroColor(d)
	local function stateOf(n): NodeState
		if n.have >= n.ranks then return "maxed" end
		if n.have > 0 then return n.blocker == nil and "ready" or "owned" end
		return n.blocker == nil and "ready" or "locked"
	end

	-- the trunk, under the core
	line(ROOT, Vector2.new(ROOT.X, CANVAS_H + 10), Color3.fromRGB(120, 180, 220), true, 14)

	-- Body branch
	local prev = ROOT
	for _, id in BODY_SPINE do
		local n = byId[id]
		local p = BODY_POS[id]
		if n and p then
			line(prev, p, SOUL, n.have > 0)
			prev = p
		end
	end
	if byId.Ferocity then line(BODY_POS.Precision, BODY_POS.Ferocity, SOUL, byId.Ferocity.have > 0) end

	-- Passive branch: trunk up through two gates
	local spent = d.spent or 0
	line(ROOT, GATE1, GOLD, spent >= 6)
	line(GATE1, GATE2, GOLD, spent >= 15)
	for _, id in { "SoulSiphon", "Tumbler", "ManaTide" } do
		if byId[id] then line(GATE1, PASSIVE_POS[id], GOLD, byId[id].have > 0) end
	end
	for _, id in { "LastStand", "GeodeSense" } do
		if byId[id] then line(GATE2, PASSIVE_POS[id], GOLD, byId[id].have > 0) end
	end

	-- Ability branch
	prev = ROOT
	for i, p in RANK_POS do
		line(prev, p, hc, d.abilityRank >= i)
		prev = p
	end
	for i, p in SLOT_POS do
		local sl = (d.slots or {})[i]
		if sl then
			line(i == 1 and RANK_POS[2] or SLOT_POS[i - 1], p, hc, sl.learned)
		end
	end

	-- gates over the lines
	gate(GATE1, 6, spent)
	gate(GATE2, 15, spent)

	-- nodes on top
	for id, p in BODY_POS do
		local n = byId[id]
		if n then node(p, 54, n.icon, SOUL, stateOf(n), ("%d/%d"):format(n.have, n.ranks), { kind = "node", id = id }) end
	end
	for id, p in PASSIVE_POS do
		local n = byId[id]
		if n then node(p, 50, n.icon, GOLD, stateOf(n), nil, { kind = "node", id = id }) end
	end
	for i, p in RANK_POS do
		local r = d.abilityRanks[i]
		if r then
			local st: NodeState = d.abilityRank >= i and "maxed"
				or ((d.abilityRank + 1 == i and d.shards >= r.cost) and "ready" or "locked")
			node(p, i == 3 and 64 or 54, ({ "burst", "rune", "crown" })[i], hc, st, nil, { kind = "rank", id = i })
		end
	end
	for i, p in SLOT_POS do
		local sl = (d.slots or {})[i]
		if sl then
			local st: NodeState = sl.learned and "maxed" or ((sl.nextUp and d.shards >= sl.cost) and "ready" or "locked")
			node(p, 54, "star", hc, st, sl.key, { kind = "slot", id = i })
		end
	end
	-- the core
	node(ROOT, 84, "gem", SOUL, "maxed", nil, { kind = "root", id = 0 })

	-- branch names
	local function tag(text: string, pos: Vector2, color: Color3)
		label({ Text = text, Font = FONT_H, TextSize = 17, TextColor3 = color, TextXAlignment = Enum.TextXAlignment.Center,
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(pos.X, pos.Y), Size = UDim2.fromOffset(200, 22), ZIndex = 6 }).Parent = canvas
	end
	tag("Body", Vector2.new(175, 62), SOUL)
	tag("Passives", Vector2.new(350, 100), GOLD)
	tag(("%s  ·  %s"):format(d.className, d.abilityName), Vector2.new(560, 100), hc)

	showDetail(d)
end

local function build()
	gui = make("ScreenGui", { Name = "SoulTreeGui", ResetOnSpawn = false, IgnoreGuiInset = true, Enabled = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 20 })
	local shade = make("TextButton", { Text = "", AutoButtonColor = false, BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.3, Size = UDim2.fromScale(1, 1) })
	shade.Activated:Connect(close)
	shade.Parent = gui
	panel = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(W, H),
		BackgroundColor3 = COL.bg, BorderSizePixel = 0, Active = true,
	}, { corner(16), stroke(SOUL, 0.45, 2),
		make("UIGradient", { Rotation = 90, Color = ColorSequence.new(Color3.fromRGB(20, 26, 42), Color3.fromRGB(10, 8, 14)) }) })
	local scale = make("UIScale", {})
	scale.Parent = panel
	local function fit()
		local cam = workspace.CurrentCamera
		if not cam then return end
		local v = cam.ViewportSize
		local inset = GuiService:GetGuiInset()
		scale.Scale = math.min(1, (v.X - 24) / W, (v.Y - inset.Y - 24) / H)
	end
	fit()
	if workspace.CurrentCamera then workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fit) end

	label({ Text = "The Soul Tree", Font = FONT_H, TextSize = 30, TextColor3 = SOUL,
		Size = UDim2.new(0.5, 0, 0, 36), Position = UDim2.fromOffset(24, 14) }).Parent = panel
	sourceLabel = label({ TextSize = 13, TextColor3 = COL.dim, Size = UDim2.new(0.5, 0, 0, 18), Position = UDim2.fromOffset(26, 50) })
	sourceLabel.Parent = panel
	shardLabel = label({ Font = FONT_B, TextSize = 24, TextXAlignment = Enum.TextXAlignment.Right,
		Size = UDim2.new(0.5, -84, 0, 36), Position = UDim2.new(0.5, 0, 0, 14) })
	shardLabel.Parent = panel
	local closeBtn = make("TextButton", { Text = "X", Font = FONT_B, TextSize = 20, TextColor3 = COL.text,
		BackgroundColor3 = COL.panel, Size = UDim2.fromOffset(42, 42), Position = UDim2.new(1, -58, 0, 14), BorderSizePixel = 0 }, { corner(8) })
	closeBtn.Activated:Connect(close)
	closeBtn.Parent = panel

	-- the tree's canvas, with a faint glow behind the core
	canvas = make("Frame", { BackgroundTransparency = 1, ClipsDescendants = true, Size = UDim2.fromOffset(CANVAS_W, CANVAS_H),
		Position = UDim2.fromOffset(14, 104) })
	local backdrop = make("Frame", { Name = "Backdrop", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 0 })
	for k, r in { 420, 300, 190 } do
		make("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(ROOT.X, ROOT.Y), Size = UDim2.fromOffset(r, r),
			BackgroundColor3 = SOUL, BackgroundTransparency = 0.97 - k * 0.012, BorderSizePixel = 0, ZIndex = 0 }, { round() }).Parent = backdrop
	end
	backdrop.Parent = canvas
	canvas.Parent = panel

	detail = make("Frame", { BackgroundColor3 = Color3.fromRGB(18, 18, 28), BackgroundTransparency = 0.1, BorderSizePixel = 0,
		Size = UDim2.fromOffset(W - CANVAS_W - 44, H - 96 - 18), Position = UDim2.fromOffset(CANVAS_W + 26, 82) },
		{ corner(12), stroke(COL.stroke, 0.4) })
	detail.Parent = panel

	label({ Text = "Esc or click outside to close", TextSize = 12, TextColor3 = COL.dim, TextTransparency = 0.3,
		Size = UDim2.fromOffset(260, 18), Position = UDim2.fromOffset(24, 82) }).Parent = panel

	panel.Parent = gui
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	game:GetService("UserInputService").InputBegan:Connect(function(input)
		if gui.Enabled and (input.KeyCode == Enum.KeyCode.Escape or input.KeyCode == Enum.KeyCode.ButtonB) then close() end
	end)
end

function SoulTreeUI:Show(d)
	if not gui then build() end
	if not d or not d.open then return end
	if not gui.Enabled then selected = { kind = "root", id = 0 } end
	SoulTreeUI:_render(d)
	gui.Enabled = true
end

function SoulTreeUI:IsOpen(): boolean
	return gui ~= nil and gui.Enabled
end

function SoulTreeUI:Init(_c)
	build()
end

return SoulTreeUI
