--!strict
-- OfferController (client)
-- The Robux store, within reach but not in the way:
--   * a Store button in the castle; in a run it is a line in the run's menu
--   * a featured offer card in the castle, a little after arriving and then
--     every few minutes, cycling through what the player doesn't own yet
--   * offers when a run ends: a Phoenix Feather to rise again, the Echo Lantern
-- Every card names the item and its exact Robux price; buying opens Roblox's own
-- purchase prompt. Nothing is random.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MarketplaceService = game:GetService("MarketplaceService")
local TweenService = game:GetService("TweenService")
local Net = require(ReplicatedStorage.Shared.Net)
local Theme = require(ReplicatedStorage.Shared.Theme)
local Monetization = require(ReplicatedStorage.Shared.Monetization)
local Classes = require(ReplicatedStorage.Shared.Classes)
local IconFactory = require(script.Parent.IconFactory)
local UIController = require(script.Parent.UIController)
local UIKit = require(script.Parent.UIKit)
local UISkin = require(script.Parent.UISkin)

local OfferController = {}
local player = Players.LocalPlayer
local ctx: any
local gui: ScreenGui
local card: Frame?
local storeData: any = nil

local COL = Theme.UI
local GOLD = Color3.fromRGB(255, 200, 80)
local ROBUX = UIKit.ROBUX
local HERO_PRICE = 249

local FIRST_OFFER_DELAY = 45 -- seconds in the castle before the first card
local OFFER_EVERY = 240 -- then one every few minutes while in the castle

local make = UIKit.create

local function openStore()
	Net:Get(Net.Names.StoreAction):FireServer({ op = "open" })
end

-- an offer: what to show and what buying does
type Offer = { key: string, name: string, blurb: string, icon: string, color: Color3, price: number, buy: () -> () }

local function productOffer(id: string, blurb: string?): Offer?
	for _, p in Monetization.Products do
		if p.Id == id and p.ProductId ~= 0 then
			return {
				key = id, name = p.Name, blurb = blurb or p.Blurb, icon = p.Icon, color = p.Color, price = p.Price,
				buy = function() MarketplaceService:PromptProductPurchase(player, p.ProductId) end,
			}
		end
	end
	return nil
end

local function passOffer(id: string): Offer?
	local p = Monetization.pass(id)
	if not p or p.PassId == 0 then return nil end
	-- unknown ownership: never risk offering something already bought
	if not storeData or not storeData.owned or storeData.owned[id] then return nil end
	return {
		key = id, name = p.Name, blurb = p.Blurb, icon = p.Icon, color = p.Color, price = p.Price,
		buy = function() MarketplaceService:PromptGamePassPurchase(player, p.PassId) end,
	}
end

local function heroOffers(): { Offer }
	local out = {}
	for _, h in (storeData and storeData.heroes) or {} do
		if not h.owned and h.passId and h.passId ~= 0 then
			local c = Classes[h.classId]
			table.insert(out, {
				key = "hero_" .. h.classId, name = "Unlock the " .. h.name,
				blurb = ("A whole new hero%s. Yours forever."):format(h.ability and (" with " .. h.ability) or ""),
				icon = "crown", color = (c and c.Color) or GOLD, price = HERO_PRICE,
				buy = function() MarketplaceService:PromptGamePassPurchase(player, h.passId) end,
			})
		end
	end
	return out
end

-- everything worth featuring right now, in rotation order
local function featured(): { Offer }
	local list: { Offer } = {}
	for _, o in heroOffers() do table.insert(list, o) end
	for _, id in { "EchoBoost", "Grimoire", "Armory" } do
		local o = passOffer(id)
		if o then table.insert(list, o) end
	end
	for _, id in { "Echoes3000", "Shards15", "Feather5" } do
		local o = productOffer(id)
		if o then table.insert(list, o) end
	end
	return list
end

local function closeCard()
	if not card then return end
	local c = card
	card = nil
	TweenService:Create(c, TweenInfo.new(0.12), { Position = c.Position + UDim2.fromOffset(0, 16) }):Play()
	task.delay(0.12, function() c:Destroy() end)
end

-- a card with one offer (or two): bottom right, or beside the side buttons on a
-- phone, where the right hand is on the action buttons
local function showOffers(title: string, offers: { Offer }, seconds: number)
	if #offers == 0 then return end
	closeCard()
	local small = UIKit.compact()
	local at = small and UDim2.fromOffset(172, 88) or UDim2.new(1, -376, 1, -60 - #offers * 88 - 72)
	local c = UIKit.card(nil, {
		Name = "OfferCard", BackgroundColor3 = COL.panel, Size = UDim2.fromOffset(360, 60 + #offers * 88 + UIKit.TOUCH), Position = at + UDim2.fromOffset(0, 16),
		Active = true, Visible = not (UISkin.MenuOpen() or UIKit.anyOpen()),
	})
	UIKit.text(c, title, "head", { TextColor3 = GOLD, Size = UDim2.new(1, -70, 0, 48), Position = UDim2.fromOffset(16, 2) })
	local x = make("TextButton", {
		Name = "Close", Text = "×", Font = Theme.Fonts.Bold, TextSize = 28, TextColor3 = COL.text, BackgroundTransparency = 1,
		Size = UDim2.fromOffset(UIKit.TOUCH, UIKit.TOUCH), Position = UDim2.new(1, -UIKit.TOUCH - 2, 0, 2), Parent = c,
	})
	x.Activated:Connect(closeCard)
	for i, o in offers do
		local row = UIKit.card(c, { Size = UDim2.new(1, -24, 0, 80), Position = UDim2.fromOffset(12, 52 + (i - 1) * 88) })
		IconFactory.make(o.icon, { size = 40, color = o.color, rarity = "Legendary", parent = row, zIndex = 1, position = UDim2.fromOffset(10, 10) } :: any)
		UIKit.text(row, o.name, "strong", { Position = UDim2.fromOffset(60, 6), Size = UDim2.new(1, -168, 0, 20) })
		UIKit.text(row, o.blurb, "small", {
			TextWrapped = true, TextTruncate = Enum.TextTruncate.AtEnd, Position = UDim2.fromOffset(60, 26), Size = UDim2.new(1, -168, 0, 50),
		})
		local buy = UIKit.button(row, ROBUX .. " " .. tostring(o.price), "quiet", UDim2.fromOffset(92, UIKit.TOUCH), UDim2.new(1, -102, 0.5, -UIKit.TOUCH / 2), o.buy)
		buy.Name = "Buy_" .. o.key
		UIKit.setButton(buy, { color = GOLD })
	end
	local more = make("TextButton", {
		Name = "More", Text = "See the whole Store", Font = Theme.Fonts.Bold, TextSize = 14, TextColor3 = COL.dim, BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, UIKit.TOUCH), Position = UDim2.new(0, 0, 1, -UIKit.TOUCH), Parent = c,
	})
	more.Activated:Connect(function() closeCard(); openStore() end)
	c.Parent = gui
	card = c
	TweenService:Create(c, TweenInfo.new(0.15), { Position = at }):Play()
	-- and it goes by itself, counted while it can be seen
	task.spawn(function()
		local left = seconds
		while card == c and left > 0 do
			left -= task.wait(0.25) * (c.Visible and 1 or 0)
		end
		if card == c then closeCard() end
	end)
end

local function buildStoreButton()
	local b = UIKit.sideButton(gui, "StoreButton", 1, "coin", GOLD, "Store", openStore)
	UIController:AddRunMenu(40, "Store", "coin", "Store", nil, openStore)
	-- the button and the card step aside for menus, and stay in the castle
	task.spawn(function()
		while b.Parent do
			local busy = UISkin.MenuOpen() or UIKit.anyOpen() or (ctx.intro ~= nil and ctx.intro:IsPlaying())
			b.Visible = not busy and not ctx.state.inRun
			if card then card.Visible = not busy end
			if ctx.state.inRun then closeCard() end
			task.wait(0.2)
		end
	end)
end

-- the castle's featured-offer loop
local function offerLoop()
	local inCastleFor = 0
	local nextAt = FIRST_OFFER_DELAY
	local turn = 0
	local seconds = 0
	while true do
		task.wait(1)
		seconds += 1
		-- asked again at once, then every ten seconds (inCastleFor stays 0 in a run)
		if not storeData and seconds % 10 == 1 then
			Net:Get(Net.Names.StoreAction):FireServer({ op = "sync" })
		end
		local inRun = ctx and ctx.state and ctx.state.inRun
		-- nobody is sold anything before they have played a run
		local new = not (ctx and ctx.profile) or (ctx.profile.totalRuns or 0) < 1
		if inRun or new then
			inCastleFor = 0
			nextAt = FIRST_OFFER_DELAY
		else
			inCastleFor += 1
			if inCastleFor >= nextAt and not card and storeData then
				local list = featured()
				if #list > 0 then
					turn = turn % #list + 1
					showOffers("Featured", { list[turn] }, 20)
				end
				nextAt = inCastleFor + OFFER_EVERY
			end
		end
	end
end

-- ===== downed: the revive offer =====
local revivePanel: Frame? = nil
local reviveScreen: any = nil -- its place among the open menus
local function closeRevive()
	if revivePanel then
		UIKit.pop(reviveScreen)
		revivePanel:Destroy()
	end
	revivePanel = nil
end

local function showRevive(d)
	closeRevive()
	if d.done then return end
	local reviveNet = Net:Get(Net.Names.ReviveChoice)
	-- with a friend still fighting the view stays clear, so you can watch them
	-- come for you: a low box at the bottom, above the ability slots
	local ally = d.ally == true
	local offer = d.noOffer ~= true
	local p = make("Frame", {
		Name = "Revive", BackgroundColor3 = COL.bg, BackgroundTransparency = ally and 1 or 0.35, Size = UDim2.fromScale(1, 1), ZIndex = 60, Active = not ally,
	}) :: Frame
	local box = UIKit.card(p, {
		BackgroundColor3 = COL.panel, Size = UDim2.fromOffset(420, 84 + (offer and 60 or 0) + UIKit.TOUCH + 14), AnchorPoint = Vector2.new(0.5, ally and 1 or 0.5),
		Position = ally and UDim2.new(0.5, 0, 1, -96) or UDim2.fromScale(0.5, 0.5),
	})
	UIKit.text(box, ally and "You are down" or "You have fallen", "title", {
		TextColor3 = COL.bad, TextXAlignment = Enum.TextXAlignment.Center, Position = UDim2.fromOffset(0, 14), Size = UDim2.new(1, 0, 0, 32),
	})
	local timer = UIKit.text(box, "", "small", { TextXAlignment = Enum.TextXAlignment.Center, Position = UDim2.fromOffset(0, 48), Size = UDim2.new(1, 0, 0, 22) })
	local have = (d.feathers or 0) > 0
	local main = UIKit.button(box, have and ("Rise again  ·  Phoenix Feather, %d left"):format(d.feathers) or ("Revive now  ·  %s %s"):format(ROBUX, tostring(d.price)),
		"primary", UDim2.new(1, -40, 0, 52), UDim2.fromOffset(20, 82))
	main.Name = "Rise"
	main.Visible = offer
	local give = UIKit.button(box, "Give up", "quiet", UDim2.new(1, -40, 0, UIKit.TOUCH), UDim2.new(0, 20, 1, -UIKit.TOUCH - 14))
	give.Name = "GiveUp"
	give.Modal = true -- frees the mouse in first person
	local buying = false
	main.Activated:Connect(function()
		if have then
			reviveNet:FireServer("use")
		elseif (d.productId or 0) ~= 0 and not buying then
			buying = true
			reviveNet:FireServer("buying")
			MarketplaceService:PromptProductPurchase(player, d.productId)
		end
	end)
	give.Activated:Connect(function()
		reviveNet:FireServer("giveup")
		closeRevive()
	end)
	local conn
	conn = MarketplaceService.PromptProductPurchaseFinished:Connect(function(uid, pid, bought)
		if uid == player.UserId and pid == d.productId and not bought then
			buying = false
			reviveNet:FireServer("cancelled")
		end
	end)
	p.Destroying:Connect(function() conn:Disconnect() end)
	p.Parent = gui
	revivePanel = p
	-- a gamepad starts on the first button; B can't answer this by accident
	reviveScreen = { overlay = p, body = box, closeButton = give, stay = true, clear = true, first = function() return offer and main or give end }
	UIKit.push(reviveScreen)
	task.spawn(function()
		local left = d.seconds or 20
		while revivePanel == p and left > 0 do
			timer.Text = buying and "Waiting for the purchase…"
				or (ally and "A friend can revive you · %d s left" or "%d seconds to decide"):format(math.ceil(left))
			task.wait(0.25)
			if not buying then left -= 0.25 end
		end
		if revivePanel == p and not buying then closeRevive() end
	end)
end

-- after a run: rise again next time, and earn more from every run
function OfferController:OnRunEnd(d)
	closeRevive()
	local offers = {}
	if not d or d.reason ~= "victory" then
		local f = productOffer("Feather1", "Next time you fall, a feather burns and you rise at half health.")
		if f and (not storeData or (storeData.feathers or 0) == 0) then table.insert(offers, f) end
	end
	local lantern = passOffer("EchoBoost")
	if lantern then
		lantern.blurb = ("+50%% Echoes from every run, forever.%s"):format(
			d and d.echoes and d.echoes > 0 and (" This run would have paid %d more."):format(math.floor(d.echoes * 0.5)) or "")
		table.insert(offers, lantern)
	end
	if #offers == 0 then
		local o = productOffer("Echoes3000")
		if o then table.insert(offers, o) end
	end
	task.delay(0.8, function() showOffers("For your next run", offers, 15) end)
end

function OfferController:SetStoreData(d)
	storeData = d
end

function OfferController:Init(c)
	ctx = c
	gui = make("ScreenGui", {
		Name = "Offers", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 20, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}) :: ScreenGui
	UIKit.fit(gui)
	buildStoreButton()
	Net:Get(Net.Names.ReviveOffer).OnClientEvent:Connect(function(d)
		local ok, err = pcall(showRevive, d or {})
		if not ok then warn("[Offers] revive: " .. tostring(err)) end
	end)
	gui.Parent = player:WaitForChild("PlayerGui")
	-- quietly fetch what the player owns, so offers skip it
	Net:Get(Net.Names.StoreAction):FireServer({ op = "sync" })
	task.spawn(offerLoop)
end

return OfferController
