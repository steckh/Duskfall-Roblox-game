-- HudUI: what is on screen during a run, and the notices (toasts).
--   top left      level, health, mana, XP; the party's rows; one quest line
--   top right     floor, gold and foes left; a small map (tap to enlarge); a
--                 menu button for everything else, and the weapon bag
--   bottom        skill and roll with their cooldowns (on touch the buttons of
--                 InputController show those), the held weapon, set progress
-- The middle stays free. Everything is placed by place(), which knows about
-- Roblox's top buttons, the party's rows and the device.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Players = game:GetService("Players")
local Net = require(ReplicatedStorage.Shared.Net)
local Upgrades = require(ReplicatedStorage.Shared.Upgrades)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Util = require(ReplicatedStorage.Shared.Util)
local Theme = require(ReplicatedStorage.Shared.Theme)
local Contests = require(ReplicatedStorage.Shared.Contests)
local IconFactory = require(script.Parent.IconFactory)
local UIKit = require(script.Parent.UIKit)
local UISkin = require(script.Parent.UISkin)

local HudUI = {}
local player = Players.LocalPlayer
local COL = Theme.UI
local create, corner = UIKit.create, UIKit.corner

local S: any -- shared with the other screens, see UIController
local ctx: any
local hud: Frame
local refs: { [string]: any } = {}

local SIDE = 16 -- distance from the screen's edges
local LEFT_W = 240 -- vitals, party rows and quest line share this width
local VITALS_H = 46
local MAP_W, MAP_H = 150, 124
local MAP_FOOT = 18 -- the line under the rooms: how many are left
local partyRowsH = 0

local isTouch = UIKit.touch

-- a label that reads over any scenery
local function outlined(l: TextLabel): TextLabel
	l.TextStrokeColor3 = Color3.new(0, 0, 0)
	l.TextStrokeTransparency = 0.45
	return l
end

-- ===== vitals =====

local function buildVitals()
	local v = create("Frame", { Name = "Vitals", BackgroundTransparency = 1, Size = UDim2.fromOffset(LEFT_W, VITALS_H), Parent = hud })
	refs.vitals = v
	local lvl = create("Frame", { BackgroundColor3 = COL.panel, BorderSizePixel = 0, Position = UDim2.fromOffset(0, -4), Size = UDim2.fromOffset(52, 52), ZIndex = 3, Parent = v }, { corner(26) })
	UIKit.layer(lvl, "medal", { ImageColor3 = Color3.fromRGB(170, 158, 146), Position = UDim2.fromOffset(-3, -3), Size = UDim2.new(1, 6, 1, 6) })
	refs.level = UIKit.text(lvl, "1", "title", { TextSize = 26, TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1) })
	refs.hp = UIKit.bar(v, UDim2.fromOffset(50, 0), UDim2.new(1, -50, 0, 20), COL.hp, 1)
	refs.hpText = outlined(UIKit.text(refs.hp.Parent, "", "tag", {
		TextColor3 = COL.text, TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1), ZIndex = 3,
	}))
	refs.mp = UIKit.bar(v, UDim2.fromOffset(50, 26), UDim2.new(1, -54, 0, 8), COL.mp, 1)
	refs.xp = UIKit.bar(v, UDim2.fromOffset(50, 40), UDim2.new(1, -62, 0, 4), COL.xp, 0)
	-- the Hollow's hunger, under the rest (HudUI.Hunger)
	refs.hunger = UIKit.bar(v, UDim2.fromOffset(50, 48), UDim2.new(1, -54, 0, 8), COL.accent, 1)
	refs.hunger.Parent.Visible = false
end

-- ===== the strip on the right: floor, gold, foes left =====

local function buildStrip()
	local strip = UIKit.slab({
		Name = "Strip", AnchorPoint = Vector2.new(1, 0), Size = UDim2.fromOffset(0, 32), AutomaticSize = Enum.AutomaticSize.X, SliceScale = 0.35, Parent = hud,
	}, { UIKit.pad(14, 0), create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6), VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
	}) })
	refs.strip = strip
	local function value(order: number, glyph: string?, color: Color3): (TextLabel, Frame?)
		local icon = nil
		if glyph then
			icon = UIKit.glyph(strip, glyph, color, 16)
			icon.LayoutOrder = order
		end
		local l = UIKit.text(strip, "", "strong", {
			TextColor3 = color, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.new(0, 0, 1, 0), LayoutOrder = order + 1,
			TextTruncate = Enum.TextTruncate.None, -- (or a longer number could stay cut: it is as wide as its text)
		})
		return l, icon
	end
	-- an eye before the floor's number: this is a dark one
	refs.darkMark = UIKit.glyph(strip, "eye", COL.echo, 16)
	refs.darkMark.Name = "DarkMark"
	refs.darkMark.LayoutOrder = 0
	refs.darkMark.Visible = false
	refs.floorText = value(1, nil, COL.text)
	refs.goldText = value(3, "coin", COL.gold)
	refs.foesText, refs.foesIcon = value(5, "skull", COL.text)
end

-- ===== the map =====

local ROOM_ICON = { shop = "$", treasure = "▣", altar = "♦", chance = "?", pact = "♥", cursed = "☠", trial = "⚔", stranger = "…" }
local ROOM_COLOR = {
	shop = COL.gold, treasure = Color3.fromRGB(120, 230, 255), altar = Color3.fromRGB(190, 110, 255), chance = Color3.fromRGB(255, 200, 80),
	pact = Color3.fromRGB(220, 40, 60), cursed = Color3.fromRGB(150, 60, 255), trial = Color3.fromRGB(255, 110, 50),
	stranger = Color3.fromRGB(170, 214, 200),
}
local lastMap: any = nil
local mapBig = false

local function mapCell(c: any): Color3
	if c.current then return COL.accent end
	if c.isExit then return COL.gold end
	if c.isSpawn then return COL.echo end
	-- a room still to do stands out: it has to be cleared before the way down
	return ROOM_COLOR[c.roomType] or (c.cleared and COL.good) or COL.text
end

-- the squares stay and are drawn over: the map changes with every room, and
-- making them all anew each time was a hitch on phones
type Square = { frame: Frame, label: TextLabel? }
local squares: { Square } = {}

local function squareAt(i: number): Square
	local s = squares[i]
	if not s then
		s = { frame = create("Frame", { BorderSizePixel = 0, Parent = refs.mapCanvas }, { corner(4) }), label = nil }
		squares[i] = s
	end
	return s
end

-- the room's sign, or the hero's arrow; nil for a bare square
local function drawSign(s: Square, text: string?, textSize: number)
	local l = s.label
	if not l then
		if not text then return end
		l = create("TextLabel", {
			Font = Theme.Fonts.Bold, TextColor3 = COL.bg, BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Parent = s.frame,
		}) :: TextLabel
		s.label = l
	end
	local label = l :: TextLabel
	label.Visible = text ~= nil
	label.Rotation = 0 -- the arrow may have turned it
	if text then
		label.Text = text
		label.TextSize = textSize
	end
end

local function drawMap()
	refs.mapCursor = nil
	refs.mapTurn = nil
	local cells = lastMap and lastMap.cells or {}
	local left = lastMap and lastMap.left or 0
	refs.mapLeft.Text = #cells == 0 and "" or left == 0 and "Way down open" or left == 1 and "1 room left" or left .. " rooms left"
	refs.mapLeft.TextColor3 = left == 0 and COL.gold or COL.dim
	for i = #cells + 1, #squares do squares[i].frame.Visible = false end
	if #cells == 0 then return end
	local minX, maxX, minY, maxY = math.huge, -math.huge, math.huge, -math.huge
	for _, c in cells do
		minX = math.min(minX, c.gx); maxX = math.max(maxX, c.gx)
		minY = math.min(minY, c.gy); maxY = math.max(maxY, c.gy)
	end
	local w, h = MAP_W - 12, MAP_H - 12 - MAP_FOOT
	if mapBig then w, h = 420 - 32, 300 - 68 - MAP_FOOT end
	-- cells shrink so a wide floor still fits
	local step = math.min(mapBig and 56 or 26, w / (maxX - minX + 1), h / (maxY - minY + 1))
	local size = math.max(4, math.floor(step * 0.86))
	local x0 = (w - (maxX - minX) * step - size) / 2
	local y0 = (h - (maxY - minY) * step - size) / 2
	for i, c in cells do
		local s = squareAt(i)
		local cell = s.frame
		cell.BackgroundColor3 = mapCell(c)
		cell.BackgroundTransparency = c.current and 0 or (c.known and 0.55 or 0.2)
		cell.Size = UDim2.fromOffset(size, size)
		cell.Position = UDim2.fromOffset(x0 + (c.gx - minX) * step, y0 + (c.gy - minY) * step)
		cell.Visible = true
		if c.current then
			drawSign(s, "▲", math.max(12, math.floor(size * 0.6)))
			refs.mapCursor = s.label
		else
			local icon = ROOM_ICON[c.roomType] or (c.isExit and "↓") or nil
			drawSign(s, size >= 12 and icon or nil, math.floor(size * 0.72))
		end
	end
end

local function setMapBig(on: boolean)
	mapBig = on
	local m = refs.map
	-- enlarged it moves to the middle, clear of the touch buttons
	m.AnchorPoint = on and Vector2.new(0.5, 0) or Vector2.new(1, 0)
	m.Size = on and UDim2.fromOffset(420, 300) or UDim2.fromOffset(MAP_W, MAP_H)
	m.ImageTransparency = on and 0 or 0.12
	m.ZIndex = on and 8 or 1
	refs.mapTitle.Visible = on
	refs.mapCanvas.Position = on and UDim2.fromOffset(16, 48) or UDim2.fromOffset(6, 6)
	refs.mapCanvas.Size = on and UDim2.new(1, -32, 1, -68 - MAP_FOOT) or UDim2.new(1, -12, 1, -12 - MAP_FOOT)
	HudUI.Place()
	drawMap()
end

local function buildMap()
	local m = UIKit.slab({ Name = "Minimap", AutoButtonColor = false, Selectable = false, Parent = hud }, nil, true)
	refs.map = m
	refs.mapTitle = UIKit.text(m, "", "strong", { Position = UDim2.fromOffset(16, 10), Size = UDim2.new(1, -32, 0, 28), RichText = true, Visible = false })
	refs.mapCanvas = create("Frame", { Name = "Canvas", BackgroundTransparency = 1, Parent = m })
	refs.mapLeft = UIKit.text(m, "", "tag", {
		Name = "RoomsLeft", AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -6), Size = UDim2.new(1, -12, 0, MAP_FOOT),
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	m.Activated:Connect(function() setMapBig(not mapBig) end)
end

function HudUI.UpdateMinimap(d: any)
	lastMap = d
	drawMap()
end

-- ===== the menu button and its list =====

local menuRows = 0
local function closeMenu()
	refs.menu.Visible = false
end

-- everything reached from the menu button: other screens add their own row
function HudUI.AddRunMenu(order: number, name: string, glyph: string, text: string, key: string?, onClick: () -> ()): TextButton
	menuRows += 1
	refs.menu.Size = UDim2.fromOffset(196, menuRows * UIKit.TOUCH + 20)
	local b = UIKit.card(nil, { Name = name, Size = UDim2.new(1, 0, 0, UIKit.TOUCH), LayoutOrder = order }, true)
	UIKit.glyph(b, glyph, COL.dim, 20, UDim2.new(0, 12, 0.5, 0), Vector2.new(0, 0.5))
	UIKit.text(b, text, "body", { Name = "Label", Position = UDim2.fromOffset(44, 0), Size = UDim2.new(1, -80, 1, 0) })
	if key then
		UIKit.text(b, key, "tag", { Name = "Key", TextXAlignment = Enum.TextXAlignment.Right, Position = UDim2.new(1, -40, 0, 0), Size = UDim2.new(0, 30, 1, 0) })
	end
	b.Activated:Connect(function()
		closeMenu()
		onClick()
	end)
	b.Parent = refs.menu
	return b
end

-- a red dot on the menu button: a party invite is waiting behind it
function HudUI.SetRunBadge(on: boolean)
	refs.menuDot.Visible = on
end

local function buildMenu()
	refs.menuBtn = UIKit.slab({ Name = "RunMenu", Size = UDim2.fromOffset(UIKit.TOUCH, UIKit.TOUCH), Parent = hud }, nil, true)
	-- three bars: the ☰ character comes out as another symbol in Roblox's fonts
	for i = -1, 1 do
		create("Frame", {
			Name = "Bar", BackgroundColor3 = COL.text, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, 0, 0.5, i * 6), Size = UDim2.fromOffset(18, 2), Parent = refs.menuBtn,
		})
	end
	refs.menuDot = create("Frame", {
		Name = "Dot", BackgroundColor3 = COL.bad, BorderSizePixel = 0, Size = UDim2.fromOffset(12, 12), Position = UDim2.new(1, -10, 0, -2),
		Visible = false, ZIndex = 2, Parent = refs.menuBtn,
	}, { corner(6) })
	refs.menu = UIKit.slab({
		Name = "RunMenuList", AnchorPoint = Vector2.new(1, 0), Active = true, Visible = false, ZIndex = 9, Parent = hud,
	}, { UIKit.pad(10), UIKit.list(0) })
	refs.menuBtn.Activated:Connect(function()
		refs.menu.Visible = not refs.menu.Visible
		for _, b in refs.menu:GetChildren() do
			local key = b:FindFirstChild("Key")
			if key then key.Visible = not isTouch() and not UIKit.gamepad() end
		end
	end)
end

-- ===== quests: one line, three on a tap =====

local quests: { any } = {}
local questsOpen = false

-- the lines stay and are written over: quests move with every kill and coin
type QuestLine = { row: Frame, name: TextLabel, count: TextLabel, fill: Frame }
local questLines: { QuestLine } = {}

local function questLine(i: number): QuestLine
	local l = questLines[i]
	if not l then
		local row = create("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 34), Position = UDim2.fromOffset(0, (i - 1) * 34), Parent = refs.quests })
		l = {
			row = row,
			name = outlined(UIKit.text(row, "", "small", { TextColor3 = COL.text, Size = UDim2.new(1, -72, 0, 20) })),
			count = outlined(UIKit.text(row, "", "tag", {
				TextXAlignment = Enum.TextXAlignment.Right, Position = UDim2.new(1, -72, 0, 0), Size = UDim2.fromOffset(72, 20),
			})),
			fill = UIKit.bar(row, UDim2.fromOffset(0, 22), UDim2.new(1, 0, 0, 3), COL.gold, 0),
		}
		questLines[i] = l
	end
	return l
end

local function drawQuests()
	local holder = refs.quests
	local n = math.min(questsOpen and 3 or 1, #quests)
	local on = n > 0 and not isTouch()
	holder.Visible = on
	-- a change of device comes back here through Place
	if not on then return end
	holder.Size = UDim2.fromOffset(LEFT_W, n * 34)
	for i = 1, n do
		local q, l = quests[i], questLine(i)
		l.row.Visible = true
		l.name.Text = q.name
		l.count.Text = ("%d/%d"):format(q.progress, q.target)
		l.fill.Size = UDim2.fromScale(math.clamp(q.progress / math.max(q.target, 1), 0, 1), 1)
	end
	for i = n + 1, #questLines do questLines[i].row.Visible = false end
end

function HudUI.UpdateQuests(list: { any })
	quests = {}
	for _, q in list do
		if q.active and not q.completed then table.insert(quests, q) end
	end
	-- the closest to done first
	table.sort(quests, function(a, b)
		local fa, fb = a.progress / math.max(a.target, 1), b.progress / math.max(b.target, 1)
		if fa ~= fb then return fa > fb end
		return a.id < b.id
	end)
	drawQuests()
end

-- ===== skill, roll and learned skills =====

-- each skill's symbol, by name
local ABILITY_GLYPH = {
	Whirlwind = "burst", Meteor = "star", Dash = "dash", Shadowstep = "ghost", ["Frost Nova"] = "orb",
	["Skullsplitter Leap"] = "axe", ["Thousand Cuts"] = "dagger", ["Fan the Hammer"] = "cannon",
	["Soul Harvest"] = "claw", Thunderstorm = "bolt", Waylight = "lamp", ["Let It Out"] = "claw",
}
HudUI.ABILITY_GLYPH = ABILITY_GLYPH

type Slot = { frame: any, icon: string?, cd: Frame, secs: TextLabel, key: TextLabel, size: number, color: Color3, shown: number, text: string }
local slots: { [string]: Slot } = {}

local function buildSlot(name: string, size: number, x: number, color: Color3, key: string): Slot
	local f = UIKit.slab({
		Name = name, AutoButtonColor = false, Selectable = false, AnchorPoint = Vector2.new(0.5, 1), Size = UDim2.fromOffset(size, size),
		Position = UDim2.new(0.5, x, 1, -SIDE), Parent = hud,
	}, nil, true)
	local cd = create("Frame", {
		Name = "Cooldown", BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.4, BorderSizePixel = 0, Size = UDim2.fromScale(1, 0), ZIndex = 3, Parent = f,
	}, { corner(10) })
	-- the seconds left, in the middle while it recharges
	local secs = outlined(UIKit.text(f, "", "head", { TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1), ZIndex = 4 }))
	local k = outlined(UIKit.text(f, key, "tag", {
		TextColor3 = COL.text, TextXAlignment = Enum.TextXAlignment.Center, TextTruncate = Enum.TextTruncate.None,
		Position = UDim2.new(0, -10, 1, -18), Size = UDim2.new(1, 20, 0, 18), ZIndex = 4,
	}))
	local s: Slot = { frame = f, icon = nil, cd = cd, secs = secs, key = k, size = size, color = color, shown = 0, text = "" }
	slots[name] = s
	return s
end

local function setGlyph(s: Slot, glyph: string)
	if s.icon == glyph then return end
	s.icon = glyph
	local old = s.frame:FindFirstChild("Glyph")
	if old then old:Destroy() end
	UIKit.glyph(s.frame, glyph, s.color, math.floor(s.size * 0.58), UDim2.new(0.5, 0, 0.5, -4), Vector2.new(0.5, 0.5))
end

local function showCooldown(s: Slot, left: number, total: number)
	local on = left > 0 and total > 0
	-- ready, and it already says so
	if not on and s.shown == 0 then return end
	-- in steps smaller than a pixel of the slot
	local frac = on and math.ceil(math.clamp(left / total, 0, 1) * 128) / 128 or 0
	if frac ~= s.shown then
		s.shown = frac
		s.cd.Size = UDim2.fromScale(1, frac)
	end
	local text = not on and "" or left < 3 and ("%.1f"):format(left) or tostring(math.ceil(left))
	if text ~= s.text then
		s.text = text
		s.secs.Text = text
	end
end

local function buildSlots()
	buildSlot("Ability", 60, 0, COL.accent, "Q")
	setGlyph(buildSlot("Roll", 52, 64, COL.echo, "Shift"), "wing")
	-- learned skills (Soul Tree) to the left: R, then T
	refs.extra = {}
	for k, key in { "R", "T" } do
		local s = buildSlot("Ability" .. (k + 1), 52, -6 - 58 * k, COL.echo, key)
		s.frame.Visible = false
		refs.extra[k + 1] = { slot = s, nextReady = 0, total = 6, known = false }
	end
	-- a click on one is a press of its key (InputController)
	for name, s in slots do
		s.frame.Activated:Connect(function()
			if ctx.pressSlot then ctx.pressSlot(name) end
		end)
	end
end

-- ===== the Hollow's hunger =====
-- The server keeps it in attributes on the player (Server/Hunger): how full it
-- is, and, once it is out, when that ends. The skill's slot burns when full.
local HUNGER, HUNGER_FULL = Color3.fromRGB(150, 84, 224), Color3.fromRGB(226, 178, 255)
local function drawHunger()
	if not refs.hunger then return end
	local n = player:GetAttribute("Hunger") :: number?
	local ends = player:GetAttribute("BeastEnds") :: number?
	local frame = refs.hunger.Parent
	if frame.Visible ~= (n ~= nil) then
		frame.Visible = n ~= nil
		HudUI.Place()
	end
	if not n then
		if refs.hungerGlow then refs.hungerGlow.Enabled = false end
		return
	end
	local left = ends and ends - workspace:GetServerTimeNow() or nil
	if left and left > (refs.beastSpan or 0) then refs.beastSpan = left elseif not left then refs.beastSpan = nil end
	local frac = left and math.clamp(left / math.max(refs.beastSpan or 8, 0.1), 0, 1) or n / 100
	refs.hunger.Size = UDim2.fromScale(frac, 1)
	local lit = left ~= nil or n >= 100
	refs.hunger.BackgroundColor3 = lit and HUNGER_FULL or HUNGER
	if not refs.hungerGlow then
		refs.hungerGlow = create("UIStroke", { Name = "Hunger", Color = HUNGER_FULL, Thickness = 3, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = slots.Ability.frame })
	end
	refs.hungerGlow.Enabled = lit and left == nil
	if lit and left == nil then refs.hungerGlow.Transparency = 0.15 + 0.35 * (0.5 + 0.5 * math.sin(os.clock() * 5)) end
	ctx.hungerFull = lit and left == nil
end

function HudUI.StartAbilityCooldown()
	if (refs.abilityReady or 0) > os.clock() then return end
	refs.abilityReady = os.clock() + (refs.abilityTotal or 6)
end

-- the server's word on it: how long until the next (0: ready again)
function HudUI.AbilityCast(left: number)
	refs.abilityReady = os.clock() + left
end

-- the server turned the cast down: nothing is recharging
function HudUI.AbilityRefused()
	refs.abilityReady = 0
end

-- ===== weapon and set progress =====

local function buildBuildRow()
	refs.weapon = outlined(UIKit.text(hud, "", "small", {
		Name = "Weapon", Position = UDim2.new(0, SIDE, 1, -SIDE - 20), Size = UDim2.fromOffset(280, 20),
	}))
	-- quiet chips; a tap anywhere on them opens the build sheet
	refs.build = create("TextButton", {
		Name = "BuildRow", Text = "", BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, UIKit.TOUCH),
		Selectable = false, Parent = hud,
	}, { create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6), VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
	}) })
	refs.build.Activated:Connect(function() S.ui:ShowBuild() end)
end

local CHIPS = 4
local function drawBuild(build: { [string]: number })
	local list = {}
	for tag, n in build do table.insert(list, { tag = tag, n = n }) end
	table.sort(list, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.tag < b.tag end)
	local key = ""
	for _, e in list do key ..= e.tag .. e.n end
	if refs.buildKey == key then return end
	refs.buildKey = key
	UIKit.clear(refs.build)
	refs.build.Visible = #list > 0
	for i = 1, math.min(CHIPS, #list) do
		local e = list[i]
		local set = Upgrades.Sets[e.tag]
		local color = set and set.Color or COL.dim
		local nextAt = Upgrades.nextThreshold(e.n)
		local chip = UIKit.slab({ Name = "Chip", Size = UDim2.fromOffset(62, 32), LayoutOrder = i, SliceScale = 0.3, Parent = refs.build })
		UIKit.glyph(chip, IconFactory.TAG[e.tag] or "question", color, 16, UDim2.new(0, 9, 0.5, 0), Vector2.new(0, 0.5))
		UIKit.text(chip, nextAt and ("%d/%d"):format(e.n, nextAt) or "✓", "tag", {
			TextColor3 = nextAt and COL.text or color, Position = UDim2.fromOffset(30, 0), Size = UDim2.new(1, -27, 1, 0),
		})
	end
	if #list > CHIPS then
		outlined(UIKit.text(refs.build, "+" .. (#list - CHIPS), "tag", { Size = UDim2.fromOffset(28, 26), LayoutOrder = 99 }))
	end
end

-- ===== toasts =====

local MAX_TOASTS = 3
local TOAST_W = 280
local toastTop = 12 -- where they start over a menu
type ToastEntry = { frame: any, text: string, n: number }
local toasts: { ToastEntry } = {}
local toastOrder = 0

-- beside the fight, never in it: right under the map; on touch, where the
-- right side is buttons, left under the vitals. Over a menu, top left,
-- clear of the title and the close button.
local function placeToasts()
	local h = refs.toasts
	if not h then return end
	local align = Enum.HorizontalAlignment.Right
	if UISkin.MenuOpen() then
		h.AnchorPoint = Vector2.zero
		h.Position = UDim2.fromOffset(SIDE, toastTop)
		align = Enum.HorizontalAlignment.Left
	elseif ctx.state.inRun and isTouch() then
		h.AnchorPoint = Vector2.zero
		h.Position = UDim2.fromOffset(SIDE, (refs.leftEnd or 120) + 4)
		align = Enum.HorizontalAlignment.Left
	else
		-- in the castle Roblox's player list holds the top right corner
		local down = UIKit.topbar()
		local y = ctx.state.inRun and (refs.mapY or 48) + MAP_H + 12
			or isTouch() and math.max(16, down + 8) or UIKit.canvas().Y * 0.4
		h.AnchorPoint = Vector2.new(1, 0)
		h.Position = UDim2.new(1, -SIDE, 0, y)
	end
	refs.toastList.HorizontalAlignment = align
end

local function buildToasts()
	refs.toastList = UIKit.list(6)
	refs.toasts = create("Frame", { Name = "Toasts", BackgroundTransparency = 1, Size = UDim2.fromOffset(TOAST_W, 200), ZIndex = 60, Parent = S.gui }, { refs.toastList })
end

local function dropToast(e: ToastEntry)
	local at = table.find(toasts, e)
	if at then table.remove(toasts, at) end
	e.frame:Destroy()
end

function HudUI.Toast(text: string, rarity: string?, icon: string?, iconColor: Color3?)
	if not refs.toasts then return end
	-- the same notice again counts up instead of stacking
	local n = 1
	for _, e in toasts do
		if e.text == text then
			n = e.n + 1
			dropToast(e)
			break
		end
	end
	while #toasts >= MAX_TOASTS do dropToast(toasts[1]) end
	placeToasts()
	toastOrder += 1
	local color = rarity and Util.rarityColor(rarity) or COL.accent
	local t = UIKit.slab({
		ImageTransparency = 1, Size = UDim2.fromOffset(TOAST_W, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = toastOrder,
	}, { create("UIPadding", { PaddingLeft = UDim.new(0, 18), PaddingRight = UDim.new(0, 14), PaddingTop = UDim.new(0, 11), PaddingBottom = UDim.new(0, 11) }) })
	create("Frame", { Name = "Line", BackgroundColor3 = color, BorderSizePixel = 0, Position = UDim2.fromOffset(-9, 0), Size = UDim2.new(0, 3, 1, 0), Parent = t })
	local x = 0
	if icon then
		UIKit.glyph(t, icon, iconColor or color, 20)
		x = 28
	end
	local label = UIKit.text(t, n > 1 and ("%s  ×%d"):format(text, n) or text, "small", {
		TextColor3 = COL.text, RichText = true, TextWrapped = true, AutomaticSize = Enum.AutomaticSize.Y,
		Position = UDim2.fromOffset(x, 0), Size = UDim2.new(1, -x, 0, icon and 20 or 0), TextTransparency = 1,
	})
	t.Parent = refs.toasts
	local entry: ToastEntry = { frame = t, text = text, n = n }
	table.insert(toasts, entry)
	TweenService:Create(t, TweenInfo.new(0.12), { ImageTransparency = 0 }):Play()
	TweenService:Create(label, TweenInfo.new(0.12), { TextTransparency = 0 }):Play()
	task.delay(#text > 60 and 4 or 2.5, function()
		if not t.Parent then return end
		local info = TweenInfo.new(0.2)
		TweenService:Create(t, info, { ImageTransparency = 1 }):Play()
		TweenService:Create(label, info, { TextTransparency = 1 }):Play()
		for _, d in t:GetDescendants() do
			if d:IsA("Frame") then TweenService:Create(d, info, { BackgroundTransparency = 1 }):Play() end
			if d:IsA("UIStroke") then TweenService:Create(d, info, { Transparency = 1 }):Play() end
		end
		task.wait(info.Time)
		if t.Parent then dropToast(entry) end
	end)
end

-- a card is holding the top centre: notices over a menu start below it
function HudUI.SetToastTop(y: number)
	toastTop = y
	placeToasts()
end

-- notices wait while a boon is chosen, so they never cover the cards
function HudUI.HideToasts(hide: boolean)
	if refs.toasts then refs.toasts.Visible = not hide end
end

-- ===== placing it all =====

function HudUI.Place()
	if not refs.toasts then return end
	local down = UIKit.topbar()
	local touch = isTouch()
	local y = math.max(12, down + 4)
	refs.vitals.Position = UDim2.fromOffset(SIDE, y)
	y += VITALS_H + 10 + (refs.hunger.Parent.Visible and 14 or 0)
	local rows = hud:FindFirstChild("PartyRows")
	if rows then rows.Position = UDim2.fromOffset(SIDE, y) end
	if partyRowsH > 0 then y += partyRowsH + 8 end
	refs.quests.Position = UDim2.fromOffset(SIDE, y)
	-- the thumbstick owns the bottom left on touch: the chips come up here
	refs.build.Position = touch and UDim2.fromOffset(SIDE, y - 8) or UDim2.new(0, SIDE, 1, -SIDE - 20 - UIKit.TOUCH)
	if touch then y += 34 end
	refs.leftEnd = y
	refs.weapon.Visible = not touch
	drawQuests()

	refs.strip.Position = UDim2.new(1, -SIDE, 0, 10)
	refs.mapY = 46
	refs.map.Position = mapBig and UDim2.new(0.5, 0, 0, 80) or UDim2.new(1, -SIDE, 0, refs.mapY)
	-- the menu and the weapon bag stand left of the map, above the touch buttons
	local x = -SIDE - MAP_W - 8
	refs.menuBtn.Position = UDim2.new(1, x - UIKit.TOUCH, 0, refs.mapY)
	refs.menu.Position = UDim2.new(1, x - (touch and UIKit.TOUCH + 8 or 0), 0, refs.mapY + (touch and 0 or UIKit.TOUCH + 6))
	local bag = hud:FindFirstChild("WeaponBag")
	if bag then
		bag.Position = UDim2.new(1, x - UIKit.TOUCH, 0, refs.mapY + UIKit.TOUCH + 8)
	end
	local signals = hud:FindFirstChild("Signals")
	if signals then
		signals.Position = UDim2.new(1, x - UIKit.TOUCH * 2 - 8, 0, refs.mapY + UIKit.TOUCH + 8)
	end

	for name, s in slots do
		if name == "Ability" or name == "Roll" then s.frame.Visible = not touch end
	end
	placeToasts()
end

-- `h` px of party rows sit under the vitals: what is below moves down
function HudUI.SetPartyRows(h: number)
	partyRowsH = h
	HudUI.Place()
end

-- key labels follow the player's device
function HudUI.RefreshControlHints()
	local n = ctx.controlNames and ctx.controlNames() or { Attack = "LMB", Ability = "Q", Dodge = "Shift" }
	slots.Ability.key.Text = n.Ability
	slots.Roll.key.Text = n.Dodge
	for slot, e in refs.extra or {} do e.slot.key.Text = n["Ability" .. slot] or "" end
	HudUI.Place()
end

function HudUI.Frame(): Frame
	return hud
end

function HudUI.Show(on: boolean)
	hud.Visible = on
	if not on then
		closeMenu()
		if mapBig then setMapBig(false) end
	end
end

function HudUI.ClearMap()
	lastMap = nil
	drawMap()
end

-- ===== what the server says =====

function HudUI.Update(d: any)
	refs.level.Text = tostring(d.level)
	local hp = d.maxHealth > 0 and d.health / d.maxHealth or 0
	refs.hp.Size = UDim2.fromScale(math.clamp(hp, 0, 1), 1)
	refs.hpText.Text = ("%d / %d"):format(d.health, d.maxHealth)
	local mp = (d.maxMana and d.maxMana > 0) and d.mana / d.maxMana or 0
	refs.mp.Size = UDim2.fromScale(math.clamp(mp, 0, 1), 1)
	local xp = d.xpToNext > 0 and d.xp / d.xpToNext or 0
	refs.xp.Size = UDim2.fromScale(math.clamp(xp, 0, 1), 1)

	local final = GameConfig.FinalFloor
	refs.floorText.Text = d.rush or d.floor > final and ("Floor %d"):format(d.floor) or ("Floor %d/%d"):format(d.floor, final)
	refs.floorText.TextColor3 = d.dark and COL.echo or COL.text
	refs.darkMark.Visible = d.dark == true
	refs.goldText.Text = Util.abbreviate(d.gold)
	local foes = d.enemiesRemaining or 0
	refs.foesText.Text = tostring(foes)
	refs.foesText.Visible = foes > 0
	refs.foesIcon.Visible = foes > 0
	ctx.enemiesRemaining = foes
	ctx.floor = d.floor
	-- the server sends this five times a second; the title changes once a floor
	if refs.titleFloor ~= d.floor or refs.titleSeed ~= d.seed then
		refs.titleFloor, refs.titleSeed = d.floor, d.seed
		refs.mapTitle.Text = ('Floor %d  ·  %s   <font color="#%s">Seed %s</font>'):format(d.floor,
			(d.rule and Contests.ById[d.rule] and Contests.ById[d.rule].Name .. "  ·  " or "") .. Theme.biomeFor(d.floor).Name, COL.dim:ToHex(), tostring(d.seed))
	end

	refs.weapon.Text = d.weaponName or ""
	refs.weapon.TextColor3 = Util.rarityColor(d.weaponRarity or "Common")
	if d.build then drawBuild(d.build) end

	setGlyph(slots.Ability, ABILITY_GLYPH[d.abilityName or ""] or "rune")
	refs.abilityTotal = d.abilityCooldown or 6
	ctx.extraKnown = {}
	local touch = isTouch()
	for slot, e in refs.extra do
		local known = nil
		for _, a in d.extraAbilities or {} do
			if a.slot == slot then known = a end
		end
		e.known = known ~= nil
		-- on touch the Skill 2 / Skill 3 buttons show these instead
		e.slot.frame.Visible = e.known and not touch
		if known then setGlyph(e.slot, known.glyph or ABILITY_GLYPH[known.name] or "rune") end
		ctx.extraKnown[slot] = e.known
	end
	ctx.potions = d.potions or {}
end

-- a learned skill was cast: its cooldown, from the server
function HudUI.SkillCast(slot: number, cooldown: number)
	local e = refs.extra[slot]
	if not e then return end
	e.total = cooldown
	e.nextReady = os.clock() + cooldown
end

-- an aura took `secs` off the skills still cooling down
function HudUI.ShaveCooldowns(secs: number)
	if refs.abilityReady then refs.abilityReady -= secs end
	for _, e in refs.extra or {} do e.nextReady -= secs end
end

local menuWasOpen = false
local function step()
	local now = os.clock()
	if UIKit.anyOpen() ~= menuWasOpen then
		menuWasOpen = not menuWasOpen
		placeToasts()
	end
	if not hud.Visible then return end
	local cursor = refs.mapCursor
	local root = cursor and player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root then
		-- the map is drawn with -Z up, like looking down on the floor
		local look = root.CFrame.LookVector
		local turn = math.round(math.deg(math.atan2(look.X, -look.Z)))
		if turn ~= refs.mapTurn then
			refs.mapTurn = turn
			cursor.Rotation = turn
		end
	end
	drawHunger()
	if isTouch() then return end -- the slots are hidden: its own buttons show these
	showCooldown(slots.Roll, (ctx.dodgeReadyAt or 0) - now, ctx.dodgeCooldown or GameConfig.RollCooldown)
	showCooldown(slots.Ability, (refs.abilityReady or 0) - now, refs.abilityTotal or 6)
	for _, e in refs.extra do
		if e.known then showCooldown(e.slot, e.nextReady - now, e.total) end
	end
end

function HudUI.Init(shared: any)
	S = shared
	ctx = S.ctx
	hud = create("Frame", { Name = "HUD", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Visible = false, Parent = S.gui })
	buildVitals()
	buildStrip()
	buildMap()
	buildMenu()
	refs.quests = create("TextButton", { Name = "Quests", Text = "", BackgroundTransparency = 1, Selectable = false, Visible = false, Parent = hud })
	refs.quests.Activated:Connect(function()
		questsOpen = not questsOpen
		drawQuests()
	end)
	buildSlots()
	buildBuildRow()
	buildToasts()

	ctx.startAbilityCooldown = HudUI.StartAbilityCooldown
	ctx.slotRemaining = function(slot: number)
		local e = refs.extra[slot]
		if not e then return 0, 1 end
		return e.nextReady - os.clock(), e.total
	end
	ctx.abilityRemaining = function()
		return (refs.abilityReady or 0) - os.clock(), refs.abilityTotal or 6
	end

	HudUI.AddRunMenu(10, "Build", "scroll", "Build", "B", function() S.ui:ShowBuild() end)
	HudUI.AddRunMenu(30, "Quests", "star", "Quests", nil, function() S.ui:ShowQuests() end)
	HudUI.AddRunMenu(50, "Settings", "cog", "Settings", nil, function() S.ui:ShowSettings() end)

	setMapBig(false)
	UIKit.onResize("hud", HudUI.Place)
	-- the party's rows and the weapon bag move in after this
	hud.ChildAdded:Connect(function(c)
		if c.Name == "PartyRows" or c.Name == "WeaponBag" or c.Name == "Signals" then task.defer(HudUI.Place) end
	end)
	RunService.RenderStepped:Connect(step)
end

return HudUI
