-- RunUI: the screens a run stops for.
--   UpgradeOverlay  a level's boon: icon, name, one line, how far its set is
--   ShopOverlay     the merchant's stock
--   BuildOverlay    every set, what is held of it and what it gives
--   RunEnd          the summary, for a death, a victory or a prestige
--   DawnOverlay     the last door: claim the victory, go on, or prestige

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Net = require(ReplicatedStorage.Shared.Net)
local Lessons = require(ReplicatedStorage.Shared.Lessons)
local Classes = require(ReplicatedStorage.Shared.Classes)
local Daily = require(ReplicatedStorage.Shared.Daily)
local Contests = require(ReplicatedStorage.Shared.Contests)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Prestige = require(ReplicatedStorage.Shared.Prestige)
local Theme = require(ReplicatedStorage.Shared.Theme)
local Upgrades = require(ReplicatedStorage.Shared.Upgrades)
local Bonds = require(ReplicatedStorage.Shared.Bonds)
local Util = require(ReplicatedStorage.Shared.Util)
local Weapons = require(ReplicatedStorage.Shared.Weapons)
local IconFactory = require(script.Parent.IconFactory)
local HudUI = require(script.Parent.HudUI)
local PrestigeUI = require(script.Parent.PrestigeUI)
local UIKit = require(script.Parent.UIKit)

local RunUI = {}
local player = Players.LocalPlayer
local COL = Theme.UI
local create = UIKit.create
local CENTER = Enum.TextXAlignment.Center

local S: any -- shared with the other screens, see UIController
local ctx: any
local boons: any, shop: any, sheet: any, ending: any, dawn: any, respawn: any
local refs: { [string]: any } = {}

local function boonIcon(id: string, tag: string?): string
	local def = Upgrades[id]
	return (type(def) == "table" and def.Icon) or IconFactory.TAG[tag or ""] or "question"
end

-- a set's four pieces as small dots: held ones lit, `this` one ringed
local function pips(parent: Instance, tag: string, this: string?, color: Color3, pos: UDim2, anchor: Vector2?)
	local members = Upgrades.SET_MEMBERS[tag] or {}
	local held = S.boons or {}
	local row = create("Frame", {
		Name = "Pips", BackgroundTransparency = 1, AnchorPoint = anchor or Vector2.zero, Position = pos, Size = UDim2.fromOffset(#members * 18 - 6, 12),
	}, { UIKit.list(6, true) })
	for i, id in members do
		local have = (held[id] or 0) > 0
		create("Frame", {
			BackgroundColor3 = have and color or COL.bg, BorderSizePixel = 0, Size = UDim2.fromOffset(12, 12), LayoutOrder = i, Parent = row,
		}, { UIKit.corner(6), create("UIStroke", { Color = id == this and COL.text or color, Thickness = id == this and 2 or 1, Transparency = (have or id == this) and 0 or 0.6 }) })
	end
	row.Parent = parent
end

-- ===== the boon pick =====

local choices: { any } = {}
local rerolls = 0
local armedAt = 0 -- a pick can't land in the first moment: you were just swinging

local function choose(c: any)
	if not boons.isOpen or os.clock() < armedAt then return end
	Net:Get(Net.Names.SelectUpgrade):FireServer(c.id)
	RunUI.CloseBoons()
end
local function reroll()
	if boons.isOpen and rerolls > 0 then Net:Get(Net.Names.RerollUpgrade):FireServer() end
end

function RunUI.CloseBoons()
	boons:close()
	HudUI.HideToasts(false)
	ctx.state.choosingUpgrade = false
end

local function boonCard(i: number, c: any, small: boolean): any
	local set = Upgrades.Sets[c.tag or ""]
	local color = set and set.Color or c.bond and Bonds.COLOR or COL.gold
	local rarity = Util.rarityColor(c.rarity)
	local card = UIKit.card(refs.boonRow, { Name = "Boon_" .. i, LayoutOrder = i, Size = UDim2.new(1 / #choices, -12, 1, 0) }, true)
	local size = small and 52 or 92
	IconFactory.make(boonIcon(c.id, c.tag), {
		size = size, color = color, rarity = c.rarity, parent = card, zIndex = 1, position = UDim2.new(0.5, 0, 0, 18), anchor = Vector2.new(0.5, 0),
	})
	local y = 18 + size + 8
	UIKit.text(card, c.name, "title", {
		TextSize = (small or #choices > 4) and 26 or 36, TextXAlignment = CENTER, TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Center,
		Position = UDim2.fromOffset(8, y), Size = UDim2.new(1, -16, 0, 44),
	})
	UIKit.text(card, c.rarity, "tag", { TextColor3 = rarity, TextXAlignment = CENTER, Position = UDim2.fromOffset(8, y + 44), Size = UDim2.new(1, -16, 0, 18) })
	UIKit.text(card, c.description or "", "body", {
		TextSize = small and 16 or 20,
		TextXAlignment = CENTER, TextWrapped = true, Position = UDim2.fromOffset(12, y + 70), Size = UDim2.new(1, -24, 1, -(y + 70) - (set and 74 or c.bond and 50 or 12)),
	})
	if set and c.tag then
		local after = (c.tagCount or 0) + 1
		local total = #(Upgrades.SET_MEMBERS[c.tag] or {})
		local done = c.nextSet ~= nil and after == c.nextSet
		pips(card, c.tag, c.id, color, UDim2.new(0.5, 0, 1, -66), Vector2.new(0.5, 0))
		UIKit.text(card, done and ("Completes %s: %s"):format(set.Name, set.Description) or ("%s set  %d of %d"):format(c.tag, after, total), "small", {
			TextColor3 = color, TextXAlignment = CENTER, TextWrapped = true, Position = UDim2.new(0, 8, 1, -46), Size = UDim2.new(1, -16, 0, 40),
		})
	end
	if c.bond then
		UIKit.text(card, ("A bond with %s"):format(c.bond), "small", {
			TextColor3 = color, TextXAlignment = CENTER, TextWrapped = true, Position = UDim2.new(0, 8, 1, -46), Size = UDim2.new(1, -16, 0, 40),
		})
	end
	-- the lip is the rarity's colour, and lights up under the cursor
	local function lift(on: boolean) UIKit.mark(card, on and COL.gold or rarity:Lerp(UIKit.STONE, 0.45)) end
	lift(false)
	card.MouseEnter:Connect(function() lift(true) end)
	card.MouseLeave:Connect(function() lift(false) end)
	card.SelectionGained:Connect(function() lift(true) end)
	card.SelectionLost:Connect(function() lift(false) end)
	card.Activated:Connect(function() choose(c) end)
	return card
end

local function drawBoons()
	UIKit.clear(refs.boonRow)
	local first
	for i, c in choices do
		local card = boonCard(i, c, boons.small)
		first = first or card
	end
	boons.first = function() return first end
	if UIKit.gamepad() and boons.isOpen and first then game:GetService("GuiService").SelectedObject = first end
end

-- `word`: a line of explanation for a new player's first pick
function RunUI.ShowBoons(d: any, word: string?)
	ctx.state.choosingUpgrade = true
	choices = d.choices or d
	rerolls = d.rerolls or 0
	-- nothing left to roll for once every boon is taken
	local fillers = #choices > 0
	for _, c in choices do
		if not (Upgrades[c.id] and Upgrades[c.id].Filler) then fillers = false end
	end
	if fillers then rerolls = 0 end
	refs.reroll.Visible = not fillers
	UIKit.setButton(refs.reroll, { text = rerolls > 0 and ("Reroll  ·  %d left"):format(rerolls) or "No rerolls left", on = rerolls > 0 })
	boons.title.Text = d.level and ('Level %d  <font size="16" face="BuilderSans" color="#%s">Pick a boon</font>'):format(d.level, COL.dim:ToHex()) or "Pick a boon"
	refs.boonHint.Text = word or (not UIKit.touch() and not UIKit.gamepad()) and ("Keys 1 to %d pick, R rerolls"):format(#choices) or ""
	-- the other screens of a run give way to this one
	shop:close()
	sheet:close()
	HudUI.HideToasts(true)
	armedAt = os.clock() + 0.45
	boons:open()
	drawBoons()
end

-- ===== the merchant =====

local KIND = { boon = "Boon", weapon = "Weapon", potion = "Potion", heal = "Service" }

local function shopCard(i: number, item: any, gold: number)
	local sold = item.sold == true
	local rarity = Util.rarityColor(item.rarity)
	local set = Upgrades.Sets[item.tag or ""]
	local card = UIKit.card(refs.stock, { Name = "Item_" .. tostring(item.slot), LayoutOrder = i, BackgroundTransparency = sold and 0.6 or 0 })
	local glyph, color = "question", rarity
	if item.kind == "boon" then
		glyph, color = boonIcon(item.id or "", item.tag), set and set.Color or rarity
	elseif item.kind == "weapon" then
		local w = Weapons[item.id or ""]
		glyph = IconFactory.forItem({ kind = "weapon", family = w and Weapons.familyOf(item.id), weaponType = w and w.Type })
	else
		glyph = IconFactory.forItem(item)
		color = item.kind == "heal" and COL.bad or Color3.fromRGB(120, 200, 230)
	end
	IconFactory.make(glyph, { size = 48, color = color, rarity = item.rarity or "Common", zIndex = 1, dim = sold, position = UDim2.fromOffset(12, 12), parent = card })
	UIKit.text(card, item.name or "?", "head", { TextSize = 16, TextColor3 = sold and COL.dim or COL.text, Position = UDim2.fromOffset(70, 14), Size = UDim2.new(1, -80, 0, 22) })
	UIKit.text(card, ("%s %s"):format(item.rarity or "", (KIND[item.kind] or ""):lower()), "small", {
		TextColor3 = sold and COL.dim or rarity, Position = UDim2.fromOffset(70, 36), Size = UDim2.new(1, -80, 0, 20),
	})
	local y = 70
	if item.kind == "weapon" and not sold and Weapons[item.id or ""] then
		-- against the weapon in hand
		local held = player.Character and player.Character:GetAttribute("WeaponId")
		local dps = math.floor(Weapons.dps(item.id) + 0.5)
		local diff = held and dps - math.floor(Weapons.dps(held) + 0.5) or 0
		UIKit.text(card, ('%d DPS  <font color="#%s">%s</font>'):format(dps, (diff >= 0 and COL.good or COL.bad):ToHex(), diff ~= 0 and ("%+d"):format(diff) or ""), "strong", {
			RichText = true, Position = UDim2.fromOffset(12, y), Size = UDim2.new(1, -24, 0, 20),
		})
		y += 22
	end
	UIKit.text(card, item.description or "", "small", {
		TextColor3 = sold and COL.dim or COL.text, TextWrapped = true, TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.fromOffset(12, y), Size = UDim2.new(1, -24, 1, -y - (set and 92 or 68)),
	})
	if set and item.tag then
		pips(card, item.tag, item.id, set.Color, UDim2.new(0, 12, 1, -80))
		UIKit.text(card, item.tag .. " set", "small", { TextColor3 = set.Color, Position = UDim2.new(0, 90, 1, -84), Size = UDim2.new(1, -100, 0, 20) })
	end
	local text, can = "Sold", false
	if not sold then text, can = UIKit.price("Buy", item.cost, gold, "gold") end
	local b = UIKit.button(card, text, "quiet", UDim2.new(1, -24, 0, UIKit.TOUCH), UDim2.new(0, 12, 1, -UIKit.TOUCH - 10), function()
		Net:Get(Net.Names.BuyShopItem):FireServer(item.slot)
	end)
	b.Name = "Buy_" .. tostring(item.slot)
	UIKit.setButton(b, { on = can, color = COL.gold })
end

function RunUI.ShowShop(d: any)
	local gold = d.gold or 0
	shop:money("Gold", "● " .. Util.abbreviate(gold), COL.gold)
	shop:open()
	shop:redraw(function()
		UIKit.clear(refs.stock)
		for i, item in d.items or {} do shopCard(i, item, gold) end
		if #(d.items or {}) == 0 then UIKit.empty(refs.stock, "The merchant has nothing left for this floor.") end
	end)
	if d.rerollCost then
		local text, can = UIKit.price("New stock", d.rerollCost, gold, "gold")
		UIKit.setButton(refs.restock, { text = text, on = can })
	end
end

-- ===== the build sheet =====

local function explain(id: string)
	local def = Upgrades[id]
	local got = ((S.boons or {})[id] or 0) > 0
	refs.sheetLine.Text = ("<b>%s</b>%s  %s"):format(def.Name, got and "" or " (not taken)", def.Description)
end

local function sheetCard(order: number, title: string, text: string, color: Color3, lit: boolean, ids: { string })
	local held = S.boons or {}
	local card = UIKit.card(refs.sheetList, { LayoutOrder = order })
	UIKit.text(card, title, "head", { TextSize = 16, RichText = true, Position = UDim2.fromOffset(14, 8), Size = UDim2.new(1, -28, 0, 22) })
	UIKit.text(card, text, "small", {
		TextColor3 = lit and color or COL.dim, TextWrapped = true, TextTruncate = Enum.TextTruncate.AtEnd, Position = UDim2.fromOffset(14, 31), Size = UDim2.new(1, -28, 0, 36),
	})
	local row = create("Frame", { BackgroundTransparency = 1, Position = UDim2.new(0, 14, 1, -58), Size = UDim2.new(1, -28, 0, UIKit.TOUCH) }, { UIKit.list(10, true) })
	for i, id in ids do
		local got = (held[id] or 0) > 0
		-- pieces not held yet show their real icon, greyed, so a build can be planned
		local b = create("TextButton", { Name = "Piece_" .. id, Text = "", BackgroundTransparency = 1, Size = UDim2.fromOffset(UIKit.TOUCH, UIKit.TOUCH), LayoutOrder = i, Parent = row })
		IconFactory.make(boonIcon(id), { size = UIKit.TOUCH, color = color, rarity = Upgrades[id].Rarity, dim = not got, parent = b, zIndex = 1 })
		b.MouseEnter:Connect(function() explain(id) end)
		b.SelectionGained:Connect(function() explain(id) end)
		b.Activated:Connect(function() explain(id) end)
	end
	row.Parent = card
	UIKit.mark(card, lit and color or nil)
end

local function drawSheet()
	local held = S.boons or {}
	local counts = Upgrades.tagCounts(held)
	local tags = {}
	for tag in Upgrades.Sets do table.insert(tags, tag) end
	-- the sets you have begun come first
	table.sort(tags, function(a, b)
		local na, nb = counts[a] or 0, counts[b] or 0
		if na ~= nb then return na > nb end
		return a < b
	end)
	local taken, done = 0, 0
	for id, n in held do
		if Upgrades[id] and n > 0 then taken += 1 end
	end
	sheet:redraw(function()
		UIKit.clear(refs.sheetList)
		for i, tag in tags do
			local set = Upgrades.Sets[tag]
			local members = Upgrades.SET_MEMBERS[tag] or {}
			local n = counts[tag] or 0
			local full = n >= #members
			if full then done += 1 end
			sheetCard(i, ('%s  <font color="#%s">%d / %d</font>'):format(tag, set.Color:ToHex(), n, #members),
				("%s: %s"):format(set.Name, set.Description), set.Color, full, members)
		end
		-- the legendaries: one of a kind, in no set
		local legends = {}
		for id, n in held do
			local def = Upgrades[id]
			if n > 0 and type(def) == "table" and def.Rarity == "Legendary" and not Upgrades.tagOf(id) then table.insert(legends, id) end
		end
		table.sort(legends)
		if #legends > 0 then
			sheetCard(0, "Legendary", "One of a kind, in no set.", Util.rarityColor("Legendary"), true, legends)
		end
		local bond = Bonds.held(held)
		-- what was promised to strangers, and what they did in return
		for i, c in S.carried or {} do sheetCard(-1 - i, c.name, c.text, c.color or COL.echo, true, {}) end
		if bond then sheetCard(-1, "Bond", "Ties you to a friend for this run.", Bonds.COLOR, true, { bond }) end
	end)
	refs.sheetLine.Text = taken == 0 and ("No boons yet: one is offered every %d levels."):format(GameConfig.LevelsPerBoon)
		or ("%d boon%s, %d full set%s. A boon is offered every %d levels. Tap a piece to read it."):format(
			taken, taken == 1 and "" or "s", done, done == 1 and "" or "s", GameConfig.LevelsPerBoon)
end

function RunUI.ToggleBuild()
	if sheet.isOpen then
		sheet:close()
	elseif not boons.isOpen and not ending.isOpen then
		sheet:open()
		drawSheet()
	end
end

function RunUI.ShowBuild()
	if not sheet.isOpen then RunUI.ToggleBuild() else drawSheet() end
end

-- the boons held changed while the sheet is open
local lastKey = ""
function RunUI.BoonsChanged()
	local parts = {}
	for id, n in S.boons or {} do table.insert(parts, tostring(id) .. n) end
	table.sort(parts)
	local key = table.concat(parts, ",")
	if key == lastKey then return end
	lastKey = key
	if sheet.isOpen then drawSheet() end
end

-- ===== the end of a run =====

local LESSON = 116 -- the height the lesson takes, when there is one
local TILES = { { "floor", "Floor", COL.text }, { "level", "Level", COL.text }, { "gold", "Gold", COL.gold }, { "echoes", "Echoes kept", COL.echo } }

function RunUI.IsEnding(): boolean
	return ending.isOpen
end

function RunUI.CloseEnding()
	ending:close(true)
end

function RunUI.ShowEnding(d: any)
	-- a run can end mid level-up: drop the unanswered choice, at once, so it
	-- doesn't show behind the summary
	RunUI.CloseBoons()
	boons.overlay.Visible = false
	RunUI.CloseDawn()
	PrestigeUI.Close()
	shop:close()
	sheet:close()
	local class = d.classId and Classes[d.classId]
	local name = class and class.Name or "Hero"
	local rank = d.reason == "prestige" and (d.prestige or 0) or nil
	local title, color, sub
	if rank then
		title, color = "Prestige " .. rank, COL.gold
		sub = ("%s gives up this descent and rises for good.%s"):format(name, d.won and " The Nightmare is slain." or "")
	elseif d.reason == "victory" then
		title, color, sub = "Victory", COL.good, name .. " walks out into the light."
	elseif d.reason == "abandoned" then
		title, color = "Run given up", COL.gold
		sub = name .. " turns back." .. (d.won and " The victory still counts." or "")
	elseif d.won then
		title, color = "Fallen beyond the Dusk", COL.good
		sub = name .. (d.killedBy and ", slain by " .. Util.foe(d.killedBy) or "") .. ". The victory still counts."
	else
		title, color = "You fell", COL.bad
		sub = name .. (d.killedBy and ", slain by " .. Util.foe(d.killedBy) or "")
	end
	ending.title.Text = title
	ending.title.TextColor3 = color
	refs.endOut.Text = "To " .. (d.home or "the castle"):gsub("^The ", "the ")
	refs.endSub.Text = sub
	refs.endRecord.Text = d.newBest and ("New record: deeper than floor %d."):format(d.prevBest or 0) or ""
	refs.tile_floor.Text = tostring(d.floor or 0)
	refs.tile_level.Text = tostring(d.level or 1)
	refs.tile_gold.Text = Util.abbreviate(d.gold or 0)
	refs.tile_echoes.Text = Util.abbreviate(d.echoes or 0)

	local notes = {}
	if d.shadeFloor then table.insert(notes, ("Your shade now waits on floor %d. Beat it to win back gold and gear."):format(d.shadeFloor)) end
	local secs = d.seconds or 0
	table.insert(notes, ("%d slain in %s."):format(d.kills or 0,
		secs >= 3600 and ("%dh %02dm"):format(secs // 3600, secs % 3600 // 60) or ("%dm %02ds"):format(secs // 60, secs % 60)))
	if rank then
		local marks = PrestigeUI.marksLine(d.classId)
		if marks ~= "" then table.insert(notes, marks .. ".") end
		if rank < Prestige.MAX then table.insert(notes, ("The next rank asks for floor %d."):format(Prestige.floorFor(rank + 1))) end
	end
	if (d.gearFound or 0) > 0 then table.insert(notes, ("%d gear found and kept."):format(d.gearFound)) end
	local c = d.contest
	if c and c.kind == "rush" then
		refs.endRecord.Text = c.best and "Your best this week." or ""
		if d.reason == "rush" then
			ending.title.Text, ending.title.TextColor3 = "Every boss is down", COL.good
			refs.endSub.Text = name .. " walks out over all of them."
		end
		table.insert(notes, ("Boss Rush: %d of %d in %s of fighting."):format(c.bosses, c.of, Contests.clock(c.time)))
	elseif c then
		local rule = Contests.ById[c.rule or ""]
		table.insert(notes, ("Weekly Descent%s.%s"):format(rule and ", " .. rule.Name or "", c.best and " Your deepest this week." or ""))
		if c.first then table.insert(notes, ("First of the week: ×%d Echoes."):format(Contests.ECHO_MULT)) end
	end
	if d.dailyRanked then table.insert(notes, ("Daily bonus: ×%d Echoes."):format(Daily.ECHO_MULT)) end
	table.insert(notes, d.daily and "Daily Descent." or c and "" or ("Seed %s."):format(tostring(d.seed)))
	refs.endNote.Text = table.concat(notes, "  ")

	local ids = {}
	for id, n in d.boons or {} do
		if type(Upgrades[id]) == "table" and n > 0 then table.insert(ids, id) end
	end
	table.sort(ids, function(a, b)
		local ra, rb = Upgrades.rarityRank(Upgrades[a].Rarity), Upgrades.rarityRank(Upgrades[b].Rarity)
		if ra ~= rb then return ra > rb end
		return Upgrades[a].Name < Upgrades[b].Name
	end)
	local dodge = d.reason == "death" and Lessons.dodge(d.killedById, d.killedBy) or nil
	local lesson = dodge ~= nil or d.nextStep ~= nil
	refs.endLesson.Visible = lesson
	refs.endDodge.Text = dodge or ""
	refs.endNext.Text = d.nextStep or ""
	refs.endNext.Position = UDim2.fromOffset(20, dodge and 54 or 32)
	local down = lesson and LESSON or 0
	refs.endNote.Position = UDim2.fromOffset(0, 134 + down)
	refs.endBoons.Position, refs.endBoons.Size = UDim2.fromOffset(0, 178 + down), UDim2.new(1, 0, 1, -178 - 64 - down)

	UIKit.clear(refs.endBoons)
	for i, id in ids do
		local def = Upgrades[id]
		local set = Upgrades.Sets[Upgrades.tagOf(id) or ""]
		local cell = create("Frame", { BackgroundTransparency = 1, LayoutOrder = i, Parent = refs.endBoons })
		IconFactory.make(def.Icon or "question", { size = 40, color = set and set.Color or COL.gold, rarity = def.Rarity, parent = cell, zIndex = 1 })
	end
	-- beside the grid, not in it: a grid would squeeze the line into one cell
	if refs.endNone then refs.endNone:Destroy() refs.endNone = nil end
	if #ids == 0 then
		refs.endNone = UIKit.empty(refs.endBoons.Parent, "No boons taken this run.")
		refs.endNone.Position, refs.endNone.Size = refs.endBoons.Position, refs.endBoons.Size
	end
	ending:open()
end

-- ===== the dawn, and the way back after a death =====

function RunUI.CloseDawn()
	if dawn then
		dawn:destroy()
		dawn = nil
	end
end

-- a question with one paragraph and buttons under it
local function ask(name: string, title: string, text: string, w: number, h: number): any
	local win = UIKit.window({ parent = S.gui, name = name, title = title, w = w, h = h, z = 34, stay = true })
	UIKit.text(win.body, text, "body", { TextWrapped = true, Size = UDim2.new(1, 0, 1, -64) })
	return win
end

function RunUI.ShowDawn(d: any)
	RunUI.CloseDawn()
	local prestige = d and d.prestige
	dawn = ask("DawnOverlay", "Dawn", "The Nightmare is slain and the last door stands open. Step into the light and claim your victory, or go on below, where the dark only deepens.", 620, prestige and 320 or 260)
	dawn.title.TextColor3 = COL.gold
	local up = prestige and 60 or 0
	local function answer(choice: string)
		Net:Get(Net.Names.DawnChoice):FireServer(choice)
	end
	local win = UIKit.button(dawn.body, "Claim victory", "primary", UDim2.new(0.5, -6, 0, 52), UDim2.new(0, 0, 1, -52 - up), function()
		answer("victory")
		RunUI.CloseDawn()
	end)
	dawn.first = function() return win end
	UIKit.button(dawn.body, "Descend beyond", "quiet", UDim2.new(0.5, -6, 0, 52), UDim2.new(0.5, 6, 1, -52 - up), function()
		answer("endless")
		RunUI.CloseDawn()
	end).Name = "Beyond"
	-- the panel stays: only the run's end takes it away
	PrestigeUI.slot(dawn.body, prestige, UDim2.new(0, 0, 1, -UIKit.TOUCH), UDim2.new(1, 0, 0, UIKit.TOUCH), answer)
	dawn:open()
end

function RunUI.ShowRespawn()
	if respawn then respawn:destroy() end
	respawn = ask("RespawnOverlay", "You fell", "Back to the castle to regroup.", 440, 210)
	UIKit.button(respawn.body, "To the castle", "primary", UDim2.new(0.6, 0, 0, 52), UDim2.new(0.2, 0, 1, -52), function()
		Net:Get(Net.Names.RespawnChoice):FireServer("castle")
		respawn:destroy()
		respawn = nil
	end)
	respawn:open()
end

-- a new floor: nothing from the last one stays up
function RunUI.NewFloor()
	RunUI.CloseEnding()
	shop:close()
end

-- ===== building =====

function RunUI.Init(shared: any)
	S = shared
	ctx = S.ctx

	boons = UIKit.window({ parent = S.gui, name = "UpgradeOverlay", title = "Pick a boon", w = 980, h = 540, z = 33, stay = true })
	boons.title.RichText = true
	refs.boonRow = create("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(6, 2), Size = UDim2.new(1, 0, 1, -64), Parent = boons.body }, { UIKit.list(12, true) })
	refs.reroll = UIKit.button(boons.body, "Reroll", "quiet", UDim2.fromOffset(220, UIKit.TOUCH), UDim2.new(0, 6, 1, -UIKit.TOUCH), reroll)
	refs.reroll.Name = "Reroll"
	refs.boonHint = UIKit.text(boons.body, "", "small", { Position = UDim2.new(0, 242, 1, -UIKit.TOUCH), Size = UDim2.new(1, -242, 0, UIKit.TOUCH) })
	boons.onLayout = function()
		if boons.isOpen then drawBoons() end
	end
	UserInputService.InputBegan:Connect(function(input, processed)
		if processed or not boons.isOpen then return end
		local n = input.KeyCode.Value - Enum.KeyCode.One.Value + 1
		if n >= 1 and n <= 9 and choices[n] then choose(choices[n]) end
		if input.KeyCode == Enum.KeyCode.R then reroll() end
	end)

	shop = UIKit.window({ parent = S.gui, name = "ShopOverlay", title = "Wandering Merchant", w = 980, h = 640 })
	refs.stock = UIKit.grid(shop.body, UDim2.new(), UDim2.new(1, 0, 1, -58), 216, 232)
	refs.restock = UIKit.button(shop.body, "New stock", "quiet", UDim2.fromOffset(260, UIKit.TOUCH), UDim2.new(0, 2, 1, -UIKit.TOUCH), function()
		Net:Get(Net.Names.RerollShop):FireServer()
	end)
	refs.restock.Name = "Restock"

	sheet = UIKit.window({ parent = S.gui, name = "BuildOverlay", title = "Your build", w = 860, h = 600, z = 32 })
	refs.sheetLine = UIKit.text(sheet.body, "", "small", { TextColor3 = COL.text, TextWrapped = true, RichText = true, Size = UDim2.new(1, 0, 0, 38) })
	refs.sheetList = UIKit.grid(sheet.body, UDim2.fromOffset(0, 44), UDim2.new(1, 0, 1, -44), 270, 132)

	ending = UIKit.window({ parent = S.gui, name = "RunEnd", title = "", w = 640, h = 540, z = 35, stay = true })
	refs.endSub = UIKit.text(ending.body, "", "body", { TextXAlignment = CENTER, Size = UDim2.new(1, 0, 0, 22) })
	refs.endRecord = UIKit.text(ending.body, "", "strong", { TextXAlignment = CENTER, TextColor3 = COL.gold, Position = UDim2.fromOffset(0, 24), Size = UDim2.new(1, 0, 0, 20) })
	for i, t in TILES do
		local tile = UIKit.card(ending.body, { Position = UDim2.new((i - 1) / 4, i == 1 and 0 or 4, 0, 52), Size = UDim2.new(1 / 4, i == 1 and -4 or -8, 0, 72) })
		refs["tile_" .. t[1]] = UIKit.text(tile, "0", "title", { TextSize = 34, TextColor3 = t[3], TextXAlignment = CENTER, Position = UDim2.fromOffset(0, 10), Size = UDim2.new(1, 0, 0, 30) })
		UIKit.text(tile, t[2], "small", { TextXAlignment = CENTER, Position = UDim2.fromOffset(0, 42), Size = UDim2.new(1, 0, 0, 20) })
	end
	refs.endNote = UIKit.text(ending.body, "", "small", { TextXAlignment = CENTER, TextWrapped = true, Position = UDim2.fromOffset(0, 134), Size = UDim2.new(1, 0, 0, 38) })
	-- after a death: how to answer what did it, and what would help most
	refs.endLesson = UIKit.card(ending.body, { Position = UDim2.fromOffset(0, 134), Size = UDim2.new(1, 0, 0, LESSON - 8), Visible = false })
	refs.endDodge = UIKit.text(refs.endLesson, "", "body", { TextWrapped = true, TextXAlignment = CENTER, TextYAlignment = Enum.TextYAlignment.Center, Position = UDim2.fromOffset(20, 10), Size = UDim2.new(1, -40, 0, 42) })
	refs.endNext = UIKit.text(refs.endLesson, "", "body", { TextWrapped = true, TextColor3 = COL.gold, TextXAlignment = CENTER, TextYAlignment = Enum.TextYAlignment.Center, Position = UDim2.fromOffset(20, 54), Size = UDim2.new(1, -40, 0, 42) })
	refs.endBoons = UIKit.scroll(ending.body, UDim2.fromOffset(0, 178), UDim2.new(1, 0, 1, -178 - 64), create("UIGridLayout", {
		CellSize = UDim2.fromOffset(40, 40), CellPadding = UDim2.fromOffset(8, 8), SortOrder = Enum.SortOrder.LayoutOrder,
	}))
	-- after a run the way out is home only (no straight-back-in restart)
	local out = UIKit.button(ending.body, "To the castle", "primary", UDim2.new(0.6, 0, 0, 52), UDim2.new(0.2, 0, 1, -52), function()
		ending:close()
		Net:Get(Net.Names.RespawnChoice):FireServer("castle")
	end)
	refs.endOut = out
	ending.first = function() return out end
end

return RunUI
