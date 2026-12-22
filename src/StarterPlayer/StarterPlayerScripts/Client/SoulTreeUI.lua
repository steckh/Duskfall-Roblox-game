--!strict
-- SoulTreeUI (client)
-- The Soul Tree screen, opened at the tree in the castle. Draws the SoulData
-- payload (see Server/SoulService) as a tree growing from a soul core:
--   left branch    Body: the ranked stat nodes
--   middle branch  Passives, behind two gates (shards spent in the tree)
--   right branch   this hero's ability ranks, then the path they walk
-- A second page, Paths, holds this hero's specialisations (Shared/Paths): one
-- stem for each path, growing calling -> skill -> mastery.
-- Picking a node shows it in the panel on the right, where it's bought. On a
-- phone the tree is taller than its window and scrolls, from the core up.
-- SoulAction is sent to spend; the reset is the Soul Rewind product.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MarketplaceService = game:GetService("MarketplaceService")
local Monetization = require(ReplicatedStorage.Shared.Monetization)
local RESET = Monetization.product("SoulReset")
local Net = require(ReplicatedStorage.Shared.Net)
local Theme = require(ReplicatedStorage.Shared.Theme)
local IconFactory = require(script.Parent.IconFactory)
local UIKit = require(script.Parent.UIKit)

local SoulTreeUI = {}
local gui: ScreenGui
local win: any
local canvas: Frame
local detail: ScrollingFrame
local spend: TextButton -- the picked node's price, or why it can't be bought
local onSpend: (() -> ())? = nil
local last
local selected: { kind: string, id: any } = { kind = "root", id = 0 }
local page = "tree" -- or "paths"
-- the tree opens at its roots, the Paths page at the names on top
local function noScroll() end
local scrollHome: () -> () = noScroll
local setTab: (any) -> ()

local COL = Theme.UI
local SOUL = Color3.fromRGB(140, 220, 255)
local GOLD = Color3.fromRGB(255, 205, 120)
local BRANCH_DIM = Color3.fromRGB(70, 66, 84)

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
local PATH_POS = Vector2.new(585, 205) -- the way to the Paths page
-- the Paths page: how high each step stands above the hero
local STEP_Y = { 335, 225, 105 }

local make, corner = UIKit.create, UIKit.corner
local function round() return make("UICorner", { CornerRadius = UDim.new(0.5, 0) }) end
local function stroke(c: Color3, t: number?, th: number?) return make("UIStroke", { Color = c, Transparency = t or 0.3, Thickness = th or 1 }) end
-- text on the canvas, centred on a point
local function label(text: string, size: number, color: Color3, pos: Vector2, w: number, z: number): TextLabel
	-- outlined: the lines between nodes run behind these
	return UIKit.text(canvas, text, size >= 16 and "head" or "tag", {
		TextStrokeColor3 = Color3.fromRGB(18, 14, 12), TextStrokeTransparency = 0.15,
		TextSize = size, TextColor3 = color, TextXAlignment = Enum.TextXAlignment.Center, AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(pos.X, pos.Y), Size = UDim2.fromOffset(w, size + 6), ZIndex = z,
	})
end

local function send(action) Net:Get(Net.Names.SoulAction):FireServer(action) end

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
	f.Parent = canvas
end

type NodeState = "maxed" | "owned" | "ready" | "locked"

-- one round node: icon, ring for its state, rank under it
local function node(pos: Vector2, size: number, icon: string, color: Color3, state: NodeState, rankText: string?, sel: { kind: string, id: any })
	local isSel = selected.kind == sel.kind and selected.id == sel.id
	local lit = state == "maxed" or state == "owned"
	local ringCol = state == "maxed" and GOLD or (state == "locked" and Color3.fromRGB(90, 86, 100) or (lit and color or SOUL))
	local btn = make("TextButton", {
		Name = "Node_" .. sel.kind .. "_" .. tostring(sel.id), Text = "", AutoButtonColor = true,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(pos.X, pos.Y),
		Size = UDim2.fromOffset(size, size), BackgroundColor3 = lit and color:Lerp(Color3.new(0, 0, 0), 0.55) or Color3.fromRGB(22, 20, 28),
		BorderSizePixel = 0, ZIndex = 4,
	}, { round() })
	-- a round iron medallion, its metal the colour of the node's state
	UIKit.layer(btn, "medal", {
		Name = "Ring", ImageColor3 = isSel and Color3.new(1, 1, 1) or ringCol, ImageTransparency = state == "locked" and 0.25 or 0, ZIndex = 6,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(isSel and 1.34 or 1.22, isSel and 1.34 or 1.22),
	})
	local ic = IconFactory.make(icon, { size = math.floor(size * 0.72), color = state == "locked" and Color3.fromRGB(110, 104, 116) or color,
		rarity = state == "maxed" and "Legendary" or "Rare", dim = state == "locked",
		anchor = Vector2.new(0.5, 0.5), position = UDim2.fromScale(0.5, 0.5), parent = btn, zIndex = 5 })
	local c = ic:FindFirstChildOfClass("UICorner")
	if c then c.CornerRadius = UDim.new(0.5, 0) end
	local square = ic:FindFirstChild("Rim")
	if square then square:Destroy() end
	for _, d in ic:GetDescendants() do
		if d:IsA("GuiObject") then d.Active = false end
	end
	ic.Active = false
	if rankText then
		local tag = label(rankText, 16, state == "maxed" and GOLD or (lit and COL.text or COL.dim), pos + Vector2.new(0, size / 2 + 5), 50, 6)
		tag.TextStrokeColor3 = COL.bg
		tag.TextStrokeTransparency = 0.2
	end
	local function pick()
		selected = sel
		if last then win:redraw(function() SoulTreeUI:_render(last) end) end
	end
	btn.Activated:Connect(pick)
	-- the tree shrinks on a phone: let a finger land a little beside the node
	if size < 72 then
		make("TextButton", {
			Name = "Hit", Text = "", BackgroundTransparency = 1, Selectable = false, AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(72, 72), ZIndex = 7, Parent = btn,
		}).Activated:Connect(pick)
	end
	btn.Parent = canvas
	return btn
end

local function gate(at: Vector2, need: number, spent: number)
	local open = spent >= need
	UIKit.layer(canvas, "plaque", {
		Name = "Gate", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(at.X, at.Y), Size = UDim2.fromOffset(132, 34), SliceScale = 0.3, ZIndex = 4,
	})
	label((open and "◆ %d spent" or "Spend ◆ %d"):format(need), 16, open and GOLD or COL.dim, at, 100, 5)
end

-- ===== the detail panel =====
local detailOrder = 0
local function detailHead(icon: string, color: Color3, title: string, sub: string)
	local head = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 52), Parent = detail })
	IconFactory.make(icon, { size = 48, color = color, rarity = "Epic", position = UDim2.fromOffset(0, 2), parent = head, zIndex = 1 })
	UIKit.text(head, title, "title", { TextSize = 28, TextColor3 = color, Position = UDim2.fromOffset(60, 0), Size = UDim2.new(1, -60, 0, 30) })
	UIKit.text(head, sub, "small", { Position = UDim2.fromOffset(60, 30), Size = UDim2.new(1, -60, 0, 20) })
	detailOrder = 0
end

local function detailBody(text: string, color: Color3?, style: string?)
	detailOrder += 1
	UIKit.para(detail, text, style or "body", detailOrder, color)
end

local function detailPips(have: number, max: number, color: Color3)
	detailOrder += 1
	local row = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 8), LayoutOrder = detailOrder, Parent = detail }, { UIKit.list(5, true) })
	for i = 1, max do
		make("Frame", {
			Size = UDim2.new(1 / max, -5, 1, 0), BorderSizePixel = 0, LayoutOrder = i, BackgroundColor3 = i <= have and color or COL.locked,
			BackgroundTransparency = i <= have and 0 or 0.3, Parent = row,
		}, { corner(4) })
	end
end

local function detailButton(text: string, enabled: boolean, onClick: (() -> ())?)
	spend.Visible = true
	onSpend = onClick
	UIKit.setButton(spend, { text = text, on = enabled })
end

-- Soul Rewind: a product, so it asks twice
local function resetButton(d)
	local price = RESET and RESET.Price or 0
	if (d.spent or 0) <= 0 then return end
	detailBody("Soul Rewind resets the tree and returns every shard.", COL.dim, "small")
	detailOrder += 1
	local text = ("Soul Rewind  ·  %s %d"):format(UIKit.ROBUX, price)
	local armed = false
	local b: TextButton
	b = UIKit.button(detail, text, "danger", UDim2.new(1, 0, 0, UIKit.TOUCH), nil, function()
		if not armed then
			armed = true
			b.Text = "Tap again to buy it"
			task.delay(3, function()
				if b.Parent then armed = false; b.Text = text end
			end)
			return
		end
		armed = false
		b.Text = text
		if RESET and RESET.ProductId ~= 0 then
			MarketplaceService:PromptProductPurchase(Players.LocalPlayer, RESET.ProductId)
		else
			b.Text = "Not on sale yet"
		end
	end)
	b.Name = "Reset"
	b.LayoutOrder = detailOrder
end

local function showDetail(d)
	UIKit.clear(detail)
	spend.Visible = false
	onSpend = nil
	local hc = heroColor(d)
	if selected.kind == "node" then
		local n
		for _, x in d.nodes do if x.id == selected.id then n = x end end
		if not n then selected = { kind = "root", id = 0 }; return showDetail(d) end
		local color = n.kind == "passive" and GOLD or SOUL
		local maxed = n.have >= n.ranks
		detailHead(n.icon, color, n.name, n.kind == "passive" and "Passive" or ("Body  ·  rank %d of %d"):format(n.have, n.ranks))
		if n.ranks > 1 then detailPips(n.have, n.ranks, color) end
		if n.kind == "passive" then
			detailBody(n.next or n.now or "")
		else
			if n.have > 0 then detailBody(("Now: <b>%s</b>"):format(n.now)) end
			if not maxed then detailBody(("Next rank: <b>%s</b>"):format(n.next), color) end
		end
		if maxed then
			detailButton(n.kind == "passive" and "Unlocked" or "All ranks taken", false)
		else
			local ok = n.blocker == nil
			local text = ok and ("Spend ◆ %d"):format(n.cost) or n.blocker
			-- the server only says there are too few: say how many are missing
			if n.blocker == "Not enough shards" then text = UIKit.price("Spend", n.cost, d.shards, "◆") end
			detailButton(text, ok, function() send({ op = "node", id = n.id }) end)
		end
	elseif selected.kind == "rank" then
		local i = selected.id :: number
		local r = d.abilityRanks[i]
		local got = d.abilityRank >= i
		detailHead(({ "burst", "rune", "crown" })[i] or "star", hc, r.name, ("%s  ·  rank %d of 3"):format(d.abilityName, i))
		detailBody(r.text ~= "" and r.text or "Awakens this ability.")
		detailBody("Ranks belong to this hero. Switch heroes in the castle to rank theirs.", COL.dim, "small")
		if got then
			detailButton("Ranked", false)
		elseif d.abilityRank + 1 == i then
			local text, ok = UIKit.price("Rank up", r.cost, d.shards, "◆")
			detailButton(text, ok, function() send({ op = "ability" }) end)
		else
			detailButton(("◆ %d, after %s"):format(r.cost, d.abilityRanks[i - 1].name), false)
		end
	elseif selected.kind == "step" then
		local id = selected.id :: string -- the path's id and the step: "Paladin2"
		local path, i = nil, tonumber(id:sub(-1)) :: number
		for _, x in d.paths do if x.id == id:sub(1, -2) then path = x end end
		if not path then selected = { kind = "root", id = 0 }; return showDetail(d) end
		local s = path.list[i]
		detailHead(s.icon, path.color, s.name, ("%s  ·  %s"):format(path.name, i == 1 and "always on" or ("%s, key %s"):format(s.kind:lower(), s.key)))
		detailBody(s.text)
		if s.cooldown then detailBody(("Every <b>%ds</b>  ·  <b>%d</b> mana"):format(s.cooldown, s.mana), COL.dim, "small") end
		if path.steps >= i then
			if path.active then
				detailBody(("%s walks this path."):format(d.className), COL.dim, "small")
				detailButton(i == 1 and "Walking this path" or "Learned", false)
			else
				detailBody("This path is yours. Changing between your paths costs nothing.", COL.dim, "small")
				detailButton("Walk this path", true, function() send({ op = "path", id = path.id, walk = true }) end)
			end
		elseif path.steps + 1 == i then
			if i == 1 then
				detailBody(("A hero walks one path at a time. This one is for %s only."):format(d.className), COL.dim, "small")
			end
			local text, ok = UIKit.price(i == 1 and "Open path" or "Learn", s.cost, d.shards, "◆")
			detailButton(text, ok, function() send({ op = "path", id = path.id }) end)
		else
			detailButton(("◆ %d, after %s"):format(s.cost, path.list[i - 1].name), false)
		end
	elseif selected.kind == "paths" then
		local walking
		for _, x in d.paths do if x.active and x.steps > 0 then walking = x end end
		if walking then
			detailHead(walking.icon, walking.color, walking.name, walking.role)
			detailBody(walking.list[1].text)
		else
			detailHead("star", hc, "Paths", ("What %s becomes"):format(d.className))
		end
		detailBody("Each path is its own way to play this hero: a calling that is always on, then two abilities no one else has.")
		detailBody(("%d paths for %s. Paths you open are kept, and you can change between them in the castle."):format(#d.paths, d.className), COL.dim, "small")
		if page == "tree" then
			detailButton("See the paths", true, function() SoulTreeUI:_page("paths") end)
		end
	else
		detailHead("gem", SOUL, "Soul Core", ("%d shard%s to spend"):format(d.shards, d.shards == 1 and "" or "s"))
		detailBody("Every hero shares this tree. Pick a node with a bright ring to spend shards.")
		detailBody(("Shards are rare: each boss gives %d the first time you defeat it, and Soul Geodes sometimes grow in the dungeon."):format(d.bossShards), COL.dim, "small")
		detailBody(("Bosses defeated  <b>%d/%d</b>\nGeodes mined  <b>%d</b>\nShards earned  <b>%d</b>, spent <b>%d</b>")
			:format(d.bossesDone, d.bossesTotal, d.geodes, d.earned, d.spent), COL.dim, "small")
		resetButton(d)
	end
end

-- ===== the Paths page =====
-- the hero at the foot, a stem for each path fanning up from them
local function renderPaths(d)
	local hc = heroColor(d)
	local n = #d.paths
	local gap = n > 3 and 168 or 215
	for k, path in d.paths do
		local x = CANVAS_W / 2 + (k - (n + 1) / 2) * gap
		local walking = path.active and path.steps > 0
		-- a soft column of the path's colour behind the one being walked
		if walking then
			make("Frame", {
				AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.fromOffset(x, 4), Size = UDim2.fromOffset(gap - 16, 396), BackgroundColor3 = path.color,
				BackgroundTransparency = 0.88, BorderSizePixel = 0, ZIndex = 1, Parent = canvas,
			}, { corner(14), stroke(path.color, 0.55, 1) })
		end
		label(path.name, 18, path.color, Vector2.new(x, 24), gap - 14, 6)
		label(path.role, 14, COL.dim, Vector2.new(x, 45), gap - 14, 6)
		local prev = ROOT
		for i, y in STEP_Y do
			local p = Vector2.new(x, y)
			local got = path.steps >= i
			line(prev, p + Vector2.new(0, i == 1 and 50 or 64), path.color, got) -- up to the foot of its name
			prev = p
		end
		for i, y in STEP_Y do
			local s = path.list[i]
			local st: NodeState = path.steps >= i and (walking and "maxed" or "owned")
				or ((path.steps + 1 == i and d.shards >= s.cost) and "ready" or "locked")
			node(Vector2.new(x, y), i == 3 and 66 or 56, s.icon, path.color, st, i > 1 and s.key or nil, { kind = "step", id = path.id .. i })
			label(s.name, 14, path.steps >= i and COL.text or COL.dim, Vector2.new(x, y + (i == 1 and 40 or 54)), gap - 10, 6)
		end
	end
	node(ROOT + Vector2.new(0, 18), 76, "helm", hc, "owned", nil, { kind = "paths", id = 0 })
	label(d.className, 18, hc, ROOT + Vector2.new(0, -38), 200, 6)
end

function SoulTreeUI:_page(id: string)
	page = id
	selected = id == "paths" and { kind = "paths", id = 0 } or { kind = "root", id = 0 }
	setTab(id)
	if last then win:redraw(function() SoulTreeUI:_render(last) end) end
	scrollHome()
end

-- ===== the tree =====
function SoulTreeUI:_render(d)
	last = d
	win:money("Shards", "◆ " .. d.shards, SOUL)
	UIKit.clear(canvas)
	if page == "paths" then
		renderPaths(d)
		showDetail(d)
		return
	end
	local byId = {}
	for _, n in d.nodes do byId[n.id] = n end
	local hc = heroColor(d)
	local function stateOf(n): NodeState
		if n.have >= n.ranks then return "maxed" end
		if n.have > 0 then return n.blocker == nil and "ready" or "owned" end
		return n.blocker == nil and "ready" or "locked"
	end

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
	local walking
	for _, x in d.paths do if x.active and x.steps > 0 then walking = x end end
	line(RANK_POS[2], PATH_POS, walking and walking.color or hc, walking ~= nil)

	-- gates over the lines
	gate(GATE1, 6, spent)
	gate(GATE2, 15, spent)

	-- nodes on top
	for id, p in BODY_POS do
		local n = byId[id]
		if n then node(p, 56, n.icon, SOUL, stateOf(n), ("%d/%d"):format(n.have, n.ranks), { kind = "node", id = id }) end
	end
	for id, p in PASSIVE_POS do
		local n = byId[id]
		if n then node(p, 56, n.icon, GOLD, stateOf(n), nil, { kind = "node", id = id }) end
	end
	for i, p in RANK_POS do
		local r = d.abilityRanks[i]
		if r then
			local st: NodeState = d.abilityRank >= i and "maxed"
				or ((d.abilityRank + 1 == i and d.shards >= r.cost) and "ready" or "locked")
			node(p, i == 3 and 64 or 56, ({ "burst", "rune", "crown" })[i], hc, st, nil, { kind = "rank", id = i })
		end
	end
	node(PATH_POS, 72, walking and walking.icon or "star", walking and walking.color or hc, walking and "owned" or "ready", nil, { kind = "paths", id = 0 })
	label(walking and walking.name or "Choose a path", 16, walking and walking.color or SOUL, PATH_POS + Vector2.new(0, 48), 200, 6)
	-- the core
	node(ROOT, 84, "gem", SOUL, "maxed", nil, { kind = "root", id = 0 })

	-- branch names
	label("Body", 18, SOUL, Vector2.new(175, 58), 200, 6)
	label("Passives", 18, GOLD, Vector2.new(350, 98), 160, 6)
	label(("%s  ·  %s"):format(d.className, d.abilityName), 18, hc, Vector2.new(565, 98), 260, 6)

	showDetail(d)
end

local function build()
	gui = make("ScreenGui", {
		Name = "SoulTreeGui", ResetOnSpawn = false, IgnoreGuiInset = true, Enabled = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 20,
	})
	UIKit.fit(gui)
	win = UIKit.window({ parent = gui, gui = gui, name = "SoulTreeOverlay", title = "Soul Tree", w = 1080, h = 640 })
	local view = make("ScrollingFrame", {
		Name = "View", BackgroundTransparency = 1, BorderSizePixel = 0, Selectable = false, ScrollBarThickness = 5, ScrollBarImageColor3 = COL.stroke,
		ScrollingDirection = Enum.ScrollingDirection.Y, Parent = win.body,
	})
	local zoom = make("UIScale", {})
	canvas = make("Frame", { Name = "Tree", BackgroundTransparency = 1, Size = UDim2.fromOffset(CANVAS_W, CANVAS_H), AnchorPoint = Vector2.new(0.5, 0), Parent = view }, { zoom })
	setTab = UIKit.tabs(win.body, UDim2.new(), UDim2.new(0, 300, 0, UIKit.TOUCH), { { "tree", "Soul Tree" }, { "paths", "Paths" } }, function(id) SoulTreeUI:_page(id) end)
	setTab(page)
	local inside, side = UIKit.page(win.body)
	detail = UIKit.scroll(inside, UDim2.new(), UDim2.new(1, 0, 1, -62), UIKit.list(10))
	spend = UIKit.button(inside, "", "primary", UDim2.new(1, 0, 0, 52), UDim2.new(0, 0, 1, -52), function()
		if onSpend then onSpend() end
	end)
	spend.Name = "Spend"
	spend.TextSize = 16 -- "Spend 15 shards in the tree first" has to fit
	scrollHome = function() view.CanvasPosition = Vector2.new(0, page == "paths" and 0 or 9999) end
	win.first = function() return canvas:FindFirstChild("Node_root_0") end
	-- the tree is as wide as its side of the window allows, never larger than drawn
	win.onLayout = function(small: boolean, w: number, h: number)
		local sideW = small and 296 or 316
		side.Position, side.Size = UDim2.new(1, -sideW, 0, 0), UDim2.new(0, sideW, 1, 0)
		local room = w - sideW - 14
		-- under the page tabs
		local top = UIKit.TOUCH
		view.Position, view.Size = UDim2.fromOffset(0, top), UDim2.new(1, -sideW - 14, 1, -top)
		h -= top
		local z = math.min(1, (room - 8) / CANVAS_W)
		zoom.Scale = z
		view.CanvasSize = UDim2.fromOffset(0, CANVAS_H * z)
		canvas.Position = UDim2.new(0.5, 0, 0, math.max(0, h - CANVAS_H * z) / 2)
		scrollHome()
	end
	win.layout()
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
end

function SoulTreeUI:Show(d)
	if not gui then build() end
	if not d or not d.open then return end
	if not win.isOpen then
		page, selected = "tree", { kind = "root", id = 0 }
		setTab(page)
	end
	win:open()
	win:redraw(function() SoulTreeUI:_render(d) end)
end

function SoulTreeUI:IsOpen(): boolean
	return win ~= nil and win.isOpen
end

function SoulTreeUI:Close()
	if win then win:close(true) end
end

function SoulTreeUI:Init(_c)
	build()
end

return SoulTreeUI
