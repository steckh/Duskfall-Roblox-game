-- HubUI: the castle's home screen, and the first hero pick.
--   left    where to go: Gear, Forge, Armory, Wardrobe, Codex, Quests,
--           Bounties, Contests, Settings, Store
--   middle  the hero, turning slowly, over a strip of all heroes
--   right   who they are, run options, and the one big button: DESCEND
-- Tapping a hero you own makes them yours at once; a locked one can be looked
-- at, and the big button says what they cost.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local MarketplaceService = game:GetService("MarketplaceService")
local Net = require(ReplicatedStorage.Shared.Net)
local Classes = require(ReplicatedStorage.Shared.Classes)
local Weapons = require(ReplicatedStorage.Shared.Weapons)
local Abilities = require(ReplicatedStorage.Shared.Abilities)
local Pacts = require(ReplicatedStorage.Shared.Pacts)
local Gear = require(ReplicatedStorage.Shared.Gear)
local HeroLooks = require(ReplicatedStorage.Shared.HeroLooks)
local HeroStats = require(ReplicatedStorage.Shared.HeroStats)
local Util = require(ReplicatedStorage.Shared.Util)
local YardRules = require(ReplicatedStorage.Shared.YardRules)
local Theme = require(ReplicatedStorage.Shared.Theme)
local IconFactory = require(script.Parent.IconFactory)
local PrestigeUI = require(script.Parent.PrestigeUI)
local UIKit = require(script.Parent.UIKit)

local HubUI = {}
local player = Players.LocalPlayer
local COL = Theme.UI
local create, corner = UIKit.create, UIKit.corner

local S: any -- shared with the other screens, see UIController
local ctx: any
local screen: any
local refs: { [string]: any } = {}
local home: any -- what UIKit's stack of menus knows about this screen
local viewing: string? = nil -- the hero on show (may be a locked one)
local wasLocked = false
local shownKey = "" -- the hero and weapon in the preview
local cover: GuiObject? = nil -- the window standing right in front of the preview
local coverCheckAt = 0
local spin: RBXScriptConnection? = nil -- runs only while the screen is up

-- ===== a hero on show =====

-- a stripped copy of the local character, to dress as each hero
local function dummyBase(): Model?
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
	for _, n in { "HeroBody", "EquippedArmor", "EquippedWeapon", "EquippedOffhand", "EquippedShield", "CosmeticAuraShell" } do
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

-- a viewport the heroes stand in; `back` is how far the camera stands off
local function stage(parent: Instance, props: { [string]: any }, back: number): (ViewportFrame, WorldModel)
	local vp = create("ViewportFrame", {
		BackgroundTransparency = 1, Ambient = Color3.fromRGB(175, 165, 170), LightColor = Color3.fromRGB(255, 240, 220),
		LightDirection = Vector3.new(-0.6, -1, -0.8),
	})
	for k, v in props do vp[k] = v end
	local cam = Instance.new("Camera")
	cam.FieldOfView = 30
	-- the character faces -Z: stand in front, a little high and to the left
	cam.CFrame = CFrame.lookAt(Vector3.new(-2.2, 1, -back), Vector3.new(0, -0.45, 0))
	cam.Parent = vp
	vp.CurrentCamera = cam
	local world = Instance.new("WorldModel")
	world.Parent = vp
	vp.Parent = parent
	return vp, world
end

local function dress(base: Model, world: WorldModel, classId: string, family: string, look: any): Model
	local m = base:Clone()
	m:SetAttribute("HeroLook", HeroLooks.encode(look))
	m:SetAttribute("HeroOutfit", classId)
	m:SetAttribute("HeroFamily", family)
	m:SetAttribute("WeaponFamily", family) -- the armed stance
	m:SetAttribute("GearLook", Gear.outfitLook(classId))
	m:PivotTo(CFrame.new())
	m.Parent = world
	if ctx.dressDummy then ctx.dressDummy(m) end
	return m
end

local function turn(m: Model?, t: number)
	local root = m and m:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root then root.CFrame = CFrame.Angles(0, math.rad(20 + 28 * math.sin(t * 0.6)), 0) end
end

local function weaponOf(c: any): any
	return Weapons[c.equipped or c.weapon] or Weapons[c.weapon]
end
local function familyOf(c: any): string
	local w = weaponOf(c)
	return Weapons.familyOf(w and w.Id or c.weapon)
end
local function colorOf(classId: string): Color3
	local def = Classes[classId]
	return def and def.Color or COL.accent
end

local STAT_COLOR = {
	Health = Color3.fromRGB(214, 72, 72), Hit = Color3.fromRGB(236, 138, 52), Rate = Color3.fromRGB(240, 204, 92),
	Speed = Color3.fromRGB(110, 200, 130), Armor = Color3.fromRGB(130, 160, 205),
}
local STAT_H = 22

-- how a hero compares with the others: a bar a stat, with its real number
local function statBars(parent: Instance, classId: string)
	UIKit.clear(parent)
	for i, r in HeroStats.of(classId) do
		local row = create("Frame", { Name = r.Id, BackgroundTransparency = 1, Position = UDim2.fromOffset(0, (i - 1) * STAT_H), Size = UDim2.new(1, 0, 0, STAT_H), Parent = parent })
		UIKit.glyph(row, r.Icon, STAT_COLOR[r.Id], 16, UDim2.new(0, 0, 0.5, 0), Vector2.new(0, 0.5))
		UIKit.text(row, r.Name, "small", { Position = UDim2.fromOffset(22, 0), Size = UDim2.new(0, 92, 1, 0) })
		UIKit.bar(row, UDim2.new(0, 118, 0.5, -4), UDim2.new(1, -172, 0, 8), STAT_COLOR[r.Id], r.Rank)
		UIKit.text(row, r.Text, "tag", { TextColor3 = COL.text, TextXAlignment = Enum.TextXAlignment.Right, Position = UDim2.new(1, -48, 0, 0), Size = UDim2.new(0, 48, 1, 0) })
	end
end

-- the same on a hero's card, where there is only room for signs
local function cardBars(card: Instance, classId: string, bottom: number, h: number)
	for i, r in HeroStats.of(classId) do
		local y = -bottom - (#HeroStats.ROWS - i + 1) * h
		UIKit.glyph(card, r.Icon, STAT_COLOR[r.Id], 13, UDim2.new(0, 14, 1, y + math.floor((h - 13) / 2)))
		UIKit.bar(card, UDim2.new(0, 34, 1, y + math.floor(h / 2) - 3), UDim2.new(1, -50, 0, 6), STAT_COLOR[r.Id], r.Rank)
	end
end

-- ===== the screen =====

local NAV = {
	{ "Gear", "shield", function() S.ui:ShowGear() end },
	{ "Forge", "hammer", function() S.ui:ShowForge() end },
	{ "Armory", "sword", function()
		local c = S.class(S.heroToStart())
		if c then S.ui:ShowArmory(c) end
	end },
	{ "Wardrobe", "star", function() S.ui:ShowWardrobe() end },
	{ "Codex", "book", function() S.ui:ShowCodex() end },
	{ "Trophies", "crown", function() S.ui:ShowTrophies() end },
	{ "Quests", "scroll", function() S.ui:ShowQuests() end },
	{ "Bounties", "target", function() S.ui:ShowBounties() end },
	{ "Contests", "hourglass", function() S.ui:ShowDaily() end },
	{ "Settings", "cog", function() S.ui:ShowSettings() end },
	{ "News", "rune", function() S.ui:ShowNews() end },
	{ "Store", "coin", function()
		HubUI.Hide()
		Net:Get(Net.Names.StoreAction):FireServer({ op = "open" })
	end },
}

-- the seed typed in the run options: a number, or a word turned into one
local function seed(): number?
	local text = S.seedText or ""
	if text == "" then return nil end
	local n = tonumber(text)
	if n then return n end
	local h = 0
	for i = 1, #text do h = (h * 31 + string.byte(text, i)) % 2147483647 end
	return h
end

local function act()
	local c = S.class(viewing)
	if not c then return end
	if c.unlocked then
		local list = {}
		for _, p in Pacts.List do
			if S.pacts[p.Id] then table.insert(list, p.Id) end
		end
		Net:Get(Net.Names.StartRun):FireServer(c.id, seed(), list)
		-- the floor takes a moment to build; the HUD puts this screen away
		UIKit.setButton(refs.go, { text = "Descending…", on = false })
		task.delay(3, HubUI.OptionsChanged)
	elseif c.robuxGated then
		if (c.robuxId or 0) ~= 0 then MarketplaceService:PromptGamePassPurchase(player, c.robuxId) end
	else
		Net:Get(Net.Names.UnlockClass):FireServer(c.id)
	end
end

-- a hero not owned yet can be tried in the practice yard; anyone else practises there
function HubUI.Practice()
	local c = S.class(viewing)
	if not c then return end
	Net:Get(Net.Names.StartRun):FireServer(c.id, nil, nil, "practice")
	S.ctx.state.yard = true -- (so training doesn't start on the way in)
	refs.options.Text = "To the yard…"
	task.delay(3, HubUI.OptionsChanged)
end

local function drawAction()
	local c = S.class(viewing)
	if not c then return end
	if c.unlocked then
		UIKit.setButton(refs.go, { text = "DESCEND", on = true })
	elseif c.robuxGated then
		local passId = c.robuxId or 0
		UIKit.setButton(refs.go, { text = passId ~= 0 and "Get with Robux" or "Coming soon", on = passId ~= 0 })
		if passId ~= 0 then
			UIKit.passPrice(passId, function(price)
				if viewing == c.id then refs.go.Text = ("Get %s  ·  %s %d"):format(c.name, UIKit.ROBUX, price) end
			end)
		end
	else
		local text, can = UIKit.price("Unlock", c.unlockCost or 0, S.profile.echoes or 0, "Echoes")
		UIKit.setButton(refs.go, { text = text, on = can })
	end
	local heat = S.heat()
	local words = {}
	if (S.seedText or "") ~= "" then table.insert(words, "seed " .. S.seedText) end
	if heat > 0 then table.insert(words, ("Heat %d, +%d%% Echoes"):format(heat, math.floor(Pacts.ECHO_PER_HEAT * heat * 100 + 0.5))) end
	refs.options.Text = #words > 0 and ("Run options:  " .. table.concat(words, "  ·  ")) or "Run options"
	refs.options.TextColor3 = #words > 0 and COL.gold or COL.text
	if not c.unlocked then
		refs.options.Text, refs.options.TextColor3 = ("Try for %d minutes"):format(YardRules.TRY_SECONDS // 60), COL.gold
	end
end

local function drawPreview(c: any)
	if cover then return end -- nobody can see it: caught up when the window goes
	local look = HeroLooks.encode(c.look)
	local key = c.id .. "/" .. tostring(c.equipped) .. "/" .. look
	if shownKey == key and refs.model then return end
	local base = dummyBase()
	if not base then return end
	shownKey = key
	if refs.model then refs.model:Destroy() end
	refs.model = dress(base, refs.world, c.id, familyOf(c), c.look)
	base:Destroy()
end

-- does this window's panel hide every bit of the preview?
local function hides(panel: GuiObject): boolean
	local overlay = panel.Parent
	if not overlay or not (overlay :: GuiObject).Visible then return false end
	local edge = 14 * UIKit.scale() -- its frame is not solid right to the rim
	local a, b = panel.AbsolutePosition, panel.AbsolutePosition + panel.AbsoluteSize
	local p, q = refs.vp.AbsolutePosition, refs.vp.AbsolutePosition + refs.vp.AbsoluteSize
	return a.X + edge <= p.X and a.Y + edge <= p.Y and b.X - edge >= q.X and b.Y - edge >= q.Y
end

local function findCover(): GuiObject?
	for _, o in S.gui:GetChildren() do
		if not o:IsA("GuiObject") or not o.Visible or o.ZIndex <= screen.ZIndex or not o.Name:match("Overlay$") then continue end
		local panel = o:FindFirstChild("Panel")
		if panel and hides(panel :: GuiObject) then return panel :: GuiObject end
	end
	return nil
end

-- Every frame while the screen is up. A hero on show is posed and drawn like a
-- live one, so behind a window that hides them they are taken off the stage
-- (EquipmentController leaves a model without a parent alone).
local function stepPreview()
	local now = os.clock()
	if cover then
		if hides(cover) then return end
		cover = nil
		if refs.model then refs.model.Parent = refs.world end
		local c = S.class(viewing)
		if c then drawPreview(c) end
	elseif now >= coverCheckAt then
		coverCheckAt = now + 0.25
		cover = findCover()
		if cover then
			if refs.model then refs.model.Parent = nil end
			return
		end
	end
	turn(refs.model, now)
end

-- a body or a colour picked: shown at once, saved by the server
local function setLook(c: any, body: string, dye: string)
	c.look = HeroLooks.clean({ Body = body, Dye = dye })
	Net:Get(Net.Names.SetLook):FireServer(c.id, c.look.Body, c.look.Dye)
end

-- the row under the hero: male or female, and the outfit's colours
local function drawLooks(c: any)
	local look = HeroLooks.clean(c.look)
	for _, b in HeroLooks.BODIES do
		UIKit.mark(refs.looks["Body_" .. b[1]], look.Body == b[1] and COL.gold or nil)
	end
	for _, d in HeroLooks.DYES do
		local dot = refs.dyes["Dye_" .. d.Id]
		local ring = dot.Dot.Ring :: UIStroke
		ring.Color = look.Dye == d.Id and COL.gold or COL.stroke
		ring.Thickness = look.Dye == d.Id and 3 or 1
		if d.Id == "Own" then dot.Dot.BackgroundColor3 = colorOf(c.id) end
	end
	refs.dyeName.Text = HeroLooks.dye(look.Dye).Name
end

local function drawHero()
	local c = S.class(viewing)
	if not c then return end
	wasLocked = not c.unlocked
	local w, ability = weaponOf(c), Abilities[c.ability]
	local star = PrestigeUI.star(c.id)
	refs.name.Text = star ~= "" and ('%s  <font size="20" color="#%s">%s</font>'):format(c.name, COL.gold:ToHex(), star) or c.name
	refs.marks.Text = PrestigeUI.marksLine(c.id)
	refs.marks.Visible = refs.marks.Text ~= ""
	refs.blurb.Text = c.description or ""
	statBars(refs.stats, c.id)
	refs.weapon.Text = ('<font color="#%s">Weapon</font>   <font color="#%s">%s</font>'):format(
		COL.dim:ToHex(), Util.rarityColor(w and w.Rarity or "Common"):ToHex(), w and w.Name or "?")
	refs.skill.Text = ('<font color="#%s">Skill</font>   <b>%s</b>\n%s'):format(COL.dim:ToHex(), ability and ability.Name or "?", ability and ability.Description or "")
	refs.glow.BackgroundColor3 = colorOf(c.id)
	for _, b in refs.strip:GetChildren() do
		if b:IsA("GuiButton") then UIKit.mark(b, b.Name == "Hero_" .. c.id and colorOf(c.id) or nil) end
	end
	drawAction()
	drawLooks(c)
	drawPreview(c)
end

local function view(id: string)
	viewing = id
	local c = S.class(id)
	if c and c.unlocked and S.hero ~= id then
		-- yours at once: the castle's hero changes with it
		S.hero = id
		Net:Get(Net.Names.SelectHero):FireServer(id)
	end
	drawHero()
end

local function drawStrip()
	UIKit.clear(refs.strip)
	for i, c in S.profile.classes do
		local color = c.unlocked and colorOf(c.id) or COL.locked
		local b = UIKit.card(refs.strip, { Name = "Hero_" .. c.id, Size = UDim2.fromOffset(94, 62), LayoutOrder = i }, true)
		UIKit.glyph(b, IconFactory.WEAPON_FAMILY[familyOf(c)] or "sword", color, 22, UDim2.new(0.5, 0, 0, 8), Vector2.new(0.5, 0))
		UIKit.text(b, c.name, "small", {
			TextXAlignment = Enum.TextXAlignment.Center, TextColor3 = c.unlocked and COL.text or COL.dim,
			Position = UDim2.fromOffset(2, 35), Size = UDim2.new(1, -4, 0, 20),
		})
		local star = PrestigeUI.star(c.id)
		if star ~= "" then
			UIKit.text(b, star, "tag", { TextColor3 = COL.gold, TextXAlignment = Enum.TextXAlignment.Right, Position = UDim2.fromOffset(4, 4), Size = UDim2.new(1, -10, 0, 18) })
		end
		b.Activated:Connect(function() view(c.id) end)
	end
end

function HubUI.Refresh()
	if not S.profile then return end
	if not viewing or not S.class(viewing) then viewing = S.heroToStart() end
	if not screen.Visible then return end
	UIKit.redraw(home, function()
		refs.echoes.Text = "◈ " .. Util.abbreviate(S.profile.echoes or 0)
		local daily = S.profile.daily
		local week = S.profile.contests
		refs.dailyDot.Visible = daily ~= nil and not daily.played or week ~= nil and not week.went
		drawStrip()
		local c = S.class(viewing)
		-- the hero being looked at was just unlocked: play as them
		if wasLocked and c and c.unlocked then view(c.id) else drawHero() end
	end)
end

-- another screen changed the active hero
function HubUI.HeroChanged()
	viewing = S.hero
	HubUI.Refresh()
end

-- `id`: the hero to show, else the one being played
function HubUI.Show(id: string?)
	if id or S.hero then viewing = id or S.hero end
	shownKey = "" -- new gear may have changed how they look
	screen.Visible = true
	UIKit.push(home)
	HubUI.Refresh()
	if not spin then spin = RunService.RenderStepped:Connect(stepPreview) end
end

function HubUI.Hide()
	if not screen.Visible then return end
	screen.Visible = false
	UIKit.pop(home)
	-- the hero goes too, or it would be posed all through the run. Show() makes
	-- a fresh one anyway
	if spin then spin:Disconnect() end
	if refs.model then refs.model:Destroy() end
	spin, refs.model, cover, shownKey = nil, nil, nil, ""
end

function HubUI.IsOpen(): boolean
	return screen.Visible
end

-- run options changed the seed or the pacts
function HubUI.OptionsChanged()
	if S.profile then drawAction() end
end

local function layout()
	local small = UIKit.compact()
	local down, left, right = UIKit.topbar()
	local c = UIKit.canvas()
	local m = small and 16 or 40
	refs.title.Position = UDim2.fromOffset(math.max(m, left + 12), 4)
	refs.title.TextSize = small and 38 or 56
	refs.title.Size = UDim2.fromOffset(300, small and 48 or 60)
	local rx = math.max(small and 8 or 24, c.X - right + 8)
	refs.close.Position = UDim2.new(1, -rx - UIKit.TOUCH, 0, small and 2 or 10)
	refs.echoes.Position = UDim2.new(1, -rx - UIKit.TOUCH - 212, 0, small and 2 or 10)
	local top = math.max(small and 56 or 88, math.min(down + 4, 72))
	-- two short columns on a phone, one on a bigger screen
	local navW = small and 272 or 208
	refs.nav.Position = UDim2.fromOffset(m, top)
	refs.nav.Size = UDim2.new(0, navW, 1, -top - m)
	refs.navGrid.CellSize = small and UDim2.fromOffset(131, 48) or UDim2.fromOffset(208, 48)
	local infoW = small and 300 or 340
	refs.info.Position = UDim2.new(1, -m - infoW, 0, top)
	refs.info.Size = UDim2.new(0, infoW, 1, -top - m)
	refs.middle.Position = UDim2.fromOffset(m + navW + 16, top)
	refs.middle.Size = UDim2.new(1, -(m + navW + 16) - (m + infoW + 16), 1, -top - m)
	-- the colours: a row beside Male and Female, or on a phone, where one
	-- swatch would fit there, a column at the hero's side
	local list = refs.dyes:FindFirstChildOfClass("UIListLayout")
	list.FillDirection = small and Enum.FillDirection.Vertical or Enum.FillDirection.Horizontal
	refs.dyes.Parent = small and refs.middle or refs.looks
	refs.dyes.ScrollingDirection = small and Enum.ScrollingDirection.Y or Enum.ScrollingDirection.X
	refs.dyes.AutomaticCanvasSize = small and Enum.AutomaticSize.Y or Enum.AutomaticSize.X
	refs.dyes.Position = small and UDim2.new(1, -UIKit.TOUCH, 0, 0) or UDim2.fromOffset(168, 0)
	refs.dyes.Size = small and UDim2.new(0, UIKit.TOUCH, 1, -132) or UDim2.new(1, -168, 1, 0)
	for _, b in refs.dyes:GetChildren() do
		if b:IsA("GuiButton") then b.Size = UDim2.fromOffset(small and UIKit.TOUCH or 38, UIKit.TOUCH) end
	end
	refs.dyeName.Position = small and UDim2.new(0, 0, 1, -76 - UIKit.TOUCH) or UDim2.new(0, 168, 1, -76 - UIKit.TOUCH)
	refs.dyeName.Size = small and UDim2.new(1, -UIKit.TOUCH, 0, 18) or UDim2.new(1, -168, 0, 18)
end

local function build()
	screen = create("TextButton", {
		Name = "HubScreen", Text = "", AutoButtonColor = false, Selectable = false, BackgroundColor3 = COL.bg, BackgroundTransparency = 0.2,
		Size = UDim2.fromScale(1, 1), BorderSizePixel = 0, Visible = false, ZIndex = 5,
	})
	-- a castle wall, torchlit where the hero stands
	local wall = UIKit.layer(screen, "stone", { ScaleType = Enum.ScaleType.Tile, TileSize = UDim2.fromOffset(380, 380), ImageTransparency = 0.12 })
	UIKit.layer(wall, "glow", { ImageColor3 = Theme.Ember.Flame, ImageTransparency = 0.62, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.46, 0.42), Size = UDim2.fromOffset(900, 820) })
	UIKit.layer(wall, "glow", { ImageColor3 = Color3.new(0, 0, 0), ImageTransparency = 0.35, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 1.05), Size = UDim2.new(1.4, 0, 0, 420) })
	refs.title = UIKit.text(screen, "Duskfall", "title", { Font = Theme.Fonts.Title, TextColor3 = COL.accent })
	refs.echoes = UIKit.text(screen, "", "head", {
		TextColor3 = COL.echo, TextXAlignment = Enum.TextXAlignment.Right, Size = UDim2.fromOffset(200, UIKit.TOUCH),
	})
	refs.close = UIKit.closeButton(screen)
	refs.close.Activated:Connect(function() HubUI.Hide() end)

	refs.navGrid = create("UIGridLayout", { CellPadding = UDim2.fromOffset(8, 6), SortOrder = Enum.SortOrder.LayoutOrder })
	refs.nav = UIKit.scroll(screen, UDim2.new(), UDim2.new(), refs.navGrid)
	refs.nav.Name = "Nav"
	refs.nav.ScrollBarThickness = 0
	refs.nav.UIPadding.PaddingRight = UDim.new(0, 0)
	refs.nav.UIPadding.PaddingLeft = UDim.new(0, 0)
	for i, n in NAV do
		local b = UIKit.card(refs.nav, { Name = "Nav_" .. n[1], LayoutOrder = i }, true)
		UIKit.glyph(b, n[2], COL.gold, 20, UDim2.new(0, 14, 0.5, 0), Vector2.new(0, 0.5))
		UIKit.text(b, n[1], "head", { Position = UDim2.fromOffset(44, 0), Size = UDim2.new(1, -50, 1, 0) })
		b.Activated:Connect(n[3])
		if n[1] == "Contests" then
			-- today's ranked attempt, or the week's first, is still open
			refs.dailyDot = create("Frame", {
				Name = "Dot", BackgroundColor3 = COL.gold, BorderSizePixel = 0, AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, -12, 0.5, 0), Size = UDim2.fromOffset(8, 8), Visible = false, Parent = b,
			}, { corner(4) })
		end
	end

	refs.middle = create("Frame", { Name = "Middle", BackgroundTransparency = 1, Parent = screen })
	-- a pool of light under the hero's feet
	refs.glow = create("Frame", {
		AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -140), Size = UDim2.new(0, 220, 0, 32), BackgroundColor3 = COL.accent,
		BackgroundTransparency = 0.65, BorderSizePixel = 0, Parent = refs.middle,
	}, { create("UICorner", { CornerRadius = UDim.new(1, 0) }), create("UIGradient", { Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.5, 0.2), NumberSequenceKeypoint.new(1, 1) }) }) })
	refs.vp, refs.world = stage(refs.middle, { Name = "Preview", Size = UDim2.new(1, 0, 1, -132) }, 11.5)
	refs.looks = create("Frame", {
		Name = "Looks", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 1, -76), Size = UDim2.new(1, 0, 0, UIKit.TOUCH),
		Parent = refs.middle,
	})
	for i, b in HeroLooks.BODIES do
		local btn = UIKit.card(refs.looks, {
			Name = "Body_" .. b[1], Position = UDim2.fromOffset(2 + (i - 1) * 80, 2), Size = UDim2.fromOffset(74, UIKit.TOUCH - 4),
		}, true)
		UIKit.text(btn, b[2], "small", { TextColor3 = COL.text, TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1) })
		btn.Activated:Connect(function()
			local c = S.class(viewing)
			if c then setLook(c, b[1], HeroLooks.clean(c.look).Dye); drawHero() end
		end)
	end
	refs.dyeName = UIKit.text(refs.middle, "", "small", {
		Name = "DyeName", TextXAlignment = Enum.TextXAlignment.Center, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 168, 1, -76 - UIKit.TOUCH),
		Size = UDim2.new(1, -168, 0, 18),
	})
	refs.dyes = create("ScrollingFrame", {
		Name = "Dyes", BackgroundTransparency = 1, BorderSizePixel = 0, Selectable = false, Position = UDim2.fromOffset(168, 0), Size = UDim2.new(1, -168, 1, 0),
		ScrollBarThickness = 0, ScrollingDirection = Enum.ScrollingDirection.X, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.X, Parent = refs.looks,
	}, { UIKit.list(0, true) })
	for i, d in HeroLooks.DYES do
		-- a finger-sized button around a smaller dot
		local b = create("TextButton", {
			Name = "Dye_" .. d.Id, Text = "", BackgroundTransparency = 1, LayoutOrder = i, Size = UDim2.fromOffset(38, UIKit.TOUCH), Parent = refs.dyes,
		}, { create("Frame", {
			Name = "Dot", BackgroundColor3 = d.Color or COL.accent, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(26, 26),
		}, { corner(13), create("UIStroke", { Name = "Ring", Color = COL.stroke, Thickness = 1 }) }) })
		b.Activated:Connect(function()
			local c = S.class(viewing)
			if c then setLook(c, HeroLooks.clean(c.look).Body, d.Id); drawHero() end
		end)
	end
	refs.strip = create("ScrollingFrame", {
		Name = "Heroes", BackgroundTransparency = 1, BorderSizePixel = 0, Selectable = false, AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 70), ScrollBarThickness = 3, ScrollBarImageColor3 = COL.stroke,
		ScrollingDirection = Enum.ScrollingDirection.X, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.X, Parent = refs.middle,
	}, { UIKit.list(6, true), create("UIPadding", { PaddingLeft = UDim.new(0, 2), PaddingRight = UDim.new(0, 2), PaddingTop = UDim.new(0, 2) }) })

	refs.info = create("Frame", { Name = "Info", BackgroundTransparency = 1, Parent = screen })
	local page = UIKit.page(refs.info, { Size = UDim2.new(1, 0, 1, -130) })
	refs.name = UIKit.text(page, "", "title", { RichText = true, TextSize = 34, TextColor3 = COL.gold, Size = UDim2.new(1, 0, 0, 38) })
	local words = UIKit.scroll(page, UDim2.fromOffset(0, 42), UDim2.new(1, 0, 1, -42), UIKit.list(10))
	refs.blurb = UIKit.para(words, "", "body", 1)
	refs.stats = create("Frame", { Name = "Stats", BackgroundTransparency = 1, LayoutOrder = 2, Size = UDim2.new(1, -8, 0, #HeroStats.ROWS * STAT_H), Parent = words })
	refs.marks = UIKit.para(words, "", "small", 3, COL.gold)
	refs.weapon = UIKit.para(words, "", "small", 4)
	refs.skill = UIKit.para(words, "", "small", 5)
	refs.options = UIKit.button(refs.info, "Run options", "quiet", UDim2.new(1, 0, 0, UIKit.TOUCH), UDim2.new(0, 0, 1, -120), function()
		local c = S.class(viewing)
		if c and not c.unlocked then HubUI.Practice() else S.ui:ShowPacts() end
	end)
	refs.options.Name = "Options"
	refs.go = UIKit.button(refs.info, "DESCEND", "primary", UDim2.new(1, 0, 0, 64), UDim2.new(0, 0, 1, -64), act)
	refs.go.Name = "Go"
	refs.go.TextSize = 22

	home = {
		overlay = screen, body = screen, closeButton = refs.close, stay = false,
		first = function() return refs.go end,
		close = function() HubUI.Hide() end,
	}
	screen.Parent = S.gui
	UIKit.onResize("hub", layout)
end

-- ===== the first hero pick =====

function HubUI.ClosePick()
	if refs.pick then
		UIKit.pop(refs.pick)
		refs.pick.overlay:Destroy()
		refs.pick = nil
	end
end

-- every free hero side by side; picking one tells the server, which stops
-- asking. Tap a hero to read about them, then choose.
function HubUI.ShowPick(profile: any, onDone: (() -> ())?)
	HubUI.ClosePick()
	local c = UIKit.canvas()
	local small = UIKit.compact()
	local overlay = create("TextButton", {
		Name = "HeroPick", Text = "", AutoButtonColor = false, Selectable = false, BackgroundColor3 = COL.bg, BackgroundTransparency = 0.12,
		Size = UDim2.fromScale(1, 1), BorderSizePixel = 0, ZIndex = 40, Parent = S.gui,
	})
	local wall = UIKit.layer(overlay, "stone", { ScaleType = Enum.ScaleType.Tile, TileSize = UDim2.fromOffset(380, 380) })
	UIKit.layer(wall, "glow", { ImageColor3 = Theme.Ember.Flame, ImageTransparency = 0.6, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.4), Size = UDim2.new(1.1, 0, 1.3, 0) })
	local pickedId: string? = nil
	local pickedBody = "M"
	local cards: { [string]: any } = {}
	local models: { Model } = {}
	local pick = { overlay = overlay, body = overlay, closeButton = nil, stay = true }
	refs.pick = pick

	UIKit.text(overlay, "Choose your hero", "title", {
		Font = Theme.Fonts.Title, TextSize = small and 38 or 56, TextColor3 = COL.gold, TextXAlignment = Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(0, small and 6 or 48), Size = UDim2.new(1, 0, 0, 48),
	})
	local heroes = {}
	for _, h in profile.classes or {} do
		if h.unlocked and Classes[h.id] then table.insert(heroes, h) end
	end
	local gap, footer, top = 12, 124, small and 58 or 146
	local cardH = math.min(460, c.Y - top - footer - 16)
	local cardW = math.clamp((c.X - 48 - gap * (#heroes - 1)) / math.max(#heroes, 1), 150, 220)
	local rowW = #heroes * (cardW + gap) - gap
	local viewW = math.min(rowW + 8, c.X - 32)
	local row = create("ScrollingFrame", {
		BackgroundTransparency = 1, BorderSizePixel = 0, Selectable = false, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, top),
		Size = UDim2.fromOffset(viewW, cardH + 8), CanvasSize = UDim2.fromOffset(rowW + 8, 0), ScrollingDirection = Enum.ScrollingDirection.X,
		ScrollBarThickness = rowW + 8 > viewW and 4 or 0, ScrollBarImageColor3 = COL.stroke, Parent = overlay,
	}, { UIKit.list(gap, true), UIKit.pad(4) })
	local about = UIKit.text(overlay, "", small and "small" or "body", {
		TextColor3 = COL.text, TextWrapped = true, RichText = true, TextXAlignment = Enum.TextXAlignment.Center, AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -76), Size = UDim2.fromOffset(math.min(860, c.X - 48), 44),
	})
	local go
	go = UIKit.button(overlay, "", "primary", UDim2.fromOffset(320, 56), UDim2.new(0.5, -160, 1, -68), function()
		if not pickedId then return end
		S.hero = pickedId
		viewing = pickedId
		-- the body goes for every hero; each can be changed later
		for _, h in heroes do h.look = HeroLooks.clean({ Body = pickedBody, Dye = HeroLooks.clean(h.look).Dye }) end
		Net:Get(Net.Names.SetLook):FireServer("*", pickedBody)
		Net:Get(Net.Names.SelectHero):FireServer(pickedId)
		HubUI.ClosePick()
		if onDone then onDone() end
	end)
	local function choose(h: any)
		pickedId = h.id
		for id, card in cards do UIKit.mark(card, id == h.id and colorOf(id) or nil) end
		local ability = Abilities[h.ability]
		local marks = PrestigeUI.marksLine(h.id)
		about.Text = ("%s%s\n<b>%s:</b> %s"):format(h.description or "", marks ~= "" and "  " .. marks .. "." or "", ability and ability.Name or "Skill", ability and ability.Description or "")
		go.Text = "Play as " .. h.name
	end
	local base = dummyBase()
	local worlds: { [string]: WorldModel } = {}
	local bodies: { [string]: any } = {}
	local function showBody(body: string)
		if body == pickedBody and models[1] then return end
		pickedBody = body
		for id, b in bodies do UIKit.mark(b, id == body and COL.gold or nil) end
		if not base then return end
		for i, h in heroes do
			if models[i] then models[i]:Destroy() end
			models[i] = dress(base, worlds[h.id], h.id, familyOf(h), { Body = body })
		end
	end
	local barH = small and 14 or 18
	for i, h in heroes do
		local color = colorOf(h.id)
		local card = UIKit.card(row, { Name = "Hero_" .. h.id, Size = UDim2.fromOffset(cardW, cardH), LayoutOrder = i }, true)
		if base then
			local vp, world = stage(card, { Size = UDim2.new(1, 0, 1, -64 - #HeroStats.ROWS * barH), BackgroundTransparency = 1 }, 12.4)
			vp.Name = "Portrait"
			worlds[h.id] = world
		end
		cardBars(card, h.id, 64, barH)
		local star = PrestigeUI.star(h.id)
		UIKit.text(card, h.name .. (star ~= "" and "  " .. star or ""), "title", {
			TextSize = 28, TextColor3 = color:Lerp(COL.text, 0.4), TextXAlignment = Enum.TextXAlignment.Center,
			Position = UDim2.new(0, 0, 1, -60), Size = UDim2.new(1, 0, 0, 30),
		})
		local w = weaponOf(h)
		UIKit.text(card, w and w.Name or "", "small", {
			TextXAlignment = Enum.TextXAlignment.Center, Position = UDim2.new(0, 4, 1, -32), Size = UDim2.new(1, -8, 0, 20),
		})
		card.Activated:Connect(function() choose(h) end)
		card.SelectionGained:Connect(function() choose(h) end)
		cards[h.id] = card
	end
	for i, b in HeroLooks.BODIES do
		local btn = UIKit.card(overlay, {
			Name = "Body_" .. b[1], AnchorPoint = Vector2.new(small and 1 or 0.5, 0), Size = UDim2.fromOffset(small and 76 or 120, UIKit.TOUCH - 4),
			Position = small and UDim2.new(1, -12 - (2 - i) * 82, 0, 8) or UDim2.new(0.5, i == 1 and -64 or 64, 0, 92),
		}, true)
		UIKit.text(btn, b[2], "body", { TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1) })
		btn.Activated:Connect(function() showBody(b[1]) end)
		bodies[b[1]] = btn
	end
	showBody("M")
	overlay.Destroying:Connect(function() if base then base:Destroy() end end)
	if heroes[1] then choose(heroes[1]) end
	pick.first = function() return heroes[1] and cards[heroes[1].id] or go end
	UIKit.push(pick)
	local conn
	conn = RunService.RenderStepped:Connect(function()
		if not overlay.Parent then conn:Disconnect(); return end
		for i, m in models do turn(m, os.clock() + i * 1.3) end
	end)
end

function HubUI.Init(shared: any)
	S = shared
	ctx = S.ctx
	build()
end

return HubUI
