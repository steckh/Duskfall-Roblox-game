local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Net = require(ReplicatedStorage.Shared.Net)
local Classes = require(ReplicatedStorage.Shared.Classes)
local Weapons = require(ReplicatedStorage.Shared.Weapons)
local Pacts = require(ReplicatedStorage.Shared.Pacts)
local Upgrades = require(ReplicatedStorage.Shared.Upgrades)
local Abilities = require(ReplicatedStorage.Shared.Abilities)
local MetaShop = require(ReplicatedStorage.Shared.MetaShop)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Util = require(ReplicatedStorage.Shared.Util)
local Theme = require(ReplicatedStorage.Shared.Theme)
local Codex = require(ReplicatedStorage.Shared.Codex)
local Daily = require(ReplicatedStorage.Shared.Daily)
local Gear = require(ReplicatedStorage.Shared.Gear)
local Cosmetics = require(ReplicatedStorage.Shared.Cosmetics)
local Enemies = require(ReplicatedStorage.Shared.Enemies)
local player = Players.LocalPlayer
local UIController = {}
local ctx
local function create(className: string, props: { [string]: any }?, children: { Instance }?): Instance
	local inst = Instance.new(className)
	if props then
		for k, v in props do
			(inst :: any)[k] = v
		end
	end
	if children then
		for _, c in children do
			c.Parent = inst
		end
	end
	return inst
end
local function corner(radius: number): UICorner
	return create("UICorner", { CornerRadius = UDim.new(0, radius) }) :: UICorner
end
local function pad(p: number): UIPadding
	return create("UIPadding", {
		PaddingLeft = UDim.new(0, p), PaddingRight = UDim.new(0, p),
		PaddingTop = UDim.new(0, p), PaddingBottom = UDim.new(0, p),
	}) :: UIPadding
end
local function stroke(color: Color3, thickness: number): UIStroke
	return create("UIStroke", { Color = color, Thickness = thickness, Transparency = 0.3 }) :: UIStroke
end
-- palette and fonts live in Shared/Theme so the UI matches the world
local COL = Theme.UI
local FONT = Theme.Fonts.Bold
local FONT_R = Theme.Fonts.Regular
local FONT_H = Theme.Fonts.Header
local FONT_T = Theme.Fonts.Title
-- thin warm edge shared by every HUD panel
local function edge(): UIStroke
	return create("UIStroke", { Color = COL.stroke, Thickness = 1, Transparency = 0.25 }) :: UIStroke
end
local gui: ScreenGui
local refs: { [string]: any } = {}
local lastProfile: any = nil
local selectedClassId: string? = nil
-- Pacts of the Deep picked for the next run (ids in Pacts.List order)
local selectedPacts: { [string]: boolean } = {}
local function pactHeat(): number
	local h = 0
	for id in selectedPacts do h += Pacts.ById[id].Heat end
	return h
end
local function makeButton(text: string, color: Color3, size: UDim2, pos: UDim2): TextButton
	local btn = create("TextButton", {
		Text = text, Font = FONT, TextSize = 18, TextColor3 = COL.text,
		BackgroundColor3 = color, Size = size, Position = pos,
		AutoButtonColor = true, BorderSizePixel = 0,
		}, { corner(8) }) :: TextButton
	return btn
end
local function buildClassCard(classInfo, owned: boolean, onPick): Frame
	local weapon = Weapons[classInfo.weapon]
	local ability = Abilities[classInfo.ability]
	local card = create("Frame", {
		BackgroundColor3 = COL.panel2, Size = UDim2.new(1, 0, 0, 92),
		BorderSizePixel = 0,
		}, {
			corner(10),
			pad(10),
			create("UIStroke", { Color = COL.accent, Thickness = 2, Transparency = owned and 0.5 or 0.9 }),
	}) :: Frame
	create("TextLabel", {
		Text = classInfo.name, Font = FONT, TextSize = 18,
		TextColor3 = owned and COL.text or COL.locked,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(0.7, 0, 0, 22), Position = UDim2.new(0, 0, 0, 0),
	}).Parent = card
	create("TextLabel", {
		Text = classInfo.description, Font = FONT_R, TextSize = 13,
		TextColor3 = COL.dim, BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
		TextWrapped = true,
		Size = UDim2.new(1, 0, 0, 34), Position = UDim2.new(0, 0, 0, 24),
	}).Parent = card
	local equipped = Weapons[classInfo.equipped or ""] or weapon
	local count = classInfo.weapons and #classInfo.weapons or 1
	local meta = string.format('⚔ <font color="#%s">%s</font>  •  %s%s',
		Util.rarityColor(equipped and equipped.Rarity or "Common"):ToHex(), equipped and equipped.Name or "?",
		ability and ability.Name or "?", owned and ("   ·   Armory (" .. count .. ")") or "")
	local metaBtn = create("TextButton", {
		Text = meta, Font = FONT_R, TextSize = 13, TextColor3 = COL.accent, RichText = true,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left, AutoButtonColor = false,
		Size = UDim2.new(0.75, 0, 0, 18), Position = UDim2.new(0, 0, 1, -18),
	}) :: TextButton
	metaBtn.Parent = card
	if owned then
		metaBtn.Activated:Connect(function() UIController:ShowArmory(classInfo) end)
	end
	if owned then
		local pick = makeButton("PLAY", COL.accent, UDim2.new(0, 84, 0, 30), UDim2.new(1, -84, 0, 0))
		pick.TextColor3 = COL.bg
		pick.Parent = card
		pick.Activated:Connect(function() onPick(classInfo.id) end)
	else
		if classInfo.robuxGated then
			local buy = makeButton("⬢ Buy with Robux", COL.panel, UDim2.new(0, 160, 0, 30), UDim2.new(1, -160, 0, 0))
			buy.TextSize = 14
			buy.TextColor3 = Color3.fromRGB(120, 230, 150)
			buy.Parent = card
			buy.Activated:Connect(function()
				local passId = classInfo.robuxId or 0
				if passId ~= 0 then
					local MarketplaceService = game:GetService("MarketplaceService")
					local Players = game:GetService("Players")
					MarketplaceService:PromptGamePassPurchase(Players.LocalPlayer, passId)
				end
			end)
		else
			local cost = makeButton("🔒 " .. tostring(classInfo.unlockCost) .. " Echoes", COL.panel, UDim2.new(0, 150, 0, 30), UDim2.new(1, -150, 0, 0))
			cost.TextSize = 14
			cost.TextColor3 = COL.echo
			cost.Parent = card
			cost.Activated:Connect(function()
				Net:Get(Net.Names.UnlockClass):FireServer(classInfo.id)
			end)
		end
	end
	return card
end
local function buildMetaRow(def, level: number, echoes: number): Frame
	local maxed = level >= def.MaxLevel
	local cost = maxed and 0 or MetaShop.costFor(def.Id, level)
	local row = create("Frame", {
		BackgroundColor3 = COL.panel2, Size = UDim2.new(1, 0, 0, 58), BorderSizePixel = 0,
		}, { corner(8), pad(8) }) :: Frame
	create("TextLabel", {
		Text = string.format("%s  (Lv %d/%d)", def.Name, level, def.MaxLevel),
		Font = FONT, TextSize = 15, TextColor3 = COL.text, BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(0.65, 0, 0, 18), Position = UDim2.new(0, 0, 0, 0),
	}).Parent = row
	create("TextLabel", {
		Text = def.Description, Font = FONT_R, TextSize = 12, TextColor3 = COL.dim,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(0.65, 0, 0, 16), Position = UDim2.new(0, 0, 0, 22),
	}).Parent = row
	if maxed then
		create("TextLabel", {
			Text = "MAX", Font = FONT, TextSize = 15, TextColor3 = COL.good,
			BackgroundTransparency = 1, Size = UDim2.new(0, 100, 1, 0),
			Position = UDim2.new(1, -100, 0, 0),
		}).Parent = row
	else
		local affordable = echoes >= cost
		local buy = makeButton(tostring(cost) .. " ◈", affordable and COL.echo or COL.panel,
			UDim2.new(0, 100, 0, 34), UDim2.new(1, -100, 0.5, -17))
		buy.TextColor3 = affordable and COL.bg or COL.dim
		buy.Parent = row
		buy.Activated:Connect(function()
			Net:Get(Net.Names.BuyMetaUpgrade):FireServer(def.Id)
		end)
	end
	return row
end
local function buildHubScreen()
	local screen = create("Frame", {
		Name = "HubScreen", BackgroundColor3 = COL.bg, BackgroundTransparency = 0.15,
		Size = UDim2.new(1, 0, 1, 0), BorderSizePixel = 0, Visible = false,
	}) :: Frame
	screen.Parent = gui
	create("TextLabel", {
		Text = "Duskfall", Font = FONT_T, TextSize = 64, TextColor3 = COL.accent,
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 64), Position = UDim2.new(0, 0, 0, 14),
	}).Parent = screen
	local sub = create("TextLabel", {
		Text = "Pick a hero. Spend your Echoes. Descend.", Font = FONT_R, TextSize = 16,
		TextColor3 = COL.dim, BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 22), Position = UDim2.new(0, 0, 0, 76),
	}) :: TextLabel
	sub.Parent = screen
	local topbar = create("Frame", {
		-- below the Settings / Intro / Close row, which used to cover it
		BackgroundColor3 = COL.panel, Size = UDim2.new(0, 330, 0, 44),
		Position = UDim2.new(1, -350, 0, 68), BorderSizePixel = 0,
		}, { corner(10), pad(8) }) :: Frame
	topbar.Parent = screen
	refs.hubEchoes = create("TextLabel", {
		Text = "◈ 0 Echoes", Font = FONT, TextSize = 18, TextColor3 = COL.echo,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(0, 160, 1, 0),
	}) :: TextLabel
	refs.hubEchoes.Parent = topbar
	refs.dailyBtn = makeButton("Daily Reward", COL.gold, UDim2.new(0, 140, 1, 0), UDim2.new(1, -140, 0, 0))
	refs.dailyBtn.TextColor3 = COL.bg
	refs.dailyBtn.TextSize = 15
	refs.dailyBtn.Parent = topbar
	refs.dailyBtn.Activated:Connect(function()
		Net:Get(Net.Names.ClaimDaily):FireServer()
	end)
	-- bring friends along
	local invite = makeButton("✉  Invite friends", COL.panel2, UDim2.new(0, 140, 0, 44), UDim2.new(1, -500, 0, 68))
	invite.TextSize = 14
	invite.TextColor3 = COL.text
	invite.Parent = screen
	invite.Activated:Connect(function()
		local SocialService = game:GetService("SocialService")
		local ok, can = pcall(function() return SocialService:CanSendGameInviteAsync(Players.LocalPlayer) end)
		if ok and can then
			pcall(function() SocialService:PromptGameInvite(Players.LocalPlayer) end)
		end
	end)
	local left = create("Frame", {
		BackgroundColor3 = COL.panel, Size = UDim2.new(0, 440, 1, -200), Position = UDim2.new(0, 40, 0, 120),
		BorderSizePixel = 0,
		}, { corner(12), pad(14) }) :: Frame
	left.Parent = screen
	create("TextLabel", {
		Text = "HEROES", Font = FONT, TextSize = 20, TextColor3 = COL.accent,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(1, 0, 0, 26),
	}).Parent = left
	local classScroll = create("ScrollingFrame", {
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, -34), Position = UDim2.new(0, 0, 0, 34),
		BorderSizePixel = 0, ScrollBarThickness = 6, CanvasSize = UDim2.new(0, 0, 0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarImageColor3 = COL.accent,
		}, {
			create("UIListLayout", { Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder }),
	}) :: ScrollingFrame
	classScroll.Parent = left
	refs.classScroll = classScroll
	local right = create("Frame", {
		BackgroundColor3 = COL.panel, Size = UDim2.new(0, 440, 1, -200), Position = UDim2.new(0, 500, 0, 120),
		BorderSizePixel = 0,
		}, { corner(12), pad(14) }) :: Frame
	right.Parent = screen
	create("TextLabel", {
		Text = "FORGE  (permanent upgrades)", Font = FONT, TextSize = 20, TextColor3 = COL.echo,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(1, 0, 0, 26),
	}).Parent = right
	local metaScroll = create("ScrollingFrame", {
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, -34), Position = UDim2.new(0, 0, 0, 34),
		BorderSizePixel = 0, ScrollBarThickness = 6, CanvasSize = UDim2.new(0, 0, 0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarImageColor3 = COL.echo,
		}, {
			create("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
	}) :: ScrollingFrame
	metaScroll.Parent = right
	refs.metaScroll = metaScroll
	local bottom = create("Frame", {
		BackgroundColor3 = COL.panel, Size = UDim2.new(0, 900, 0, 56), Position = UDim2.new(0, 40, 1, -70),
		BorderSizePixel = 0,
		}, { corner(12), pad(8) }) :: Frame
	bottom.Parent = screen
	create("TextLabel", {
		Text = "Seed", Font = FONT_R, TextSize = 15, TextColor3 = COL.dim,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(0, 44, 1, 0), Position = UDim2.new(0, 4, 0, 0),
	}).Parent = bottom
	refs.seedBox = create("TextBox", {
		PlaceholderText = "random", Text = "", Font = FONT_R, TextSize = 15, TextColor3 = COL.text,
		BackgroundColor3 = COL.panel2, Size = UDim2.new(0, 106, 0, 36), Position = UDim2.new(0, 50, 0.5, -18),
		ClearTextOnFocus = false, BorderSizePixel = 0,
		}, { corner(8) }) :: TextBox
	refs.seedBox.Parent = bottom
	refs.startBtn = makeButton("▶  DESCEND", COL.accent, UDim2.new(0, 196, 0, 40), UDim2.new(1, -196, 0.5, -20))
	refs.startBtn.TextColor3 = COL.bg
	refs.startBtn.TextSize = 20
	refs.startBtn.Parent = bottom
	refs.startBtn.Activated:Connect(function()
		local classId = selectedClassId
		if not classId and lastProfile then
			for _, c in lastProfile.classes do
				if c.unlocked then classId = c.id break end
			end
		end
		if not classId then return end
		local seedText = refs.seedBox.Text
		local seed = nil
		if seedText ~= "" then
			seed = tonumber(seedText)
			if not seed then
				local h = 0
				for i = 1, #seedText do h = (h * 31 + string.byte(seedText, i)) % 2147483647 end
				seed = h
			end
		end
		local pactList = {}
		for _, p in Pacts.List do
			if selectedPacts[p.Id] then table.insert(pactList, p.Id) end
		end
		Net:Get(Net.Names.StartRun):FireServer(classId, seed, pactList)
	end)
	refs.pactsBtn = makeButton("☠  Pacts", COL.panel2, UDim2.new(0, 100, 0, 40), UDim2.new(0, 164, 0.5, -20))
	refs.pactsBtn.TextSize = 15
	refs.pactsBtn.Parent = bottom
	refs.pactsBtn.Activated:Connect(function() UIController:ShowPacts() end)
	local codexBtn = makeButton("📖  Codex", COL.panel2, UDim2.new(0, 100, 0, 40), UDim2.new(0, 268, 0.5, -20))
	codexBtn.TextSize = 15
	codexBtn.Parent = bottom
	codexBtn.Activated:Connect(function() UIController:ShowCodex() end)
	local gearBtn = makeButton("🛡  Gear", COL.panel2, UDim2.new(0, 100, 0, 40), UDim2.new(0, 372, 0.5, -20))
	gearBtn.TextSize = 15
	gearBtn.TextColor3 = COL.gold
	gearBtn.Parent = bottom
	gearBtn.Activated:Connect(function() UIController:ShowGear() end)
	local wardrobeBtn = makeButton("✦  Looks", COL.panel2, UDim2.new(0, 100, 0, 40), UDim2.new(0, 476, 0.5, -20))
	wardrobeBtn.TextSize = 15
	wardrobeBtn.TextColor3 = COL.echo
	wardrobeBtn.Parent = bottom
	wardrobeBtn.Activated:Connect(function()
		UIController:HideHub()
		UIController:ShowWardrobe()
	end)
	local storeBtn = makeButton("◆  Store", COL.panel2, UDim2.new(0, 100, 0, 40), UDim2.new(0, 580, 0.5, -20))
	storeBtn.TextSize = 15
	storeBtn.TextColor3 = Color3.fromRGB(140, 220, 255)
	storeBtn.Parent = bottom
	storeBtn.Activated:Connect(function()
		UIController:HideHub()
		Net:Get(Net.Names.StoreAction):FireServer({ op = "open" })
	end)
	refs.hubScreen = screen
	local closeBtn = create("TextButton", {
		Text = "×  Close", Font = FONT, TextSize = 18, TextColor3 = COL.text,
		BackgroundColor3 = COL.panel2, Size = UDim2.new(0, 130, 0, 40),
		Position = UDim2.new(1, -150, 0, 20), BorderSizePixel = 0, ZIndex = 20,
		}, { corner(8) }) :: TextButton
	closeBtn.Activated:Connect(function() UIController:HideHub() end)
	closeBtn.Parent = screen
	local settingsBtn = create("TextButton", {
		Text = "Settings", Font = FONT, TextSize = 16, TextColor3 = COL.text,
		BackgroundColor3 = COL.panel2, Size = UDim2.new(0, 110, 0, 40),
		Position = UDim2.new(1, -390, 0, 20), BorderSizePixel = 0, ZIndex = 20,
		}, { corner(8) }) :: TextButton
	settingsBtn.Activated:Connect(function() UIController:ShowSettings() end)
	settingsBtn.Parent = screen
	local introBtn = create("TextButton", {
		Text = "▶  Intro", Font = FONT, TextSize = 16, TextColor3 = COL.dim,
		BackgroundColor3 = COL.panel2, Size = UDim2.new(0, 110, 0, 40),
		Position = UDim2.new(1, -270, 0, 20), BorderSizePixel = 0, ZIndex = 20,
		}, { corner(8) }) :: TextButton
	introBtn.Activated:Connect(function()
		local intro = ctx and ctx.intro
		if not intro or intro:IsPlaying() then return end
		UIController:HideHub()
		task.spawn(function() intro:Play() end)
	end)
	introBtn.Parent = screen
	-- the Daily Descent card, in the open space right of the Forge
	refs.dailyBtn = create("TextButton", {
		Text = "", AutoButtonColor = true, BackgroundColor3 = COL.panel,
		Size = UDim2.new(0, 300, 0, 92), Position = UDim2.new(0, 960, 0, 120), BorderSizePixel = 0, ZIndex = 20,
		}, { corner(12), pad(12), create("UIStroke", { Color = COL.gold, Thickness = 1.5, Transparency = 0.2 }) }) :: TextButton
	create("TextLabel", {
		Text = "☀  DAILY DESCENT", Font = FONT, TextSize = 18, TextColor3 = COL.gold, BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 0, 22), ZIndex = 21,
	}).Parent = refs.dailyBtn
	refs.dailyCardLine = create("TextLabel", {
		Text = "Same dungeon for everyone today.", Font = FONT_R, TextSize = 14, TextColor3 = COL.text,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true, RichText = true,
		Size = UDim2.new(1, 0, 1, -26), Position = UDim2.new(0, 0, 0, 26), ZIndex = 21,
	}) :: TextLabel
	refs.dailyCardLine.Parent = refs.dailyBtn
	refs.dailyBtn.Activated:Connect(function() UIController:ShowDaily() end)
	refs.dailyBtn.Parent = screen
end
function UIController:RefreshHub(profile)
	if not lastProfile and profile and UIController.ApplySettings then UIController.ApplySettings(profile.settings) end
	lastProfile = profile
	if refs.gearOverlay and refs.gearOverlay.Visible then task.defer(function() UIController:ShowGear() end) end
	if refs.wardrobeOverlay and refs.wardrobeOverlay.Visible then task.defer(function() UIController:ShowWardrobe() end) end
	if not selectedClassId and profile.selectedClass then selectedClassId = profile.selectedClass end
	if refs.armoryOverlay and refs.armoryOverlay.Visible and refs.armoryClass then
		for _, c in profile.classes do
			if c.id == refs.armoryClass then UIController:ShowArmory(c) end
		end
	end
	if not refs.classScroll then return end
	refs.hubEchoes.Text = string.format("◈ %s Echoes", Util.abbreviate(profile.echoes))
	if refs.dailyCardLine and profile.daily then
		local pact = Pacts.ById[profile.daily.pact]
		refs.dailyCardLine.Text = (profile.daily.played and ("Ranked run done%s · practice open"):format(
			profile.daily.best and (" (floor " .. profile.daily.best .. ")") or "")
		or '<font color="#F2C868">Ranked attempt ready · ×2 Echoes</font>')
		.. "\nTwist: " .. (pact and pact.Name or "?")
	end
	for _, child in refs.classScroll:GetChildren() do
		if child:IsA("Frame") then child:Destroy() end
	end
	local order = 0
	for _, c in profile.classes do
		order += 1
		local card = buildClassCard(c, c.unlocked, function(id)
			selectedClassId = id
			Net:Get(Net.Names.SelectHero):FireServer(id)
			UIController:HideHub()
		end)
		card.LayoutOrder = order
		card.Parent = refs.classScroll
	end
	for _, child in refs.metaScroll:GetChildren() do
		if child:IsA("Frame") then child:Destroy() end
	end
	order = 0
	for _, def in MetaShop.getOrdered() do
		order += 1
		local level = (profile.metaLevels and profile.metaLevels[def.Id]) or 0
		local row = buildMetaRow(def, level, profile.echoes)
		row.LayoutOrder = order
		row.Parent = refs.metaScroll
	end
end
function UIController:ShowHub()
	if refs.hubScreen then refs.hubScreen.Visible = true end
	if refs.hud then refs.hud.Visible = false end
	if refs.mapCanvas then
		for _, c in refs.mapCanvas:GetChildren() do
			if c:IsA("Frame") then c:Destroy() end
		end
	end
	ctx.state.inRun = false
end
function UIController:HideHub()
	if refs.hubScreen then refs.hubScreen.Visible = false end
	if refs.hud then refs.hud.Visible = false end
	ctx.state.inRun = false
end
function UIController:ShowRespawnChoice()
	if refs.respawnOverlay then refs.respawnOverlay:Destroy() end
	local overlay = create("Frame", {
		Name = "RespawnOverlay", BackgroundColor3 = COL.bg, BackgroundTransparency = 0.25,
		Size = UDim2.new(1, 0, 1, 0), BorderSizePixel = 0, ZIndex = 30,
	}) :: Frame
	overlay.Parent = gui
	create("TextLabel", {
		Text = "You fell.", Font = FONT, TextSize = 40, TextColor3 = COL.text,
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 50), Position = UDim2.new(0, 0, 0.32, 0), ZIndex = 31,
	}).Parent = overlay
	create("TextLabel", {
		Text = "Back to the castle to regroup.", Font = FONT_R, TextSize = 20, TextColor3 = COL.dim,
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 30), Position = UDim2.new(0, 0, 0.32, 56), ZIndex = 31,
	}).Parent = overlay
	local function choiceBtn(text, color, xoff, choice)
		local b = create("TextButton", {
			Text = text, Font = FONT, TextSize = 22, TextColor3 = COL.bg,
			BackgroundColor3 = color, Size = UDim2.new(0, 240, 0, 64),
			Position = UDim2.new(0.5, xoff, 0.5, 20), BorderSizePixel = 0, ZIndex = 31,
			}, { corner(12) }) :: TextButton
		b.Activated:Connect(function()
			Net:Get(Net.Names.RespawnChoice):FireServer(choice)
			overlay:Destroy()
		end)
		b.Parent = overlay
	end
	choiceBtn("⌂  The Castle", COL.echo, -120, "castle")
	refs.respawnOverlay = overlay
end
-- the last door of the descent: claim the victory, or go on into the endless dark
function UIController:ShowDawnChoice(d)
	if refs.dawnOverlay then refs.dawnOverlay:Destroy() end
	local overlay = create("Frame", {
		Name = "DawnOverlay", BackgroundColor3 = Color3.fromRGB(30, 20, 12), BackgroundTransparency = 0.08,
		Size = UDim2.new(1, 0, 1, 0), BorderSizePixel = 0, ZIndex = 30,
	}) :: Frame
	overlay.Parent = gui
	create("TextLabel", {
		Text = "DAWN", Font = Theme.Fonts.Title, TextSize = 64, TextColor3 = COL.gold,
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 70), Position = UDim2.new(0, 0, 0.26, 0), ZIndex = 31,
	}).Parent = overlay
	create("TextLabel", {
		Text = "The Nightmare is slain and the last door stands open.\nStep out into the light and claim your victory, or descend beyond, where the dark only deepens.",
		Font = FONT_R, TextSize = 19, TextColor3 = COL.text, TextWrapped = true,
		BackgroundTransparency = 1, Size = UDim2.new(0.8, 0, 0, 60), Position = UDim2.new(0.1, 0, 0.26, 78), ZIndex = 31,
	}).Parent = overlay
	local function choiceBtn(text, color, xoff, choice)
		local b = create("TextButton", {
			Text = text, Font = FONT, TextSize = 22, TextColor3 = COL.bg,
			BackgroundColor3 = color, Size = UDim2.new(0, 260, 0, 64),
			Position = UDim2.new(0.5, xoff, 0.5, 40), BorderSizePixel = 0, ZIndex = 31,
			}, { corner(12) }) :: TextButton
		b.Activated:Connect(function()
			Net:Get(Net.Names.DawnChoice):FireServer(choice)
			overlay:Destroy()
			refs.dawnOverlay = nil
		end)
		b.Parent = overlay
	end
	choiceBtn("☀  Claim victory", COL.gold, -280, "victory")
	choiceBtn("▼  Descend beyond", COL.echo, 20, "endless")
	refs.dawnOverlay = overlay
end
function UIController:EnterCastle()
	UIController:HideHub()
end
local function bar(parent, name, color, posY)
	local holder = create("Frame", {
		BackgroundColor3 = COL.panel2, Size = UDim2.new(1, 0, 0, 22), Position = UDim2.new(0, 0, 0, posY),
		BorderSizePixel = 0,
		}, { corner(6) }) :: Frame
	holder.Parent = parent
	create("UIStroke", { Color = Color3.new(0, 0, 0), Thickness = 1, Transparency = 0.4 }).Parent = holder
	local fill = create("Frame", {
		Name = "Fill", BackgroundColor3 = color, Size = UDim2.new(1, 0, 1, 0), BorderSizePixel = 0,
		}, { corner(6),
			-- a glossy fill: bright along the top, deeper at the foot
			create("UIGradient", { Rotation = 90, Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)),
				ColorSequenceKeypoint.new(0.45, Color3.fromRGB(225, 225, 225)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(150, 150, 150)),
			}) }) }) :: Frame
	fill.Parent = holder
	-- a thin shine along the top of the bar
	create("Frame", {
		Name = "Shine", BackgroundColor3 = Color3.new(1, 1, 1), BackgroundTransparency = 0.78, BorderSizePixel = 0,
		Size = UDim2.new(1, -6, 0, 3), Position = UDim2.new(0, 3, 0, 2), ZIndex = 1,
		}, { corner(2) }).Parent = fill
	local label = create("TextLabel", {
		Name = "Label", Text = "", Font = FONT, TextSize = 13, TextColor3 = COL.text,
		TextStrokeColor3 = Color3.new(0, 0, 0), TextStrokeTransparency = 0.5,
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, 0), ZIndex = 2,
	}) :: TextLabel
	label.Parent = holder
	return fill, label
end
-- each skill's symbol on the action bar
local ABILITY_GLYPH = {
	Whirlwind = "burst", Meteor = "star", Dash = "dash", Shadowstep = "ghost", ["Frost Nova"] = "orb",
	["Skullsplitter Leap"] = "axe", ["Thousand Cuts"] = "dagger", ["Fan the Hammer"] = "cannon",
	["Soul Harvest"] = "claw", Thunderstorm = "bolt",
}
-- (re)draw the icon in an action-bar slot when its skill changes
local function setSlotIcon(slot: GuiObject, abilityName: string?, color: Color3)
	local key = abilityName or ""
	if slot:GetAttribute("IconFor") == key then return end
	slot:SetAttribute("IconFor", key)
	local old = slot:FindFirstChild("SlotIcon")
	if old then old:Destroy() end
	if key == "" then return end
	local IconFactory = require(script.Parent.IconFactory)
	local size = math.floor(slot.Size.X.Offset - 10)
	local ic = IconFactory.make(ABILITY_GLYPH[key] or "rune", {
		size = size, color = color, rarity = "Epic", anchor = Vector2.new(0.5, 0.5),
		position = UDim2.fromScale(0.5, 0.5), parent = slot, zIndex = 1,
	})
	ic.Name = "SlotIcon"
end
local function buildHUD()
	local hud = create("Frame", {
		Name = "HUD", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, 0), Visible = false,
	}) :: Frame
	hud.Parent = gui
	local vitals = create("Frame", {
		BackgroundColor3 = COL.panel, BackgroundTransparency = 0.15,
		-- starts below Roblox's top-bar buttons (the gui ignores the inset)
		Size = UDim2.new(0, 300, 0, 118), Position = UDim2.new(0, 20, 0, 64), BorderSizePixel = 0,
		}, { corner(10), pad(10), edge() }) :: Frame
	vitals.Parent = hud
	refs.levelLabel = create("TextLabel", {
		Text = "Lv 1  •  Warrior", Font = FONT, TextSize = 15, TextColor3 = COL.text,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(1, 0, 0, 18), Position = UDim2.new(0, 0, 0, 0),
	}) :: TextLabel
	refs.levelLabel.Parent = vitals
	refs.hpFill, refs.hpLabel = bar(vitals, "hp", COL.hp, 24)
	refs.mpFill, refs.mpLabel = bar(vitals, "mp", COL.mp, 50)
	refs.xpFill, refs.xpLabel = bar(vitals, "xp", COL.xp, 76)
	local stats = create("Frame", {
		BackgroundColor3 = COL.panel, BackgroundTransparency = 0.15,
		Size = UDim2.new(0, 240, 0, 92), Position = UDim2.new(1, -260, 0, 20), BorderSizePixel = 0,
		}, { corner(10), pad(10), edge(),
			create("UIListLayout", { Padding = UDim.new(0, 4) }),
	}) :: Frame
	stats.Parent = hud
	refs.floorLabel = create("TextLabel", {
		Text = "Floor 1", Font = FONT_H, TextSize = 17, TextColor3 = COL.accent, TextTruncate = Enum.TextTruncate.AtEnd,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 0, 22),
	}) :: TextLabel
	refs.floorLabel.Parent = stats
	refs.goldLabel = create("TextLabel", {
		Text = "● 0 Gold", Font = FONT_R, TextSize = 15, TextColor3 = COL.gold,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 0, 18),
	}) :: TextLabel
	refs.goldLabel.Parent = stats
	refs.enemiesLabel = create("TextLabel", {
		Text = "Enemies: 0", Font = FONT_R, TextSize = 15, TextColor3 = COL.text,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 0, 18),
	}) :: TextLabel
	refs.enemiesLabel.Parent = stats
	refs.seedLabel = create("TextLabel", {
		Text = "Seed: 0", Font = FONT_R, TextSize = 12, TextColor3 = COL.dim,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 0, 16),
	}) :: TextLabel
	refs.seedLabel.Parent = stats
	local slotSize = 70
	local abilityHolder = create("Frame", {
		BackgroundColor3 = COL.panel, BackgroundTransparency = 0.1,
		Size = UDim2.new(0, slotSize, 0, slotSize),
		Position = UDim2.new(0.5, -slotSize / 2, 1, -slotSize - 16), BorderSizePixel = 0,
		}, { corner(8), create("UIStroke", { Color = COL.accent, Thickness = 2, Transparency = 0.15 }) }) :: Frame
	abilityHolder.Parent = hud
	refs.abilityHolder = abilityHolder
	-- learned abilities (Soul Tree), to the left of the hero's own: R, then T
	refs.extraSlots = {}
	for k, key in { "R", "T" } do
		local size = 54
		local f = create("Frame", {
			BackgroundColor3 = COL.panel, BackgroundTransparency = 0.1, Visible = false,
			Size = UDim2.new(0, size, 0, size),
			Position = UDim2.new(0.5, -slotSize / 2 - 10 - k * size - (k - 1) * 8, 1, -size - 16), BorderSizePixel = 0,
			}, { corner(8), create("UIStroke", { Color = COL.echo, Thickness = 2, Transparency = 0.2 }) }) :: Frame
		local name = create("TextLabel", {
			Text = "", Font = FONT, TextSize = 11, TextColor3 = COL.text, BackgroundTransparency = 1,
			TextStrokeColor3 = Color3.new(0, 0, 0), TextStrokeTransparency = 0.4,
			TextScaled = true, Size = UDim2.new(0, 96, 0, 14), Position = UDim2.new(0.5, -48, 0, -17), ZIndex = 3,
			}, { create("UITextSizeConstraint", { MaxTextSize = 11, MinTextSize = 7 }) }) :: TextLabel
		name.Parent = f
		create("TextLabel", {
			Text = key, Font = FONT, TextSize = 12, TextColor3 = COL.text, BackgroundTransparency = 1,
			TextStrokeColor3 = Color3.new(0, 0, 0), TextStrokeTransparency = 0.3,
			TextXAlignment = Enum.TextXAlignment.Right, TextYAlignment = Enum.TextYAlignment.Bottom,
			Size = UDim2.new(1, -4, 1, -2), ZIndex = 3,
		}).Parent = f
		local cd = create("Frame", {
			BackgroundColor3 = Color3.fromRGB(0, 0, 0), BackgroundTransparency = 0.45,
			Size = UDim2.new(1, 0, 0, 0), BorderSizePixel = 0, ZIndex = 2,
			}, { corner(8) }) :: Frame
		cd.Parent = f
		f.Parent = hud
		refs.extraSlots[k + 1] = { frame = f, name = name, cd = cd, nextReady = 0, total = 6 }
	end
	-- dodge-roll readiness, beside the ability
	local rollPip = create("Frame", {
		BackgroundColor3 = COL.panel, BackgroundTransparency = 0.1,
		Size = UDim2.new(0, 44, 0, 44),
		Position = UDim2.new(0.5, slotSize / 2 + 10, 1, -44 - 16), BorderSizePixel = 0,
		}, { corner(22), create("UIStroke", { Color = COL.echo, Thickness = 2, Transparency = 0.15 }) }) :: Frame
	rollPip.Parent = hud
	refs.rollPip = rollPip
	do
		local IconFactory = require(script.Parent.IconFactory)
		local ic = IconFactory.make("wing", { size = 30, color = COL.echo, rarity = "Rare", anchor = Vector2.new(0.5, 0.5),
			position = UDim2.new(0.5, 0, 0.5, -3), parent = rollPip, zIndex = 1 })
		create("UICorner", { CornerRadius = UDim.new(1, 0) }).Parent = ic
	end
	refs.rollLabel = create("TextLabel", {
		Text = "Roll", Font = FONT, TextSize = 12, TextColor3 = COL.text, Visible = false,
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 16), Position = UDim2.new(0, 0, 0.5, -12), ZIndex = 3,
	}) :: TextLabel
	refs.rollLabel.Parent = rollPip
	refs.rollKey = create("TextLabel", {
		Text = "Shift", Font = FONT, TextSize = 10, TextColor3 = COL.text,
		TextStrokeColor3 = Color3.new(0, 0, 0), TextStrokeTransparency = 0.3,
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 12), Position = UDim2.new(0, 0, 1, -13), ZIndex = 3,
	}) :: TextLabel
	refs.rollKey.Parent = rollPip
	refs.rollCD = create("Frame", {
		BackgroundColor3 = Color3.fromRGB(0, 0, 0), BackgroundTransparency = 0.45,
		Size = UDim2.new(1, 0, 0, 0), BorderSizePixel = 0, ZIndex = 2,
		}, { corner(22) }) :: Frame
	refs.rollCD.Parent = rollPip
	-- long names ("Thunderstorm", "Skullsplitter Leap") shrink to fit the slot
	refs.abilityName = create("TextLabel", {
		Text = "Ability", Font = FONT, TextSize = 12, TextColor3 = COL.text,
		TextStrokeColor3 = Color3.new(0, 0, 0), TextStrokeTransparency = 0.4,
		BackgroundTransparency = 1, TextWrapped = false, TextScaled = true,
		-- the name sits above the slot; the icon fills it
		Size = UDim2.new(0, 130, 0, 16), Position = UDim2.new(0.5, -65, 0, -20), ZIndex = 3,
		}, { create("UITextSizeConstraint", { MaxTextSize = 13, MinTextSize = 8 }) }) :: TextLabel
	refs.abilityName.Parent = abilityHolder
	refs.abilityKey = create("TextLabel", {
		Text = "Q", Font = FONT, TextSize = 13, TextColor3 = COL.text,
		TextStrokeColor3 = Color3.new(0, 0, 0), TextStrokeTransparency = 0.3,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Right,
		TextYAlignment = Enum.TextYAlignment.Bottom,
		Size = UDim2.new(1, -4, 1, -2), Position = UDim2.new(0, 0, 0, 0), ZIndex = 3,
	}) :: TextLabel
	refs.abilityKey.Parent = abilityHolder
	refs.abilityCD = create("Frame", {
		BackgroundColor3 = Color3.fromRGB(0, 0, 0), BackgroundTransparency = 0.45,
		Size = UDim2.new(1, 0, 0, 0), Position = UDim2.new(0, 0, 0, 0),
		AnchorPoint = Vector2.new(0, 0), BorderSizePixel = 0, ZIndex = 2,
		}, { corner(8) }) :: Frame
	refs.abilityCD.Parent = abilityHolder
	local castBtn = create("TextButton", {
		Text = "", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, 0), ZIndex = 4,
	}) :: TextButton
	castBtn.Parent = abilityHolder
	castBtn.Activated:Connect(function()
		Net:Get(Net.Names.RequestAbility):FireServer()
		UIController:StartAbilityCooldown()
	end)
	refs.weaponLabel = create("TextLabel", {
		Text = "", Font = FONT_R, TextSize = 14, TextColor3 = COL.dim,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(0, 300, 0, 20), Position = UDim2.new(0, 24, 1, -40),
	}) :: TextLabel
	refs.weaponLabel.Parent = hud
	refs.buildLabel = create("TextLabel", {
		Text = "", Font = FONT, TextSize = 13, TextColor3 = COL.dim, RichText = true,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(0, 520, 0, 18), Position = UDim2.new(0, 24, 1, -62),
	}) :: TextLabel
	refs.buildLabel.Parent = hud
	refs.buildRow = create("Frame", {
		Name = "BuildRow", BackgroundTransparency = 1,
		Size = UDim2.new(0, 640, 0, 34), Position = UDim2.new(0, 24, 1, -100), ZIndex = 6,
		}, { create("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }) })
	refs.buildRow.Parent = hud
	local quests = create("Frame", {
		BackgroundColor3 = COL.panel, BackgroundTransparency = 0.25,
		Size = UDim2.new(0, 300, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
		Position = UDim2.new(0, 20, 0, 194), BorderSizePixel = 0,
		}, { corner(10), pad(10), edge(),
			create("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }),
	}) :: Frame
	quests.Parent = hud
	refs.questPanel = quests
	create("TextLabel", {
		Text = "Quests", Font = FONT_H, TextSize = 15, TextColor3 = COL.gold,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 0, 16),
		LayoutOrder = 0,
	}).Parent = quests
	refs.questList = quests
	local mapPanel = create("Frame", {
		Name = "Minimap", BackgroundColor3 = COL.panel, BackgroundTransparency = 0.2,
		Size = UDim2.new(0, 240, 0, 220), Position = UDim2.new(1, -260, 0, 124), BorderSizePixel = 0,
		}, { corner(10), pad(8), edge() }) :: Frame
	mapPanel.Parent = hud
	create("TextLabel", {
		Text = "Map", Font = FONT_H, TextSize = 14, TextColor3 = COL.accent,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(1, 0, 0, 14),
	}).Parent = mapPanel
	local mapCanvas = create("Frame", {
		Name = "Canvas", BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 1, -16), Position = UDim2.new(0, 0, 0, 16),
	}) :: Frame
	mapCanvas.Parent = mapPanel
	refs.mapCanvas = mapCanvas
	refs.hud = hud
	if refs.fitHud then refs.fitHud() end
end
local MAP_CELL = 34
local MAP_GAP = 5
local ROOM_ICON = { shop = "$", treasure = "▣", altar = "♦", chance = "?", pact = "♥", cursed = "☠", trial = "⚔" }
function UIController:UpdateMinimap(d)
	if not refs.mapCanvas then return end
	-- clear everything, the "you are here" marker included (it is a
	-- TextLabel, and leaving it left a trail of dots across the map)
	for _, c in refs.mapCanvas:GetChildren() do
		if c:IsA("GuiObject") then c:Destroy() end
	end
	refs.mapCursor = nil
	refs.mapCurrentPos = nil
	local cells = d.cells or {}
	if #cells == 0 then return end
	local minX, maxX, minY, maxY = math.huge, -math.huge, math.huge, -math.huge
	for _, c in cells do
		minX = math.min(minX, c.gx); maxX = math.max(maxX, c.gx)
		minY = math.min(minY, c.gy); maxY = math.max(maxY, c.gy)
	end
	local spanX = (maxX - minX)
	local spanY = (maxY - minY)
	local cw = refs.mapCanvas.AbsoluteSize.X
	local ch = refs.mapCanvas.AbsoluteSize.Y
	if cw < 1 then cw = 224 end
	if ch < 1 then ch = 188 end
	-- shrink cells so wide floors still fit the panel
	local step = math.min(MAP_CELL + MAP_GAP, cw / (spanX + 1), ch / (spanY + 1))
	local cellSize = math.floor(step * MAP_CELL / (MAP_CELL + MAP_GAP))
	local originX = cw / 2 - (spanX * step) / 2 - cellSize / 2
	local originY = ch / 2 - (spanY * step) / 2 - cellSize / 2
	for _, c in cells do
		local color = COL.panel2
		if c.current then color = COL.accent
		elseif c.isExit then color = COL.gold
		elseif c.isSpawn then color = COL.echo
		elseif c.roomType == "shop" then color = COL.gold
		elseif c.roomType == "treasure" then color = Color3.fromRGB(120, 230, 255)
		elseif c.roomType == "altar" then color = Color3.fromRGB(190, 110, 255)
		elseif c.roomType == "chance" then color = Color3.fromRGB(255, 200, 80)
		elseif c.roomType == "pact" then color = Color3.fromRGB(220, 40, 60)
		elseif c.roomType == "cursed" then color = Color3.fromRGB(150, 60, 255)
		elseif c.roomType == "trial" then color = Color3.fromRGB(255, 110, 50)
		elseif c.cleared then color = COL.good end
		local px = originX + (c.gx - minX) * step
		local py = originY + (maxY - c.gy) * step
		local cell = create("Frame", {
			BackgroundColor3 = color, BorderSizePixel = 0,
			Size = UDim2.new(0, cellSize, 0, cellSize),
			Position = UDim2.new(0, px, 0, py),
			}, { corner(4) }) :: Frame
		cell.BackgroundTransparency = c.current and 0 or (c.known and 0.72 or 0.25)
		cell.Parent = refs.mapCanvas
		local icon = ROOM_ICON[c.roomType]
		if icon then
			create("TextLabel", {
				Text = icon, Font = FONT, TextSize = 15, TextColor3 = COL.bg,
				BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, 0), ZIndex = 2,
			}).Parent = cell
		elseif c.isExit then
			create("TextLabel", {
				Text = "↓", Font = FONT, TextSize = 16, TextColor3 = COL.bg,
				BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, 0), ZIndex = 2,
			}).Parent = cell
		end
		if c.current then
			refs.mapCurrentPos = Vector2.new(px + cellSize / 2, py + cellSize / 2)
		end
	end
	if refs.mapCurrentPos then
		local cursor = create("TextLabel", {
			Name = "Cursor", Text = "◉", Font = FONT, TextSize = 16, TextColor3 = COL.text,
			BackgroundTransparency = 1, Size = UDim2.new(0, 16, 0, 16),
			Position = UDim2.new(0, refs.mapCurrentPos.X - 8, 0, refs.mapCurrentPos.Y - 8),
			ZIndex = 5,
		}) :: TextLabel
		cursor.Parent = refs.mapCanvas
		refs.mapCursor = cursor
	end
end
function UIController:UpdateHUD(d)
	if not refs.hud then return end
	if refs.runEnd and refs.runEnd.Visible then return end
	if ctx.state.inRun == false then
		ctx.state.inRun = true
		refs.hud.Visible = true
		if refs.hubScreen then refs.hubScreen.Visible = false end
		if refs.runEnd then refs.runEnd.Visible = false end
		-- in the dungeon now: the story and the hero pick are over
		if ctx.intro and ctx.intro:IsPlaying() then ctx.intro:Stop() end
		if refs.heroPick then refs.heroPick:Destroy(); refs.heroPick = nil end
	end
	local className = (Classes[d.classId] or {}).Name or d.classId
	refs.levelLabel.Text = string.format("Lv %d  •  %s", d.level, className)
	local hpRatio = d.maxHealth > 0 and (d.health / d.maxHealth) or 0
	refs.hpFill.Size = UDim2.new(math.clamp(hpRatio, 0, 1), 0, 1, 0)
	refs.hpLabel.Text = string.format("%d / %d", d.health, d.maxHealth)
	if refs.mpFill then
		local mpRatio = (d.maxMana and d.maxMana > 0) and (d.mana / d.maxMana) or 0
		refs.mpFill.Size = UDim2.new(math.clamp(mpRatio, 0, 1), 0, 1, 0)
		refs.mpLabel.Text = string.format("%d / %d", d.mana or 0, d.maxMana or 0)
	end
	local xpRatio = d.xpToNext > 0 and (d.xp / d.xpToNext) or 0
	refs.xpFill.Size = UDim2.new(math.clamp(xpRatio, 0, 1), 0, 1, 0)
	refs.xpLabel.Text = string.format("XP  %d / %d", d.xp, d.xpToNext)
	local final = GameConfig.FinalFloor
	refs.floorLabel.Text = d.floor > final and string.format("Floor %d  ·  Beyond the Dusk", d.floor)
		or string.format("Floor %d / %d  ·  %s", d.floor, final, Theme.biomeFor(d.floor).Name)
	refs.goldLabel.Text = string.format("● %s Gold", Util.abbreviate(d.gold))
	refs.enemiesLabel.Text = "Enemies: " .. tostring(d.enemiesRemaining or 0)
	ctx.enemiesRemaining = d.enemiesRemaining or 0
	ctx.floor = d.floor
	refs.seedLabel.Text = "Seed: " .. tostring(d.seed)
	refs.weaponLabel.RichText = true
	refs.lastWeapon = { name = d.weaponName or "", rarity = d.weaponRarity or "Common" }
	refs.lastBoons = d.boons or refs.lastBoons
	refs.lastBuild = d.build or refs.lastBuild
	-- redraw an open build overlay only when the boons actually changed
	if refs.buildOverlay and refs.buildOverlay.Visible and d.boons then
		local parts = {}
		for id, n in d.boons do table.insert(parts, tostring(id) .. "=" .. tostring(n)) end
		table.sort(parts)
		local key = table.concat(parts, ",")
		if refs.buildOverlayKey ~= key then
			refs.buildOverlayKey = key
			UIController:ShowBuild()
		end
	end
	UIController:RefreshControlHints()
	-- the build so far: tags held, strongest first, set bonuses lit
	if d.build then
		local list = {}
		for tag, n in d.build do table.insert(list, { tag = tag, n = n }) end
		table.sort(list, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.tag < b.tag end)
		local parts = {}
		-- one icon chip per set colour: count toward the next bonus, gold when lit
		local key = ""
		for _, e in list do key ..= e.tag .. e.n end
		if refs.buildRow and refs.buildKey ~= key then
			refs.buildKey = key
			for _, c in refs.buildRow:GetChildren() do if c:IsA("Frame") then c:Destroy() end end
			local IconFactory = require(script.Parent.IconFactory)
			for i, e in list do
				local set = Upgrades.Sets[e.tag]
				local color = set and set.Color or COL.dim
				local nextT = Upgrades.nextThreshold(e.n)
				local chip = create("Frame", {
					BackgroundColor3 = COL.panel, BackgroundTransparency = 0.25, BorderSizePixel = 0,
					Size = UDim2.new(0, 74, 0, 34), LayoutOrder = i, ZIndex = 6,
					}, { corner(8), create("UIStroke", { Color = color, Thickness = e.n >= 4 and 2 or 1, Transparency = e.n >= 4 and 0 or 0.6 }) })
				IconFactory.make(IconFactory.TAG[e.tag] or "question", {
					size = 28, color = color, rarity = e.n >= 4 and "Legendary" or e.n >= 3 and "Rare" or "Common",
					position = UDim2.new(0, 3, 0.5, 0), anchor = Vector2.new(0, 0.5), parent = chip, zIndex = 7,
				})
				create("TextLabel", {
					Text = nextT and ("%d/%d"):format(e.n, nextT) or "✓", Font = FONT, TextSize = 14,
					TextColor3 = e.n >= 4 and color or COL.text, BackgroundTransparency = 1,
					TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, -36, 1, 0), Position = UDim2.new(0, 36, 0, 0), ZIndex = 7,
				}).Parent = chip
				local hit = create("TextButton", { Text = "", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, 0), ZIndex = 8 }) :: TextButton
				hit.Parent = chip
				hit.Activated:Connect(function() UIController:ShowBuild() end)
				chip.Parent = refs.buildRow
			end
		end
		-- the weapon's evolution: how close the matching set is
		local evo = d.evolution
		refs.lastEvolution = evo
		if evo and evo.into then
			local set = Upgrades.Sets[evo.set]
			local hex = set and set.Color:ToHex() or "E6B85C"
			table.insert(parts, ('<font color="#E6B85C">EVOLVE</font> <font color="#%s">%s %d/%d</font> <font color="#E6B85C">→ %s</font>'):format(hex, string.upper(evo.set), math.min(evo.have, evo.need), evo.need, evo.into))
		end
		refs.buildLabel.Text = table.concat(parts, "  ·  ")
	end
	refs.abilityName.Text = d.abilityName or "Ability"
	setSlotIcon(refs.abilityHolder, d.abilityName, COL.accent)
	refs.abilityCooldownTotal = d.abilityCooldown or 6
	ctx.extraKnown = {}
	for slot, s in refs.extraSlots or {} do
		local known = nil
		for _, e in d.extraAbilities or {} do
			if e.slot == slot then known = e end
		end
		-- on touch the Skill 2 / Skill 3 buttons show these instead
		local touchNow = ctx.preferredInput and ctx.preferredInput() == Enum.PreferredInput.Touch
		s.frame.Visible = known ~= nil and not touchNow
		s.name.Text = known and known.name or ""
		setSlotIcon(s.frame, known and known.name, COL.echo)
		ctx.extraKnown[slot] = known ~= nil
	end
	if not refs.potionBar then
		local bar = create("Frame", {
			Name = "PotionBar", BackgroundTransparency = 1,
			Size = UDim2.new(0, 5 * 52, 0, 60), AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, 16, 1, -120), ZIndex = 8,
		})
		bar.Parent = refs.hud
		bar.Visible = false -- potions are gone from the game
		refs.potionBar = bar
		UIController:RefreshControlHints()
	end
	for _, c in refs.potionBar:GetChildren() do
		if c:IsA("Frame") or c:IsA("TextLabel") then c:Destroy() end
	end
	local potions = d.potions or {}
	ctx.potions = potions
	for i = 1, 5 do
		local slot = create("Frame", {
			Name = "PotionSlot", BackgroundColor3 = COL.panel2,
			BackgroundTransparency = potions[i] and 0 or 0.55,
			Size = UDim2.new(0, 46, 0, 46), Position = UDim2.new(0, (i-1)*52, 0, 8), ZIndex = 8,
			}, { corner(8) })
		slot.Parent = refs.potionBar
		if potions[i] then
			local fill = create("Frame", {
				BackgroundColor3 = potions[i].color or Color3.fromRGB(220, 80, 80),
				Size = UDim2.new(1, -10, 1, -10), Position = UDim2.new(0, 5, 0, 5), ZIndex = 9,
				}, { corner(6) })
			fill.Parent = slot
		end
		create("TextLabel", {
			Text = tostring(i), Font = FONT, TextSize = 14,
			TextColor3 = potions[i] and COL.text or COL.dim, BackgroundTransparency = 1,
			Size = UDim2.new(0, 14, 0, 14), Position = UDim2.new(0, 3, 0, 1), ZIndex = 10,
		}).Parent = slot
		if potions[i] then
			local tap = create("TextButton", {
				Text = "", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, 0), ZIndex = 11,
			}) :: TextButton
			tap.Parent = slot
			tap.Activated:Connect(function()
				if ctx.usePotion then ctx.usePotion(i) end
			end)
		end
	end
end
function UIController:UpdateQuests(list)
	if not refs.questList then return end
	for _, child in refs.questList:GetChildren() do
		if child:IsA("Frame") then child:Destroy() end
	end
	-- only the three closest to done, each with a progress bar: the full
	-- list lives in the castle and crowded the screen mid-fight
	local open = {}
	for _, q in list do
		if q.active and not q.completed then table.insert(open, q) end
	end
	table.sort(open, function(a, b)
		return (a.progress / math.max(a.target, 1)) > (b.progress / math.max(b.target, 1))
	end)
	for order = 1, math.min(3, #open) do
		local q = open[order]
		local frac = math.clamp(q.progress / math.max(q.target, 1), 0, 1)
		local row = create("Frame", {
			BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 30), LayoutOrder = order,
		}) :: Frame
		create("TextLabel", {
			Text = q.name, Font = FONT, TextSize = 13, TextColor3 = COL.text, TextTruncate = Enum.TextTruncate.AtEnd,
			BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
			Size = UDim2.new(1, -64, 0, 16),
		}).Parent = row
		create("TextLabel", {
			Text = string.format("%d/%d", q.progress, q.target), Font = FONT, TextSize = 11, TextColor3 = COL.gold,
			BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Right,
			Size = UDim2.new(0, 64, 0, 16), Position = UDim2.new(1, -64, 0, 0),
		}).Parent = row
		local track = create("Frame", {
			BackgroundColor3 = COL.bg, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 5), Position = UDim2.new(0, 0, 0, 20),
			}, { corner(3) })
		track.Parent = row
		create("Frame", {
			BackgroundColor3 = COL.gold, BorderSizePixel = 0, Size = UDim2.new(frac, 0, 1, 0),
			}, { corner(3) }).Parent = track
		row.Parent = refs.questList
	end
end
function UIController:OnFloorChanged(d)
	-- a new floor means a run is on: never leave the last run's summary up
	if refs.runEnd then refs.runEnd.Visible = false end
	if d.isBoss then
		self:Toast("⚔  BOSS FLOOR " .. tostring(d.floor) .. "  ⚔", "Epic")
	end
end
-- Pacts of the Deep: opt-in difficulty for more Echoes (Hades' Heat)
local function updatePactsButton()
	if not refs.pactsBtn then return end
	local h = pactHeat()
	refs.pactsBtn.Text = h > 0 and ("☠  Pacts  ·  Heat " .. h) or "☠  Pacts"
	refs.pactsBtn.TextColor3 = h > 0 and Color3.fromRGB(255, 120, 90) or COL.text
end
local function buildPactsOverlay()
	local overlay = create("Frame", {
		Name = "PactsOverlay", BackgroundColor3 = COL.bg, BackgroundTransparency = 0.3,
		Size = UDim2.new(1, 0, 1, 0), BorderSizePixel = 0, Visible = false, ZIndex = 30,
	}) :: Frame
	overlay.Parent = gui
	local panel = create("Frame", {
		BackgroundColor3 = COL.panel, Size = UDim2.new(0, 600, 0, 560),
		Position = UDim2.new(0.5, -300, 0.5, -280), BorderSizePixel = 0, ZIndex = 31,
		}, { corner(14), pad(18), edge() }) :: Frame
	panel.Parent = overlay
	create("TextLabel", {
		Text = "Pacts of the Deep", Font = FONT_T, TextSize = 32, TextColor3 = Color3.fromRGB(255, 120, 90),
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(1, 0, 0, 36), ZIndex = 32,
	}).Parent = panel
	refs.pactsSub = create("TextLabel", {
		Text = "", Font = FONT_R, TextSize = 14, TextColor3 = COL.dim, BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true, Size = UDim2.new(1, 0, 0, 36),
		Position = UDim2.new(0, 0, 0, 38), ZIndex = 32,
	}) :: TextLabel
	refs.pactsSub.Parent = panel
	local list = create("ScrollingFrame", {
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, -136), Position = UDim2.new(0, 0, 0, 80),
		BorderSizePixel = 0, ScrollBarThickness = 6, CanvasSize = UDim2.new(0, 0, 0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarImageColor3 = COL.accent, ZIndex = 32,
		}, {
			create("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
	}) :: ScrollingFrame
	list.Parent = panel
	refs.pactsList = list
	local close = makeButton("Done", COL.panel2, UDim2.new(0, 160, 0, 38), UDim2.new(0.5, -80, 1, -38))
	close.ZIndex = 32
	close.Parent = panel
	close.Activated:Connect(function() overlay.Visible = false end)
	refs.pactsOverlay = overlay
end

local HEAT_COL = Color3.fromRGB(255, 120, 90)
local PACT_GLYPH = { Hardened = "shield", Sharpened = "claw", Restless = "dash", Lean = "coin", Teeming = "skull", Wrath = "crown" }
function UIController:ShowPacts()
	if not refs.pactsOverlay then return end
	local best = (lastProfile and lastProfile.bestFloor) or 0
	local unlocked = best >= Pacts.UNLOCK_FLOOR
	for _, c in refs.pactsList:GetChildren() do
		if c:IsA("Frame") then c:Destroy() end
	end
	local h = pactHeat()
	if unlocked then
		refs.pactsSub.Text = ("Heat %d  ·  +%d%% Echoes this run. Best Heat cleared: %d"):format(
			h, math.floor(Pacts.ECHO_PER_HEAT * h * 100 + 0.5), (lastProfile and lastProfile.bestHeat) or 0)
	else
		refs.pactsSub.Text = ("Sealed. Reach floor %d to bind yourself to the Pacts (best: %d)."):format(Pacts.UNLOCK_FLOOR, best)
	end
	for i, p in Pacts.List do
		local on = selectedPacts[p.Id] == true
		local row = create("Frame", {
			BackgroundColor3 = on and COL.panel2:Lerp(Color3.fromRGB(120, 40, 30), 0.35) or COL.panel2,
			Size = UDim2.new(1, -8, 0, 62), BorderSizePixel = 0,
			LayoutOrder = i, ZIndex = 33,
			}, { corner(10), pad(10), create("UIStroke", {
				Color = Color3.fromRGB(255, 120, 90), Thickness = on and 2 or 1, Transparency = on and 0 or 0.75,
		}) }) :: Frame
		-- drawn icon instead of a mix of text symbols and emoji
		require(script.Parent.IconFactory).make(PACT_GLYPH[p.Id] or "skull", {
			size = 40, color = unlocked and HEAT_COL or Color3.fromRGB(90, 80, 84), rarity = on and "Legendary" or "Common",
			dim = not unlocked, position = UDim2.new(0, 0, 0.5, 0), anchor = Vector2.new(0, 0.5), parent = row, zIndex = 34,
		})
		create("TextLabel", {
			Text = ("%s   <font color=\"#%s\">%s</font>"):format(p.Name, (unlocked and HEAT_COL or COL.dim):ToHex(),
				string.rep("🔥", p.Heat) .. " +" .. p.Heat .. " Heat"),
			Font = FONT, TextSize = 17, TextColor3 = unlocked and COL.text or COL.dim, RichText = true,
			BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
			Size = UDim2.new(1, -170, 0, 22), Position = UDim2.new(0, 52, 0, 0), ZIndex = 34,
		}).Parent = row
		create("TextLabel", {
			Text = p.Desc, Font = FONT_R, TextSize = 13, TextColor3 = COL.dim, BackgroundTransparency = 1,
			TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, -170, 0, 18),
			Position = UDim2.new(0, 52, 0, 24), ZIndex = 34,
		}).Parent = row
		local btn = makeButton(not unlocked and "🔒 Sealed" or (on and "✓ Bound" or "Bind"),
			on and HEAT_COL or (unlocked and COL.panel or COL.bg),
			UDim2.new(0, 104, 0, 34), UDim2.new(1, -104, 0.5, -17))
		btn.TextColor3 = on and COL.bg or (unlocked and COL.text or COL.dim)
		if not unlocked then
			btn.AutoButtonColor = false
			btn.TextSize = 14
			btn:SetAttribute("DuskLift", true) -- no hover lift on a dead button
		end
		btn.ZIndex = 34
		btn.Parent = row
		btn.Activated:Connect(function()
			if not unlocked then return end
			selectedPacts[p.Id] = (not on) or nil
			updatePactsButton()
			UIController:ShowPacts()
		end)
		row.Parent = refs.pactsList
	end
	refs.pactsOverlay.Visible = true
end

-- First-join hero pick: every free hero side by side; picking one selects it
-- (the server saves it and stops showing this screen)
local STAT_MAX = { MaxHealth = 180, Damage = 10, MoveSpeed = 24 }
local function statBar(parent: Instance, y: number, label: string, frac: number, color: Color3)
	create("TextLabel", {
		Text = label, Font = FONT, TextSize = 12, TextColor3 = COL.dim, BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(0, 60, 0, 14), Position = UDim2.new(0, 0, 0, y), ZIndex = 43,
	}).Parent = parent
	local track = create("Frame", {
		BackgroundColor3 = COL.bg, Size = UDim2.new(1, -64, 0, 6), Position = UDim2.new(0, 64, 0, y + 4),
		BorderSizePixel = 0, ZIndex = 43,
		}, { corner(3) })
	track.Parent = parent
	create("Frame", {
		BackgroundColor3 = color, Size = UDim2.new(math.clamp(frac, 0.08, 1), 0, 1, 0), BorderSizePixel = 0, ZIndex = 44,
		}, { corner(3) }).Parent = track
end

-- A stripped copy of the local character to dress as each hero in the menu.
local function heroDummyBase(): Model?
	local char = player.Character
	if not char then return nil end
	char.Archivable = true
	local ok, base = pcall(function() return char:Clone() end)
	if not ok or not base then return nil end
	for _, d in base:GetDescendants() do
		if d:IsA("BaseScript") or d:IsA("Sound") or d:IsA("ForceField") or d:IsA("BillboardGui")
			or d:IsA("ParticleEmitter") or d:IsA("Trail") or d:IsA("Light") then
			d:Destroy()
		end
	end
	for _, n in { "EquippedArmor", "EquippedWeapon", "EquippedOffhand", "EquippedShield", "CosmeticAuraShell" } do
		local o = base:FindFirstChild(n)
		if o then o:Destroy() end
	end
	for name in base:GetAttributes() do base:SetAttribute(name, nil) end
	local hum = base:FindFirstChildOfClass("Humanoid")
	if hum then hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None end
	for _, p in base:GetDescendants() do
		if p:IsA("BasePart") then p.Anchored = p.Name == "HumanoidRootPart"; p.CanCollide = false end
	end
	return base
end

-- a live portrait: the hero in their outfit, weapon raised, turning slowly
local function heroPortrait(parent: GuiObject, base: Model, classId: string, family: string, color: Color3, spin: { any })
	local back = create("Frame", {
		Name = "Portrait", BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 170), ZIndex = 43, ClipsDescendants = true,
	}, { corner(10),
		create("UIGradient", { Rotation = 90, Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, color:Lerp(COL.bg, 0.55)),
			ColorSequenceKeypoint.new(0.7, color:Lerp(COL.bg, 0.82)),
			ColorSequenceKeypoint.new(1, COL.bg),
		}) }) })
	back.Parent = parent
	-- a pool of light under the hero's feet
	create("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 1, -18), Size = UDim2.new(0.8, 0, 0, 26),
		BackgroundColor3 = color, BackgroundTransparency = 0.55, BorderSizePixel = 0, ZIndex = 43,
	}, { create("UICorner", { CornerRadius = UDim.new(1, 0) }),
		create("UIGradient", { Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.5, 0.2), NumberSequenceKeypoint.new(1, 1) }) }) }).Parent = back
	local vp = create("ViewportFrame", {
		BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 44,
		Ambient = Color3.fromRGB(175, 165, 170), LightColor = Color3.fromRGB(255, 240, 220),
		LightDirection = Vector3.new(-0.6, -1, -0.8),
	}) :: ViewportFrame
	vp.Parent = back
	local world = Instance.new("WorldModel")
	world.Parent = vp
	local m = base:Clone()
	m:SetAttribute("HeroOutfit", classId)
	m:SetAttribute("HeroFamily", family)
	m:SetAttribute("WeaponFamily", family) -- the armed stance
	m:SetAttribute("GearLook", Gear.outfitLook(classId))
	m:PivotTo(CFrame.new(0, 0, 0))
	m.Parent = world
	if ctx and ctx.dressDummy then ctx.dressDummy(m) end
	local cam = Instance.new("Camera")
	cam.FieldOfView = 30
	-- the character faces -Z: stand the camera in front, a little high and left
	cam.CFrame = CFrame.lookAt(Vector3.new(-2.2, 1.4, -11.5), Vector3.new(0, 0.3, 0))
	cam.Parent = vp
	vp.CurrentCamera = cam
	table.insert(spin, { model = m, phase = #spin * 1.3 })
end

function UIController:ShowHeroPick(profile, onDone: (() -> ())?)
	if refs.heroPick then refs.heroPick:Destroy() end
	local overlay = create("Frame", {
		Name = "HeroPick", BackgroundColor3 = COL.bg, BackgroundTransparency = 0.15,
		Size = UDim2.new(1, 0, 1, 0), BorderSizePixel = 0, ZIndex = 40, Active = true,
	}) :: Frame
	overlay.Parent = gui
	refs.heroPick = overlay
	-- a dusk vignette: darker at the edges
	create("UIGradient", { Rotation = 90, Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.5, 0.35), NumberSequenceKeypoint.new(1, 0) }) }).Parent = overlay
	create("TextLabel", {
		Text = "Choose your hero", Font = FONT_T, TextSize = 46, TextColor3 = COL.gold,
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 52), Position = UDim2.new(0, 0, 0.5, -330), ZIndex = 41,
	}).Parent = overlay
	create("TextLabel", {
		Text = "Each fights differently. You can switch any time from the hero list in the castle.",
		Font = FONT_R, TextSize = 16, TextColor3 = COL.dim, BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 22), Position = UDim2.new(0, 0, 0.5, -274), ZIndex = 41,
	}).Parent = overlay
	-- size the cards to the screen: on a small phone the UI is scaled down and
	-- five 230-wide cards would run off both edges
	local shown = 0
	for _, c in profile.classes or {} do
		if c.unlocked and Classes[c.id] then shown += 1 end
	end
	local uiScale = gui:FindFirstChildOfClass("UIScale")
	local avail = workspace.CurrentCamera.ViewportSize.X / (uiScale and uiScale.Scale or 1) - 40
	local GAP = 14
	local cardW = math.floor(math.clamp((avail - GAP * (shown - 1)) / math.max(shown, 1), 150, 236))
	local rowW = shown * cardW + GAP * math.max(shown - 1, 0)
	-- more heroes than fit: the row scrolls sideways
	local viewW = math.min(rowW, avail)
	local row = create("ScrollingFrame", {
		BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(0, viewW, 0, 572), Position = UDim2.new(0.5, -viewW / 2, 0.5, -236), ZIndex = 41,
		CanvasSize = UDim2.new(0, rowW, 0, 0), ScrollingDirection = Enum.ScrollingDirection.X,
		ScrollBarThickness = rowW > viewW and 6 or 0, ScrollBarImageColor3 = COL.gold, ElasticBehavior = Enum.ElasticBehavior.Never,
		}, { create("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Center,
			Padding = UDim.new(0, GAP), SortOrder = Enum.SortOrder.LayoutOrder,
	}) }) :: ScrollingFrame
	row.Parent = overlay

	local base = heroDummyBase()
	local spin = {}
	local order = 0
	for _, c in profile.classes or {} do
		local def = Classes[c.id]
		if not c.unlocked or not def then continue end
		order += 1
		local stats = def.BaseStats or {}
		local weapon = Weapons[c.equipped or c.weapon] or Weapons[c.weapon]
		local ability = Abilities[c.ability]
		local color = def.Color or COL.accent
		local family = Weapons.familyOf(weapon and weapon.Id or c.weapon)
		local card = create("TextButton", {
			Text = "", AutoButtonColor = false, BackgroundColor3 = COL.panel, Size = UDim2.new(0, cardW, 0, 560),
			BorderSizePixel = 0, LayoutOrder = order, ZIndex = 42,
			}, { corner(14), pad(12), create("UIStroke", { Color = color, Thickness = 2, Transparency = 0.15 }) }) :: TextButton
		if base then
			heroPortrait(card, base, c.id, family, color, spin)
		else
			local ph = create("Frame", { BackgroundColor3 = color:Lerp(COL.bg, 0.7), Size = UDim2.new(1, 0, 0, 170), BorderSizePixel = 0, ZIndex = 43 }, { corner(10) })
			ph.Parent = card
		end
		-- the hero's colour along the top of the portrait
		create("Frame", {
			BackgroundColor3 = color, Size = UDim2.new(1, 0, 0, 4), BorderSizePixel = 0, ZIndex = 46,
			}, { corner(2) }).Parent = card
		local y = 178
		create("TextLabel", {
			Text = c.name, Font = FONT_H, TextSize = 26, TextColor3 = COL.text, BackgroundTransparency = 1,
			TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 0, 30), Position = UDim2.new(0, 0, 0, y), ZIndex = 43,
		}).Parent = card
		create("TextLabel", {
			Text = string.upper(family) .. "  ·  " .. string.upper((weapon and weapon.Type) or ""),
			Font = FONT, TextSize = 12, TextColor3 = color, BackgroundTransparency = 1,
			TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 0, 16), Position = UDim2.new(0, 0, 0, y + 30), ZIndex = 43,
		}).Parent = card
		create("TextLabel", {
			Text = c.description or "", Font = FONT_R, TextSize = 13, TextColor3 = COL.text, BackgroundTransparency = 1,
			TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
			Size = UDim2.new(1, 0, 0, 46), Position = UDim2.new(0, 0, 0, y + 50), ZIndex = 43,
		}).Parent = card
		statBar(card, y + 100, "Health", (stats.MaxHealth or 100) / STAT_MAX.MaxHealth, COL.bad)
		statBar(card, y + 118, "Power", (stats.Damage or 5) / STAT_MAX.Damage, COL.accent)
		statBar(card, y + 136, "Speed", ((stats.MoveSpeed or 16) - 12) / (STAT_MAX.MoveSpeed - 12), COL.good)
		create("TextLabel", {
			Text = ("<b>Weapon</b>  %s\n<b>Skill</b>  %s"):format(weapon and weapon.Name or "?", ability and ability.Name or "?"),
			Font = FONT_R, TextSize = 13, TextColor3 = COL.text, RichText = true, BackgroundTransparency = 1,
			TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
			Size = UDim2.new(1, 0, 0, 36), Position = UDim2.new(0, 0, 0, y + 160), ZIndex = 43,
		}).Parent = card
		create("TextLabel", {
			Text = ability and ability.Description or "", Font = FONT_R, TextSize = 12, TextColor3 = COL.dim,
			BackgroundTransparency = 1, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top, Size = UDim2.new(1, 0, 0, 62), Position = UDim2.new(0, 0, 0, y + 198), ZIndex = 43,
		}).Parent = card
		local go = create("TextLabel", {
			Text = "Choose " .. c.name, Font = FONT, TextSize = 17, TextColor3 = COL.bg, BackgroundColor3 = color,
			Size = UDim2.new(1, 0, 0, 42), AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 1, 0), ZIndex = 43,
			}, { corner(8),
				create("UIGradient", { Rotation = 90, Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(175, 175, 175)) }),
				create("UIStroke", { Color = color:Lerp(Color3.new(0, 0, 0), 0.5), Thickness = 1.5, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }) })
		go.Parent = card
		-- hovering a hero brightens its frame
		local st = card:FindFirstChildOfClass("UIStroke") :: UIStroke
		card.MouseEnter:Connect(function() st.Thickness = 3; st.Transparency = 0 end)
		card.MouseLeave:Connect(function() st.Thickness = 2; st.Transparency = 0.15 end)
		card.Activated:Connect(function()
			selectedClassId = c.id
			Net:Get(Net.Names.SelectHero):FireServer(c.id)
			overlay:Destroy()
			refs.heroPick = nil
			if onDone then onDone() end
		end)
		card.Parent = row
	end
	if base then base:Destroy() end
	-- the heroes turn gently on their spots
	if #spin > 0 then
		local t0 = os.clock()
		local conn
		conn = game:GetService("RunService").RenderStepped:Connect(function()
			if not overlay.Parent then conn:Disconnect(); return end
			local t = os.clock() - t0
			for _, sp in spin do
				local root = sp.model:FindFirstChild("HumanoidRootPart") :: BasePart?
				if root then root.CFrame = CFrame.Angles(0, math.rad(20 + 28 * math.sin(t * 0.6 + sp.phase)), 0) end
			end
		end)
	end
end

-- ===== Gear: armor and charms ==============================================
local gearState = { classId = nil :: string?, slot = nil :: string?, selected = nil :: string?, confirmSalvage = nil :: string?, mode = "stash" }

local function gearLabel(parent: Instance, props)
	local l = create("TextLabel", {
		BackgroundTransparency = 1, Font = props.Font or FONT_R, TextSize = props.TextSize or 14,
		TextColor3 = props.TextColor3 or COL.text, TextXAlignment = props.TextXAlignment or Enum.TextXAlignment.Left,
		TextYAlignment = props.TextYAlignment or Enum.TextYAlignment.Center, TextWrapped = props.TextWrapped == true,
		RichText = props.RichText == true, Text = props.Text or "", Size = props.Size, Position = props.Position or UDim2.new(),
		ZIndex = props.ZIndex or 33, TextTruncate = props.TextTruncate or Enum.TextTruncate.None,
	})
	l.Parent = parent
	return l
end

-- ===== the Wardrobe: cosmetics only (slash colours, auras, trails) =====
local wardrobeKind = "Slash"
local function buildWardrobeOverlay()
	local overlay = create("TextButton", {
		Name = "WardrobeOverlay", Text = "", AutoButtonColor = false, BackgroundColor3 = COL.bg,
		BackgroundTransparency = 0.35, Size = UDim2.new(1, 0, 1, 0), BorderSizePixel = 0,
		Visible = false, ZIndex = 30,
	}) :: TextButton
	overlay.Parent = gui
	-- the right half stays clear so you can see your hero wearing the look
	local panel = create("Frame", {
		BackgroundColor3 = COL.panel, Size = UDim2.new(0, 640, 0, 600),
		Position = UDim2.new(0, 40, 0.5, -300), BorderSizePixel = 0, ZIndex = 31,
		}, { corner(14), pad(18), edge() }) :: Frame
	panel.Parent = overlay
	create("TextLabel", {
		Text = "Wardrobe", Font = FONT_T, TextSize = 32, TextColor3 = COL.gold,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(0.5, 0, 0, 36), ZIndex = 32,
	}).Parent = panel
	create("TextLabel", {
		Text = "Looks only. Nothing here changes your power.", Font = FONT_R, TextSize = 13, TextColor3 = COL.dim,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(1, 0, 0, 18), Position = UDim2.new(0, 0, 0, 38), ZIndex = 32,
	}).Parent = panel
	refs.wardrobeTabs = {}
	for i, kind in Cosmetics.KINDS do
		local b = makeButton(Cosmetics.KIND_NAME[kind], COL.panel2, UDim2.new(0, 130, 0, 32), UDim2.new(0, (i - 1) * 138, 0, 66))
		b.TextSize = 15
		b.ZIndex = 32
		b.Parent = panel
		b.Activated:Connect(function() UIController:ShowWardrobe(kind) end)
		refs.wardrobeTabs[kind] = b
	end
	local list = create("ScrollingFrame", {
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, -164), Position = UDim2.new(0, 0, 0, 110),
		BorderSizePixel = 0, ScrollBarThickness = 6, CanvasSize = UDim2.new(0, 0, 0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarImageColor3 = COL.gold, ZIndex = 32,
		}, {
			create("UIGridLayout", {
				CellSize = UDim2.new(0, 192, 0, 150), CellPadding = UDim2.new(0, 10, 0, 10),
				SortOrder = Enum.SortOrder.LayoutOrder,
			}),
	}) :: ScrollingFrame
	list.Parent = panel
	refs.wardrobeList = list
	local close = makeButton("Close", COL.panel2, UDim2.new(0, 160, 0, 38), UDim2.new(0.5, -80, 1, -38))
	close.ZIndex = 32
	close.Parent = panel
	close.Activated:Connect(function()
		overlay.Visible = false
		UIController:ShowHub()
	end)
	-- the clear right half: your hero, turning slowly, in what you have on
	local stage = create("Frame", {
		Name = "HeroPreview", BackgroundColor3 = COL.bg, BackgroundTransparency = 0.25, BorderSizePixel = 0,
		Position = UDim2.new(0, 690, 0, 0), Size = UDim2.new(1, -690, 1, 0), ZIndex = 31,
	}, { create("UIGradient", { Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.25, 0.2), NumberSequenceKeypoint.new(1, 0.1) }) }) }) :: Frame
	stage.Parent = overlay
	create("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, 205), Size = UDim2.new(0, 260, 0, 40),
		BackgroundColor3 = COL.gold, BackgroundTransparency = 0.6, BorderSizePixel = 0, ZIndex = 31,
	}, { create("UICorner", { CornerRadius = UDim.new(1, 0) }),
		create("UIGradient", { Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.5, 0.1), NumberSequenceKeypoint.new(1, 1) }) }) }).Parent = stage
	local vp = create("ViewportFrame", {
		BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(0, 460, 0, 620), ZIndex = 32,
		Ambient = Color3.fromRGB(170, 160, 168), LightColor = Color3.fromRGB(255, 238, 215),
		LightDirection = Vector3.new(-0.6, -1, -0.8),
	}) :: ViewportFrame
	vp.Parent = stage
	local cam = Instance.new("Camera")
	cam.FieldOfView = 30
	-- the hero faces -Z: stand the camera in front, a little to one side
	cam.CFrame = CFrame.lookAt(Vector3.new(-2.6, 0.8, -21), Vector3.new(0.4, -0.5, 0))
	cam.Parent = vp
	vp.CurrentCamera = cam
	refs.wardrobeVP = vp
	game:GetService("RunService").RenderStepped:Connect(function()
		local m = refs.wardrobeModel
		if m and m.Parent and overlay.Visible then
			m:PivotTo(CFrame.Angles(0, math.sin(os.clock() * 0.6) * 0.7, 0))
		end
	end)
	refs.wardrobeOverlay = overlay
end

-- copy the live hero (armour, weapon, aura shell) into the Wardrobe preview
local function refreshWardrobePreview()
	local vp = refs.wardrobeVP
	local char = player.Character
	if not vp or not char then return end
	if refs.wardrobeModel then refs.wardrobeModel:Destroy() end
	char.Archivable = true
	local ok, m = pcall(function() return char:Clone() end)
	if not ok or not m then return end
	for _, d in m:GetDescendants() do
		if d:IsA("BaseScript") or d:IsA("Sound") or d:IsA("ForceField") or d:IsA("BillboardGui") then d:Destroy() end
	end
	for _, p in m:GetDescendants() do
		if p:IsA("BasePart") then p.Anchored = true; p.CanCollide = false end
	end
	local hum = m:FindFirstChildOfClass("Humanoid")
	if hum then hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None end
	if m.PrimaryPart == nil then m.PrimaryPart = m:FindFirstChild("HumanoidRootPart") :: BasePart? end
	m:PivotTo(CFrame.new())
	m.Parent = vp
	refs.wardrobeModel = m
end

function UIController:ShowWardrobe(kind: string?)
	if not refs.wardrobeOverlay or not lastProfile then return end
	wardrobeKind = kind or wardrobeKind
	for k, b in refs.wardrobeTabs do
		b.BackgroundColor3 = k == wardrobeKind and COL.gold or COL.panel2
		b.TextColor3 = k == wardrobeKind and COL.bg or COL.text
	end
	for _, c in refs.wardrobeList:GetChildren() do
		if c:IsA("Frame") then c:Destroy() end
	end
	local data = lastProfile.cosmetics or { owned = {}, equip = {}, passes = {} }
	local echoes = lastProfile.echoes or 0
	for i, id in Cosmetics.ORDER[wardrobeKind] do
		local it = Cosmetics.ITEMS[id]
		local owned = data.owned[id] == true
		local worn = data.equip[wardrobeKind] == id
		local card = create("Frame", {
			BackgroundColor3 = COL.panel2, BorderSizePixel = 0, LayoutOrder = i, ZIndex = 33,
			}, { corner(10), pad(9), create("UIStroke", {
				Color = worn and COL.gold or it.Colors[1], Thickness = worn and 2 or 1, Transparency = worn and 0 or 0.6,
		}) }) :: Frame
		-- a swatch of the look's colours, outlined so dark looks still read
		create("Frame", {
			BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 14), ZIndex = 34,
			}, { corner(7), create("UIGradient", { Color = Cosmetics.sequence(it) }),
				create("UIStroke", { Color = Color3.fromRGB(235, 225, 210), Transparency = 0.7, Thickness = 1 }) }).Parent = card
		create("TextLabel", {
			Text = it.Name, Font = FONT_H, TextSize = 16, TextColor3 = COL.text, BackgroundTransparency = 1,
			TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 0, 20), Position = UDim2.new(0, 0, 0, 20), ZIndex = 34,
		}).Parent = card
		create("TextLabel", {
			Text = it.Blurb, Font = FONT_R, TextSize = 12, TextColor3 = COL.dim, BackgroundTransparency = 1, TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
			Size = UDim2.new(1, 0, 0, 44), Position = UDim2.new(0, 0, 0, 42), ZIndex = 34,
		}).Parent = card
		local label, color, textColor, action
		if worn then
			label, color, textColor = "Equipped", COL.panel, COL.gold
		elseif owned then
			label, color, textColor = "Equip", COL.accent, COL.bg
			action = function() Net:Get(Net.Names.CosmeticAction):FireServer("equip", id) end
		elseif it.Echoes then
			local can = echoes >= it.Echoes
			label, color, textColor = ("Buy  ·  %d ◈"):format(it.Echoes), COL.panel, can and COL.echo or COL.bad
			action = function() Net:Get(Net.Names.CosmeticAction):FireServer("buy", id) end
		elseif it.Floor then
			label, color, textColor = ("Reach floor %d"):format(it.Floor), COL.panel, COL.dim
		elseif it.Pass or it.Supporter then
			local passId = data.passes[id] or 0
			if passId ~= 0 then
				label, color, textColor = it.Supporter and "Supporter pass" or "Get with Robux", COL.gold, COL.bg
				action = function() game:GetService("MarketplaceService"):PromptGamePassPurchase(Players.LocalPlayer, passId) end
			else
				label, color, textColor = "Coming soon", COL.panel, COL.dim
			end
		end
		local b = makeButton(label or "", color or COL.panel, UDim2.new(1, 0, 0, 32), UDim2.new(0, 0, 1, -32))
		b.TextSize = 14
		b.TextColor3 = textColor or COL.text
		b.ZIndex = 35
		b.Parent = card
		if action then b.Activated:Connect(action) end
		card.Parent = refs.wardrobeList
	end
	refs.wardrobeOverlay.Visible = true
	-- now, and again once a newly equipped look has been put on the hero
	refreshWardrobePreview()
	task.delay(0.8, refreshWardrobePreview)
end

local function buildGearOverlay()
	local overlay = create("TextButton", {
		Name = "GearOverlay", Text = "", AutoButtonColor = false, BackgroundColor3 = COL.bg,
		BackgroundTransparency = 0.25, Size = UDim2.new(1, 0, 1, 0), BorderSizePixel = 0, Visible = false, ZIndex = 30,
	}) :: TextButton
	overlay.Parent = gui
	local panel = create("Frame", {
		BackgroundColor3 = COL.panel, Size = UDim2.new(0, 1040, 0, 640),
		Position = UDim2.new(0.5, -520, 0.5, -320), BorderSizePixel = 0, ZIndex = 31,
		}, { corner(14), pad(18), edge() }) :: Frame
	panel.Parent = overlay
	gearLabel(panel, { Text = "Gear", Font = FONT_T, TextSize = 32, TextColor3 = COL.gold, Size = UDim2.new(0, 120, 0, 36), ZIndex = 32 })
	refs.gearEchoes = gearLabel(panel, { Text = "", Font = FONT, TextSize = 16, TextColor3 = COL.echo,
		TextXAlignment = Enum.TextXAlignment.Right, Size = UDim2.new(0, 200, 0, 36), Position = UDim2.new(1, -200, 0, 0), ZIndex = 32 })
	-- scrolls sideways once there are more heroes than fit
	local heroes = create("ScrollingFrame", {
		BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(1, -330, 0, 40), Position = UDim2.new(0, 116, 0, 0), ZIndex = 32,
		ScrollingDirection = Enum.ScrollingDirection.X, ScrollBarThickness = 4, ScrollBarImageColor3 = COL.gold,
		CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.X, VerticalScrollBarInset = Enum.ScrollBarInset.None,
		}, { create("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }) })
	heroes.Parent = panel
	refs.gearHeroes = heroes
	local left = create("Frame", {
		BackgroundColor3 = COL.panel2, Size = UDim2.new(0, 300, 1, -100), Position = UDim2.new(0, 0, 0, 48),
		BorderSizePixel = 0, ZIndex = 32,
		}, { corner(10), pad(10) }) :: Frame
	left.Parent = panel
	refs.gearSlots = create("Frame", {
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 5 * 50), ZIndex = 33,
		}, { create("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }) })
	refs.gearSlots.Parent = left
	refs.gearTotals = gearLabel(left, { Text = "", TextSize = 13, RichText = true, TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top, Size = UDim2.new(1, 0, 1, -262), Position = UDim2.new(0, 0, 0, 262), ZIndex = 33 })
	local mid = create("Frame", {
		BackgroundColor3 = COL.panel2, Size = UDim2.new(0, 380, 1, -100), Position = UDim2.new(0, 312, 0, 48),
		BorderSizePixel = 0, ZIndex = 32,
		}, { corner(10), pad(10) }) :: Frame
	mid.Parent = panel
	refs.gearModeTabs = {}
	for i, m in { { "stash", "Stash" }, { "wares", "⚒ Smith's Wares" } } do
		local b = makeButton(m[2], COL.panel, UDim2.new(0, i == 1 and 90 or 150, 0, 28), UDim2.new(0, i == 1 and 0 or 96, 0, 0))
		b.TextSize = 14
		b.ZIndex = 34
		b.Parent = mid
		b.Activated:Connect(function()
			gearState.mode = m[1]
			gearState.selected = nil
			UIController:ShowGear()
		end)
		refs.gearModeTabs[m[1]] = b
	end
	refs.gearStashTitle = gearLabel(mid, { Text = "", Font = FONT, TextSize = 12, TextColor3 = COL.dim, TextXAlignment = Enum.TextXAlignment.Right,
		Size = UDim2.new(1, -250, 0, 28), Position = UDim2.new(0, 250, 0, 0), ZIndex = 33 })
	local list = create("ScrollingFrame", {
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, -36), Position = UDim2.new(0, 0, 0, 36),
		BorderSizePixel = 0, ScrollBarThickness = 6, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarImageColor3 = COL.gold, ZIndex = 33,
		}, { create("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }) }) :: ScrollingFrame
	list.Parent = mid
	refs.gearStash = list
	local right = create("Frame", {
		BackgroundColor3 = COL.panel2, Size = UDim2.new(1, -704, 1, -100), Position = UDim2.new(0, 704, 0, 48),
		BorderSizePixel = 0, ZIndex = 32,
		}, { corner(10), pad(12) }) :: Frame
	right.Parent = panel
	refs.gearDetail = right
	local close = makeButton("Close", COL.panel2, UDim2.new(0, 160, 0, 40), UDim2.new(0.5, -80, 1, -40))
	close.ZIndex = 32
	close.Parent = panel
	close.Activated:Connect(function() overlay.Visible = false end)
	refs.gearOverlay = overlay
end

local function gearById(id: string?)
	if not id or not lastProfile or not lastProfile.gear then return nil end
	for _, it in lastProfile.gear.stash or {} do
		if it.id == id then return it end
	end
	return nil
end
local function wareById(id: string?)
	if not id or not lastProfile or not lastProfile.gear then return nil end
	for _, it in lastProfile.gear.wares or {} do
		if it.id == id then return it end
	end
	return nil
end

local function wornBy(classId: string): { [string]: string }
	local eq = lastProfile and lastProfile.gear and lastProfile.gear.equip
	return (eq and eq[classId]) or {}
end

local function gearButton(parent: Instance, text: string, color: Color3, size: UDim2, pos: UDim2, onClick)
	local b = makeButton(text, color, size, pos)
	b.TextSize = 15
	b.ZIndex = 34
	b.Parent = parent
	b.Activated:Connect(onClick)
	return b
end

local function renderGearDetail()
	local right = refs.gearDetail
	for _, c in right:GetChildren() do
		if not c:IsA("UICorner") and not c:IsA("UIPadding") then c:Destroy() end
	end
	local ware = gearState.mode == "wares" and wareById(gearState.selected) or nil
	local item = ware or gearById(gearState.selected)
	if not item then
		gearLabel(right, { Text = gearState.mode == "wares"
			and "The Smith forges a fresh rack every day: one piece for each slot, and something special on the end.\n\nPick a piece to see it."
			or "Pick a piece from your stash to see it here.\n\nGear drops in runs: bosses always drop one, elites often, other foes now and then. Deeper floors drop rarer pieces. The Smith by the forge sells more.",
			TextColor3 = COL.dim, TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top, Size = UDim2.new(1, 0, 1, 0), ZIndex = 33 })
		return
	end
	local base = Gear.BASES[item.base]
	local rc = Util.rarityColor(item.rarity)
	local IconFactory = require(script.Parent.IconFactory)
	IconFactory.make(IconFactory.SLOT[base and base.Slot or ""] or "gem", {
		size = 66, color = item.unique and Util.rarityColor("Legendary") or rc, rarity = item.unique and "Legendary" or item.rarity,
		zIndex = 33, parent = right,
	})
	gearLabel(right, { Text = Gear.nameOf(item), Font = FONT_H, TextSize = 21, TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top, Size = UDim2.new(1, -76, 0, 50), Position = UDim2.new(0, 76, 0, 0), ZIndex = 33 })
	gearLabel(right, { Text = ("%s %s  ·  %s"):format(string.upper(item.rarity), string.upper(base and base.Slot or ""), base and base.Look or ""),
		Font = FONT, TextSize = 12, TextColor3 = rc, Size = UDim2.new(1, -76, 0, 16), Position = UDim2.new(0, 76, 0, 52), ZIndex = 33 })
	local lines = {}
	for i, st in Gear.statsOf(item) do
		table.insert(lines, (i == 1 and "<b>%s</b>" or "%s"):format(Gear.describe(st.s, st.v)))
	end
	local u = item.unique and Gear.UNIQUES[item.unique]
	if u then
		table.insert(lines, "")
		table.insert(lines, ('<font color="#F2C868"><i>%s</i></font>'):format(u.Lore))
	end
	local set = item.set and Gear.SETS[item.set]
	if set then
		table.insert(lines, "")
		table.insert(lines, ('<font color="#%s"><b>%s set</b></font>'):format(set.Color:ToHex(), set.Name))
		table.insert(lines, "(2) " .. set.TwoText)
		table.insert(lines, "(4) " .. set.FourText)
	end
	gearLabel(right, { Text = table.concat(lines, "\n"), RichText = true, TextWrapped = true, TextSize = 14,
		TextYAlignment = Enum.TextYAlignment.Top, Size = UDim2.new(1, 0, 1, -276), Position = UDim2.new(0, 0, 0, 78), ZIndex = 33 })
	local echoes = (lastProfile and lastProfile.echoes) or 0
	if ware then
		local price = Gear.price(ware)
		local buy = gearButton(right, ware.sold and "Sold" or ("Buy  ·  %d ◈"):format(price), ware.sold and COL.panel or COL.accent,
			UDim2.new(1, 0, 0, 42), UDim2.new(0, 0, 1, -42), function()
				if not ware.sold then Net:Get(Net.Names.GearAction):FireServer("buy", ware.id) end
		end)
		buy.TextColor3 = ware.sold and COL.dim or (echoes >= price and COL.bg or COL.bad)
		return
	end
	local classId = gearState.classId or "Warrior"
	local worn = base and wornBy(classId)[base.Slot] == item.id
	local wear = gearButton(right, worn and "Take off" or "Wear", worn and COL.panel or COL.accent, UDim2.new(1, 0, 0, 38), UDim2.new(0, 0, 1, -180), function()
		if worn then
			Net:Get(Net.Names.GearAction):FireServer("unequip", classId, base.Slot)
		else
			Net:Get(Net.Names.GearAction):FireServer("equip", classId, item.id)
		end
	end)
	wear.TextColor3 = worn and COL.text or COL.bg
	local cost = Gear.upgradeCost(item)
	local up = gearButton(right, cost and ("Upgrade to +%d  ·  %d ◈"):format((item.plus or 0) + 1, cost) or "Fully upgraded",
		COL.panel, UDim2.new(1, 0, 0, 38), UDim2.new(0, 0, 1, -134), function()
			if cost then Net:Get(Net.Names.GearAction):FireServer("upgrade", item.id) end
	end)
	up.TextColor3 = (cost and echoes >= cost) and COL.echo or COL.dim
	local rcost = Gear.reforgeCost(item)
	local rf = gearButton(right, rcost and ("Reforge bonus stats  ·  %d ◈"):format(rcost) or (item.unique and "Uniques can't be reforged" or "No bonus stats to reforge"),
		COL.panel, UDim2.new(1, 0, 0, 38), UDim2.new(0, 0, 1, -88), function()
			if rcost then Net:Get(Net.Names.GearAction):FireServer("reforge", item.id) end
	end)
	rf.TextColor3 = (rcost and echoes >= rcost) and COL.echo or COL.dim
	local confirming = gearState.confirmSalvage == item.id
	local sv = gearButton(right, confirming and ("Really salvage? +%d ◈"):format(Gear.salvageValue(item)) or ("Salvage  ·  +%d ◈"):format(Gear.salvageValue(item)),
		confirming and COL.bad or COL.panel, UDim2.new(1, 0, 0, 38), UDim2.new(0, 0, 1, -42), function()
			if gearState.confirmSalvage == item.id then
				gearState.confirmSalvage = nil
				gearState.selected = nil
				Net:Get(Net.Names.GearAction):FireServer("salvage", item.id)
			else
				gearState.confirmSalvage = item.id
				renderGearDetail()
			end
	end)
	sv.TextColor3 = confirming and COL.bg or COL.dim
end

function UIController:ShowGear(mode: string?)
	if not refs.gearOverlay or not lastProfile then return end
	if mode then gearState.mode = mode; gearState.selected = nil end
	for m, b in refs.gearModeTabs do
		b.BackgroundColor3 = gearState.mode == m and COL.gold or COL.panel
		b.TextColor3 = gearState.mode == m and COL.bg or COL.text
	end
	gearState.classId = gearState.classId or selectedClassId or lastProfile.selectedClass or "Warrior"
	local classId = gearState.classId :: string
	refs.gearEchoes.Text = ("◈ %s Echoes"):format(Util.abbreviate(lastProfile.echoes or 0))
	for _, c in refs.gearHeroes:GetChildren() do
		if c:IsA("TextButton") then c:Destroy() end
	end
	local order = 0
	for _, c in lastProfile.classes or {} do
		if not c.unlocked then
			-- a Robux hero shows here too, one tap from the purchase prompt
			if c.robuxGated and (c.robuxId or 0) ~= 0 then
				order += 1
				local lockBtn = makeButton(utf8.char(0xE002) .. " " .. c.name, Color3.fromRGB(70, 52, 24), UDim2.new(0, 112, 1, 0), UDim2.new())
				lockBtn.TextSize = 13
				lockBtn.TextColor3 = Color3.fromRGB(255, 205, 90)
				lockBtn.LayoutOrder = order
				lockBtn.ZIndex = 33
				lockBtn.Parent = refs.gearHeroes
				lockBtn.Activated:Connect(function()
					game:GetService("MarketplaceService"):PromptGamePassPurchase(Players.LocalPlayer, c.robuxId)
				end)
			end
			continue
		end
		order += 1
		local on = c.id == classId
		local b = makeButton(c.name, on and COL.gold or COL.panel2, UDim2.new(0, 96, 1, 0), UDim2.new())
		b.TextSize = 14
		b.TextColor3 = on and COL.bg or COL.text
		b.LayoutOrder = order
		b.ZIndex = 33
		b.Parent = refs.gearHeroes
		b.Activated:Connect(function()
			-- picking a hero here makes it the active hero too, so the
			-- character (weapon, outfit) changes along with the loadout shown
			gearState.classId = c.id
			gearState.slot = nil
			gearState.selected = nil
			if selectedClassId ~= c.id then
				selectedClassId = c.id
				Net:Get(Net.Names.SelectHero):FireServer(c.id)
			end
			UIController:ShowGear()
		end)
	end
	-- share the row between the heroes so every name fits; only a very long
	-- roster (tabs below their minimum width) falls back to scrolling
	do
		local tabs = {}
		for _, c in refs.gearHeroes:GetChildren() do
			if c:IsA("TextButton") then table.insert(tabs, c) end
		end
		local row = refs.gearHeroes :: ScrollingFrame
		local avail = row.AbsoluteSize.X > 0 and row.AbsoluteSize.X or (1040 - 36 - 330)
		local uiScale = gui:FindFirstChildOfClass("UIScale")
		if row.AbsoluteSize.X > 0 and uiScale then avail /= uiScale.Scale end
		local w = math.floor(math.clamp((avail - 6 * math.max(#tabs - 1, 0)) / math.max(#tabs, 1), 70, 112))
		for _, b in tabs do
			b.Size = UDim2.new(0, w, 1, -6)
			b.TextScaled = true
			if not b:FindFirstChildOfClass("UITextSizeConstraint") then
				create("UITextSizeConstraint", { MaxTextSize = 14, MinTextSize = 9 }).Parent = b
			end
			if not b:FindFirstChildOfClass("UIPadding") then
				create("UIPadding", { PaddingLeft = UDim.new(0, 4), PaddingRight = UDim.new(0, 4) }).Parent = b
			end
		end
	end
	for _, c in refs.gearSlots:GetChildren() do
		if c:IsA("TextButton") then c:Destroy() end
	end
	local worn = wornBy(classId)
	local wornItems = {}
	for i, slot in Gear.SLOTS do
		local item = gearById(worn[slot])
		if item then table.insert(wornItems, item) end
		local on = gearState.slot == slot
		local row = create("TextButton", {
			Text = "", AutoButtonColor = true, BackgroundColor3 = on and COL.panel or COL.bg, BackgroundTransparency = on and 0 or 0.3,
			Size = UDim2.new(1, 0, 0, 44), BorderSizePixel = 0, LayoutOrder = i, ZIndex = 34,
			}, { corner(8), create("UIStroke", { Color = item and Util.rarityColor(item.rarity) or COL.stroke, Thickness = on and 2 or 1, Transparency = item and 0.2 or 0.6 }) }) :: TextButton
		require(script.Parent.IconFactory).make(require(script.Parent.IconFactory).SLOT[slot] or "gem", {
			size = 34, color = item and Util.rarityColor(item.rarity) or Color3.fromRGB(110, 100, 110),
			rarity = item and item.rarity or "Common", dim = not item, zIndex = 35, parent = row,
			position = UDim2.new(0, 5, 0.5, 0), anchor = Vector2.new(0, 0.5),
		})
		gearLabel(row, { Text = string.upper(slot), Font = FONT, TextSize = 11, TextColor3 = COL.dim,
			Size = UDim2.new(1, -46, 0, 14), Position = UDim2.new(0, 44, 0, 5), ZIndex = 35 })
		gearLabel(row, { Text = item and Gear.nameOf(item) or "Empty", Font = item and FONT or FONT_R, TextSize = 14,
			TextColor3 = item and COL.text or COL.dim, TextTruncate = Enum.TextTruncate.AtEnd,
			Size = UDim2.new(1, -50, 0, 18), Position = UDim2.new(0, 44, 0, 21), ZIndex = 35 })
		row.Activated:Connect(function()
			gearState.slot = (gearState.slot == slot) and nil or slot
			if item then gearState.selected = item.id end
			UIController:ShowGear()
		end)
		row.Parent = refs.gearSlots
	end
	local totals, sets = Gear.totals(wornItems)
	local lines = { '<font color="#F2C868"><b>WORN BONUSES</b></font>' }
	for _, key in Gear.STAT_ORDER do
		if totals[key] and totals[key] > 0 then table.insert(lines, Gear.describe(key, totals[key])) end
	end
	if #lines == 1 then table.insert(lines, '<font color="#8C8478">Nothing worn yet.</font>') end
	for _, id in Gear.SET_ORDER do
		local n = sets[id]
		if n then
			local set = Gear.SETS[id]
			table.insert(lines, ('<font color="#%s">%s %d/4</font>'):format(set.Color:ToHex(), set.Name, n))
		end
	end
	refs.gearTotals.Text = table.concat(lines, "\n")
	for _, c in refs.gearStash:GetChildren() do
		if c:IsA("TextButton") then c:Destroy() end
	end
	local stash = (lastProfile.gear and lastProfile.gear.stash) or {}
	local wares = gearState.mode == "wares"
	local source = wares and ((lastProfile.gear and lastProfile.gear.wares) or {}) or stash
	local shown = {}
	for _, it in source do
		local base = Gear.BASES[it.base]
		if base and (not gearState.slot or base.Slot == gearState.slot) then table.insert(shown, it) end
	end
	table.sort(shown, function(a, b)
		if wares then return a.id < b.id end
		local ra, rb = Gear.RANK[a.rarity] or 1, Gear.RANK[b.rarity] or 1
		if ra ~= rb then return ra > rb end
		if (a.plus or 0) ~= (b.plus or 0) then return (a.plus or 0) > (b.plus or 0) end
		return a.id > b.id
	end)
	local reset = lastProfile.gear and lastProfile.gear.waresReset or 0
	refs.gearStashTitle.Text = wares and ("NEW STOCK IN %dh %02dm"):format(math.floor(reset / 3600), math.floor(reset % 3600 / 60))
	or ("%s  ·  %d / %d"):format(gearState.slot and string.upper(gearState.slot) or "ALL", #stash, Gear.STASH_CAP)
	local wornAny = {}
	for cid, loadout in (lastProfile.gear and lastProfile.gear.equip) or {} do
		for _, id in loadout do wornAny[id] = cid end
	end
	for i, it in shown do
		local base = Gear.BASES[it.base]
		local rc = Util.rarityColor(it.rarity)
		local on = gearState.selected == it.id
		local row = create("TextButton", {
			Text = "", AutoButtonColor = true, BackgroundColor3 = on and COL.panel or COL.bg, BackgroundTransparency = on and 0 or 0.35,
			Size = UDim2.new(1, -8, 0, 40), BorderSizePixel = 0, LayoutOrder = i, ZIndex = 34,
			}, { corner(6), create("UIStroke", { Color = rc, Thickness = on and 2 or 1, Transparency = on and 0 or 0.55 }) }) :: TextButton
		require(script.Parent.IconFactory).make(require(script.Parent.IconFactory).SLOT[base.Slot] or "gem", {
			size = 32, color = it.unique and Util.rarityColor("Legendary") or rc, rarity = it.unique and "Legendary" or it.rarity,
			zIndex = 35, parent = row, position = UDim2.new(0, 4, 0.5, 0), anchor = Vector2.new(0, 0.5),
		})
		gearLabel(row, { Text = Gear.nameOf(it), Font = FONT, TextSize = 14, TextTruncate = Enum.TextTruncate.AtEnd,
			Size = UDim2.new(1, -136, 0, 18), Position = UDim2.new(0, 42, 0, 3), ZIndex = 35 })
		local first = Gear.statsOf(it)[1]
		gearLabel(row, { Text = first and Gear.describe(first.s, first.v) or "", TextSize = 12, TextColor3 = COL.dim,
			Size = UDim2.new(1, -136, 0, 14), Position = UDim2.new(0, 42, 0, 22), ZIndex = 35 })
		local who = not wares and wornAny[it.id] or nil
		local tag = who and (who == classId and "WORN" or "WORN · " .. who) or string.upper(it.unique and "Unique" or it.rarity)
		if wares then tag = it.sold and "SOLD" or (Gear.price(it) .. " ◈") end
		gearLabel(row, { Text = tag, Font = FONT, TextSize = 11,
			TextColor3 = (wares and it.sold) and COL.dim or (wares and COL.echo) or (who == classId and COL.gold or rc), TextXAlignment = Enum.TextXAlignment.Right,
			Size = UDim2.new(0, 90, 1, 0), Position = UDim2.new(1, -96, 0, 0), ZIndex = 35 })
		row.Activated:Connect(function()
			gearState.selected = it.id
			gearState.confirmSalvage = nil
			UIController:ShowGear()
		end)
		row.Parent = refs.gearStash
	end
	if #shown == 0 then
		local row = create("TextButton", { Text = "", BackgroundTransparency = 1, Size = UDim2.new(1, -8, 0, 40), ZIndex = 34 })
		gearLabel(row, { Text = wares and "The rack is empty for this slot." or "No gear here yet. Descend and bring some back.", TextColor3 = COL.dim, Size = UDim2.new(1, 0, 1, 0), ZIndex = 35 })
		row.Parent = refs.gearStash
	end
	renderGearDetail()
	refs.gearOverlay.Visible = true
end

-- The Daily Descent: today's shared dungeon, its twist and its leaderboard
local function heroToStart(): string?
	local classId = selectedClassId
	if not classId and lastProfile then
		for _, c in lastProfile.classes do
			if c.unlocked then classId = c.id break end
		end
	end
	return classId
end
local function buildDailyOverlay()
	local overlay = create("TextButton", {
		Name = "DailyOverlay", Text = "", AutoButtonColor = false, BackgroundColor3 = COL.bg,
		BackgroundTransparency = 0.25, Size = UDim2.new(1, 0, 1, 0), BorderSizePixel = 0,
		Visible = false, ZIndex = 30,
	}) :: TextButton
	overlay.Parent = gui
	local panel = create("Frame", {
		BackgroundColor3 = COL.panel, Size = UDim2.new(0, 620, 0, 600),
		Position = UDim2.new(0.5, -310, 0.5, -300), BorderSizePixel = 0, ZIndex = 31,
		}, { corner(14), pad(20), edge() }) :: Frame
	panel.Parent = overlay
	refs.dailyTitle = create("TextLabel", {
		Text = "Daily Descent", Font = FONT_T, TextSize = 32, TextColor3 = COL.gold,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(1, 0, 0, 36), ZIndex = 32,
	}) :: TextLabel
	refs.dailyTitle.Parent = panel
	refs.dailySub = create("TextLabel", {
		Text = "", Font = FONT_R, TextSize = 14, TextColor3 = COL.dim, BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true, Size = UDim2.new(1, 0, 0, 36),
		Position = UDim2.new(0, 0, 0, 40), ZIndex = 32,
	}) :: TextLabel
	refs.dailySub.Parent = panel
	local twist = create("Frame", {
		BackgroundColor3 = COL.panel2, Size = UDim2.new(1, 0, 0, 64), Position = UDim2.new(0, 0, 0, 84),
		BorderSizePixel = 0, ZIndex = 32,
		}, { corner(10), pad(12), create("UIStroke", { Color = Color3.fromRGB(255, 120, 90), Thickness = 1, Transparency = 0.3 }) }) :: Frame
	twist.Parent = panel
	refs.dailyTwist = create("TextLabel", {
		Text = "", Font = FONT, TextSize = 17, TextColor3 = COL.text, RichText = true, TextWrapped = true,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
		Size = UDim2.new(1, 0, 1, 0), ZIndex = 33,
	}) :: TextLabel
	refs.dailyTwist.Parent = twist
	refs.dailyStatus = create("TextLabel", {
		Text = "", Font = FONT, TextSize = 15, TextColor3 = COL.text, RichText = true, TextWrapped = true,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(1, 0, 0, 40), Position = UDim2.new(0, 0, 0, 158), ZIndex = 32,
	}) :: TextLabel
	refs.dailyStatus.Parent = panel
	create("TextLabel", {
		Text = "TODAY'S DEEPEST", Font = FONT, TextSize = 14, TextColor3 = COL.gold,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(1, 0, 0, 18), Position = UDim2.new(0, 0, 0, 206), ZIndex = 32,
	}).Parent = panel
	local board = create("Frame", {
		BackgroundColor3 = COL.bg, BackgroundTransparency = 0.3, Size = UDim2.new(1, 0, 1, -300),
		Position = UDim2.new(0, 0, 0, 228), BorderSizePixel = 0, ZIndex = 32,
		}, { corner(10), pad(10), create("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }) }) :: Frame
	board.Parent = panel
	refs.dailyBoard = board
	refs.dailyGo = makeButton("▼  Descend", COL.accent, UDim2.new(0, 300, 0, 42), UDim2.new(1, -300, 1, -42))
	refs.dailyGo.TextColor3 = COL.bg
	refs.dailyGo.TextSize = 17
	refs.dailyGo.ZIndex = 32
	refs.dailyGo.Parent = panel
	refs.dailyGo.Activated:Connect(function()
		local classId = heroToStart()
		if not classId then return end
		overlay.Visible = false
		Net:Get(Net.Names.StartRun):FireServer(classId, nil, nil, "daily")
	end)
	local close = makeButton("Close", COL.panel2, UDim2.new(0, 140, 0, 42), UDim2.new(0, 0, 1, -42))
	close.ZIndex = 32
	close.Parent = panel
	close.Activated:Connect(function() overlay.Visible = false end)
	refs.dailyOverlay = overlay
	Net:Get(Net.Names.DailyBoard).OnClientEvent:Connect(function(d)
		UIController:FillDailyBoard(d)
	end)
end

local function boardRow(order: number, left: string, right: string, color: Color3)
	local row = create("Frame", {
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 22), LayoutOrder = order, ZIndex = 33,
	}) :: Frame
	create("TextLabel", {
		Text = left, Font = FONT_R, TextSize = 15, TextColor3 = color, BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
		Size = UDim2.new(1, -110, 1, 0), ZIndex = 34,
	}).Parent = row
	create("TextLabel", {
		Text = right, Font = FONT, TextSize = 15, TextColor3 = color, BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Right, Size = UDim2.new(0, 110, 1, 0),
		Position = UDim2.new(1, -110, 0, 0), ZIndex = 34,
	}).Parent = row
	row.Parent = refs.dailyBoard
end

function UIController:FillDailyBoard(d)
	if not refs.dailyBoard then return end
	for _, c in refs.dailyBoard:GetChildren() do
		if c:IsA("Frame") then c:Destroy() end
	end
	local rows = (d and d.rows) or {}
	if #rows == 0 then
		boardRow(1, (d and d.ok) and "No one has gone down yet today. Be the first."
		or "The board fills in once the game is published.", "", COL.dim)
		return
	end
	for i, r in rows do
		local me = r.userId == player.UserId
		local medal = i == 1 and "♛ " or ""
		boardRow(i, ("%d.  %s%s"):format(r.rank or i, medal, r.name or "?"), "Floor " .. tostring(r.floor),
			me and COL.gold or (i <= 3 and COL.text or COL.dim))
	end
end

function UIController:ShowDaily()
	if not refs.dailyOverlay then return end
	local info = (lastProfile and lastProfile.daily) or {}
	local day = info.day or Daily.day()
	local left = info.secondsLeft or Daily.secondsLeft()
	refs.dailyTitle.Text = "Daily Descent  ·  " .. Daily.label(day)
	refs.dailySub.Text = ("Everyone gets the same dungeon today. A new one opens in %dh %02dm."):format(
		math.floor(left / 3600), math.floor(left % 3600 / 60))
	local pact = Pacts.ById[info.pact or Daily.pactFor(day)]
	refs.dailyTwist.Text = pact and ('<font color="#FF785A">TODAY\'S TWIST</font>   %s  %s\n<font size="14">%s</font>'):format(pact.Icon, pact.Name, pact.Desc) or ""
	if info.played then
		refs.dailyStatus.Text = ('Ranked attempt spent%s. Practice runs are still open.'):format(
			info.best and (' · you reached <font color="#%s">floor %d</font>'):format(COL.gold:ToHex(), info.best) or "")
		refs.dailyGo.Text = "▼  Practice run"
	else
		refs.dailyStatus.Text = ('Your first attempt today is <font color="#%s">ranked</font> and earns <font color="#%s">×%d Echoes</font>. Make it count.'):format(
			COL.gold:ToHex(), COL.gold:ToHex(), Daily.ECHO_MULT)
		refs.dailyGo.Text = "▼  Descend (ranked)"
	end
	local classId = heroToStart()
	local cls = classId and Classes[classId]
	if cls then refs.dailyGo.Text ..= "  ·  " .. cls.Name end
	for _, c in refs.dailyBoard:GetChildren() do
		if c:IsA("Frame") then c:Destroy() end
	end
	boardRow(1, "Reading the board…", "", COL.dim)
	Net:Get(Net.Names.RequestDailyBoard):FireServer()
	refs.dailyOverlay.Visible = true
end

-- The Codex: a bestiary, armory and boon book that fills in as you play
local CODEX_TABS = { "Foes", "Arsenal", "Boons", "Gear" }
local codexTab = "Foes"
local function buildCodexOverlay()
	local overlay = create("TextButton", {
		Name = "CodexOverlay", Text = "", AutoButtonColor = false, BackgroundColor3 = COL.bg,
		BackgroundTransparency = 0.25, Size = UDim2.new(1, 0, 1, 0), BorderSizePixel = 0,
		Visible = false, ZIndex = 30,
	}) :: TextButton
	overlay.Parent = gui
	local panel = create("Frame", {
		BackgroundColor3 = COL.panel, Size = UDim2.new(0, 900, 0, 620),
		Position = UDim2.new(0.5, -450, 0.5, -310), BorderSizePixel = 0, ZIndex = 31,
		}, { corner(14), pad(18), edge() }) :: Frame
	panel.Parent = overlay
	create("TextLabel", {
		Text = "The Codex", Font = FONT_T, TextSize = 32, TextColor3 = COL.gold,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(0.5, 0, 0, 36), ZIndex = 32,
	}).Parent = panel
	refs.codexSub = create("TextLabel", {
		Text = "", Font = FONT_R, TextSize = 14, TextColor3 = COL.dim, BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 0, 20),
		Position = UDim2.new(0, 0, 0, 38), ZIndex = 32,
	}) :: TextLabel
	refs.codexSub.Parent = panel
	refs.codexTabs = {}
	for i, name in CODEX_TABS do
		local b = makeButton(name, COL.panel2, UDim2.new(0, 104, 0, 34), UDim2.new(1, -440 + (i - 1) * 112, 0, 0))
		b.TextSize = 16
		b.ZIndex = 32
		b.Parent = panel
		b.Activated:Connect(function() UIController:ShowCodex(name) end)
		refs.codexTabs[name] = b
	end
	local list = create("ScrollingFrame", {
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, -124), Position = UDim2.new(0, 0, 0, 70),
		BorderSizePixel = 0, ScrollBarThickness = 6, CanvasSize = UDim2.new(0, 0, 0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarImageColor3 = COL.gold, ZIndex = 32,
		}, {
			create("UIGridLayout", {
				CellSize = UDim2.new(0, 202, 0, 118), CellPadding = UDim2.new(0, 10, 0, 10),
				SortOrder = Enum.SortOrder.LayoutOrder,
			}),
	}) :: ScrollingFrame
	list.Parent = panel
	refs.codexList = list
	local close = makeButton("Close", COL.panel2, UDim2.new(0, 160, 0, 38), UDim2.new(0.5, -80, 1, -38))
	close.ZIndex = 32
	close.Parent = panel
	close.Activated:Connect(function() overlay.Visible = false end)
	refs.codexOverlay = overlay
end

-- icon = { glyph, colour, rarity } draws a framed icon at the card's top-left
local function codexCard(order: number, found: boolean, accent: Color3, title: string, tagline: string, body: string, footer: string?, icon: { any }?)
	local card = create("Frame", {
		BackgroundColor3 = found and COL.panel2 or COL.bg, BorderSizePixel = 0, LayoutOrder = order, ZIndex = 33,
		}, { corner(10), pad(9), create("UIStroke", {
			Color = accent, Thickness = found and 1.5 or 1, Transparency = found and 0.1 or 0.8,
	}) }) :: Frame
	local indent = 0
	if icon then
		local IconFactory = require(script.Parent.IconFactory)
		-- undiscovered entries show a dark silhouette of their icon, not a bare "?"
		IconFactory.make(icon[1] or "question", {
			size = 36, color = found and icon[2] or Color3.fromRGB(70, 64, 76), rarity = found and icon[3] or "Common",
			parent = card, zIndex = 34, dim = not found,
		})
		indent = 44
	end
	create("TextLabel", {
		Text = found and title or "? ? ?", Font = FONT_H, TextSize = 16, TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = found and COL.text or COL.dim, BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, -indent, 0, 20), Position = UDim2.new(0, indent, 0, 0), ZIndex = 34,
	}).Parent = card
	create("TextLabel", {
		Text = tagline, Font = FONT, TextSize = 11, TextColor3 = found and accent or COL.dim,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(1, -indent, 0, 14), Position = UDim2.new(0, indent, 0, 21), ZIndex = 34,
	}).Parent = card
	create("TextLabel", {
		Text = body, RichText = true, Font = FONT_R, TextSize = 12, TextColor3 = found and COL.text or COL.dim,
		TextTransparency = found and 0.1 or 0.3, BackgroundTransparency = 1, TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
		Size = UDim2.new(1, 0, 1, -56), Position = UDim2.new(0, 0, 0, 38), ZIndex = 34,
	}).Parent = card
	if footer then
		create("TextLabel", {
			Text = footer, Font = FONT, TextSize = 11, TextColor3 = COL.gold, RichText = true,
			BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
			Size = UDim2.new(1, 0, 0, 14), AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 1, 0), ZIndex = 34,
		}).Parent = card
	end
	card.Parent = refs.codexList
end

-- which family/style evolves into a relic, for its locked hint
local RELIC_RECIPE = {}
for key, evo in Weapons.EVOLUTIONS do
	local family, wtype = string.match(key, "^(%w+):(%w+)$")
	RELIC_RECIPE[evo.Into] = { family = family, type = wtype, set = evo.Set }
end
local TYPE_WORD = { Melee = "Melee", Ranged = "Ranged", AoE = "Area" }
-- codex icon for a foe, by its special move
local FOE_GLYPH = { charge = "dash", leap = "wing", stomp = "hammer", fan = "arrows", blink = "ghost", summon = "skull", split = "drop" }
local RARITY_ORDER = { Common = 1, Uncommon = 2, Rare = 3, Epic = 4, Legendary = 5 }

function UIController:ShowCodex(tab: string?)
	if not refs.codexOverlay then return end
	codexTab = tab or codexTab
	for name, b in refs.codexTabs do
		b.BackgroundColor3 = name == codexTab and COL.gold or COL.panel2
		b.TextColor3 = name == codexTab and COL.bg or COL.text
	end
	for _, c in refs.codexList:GetChildren() do
		if c:IsA("Frame") then c:Destroy() end
	end
	local book = (lastProfile and lastProfile.codex) or {}
	local foes, weapons, boons = book.foes or {}, book.weapons or {}, book.boons or {}
	local found, total = 0, 0
	if codexTab == "Foes" then
		for i, id in Codex.FOE_ORDER do
			local e = Enemies[id]
			if not e then continue end
			local kills = foes[id] or 0
			local isBoss = e.IsBoss == true
			local seen = kills > 0
			total += 1
			if seen then found += 1 end
			local stars = Codex.stars(kills)
			local glyph = isBoss and "crown" or FOE_GLYPH[e.Behavior or ""] or (e.Ranged and "orb") or "fang"
			codexCard(i, seen, isBoss and COL.gold or Color3.fromRGB(200, 90, 80), e.Name,
				(isBoss and "BOSS" or "FOE") .. (seen and ("  ·  " .. Util.abbreviate(kills) .. " slain") or ""),
				seen and (Codex.FOE_LORE[id] or "") or "Not yet met in the deep.",
				seen and (string.rep("★", stars) .. string.rep("☆", #Codex.MASTERY_KILLS - stars)) or nil,
				{ glyph, isBoss and COL.gold or e.Color, isBoss and "Legendary" or "Common" })
		end
	elseif codexTab == "Arsenal" then
		local ids = {}
		for id, w in Weapons do
			if type(w) == "table" and w.Id then table.insert(ids, id) end
		end
		table.sort(ids, function(a, b)
			local wa, wb = Weapons[a], Weapons[b]
			if (wa.Relic == true) ~= (wb.Relic == true) then return wb.Relic == true end
			local ra, rb = RARITY_ORDER[wa.Rarity] or 1, RARITY_ORDER[wb.Rarity] or 1
			if ra ~= rb then return ra < rb end
			return wa.Name < wb.Name
		end)
		for i, id in ids do
			local w = Weapons[id]
			local have = weapons[id] == true
			total += 1
			if have then found += 1 end
			local rc = Util.rarityColor(w.Rarity)
			local body, footer
			if w.Relic then
				local r = RELIC_RECIPE[id]
				body = have and w.Description or "A unique relic. Only a boss can drop it, and rarely."
				footer = r and ("Evolve: %s %s + %d %s boons"):format(TYPE_WORD[r.type] or r.type, r.family, Weapons.EVOLVE_AT, r.set) or nil
			else
				local rarity = string.lower(w.Rarity)
				body = have and w.Description or ("%s %s %s weapon, still out there."):format(
					string.find(rarity, "^[aeiou]") and "An" or "A", rarity, string.lower(TYPE_WORD[w.Type] or w.Type))
				footer = have and Weapons.statLine(id) or nil
			end
			-- the weapon's effect, in its colour
			local tr = Weapons.traitOf(id)
			if have and tr then
				body = ('<font color="#%s"><b>%s:</b></font> %s\n%s'):format(tr.Color:ToHex(), tr.Name, Weapons.traitText(tr), body)
			end
			local IconFactory = require(script.Parent.IconFactory)
			codexCard(i, have, rc, w.Name, string.upper(w.Rarity) .. (w.Relic and "  RELIC" or "") .. "  ·  " .. Weapons.familyOf(id), body, footer,
				{ IconFactory.forItem({ kind = "weapon", family = Weapons.familyOf(id), weaponType = w.Type }), rc, w.Rarity })
		end
	elseif codexTab == "Gear" then
		-- uniques first, then sets, then every base piece
		local gearSeen, uniqueSeen, setSeen = book.gear or {}, book.uniques or {}, book.sets or {}
		local order = 0
		for _, uid in Gear.UNIQUE_ORDER do
			local u = Gear.UNIQUES[uid]
			local base = Gear.BASES[u.Base]
			local have = uniqueSeen[uid] == true
			total += 1; order += 1
			if have then found += 1 end
			local stats = {}
			for _, st in Gear.statsOf({ base = u.Base, rarity = "Legendary", plus = 0, unique = uid, affixes = {} }) do
				table.insert(stats, Gear.describe(st.s, st.v))
			end
			codexCard(order, have, Util.rarityColor("Legendary"), u.Name, "UNIQUE  ·  " .. string.upper(base.Slot),
				have and (u.Lore .. "\n" .. table.concat(stats, ", ")) or "A unique piece. Only the deep knows where it lies.", nil,
				{ require(script.Parent.IconFactory).SLOT[base.Slot] or "gem", Util.rarityColor("Legendary"), "Legendary" })
		end
		for _, sid in Gear.SET_ORDER do
			local set = Gear.SETS[sid]
			local have = setSeen[sid] == true
			total += 1; order += 1
			if have then found += 1 end
			codexCard(order, have, set.Color, set.Name, "ARMOR SET",
				have and ("(2) " .. set.TwoText .. "\n(4) " .. set.FourText) or "An armor set. Its pieces drop as Epic or Legendary.", nil,
				{ "plate", set.Color, "Epic" })
		end
		local bases = {}
		for id in Gear.BASES do table.insert(bases, id) end
		table.sort(bases, function(a, b)
			local ba, bb = Gear.BASES[a], Gear.BASES[b]
			if ba.Slot ~= bb.Slot then return (table.find(Gear.SLOTS, ba.Slot) or 0) < (table.find(Gear.SLOTS, bb.Slot) or 0) end
			return ba.Name < bb.Name
		end)
		for _, id in bases do
			local b = Gear.BASES[id]
			local have = gearSeen[id] == true
			total += 1; order += 1
			if have then found += 1 end
			codexCard(order, have, Color3.fromRGB(200, 180, 150), b.Name, string.upper(b.Slot) .. "  ·  " .. string.upper(b.Look),
				have and ("Main stat: " .. Gear.STATS[b.Main].name) or "A piece of gear you have not found yet.", nil,
				{ require(script.Parent.IconFactory).SLOT[b.Slot] or "gem", Color3.fromRGB(200, 180, 150), "Common" })
		end
	else
		local ids = {}
		for id, u in Upgrades do
			if type(u) == "table" and u.Id and not u.Filler then table.insert(ids, id) end
		end
		-- by set (legendaries last), then Common to Epic within a set
		table.sort(ids, function(a, b)
			local ta, tb = Upgrades.tagOf(a) or "~", Upgrades.tagOf(b) or "~"
			if ta ~= tb then return ta < tb end
			local ra, rb = Upgrades.rarityRank(Upgrades[a].Rarity), Upgrades.rarityRank(Upgrades[b].Rarity)
			if ra ~= rb then return ra < rb end
			return Upgrades[a].Name < Upgrades[b].Name
		end)
		for i, id in ids do
			local u = Upgrades[id]
			local have = boons[id] == true
			total += 1
			if have then found += 1 end
			local set = Upgrades.Sets[Upgrades.tagOf(id) or ""]
			codexCard(i, have, set and set.Color or COL.gold, u.Name,
				set and (string.upper(set.Name) .. " SET  ·  " .. string.upper(u.Rarity)) or "LEGENDARY  ·  NO SET",
				have and u.Description or "A boon you have not yet been offered.", nil,
				{ u.Icon or "question", set and set.Color or COL.gold, u.Rarity })
		end
	end
	refs.codexSub.Text = ("%s: %d of %d discovered (%d%%)"):format(codexTab, found, total,
		total > 0 and math.floor(found / total * 100) or 0)
	refs.codexList.CanvasPosition = Vector2.zero
	refs.codexOverlay.Visible = true
end

-- the Hub armory: every weapon a hero owns, and which one starts their runs
local function buildArmoryOverlay()
	local overlay = create("Frame", {
		Name = "ArmoryOverlay", BackgroundColor3 = COL.bg, BackgroundTransparency = 0.3,
		Size = UDim2.new(1, 0, 1, 0), BorderSizePixel = 0, Visible = false, ZIndex = 30,
	}) :: Frame
	overlay.Parent = gui
	local panel = create("Frame", {
		BackgroundColor3 = COL.panel, Size = UDim2.new(0, 560, 0, 520),
		Position = UDim2.new(0.5, -280, 0.5, -260), BorderSizePixel = 0, ZIndex = 31,
		}, { corner(14), pad(18), edge() }) :: Frame
	panel.Parent = overlay
	refs.armoryTitle = create("TextLabel", {
		Text = "Armory", Font = FONT_T, TextSize = 32, TextColor3 = COL.gold,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(1, 0, 0, 36), ZIndex = 32,
	}) :: TextLabel
	refs.armoryTitle.Parent = panel
	create("TextLabel", {
		Text = "Weapons found in runs are kept here. Pick the one this hero starts with.",
		Font = FONT_R, TextSize = 14, TextColor3 = COL.dim, BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 0, 18),
		Position = UDim2.new(0, 0, 0, 38), ZIndex = 32,
	}).Parent = panel
	local list = create("ScrollingFrame", {
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, -116), Position = UDim2.new(0, 0, 0, 66),
		BorderSizePixel = 0, ScrollBarThickness = 6, CanvasSize = UDim2.new(0, 0, 0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarImageColor3 = COL.accent, ZIndex = 32,
		}, {
			create("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
	}) :: ScrollingFrame
	list.Parent = panel
	refs.armoryList = list
	local close = makeButton("Done", COL.panel2, UDim2.new(0, 160, 0, 38), UDim2.new(0.5, -80, 1, -38))
	close.ZIndex = 32
	close.Parent = panel
	close.Activated:Connect(function() overlay.Visible = false end)
	refs.armoryOverlay = overlay
end

function UIController:ShowArmory(classInfo)
	if not refs.armoryOverlay then return end
	refs.armoryClass = classInfo.id
	refs.armoryTitle.Text = classInfo.name .. "'s Armory"
	for _, c in refs.armoryList:GetChildren() do
		if c:IsA("Frame") then c:Destroy() end
	end
	for i, wid in (classInfo.weapons or { classInfo.weapon }) do
		local w = Weapons[wid]
		if not w then continue end
		local rc = Util.rarityColor(w.Rarity)
		local isOn = wid == classInfo.equipped
		local row = create("Frame", {
			BackgroundColor3 = COL.panel2, Size = UDim2.new(1, -8, 0, 70), BorderSizePixel = 0,
			LayoutOrder = i, ZIndex = 33,
			}, { corner(10), pad(10), create("UIStroke", { Color = rc, Thickness = isOn and 2 or 1, Transparency = isOn and 0 or 0.6 }) }) :: Frame
		create("TextLabel", {
			Text = ('<font color="#%s">%s</font>  <font color="#%s">%s</font>'):format(rc:ToHex(), w.Name, COL.dim:ToHex(), string.upper(w.Rarity)),
			Font = FONT, TextSize = 17, TextColor3 = COL.text, RichText = true, BackgroundTransparency = 1,
			TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, -120, 0, 22), ZIndex = 34,
		}).Parent = row
		create("TextLabel", {
			Text = (function()
				local tr = Weapons.traitOf(wid)
				local fx = tr and ('<font color="#%s">%s:</font> %s'):format(tr.Color:ToHex(), tr.Name, Weapons.traitText(tr)) or (w.Description or "")
				return Weapons.statLine(wid) .. "\n" .. fx
			end)(), RichText = true, Font = FONT_R, TextSize = 12, TextColor3 = COL.dim,
			BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
			TextWrapped = true, Size = UDim2.new(1, -120, 0, 30), Position = UDim2.new(0, 0, 0, 22), ZIndex = 34,
		}).Parent = row
		local btn = makeButton(isOn and "Equipped" or "Equip", isOn and COL.panel or COL.accent,
			UDim2.new(0, 104, 0, 34), UDim2.new(1, -104, 0.5, -17))
		btn.TextColor3 = isOn and COL.dim or COL.bg
		btn.ZIndex = 34
		btn.Parent = row
		if not isOn then
			btn.Activated:Connect(function()
				Net:Get(Net.Names.EquipWeapon):FireServer(classInfo.id, wid)
			end)
		end
		row.Parent = refs.armoryList
	end
	refs.armoryOverlay.Visible = true
end

local function buildUpgradeOverlay()
	local overlay = create("Frame", {
		Name = "UpgradeOverlay", BackgroundColor3 = COL.bg, BackgroundTransparency = 0.25,
		Size = UDim2.new(1, 0, 1, 0), BorderSizePixel = 0, Visible = false, ZIndex = 10,
	}) :: Frame
	overlay.Parent = gui
	refs.upgradeTitle = create("TextLabel", {
		Text = "LEVEL UP", Font = FONT_T, TextSize = 46, TextColor3 = COL.gold,
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 52), Position = UDim2.new(0, 0, 0.5, -282), ZIndex = 11,
	}) :: TextLabel
	refs.upgradeTitle.Parent = overlay
	refs.upgradeHint = create("TextLabel", {
		Text = "Pick one. Collect all four boons of a colour to complete its set.", Font = FONT_R, TextSize = 16, TextColor3 = COL.dim,
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 22), Position = UDim2.new(0, 0, 0.5, -228), ZIndex = 11,
	}) :: TextLabel
	refs.upgradeHint.Parent = overlay
	local holder = create("Frame", {
		BackgroundTransparency = 1, Size = UDim2.new(0, 1100, 0, 340),
		Position = UDim2.new(0.5, -550, 0.5, -192), ZIndex = 11,
		}, {
			create("UIListLayout", {
				FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 18),
				HorizontalAlignment = Enum.HorizontalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder,
			}),
	}) :: Frame
	holder.Parent = overlay
	refs.upgradeHolder = holder
	local reroll = makeButton("Reroll", COL.panel2, UDim2.new(0, 220, 0, 42), UDim2.new(0.5, -110, 0.5, 164))
	reroll.ZIndex = 11
	reroll.TextSize = 16
	reroll.Parent = overlay
	reroll.Activated:Connect(function()
		if (refs.upgradeRerolls or 0) > 0 then Net:Get(Net.Names.RerollUpgrade):FireServer() end
	end)
	refs.upgradeReroll = reroll
	refs.upgradeOverlay = overlay
	-- notices wait while a boon is being chosen, so they never cover the cards
	overlay:GetPropertyChangedSignal("Visible"):Connect(function()
		if refs.toasts then refs.toasts.Visible = not overlay.Visible end
	end)
end

-- a build-tag chip: "MIGHT 2/3 · Warlord", in the set's colour
local function tagChip(parent: Instance, c, y: number, z: number)
	local set = Upgrades.Sets[c.tag or ""]
	local color = set and set.Color or COL.dim
	local after = (c.tagCount or 0) + 1
	local text
	if c.nextSet then
		text = ("%s  %d/%d  ·  %s"):format(string.upper(c.tag or ""), after, c.nextSet, c.setName or "")
	else
		text = ("%s  %d  ·  %s complete"):format(string.upper(c.tag or ""), after, c.setName or "")
	end
	local chip = create("TextLabel", {
		Text = text, Font = FONT, TextSize = 12, TextColor3 = color,
		BackgroundColor3 = color, BackgroundTransparency = 0.85, TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(1, 0, 0, 22), Position = UDim2.new(0, 0, 0, y), ZIndex = z,
		}, { corner(6), create("UIPadding", { PaddingLeft = UDim.new(0, 8) }) })
	chip.Parent = parent
	-- this pick completes a set: say what it unlocks
	if c.nextSet and after == c.nextSet and set then
		create("TextLabel", {
			Text = "Unlocks " .. set.Name .. ": " .. set.Description, Font = FONT, TextSize = 12,
			TextColor3 = color, BackgroundTransparency = 1, TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
			Size = UDim2.new(1, 0, 0, 30), Position = UDim2.new(0, 0, 1, -30), ZIndex = z,
		}).Parent = parent
	end
	return chip
end

local function buildShopOverlay()
	local overlay = create("Frame", {
		Name = "ShopOverlay", BackgroundColor3 = COL.bg, BackgroundTransparency = 0.35,
		Size = UDim2.new(1, 0, 1, 0), BorderSizePixel = 0, Visible = false, ZIndex = 14,
	}) :: Frame
	overlay.Parent = gui
	local panel = create("Frame", {
		BackgroundColor3 = COL.panel, Size = UDim2.new(0, 960, 0, 640),
		Position = UDim2.new(0.5, -480, 0.5, -320), BorderSizePixel = 0, ZIndex = 15,
		}, { corner(14), pad(18), edge() }) :: Frame
	panel.Parent = overlay
	create("TextLabel", {
		Text = "Wandering Merchant", Font = FONT_T, TextSize = 34, TextColor3 = COL.gold,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(0.5, 0, 0, 38), ZIndex = 16,
	}).Parent = panel
	refs.shopGold = create("TextLabel", {
		Text = "● 0", Font = FONT, TextSize = 20, TextColor3 = COL.gold,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Right,
		Size = UDim2.new(0, 160, 0, 38), Position = UDim2.new(1, -380, 0, 0), ZIndex = 16,
	}) :: TextLabel
	refs.shopGold.Parent = panel
	local reroll = makeButton("Reroll", COL.panel2, UDim2.new(0, 200, 0, 36), UDim2.new(1, -200, 0, 1))
	reroll.ZIndex = 16
	reroll.TextSize = 15
	reroll.Parent = panel
	reroll.Activated:Connect(function() Net:Get(Net.Names.RerollShop):FireServer() end)
	refs.shopReroll = reroll
	local itemHolder = create("Frame", {
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, -104), Position = UDim2.new(0, 0, 0, 52), ZIndex = 16,
		}, {
			create("UIGridLayout", {
				CellSize = UDim2.new(0, 222, 0, 232), CellPadding = UDim2.new(0, 12, 0, 12),
				HorizontalAlignment = Enum.HorizontalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder,
			}),
	}) :: Frame
	itemHolder.Parent = panel
	refs.shopItems = itemHolder
	local close = makeButton("Leave", COL.panel2, UDim2.new(0, 180, 0, 38), UDim2.new(0.5, -90, 1, -40))
	close.ZIndex = 16
	close.Parent = panel
	close.Activated:Connect(function() overlay.Visible = false end)
	refs.shopOverlay = overlay
end
-- one stat line on a boon card: "Damage  +15% → +32%"
local function statLine(parent: Instance, stat, level: number, y: number, z: number, color: Color3)
	local now = Upgrades.statAt(stat, level)
	local nxt = Upgrades.statAt(stat, level + 1)
	local hex = color:ToHex()
	local text
	if level <= 0 then
		text = ('%s  <font color="#%s"><b>%s</b></font>'):format(stat[1], hex, nxt)
	else
		text = ('%s  <font color="#9A8F80">%s</font>  →  <font color="#%s"><b>%s</b></font>'):format(stat[1], now, hex, nxt)
	end
	create("TextLabel", {
		Text = text, RichText = true, Font = FONT_R, TextSize = 15, TextColor3 = COL.text,
		BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(1, 0, 0, 19), Position = UDim2.new(0, 0, 0, y), ZIndex = z,
	}).Parent = parent
end

function UIController:ShowShop(d)
	if not refs.shopOverlay then return end
	local gold = d.gold or 0
	refs.shopGold.Text = "● " .. Util.abbreviate(gold)
	if d.rerollCost then
		refs.shopReroll.Text = ("Reroll stock  ● %d"):format(d.rerollCost)
		refs.shopReroll.TextColor3 = gold >= d.rerollCost and COL.text or COL.dim
	end
	for _, c in refs.shopItems:GetChildren() do
		if c:IsA("Frame") then c:Destroy() end
	end
	local KIND = { boon = "BOON", weapon = "WEAPON", potion = "POTION", heal = "SERVICE" }
	local order = 0
	for _, item in (d.items or {}) do
		order += 1
		local rc = Util.rarityColor(item.rarity)
		local sold = item.sold == true
		local affordable = gold >= item.cost
		local card = create("Frame", {
			BackgroundColor3 = COL.panel2, BackgroundTransparency = sold and 0.5 or 0,
			BorderSizePixel = 0, LayoutOrder = order, ZIndex = 16,
			}, { corner(10), pad(12), create("UIStroke", { Color = rc, Thickness = 2, Transparency = sold and 0.75 or 0 }) }) :: Frame
		create("TextLabel", {
			Text = ("%s · %s"):format(string.upper(item.rarity or ""), KIND[item.kind] or ""), Font = FONT, TextSize = 12,
			TextColor3 = rc, TextTransparency = sold and 0.5 or 0,
			BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
			Size = UDim2.new(1, 0, 0, 14), ZIndex = 17,
		}).Parent = card
		create("TextLabel", {
			Text = item.name or "?", Font = FONT_H, TextSize = 18, TextColor3 = COL.text,
			TextTransparency = sold and 0.5 or 0,
			BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true,
			Size = UDim2.new(1, -50, 0, 40), Position = UDim2.new(0, 0, 0, 16), ZIndex = 17,
		}).Parent = card
		-- the item's icon, top-right
		do
			local IconFactory = require(script.Parent.IconFactory)
			local glyph, color = "question", rc
			if item.kind == "boon" then
				local def = Upgrades[item.id or ""]
				local set = Upgrades.Sets[item.tag or ""]
				glyph = def and def.Icon or "question"
				color = set and set.Color or rc
			elseif item.kind == "weapon" then
				local w = Weapons[item.id or ""]
				glyph = IconFactory.forItem({ kind = "weapon", family = w and Weapons.familyOf(item.id), weaponType = w and w.Type })
			else
				glyph = IconFactory.forItem(item)
				color = item.kind == "heal" and Color3.fromRGB(220, 90, 100) or Color3.fromRGB(120, 200, 230)
			end
			IconFactory.make(glyph, {
				size = 46, color = color, rarity = item.rarity or "Common", zIndex = 17, dim = sold,
				position = UDim2.new(1, 0, 0, 0), anchor = Vector2.new(1, 0), parent = card,
			})
		end
		local y = 58
		if item.kind == "boon" and item.tag then
			tagChip(card, item, y, 17)
			y += 28
			local def = Upgrades[item.id or ""]
			if def and def.Stats and not sold then
				for _, stat in def.Stats do
					statLine(card, stat, item.stacks or 0, y, 17, Color3.fromRGB(140, 230, 140))
					y += 19
				end
				y += 4
			end
		elseif item.kind == "weapon" and item.stats then
			create("TextLabel", {
				Text = item.stats, Font = FONT, TextSize = 12, TextColor3 = COL.accent,
				BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true,
				Size = UDim2.new(1, 0, 0, 16), Position = UDim2.new(0, 0, 0, y), ZIndex = 17,
			}).Parent = card
			y += 20
		end
		create("TextLabel", {
			Text = item.description or "", Font = FONT_R, TextSize = 13, TextColor3 = COL.dim,
			TextTransparency = sold and 0.5 or 0,
			BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top, TextWrapped = true,
			Size = UDim2.new(1, 0, 1, -(y + 44)), Position = UDim2.new(0, 0, 0, y), ZIndex = 17,
		}).Parent = card
		local label = sold and "SOLD" or (affordable and ("● " .. tostring(item.cost)) or ("● %d   (need %d more)"):format(item.cost, item.cost - gold))
		local buy = makeButton(label, (not sold and affordable) and COL.gold or COL.panel,
			UDim2.new(1, 0, 0, 34), UDim2.new(0, 0, 1, -34))
		buy.TextColor3 = (not sold and affordable) and COL.bg or COL.dim
		buy.TextSize = 15
		buy.ZIndex = 17
		buy.AutoButtonColor = not sold
		buy.Parent = card
		local slot = item.slot
		buy.Activated:Connect(function()
			if sold then return end
			Net:Get(Net.Names.BuyShopItem):FireServer(slot)
		end)
		card.Parent = refs.shopItems
	end
	refs.shopOverlay.Visible = true
end
function UIController:ShowUpgradeChoices(d)
	if not refs.upgradeOverlay then return end
	if ctx and ctx.state then ctx.state.choosingUpgrade = true end
	local IconFactory = require(script.Parent.IconFactory)
	local UIS = game:GetService("UserInputService")
	local GuiService = game:GetService("GuiService")
	local choices = d.choices or d
	refs.upgradeRerolls = d.rerolls or 0
	refs.upgradeReroll.Text = ("Reroll  (%d left)"):format(refs.upgradeRerolls)
	refs.upgradeReroll.TextColor3 = refs.upgradeRerolls > 0 and COL.text or COL.dim
	-- nothing left to roll for once every boon is taken
	local onlyFillers = #choices > 0
	for _, c in choices do if not (Upgrades[c.id] and Upgrades[c.id].Filler) then onlyFillers = false end end
	refs.upgradeReroll.Visible = not onlyFillers
	if onlyFillers then refs.upgradeRerolls = 0 end
	refs.upgradeTitle.Text = d.level and ("LEVEL " .. d.level) or "LEVEL UP"
	for _, child in refs.upgradeHolder:GetChildren() do
		if child:IsA("TextButton") then child:Destroy() end
	end
	if refs.upgradeKeys then refs.upgradeKeys:Disconnect(); refs.upgradeKeys = nil end
	local armed = false
	task.delay(0.45, function() armed = true end)
	local cards = {}
	local function choose(c)
		if not armed or not refs.upgradeOverlay.Visible then return end
		Net:Get(Net.Names.SelectUpgrade):FireServer(c.id)
		refs.upgradeOverlay.Visible = false
		if refs.upgradeKeys then refs.upgradeKeys:Disconnect(); refs.upgradeKeys = nil end
		if ctx and ctx.state then ctx.state.choosingUpgrade = false end
	end
	local touch = UIS.TouchEnabled and not UIS.KeyboardEnabled
	local order = 0
	for _, c in choices do
		order += 1
		local def = Upgrades[c.id] or {}
		local rc = Util.rarityColor(c.rarity)
		local set = Upgrades.Sets[c.tag or ""]
		local tagColor = set and set.Color or COL.gold
		local level = c.stacks or 0
		local maxL = c.maxStacks or def.MaxStacks or 1
		local card = create("TextButton", {
			Text = "", BackgroundColor3 = Color3.new(1, 1, 1), Size = UDim2.new(0, 252, 1, 0),
			BorderSizePixel = 0, AutoButtonColor = false, LayoutOrder = order, ZIndex = 12,
			Selectable = true,
			}, { corner(14), create("UIPadding", {
				PaddingLeft = UDim.new(0, 16), PaddingRight = UDim.new(0, 16), PaddingTop = UDim.new(0, 12), PaddingBottom = UDim.new(0, 12),
		}) }) :: TextButton
		local cardStroke = create("UIStroke", { Color = rc, Thickness = 2.5, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }) :: UIStroke
		cardStroke.Parent = card
		create("UIGradient", {
			Rotation = 90,
			Color = ColorSequence.new(COL.panel:Lerp(tagColor, 0.28), COL.panel:Lerp(COL.bg, 0.4)),
			Transparency = NumberSequence.new(0, 0),
		}).Parent = card
		local scale = create("UIScale", { Scale = 1 }) :: UIScale
		scale.Parent = card
		-- rarity ribbon and level state
		create("TextLabel", {
			Text = string.upper(c.rarity), Font = FONT, TextSize = 12, TextColor3 = rc,
			BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
			Size = UDim2.new(0.5, 0, 0, 14), ZIndex = 13,
		}).Parent = card
		local state = def.Filler and "REPEATABLE" or (c.rarity == "Legendary" and "ONE OF A KIND") or (c.tag and ("PIECE %d/4"):format((c.tagCount or 0) + 1)) or "NEW"
		create("TextLabel", {
			Text = state, Font = FONT, TextSize = 12, TextColor3 = level <= 0 and COL.gold or COL.text,
			BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Right,
			Size = UDim2.new(0.5, 0, 0, 14), Position = UDim2.new(0.5, 0, 0, 0), ZIndex = 13,
		}).Parent = card
		-- the icon
		local icon = IconFactory.make(def.Icon or IconFactory.TAG[c.tag or ""] or "question", {
			size = 84, color = tagColor, rarity = c.rarity, zIndex = 13,
			position = UDim2.new(0.5, 0, 0, 22), anchor = Vector2.new(0.5, 0),
		})
		icon.Parent = card
		create("TextLabel", {
			Text = c.name, Font = FONT_H, TextSize = 22, TextColor3 = COL.text,
			BackgroundTransparency = 1, TextWrapped = true,
			Size = UDim2.new(1, 0, 0, 26), Position = UDim2.new(0, 0, 0, 112), ZIndex = 13,
		}).Parent = card
		-- the set's four pieces: held ones lit, this one ringed, the rest dim
		local members = c.tag and Upgrades.SET_MEMBERS[c.tag]
		if members then
			local held = refs.lastBoons or {}
			local row = create("Frame", {
				BackgroundTransparency = 1, Size = UDim2.new(0, #members * 24 - 4, 0, 20), AnchorPoint = Vector2.new(0.5, 0),
				Position = UDim2.new(0.5, 0, 0, 140), ZIndex = 13,
				}, { create("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }) })
			for i, mid in members do
				local m = Upgrades[mid]
				local have = (held[mid] or 0) > 0
				local this = mid == c.id
				local cell = create("Frame", { BackgroundTransparency = 1, Size = UDim2.new(0, 20, 0, 20), LayoutOrder = i, ZIndex = 13 })
				IconFactory.make(m.Icon or "question", { size = 20, color = tagColor, rarity = m.Rarity, dim = not (have or this), parent = cell, zIndex = 13 })
				if this then
					create("UIStroke", { Color = Color3.new(1, 1, 1), Thickness = 2 }).Parent = cell:FindFirstChildWhichIsA("Frame")
				end
				cell.Parent = row
			end
			row.Parent = card
		end
		local y = 162
		if c.tag then tagChip(card, c, y, 13); y += 30 end
		-- what it does: stat lines (now → next) or the description
		if def.Stats and #def.Stats > 0 then
			for _, stat in def.Stats do
				statLine(card, stat, level, y, 13, Color3.fromRGB(140, 230, 140))
				y += 20
			end
			y += 4
		end
		create("TextLabel", {
			Text = c.description, Font = FONT_R, TextSize = 14, TextColor3 = COL.dim,
			BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top, TextWrapped = true,
			Size = UDim2.new(1, 0, 1, -(y + 34)), Position = UDim2.new(0, 0, 0, y), ZIndex = 13,
		}).Parent = card
		-- a boon of the weapon's evolution set says so
		local evo = refs.lastEvolution
		local footer = nil
		if evo and evo.into and c.tag == evo.set then
			footer = ("◆ Evolves %s  (%d/%d)"):format(evo.into, math.min(evo.have + 1, evo.need), evo.need)
		end
		-- what the set gives once complete (unless this pick completes it: the chip says so)
		local after = (c.tagCount or 0) + 1
		if set and not footer and not (c.nextSet and after == c.nextSet) then
			create("TextLabel", {
				Text = ('<font color="#%s"><b>%s</b></font> (all 4): %s'):format(tagColor:ToHex(), set.Name, set.Description),
				RichText = true, Font = FONT_R, TextSize = 12, TextColor3 = COL.dim, TextWrapped = true,
				BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Bottom,
				Size = UDim2.new(1, -26, 0, 32), AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 1, 0), ZIndex = 13,
			}).Parent = card
		end
		if footer then
			create("TextLabel", {
				Text = footer, Font = FONT, TextSize = 13, TextColor3 = COL.gold, TextXAlignment = Enum.TextXAlignment.Left,
				BackgroundTransparency = 1, Size = UDim2.new(1, -30, 0, 16), AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.new(0, 0, 1, 0), ZIndex = 13,
			}).Parent = card
		end
		if not touch then
			create("TextLabel", {
				Text = tostring(order), Font = FONT, TextSize = 13, TextColor3 = COL.dim,
				BackgroundColor3 = COL.panel2, Size = UDim2.new(0, 22, 0, 22), AnchorPoint = Vector2.new(1, 1),
				Position = UDim2.new(1, 4, 1, 4), ZIndex = 14,
				}, { corner(6) }).Parent = card
		end
		-- hover / focus lift
		local function lift(on: boolean)
			TweenService:Create(scale, TweenInfo.new(0.12), { Scale = on and 1.04 or 1 }):Play()
			cardStroke.Thickness = on and 4 or 2.5
		end
		card.MouseEnter:Connect(function() lift(true) end)
		card.MouseLeave:Connect(function() lift(false) end)
		card.SelectionGained:Connect(function() lift(true) end)
		card.SelectionLost:Connect(function() lift(false) end)
		card.Activated:Connect(function() choose(c) end)
		card.Parent = refs.upgradeHolder
		table.insert(cards, { card = card, c = c, scale = scale })
		-- deal the cards in
		scale.Scale = 0.85
		task.delay(0.06 * order, function()
			if scale.Parent then TweenService:Create(scale, TweenInfo.new(0.22, Enum.EasingStyle.Back), { Scale = 1 }):Play() end
		end)
	end
	-- keys 1..n pick a card; gamepad starts on the first card
	refs.upgradeKeys = UIS.InputBegan:Connect(function(input, processed)
		if processed then return end
		local n = ({ [Enum.KeyCode.One] = 1, [Enum.KeyCode.Two] = 2, [Enum.KeyCode.Three] = 3, [Enum.KeyCode.Four] = 4, [Enum.KeyCode.Five] = 5 })[input.KeyCode]
		if n and cards[n] then choose(cards[n].c) end
		if input.KeyCode == Enum.KeyCode.R and (refs.upgradeRerolls or 0) > 0 then Net:Get(Net.Names.RerollUpgrade):FireServer() end
	end)
	refs.upgradeHint.Text = touch and "Tap a boon to take it. All four of a colour complete its set."
	or "Click or press 1–" .. #cards .. " to take a boon  ·  R to reroll  ·  all four boons of a colour complete its set"
	refs.upgradeOverlay.Visible = true
	if UIS.GamepadEnabled and cards[1] then GuiService.SelectedObject = cards[1].card end
end
local function buildRunEnd()
	local screen = create("Frame", {
		Name = "RunEnd", BackgroundColor3 = COL.bg, BackgroundTransparency = 0.2,
		Size = UDim2.new(1, 0, 1, 0), BorderSizePixel = 0, Visible = false, ZIndex = 20,
	}) :: Frame
	screen.Parent = gui
	local panel = create("Frame", {
		BackgroundColor3 = COL.panel, Size = UDim2.new(0, 540, 0, 460),
		Position = UDim2.new(0.5, -270, 0.5, -230), BorderSizePixel = 0, ZIndex = 21,
		}, { corner(16), pad(20), edge() }) :: Frame
	panel.Parent = screen
	refs.runEndTitle = create("TextLabel", {
		Text = "RUN OVER", Font = FONT_T, TextSize = 48, TextColor3 = COL.bad,
		TextStrokeColor3 = Color3.fromRGB(20, 8, 8), TextStrokeTransparency = 0.3,
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 50), ZIndex = 22,
	}) :: TextLabel
	refs.runEndTitle.Parent = panel
	refs.runEndSub = create("TextLabel", {
		Text = "", Font = FONT_R, TextSize = 15, TextColor3 = COL.dim, RichText = true,
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 20), Position = UDim2.new(0, 0, 0, 50), ZIndex = 22,
	}) :: TextLabel
	refs.runEndSub.Parent = panel
	-- a ribbon for a new deepest floor
	refs.runEndRecord = create("TextLabel", {
		Text = "", Font = FONT, TextSize = 14, TextColor3 = COL.bg, Visible = false,
		BackgroundColor3 = COL.gold, Size = UDim2.new(0, 300, 0, 24), Position = UDim2.new(0.5, -150, 0, 76), ZIndex = 23,
		}, { corner(12) }) :: TextLabel
	refs.runEndRecord.Parent = panel
	-- four tiles: how deep, how strong, what you found, what you keep
	local IconFactory = require(script.Parent.IconFactory)
	refs.runEndTiles = {}
	local TILES = {
		{ key = "floor", label = "Floor", glyph = "tower", color = COL.accent },
		{ key = "level", label = "Level", glyph = "star", color = COL.xp },
		{ key = "gold", label = "Gold", glyph = "coin", color = COL.gold },
		{ key = "echoes", label = "Echoes kept", glyph = "gem", color = COL.echo },
	}
	for i, t in TILES do
		local tile = create("Frame", {
			BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, ZIndex = 22,
			Size = UDim2.new(0.25, -9, 0, 92), Position = UDim2.new((i - 1) * 0.25, (i - 1) * 3 + 0, 0, 108),
			}, { corner(10),
				create("UIGradient", { Rotation = 90, Color = ColorSequence.new(t.color:Lerp(COL.panel2, 0.78), COL.panel2) }),
				create("UIStroke", { Color = t.color, Thickness = 1, Transparency = 0.5 }) })
		tile.Parent = panel
		IconFactory.make(t.glyph, { size = 30, color = t.color, rarity = "Rare", anchor = Vector2.new(0.5, 0),
			position = UDim2.new(0.5, 0, 0, 8), parent = tile, zIndex = 23 })
		local v = create("TextLabel", {
			Text = "0", Font = FONT, TextSize = 24, TextColor3 = COL.text, BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 26), Position = UDim2.new(0, 0, 0, 40), ZIndex = 23,
		}) :: TextLabel
		v.Parent = tile
		create("TextLabel", {
			Text = string.upper(t.label), Font = FONT, TextSize = 11, TextColor3 = t.color, BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 14), Position = UDim2.new(0, 0, 0, 68), ZIndex = 23,
		}).Parent = tile
		refs.runEndTiles[t.key] = v
	end
	refs.runEndNote = create("TextLabel", {
		Text = "", Font = FONT_R, TextSize = 13, TextColor3 = COL.dim, RichText = true, TextWrapped = true,
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 34), Position = UDim2.new(0, 0, 0, 206), ZIndex = 22,
	}) :: TextLabel
	refs.runEndNote.Parent = panel
	refs.runEndBoonsHead = create("TextLabel", {
		Text = "BOONS THIS RUN", Font = FONT, TextSize = 12, TextColor3 = COL.gold,
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 16), Position = UDim2.new(0, 0, 0, 244), ZIndex = 22,
	}) :: TextLabel
	refs.runEndBoonsHead.Parent = panel
	refs.runEndSeed = create("TextLabel", {
		Text = "", Font = FONT_R, TextSize = 11, TextColor3 = COL.locked, TextXAlignment = Enum.TextXAlignment.Left,
		BackgroundTransparency = 1, Size = UDim2.new(0.2, 0, 0, 14), Position = UDim2.new(0, 0, 1, -14), ZIndex = 22,
	}) :: TextLabel
	refs.runEndSeed.Parent = panel
	-- the boons this run was built from
	refs.runEndBoons = create("Frame", {
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 112), Position = UDim2.new(0, 0, 0, 264), ZIndex = 22,
		}, { create("UIGridLayout", {
			CellSize = UDim2.new(0, 40, 0, 52), CellPadding = UDim2.new(0, 6, 0, 4),
			HorizontalAlignment = Enum.HorizontalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder,
	}) })
	refs.runEndBoons.Parent = panel
	-- after a death the way out is the castle only (no straight-back-in restart)
	local toCastle = makeButton("⌂  The Castle", COL.echo, UDim2.new(0.6, 0, 0, 46), UDim2.new(0.2, 0, 1, -46))
	toCastle.TextColor3 = COL.bg; toCastle.TextSize = 18; toCastle.ZIndex = 22
	toCastle.Parent = panel
	toCastle.Activated:Connect(function()
		screen.Visible = false
		Net:Get(Net.Names.RespawnChoice):FireServer("castle")
	end)
	refs.runEnd = screen
	-- notices slide to the side while the summary is up, so both can be read
	screen:GetPropertyChangedSignal("Visible"):Connect(function()
		if refs.toasts then
			refs.toasts.Position = screen.Visible and UDim2.new(1, -380, 0, 90) or UDim2.new(0.5, -180, 0, 90)
		end
	end)
end
function UIController:ShowRunEnd(d)
	if not refs.runEnd then return end
	-- a run can end mid level-up: drop the unanswered boon choice
	if refs.upgradeOverlay then refs.upgradeOverlay.Visible = false end
	if ctx and ctx.state then ctx.state.choosingUpgrade = false end
	local win = d.reason == "victory"
	refs.runEndTitle.Text = win and "VICTORY" or (d.won and "FALLEN BEYOND THE DUSK" or "YOU FELL")
	refs.runEndTitle.TextColor3 = (win or d.won) and COL.good or COL.bad
	if refs.dawnOverlay then refs.dawnOverlay:Destroy(); refs.dawnOverlay = nil end
	local className = d.classId and Classes[d.classId] and Classes[d.classId].Name or "Hero"
	refs.runEndSub.Text = className .. (d.killedBy and ('  ·  <font color="#E07060">slain by %s</font>'):format(d.killedBy) or "")
	refs.runEndRecord.Visible = d.newBest == true
	refs.runEndRecord.Text = ("★ NEW RECORD — deeper than ever (was floor %d)"):format(d.prevBest or 0)
	refs.runEndTiles.floor.Text = tostring(d.floor or 0)
	refs.runEndTiles.level.Text = tostring(d.level or 1)
	refs.runEndTiles.gold.Text = Util.abbreviate(d.gold or 0)
	refs.runEndTiles.echoes.Text = Util.abbreviate(d.echoes or 0)
	refs.runEndNote.Text = ((d.gearFound or 0) > 0 and ("<b>%d gear</b> found and kept.  "):format(d.gearFound) or "")
		.. (d.dailyRanked and ("Daily bonus ×" .. Daily.ECHO_MULT .. " Echoes.  ") or "")
		.. "Spend Echoes in the castle on upgrades, heroes and looks."
	refs.runEndSeed.Text = d.daily and "Daily Descent" or ("Seed " .. tostring(d.seed))
	for _, c in refs.runEndBoons:GetChildren() do if c:IsA("Frame") then c:Destroy() end end
	local IconFactory = require(script.Parent.IconFactory)
	local ids = {}
	for id, n in d.boons or {} do if Upgrades[id] and n > 0 then table.insert(ids, id) end end
	table.sort(ids, function(a, b)
		local ra, rb = Upgrades.rarityRank(Upgrades[a].Rarity), Upgrades.rarityRank(Upgrades[b].Rarity)
		if ra ~= rb then return ra > rb end
		return Upgrades[a].Name < Upgrades[b].Name
	end)
	refs.runEndBoonsHead.Text = #ids > 0 and ("BOONS THIS RUN  ·  " .. #ids) or "NO BOONS TAKEN THIS RUN"
	for i, id in ids do
		if i > 20 then break end
		local def = Upgrades[id]
		local set = Upgrades.Sets[Upgrades.tagOf(id) or ""]
		local cell = create("Frame", { BackgroundTransparency = 1, LayoutOrder = i, ZIndex = 22 })
		IconFactory.make(def.Icon or "question", { size = 40, color = set and set.Color or COL.gold, rarity = def.Rarity, parent = cell, zIndex = 22 })
		create("TextLabel", {
			Text = set and set.Name or "Legend", Font = FONT, TextSize = 10, TextColor3 = set and set.Color or COL.gold, BackgroundTransparency = 1, TextTruncate = Enum.TextTruncate.AtEnd,
			Size = UDim2.new(1, 0, 0, 12), Position = UDim2.new(0, 0, 1, -12), ZIndex = 22,
		}).Parent = cell
		cell.Parent = refs.runEndBoons
	end
	ctx.state.inRun = false
	if refs.hud then refs.hud.Visible = false end
	refs.runEnd.Visible = true
end
local function buildToasts()
	local holder = create("Frame", {
		Name = "Toasts", BackgroundTransparency = 1, Size = UDim2.new(0, 360, 0, 400),
		Position = UDim2.new(0.5, -180, 0, 90), ZIndex = 30,
		}, {
			create("UIListLayout", {
				Padding = UDim.new(0, 8), HorizontalAlignment = Enum.HorizontalAlignment.Center,
				VerticalAlignment = Enum.VerticalAlignment.Top, SortOrder = Enum.SortOrder.LayoutOrder,
			}),
	}) :: Frame
	holder.Parent = gui
	refs.toasts = holder
end
local toastOrder = 0
function UIController:Toast(text: string, rarity: string?, icon: string?, iconColor: Color3?)
	if not refs.toasts then return end
	toastOrder += 1
	-- never more than five at once: the oldest goes first
	local live = {}
	for _, c in refs.toasts:GetChildren() do if c:IsA("Frame") then table.insert(live, c) end end
	table.sort(live, function(a, b) return a.LayoutOrder < b.LayoutOrder end)
	for i = 1, #live - 4 do live[i]:Destroy() end
	local color = rarity and Util.rarityColor(rarity) or COL.accent
	local t = create("Frame", {
		BackgroundColor3 = COL.panel, BackgroundTransparency = 0.05,
		Size = UDim2.new(0, 360, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
		BorderSizePixel = 0, LayoutOrder = toastOrder, ZIndex = 31,
		}, { corner(8), create("UIStroke", { Color = color, Thickness = 2 }),
			create("UIPadding", { PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8), PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }) }) :: Frame
	local indent = 0
	if icon then
		require(script.Parent.IconFactory).make(icon, { size = 34, color = iconColor or color, rarity = rarity, zIndex = 32, parent = t })
		indent = 44
		t.UIPadding.PaddingTop = UDim.new(0, 6); t.UIPadding.PaddingBottom = UDim.new(0, 6)
	end
	local label = create("TextLabel", {
		Text = text, Font = FONT, TextSize = 16, TextColor3 = COL.text, RichText = true,
		BackgroundTransparency = 1, Size = UDim2.new(1, -indent, 0, icon and 34 or 0), Position = UDim2.new(0, indent, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y, TextWrapped = true, ZIndex = 32,
		TextXAlignment = icon and Enum.TextXAlignment.Left or Enum.TextXAlignment.Center,
	}) :: TextLabel
	label.Parent = t
	t.Parent = refs.toasts
	local scale = create("UIScale", { Scale = 0.9 }) :: UIScale
	scale.Parent = t
	TweenService:Create(scale, TweenInfo.new(0.18, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	task.delay(#text > 60 and 4.5 or 3, function()
		if not t.Parent then return end
		local info = TweenInfo.new(0.4)
		TweenService:Create(t, info, { BackgroundTransparency = 1 }):Play()
		TweenService:Create(label, info, { TextTransparency = 1 }):Play()
		TweenService:Create(t.UIStroke, info, { Transparency = 1 }):Play()
		for _, d in t:GetDescendants() do
			if d:IsA("Frame") and d ~= t then TweenService:Create(d, info, { BackgroundTransparency = 1 }):Play() end
			if d:IsA("UIStroke") and d.Parent ~= t then TweenService:Create(d, info, { Transparency = 1 }):Play() end
		end
		task.wait(0.4)
		t:Destroy()
	end)
end
function UIController:Notify(d)
	-- a learned ability's cooldown, from the server's cast
	if d.kind == "ability" and d.slot and d.slot > 1 and refs.extraSlots and refs.extraSlots[d.slot] then
		local s = refs.extraSlots[d.slot]
		s.total = d.cooldown or 6
		s.nextReady = os.clock() + s.total
	end
	-- some notices only carry data (the ability cooldown); nothing to show
	if typeof(d.text) ~= "string" or d.text == "" then return end
	local iconColor = d.tag and Upgrades.Sets[d.tag] and Upgrades.Sets[d.tag].Color or nil
	self:Toast(ctx.keyHint and ctx.keyHint(d.text) or d.text, d.rarity, d.icon, iconColor)
end
-- ===== settings: music, effects, shake, combat text =====
local function applySettings(s)
	s = s or {}
	player:SetAttribute("OptMusic", type(s.music) == "number" and s.music or 1)
	player:SetAttribute("OptSfx", type(s.sfx) == "number" and s.sfx or 1)
	player:SetAttribute("OptShake", s.shake ~= false)
	player:SetAttribute("OptNumbers", s.numbers ~= false)
	player:SetAttribute("OptRmbAbility", s.rmbAbility == true)
	player:SetAttribute("OptFx", (s.fx == "low" or s.fx == "high") and s.fx or "auto")
end
UIController.ApplySettings = applySettings

local function currentSettings()
	return {
		music = player:GetAttribute("OptMusic") or 1, sfx = player:GetAttribute("OptSfx") or 1,
		shake = player:GetAttribute("OptShake") ~= false, numbers = player:GetAttribute("OptNumbers") ~= false,
		rmbAbility = player:GetAttribute("OptRmbAbility") == true,
		fx = player:GetAttribute("OptFx") or "auto",
	}
end

local function buildSettingsOverlay()
	local overlay = create("TextButton", {
		Name = "SettingsOverlay", Text = "", AutoButtonColor = false, BackgroundColor3 = COL.bg,
		BackgroundTransparency = 0.35, Size = UDim2.new(1, 0, 1, 0), BorderSizePixel = 0, Visible = false, ZIndex = 40,
	}) :: TextButton
	overlay.Parent = gui
	local panel = create("Frame", {
		BackgroundColor3 = COL.panel, Size = UDim2.new(0, 520, 0, 470), AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 0), BorderSizePixel = 0, ZIndex = 41,
		}, { corner(14), pad(20), edge() }) :: Frame
	panel.Parent = overlay
	create("TextLabel", {
		Text = "Settings", Font = FONT_T, TextSize = 30, TextColor3 = COL.gold, BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 0, 34), ZIndex = 42,
	}).Parent = panel
	refs.settingsRows = create("Frame", {
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, -100), Position = UDim2.new(0, 0, 0, 50), ZIndex = 42,
		}, { create("UIListLayout", { Padding = UDim.new(0, 12), SortOrder = Enum.SortOrder.LayoutOrder }) })
	refs.settingsRows.Parent = panel
	local close = makeButton("Done", COL.gold, UDim2.new(0, 160, 0, 40), UDim2.new(0.5, -80, 1, -40))
	close.TextColor3 = COL.bg
	close.ZIndex = 42
	close.Parent = panel
	close.Activated:Connect(function()
		overlay.Visible = false
		Net:Get(Net.Names.SaveSettings):FireServer(currentSettings())
	end)
	refs.settingsOverlay = overlay
end

function UIController:ShowSettings()
	if not refs.settingsOverlay then return end
	for _, c in refs.settingsRows:GetChildren() do if c:IsA("Frame") then c:Destroy() end end
	local s = currentSettings()
	local function row(order: number, label: string, options: { any }, current: any, onPick: (any) -> ())
		local r = create("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 38), LayoutOrder = order, ZIndex = 42 })
		create("TextLabel", {
			Text = label, Font = FONT, TextSize = 16, TextColor3 = COL.text, BackgroundTransparency = 1,
			TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(0, 160, 1, 0), ZIndex = 42,
		}).Parent = r
		local w = math.floor(310 / #options) - 6
		for i, opt in options do
			local on = opt[2] == current
			local b = makeButton(opt[1], on and COL.gold or COL.panel2, UDim2.new(0, w, 1, 0), UDim2.new(0, 160 + (i - 1) * (w + 6), 0, 0))
			b.TextSize = 14
			b.TextColor3 = on and COL.bg or COL.text
			b.ZIndex = 43
			b.Parent = r
			b.Activated:Connect(function() onPick(opt[2]); UIController:ShowSettings() end)
		end
		r.Parent = refs.settingsRows
	end
	local VOL = { { "Off", 0 }, { "25%", 0.25 }, { "50%", 0.5 }, { "75%", 0.75 }, { "100%", 1 } }
	local ONOFF = { { "On", true }, { "Off", false } }
	row(1, "Music", VOL, s.music, function(v) player:SetAttribute("OptMusic", v) end)
	row(2, "Sound effects", VOL, s.sfx, function(v) player:SetAttribute("OptSfx", v) end)
	row(3, "Screen shake", ONOFF, s.shake, function(v) player:SetAttribute("OptShake", v) end)
	row(4, "Combat text", ONOFF, s.numbers, function(v) player:SetAttribute("OptNumbers", v) end)
	row(5, "Right mouse", { { "Camera", false }, { "Ability", true } }, s.rmbAbility, function(v)
		player:SetAttribute("OptRmbAbility", v)
		UIController:RefreshControlHints()
	end)
	-- lighter effects for slower phones (Auto follows the device and graphics level)
	row(6, "Effects", { { "Auto", "auto" }, { "Low", "low" }, { "High", "high" } }, s.fx, function(v)
		player:SetAttribute("OptFx", v)
	end)
	refs.settingsOverlay.Visible = true
end

-- a small square button with an icon, for the HUD
local function iconButton(parent: Instance, glyph: string, color: Color3, tip: string, pos: UDim2, onClick)
	local IconFactory = require(script.Parent.IconFactory)
	local b = create("TextButton", {
		Text = "", AutoButtonColor = true, BackgroundTransparency = 1, Size = UDim2.new(0, 40, 0, 40),
		Position = pos, ZIndex = 9, Name = tip,
	}) :: TextButton
	local icon = IconFactory.make(glyph, { size = 40, color = color, rarity = "Common", zIndex = 9, parent = b })
	icon.Active = false
	b.Parent = parent
	b.Activated:Connect(onClick)
	return b
end

-- ===== the build sheet: every boon held, its level and what it adds =====
local function buildBuildOverlay()
	local overlay = create("TextButton", {
		Name = "BuildOverlay", Text = "", AutoButtonColor = false, BackgroundColor3 = COL.bg,
		BackgroundTransparency = 0.3, Size = UDim2.new(1, 0, 1, 0), BorderSizePixel = 0, Visible = false, ZIndex = 38,
	}) :: TextButton
	overlay.Parent = gui
	overlay.Activated:Connect(function() overlay.Visible = false end)
	local panel = create("TextButton", {
		Text = "", AutoButtonColor = false, BackgroundColor3 = COL.panel, Size = UDim2.new(0, 820, 0, 560), AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 0), BorderSizePixel = 0, ZIndex = 39,
		}, { corner(14), pad(18), edge() }) :: TextButton
	panel.Parent = overlay
	create("TextLabel", {
		Text = "Your Build", Font = FONT_T, TextSize = 30, TextColor3 = COL.gold, BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(0.6, 0, 0, 34), ZIndex = 40,
	}).Parent = panel
	refs.buildSub = create("TextLabel", {
		Text = "", Font = FONT_R, TextSize = 13, TextColor3 = COL.dim, BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 0, 18), Position = UDim2.new(0, 0, 0, 36), ZIndex = 40,
	})
	refs.buildSub.Parent = panel
	refs.buildList = create("ScrollingFrame", {
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, -110), Position = UDim2.new(0, 0, 0, 62),
		BorderSizePixel = 0, ScrollBarThickness = 6, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarImageColor3 = COL.gold, ZIndex = 40,
		}, { create("UIGridLayout", { CellSize = UDim2.new(0, 386, 0, 132), CellPadding = UDim2.new(0, 10, 0, 10), SortOrder = Enum.SortOrder.LayoutOrder }) })
	refs.buildList.Parent = panel
	local close = makeButton("Close", COL.panel2, UDim2.new(0, 160, 0, 38), UDim2.new(0.5, -80, 1, -38))
	close.ZIndex = 40
	close.Parent = panel
	close.Activated:Connect(function() overlay.Visible = false end)
	refs.buildOverlay = overlay
end

function UIController:ShowBuild()
	if not refs.buildOverlay then return end
	local IconFactory = require(script.Parent.IconFactory)
	local boons = refs.lastBoons or {}
	for _, c in refs.buildList:GetChildren() do if c:IsA("Frame") then c:Destroy() end end
	local function has(id) return (boons[id] or 0) > 0 end
	-- one block per set: its four pieces and the completion bonus; started sets first
	local tags = {}
	local counts = Upgrades.tagCounts(boons)
	for tag in Upgrades.Sets do table.insert(tags, tag) end
	table.sort(tags, function(a, b)
		local na, nb = counts[a] or 0, counts[b] or 0
		if na ~= nb then return na > nb end
		return a < b
	end)
	local done, total = 0, 0
	local function block(order: number, title: string, sub: string, color: Color3, lit: boolean, ids: { string })
		local f = create("Frame", {
			BackgroundColor3 = lit and color:Lerp(COL.panel, 0.8) or COL.panel2, BorderSizePixel = 0, LayoutOrder = order, ZIndex = 40,
			}, { corner(10), create("UIStroke", { Color = color, Thickness = lit and 2 or 1, Transparency = lit and 0 or 0.55 }) })
		create("TextLabel", {
			Text = title, RichText = true, Font = FONT_H, TextSize = 16, TextColor3 = COL.text, BackgroundTransparency = 1,
			TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, -16, 0, 20), Position = UDim2.new(0, 10, 0, 6), ZIndex = 41,
		}).Parent = f
		create("TextLabel", {
			Text = sub, RichText = true, Font = FONT_R, TextSize = 12, TextColor3 = COL.dim, BackgroundTransparency = 1, TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
			Size = UDim2.new(1, -16, 0, 30), Position = UDim2.new(0, 10, 0, 26), ZIndex = 41,
		}).Parent = f
		local row = create("Frame", {
			BackgroundTransparency = 1, Size = UDim2.new(1, -16, 0, 68), Position = UDim2.new(0, 8, 0, 58), ZIndex = 41,
			}, { create("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }) })
		for i, id in ids do
			local def = Upgrades[id]
			local got = has(id)
			local cell = create("Frame", { BackgroundTransparency = 1, Size = UDim2.new(0, 88, 1, 0), LayoutOrder = i, ZIndex = 41 })
			-- unowned pieces show their real icon, greyed, so a build can be planned
			IconFactory.make(def.Icon or "question", {
				size = 44, color = got and color or color:Lerp(Color3.fromRGB(90, 84, 96), 0.7), rarity = def.Rarity, dim = not got,
				position = UDim2.new(0.5, 0, 0, 0), anchor = Vector2.new(0.5, 0), parent = cell, zIndex = 41,
			})
			create("TextLabel", {
				Text = def.Name, Font = got and FONT or FONT_R, TextSize = 11,
				TextColor3 = got and COL.text or Util.rarityColor(def.Rarity), TextTransparency = got and 0 or 0.4,
				BackgroundTransparency = 1, TextTruncate = Enum.TextTruncate.AtEnd,
				Size = UDim2.new(1, 0, 0, 14), Position = UDim2.new(0, 0, 0, 48), ZIndex = 41,
			}).Parent = cell
			-- hovering any piece shows what it does
			do
				local hit = create("TextButton", { Text = "", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, 0), ZIndex = 42 }) :: TextButton
				hit.Parent = cell
				hit.MouseEnter:Connect(function() refs.buildSub.Text = ("<b>%s</b>%s: %s"):format(def.Name, got and "" or " (not taken yet)", def.Description) end)
				hit.Activated:Connect(function() refs.buildSub.Text = ("<b>%s</b>%s: %s"):format(def.Name, got and "" or " (not taken yet)", def.Description) end)
			end
			cell.Parent = row
		end
		row.Parent = f
		f.Parent = refs.buildList
	end
	for i, tag in tags do
		local set = Upgrades.Sets[tag]
		local n = counts[tag] or 0
		local members = Upgrades.SET_MEMBERS[tag] or {}
		total += 1
		if n >= #members then done += 1 end
		block(i, ('%s  <font color="#%s">%d/%d%s</font>'):format(set.Name, set.Color:ToHex(), n, #members, n >= #members and "  ✓ complete" or ""),
		"Set bonus: " .. set.Description, set.Color, n >= #members, members)
	end
	-- the legendaries: one-offs, no set
	local legends = {}
	for id, up in Upgrades do
		if type(up) == "table" and up.Id and up.Rarity == "Legendary" and not up.Tag then table.insert(legends, id) end
	end
	table.sort(legends, function(a, b) return Upgrades[a].Name < Upgrades[b].Name end)
	local heldLegends = {}
	for _, id in legends do if has(id) then table.insert(heldLegends, id) end end
	if #heldLegends > 0 then
		block(#tags + 1, ('Legendary  <font color="#%s">%d</font>'):format(Util.rarityColor("Legendary"):ToHex(), #heldLegends),
			"One of a kind, no set.", Util.rarityColor("Legendary"), true, heldLegends)
	end
	local taken = 0
	for id, n in boons do if Upgrades[id] and n > 0 then taken += 1 end end
	refs.buildSub.RichText = true
	refs.buildSub.Text = ("%d boons taken  ·  %d of %d sets complete  ·  hover a boon to read it"):format(taken, done, total)
	refs.buildOverlay.Visible = true
end

function UIController:Init(c)
	ctx = c
	ctx.startAbilityCooldown = function() UIController:StartAbilityCooldown() end
	gui = create("ScreenGui", {
		Name = "RogueUI", ResetOnSpawn = false, IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Global,
	}) :: ScreenGui
	gui.Parent = player:WaitForChild("PlayerGui")
	-- the layout is drawn for a 1280x720 screen; phones get it scaled down
	local uiScale = Instance.new("UIScale")
	uiScale.Parent = gui
	local function rescale()
		local cam = workspace.CurrentCamera
		local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
		uiScale.Scale = math.clamp(math.min(vp.X / 1280, vp.Y / 720), 0.55, 1.25)
		if refs.fitHud then refs.fitHud() end
	end
	-- on small screens the scaled HUD would slide under Roblox's top-bar
	-- buttons: push it down just enough to clear them
	refs.fitHud = function()
		if not refs.hud then return end
		local inset = game:GetService("GuiService"):GetGuiInset()
		local d = math.max(0, (inset.Y + 6) / uiScale.Scale - 64)
		refs.hud.Position = UDim2.new(0, 0, 0, d)
		refs.hud.Size = UDim2.new(1, 0, 1, -d)
	end
	rescale()
	workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(rescale)
	ctx.toast = function(text) UIController:Toast(text) end
	ctx.onDeviceChanged = function() UIController:RefreshControlHints() end
	ctx.slotRemaining = function(slot: number)
		local s = refs.extraSlots and refs.extraSlots[slot]
		if not s then return 0, 1 end
		return (s.nextReady or 0) - os.clock(), s.total or 6
	end
	ctx.abilityRemaining = function()
		return (refs.abilityNextReady or 0) - os.clock(), refs.abilityCooldownTotal or 6
	end
	buildHubScreen()
	buildHUD()
	buildUpgradeOverlay()
	buildShopOverlay()
	buildArmoryOverlay()
	buildPactsOverlay()
	buildCodexOverlay()
	buildDailyOverlay()
	buildGearOverlay()
	buildWardrobeOverlay()
	buildRunEnd()
	buildToasts()
	buildSettingsOverlay()
	buildBuildOverlay()
	-- in-run shortcuts under the map: your build (B) and settings
	refs.buildBtn = iconButton(refs.hud, "scroll", COL.gold, "Build", UDim2.new(1, -108, 0, 352), function()
		if refs.buildOverlay.Visible then refs.buildOverlay.Visible = false else UIController:ShowBuild() end
	end)
	refs.settingsBtnHud = iconButton(refs.hud, "cog", Color3.fromRGB(170, 160, 150), "Settings", UDim2.new(1, -60, 0, 352), function()
		UIController:ShowSettings()
	end)
	game:GetService("UserInputService").InputBegan:Connect(function(input, processed)
		if processed then return end
		if input.KeyCode == Enum.KeyCode.B and ctx.state and ctx.state.inRun and not ctx.state.choosingUpgrade then
			if refs.buildOverlay.Visible then refs.buildOverlay.Visible = false else UIController:ShowBuild() end
		end
	end)
	self:EnterCastle()
	local RunService = game:GetService("RunService")
	local Playersvc = game:GetService("Players")
	RunService.RenderStepped:Connect(function()
		local cursor = refs.mapCursor
		if cursor then
			local char = Playersvc.LocalPlayer.Character
			local root = char and char:FindFirstChild("HumanoidRootPart")
			if root then
				local look = root.CFrame.LookVector
				cursor.Rotation = math.deg(math.atan2(look.X, -look.Z)) - 90
			end
		end
		if refs.rollCD then
			local left = (ctx.dodgeReadyAt or 0) - os.clock()
			local total = ctx.dodgeCooldown or 0.8
			refs.rollCD.Size = UDim2.new(1, 0, left > 0 and math.clamp(left / total, 0, 1) or 0, 0)
		end
		for _, s in refs.extraSlots or {} do
			local left = s.nextReady - os.clock()
			s.cd.Size = UDim2.new(1, 0, left > 0 and math.clamp(left / s.total, 0, 1) or 0, 0)
			s.name.TextColor3 = left > 0 and COL.dim or COL.text
		end
		if refs.abilityCD then
			local nextReady = refs.abilityNextReady or 0
			local total = refs.abilityCooldownTotal or 6
			local remaining = nextReady - os.clock()
			if remaining > 0 and total > 0 then
				refs.abilityCD.Size = UDim2.new(1, 0, math.clamp(remaining / total, 0, 1), 0)
				if refs.abilityName then refs.abilityName.TextColor3 = COL.dim end
			else
				refs.abilityCD.Size = UDim2.new(1, 0, 0, 0)
				if refs.abilityName then refs.abilityName.TextColor3 = COL.text end
			end
		end
	end)
end
-- the bottom hint line and key labels follow the player's device
function UIController:RefreshControlHints()
	local n = ctx.controlNames and ctx.controlNames() or { Attack = "LMB", Ability = "Q", Dodge = "Shift" }
	if refs.abilityKey then refs.abilityKey.Text = n.Ability end
	-- on touch the virtual thumbstick owns the bottom-left corner
	if refs.potionBar then
		local touch = ctx.preferredInput and ctx.preferredInput() == Enum.PreferredInput.Touch
		refs.potionBar.Position = touch and UDim2.new(0.5, -5 * 52 / 2, 1, -84) or UDim2.new(0, 16, 1, -120)
	end
	if refs.rollKey then refs.rollKey.Text = n.Dodge end
	-- on touch the on-screen buttons already show the skill, roll and their
	-- cooldowns, and a phone has no room for the quest list mid-fight
	local touch = ctx.preferredInput and ctx.preferredInput() == Enum.PreferredInput.Touch
	if refs.abilityHolder then refs.abilityHolder.Visible = not touch end
	if refs.rollPip then refs.rollPip.Visible = not touch end
	if refs.questPanel then refs.questPanel.Visible = not touch end
	-- the build chips take the quest list's place on touch (the thumbstick owns bottom-left)
	if refs.buildRow then
		refs.buildRow.Position = (touch and refs.questPanel) and refs.questPanel.Position or UDim2.new(0, 24, 1, -100)
	end
	local w = refs.lastWeapon
	if refs.weaponLabel and w then
		refs.weaponLabel.RichText = true
		local name = string.format('<font color="#%s"><b>%s</b></font>', Util.rarityColor(w.rarity):ToHex(), w.name)
		refs.weaponLabel.Text = touch and name or string.format('%s   |   %s attack  •  %s roll  •  %s ability',
		name, n.Attack, n.Dodge, n.Ability)
	end
end
function UIController:StartAbilityCooldown()
	local total = refs.abilityCooldownTotal or 6
	if (refs.abilityNextReady or 0) > os.clock() then return end
	refs.abilityNextReady = os.clock() + total
end
return UIController