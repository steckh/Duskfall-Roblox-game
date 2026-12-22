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
local Net = require(ReplicatedStorage.Shared.Net)
local Theme = require(ReplicatedStorage.Shared.Theme)
local Util = require(ReplicatedStorage.Shared.Util)
local Monetization = require(ReplicatedStorage.Shared.Monetization)
local IconFactory = require(script.Parent.IconFactory)
local UIKit = require(script.Parent.UIKit)

local StoreUI = {}
local player = Players.LocalPlayer
local gui: ScreenGui
local win: any
local body: ScrollingFrame
local setTab: (any) -> ()
local current = "Shards"
local last: any = nil

local COL = Theme.UI
local SOUL = Color3.fromRGB(140, 220, 255)
local EMBER = Color3.fromRGB(255, 150, 70)
local KEY = Color3.fromRGB(120, 230, 160)
local CARD_H = 172
local create = UIKit.create
local render: () -> ()

local function send(action) Net:Get(Net.Names.StoreAction):FireServer(action) end
local function priceText(price: number) return ("%s %d"):format(UIKit.ROBUX, price) end

-- one thing for sale: icon, name, what it does, and a button with its price
local function card(parent: Instance, order: number, icon: string, color: Color3, title: string, blurb: string, tag: string?, rarity: string?): Frame
	local c = UIKit.card(parent, { LayoutOrder = order })
	IconFactory.make(icon, { size = 48, color = color, rarity = rarity or "Epic", position = UDim2.fromOffset(12, 12), parent = c, zIndex = 1 })
	UIKit.text(c, title, "head", { TextSize = 16, Position = UDim2.fromOffset(70, tag and 12 or 24), Size = UDim2.new(1, -80, 0, 22) })
	if tag then UIKit.text(c, tag, "tag", { TextColor3 = COL.gold, Position = UDim2.fromOffset(70, 35), Size = UDim2.new(1, -80, 0, 20) }) end
	UIKit.text(c, blurb, "small", {
		TextWrapped = true, TextTruncate = Enum.TextTruncate.AtEnd, Position = UDim2.fromOffset(12, 68), Size = UDim2.new(1, -24, 1, -68 - UIKit.TOUCH - 14),
	})
	return c
end

local function buyButton(c: Instance, name: string, text: string, onClick: (() -> ())?)
	local b = UIKit.button(c, text, "quiet", UDim2.new(1, -24, 0, UIKit.TOUCH), UDim2.new(0, 12, 1, -UIKit.TOUCH - 10), onClick)
	b.Name = "Buy_" .. name
	UIKit.setButton(b, { on = onClick ~= nil, color = COL.gold })
	return b
end

local function owned(c: Instance)
	local b = buyButton(c, "Owned", "Owned", nil)
	b.TextColor3 = COL.good
end

local function heading(order: number, text: string, sub: string?)
	UIKit.text(body, text .. (sub and ('   <font size="14" color="#%s">%s</font>'):format(COL.dim:ToHex(), sub) or ""), "head", {
		RichText = true, TextColor3 = COL.gold, Size = UDim2.new(1, 0, 0, 26), LayoutOrder = order,
	})
end

-- cards three across, as tall as they need to be
local function grid(order: number, cellH: number): Frame
	return create("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, LayoutOrder = order, Parent = body }, {
		create("UIGridLayout", { CellSize = UDim2.new(1 / 3, -8, 0, cellH), CellPadding = UDim2.fromOffset(12, 12), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
end

local function productCards(section: string, order: number)
	local g = grid(order, CARD_H)
	for i, p in Monetization.Products do
		if p.Section ~= section then continue end
		local c = card(g, i, p.Icon, p.Color, p.Name, p.Blurb, p.Badge, section == "Shards" and "Legendary" or "Epic")
		if p.ProductId ~= 0 then
			buyButton(c, p.Id, priceText(p.Price), function() MarketplaceService:PromptProductPurchase(player, p.ProductId) end)
		else
			buyButton(c, p.Id, "Coming soon", nil)
		end
	end
end

-- Run aids: what you hold, and how it's used
local function runAids(d)
	local g = create("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 150), LayoutOrder = 1, Parent = body }, { UIKit.list(12, true) })
	local function held(order: number, icon: string, color: Color3, title: string, note: string): Frame
		local c = UIKit.card(g, { LayoutOrder = order, Size = UDim2.new(0.5, -6, 1, 0) })
		IconFactory.make(icon, { size = 40, color = color, rarity = "Epic", position = UDim2.fromOffset(12, 12), parent = c, zIndex = 1 })
		UIKit.text(c, title, "head", { TextSize = 16, Position = UDim2.fromOffset(62, 10), Size = UDim2.new(1, -74, 0, 22) })
		UIKit.text(c, note, "small", { TextWrapped = true, RichText = true, Position = UDim2.fromOffset(62, 33), Size = UDim2.new(1, -74, 0, 52) })
		return c
	end
	local f = held(1, "wing", EMBER, ("Phoenix Feathers: %d"):format(d.feathers), "On a killing blow, one burns and you rise at half health. At most one per run.")
	local auto = UIKit.button(f, d.autoFeather and "Used by themselves" or "Saved: tap to use them", "quiet", UDim2.new(1, -24, 0, UIKit.TOUCH), UDim2.new(0, 12, 1, -UIKit.TOUCH - 10), function()
		send({ op = "feather", on = not d.autoFeather })
	end)
	auto.Name = "Feathers"
	UIKit.setButton(auto, { color = d.autoFeather and COL.good or COL.text })
	-- descent keys
	local note
	if #d.deepFloors == 0 then
		note = "Beat the first boss (floor 5) to open a starting point past it."
	elseif d.deepArm then
		note = ("Your next run starts on <b>floor %d</b>. Pick it again to cancel."):format(d.deepArm)
	else
		note = "Pick where your next run starts, past bosses you've reached."
	end
	local k = held(2, "scroll", KEY, ("Descent Keys: %d"):format(d.deepStarts), note)
	local floors = create("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -24, 0, UIKit.TOUCH), Position = UDim2.new(0, 12, 1, -UIKit.TOUCH - 10), Parent = k }, { UIKit.list(6, true) })
	-- the deepest six starting points
	local list = d.deepFloors
	for i = math.max(1, #list - 5), #list do
		local fl = list[i]
		local armed = d.deepArm == fl
		local b = UIKit.button(floors, tostring(fl), "quiet", UDim2.new(1 / 6, -5, 1, 0), nil, function()
			send({ op = "deep", floor = (not armed) and fl or nil })
		end)
		b.Name = "Floor_" .. fl
		b.LayoutOrder = i
		UIKit.setButton(b, { on = d.deepStarts > 0, kind = armed and "primary" or "quiet" })
	end
	productCards("Run aids", 2)
end

local function passes(d)
	heading(1, "Passes", "bought once, yours forever")
	local g = grid(2, CARD_H + 20)
	for i, p in Monetization.Passes do
		local c = card(g, i, p.Icon, p.Color, p.Name, p.Blurb, nil, "Legendary")
		if d.owned[p.Id] then
			owned(c)
		elseif p.PassId ~= 0 then
			buyButton(c, p.Id, priceText(p.Price), function() MarketplaceService:PromptGamePassPurchase(player, p.PassId) end)
		else
			buyButton(c, p.Id, "Coming soon", nil)
		end
	end
	-- the Grimoire's ability picker, for the hero in hand
	if d.owned.Grimoire then
		heading(3, ("Grimoire: %s's ability"):format(d.className), d.inRun and "change it in the castle" or "pick one, then start a run")
		local g2 = grid(4, 60)
		for i, a in d.abilities do
			local chosen = (d.abilityChoice or d.classAbility) == a.id
			UIKit.row(g2, {
				name = "Ability_" .. a.id, order = i, h = 60, title = a.name, sub = a.id == d.classAbility and "its own" or "from the " .. a.from,
				mark = chosen and COL.gold or nil, onClick = function() send({ op = "ability", id = a.id }) end,
			})
		end
	end
	UIKit.para(body, "Premium looks (slash colours, auras, trails) are in the Wardrobe.", "small", 9, COL.dim)
end

local function heroes(d)
	heading(1, "Heroes", "each one unlocks for good")
	local g = grid(2, CARD_H)
	for i, h in d.heroes do
		local c = card(g, i, "crown", h.color or COL.gold, h.name, ("Signature ability: %s."):format(h.ability or "?"), nil, "Legendary")
		if h.owned then
			owned(c)
		elseif h.passId ~= 0 then
			local b = buyButton(c, "Hero" .. i, "Get hero", function() MarketplaceService:PromptGamePassPurchase(player, h.passId) end)
			UIKit.passPrice(h.passId, function(price)
				if b.Parent then b.Text = priceText(price) end
			end)
		else
			buyButton(c, "Hero" .. i, "Coming soon", nil)
		end
	end
end

function render()
	local d = last
	if not d then return end
	win:money("Shards", "◆ " .. d.shards, SOUL)
	win:money("Echoes", "◈ " .. Util.abbreviate(d.echoes), COL.echo)
	setTab(current)
	win:redraw(function()
		UIKit.clear(body)
		if current == "Shards" then
			heading(1, "Soul Shards", "for the Soul Tree in the castle")
			productCards("Shards", 2)
			UIKit.para(body, "Bosses (first defeat) and Soul Geodes still give shards free. These just get you there sooner.", "small", 3, COL.dim)
		elseif current == "Echoes" then
			heading(1, "Echoes", "for the Forge, the Smith, heroes and the Wardrobe")
			productCards("Echoes", 2)
		elseif current == "Run aids" then
			runAids(d)
		elseif current == "Passes" then
			passes(d)
		elseif current == "Heroes" then
			heroes(d)
		end
		UIKit.para(body, "Prices are in Robux and shown before you buy. Every item is exactly what it says: nothing random.", "small", 99, COL.dim)
	end)
end

local function build()
	gui = create("ScreenGui", {
		Name = "StoreGui", ResetOnSpawn = false, IgnoreGuiInset = true, Enabled = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 21,
	})
	UIKit.fit(gui)
	win = UIKit.window({ parent = gui, gui = gui, name = "StoreOverlay", title = "Store", w = 1060, h = 640 })
	local tabs = {}
	for _, t in { "Shards", "Echoes", "Run aids", "Passes", "Heroes" } do table.insert(tabs, { t, t }) end
	setTab = UIKit.tabs(win.body, UDim2.new(), UDim2.new(1, 0, 0, UIKit.TOUCH), tabs, function(t)
		current = t
		body.CanvasPosition = Vector2.zero
		render()
	end)
	body = UIKit.scroll(win.body, UDim2.fromOffset(0, UIKit.TOUCH + 4), UDim2.new(1, 0, 1, -UIKit.TOUCH - 4), UIKit.list(12))
	gui.Parent = player:WaitForChild("PlayerGui")
end

function StoreUI:Show(d)
	last = d
	-- the quiet sync at join only brings data: the window waits for a visit
	if not gui then
		if not d.open then return end
		build()
	end
	if d.open then win:open() end
	if win.isOpen then render() end
end

function StoreUI:IsOpen(): boolean
	return win ~= nil and win.isOpen
end

function StoreUI:Close()
	if win then win:close(true) end
end

-- nothing to do up front: Show builds the window on the first visit
function StoreUI:Init(_ctx)
end

return StoreUI
