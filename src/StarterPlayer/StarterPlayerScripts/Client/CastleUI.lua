-- CastleUI: the castle's smaller windows.
--   Forge        permanent upgrades, bought with Echoes
--   Quests       every questline and what it pays
--   Run options  the Pacts and the seed for the next run
--   Contests     the Daily and Weekly Descents and the Boss Rush, with their boards
--   Settings     sound, effects and controls (also during a run)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Net = require(ReplicatedStorage.Shared.Net)
local Classes = require(ReplicatedStorage.Shared.Classes)
local Daily = require(ReplicatedStorage.Shared.Daily)
local Contests = require(ReplicatedStorage.Shared.Contests)
local Enemies = require(ReplicatedStorage.Shared.Enemies)
local MetaShop = require(ReplicatedStorage.Shared.MetaShop)
local Pacts = require(ReplicatedStorage.Shared.Pacts)
local Quests = require(ReplicatedStorage.Shared.Quests)
local Theme = require(ReplicatedStorage.Shared.Theme)
local Util = require(ReplicatedStorage.Shared.Util)
local UIKit = require(script.Parent.UIKit)

local CastleUI = {}
local player = Players.LocalPlayer
local COL = Theme.UI
local create = UIKit.create
local HEAT = Color3.fromRGB(255, 120, 90)
local FULL = UDim2.fromScale(1, 1)

local S: any -- shared with the other screens, see UIController
local ctx: any
local forge: any, quests: any, options: any, daily: any, settings: any
local refs: { [string]: any } = {}

local function window(name: string, title: string, w: number, h: number, z: number?): any
	return UIKit.window({ parent = S.gui, name = name, title = title, w = w, h = h, z = z or 30 })
end

local function echoes(win: any)
	win:money("Echoes", "◈ " .. Util.abbreviate(S.profile and S.profile.echoes or 0), COL.echo)
end

-- ===== the Forge =====

local FORGE_GLYPH = { Health = "heartplus", Damage = "sword", Crit = "target", Speed = "boot", Gold = "coin", StartLevel = "star" }

local function drawForge()
	if not S.profile then return end
	echoes(forge)
	local have = S.profile.echoes or 0
	forge:redraw(function()
		UIKit.clear(refs.forgeList)
		for i, def in MetaShop.getOrdered() do
			local level = (S.profile.metaLevels and S.profile.metaLevels[def.Id]) or 0
			local maxed = level >= def.MaxLevel
			local row = UIKit.row(refs.forgeList, {
				order = i, h = 72, icon = FORGE_GLYPH[def.Id] or "star", rich = true, sub = def.Description, rightWidth = 196,
				title = ('%s  <font color="#%s">%d / %d</font>'):format(def.Name, COL.dim:ToHex(), level, def.MaxLevel),
			})
			local text, can = "Fully forged", false
			if not maxed then text, can = UIKit.price("Forge", MetaShop.costFor(def.Id, level), have, "◈") end
			local b = UIKit.button(row, text, "quiet", UDim2.fromOffset(184, UIKit.TOUCH), UDim2.new(1, -196, 0.5, -UIKit.TOUCH / 2), function()
				Net:Get(Net.Names.BuyMetaUpgrade):FireServer(def.Id)
			end)
			b.Name = "Buy_" .. def.Id
			UIKit.setButton(b, { on = can, color = COL.echo })
		end
	end)
end

local function buildForge()
	forge = window("ForgeOverlay", "Forge", 720, 580)
	UIKit.text(forge.body, "Permanent upgrades for every hero.", "small", { Size = UDim2.new(1, 0, 0, 20) })
	refs.forgeList = UIKit.scroll(forge.body, UDim2.fromOffset(0, 30), UDim2.new(1, 0, 1, -30))
end

function CastleUI.ShowForge()
	if not forge then buildForge() end
	forge:open()
	drawForge()
end

-- ===== quests =====

local questList: { any } = {}

local function drawQuests()
	UIKit.clear(refs.questList)
	if #questList == 0 then
		UIKit.empty(refs.questList, "No quests yet. They start with your first descent.")
		return
	end
	local order = 0
	local line = nil
	for _, q in questList do
		local def = Quests[q.id]
		if q.line ~= line then
			line = q.line
			order += 1
			UIKit.text(refs.questList, q.line, "head", { TextColor3 = COL.gold, LayoutOrder = order, Size = UDim2.new(1, 0, 0, 26), TextYAlignment = Enum.TextYAlignment.Bottom })
		end
		order += 1
		local card = UIKit.card(refs.questList, { Size = UDim2.new(1, 0, 0, 78), LayoutOrder = order, BackgroundTransparency = q.completed and 0.6 or 0 })
		UIKit.text(card, q.name, "head", { TextSize = 16, TextColor3 = q.completed and COL.dim or COL.text, Position = UDim2.fromOffset(14, 8), Size = UDim2.new(1, -214, 0, 22) })
		UIKit.text(card, q.description, "small", { Position = UDim2.fromOffset(14, 30), Size = UDim2.new(1, -28, 0, 20) })
		local pays = ""
		if type(def) == "table" then
			pays = ("+%d ◈"):format(def.RewardEchoes or 0)
			local hero = def.UnlockClass and Classes[def.UnlockClass]
			if hero then pays ..= "  ·  " .. hero.Name end
		end
		UIKit.text(card, q.completed and "Done" or pays, "strong", {
			TextColor3 = q.completed and COL.good or COL.echo, TextXAlignment = Enum.TextXAlignment.Right,
			Position = UDim2.new(1, -194, 0, 8), Size = UDim2.fromOffset(180, 22),
		})
		if not q.completed then
			UIKit.bar(card, UDim2.fromOffset(14, 54), UDim2.new(1, -130, 0, 8), COL.gold, q.progress / math.max(q.target, 1))
			UIKit.text(card, ("%d / %d"):format(q.progress, q.target), "small", {
				TextXAlignment = Enum.TextXAlignment.Right, Position = UDim2.new(1, -110, 0, 48), Size = UDim2.fromOffset(96, 20),
			})
		end
	end
end

function CastleUI.UpdateQuests(list: { any })
	questList = {}
	local open: { [string]: boolean } = {} -- lines with something left to do
	for _, q in list do
		if q.active or q.completed then
			table.insert(questList, q)
			if not q.completed then open[q.line] = true end
		end
	end
	-- lines together, unfinished ones first, and what is still open on top
	table.sort(questList, function(a, b)
		if a.line ~= b.line then
			if (open[a.line] == true) ~= (open[b.line] == true) then return open[a.line] == true end
			return a.line < b.line
		end
		if (a.completed == true) ~= (b.completed == true) then return b.completed == true end
		return a.id < b.id
	end)
	if quests and quests.isOpen then drawQuests() end
end

function CastleUI.ShowQuests()
	if not quests then
		quests = window("QuestsOverlay", "Quests", 720, 600)
		refs.questList = UIKit.scroll(quests.body, UDim2.new(), FULL)
	end
	quests:open()
	drawQuests()
end

-- ===== run options: pacts and the seed =====

local PACT_GLYPH = { Hardened = "shield", Sharpened = "claw", Restless = "dash", Lean = "coin", Teeming = "skull", Wrath = "crown",
	Haunted = "ghost", Purse = "chest", Unquiet = "bomb", HotGround = "boot", Grudge = "claw", Snuffed = "eye" }

local function drawOptions()
	local best = (S.profile and S.profile.bestFloor) or 0
	local unlocked = best >= Pacts.UNLOCK_FLOOR
	local heat = S.heat()
	refs.pactLine.Text = unlocked
		and ("Pacts make a run harder and pay more. Heat %d: +%d%% Echoes. Best Heat cleared: %d."):format(
			heat, math.floor(Pacts.ECHO_PER_HEAT * heat * 100 + 0.5), (S.profile and S.profile.bestHeat) or 0)
		or ("Pacts open once you reach floor %d. Your best is floor %d."):format(Pacts.UNLOCK_FLOOR, best)
	options:redraw(function()
		UIKit.clear(refs.pactList)
		for i, p in Pacts.List do
			local on = S.pacts[p.Id] == true
			local card = UIKit.row(refs.pactList, {
				name = "Pact_" .. p.Id, order = i, h = 66, icon = PACT_GLYPH[p.Id] or "skull", iconColor = unlocked and HEAT or COL.locked, dim = not unlocked,
				title = p.Name, titleColor = unlocked and COL.text or COL.dim, sub = p.Desc, rightWidth = 110,
				right = on and "Bound" or ("+%d Heat"):format(p.Heat), rightColor = on and HEAT or COL.dim, mark = on and HEAT or nil, faint = not unlocked,
				onClick = function()
					if not unlocked then return end
					S.pacts[p.Id] = (not on) or nil
					drawOptions()
					S.optionsChanged()
				end,
			})
			card.AutoButtonColor = unlocked
		end
	end)
end

local function buildOptions()
	options = window("PactsOverlay", "Run options", 700, 640)
	UIKit.text(options.body, "Seed", "strong", { Size = UDim2.fromOffset(60, UIKit.TOUCH) })
	refs.seedBox = create("TextBox", {
		Name = "Seed", PlaceholderText = "random", PlaceholderColor3 = COL.dim, Text = "", Font = Theme.Fonts.Regular, TextSize = 16, TextColor3 = COL.text,
		TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1, ClearTextOnFocus = false, ZIndex = 2,
		Position = UDim2.fromOffset(60, 0), Size = UDim2.fromOffset(180, UIKit.TOUCH), Parent = options.body,
	}, { UIKit.pad(16, 0) })
	UIKit.layer(options.body, "niche", { ImageColor3 = Color3.fromRGB(70, 64, 60), ZIndex = 1, Position = refs.seedBox.Position, Size = refs.seedBox.Size })
	refs.seedBox:GetPropertyChangedSignal("Text"):Connect(function()
		S.seedText = refs.seedBox.Text
		S.optionsChanged()
	end)
	UIKit.text(options.body, "The same seed builds the same dungeon.", "small", { TextWrapped = true, Position = UDim2.fromOffset(254, 0), Size = UDim2.new(1, -254 - 190, 0, UIKit.TOUCH) })
	-- the yard has no options, but this is where one looks before a run
	UIKit.button(options.body, "Practice yard", "quiet", UDim2.fromOffset(176, UIKit.TOUCH), UDim2.new(1, -176, 0, 0), function()
		options:close()
		S.ui:Practice()
	end).Name = "Practice"
	refs.pactLine = UIKit.text(options.body, "", "small", { TextWrapped = true, Position = UDim2.fromOffset(0, 60), Size = UDim2.new(1, 0, 0, 38) })
	refs.pactList = UIKit.scroll(options.body, UDim2.fromOffset(0, 104), UDim2.new(1, 0, 1, -104))
end

function CastleUI.ShowOptions()
	if not options then buildOptions() end
	options:open()
	drawOptions()
end

-- ===== the shared runs: the Daily Descent, the Weekly Descent, the Boss Rush =====

local kind = "daily"

local function boardRow(order: number, left: string, right: string, color: Color3)
	local row = create("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 28), LayoutOrder = order, Parent = refs.board })
	UIKit.text(row, left, "body", { TextColor3 = color, Size = UDim2.new(1, -140, 1, 0) })
	UIKit.text(row, right, "strong", { TextColor3 = color, TextXAlignment = Enum.TextXAlignment.Right, Position = UDim2.new(1, -136, 0, 0), Size = UDim2.new(0, 136, 1, 0) })
end

local function rushText(score: number): string
	local bosses, secs = Contests.readRush(score)
	return ("%d  in %s"):format(bosses, Contests.clock(secs))
end

function CastleUI.FillDailyBoard(d: any)
	if not daily or (d and d.kind or "daily") ~= kind then return end -- (another tab's, late)
	UIKit.clear(refs.board)
	local rows = (d and d.rows) or {}
	if #rows == 0 then
		UIKit.empty(refs.board, (d and d.ok) and ("No one has gone down yet %s. Be the first."):format(kind == "daily" and "today" or "this week") or "The board fills in once the game is published.")
		return
	end
	for i, r in rows do
		local me = r.userId == player.UserId
		boardRow(i, ("%d.  %s"):format(r.rank or i, r.name or "?"), kind == "rush" and rushText(r.floor) or "Floor " .. tostring(r.floor), me and COL.gold or (i <= 3 and COL.text or COL.dim))
	end
end

local function leftText(left: number): string
	if left >= 86400 then return ("%dd %dh"):format(left // 86400, left % 86400 // 3600) end
	return ("%dh %02dm"):format(left // 3600, left % 3600 // 60)
end

local PAGES: { [string]: (string) -> () } = {}

function PAGES.daily(as: string)
	local info = (S.profile and S.profile.daily) or {}
	local day = info.day or Daily.day()
	refs.dailySub.Text = ("%s. The same dungeon for everyone. A new one opens in %s."):format(Daily.label(day), leftText(info.secondsLeft or Daily.secondsLeft()))
	local pact = Pacts.ById[info.pact or Daily.pactFor(day)]
	refs.dailyTwist.Text = pact and ("Today's twist: <b>%s</b>\n%s"):format(pact.Name, pact.Desc) or ""
	refs.boardTitle.Text = "Today's deepest"
	if info.played then
		refs.dailyStatus.Text = "Your ranked attempt is spent" .. (info.best and (": floor %d"):format(info.best) or "") .. ". Practice runs stay open."
		refs.dailyGo.Text = "Practice" .. as
	else
		refs.dailyStatus.Text = ("Your first attempt today is ranked and earns ×%d Echoes."):format(Daily.ECHO_MULT)
		refs.dailyGo.Text = "Descend" .. as
	end
end

function PAGES.weekly(as: string)
	local info = (S.profile and S.profile.contests) or {}
	local rule = Contests.ruleFor(info.week or Contests.week())
	refs.dailySub.Text = ("One dungeon and one strange rule, all week. The next opens in %s."):format(leftText(Contests.secondsLeft()))
	refs.dailyTwist.Text = ("This week: <b>%s</b>\n%s"):format(rule.Name, rule.Desc)
	refs.boardTitle.Text = "This week's deepest"
	refs.dailyStatus.Text = (info.weekly and ("Your deepest this week: floor %d. "):format(info.weekly) or "")
		.. (info.went and "Go again as often as you like. Your best counts." or ("Your first run this week earns ×%d Echoes. After that, go as often as you like."):format(Contests.ECHO_MULT))
	refs.dailyGo.Text = "Descend" .. as
end

function PAGES.rush(as: string)
	local info = (S.profile and S.profile.contests) or {}
	local open = ((S.profile and S.profile.bestFloor) or 0) >= Contests.RUSH_FROM
	refs.dailySub.Text = ("%d bosses in a row and nothing between. New faces in %s."):format(Enemies.rushLength(), leftText(Contests.secondsLeft()))
	refs.dailyTwist.Text = "You are given levels, boons and a weapon on the way to each hall. The clock only runs while you fight."
	refs.boardTitle.Text = "This week's fastest"
	refs.dailyStatus.Text = not open and ("Opens once you reach floor %d."):format(Contests.RUSH_FROM)
		or (info.rush and ("Your best this week: %s. "):format(rushText(info.rush)) or "")
		.. ("%d Echoes for each boss%s."):format(Contests.RUSH_ECHOES, info.rushDone and "" or (", and %d for beating them all, once a week"):format(Contests.RUSH_ALL))
	refs.dailyGo.Text = open and "Begin" .. as or "Locked"
	return open
end

local function showKind(k: string)
	kind = k
	refs.dailyTab(k)
	local cls = Classes[S.heroToStart() or ""]
	local open = (PAGES[k] :: any)(cls and (" as " .. cls.Name) or "")
	UIKit.setButton(refs.dailyGo, { on = open ~= false })
	UIKit.clear(refs.board)
	UIKit.empty(refs.board, "Reading the board…")
	Net:Get(Net.Names.RequestDailyBoard):FireServer(k)
end

local function buildDaily()
	daily = window("DailyOverlay", "Contests", 800, 600)
	refs.dailyTab = UIKit.tabs(daily.body, UDim2.new(), UDim2.new(1, 0, 0, UIKit.TOUCH), { { "daily", "Daily" }, { "weekly", "Weekly" }, { "rush", "Boss Rush" } }, showKind)
	local under = create("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(0, UIKit.TOUCH + 12), Size = UDim2.new(1, 0, 1, -UIKit.TOUCH - 12), Parent = daily.body })
	local side = create("Frame", { BackgroundTransparency = 1, Size = UDim2.new(0.5, -10, 1, 0), Parent = under })
	local words = UIKit.scroll((UIKit.page(side, { Size = UDim2.new(1, 0, 1, -70) })), UDim2.new(), FULL, UIKit.list(14))
	refs.dailySub = UIKit.para(words, "", "small", 1, COL.dim)
	refs.dailyTwist = UIKit.para(words, "", "body", 2)
	refs.dailyStatus = UIKit.para(words, "", "body", 3, COL.gold)
	refs.dailyGo = UIKit.button(side, "Descend", "primary", UDim2.new(1, 0, 0, 56), UDim2.new(0, 0, 1, -56), function()
		local classId = S.heroToStart()
		if not classId or kind == "rush" and ((S.profile and S.profile.bestFloor) or 0) < Contests.RUSH_FROM then return end
		daily:close()
		Net:Get(Net.Names.StartRun):FireServer(classId, nil, nil, kind)
	end)
	daily.first = function() return refs.dailyGo end
	refs.boardTitle = UIKit.text(under, "", "head", { TextColor3 = COL.gold, Position = UDim2.new(0.5, 14, 0, 0), Size = UDim2.new(0.5, -14, 0, 24) })
	local slate = UIKit.card(under, { Position = UDim2.new(0.5, 14, 0, 30), Size = UDim2.new(0.5, -14, 1, -30) })
	refs.board = UIKit.scroll(slate, UDim2.fromOffset(14, 12), UDim2.new(1, -28, 1, -24), UIKit.list(2))
end

function CastleUI.ShowDaily(which: string?)
	if not daily then buildDaily() end
	showKind(which or kind)
	daily:open()
end

-- ===== settings =====

function CastleUI.ApplySettings(s: any)
	s = s or {}
	player:SetAttribute("OptMusic", type(s.music) == "number" and s.music or 1)
	player:SetAttribute("OptSfx", type(s.sfx) == "number" and s.sfx or 1)
	player:SetAttribute("OptShake", s.shake ~= false)
	player:SetAttribute("OptNumbers", s.numbers ~= false)
	player:SetAttribute("OptRmbAbility", s.rmbAbility == true)
	player:SetAttribute("OptFx", (s.fx == "low" or s.fx == "high") and s.fx or "auto")
	player:SetAttribute("OptCampRaids", s.campRaids ~= false)
end

local function currentSettings()
	return {
		music = player:GetAttribute("OptMusic") or 1, sfx = player:GetAttribute("OptSfx") or 1,
		shake = player:GetAttribute("OptShake") ~= false, numbers = player:GetAttribute("OptNumbers") ~= false,
		rmbAbility = player:GetAttribute("OptRmbAbility") == true,
		fx = player:GetAttribute("OptFx") or "auto",
		campRaids = player:GetAttribute("OptCampRaids") ~= false,
	}
end

local VOLUME = { { "Off", 0 }, { "25%", 0.25 }, { "50%", 0.5 }, { "75%", 0.75 }, { "100%", 1 } }
local ONOFF = { { "On", true }, { "Off", false } }

local function drawSettings()
	local s = currentSettings()
	settings:redraw(function()
		UIKit.clear(refs.settingRows)
		local order = 0
		local function row(label: string, choices: { any }, now: any, onPick: (any) -> ())
			order += 1
			local r = create("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, UIKit.TOUCH), LayoutOrder = order, Parent = refs.settingRows })
			UIKit.text(r, label, "body", { Size = UDim2.new(0.34, 0, 1, 0) })
			for i, c in choices do
				local on = c[2] == now
				local w = 0.66 / #choices
				local b = UIKit.button(r, c[1], "quiet", UDim2.new(w, -6, 1, 0), UDim2.new(0.34 + (i - 1) * w, 6, 0, 0), function()
					onPick(c[2])
					drawSettings()
				end)
				b.Name = ("Set_%d_%d"):format(order, i)
				b.TextSize = 15
				UIKit.setButton(b, { kind = on and "primary" or "quiet" })
			end
		end
		row("Music", VOLUME, s.music, function(v) player:SetAttribute("OptMusic", v) end)
		row("Sound effects", VOLUME, s.sfx, function(v) player:SetAttribute("OptSfx", v) end)
		row("Screen shake", ONOFF, s.shake, function(v) player:SetAttribute("OptShake", v) end)
		row("Damage numbers", ONOFF, s.numbers, function(v) player:SetAttribute("OptNumbers", v) end)
		-- lighter effects for slower phones (Auto follows the device and graphics level)
		row("Effects", { { "Auto", "auto" }, { "Low", "low" }, { "High", "high" } }, s.fx, function(v) player:SetAttribute("OptFx", v) end)
		-- off: no raids on or by you in this server, and your camp isn't kept for others
		row("Camp raids", ONOFF, s.campRaids, function(v) player:SetAttribute("OptCampRaids", v) end)
		local keyboard = not UIKit.touch() and not UIKit.gamepad()
		if keyboard then
			row("Right mouse button", { { "Camera", false }, { "Skill", true } }, s.rmbAbility, function(v)
				player:SetAttribute("OptRmbAbility", v)
				S.ui:RefreshControlHints()
			end)
		end
		-- the control hints that used to sit on the HUD all run long
		local n = ctx.controlNames and ctx.controlNames() or {}
		local keys = ("Attack %s  ·  Roll %s  ·  Skill %s  ·  Use %s"):format(n.Attack or "LMB", n.Dodge or "Shift", n.Ability or "Q", n.Interact or "E")
		if keyboard then keys ..= "\nBuild B  ·  Weapons V  ·  Party P" end
		-- on a touch screen every button already carries its name
		if not UIKit.touch() then UIKit.text(refs.settingRows, keys, "small", { TextWrapped = true, LayoutOrder = 90, Size = UDim2.new(1, 0, 0, 44) }) end
		if ctx.intro and not ctx.state.inRun then
			local b = UIKit.button(refs.settingRows, "Watch the intro again", "quiet", UDim2.new(1, 0, 0, UIKit.TOUCH), nil, function()
				if ctx.intro:IsPlaying() then return end
				settings:close()
				S.ui:HideHub()
				task.spawn(function() ctx.intro:Play() end)
			end)
			b.Name = "Intro"
			b.LayoutOrder = 91
		end
	end)
end

function CastleUI.ShowSettings()
	if not settings then
		settings = window("SettingsOverlay", "Settings", 600, 580, 42)
		refs.settingRows = UIKit.scroll(settings.body, UDim2.new(), FULL, UIKit.list(10))
		settings.onClose = function()
			Net:Get(Net.Names.SaveSettings):FireServer(currentSettings())
		end
	end
	settings:open()
	drawSettings()
end

-- ===== all of them =====
-- Each window is built the first time it is asked for: most are never opened in
-- a session, and one alone takes no time.

-- the profile changed: Echoes, levels and records may have too
function CastleUI.Refresh()
	if forge and forge.isOpen then drawForge() end
	if options and options.isOpen then drawOptions() end
end

-- Settings stays: it may be open over a run that is just starting
function CastleUI.CloseAll(andSettings: boolean?)
	if forge then forge:close(true) end
	if quests then quests:close(true) end
	if options then options:close(true) end
	if daily then daily:close(true) end
	if andSettings and settings then settings:close(true) end
end

function CastleUI.Init(shared: any)
	S = shared
	ctx = S.ctx
	Net:Get(Net.Names.DailyBoard).OnClientEvent:Connect(CastleUI.FillDailyBoard)
end

return CastleUI
