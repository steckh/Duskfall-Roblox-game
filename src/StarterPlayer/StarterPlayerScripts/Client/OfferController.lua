--!strict
-- OfferController (client)
-- Keeps the Robux store in front of the player:
--   * a pulsing Store button on screen at all times (castle and runs)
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

local OfferController = {}
local player = Players.LocalPlayer
local ctx: any
local gui: ScreenGui
local card: Frame?
local storeData: any = nil

local COL = Theme.UI
local GOLD = Color3.fromRGB(255, 200, 80)
local FONT_H, FONT_B, FONT_R = Theme.Fonts.Header, Theme.Fonts.Bold, Theme.Fonts.Regular
local ROBUX = utf8.char(0xE002)
local HERO_PRICE = 249

local FIRST_OFFER_DELAY = 45 -- seconds in the castle before the first card
local OFFER_EVERY = 240 -- then one every few minutes while in the castle

local function make(class: string, props, children: { Instance }?): any
	local o = Instance.new(class)
	for k, v in props do (o :: any)[k] = v end
	for _, c in children or {} do c.Parent = o end
	return o
end
local function corner(px: number) return make("UICorner", { CornerRadius = UDim.new(0, px) }) end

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
	if card then
		local c = card
		card = nil
		TweenService:Create(c, TweenInfo.new(0.2), { Position = c.Position + UDim2.fromOffset(420, 0) }):Play()
		task.delay(0.22, function() c:Destroy() end)
	end
end

-- a card sliding in from the right with one offer (or two, stacked)
local function showOffers(title: string, offers: { Offer })
	if #offers == 0 then return end
	closeCard()
	local h = 64 + #offers * 96
	local c = make("Frame", {
		Name = "OfferCard", BackgroundColor3 = COL.panel, BorderSizePixel = 0,
		Size = UDim2.fromOffset(380, h), AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, 420, 1, -130), ZIndex = 50,
	}, { corner(14), make("UIStroke", { Color = GOLD, Thickness = 2, Transparency = 0.1 }) }) :: Frame
	make("TextLabel", {
		Text = title, Font = FONT_H, TextSize = 20, TextColor3 = GOLD, BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, -60, 0, 28), Position = UDim2.fromOffset(16, 12), ZIndex = 51,
	}).Parent = c
	local x = make("TextButton", {
		Text = "×", Font = FONT_B, TextSize = 22, TextColor3 = COL.dim, BackgroundTransparency = 1,
		Size = UDim2.fromOffset(36, 36), Position = UDim2.new(1, -42, 0, 6), ZIndex = 52,
	}) :: TextButton
	x.Activated:Connect(closeCard)
	x.Parent = c
	for i, o in offers do
		local row = make("Frame", {
			BackgroundColor3 = COL.bg, BackgroundTransparency = 0.2, BorderSizePixel = 0,
			Size = UDim2.new(1, -24, 0, 86), Position = UDim2.fromOffset(12, 48 + (i - 1) * 96), ZIndex = 51,
		}, { corner(10) }) :: Frame
		IconFactory.make(o.icon, { size = 58, color = o.color, rarity = "Legendary", parent = row, zIndex = 52,
			position = UDim2.new(0, 8, 0.5, 0), anchor = Vector2.new(0, 0.5) } :: any)
		make("TextLabel", {
			Text = o.name, Font = FONT_B, TextSize = 17, TextColor3 = COL.text, BackgroundTransparency = 1,
			TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
			Size = UDim2.new(1, -190, 0, 22), Position = UDim2.fromOffset(74, 8), ZIndex = 52,
		}).Parent = row
		make("TextLabel", {
			Text = o.blurb, Font = FONT_R, TextSize = 13, TextColor3 = COL.dim, BackgroundTransparency = 1, TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
			Size = UDim2.new(1, -190, 0, 50), Position = UDim2.fromOffset(74, 30), ZIndex = 52,
		}).Parent = row
		local buy = make("TextButton", {
			Text = ROBUX .. " " .. tostring(o.price), Font = FONT_B, TextSize = 18, TextColor3 = COL.bg, BackgroundColor3 = GOLD,
			AutoButtonColor = true, BorderSizePixel = 0, Size = UDim2.fromOffset(100, 40), Position = UDim2.new(1, -110, 0.5, -20), ZIndex = 52,
		}, { corner(8) }) :: TextButton
		buy.Activated:Connect(function() o.buy() end)
		buy.Parent = row
		row.Parent = c
	end
	local more = make("TextButton", {
		Text = "See the whole Store  ›", Font = FONT_B, TextSize = 13, TextColor3 = GOLD, BackgroundTransparency = 1,
		Size = UDim2.new(1, -24, 0, 18), Position = UDim2.new(0, 12, 1, -22), ZIndex = 52,
	}) :: TextButton
	more.Activated:Connect(function() closeCard(); openStore() end)
	more.Parent = c
	c.Parent = gui
	card = c
	TweenService:Create(c, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
		{ Position = UDim2.new(1, -16, 1, -130) }):Play()
end

-- the always-there Store button, pulsing gold
local function buildStoreButton()
	local b = make("TextButton", {
		Name = "StoreButton", Text = "", AutoButtonColor = true, BackgroundColor3 = GOLD, BorderSizePixel = 0,
		Size = UDim2.fromOffset(132, 46), Position = UDim2.fromOffset(16, 100), ZIndex = 40,
	}, {
		corner(12),
		make("UIStroke", { Color = Color3.fromRGB(255, 240, 190), Thickness = 2 }),
		make("UIGradient", { Color = ColorSequence.new(Color3.fromRGB(255, 225, 120), Color3.fromRGB(230, 150, 40)), Rotation = 90 }),
	}) :: TextButton
	local label = make("TextLabel", {
		Text = ROBUX .. "  STORE", Font = FONT_H, TextSize = 20, TextColor3 = Color3.fromRGB(50, 30, 10), BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 1, 0), ZIndex = 41,
	})
	label.Parent = b
	local badge = make("TextLabel", {
		Text = "NEW", Font = FONT_B, TextSize = 11, TextColor3 = Color3.new(1, 1, 1), BackgroundColor3 = Color3.fromRGB(220, 50, 60),
		Size = UDim2.fromOffset(38, 18), Position = UDim2.new(1, -24, 0, -8), ZIndex = 42,
	}, { corner(9) })
	badge.Parent = b
	local scale = make("UIScale", { Scale = 1 })
	scale.Parent = b
	b.Activated:Connect(function()
		badge.Visible = false
		openStore()
	end)
	b.Parent = gui
	-- in the castle: the big pulsing button, top left. In a run it shrinks to a
	-- small icon beside the Build and Settings buttons, clear of the HUD.
	local pulse = TweenService:Create(scale, TweenInfo.new(0.9, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Scale = 1.08 })
	local wasInRun: boolean? = nil
	local function layout()
		local inRun = (ctx and ctx.state and ctx.state.inRun) and true or false
		if inRun == wasInRun then return end
		wasInRun = inRun
		if inRun then
			b.Size = UDim2.fromOffset(40, 40)
			b.Position = UDim2.new(1, -156, 0, 352)
			label.Text = ROBUX
			label.TextSize = 22
			badge.Visible = false
			pulse:Cancel()
			scale.Scale = 1
		else
			b.Size = UDim2.fromOffset(132, 46)
			b.Position = UDim2.fromOffset(16, 100)
			label.Text = ROBUX .. "  STORE"
			label.TextSize = 20
			pulse:Play()
		end
	end
	layout()
	task.spawn(function()
		while b.Parent do
			layout()
			task.wait(0.5)
		end
	end)
end

-- the castle's featured-offer loop
local function offerLoop()
	local inCastleFor = 0
	local nextAt = FIRST_OFFER_DELAY
	local turn = 0
	while true do
		task.wait(1)
		if not storeData and inCastleFor % 10 == 0 then
			Net:Get(Net.Names.StoreAction):FireServer({ op = "sync" })
		end
		local inRun = ctx and ctx.state and ctx.state.inRun
		if inRun then
			inCastleFor = 0
			nextAt = FIRST_OFFER_DELAY
		else
			inCastleFor += 1
			if inCastleFor >= nextAt and not card and storeData then
				local list = featured()
				if #list > 0 then
					turn = turn % #list + 1
					showOffers("FEATURED OFFER", { list[turn] })
					task.delay(20, function() if card then closeCard() end end)
				end
				nextAt = inCastleFor + OFFER_EVERY
			end
		end
	end
end

-- ===== downed: the revive offer =====
local revivePanel: Frame? = nil
local function closeRevive()
	if revivePanel then revivePanel:Destroy() end
	revivePanel = nil
end

local function showRevive(d)
	closeRevive()
	if d.done then return end
	local reviveNet = Net:Get(Net.Names.ReviveChoice)
	local p = make("Frame", {
		Name = "Revive", BackgroundColor3 = Color3.fromRGB(14, 8, 10), BackgroundTransparency = 0.35,
		Size = UDim2.fromScale(1, 1), ZIndex = 60, Active = true,
	}) :: Frame
	local box = make("Frame", {
		BackgroundColor3 = COL.panel, BorderSizePixel = 0, Size = UDim2.fromOffset(440, 270),
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), ZIndex = 61,
	}, { corner(16), make("UIStroke", { Color = Color3.fromRGB(255, 140, 60), Thickness = 2 }) }) :: Frame
	box.Parent = p
	make("TextLabel", {
		Text = "YOU HAVE FALLEN", Font = FONT_H, TextSize = 30, TextColor3 = Color3.fromRGB(255, 120, 90),
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 40), Position = UDim2.fromOffset(0, 14), ZIndex = 62,
	}).Parent = box
	local timer = make("TextLabel", {
		Text = "", Font = FONT_R, TextSize = 15, TextColor3 = COL.dim, BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 20), Position = UDim2.fromOffset(0, 56), ZIndex = 62,
	}) :: TextLabel
	timer.Parent = box
	IconFactory.make("wing", { size = 64, color = Color3.fromRGB(255, 150, 70), rarity = "Legendary", parent = box, zIndex = 62,
		position = UDim2.new(0.5, 0, 0, 84), anchor = Vector2.new(0.5, 0) } :: any)
	local have = (d.feathers or 0) > 0
	local main = make("TextButton", {
		Text = have and ("Rise again  (Phoenix Feather, %d left)"):format(d.feathers)
			or ("Revive now   " .. ROBUX .. " " .. tostring(d.price)),
		Font = FONT_B, TextSize = 19, TextColor3 = Color3.fromRGB(50, 30, 10), BackgroundColor3 = GOLD,
		AutoButtonColor = true, BorderSizePixel = 0, Size = UDim2.new(1, -60, 0, 48), Position = UDim2.new(0, 30, 0, 160), ZIndex = 62,
	}, { corner(10) }) :: TextButton
	main.Parent = box
	local give = make("TextButton", {
		Text = "Give up", Font = FONT_B, TextSize = 15, TextColor3 = COL.dim, BackgroundTransparency = 1,
		Size = UDim2.new(1, -60, 0, 30), Position = UDim2.new(0, 30, 0, 222), ZIndex = 62,
	}) :: TextButton
	give.Parent = box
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
	task.spawn(function()
		local left = d.seconds or 20
		while revivePanel == p and left > 0 do
			timer.Text = buying and "Waiting for the purchase…" or ("%d seconds to decide"):format(math.ceil(left))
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
	task.delay(0.8, function() showOffers(d and d.reason == "victory" and "KEEP THE MOMENTUM" or "RISE AGAIN", offers) end)
end

function OfferController:SetStoreData(d)
	storeData = d
end

function OfferController:Init(c)
	ctx = c
	gui = make("ScreenGui", { Name = "Offers", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 20 }) :: ScreenGui
	local uiScale = make("UIScale", {})
	uiScale.Parent = gui
	local function rescale()
		local cam = workspace.CurrentCamera
		local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
		uiScale.Scale = math.clamp(math.min(vp.X / 1280, vp.Y / 720), 0.55, 1.25)
	end
	rescale()
	workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(rescale)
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
